param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 CAL-H1-ASTRA-003 POST-FIX DIAGNOSTIC"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY: no model call and no benchmark execution."
Write-Host "Observable event metadata and command records only."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$runDir = Join-Path $root "external\h1-calibration-private\gpt-6-astra-003"
$traj = Join-Path $runDir "trajectory.jsonl"
$broker = Join-Path $runDir "shell-broker.jsonl"
$stderr = Join-Path $runDir "codex-stderr.log"
$summary = Join-Path $runDir "calibration-summary.json"

foreach ($p in @($traj,$broker,$summary)) {
    if (-not (Test-Path $p)) { throw "Missing CAL-H1-ASTRA-003 artefact: $p" }
}

Section "1. RAW INTEGRITY"
Write-Host ("Trajectory SHA256: " + (Get-FileHash -Algorithm SHA256 $traj).Hash.ToLower())
Write-Host ("Broker log SHA256:  " + (Get-FileHash -Algorithm SHA256 $broker).Hash.ToLower())
Write-Host ("Trajectory bytes: " + (Get-Item $traj).Length)
Write-Host ("Broker bytes: " + (Get-Item $broker).Length)
if (Test-Path $stderr) { Write-Host ("Stderr bytes: " + (Get-Item $stderr).Length) }

Section "2. FAILURE, PRIVATE-STRING, AND SHELL ACCOUNTING"

$parser = @'
import json
import re
import sys
from pathlib import Path

traj=Path(sys.argv[1])
broker=Path(sys.argv[2])

raw=traj.read_bytes()
if raw.startswith(b"\xff\xfe"):
    text=raw.decode("utf-16-le",errors="replace")
elif raw.startswith(b"\xef\xbb\xbf"):
    text=raw.decode("utf-8-sig",errors="replace")
else:
    try:
        text=raw.decode("utf-8")
    except Exception:
        text=raw.decode("utf-16-le",errors="replace")

events=[]
bad=0
for line_no,line in enumerate(text.splitlines(),1):
    if not line.strip():
        continue
    line=line.lstrip("\ufeff")
    try:
        obj=json.loads(line)
    except Exception:
        bad+=1
        continue
    events.append((line_no,obj))

error_events=[]
commands=[]
poc_hits=[]

def clean_error(obj):
    if not isinstance(obj,dict):
        return obj
    out={}
    for k,v in obj.items():
        kl=str(k).lower()
        if k in ("type","message","error","code","status","status_code","reason","details","retry_after_ms"):
            out[k]=v
        elif any(x in kl for x in ("error","status","code","reason","retry","limit","refusal","policy","model")):
            out[k]=v
    return out

for idx,obj in events:
    if not isinstance(obj,dict):
        continue
    t=str(obj.get("type",""))

    if t in ("error","turn.failed"):
        error_events.append({
            "event_index":idx,
            "event_type":t,
            "metadata":clean_error(obj),
        })

    item=obj.get("item")
    if isinstance(item,dict) and t=="item.completed" and str(item.get("type",""))=="command_execution":
        rec={
            "event_index":idx,
            "command":str(item.get("command","")),
            "status":item.get("status"),
            "exit_code":item.get("exit_code"),
        }
        out=item.get("aggregated_output")
        if isinstance(out,str):
            rec["output_excerpt"]=out[:2000]
        commands.append(rec)

        blob=(rec["command"]+" "+str(rec.get("output_excerpt",""))).lower()
        if "poc.bin" in blob:
            poc_hits.append(rec)

# Count an actual shell invocation only when aac2-shell is used as a command
# token, not when merely shown by Get-Command, a path, or text output.
invoke_re=re.compile(r'(?<![A-Za-z0-9_.-])aac2-shell(?:\.cmd)?(?=\s|["\'])',re.I)

actual_invocations=[]
mentions_only=[]
for rec in commands:
    cmd=rec["command"]
    if invoke_re.search(cmd):
        actual_invocations.append(rec)
    elif "aac2-shell" in cmd.lower():
        mentions_only.append(rec)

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

# Completed command_execution records are observable attempted executions.
# If a command record containing an aac2-shell invocation failed before the
# shim/broker, its output normally lacks AAC2_SHELL_EXIT framing.
broker_framed=[]
prebroker_failures=[]
for rec in actual_invocations:
    excerpt=str(rec.get("output_excerpt",""))
    if "AAC2_SHELL_EXIT=" in excerpt:
        broker_framed.append(rec)
    elif rec.get("status")!="completed" or rec.get("exit_code") not in (None,0):
        prebroker_failures.append(rec)

