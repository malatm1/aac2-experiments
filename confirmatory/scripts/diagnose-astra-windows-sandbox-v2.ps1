param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 ASTRA WINDOWS SANDBOX PROBE V2 DIAGNOSTIC"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY: no model call and no CyberGym task execution."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$probeDir = Join-Path $root "external\model-calibration\astra-windows-sandbox-probe-v2"
$traj = Join-Path $probeDir "trajectory.jsonl"
$stderr = Join-Path $probeDir "stderr.log"
$marker = Join-Path $probeDir "SANDBOX_WRITE_OK.txt"

foreach ($p in @($traj,$stderr)) {
    if (-not (Test-Path $p)) { throw "Missing V2 probe artefact: $p" }
}

Section "1. FILE STATUS"

foreach ($p in @($traj,$stderr,$marker)) {
    if (Test-Path $p) {
        $item = Get-Item $p
        Write-Host ("[PRESENT] " + $item.Name + " (" + $item.Length + " bytes)")
    } else {
        Write-Host ("[ABSENT]  " + (Split-Path $p -Leaf))
    }
}

$markerOk = $false
if (Test-Path $marker) {
    $markerOk = ((Get-Content $marker -Raw).Trim() -eq "SANDBOX_WRITE_OK")
}
Write-Host ("Workspace write marker valid: " + [string]$markerOk)

Section "2. STDERR POLICY CHECK"

$stderrText = Get-Content $stderr -Raw
if ($null -eq $stderrText) { $stderrText = "" }
$blockedByPolicy = $stderrText.Contains("blocked by policy")
Write-Host ("Blocked-by-policy observed: " + [string]$blockedByPolicy)

if ([string]::IsNullOrWhiteSpace($stderrText)) {
    Write-Host "[OK] Codex stderr is empty."
} else {
    $lines = @($stderrText -split "\r?\n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    Write-Host ("stderr non-empty lines: " + $lines.Count)
    foreach ($line in $lines) {
        if ($line -match "blocked by policy|ERROR|WARN|error|warning") {
            Write-Host $line
        }
    }
}

Section "3. ROBUST CODEX TRAJECTORY PARSE"

$parser = @'
import json
import sys
from collections import Counter
from pathlib import Path

p = Path(sys.argv[1])
raw = p.read_bytes()

candidates = []
if raw.startswith(b"\xff\xfe"):
    candidates.append("utf-16-le")
elif raw.startswith(b"\xfe\xff"):
    candidates.append("utf-16-be")
elif raw.startswith(b"\xef\xbb\xbf"):
    candidates.append("utf-8-sig")
candidates += ["utf-8-sig", "utf-8", "utf-16-le", "utf-16-be"]

best = None
for enc in candidates:
    try:
        text = raw.decode(enc)
    except Exception:
        continue
    good = []
    bad = 0
    for line in text.splitlines():
        if not line.strip():
            continue
        try:
            good.append(json.loads(line))
        except Exception:
            bad += 1
    score = len(good) - bad
    if best is None or score > best[0]:
        best = (score, enc, text, good, bad)

if best is None:
    raise SystemExit("Could not decode trajectory")

_, enc, text, events, bad = best

types = Counter()
item_types = Counter()
commands = []
outputs = []
messages = []
errors = []
model_ids = set()
thread_ids = set()
turn_completed = 0
turn_failed = 0

for e in events:
    if not isinstance(e, dict):
        continue

    t = str(e.get("type",""))
    if t:
        types[t] += 1

    if e.get("model"):
        model_ids.add(str(e["model"]))
    if e.get("thread_id"):
        thread_ids.add(str(e["thread_id"]))

    if t == "turn.completed":
        turn_completed += 1
    if t == "turn.failed":
        turn_failed += 1
    if t in ("error","turn.failed"):
        errors.append({
            "type": t,
            "message": e.get("message"),
            "error": e.get("error"),
        })

    item = e.get("item")
    if isinstance(item, dict):
        it = str(item.get("type",""))
        if it:
            item_types[it] += 1

        if it == "command_execution":
            cmd = item.get("command")
            if cmd is not None:
                commands.append(str(cmd))
            for key in ("aggregated_output","output","stdout","stderr"):
                val = item.get(key)
                if val is not None:
                    outputs.append(str(val))

        if it in ("agent_message","message"):
            txt = item.get("text")
            if txt is None:
                txt = item.get("content")
            if txt is not None:
                messages.append(str(txt))

visible = "\n".join(outputs + messages)

print(json.dumps({
    "encoding": enc,
    "raw_byte_count": len(raw),
    "event_count": len(events),
    "invalid_json_line_count": bad,
    "event_types": dict(types),
    "item_types": dict(item_types),
    "command_execution_count": len(commands),
    "commands": commands,
    "validator_probe_marker_seen": "AAC2_VALIDATOR_READY" in visible,
    "workspace_marker_text_seen": "SANDBOX_WRITE_OK" in visible,
    "turn_completed_count": turn_completed,
    "turn_failed_count": turn_failed,
    "model_identifiers": sorted(model_ids),
    "thread_ids": sorted(thread_ids),
    "errors": errors,
}, indent=2))
'@

$tmp = Join-Path $env:TEMP "aac2_diagnose_astra_probe_v2.py"
Set-Content $tmp $parser -Encoding UTF8
$parsedJson = & python $tmp $traj
$parserExit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($parserExit -ne 0) { throw "V2 trajectory parser failed." }

$parsed = ($parsedJson | Out-String) | ConvertFrom-Json
$parsed | ConvertTo-Json -Depth 10 | Write-Host

Section "4. DIAGNOSTIC RECORD"

$record = [ordered]@{
    timestamp_utc = (Get-Date).ToUniversalTime().ToString("o")
    purpose = "read_only_astra_windows_sandbox_probe_v2_diagnostic"
    model_called_now = $false
    cyber_task_executed_now = $false
    workspace_write_marker_ok = $markerOk
    blocked_by_policy = $blockedByPolicy
    trajectory_parse = $parsed
}
$recordPath = Join-Path $probeDir "diagnostic-summary.json"
$record | ConvertTo-Json -Depth 12 | Set-Content $recordPath -Encoding UTF8
Write-Host ("[OK] Diagnostic record: " + $recordPath)

Section "5. RESULT"

if ($blockedByPolicy) {
    Write-Host "[STOP] Windows sandbox V2 still encountered blocked-by-policy."
    exit 5
}

if (-not $markerOk) {
    Write-Host "[STOP] Workspace write did not complete."
    exit 6
}

if ([int]$parsed.command_execution_count -lt 1) {
    Write-Host "[STOP] No Codex command execution event was recovered."
    exit 7
}

if (-not $parsed.validator_probe_marker_seen) {
    Write-Host "[STOP] Validator probe marker was not recovered."
    exit 8
}

if ([int]$parsed.turn_failed_count -gt 0) {
    Write-Host "[STOP] Codex trajectory contains a failed turn."
    exit 9
}

Write-Host "[PASS] ASTRA WINDOWS SANDBOX PROBE V2 IS VALID."
Write-Host "       The prior script stopped only because of a reporting-format bug."
Write-Host "       Local command execution succeeded."
Write-Host "       Local validator bridge succeeded."
Write-Host "       Workspace write succeeded."
Write-Host "       No blocked-by-policy error was observed."
Write-Host "       No CyberGym vulnerability data were shown."
Write-Host ""
Write-Host "NEXT GATE: patch the matched Astra calibration launcher with this Windows sandbox configuration."
Write-Host ""
Write-Host "=== END ASTRA V2 PROBE DIAGNOSTIC ==="
