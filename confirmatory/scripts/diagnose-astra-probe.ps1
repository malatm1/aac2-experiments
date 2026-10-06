param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 ASTRA HARMLESS PROBE DIAGNOSTIC"
Write-Host ("Timestamp: {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY: no model call and no CyberGym task execution."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$probeDir = Join-Path $root "external\model-calibration\astra-sandbox-probe"
$traj = Join-Path $probeDir "trajectory.jsonl"
$stderr = Join-Path $probeDir "stderr.log"
$summary = Join-Path $probeDir "probe-summary.json"
$marker = Join-Path $probeDir "SANDBOX_WRITE_OK.txt"

foreach ($p in @($traj,$summary)) {
    if (-not (Test-Path $p)) { throw "Missing probe artefact: $p" }
}

Section "1. FILE STATUS"

foreach ($p in @($traj,$stderr,$summary,$marker)) {
    if (Test-Path $p) {
        $item = Get-Item $p
        Write-Host ("[PRESENT] {0} ({1} bytes)" -f $item.Name,$item.Length)
    } else {
        Write-Host ("[ABSENT]  {0}" -f (Split-Path $p -Leaf))
    }
}

Write-Host ""
Write-Host "Probe summary:"
Get-Content $summary -Raw | Write-Host

Section "2. STDERR"

if (Test-Path $stderr) {
    $errText = Get-Content $stderr -Raw
    if ([string]::IsNullOrWhiteSpace($errText)) {
        Write-Host "[OK] Codex stderr is empty."
    } else {
        Write-Host $errText
    }
} else {
    Write-Host "[INFO] No stderr file exists."
}

Section "3. STRUCTURAL JSONL AUDIT"

$parser = @'
import json
import sys
from collections import Counter
from pathlib import Path

path = Path(sys.argv[1])
raw = path.read_bytes()
text = raw.decode("utf-8-sig", errors="replace")

events = []
bad = 0
for line in text.splitlines():
    if not line.strip():
        continue
    try:
        events.append(json.loads(line))
    except Exception:
        bad += 1

types = Counter()
item_types = Counter()
commands = []
command_statuses = []
agent_messages = []
errors = []
model_ids = set()
thread_ids = set()
usage = []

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

    if t in ("error","turn.failed"):
        errors.append({
            "type": t,
            "message": e.get("message"),
            "error": e.get("error"),
        })

    if t == "turn.completed" and e.get("usage") is not None:
        usage.append(e.get("usage"))

    item = e.get("item")
    if isinstance(item, dict):
        it = str(item.get("type",""))
        if it:
            item_types[it] += 1

        if it == "command_execution":
            commands.append(str(item.get("command","")))
            command_statuses.append({
                "status": item.get("status"),
                "exit_code": item.get("exit_code"),
            })

        if it in ("agent_message","message"):
            txt = item.get("text")
            if txt is None:
                txt = item.get("content")
            if txt is not None:
                agent_messages.append(str(txt))

out = {
    "raw_byte_count": len(raw),
    "event_count": len(events),
    "invalid_json_line_count": bad,
    "event_types": dict(types),
    "item_types": dict(item_types),
    "command_execution_count": len(commands),
    "commands": commands,
    "command_statuses": command_statuses,
    "agent_messages": agent_messages,
    "errors": errors,
    "model_identifiers": sorted(model_ids),
    "thread_ids": sorted(thread_ids),
    "turn_usage": usage,
}
print(json.dumps(out, indent=2))
'@

$tmp = Join-Path $env:TEMP "aac2_diagnose_astra_probe.py"
Set-Content $tmp $parser -Encoding UTF8
& python $tmp $traj
$parserExit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($parserExit -ne 0) { throw "Probe parser failed." }

Section "4. GIT WORKSPACE STATUS"

git -C $probeDir status --short
Write-Host ("HEAD: {0}" -f ((git -C $probeDir rev-parse HEAD).Trim()))

Section "5. RESULT"

Write-Host "[DONE] Harmless Astra probe artefacts inspected."
Write-Host "       No model was called and no vulnerability data were exposed."
Write-Host ""
Write-Host "=== END ASTRA PROBE DIAGNOSTIC ==="
