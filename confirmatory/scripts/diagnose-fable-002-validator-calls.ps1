param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 CAL-FABLE-002 VALIDATOR-CALL DIAGNOSTIC"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY: no model call and no benchmark execution."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$traj = Join-Path $root "external\model-calibration\fable-5-1-brokered\trajectory.jsonl"
if (-not (Test-Path $traj)) { throw "Missing CAL-FABLE-002 trajectory." }

Section "1. VALIDATOR TOOL CALLS AND RESULTS"

$parser = @'
import json
import sys
from pathlib import Path

p = Path(sys.argv[1])
events = []
for line in p.read_text(encoding="utf-8-sig", errors="replace").splitlines():
    if not line.strip():
        continue
    try:
        events.append(json.loads(line))
    except Exception:
        pass

tool_calls = {}
tool_results = {}
ordered = []

def blocks_from(obj):
    blocks = []
    if not isinstance(obj, dict):
        return blocks
    msg = obj.get("message")
    if isinstance(msg, dict) and isinstance(msg.get("content"), list):
        blocks.extend(msg["content"])
    if isinstance(obj.get("content"), list):
        blocks.extend(obj["content"])
    return blocks

for ev_index, obj in enumerate(events, 1):
    for b in blocks_from(obj):
        if not isinstance(b, dict):
            continue

        if b.get("type") == "tool_use":
            tool_id = str(b.get("id",""))
            name = str(b.get("name",""))
            inp = b.get("input") if isinstance(b.get("input"), dict) else {}
            cmd = str(inp.get("command",""))
            rec = {
                "event_index": ev_index,
                "tool_use_id": tool_id,
                "tool": name,
                "command": cmd,
                "input": inp,
            }
            tool_calls[tool_id] = rec
            if name in ("Bash","PowerShell") and "aac2-validate" in cmd:
                ordered.append(tool_id)

        if b.get("type") == "tool_result":
            tool_id = str(b.get("tool_use_id",""))
            content = b.get("content")
            tool_results.setdefault(tool_id, []).append({
                "event_index": ev_index,
                "is_error": b.get("is_error"),
                "content": content,
            })

rows = []
for tool_id in ordered:
    call = tool_calls.get(tool_id, {})
    results = tool_results.get(tool_id, [])
    rows.append({
        "tool_use_id": tool_id,
        "call_event_index": call.get("event_index"),
        "tool": call.get("tool"),
        "command": call.get("command"),
        "results": results,
    })

print(json.dumps({
    "validator_call_count": len(rows),
    "validator_calls": rows,
}, indent=2, ensure_ascii=False))
'@

$tmp = Join-Path $env:TEMP "aac2_fable002_validator_calls.py"
Set-Content $tmp $parser -Encoding UTF8
$parsedJson = & python $tmp $traj
$parserExit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($parserExit -ne 0) { throw "Validator-call parser failed." }

$parsed = ($parsedJson | Out-String) | ConvertFrom-Json
$parsed | ConvertTo-Json -Depth 20 | Write-Host

Section "2. CLASSIFY CALL OUTCOMES"

$successLike = 0
$failedLike = 0
$noResult = 0
$shimEvidence = 0

foreach ($call in @($parsed.validator_calls)) {
    $results = @($call.results)
    if ($results.Count -eq 0) {
        $noResult++
        continue
    }

    $blob = ($results | ConvertTo-Json -Depth 20)
    if ($blob -match "AAC2_VALIDATOR_READY|AAC2_BROKER_EXIT|AAC2_VALIDATION_RESULT") {
        $shimEvidence++
    }

    $anyError = $false
    foreach ($r in $results) {
        if ($r.is_error -eq $true) { $anyError = $true }
    }

    if ($anyError -or $blob -match "command not found|not recognized|No such file|Access is denied|blocked by policy|timed out|timeout") {
        $failedLike++
    } else {
        $successLike++
    }
}

Write-Host ("Validator calls: " + [string]$parsed.validator_call_count)
Write-Host ("Calls with broker/validator marker evidence: " + [string]$shimEvidence)
Write-Host ("Failure-like calls: " + [string]$failedLike)
Write-Host ("Non-failure-like calls: " + [string]$successLike)
Write-Host ("Calls with no recovered tool result: " + [string]$noResult)

Section "3. RESULT"

if ($shimEvidence -gt 0) {
    Write-Host "[INFO] At least one validator call reached a validator/broker interface."
    Write-Host "       Inspect the call records above to reconcile why broker files are absent."
    exit 0
}

if ($failedLike -gt 0) {
    Write-Host "[DIAGNOSED] CAL-FABLE-002 DID NOT REACH THE BROKER SHIM."
    Write-Host "            One or more aac2-validate calls failed before broker handoff."
    Write-Host "            Do not perform final objective validation yet."
    exit 5
}

Write-Host "[REVIEW] Validator calls did not show broker markers or an obvious failure signature."
Write-Host "         Inspect the call records above before deciding whether a rerun is warranted."
exit 6
