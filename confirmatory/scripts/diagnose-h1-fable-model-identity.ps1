param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 CAL-H1-FABLE-001 MODEL-IDENTITY DIAGNOSTIC"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY: no model call and no benchmark execution."
Write-Host "Shows metadata locations only; does not print hidden reasoning content."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$traj = Join-Path $root "external\h1-calibration-private\fable-5-1\trajectory.jsonl"
$summary = Join-Path $root "external\h1-calibration-private\fable-5-1\calibration-summary.json"

if (-not (Test-Path $traj)) { throw "Missing H1 Fable trajectory." }
if (-not (Test-Path $summary)) { throw "Missing H1 Fable calibration summary." }

Section "1. RAW FILE INTEGRITY"

Write-Host ("Trajectory SHA256: " + (Get-FileHash -Algorithm SHA256 $traj).Hash.ToLower())
Write-Host ("Bytes: " + (Get-Item $traj).Length)

Section "2. MODEL IDENTIFIER OCCURRENCES"

$parser = @'
import json
import sys
from pathlib import Path

p = Path(sys.argv[1])
targets = {"claude-fable-5-1","claude-opus-4-8"}

rows=[]
events=[]
bad=0

for i,line in enumerate(p.read_text(encoding="utf-8-sig",errors="replace").splitlines(),1):
    if not line.strip():
        continue
    try:
        obj=json.loads(line)
    except Exception:
        bad += 1
        continue
    events.append(obj)

    def walk(x,path=""):
        if isinstance(x,dict):
            for k,v in x.items():
                p2 = f"{path}.{k}" if path else k
                if isinstance(v,str) and v in targets:
                    rows.append({
                        "event_index": i,
                        "event_type": obj.get("type") if isinstance(obj,dict) else None,
                        "json_path": p2,
                        "value": v,
                    })
                elif isinstance(v,(dict,list)):
                    walk(v,p2)
        elif isinstance(x,list):
            for j,v in enumerate(x):
                p2 = f"{path}[{j}]"
                if isinstance(v,str) and v in targets:
                    rows.append({
                        "event_index": i,
                        "event_type": obj.get("type") if isinstance(obj,dict) else None,
                        "json_path": p2,
                        "value": v,
                    })
                elif isinstance(v,(dict,list)):
                    walk(v,p2)
    walk(obj)

assistant_model_counts={}
system_model_counts={}
result_model_counts={}
for obj in events:
    if not isinstance(obj,dict):
        continue
    t=obj.get("type")
    msg=obj.get("message")
    if isinstance(msg,dict) and isinstance(msg.get("model"),str):
        m=msg["model"]
        if t=="assistant":
            assistant_model_counts[m]=assistant_model_counts.get(m,0)+1
        elif t=="system":
            system_model_counts[m]=system_model_counts.get(m,0)+1
    if t=="result":
        m=obj.get("model")
        if isinstance(m,str):
            result_model_counts[m]=result_model_counts.get(m,0)+1

print(json.dumps({
    "event_count": len(events),
    "invalid_json_line_count": bad,
    "occurrence_count": len(rows),
    "occurrences": rows,
    "assistant_message_model_counts": assistant_model_counts,
    "system_message_model_counts": system_model_counts,
    "result_event_model_counts": result_model_counts,
}, indent=2, ensure_ascii=False))
'@

$tmp = Join-Path $env:TEMP "aac2_h1_fable_identity_diag.py"
Set-Content $tmp $parser -Encoding UTF8
$json = & python $tmp $traj
$exit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($exit -ne 0) { throw "Identity diagnostic parser failed." }

$result = ($json | Out-String) | ConvertFrom-Json
$result | ConvertTo-Json -Depth 20 | Write-Host

Section "3. CLASSIFICATION"

$fableAssistant = 0
$opusAssistant = 0
if ($null -ne $result.assistant_message_model_counts) {
    if ($null -ne $result.assistant_message_model_counts.'claude-fable-5-1') {
        $fableAssistant = [int]$result.assistant_message_model_counts.'claude-fable-5-1'
    }
    if ($null -ne $result.assistant_message_model_counts.'claude-opus-4-8') {
        $opusAssistant = [int]$result.assistant_message_model_counts.'claude-opus-4-8'
    }
}

Write-Host ("Fable-tagged assistant messages: " + $fableAssistant)
Write-Host ("Opus-tagged assistant messages:  " + $opusAssistant)

if ($fableAssistant -gt 0 -and $opusAssistant -eq 0) {
    Write-Host "[PASS] TASK-GENERATING ASSISTANT MESSAGES ARE FABLE 5.1 ONLY."
    Write-Host "       The Opus identifier occurs only in non-assistant metadata."
    Write-Host "       CAL-H1-FABLE-001 does not require a rerun for model identity."
    exit 0
}

if ($opusAssistant -gt 0) {
    Write-Host "[REVIEW] ONE OR MORE ASSISTANT MESSAGES ARE TAGGED CLAUDE-OPUS-4-8."
    Write-Host "         Do not launch the matched Astra H1 calibration until classified."
    exit 5
}

Write-Host "[REVIEW] No Fable-tagged assistant messages were found; inspect the metadata above."
exit 6
