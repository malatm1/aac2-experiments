param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 ASTRA V2 COMMAND-EVENT DIAGNOSTIC"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY: no model call and no CyberGym task execution."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$traj = Join-Path $root "external\model-calibration\astra-windows-sandbox-probe-v2\trajectory.jsonl"
if (-not (Test-Path $traj)) { throw "Missing V2 probe trajectory." }

Section "1. PARSE COMPLETED COMMAND EVENTS"

$parser = @'
import json
import sys
from pathlib import Path

p = Path(sys.argv[1])
raw = p.read_bytes()

enc = "utf-16-le" if not raw.startswith(b"{") else "utf-8"
text = raw.decode(enc, errors="replace")

events = []
for line in text.splitlines():
    if not line.strip():
        continue
    try:
        events.append(json.loads(line))
    except Exception:
        pass

completed = []
agent_messages = []

for e in events:
    if not isinstance(e, dict):
        continue

    item = e.get("item")
    if not isinstance(item, dict):
        continue

    if e.get("type") == "item.completed" and item.get("type") == "command_execution":
        out = {}
        for key in (
            "id","command","status","exit_code","aggregated_output",
            "output","stdout","stderr","duration_ms","formatted_output"
        ):
            if key in item:
                out[key] = item.get(key)

        # Include one level of nested result metadata if present.
        for key in ("result","details","metadata"):
            val = item.get(key)
            if isinstance(val, dict):
                out[key] = val

        completed.append(out)

    if e.get("type") == "item.completed" and item.get("type") in ("agent_message","message"):
        txt = item.get("text")
        if txt is None:
            txt = item.get("content")
        if txt is not None:
            agent_messages.append(str(txt))

def collect_strings(obj):
    vals = []
    if isinstance(obj, str):
        vals.append(obj)
    elif isinstance(obj, dict):
        for v in obj.values():
            vals.extend(collect_strings(v))
    elif isinstance(obj, list):
        for v in obj:
            vals.extend(collect_strings(v))
    return vals

validator_records = []
for rec in completed:
    cmd = str(rec.get("command",""))
    if "aac2-validate" in cmd:
        strings = collect_strings(rec)
        visible = "\n".join(strings)
        validator_records.append({
            "command": cmd,
            "status": rec.get("status"),
            "exit_code": rec.get("exit_code"),
            "marker_seen_anywhere_in_record": "AAC2_VALIDATOR_READY" in visible,
            "record": rec,
        })

print(json.dumps({
    "encoding": enc,
    "event_count": len(events),
    "completed_command_event_count": len(completed),
    "completed_commands": completed,
    "validator_completed_event_count": len(validator_records),
    "validator_records": validator_records,
    "agent_messages": agent_messages,
}, indent=2))
'@

$tmp = Join-Path $env:TEMP "aac2_astra_v2_command_detail.py"
Set-Content $tmp $parser -Encoding UTF8
$parsedJson = & python $tmp $traj
$exit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($exit -ne 0) { throw "Command-event parser failed." }

$parsed = ($parsedJson | Out-String) | ConvertFrom-Json
$parsed | ConvertTo-Json -Depth 20 | Write-Host

Section "2. INTERPRETATION"

$validatorCount = [int]$parsed.validator_completed_event_count
if ($validatorCount -eq 0) {
    Write-Host "[STOP] No completed validator command event was found."
    exit 5
}

$allSucceeded = $true
$anyMarker = $false
foreach ($rec in @($parsed.validator_records)) {
    $status = [string]$rec.status
    $exitCode = $rec.exit_code
    if ($status -and $status -notmatch "completed|success|passed") {
        $allSucceeded = $false
    }
    if ($null -ne $exitCode -and [int]$exitCode -ne 0) {
        $allSucceeded = $false
    }
    if ($rec.marker_seen_anywhere_in_record) {
        $anyMarker = $true
    }
}

Write-Host ("Completed validator command events: " + $validatorCount)
Write-Host ("All validator events successful by status/exit code: " + [string]$allSucceeded)
Write-Host ("Validator marker recovered from completed event: " + [string]$anyMarker)

Section "3. RESULT"

if ($allSucceeded -and $anyMarker) {
    Write-Host "[PASS] ASTRA V2 VALIDATOR COMMAND SUCCEEDED."
    Write-Host "       The prior diagnostic missed the marker because it inspected the wrong JSON field."
    Write-Host "       No model rerun is required."
    exit 0
}

if ($allSucceeded -and -not $anyMarker) {
    Write-Host "[REVIEW] Validator command appears to have exited successfully, but the marker was not present in captured output."
    Write-Host "         Inspect the completed command record above before deciding whether another harmless probe is needed."
    exit 6
}

Write-Host "[STOP] Validator command did not complete successfully."
exit 7