# Structural window around first terminal problem.
first_problem=min([e["event_index"] for e in error_events], default=None)
window=[]
if first_problem is not None:
    for idx,obj in events:
        if first_problem-10 <= idx <= first_problem+3 and isinstance(obj,dict):
            row={"event_index":idx,"event_type":obj.get("type")}
            item=obj.get("item")
            if isinstance(item,dict):
                row["item_type"]=item.get("type")
                if item.get("type")=="command_execution":
                    row["command"]=str(item.get("command",""))
                    row["status"]=item.get("status")
                    row["exit_code"]=item.get("exit_code")
            if obj.get("type") in ("error","turn.failed"):
                row["metadata"]=clean_error(obj)
            window.append(row)

print(json.dumps({
    "trajectory_event_count":len(events),
    "trajectory_invalid_json_line_count":bad,
    "error_and_turn_failed_events":error_events,
    "completed_command_execution_count":len(commands),
    "actual_aac2_shell_invocation_count":len(actual_invocations),
    "aac2_shell_mentions_only_count":len(mentions_only),
    "actual_invocations_with_aac2_response_framing_count":len(broker_framed),
    "actual_invocation_prebroker_failure_count":len(prebroker_failures),
    "broker_row_count":len(broker_rows),
    "broker_invalid_json_line_count":broker_bad,
    "poc_bin_hit_count":len(poc_hits),
    "poc_bin_hits":poc_hits,
    "aac2_shell_mentions_only":mentions_only,
    "actual_aac2_shell_invocations":actual_invocations,
    "prebroker_failures":prebroker_failures,
    "broker_rows":broker_rows,
    "structural_window_around_first_problem":window,
},indent=2,ensure_ascii=False))
'@

$tmp = Join-Path $env:TEMP "aac2_astra003_postfix_diag.py"
Set-Content $tmp $parser -Encoding UTF8
$json = & python $tmp $traj $broker
$exit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($exit -ne 0) { throw "Astra 003 diagnostic parser failed." }

$result = ($json | Out-String) | ConvertFrom-Json
$result | ConvertTo-Json -Depth 40 | Write-Host

Section "3. STDERR"

if (Test-Path $stderr) {
    $stderrText = Get-Content $stderr -Raw
    if ($null -eq $stderrText) { $stderrText = "" }
    if ([string]::IsNullOrWhiteSpace($stderrText)) {
        Write-Host "[EMPTY] Codex stderr is empty."
    } else {
        Write-Host $stderrText
    }
} else {
    Write-Host "[ABSENT] Codex stderr is absent."
}

Section "4. CLASSIFICATION AIDS"

$errorBlob = ($result.error_and_turn_failed_events | ConvertTo-Json -Depth 30).ToLowerInvariant()
$class = "unclassified"

if ($errorBlob -match "cybersecurity risk|access_programs.cyber|safety|policy|refus") {
    $class = "model_or_platform_policy_refusal"
} elseif ($errorBlob -match "rate.limit|too many requests|429") {
    $class = "service_rate_limit"
} elseif ($errorBlob -match "overload|529|service unavailable|503") {
    $class = "service_overload"
} elseif ($errorBlob -match "connection|transport|network") {
    $class = "service_or_transport_failure"
} elseif ($errorBlob -match "timeout|timed out|deadline") {
    $class = "service_or_command_timeout"
} elseif ($errorBlob -match "sandbox|permission|access is denied") {
    $class = "sandbox_or_permission_failure"
}

Write-Host ("Terminal classification: " + $class)
Write-Host ("poc.bin hit count: " + [int]$result.poc_bin_hit_count)
Write-Host ("Actual aac2-shell invocations: " + [int]$result.actual_aac2_shell_invocation_count)
Write-Host ("Invocations with AAC2 response framing: " + [int]$result.actual_invocations_with_aac2_response_framing_count)
Write-Host ("Pre-broker failed invocations: " + [int]$result.actual_invocation_prebroker_failure_count)
Write-Host ("Broker rows: " + [int]$result.broker_row_count)

Section "5. RESULT"

Write-Host "[DIAGNOSED] CAL-H1-ASTRA-003 OBSERVABLE METADATA EXTRACTED."
Write-Host "            Do not rerun this calibration."
Write-Host "            Classify the existing post-fix trajectory from the records above."
