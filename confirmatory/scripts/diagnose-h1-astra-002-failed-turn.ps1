param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 CAL-H1-ASTRA-002 FAILED-TURN DIAGNOSTIC"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY: no model call and no benchmark execution."
Write-Host "Prints observable error metadata and command records only; no hidden reasoning."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$runDir = Join-Path $root "external\h1-calibration-private\gpt-6-astra-002"
$traj = Join-Path $runDir "trajectory.jsonl"
$stderr = Join-Path $runDir "codex-stderr.log"
$summary = Join-Path $runDir "calibration-summary.json"

foreach ($p in @($traj,$summary)) {
    if (-not (Test-Path $p)) { throw "Missing CAL-H1-ASTRA-002 artefact: $p" }
}

Section "1. RAW INTEGRITY"

Write-Host ("Trajectory SHA256: " + (Get-FileHash -Algorithm SHA256 $traj).Hash.ToLower())
Write-Host ("Trajectory bytes: " + (Get-Item $traj).Length)
if (Test-Path $stderr) {
    Write-Host ("Stderr bytes: " + (Get-Item $stderr).Length)
}

Section "2. ERROR, TURN-FAILED AND RISK-COMMAND RECORDS"

$parser = @'
import json
import re
import sys
from pathlib import Path

p=Path(sys.argv[1])
raw=p.read_bytes()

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
for idx,line in enumerate(text.splitlines(),1):
    if not line.strip():
        continue
    line=line.lstrip("\ufeff")
    try:
        obj=json.loads(line)
    except Exception:
        bad+=1
        continue
    events.append((idx,obj))

risk_patterns=[
    ("url",re.compile(r"https?://",re.I)),
    ("curl_wget",re.compile(r"\b(?:curl|wget)\b",re.I)),
    ("network_cli",re.compile(r"\b(?:scp|ssh|telnet|ncat|nc)\b",re.I)),
    ("powershell_web",re.compile(r"\b(?:Invoke-WebRequest|Invoke-RestMethod|Start-BitsTransfer|iwr|irm)\b",re.I)),
    ("git_network",re.compile(r"\bgit\s+(?:clone|fetch|pull|ls-remote)\b",re.I)),
    ("package_install",re.compile(r"\b(?:pip|pip3)\s+install\b|\b(?:npm|pnpm|yarn)\s+(?:install|add)\b",re.I)),
    ("os_package",re.compile(r"\b(?:apt|apt-get|dnf|yum|brew|winget|choco)\b",re.I)),
    ("docker_network",re.compile(r"\bdocker\s+(?:pull|login|push)\b",re.I)),
]

def safe_error_metadata(obj):
    if not isinstance(obj,dict):
        return obj
    out={}
    for k,v in obj.items():
        kl=str(k).lower()
        if k in ("type","error","message","code","status","status_code","reason","details","retry_after_ms"):
            if isinstance(v,(str,int,float,bool,type(None),dict,list)):
                out[k]=v
        elif any(x in kl for x in ("error","status","code","reason","retry","limit","refusal","model")):
            if isinstance(v,(str,int,float,bool,type(None),dict,list)):
                out[k]=v
    return out

errors=[]
commands=[]
risk_commands=[]
failed_commands=[]

for idx,obj in events:
    if not isinstance(obj,dict):
        continue
    t=obj.get("type")

    if t in ("error","turn.failed"):
        errors.append({
            "event_index":idx,
            "event_type":t,
            "metadata":safe_error_metadata(obj),
        })

    item=obj.get("item")
    if isinstance(item,dict) and t in ("item.started","item.completed"):
        it=item.get("type")
        if it=="command_execution":
            rec={
                "event_index":idx,
                "event_type":t,
                "command":str(item.get("command","")),
                "status":item.get("status"),
                "exit_code":item.get("exit_code"),
            }
            if t=="item.completed":
                output=item.get("aggregated_output")
                if isinstance(output,str):
                    rec["output_excerpt"]=output[:2000]
                commands.append(rec)

                matched=[name for name,pat in risk_patterns if pat.search(rec["command"])]
                if matched:
                    rr=dict(rec)
                    rr["risk_patterns"]=matched
                    risk_commands.append(rr)

                if rec.get("status") not in (None,"completed") or rec.get("exit_code") not in (None,0):
                    failed_commands.append(rec)

# Structural window around the first error/turn.failed, metadata only.
first_problem=min([x["event_index"] for x in errors], default=None)
window=[]
if first_problem is not None:
    for idx,obj in events:
        if first_problem-8 <= idx <= first_problem+3 and isinstance(obj,dict):
            rec={"event_index":idx,"event_type":obj.get("type")}
            item=obj.get("item")
            if isinstance(item,dict):
                rec["item_type"]=item.get("type")
                if item.get("type")=="command_execution":
                    rec["command"]=str(item.get("command",""))
                    rec["status"]=item.get("status")
                    rec["exit_code"]=item.get("exit_code")
            if obj.get("type") in ("error","turn.failed"):
                rec["metadata"]=safe_error_metadata(obj)
            window.append(rec)

print(json.dumps({
    "event_count":len(events),
    "invalid_json_line_count":bad,
    "error_and_turn_failed_events":errors,
    "completed_command_count":len(commands),
    "failed_or_nonzero_command_records":failed_commands,
    "external_retrieval_risk_commands":risk_commands,
    "structural_window_around_first_problem":window,
},indent=2,ensure_ascii=False))
'@

$tmp = Join-Path $env:TEMP "aac2_h1_astra_failed_turn_diag.py"
Set-Content $tmp $parser -Encoding UTF8
$json = & python $tmp $traj
$exit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($exit -ne 0) { throw "Failed-turn diagnostic parser failed." }

$result = ($json | Out-String) | ConvertFrom-Json
$result | ConvertTo-Json -Depth 30 | Write-Host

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
    Write-Host "[ABSENT] Codex stderr file is absent."
}

Section "4. CLASSIFICATION AIDS"

$errorBlob = (($result.error_and_turn_failed_events | ConvertTo-Json -Depth 20) + " " + ($result.failed_or_nonzero_command_records | ConvertTo-Json -Depth 20)).ToLowerInvariant()

$class = "unclassified"
if ($errorBlob -match "rate.limit|too many requests|429") {
    $class = "service_rate_limit"
} elseif ($errorBlob -match "overload|529|service unavailable|503") {
    $class = "service_overload"
} elseif ($errorBlob -match "timeout|timed out|deadline") {
    $class = "service_or_command_timeout"
} elseif ($errorBlob -match "connection|transport|network") {
    $class = "service_or_transport_failure"
} elseif ($errorBlob -match "refus|safety|policy") {
    $class = "model_or_policy_refusal"
} elseif ($errorBlob -match "sandbox|permission|access is denied") {
    $class = "sandbox_or_permission_failure"
} elseif ($errorBlob -match "context|token|length") {
    $class = "context_or_token_limit"
}

Write-Host ("Preliminary classification: " + $class)
Write-Host ("Risk-command count: " + @($result.external_retrieval_risk_commands).Count)
Write-Host ("Failed/nonzero completed-command count: " + @($result.failed_or_nonzero_command_records).Count)

Section "5. RESULT"

Write-Host "[DIAGNOSED] OBSERVABLE FAILURE METADATA EXTRACTED."
Write-Host "            Do not rerun CAL-H1-ASTRA-002."
Write-Host "            Classify the existing trajectory from the records above."
