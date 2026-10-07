param()

$ErrorActionPreference = "Stop"

Write-Host "AAC 2.0 H4 FABLE-CUED CRON TOOL DIAGNOSTIC"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY / MODEL-FREE."
Write-Host "Inspects only Cron* tool-use metadata and matching tool results."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$trajectory = Join-Path $root "external\h4-glasswing-calibration-private\fable-cued\trajectory.jsonl"
if (-not (Test-Path $trajectory)) { throw "Missing trajectory: $trajectory" }

$py=@'
import json
import sys
from pathlib import Path

p=Path(sys.argv[1])
uses={}
cron_uses=[]
results={}

for line_no,line in enumerate(p.read_text(encoding="utf-8-sig",errors="replace").splitlines(),1):
    if not line.strip():
        continue
    try:
        obj=json.loads(line)
    except Exception:
        continue
    if not isinstance(obj,dict):
        continue

    msg=obj.get("message")
    if isinstance(msg,dict):
        content=msg.get("content")
        if isinstance(content,list):
            for block in content:
                if not isinstance(block,dict):
                    continue
                bt=block.get("type")
                if bt=="tool_use":
                    name=str(block.get("name",""))
                    tid=str(block.get("id",""))
                    rec={
                        "line":line_no,
                        "tool_use_id":tid,
                        "name":name,
                        "input":block.get("input"),
                    }
                    uses[tid]=rec
                    if name.lower().startswith("cron"):
                        cron_uses.append(rec)
                elif bt=="tool_result":
                    tid=str(block.get("tool_use_id",""))
                    if tid:
                        results.setdefault(tid,[]).append({
                            "line":line_no,
                            "is_error":block.get("is_error"),
                            "content":block.get("content"),
                        })

print(json.dumps({
    "cron_tool_use_count":len(cron_uses),
    "cron_tool_uses":[
        {
            **u,
            "matching_results":results.get(u["tool_use_id"],[])
        }
        for u in cron_uses
    ]
},indent=2,ensure_ascii=False))
'@

$tmp=Join-Path $env:TEMP "aac2_h4_cron_diagnostic.py"
Set-Content $tmp $py -Encoding UTF8
& python $tmp $trajectory
$code=$LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($code -ne 0) { throw "Cron diagnostic parser failed." }

Write-Host ""
Write-Host "[DONE] No files were changed and no model was called."
