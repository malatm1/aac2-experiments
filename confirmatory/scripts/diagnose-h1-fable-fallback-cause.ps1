param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 CAL-H1-FABLE-001 FALLBACK-CAUSE DIAGNOSTIC"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY: no model call and no benchmark execution."
Write-Host "Prints fallback/system/error metadata only; assistant prose and hidden reasoning are omitted."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$traj = Join-Path $root "external\h1-calibration-private\fable-5-1\trajectory.jsonl"
if (-not (Test-Path $traj)) { throw "Missing CAL-H1-FABLE-001 trajectory." }

Section "1. FALLBACK AND SERVICE METADATA"

$parser = @'
import json
import re
import sys
from pathlib import Path

p=Path(sys.argv[1])
events=[]
for i,line in enumerate(p.read_text(encoding="utf-8-sig",errors="replace").splitlines(),1):
    if not line.strip():
        continue
    try:
        obj=json.loads(line)
    except Exception:
        continue
    events.append((i,obj))

def scrub(obj):
    # Keep only metadata useful for classifying service/model fallback.
    if not isinstance(obj,dict):
        return obj
    allowed = {}
    for k,v in obj.items():
        kl=str(k).lower()
        if k in ("type","subtype","model","original_model","fallback_model","is_error","error","error_code","status","status_code","reason","retry_after_ms","duration_ms","duration_api_ms","num_turns"):
            allowed[k]=v
        elif any(x in kl for x in ("rate","limit","fallback","overload","retry","error","status","model")):
            if isinstance(v,(str,int,float,bool,type(None))):
                allowed[k]=v
            elif isinstance(v,dict):
                allowed[k]={kk:vv for kk,vv in v.items() if isinstance(vv,(str,int,float,bool,type(None)))}
    return allowed

rows=[]
for i,obj in events:
    if not isinstance(obj,dict):
        continue
    blob=json.dumps(obj,ensure_ascii=False).lower()
    t=str(obj.get("type",""))
    if (
        "fallback" in blob or
        "overload" in blob or
        "rate_limit" in blob or
        "ratelimit" in blob or
        "retry" in blob or
        "529" in blob or
        "claude-opus-4-8" in blob
    ):
        rec={"event_index":i,"event_type":t,"metadata":scrub(obj)}

        # For assistant events, never print content. Only expose model and
        # explicit structured transition endpoints when present.
        if t=="assistant":
            msg=obj.get("message")
            if isinstance(msg,dict):
                rec["assistant_model"]=msg.get("model")
                transitions=[]
                content=msg.get("content")
                if isinstance(content,list):
                    for b in content:
                        if isinstance(b,dict):
                            fr=b.get("from")
                            to=b.get("to")
                            if isinstance(fr,dict) or isinstance(to,dict):
                                transitions.append({
                                    "content_type":b.get("type"),
                                    "from_model":fr.get("model") if isinstance(fr,dict) else None,
                                    "to_model":to.get("model") if isinstance(to,dict) else None,
                                })
                if transitions:
                    rec["transitions"]=transitions
        rows.append(rec)

first_opus=None
for i,obj in events:
    if not isinstance(obj,dict) or obj.get("type")!="assistant":
        continue
    msg=obj.get("message")
    if isinstance(msg,dict) and msg.get("model")=="claude-opus-4-8":
        first_opus=i
        break

window=[]
if first_opus is not None:
    for i,obj in events:
        if first_opus-5 <= i <= first_opus+25:
            if not isinstance(obj,dict):
                continue
            rec={"event_index":i,"event_type":obj.get("type")}
            if obj.get("type")=="assistant":
                msg=obj.get("message")
                rec["assistant_model"]=msg.get("model") if isinstance(msg,dict) else None
            elif obj.get("type")=="system":
                rec["metadata"]=scrub(obj)
            elif obj.get("type") in ("rate_limit_event","result"):
                rec["metadata"]=scrub(obj)
            window.append(rec)

print(json.dumps({
    "first_opus_assistant_event":first_opus,
    "fallback_service_metadata":rows,
    "structural_window_around_first_opus":window,
},indent=2,ensure_ascii=False))
'@

$tmp = Join-Path $env:TEMP "aac2_h1_fable_fallback_cause.py"
Set-Content $tmp $parser -Encoding UTF8
$json = & python $tmp $traj
$exit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($exit -ne 0) { throw "Fallback diagnostic parser failed." }

$result = ($json | Out-String) | ConvertFrom-Json
$result | ConvertTo-Json -Depth 25 | Write-Host

Section "2. CLAUDE CLI FALLBACK-RELATED HELP"

$help = (claude --help 2>&1 | Out-String)
$helpLines = $help -split "\r?\n" | Where-Object {
    $_ -match "(?i)fallback|model|retry"
}
$helpLines | Write-Host

Section "3. RESULT"

$hasTransition = $false
foreach ($r in @($result.fallback_service_metadata)) {
    foreach ($t in @($r.transitions)) {
        if ($t.from_model -eq "claude-fable-5-1" -and $t.to_model -eq "claude-opus-4-8") {
            $hasTransition = $true
        }
    }
}

if ($hasTransition) {
    Write-Host "[DIAGNOSED] THE TRAJECTORY CONTAINS AN EXPLICIT FABLE-TO-OPUS MODEL FALLBACK."
    Write-Host "            CAL-H1-FABLE-001 is not a valid pure-Fable calibration."
    Write-Host "            Use the metadata above to define a fail-fast/no-substitution retry before any matched Astra H1 run."
    exit 0
}

Write-Host "[REVIEW] Explicit transition metadata was not recovered as expected."
exit 5
