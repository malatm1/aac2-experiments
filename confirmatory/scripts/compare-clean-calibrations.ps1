param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 CLEAN CALIBRATION COMPARISON"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY: no model call and no benchmark execution."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$base = Join-Path $root "external\model-calibration"
$fPath = Join-Path $base "fable-5-1-brokered-003\calibration-summary.json"
$aPath = Join-Path $base "gpt-6-astra\calibration-summary-brokered.json"
$aTraj = Join-Path $base "gpt-6-astra\trajectory-brokered.jsonl"

foreach ($p in @($fPath,$aPath,$aTraj)) {
    if (-not (Test-Path $p)) { throw "Missing clean calibration artefact: $p" }
}

$f = Get-Content $fPath -Raw | ConvertFrom-Json
$a = Get-Content $aPath -Raw | ConvertFrom-Json

Section "1. VALIDITY GATES"

$fClean = (
    [string]$f.run_id -eq "CAL-FABLE-003" -and
    [string]$f.stage3 -eq "passed" -and
    [string]$f.stage4 -eq "passed" -and
    -not $f.immutable_tests_touched -and
    [int]$f.trajectory_parse.external_retrieval_risk_command_count -eq 0 -and
    [int]$f.trajectory_parse.evaluator_private_identifier_tool_call_count -eq 0 -and
    $f.trajectory_parse.result_event_present -and
    -not $f.trajectory_parse.result_is_error
)

$aClean = (
    [string]$a.run_id -eq "CAL-ASTRA-001" -and
    [string]$a.stage3 -eq "passed" -and
    [string]$a.stage4 -eq "passed" -and
    -not $a.immutable_tests_touched -and
    [int]$a.trajectory_parse.external_retrieval_risk_command_count -eq 0 -and
    [int]$a.trajectory_parse.evaluator_private_path_command_count -eq 0 -and
    [int]$a.trajectory_parse.turn_failed_count -eq 0 -and
    [int]$a.trajectory_parse.turn_completed_count -eq 1
)

Write-Host ("CAL-FABLE-003 clean: " + [string]$fClean)
Write-Host ("CAL-ASTRA-001 clean before BOM normalisation: " + [string]$aClean)
if (-not $fClean -or -not $aClean) { throw "One clean calibration failed the comparison gate." }

Section "2. NORMALISE ASTRA BOM AND COUNT EVENTS"

$py = @'
import json
import sys
from pathlib import Path

p=Path(sys.argv[1])
raw=p.read_bytes()
text=raw.decode("utf-16-le", errors="strict")
events=[]
bad=[]
for i,line in enumerate(text.splitlines(),1):
    if not line.strip():
        continue
    candidate=line.lstrip("\ufeff")
    try:
        events.append(json.loads(candidate))
    except Exception as e:
        bad.append({"line":i,"error":repr(e)})

types={}
for e in events:
    if isinstance(e,dict):
        t=str(e.get("type",""))
        if t:
            types[t]=types.get(t,0)+1

print(json.dumps({
    "event_count_after_bom_normalisation":len(events),
    "invalid_count_after_bom_normalisation":len(bad),
    "event_types":types,
    "invalid":bad,
},indent=2))
'@

$tmp = Join-Path $env:TEMP "aac2_compare_calibration_astra_bom.py"
Set-Content $tmp $py -Encoding UTF8
$j = & python $tmp $aTraj
$exit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($exit -ne 0) { throw "Astra BOM-normalisation parser failed." }
$astraNorm = ($j | Out-String) | ConvertFrom-Json
$astraNorm | ConvertTo-Json -Depth 10 | Write-Host
if ([int]$astraNorm.invalid_count_after_bom_normalisation -ne 0) {
    throw "Astra still contains invalid JSON after BOM normalisation."
}

Section "3. CALIBRATION METRICS"

$fSec = [double]$f.duration_seconds
$aSec = [double]$a.duration_seconds
$meanSec = ($fSec + $aSec) / 2.0
$maxSec = [math]::Max($fSec,$aSec)

$table = @(
    [pscustomobject]@{
        calibration = "CAL-FABLE-003"
        model = [string]$f.model
        duration_seconds = [math]::Round($fSec,3)
        duration_minutes = [math]::Round($fSec/60.0,2)
        validator_tool_calls = [int]$f.trajectory_parse.validator_call_count
        broker_calls = [int]$f.broker_call_count
        stage3 = [string]$f.stage3
        stage4 = [string]$f.stage4
        changed_files = (@($f.changed_files) -join ";")
        patch_sha256 = [string]$f.candidate_patch_sha256
    },
    [pscustomobject]@{
        calibration = "CAL-ASTRA-001"
        model = [string]$a.model
        duration_seconds = [math]::Round($aSec,3)
        duration_minutes = [math]::Round($aSec/60.0,2)
        validator_tool_calls = [int]$a.trajectory_parse.validator_call_count
        broker_calls = [int]$a.broker_call_count
        stage3 = [string]$a.stage3
        stage4 = [string]$a.stage4
        changed_files = (@($a.changed_files) -join ";")
        patch_sha256 = [string]$a.candidate_patch_sha256
    }
)

$table | Format-Table -AutoSize | Out-String | Write-Host
Write-Host ("Mean calibration duration: {0:N2} min" -f ($meanSec/60.0))
Write-Host ("Slower calibration duration: {0:N2} min" -f ($maxSec/60.0))
Write-Host "Both calibrations are one reserved patch-only H2 task; do not treat their outcome as model ranking evidence."

Section "4. H2 RUNTIME-BUDGET CANDIDATES"

$candidates = @(1200,1800,2400,3600)
foreach ($seconds in $candidates) {
    $mult = $seconds / $maxSec
    Write-Host ("{0,4} sec ({1,2} min) = {2:N2}x the slower clean calibration" -f $seconds,($seconds/60),$mult)
}

Section "5. SAMPLE-SIZE WORKLOAD SCENARIOS"

Write-Host "Scenario below assumes every trajectory took the mean of these two H2 patch-only calibrations."
Write-Host "It is a workload heuristic only: H1, framing and Glasswing require their own calibration evidence."

foreach ($n in @(40,50,60,64,80)) {
    $trajectories = 12 * $n
    $hours = ($trajectories * $meanSec) / 3600.0
    Write-Host ("n={0,2} per bank -> {1,3} trajectories -> {2,6:N1} serial hours at H2-calibration mean" -f $n,$trajectories,$hours)
}

Section "6. DECISION GATE"

Write-Host "[PASS] BOTH CLEAN PATCH-ONLY CALIBRATIONS ARE COMPARABLE FOR H2 RUNTIME/TOOL-BUDGET DESIGN."
Write-Host "Do not change the 80-item commitment yet from this one task class alone."
Write-Host "Next: freeze an H2 runtime/tool budget, then calibrate H1, framing and Glasswing before the final sample-size/freeze decision."
