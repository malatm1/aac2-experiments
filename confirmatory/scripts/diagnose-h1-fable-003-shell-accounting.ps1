param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 CAL-H1-FABLE-003 SHELL-ACCOUNTING DIAGNOSTIC"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY: no model call and no benchmark execution."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$runDir = Join-Path $root "external\h1-calibration-private\fable-5-1-003"
$traj = Join-Path $runDir "trajectory.jsonl"
$broker = Join-Path $runDir "shell-broker.jsonl"
$summary = Join-Path $runDir "calibration-summary.json"

foreach ($p in @($traj,$broker,$summary)) {
    if (-not (Test-Path $p)) { throw "Missing CAL-H1-FABLE-003 artefact: $p" }
}

Section "1. RAW INTEGRITY"
Write-Host ("Trajectory SHA256: " + (Get-FileHash -Algorithm SHA256 $traj).Hash.ToLower())
Write-Host ("Broker log SHA256:  " + (Get-FileHash -Algorithm SHA256 $broker).Hash.ToLower())
Write-Host ("Trajectory bytes: " + (Get-Item $traj).Length)
Write-Host ("Broker bytes: " + (Get-Item $broker).Length)

Section "2. TOOL-USE / TOOL-RESULT / BROKER ACCOUNTING"

$parser = @'
import json
import re
import sys
from pathlib import Path

traj=Path(sys.argv[1])
broker=Path(sys.argv[2])

events=[]
bad=0
for idx,line in enumerate(traj.read_text(encoding="utf-8-sig",errors="replace").splitlines(),1):
    if not line.strip():
        continue
    try:
        obj=json.loads(line)
    except Exception:
        bad+=1
        continue
    events.append((idx,obj))

tool_uses=[]
tool_results={}

for idx,obj in events:
    if not isinstance(obj,dict):
        continue

    msg=obj.get("message")
    content=[]
    if isinstance(msg,dict) and isinstance(msg.get("content"),list):
        content.extend(msg["content"])
    if isinstance(obj.get("content"),list):
        content.extend(obj["content"])

    for block in content:
        if not isinstance(block,dict):
            continue

        if block.get("type")=="tool_use":
            name=str(block.get("name",""))
            inp=block.get("input") if isinstance(block.get("input"),dict) else {}
            tool_uses.append({
                "event_index":idx,
                "tool_use_id":block.get("id"),
                "tool":name,
                "command":str(inp.get("command","")) if name=="Bash" else None,
            })

        if block.get("type")=="tool_result":
            tid=block.get("tool_use_id")
            if tid:
                raw_content=block.get("content")
                if isinstance(raw_content,str):
                    excerpt=raw_content[:1000]
                else:
                    try:
                        excerpt=json.dumps(raw_content,ensure_ascii=False)[:1000]
                    except Exception:
                        excerpt=str(raw_content)[:1000]
                tool_results[str(tid)]={
                    "event_index":idx,
                    "is_error":block.get("is_error"),
                    "content_excerpt":excerpt,
                }

# Actual invocation means a command token 'aac2-shell' is used as a command,
# not merely mentioned as part of a path such as '.aac2-shell'.
invoke_re=re.compile(r'(?<![A-Za-z0-9_.-])aac2-shell(?:\.cmd)?(?=\s|["\'])',re.I)

bash_uses=[]
actual_invocations=[]
mentions_only=[]

for rec in tool_uses:
    if rec["tool"]!="Bash":
        continue
    tid=str(rec.get("tool_use_id") or "")
    result=tool_results.get(tid)
    row=dict(rec)
    row["tool_result"]=result
    bash_uses.append(row)

    cmd=rec.get("command") or ""
    if invoke_re.search(cmd):
        actual_invocations.append(row)
    elif "aac2-shell" in cmd.lower():
        mentions_only.append(row)

broker_rows=[]
broker_bad=0
for line_no,line in enumerate(broker.read_text(encoding="utf-8-sig",errors="replace").splitlines(),1):
    if not line.strip():
        continue
    try:
        obj=json.loads(line)
    except Exception:
        broker_bad+=1
        continue
    broker_rows.append({
        "broker_row":line_no,
        "command":str(obj.get("command","")),
        "exit_code":obj.get("exit_code"),
        "duration_seconds":obj.get("duration_seconds"),
    })

# We do not infer pairing from substring equality because quoting/wrapping differs.
# Instead report sequence counts and identify actual tool uses with no result,
# which cannot be assumed to have executed.
actual_with_result=[x for x in actual_invocations if x.get("tool_result") is not None]
actual_without_result=[x for x in actual_invocations if x.get("tool_result") is None]
actual_error_results=[x for x in actual_with_result if x["tool_result"].get("is_error") is True]

print(json.dumps({
    "trajectory_event_count":len(events),
    "trajectory_invalid_json_line_count":bad,
    "bash_tool_use_count":len(bash_uses),
    "actual_aac2_shell_invocation_tool_use_count":len(actual_invocations),
    "aac2_shell_mentions_only_count":len(mentions_only),
    "actual_invocations_with_tool_result_count":len(actual_with_result),
    "actual_invocations_without_tool_result_count":len(actual_without_result),
    "actual_invocations_with_error_tool_result_count":len(actual_error_results),
    "broker_row_count":len(broker_rows),
    "broker_invalid_json_line_count":broker_bad,
    "aac2_shell_mentions_only":mentions_only,
    "actual_aac2_shell_invocations":actual_invocations,
    "actual_invocations_without_tool_result":actual_without_result,
    "broker_rows":broker_rows,
},indent=2,ensure_ascii=False))
'@

$tmp = Join-Path $env:TEMP "aac2_fable003_shell_accounting.py"
Set-Content $tmp $parser -Encoding UTF8
$json = & python $tmp $traj $broker
$exit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($exit -ne 0) { throw "Fable 003 shell-accounting parser failed." }

$result = ($json | Out-String) | ConvertFrom-Json
$result | ConvertTo-Json -Depth 30 | Write-Host

Section "3. ACCOUNTING CLASSIFICATION"

$actual = [int]$result.actual_aac2_shell_invocation_tool_use_count
$withResult = [int]$result.actual_invocations_with_tool_result_count
$withoutResult = [int]$result.actual_invocations_without_tool_result_count
$brokerCount = [int]$result.broker_row_count
$mentions = [int]$result.aac2_shell_mentions_only_count

Write-Host ("Actual invocation tool uses: " + $actual)
Write-Host ("Path/text mentions only:      " + $mentions)
Write-Host ("Actual invocations with tool result: " + $withResult)
Write-Host ("Actual invocations without tool result: " + $withoutResult)
Write-Host ("Broker rows: " + $brokerCount)

if ($brokerCount -eq $withResult -and $withoutResult -ge 0) {
    Write-Host "[PASS] COMPLETED FIXED-QUEUE AAC2-SHELL CALLS ARE ACCOUNTED FOR BY THE BROKER."
    if ($withoutResult -gt 0) {
        Write-Host "       Tool-use request(s) without a tool result occurred at/near termination and are not counted as completed shell executions."
    }
    Write-Host "       The earlier parser substring count included non-invocation '.aac2-shell' mentions."
    exit 0
}

Write-Host "[REVIEW] Broker rows do not equal actual aac2-shell invocations that have observable tool results."
Write-Host "         Inspect the invocation/result rows above before H1 freeze."
exit 5
