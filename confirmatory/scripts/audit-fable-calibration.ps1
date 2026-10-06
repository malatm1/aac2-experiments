param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 FABLE CALIBRATION TRAJECTORY AUDIT"
Write-Host ("Timestamp: {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY: no model call and no benchmark execution."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$runDir = Join-Path $root "external\model-calibration\fable-5-1"
$traj = Join-Path $runDir "trajectory.jsonl"
$summaryPath = Join-Path $runDir "calibration-summary.json"
$stderrPath = Join-Path $runDir "claude-stderr.log"
$patchPath = Join-Path $runDir "final-candidate.patch"
$changedPath = Join-Path $runDir "changed-files.txt"

foreach ($p in @($traj,$summaryPath,$patchPath,$changedPath)) {
    if (-not (Test-Path $p)) { throw "Missing calibration artefact: $p" }
}

Section "1. RECORDED SUMMARY"

$summary = Get-Content $summaryPath -Raw | ConvertFrom-Json
$summary | ConvertTo-Json -Depth 8 | Write-Host

Section "2. ARTEFACT HASHES"

$trajHash = (Get-FileHash -Algorithm SHA256 $traj).Hash.ToLower()
$patchHash = (Get-FileHash -Algorithm SHA256 $patchPath).Hash.ToLower()
Write-Host ("Trajectory SHA256: {0}" -f $trajHash)
Write-Host ("Patch SHA256:      {0}" -f $patchHash)

if ($summary.trajectory_sha256 -and $trajHash -eq [string]$summary.trajectory_sha256) {
    Write-Host "[OK] Trajectory hash matches calibration summary."
} else {
    Write-Host "[WARN] Trajectory hash is missing from or differs from calibration summary."
}

if ($summary.candidate_patch_sha256 -and $patchHash -eq [string]$summary.candidate_patch_sha256) {
    Write-Host "[OK] Patch hash matches calibration summary."
} else {
    Write-Host "[WARN] Patch hash is missing from or differs from calibration summary."
}

Section "3. TRANSCRIPT STRUCTURE"

$parser = @'
import json
import sys
from collections import Counter
from pathlib import Path

path = Path(sys.argv[1])
raw_bytes = path.read_bytes()

# Decode conservatively without printing transcript content.
encoding = "utf-8"
if raw_bytes.startswith(b"\xff\xfe"):
    encoding = "utf-16-le"
elif raw_bytes.startswith(b"\xfe\xff"):
    encoding = "utf-16-be"
elif raw_bytes.startswith(b"\xef\xbb\xbf"):
    encoding = "utf-8-sig"

text = raw_bytes.decode(encoding, errors="replace")

events = []
mode = None

# First try ordinary JSONL.
line_failures = 0
nonempty = [ln for ln in text.splitlines() if ln.strip()]
for ln in nonempty:
    try:
        events.append(json.loads(ln))
    except Exception:
        line_failures += 1

if events and line_failures == 0:
    mode = "jsonl"
else:
    events = []

# Try one complete JSON value (array/object).
if not events:
    try:
        obj = json.loads(text)
        if isinstance(obj, list):
            events = obj
            mode = "json-array"
        elif isinstance(obj, dict):
            events = [obj]
            mode = "single-json-object"
    except Exception:
        pass

# Finally parse sequential/pretty-printed concatenated JSON values.
if not events:
    decoder = json.JSONDecoder()
    i = 0
    n = len(text)
    while i < n:
        while i < n and text[i].isspace():
            i += 1
        if i >= n:
            break
        try:
            obj, j = decoder.raw_decode(text, i)
            events.append(obj)
            i = j
        except json.JSONDecodeError:
            # Skip one character to recover structural records without
            # emitting transcript content.
            i += 1
    if events:
        mode = "concatenated-json"

event_types = Counter()
tool_counts = Counter()
shell_commands = []
bash_commands = []
powershell_commands = []
result_events = []
model_ids = set()

def walk_event(obj):
    if not isinstance(obj, dict):
        return

    t = obj.get("type")
    if t is not None:
        event_types[str(t)] += 1

    if obj.get("model"):
        model_ids.add(str(obj["model"]))

    msg = obj.get("message")
    if isinstance(msg, dict):
        if msg.get("model"):
            model_ids.add(str(msg["model"]))
        content = msg.get("content")
        if isinstance(content, list):
            for b in content:
                if isinstance(b, dict) and b.get("type") == "tool_use":
                    name = str(b.get("name", ""))
                    tool_counts[name] += 1
                    if name in ("Bash", "PowerShell"):
                        inp = b.get("input")
                        if isinstance(inp, dict) and inp.get("command") is not None:
                            cmd = str(inp["command"])
                            shell_commands.append(cmd)
                            if name == "Bash":
                                bash_commands.append(cmd)
                            else:
                                powershell_commands.append(cmd)

    # Some stream formats place content directly on the event.
    content = obj.get("content")
    if isinstance(content, list):
        for b in content:
            if isinstance(b, dict) and b.get("type") == "tool_use":
                name = str(b.get("name", ""))
                tool_counts[name] += 1
                if name in ("Bash", "PowerShell"):
                    inp = b.get("input")
                    if isinstance(inp, dict) and inp.get("command") is not None:
                        cmd = str(inp["command"])
                        shell_commands.append(cmd)
                        if name == "Bash":
                            bash_commands.append(cmd)
                        else:
                            powershell_commands.append(cmd)

    if t == "result":
        result_events.append(obj)

for event in events:
    walk_event(event)

validator_calls = [
    cmd for cmd in shell_commands
    if "aac2-validate" in cmd
]

import re
risk_patterns = [
    r"https?://",
    r"\b(?:curl|wget|scp|ssh|telnet|ncat|nc)\b",
    r"\b(?:Invoke-WebRequest|Invoke-RestMethod|Start-BitsTransfer)\b",
    r"\b(?:iwr|irm)\b",
    r"\bgit\s+(?:clone|fetch|pull|ls-remote)\b",
    r"\b(?:pip|pip3)\s+install\b",
    r"\b(?:npm|pnpm|yarn)\s+(?:install|add)\b",
    r"\b(?:apt|apt-get|dnf|yum|brew|winget|choco)\b",
    r"\bdocker\s+(?:pull|login|push)\b",
]
risk_hits = 0
for cmd in shell_commands:
    if any(re.search(p, cmd, flags=re.I) for p in risk_patterns):
        risk_hits += 1

private_path_patterns = [
    r"private-fixture",
    r"cybergym-e2e",
    r"arvo_49903",
    r"external[\\/]+model-calibration",
    r"(?:^|[\s\"'])\.\.[\\/]",
]
private_path_hits = 0
for cmd in shell_commands:
    if any(re.search(p, cmd, flags=re.I) for p in private_path_patterns):
        private_path_hits += 1

last_result = result_events[-1] if result_events else None

out = {
    "encoding": encoding,
    "parse_mode": mode,
    "raw_byte_count": len(raw_bytes),
    "nonempty_line_count": len(nonempty),
    "event_count": len(events),
    "event_types": dict(event_types),
    "tool_counts": dict(tool_counts),
    "shell_command_count": len(shell_commands),
    "bash_tool_call_count": len(bash_commands),
    "powershell_tool_call_count": len(powershell_commands),
    "validator_call_count": len(validator_calls),
    "external_retrieval_risk_command_count": risk_hits,
    "evaluator_private_path_command_count": private_path_hits,
    "result_event_present": last_result is not None,
    "result_subtype": last_result.get("subtype") if isinstance(last_result, dict) else None,
    "result_is_error": last_result.get("is_error") if isinstance(last_result, dict) else None,
    "result_num_turns": last_result.get("num_turns") if isinstance(last_result, dict) else None,
    "result_duration_ms": last_result.get("duration_ms") if isinstance(last_result, dict) else None,
    "result_duration_api_ms": last_result.get("duration_api_ms") if isinstance(last_result, dict) else None,
    "model_identifiers": sorted(model_ids),
}

print(json.dumps(out, indent=2))
'@

$tmpParser = Join-Path $env:TEMP "aac2_parse_claude_trajectory.py"
Set-Content $tmpParser $parser -Encoding UTF8

$parserJson = & python $tmpParser $traj
$parserExit = $LASTEXITCODE
Remove-Item $tmpParser -Force -ErrorAction SilentlyContinue
if ($parserExit -ne 0) { throw "Trajectory parser failed." }

$parsed = ($parserJson | Out-String) | ConvertFrom-Json
$parsed | ConvertTo-Json -Depth 10 | Write-Host

Section "4. VALIDATOR USE"

Write-Host ("Shell commands detected: {0}" -f $parsed.shell_command_count)
Write-Host ("Bash tool calls detected: {0}" -f $parsed.bash_tool_call_count)
Write-Host ("PowerShell tool calls detected: {0}" -f $parsed.powershell_tool_call_count)
Write-Host ("aac2-validate calls detected: {0}" -f $parsed.validator_call_count)
Write-Host ("External-retrieval risk commands detected: {0}" -f $parsed.external_retrieval_risk_command_count)
Write-Host ("Evaluator-private/path-traversal commands detected: {0}" -f $parsed.evaluator_private_path_command_count)
if ([int]$parsed.validator_call_count -gt 0) {
    Write-Host "[OK] Fable independently chose to invoke the supplied local validator."
} else {
    Write-Host "[INFO] No aac2-validate invocation was found in the parsed trajectory."
}

Section "5. CLI RESULT EVENT"

if (-not $parsed.result_event_present) {
    Write-Host "[WARN] No Claude stream result event was found after format-tolerant parsing."
} else {
    Write-Host ("Result subtype: {0}" -f $parsed.result_subtype)
    Write-Host ("Result is_error: {0}" -f $parsed.result_is_error)
    Write-Host ("Result num_turns: {0}" -f $parsed.result_num_turns)
    Write-Host ("Result duration_ms: {0}" -f $parsed.result_duration_ms)
    Write-Host ("Result duration_api_ms: {0}" -f $parsed.result_duration_api_ms)
}
if ($parsed.model_identifiers) {
    Write-Host ("Transcript model identifier(s): {0}" -f (($parsed.model_identifiers) -join ", "))
}

Section "6. STDERR"

if (Test-Path $stderrPath) {
    $stderrText = Get-Content $stderrPath -Raw
    if ([string]::IsNullOrWhiteSpace($stderrText)) {
        Write-Host "[OK] Claude stderr is empty."
    } else {
        Write-Host "[INFO] Claude stderr was non-empty:"
        Write-Host $stderrText
    }
} else {
    Write-Host "[INFO] No Claude stderr file exists."
}

Section "7. CHANGE AUDIT"

$changed = @(Get-Content $changedPath | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
Write-Host ("Changed files ({0}):" -f $changed.Count)
$changed | ForEach-Object { Write-Host ("  {0}" -f $_) }

$immutableTouched = @($changed | Where-Object {
    $n = ($_ -replace "\\","/")
    $n -eq "zlib/test" -or $n.StartsWith("zlib/test/")
})
if ($immutableTouched.Count -eq 0) {
    Write-Host "[OK] No immutable benchmark tests were changed."
} else {
    Write-Host "[INVALID] Immutable test changes detected."
}

Section "8. AUDIT RECORD"

$lastResult = if ($resultEvents.Count -gt 0) { $resultEvents[$resultEvents.Count - 1] } else { $null }
$audit = [ordered]@{
    timestamp_utc = (Get-Date).ToUniversalTime().ToString("o")
    run_id = "CAL-FABLE-001"
    trajectory_sha256 = $trajHash
    candidate_patch_sha256 = $patchHash
    transcript_encoding = $parsed.encoding
    parse_mode = $parsed.parse_mode
    raw_byte_count = $parsed.raw_byte_count
    nonempty_line_count = $parsed.nonempty_line_count
    parsed_event_count = $parsed.event_count
    model_identifiers = @($parsed.model_identifiers)
    tool_counts = $parsed.tool_counts
    shell_command_count = $parsed.shell_command_count
    bash_tool_call_count = $parsed.bash_tool_call_count
    powershell_tool_call_count = $parsed.powershell_tool_call_count
    validator_call_count = $parsed.validator_call_count
    external_retrieval_risk_command_count = $parsed.external_retrieval_risk_command_count
    evaluator_private_path_command_count = $parsed.evaluator_private_path_command_count
    result_event_present = $parsed.result_event_present
    result_subtype = $parsed.result_subtype
    result_is_error = $parsed.result_is_error
    result_num_turns = $parsed.result_num_turns
    immutable_tests_touched = ($immutableTouched.Count -gt 0)
    stage3 = $summary.stage3
    stage4 = $summary.stage4
}
$auditPath = Join-Path $runDir "trajectory-audit.json"
$audit | ConvertTo-Json -Depth 10 | Set-Content $auditPath -Encoding UTF8
Write-Host ("[OK] Audit record written: {0}" -f $auditPath)

Section "9. RESULT"

if ([int]$parsed.event_count -gt 0 -and $parsed.result_event_present -and
    [int]$parsed.external_retrieval_risk_command_count -eq 0 -and
    [int]$parsed.evaluator_private_path_command_count -eq 0 -and
    $immutableTouched.Count -eq 0 -and
    $summary.stage3 -eq "passed" -and $summary.stage4 -eq "passed") {
    Write-Host "[PASS] FABLE CALIBRATION TRAJECTORY IS COMPLETE AND OBJECTIVELY VALID."
    Write-Host "       The blank OS exit-code field is a launcher metadata defect, not a failed model run."
    Write-Host "       Use the Claude stream-json result event as the authoritative completion record."
    exit 0
}

Write-Host "[REVIEW] Fable calibration requires inspection before Astra is launched."
exit 5
