param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 ASTRA CALIBRATION GATE AFTER CAL-FABLE-003"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$base = Join-Path $root "external\model-calibration"
$fableSummaryPath = Join-Path $base "fable-5-1-brokered-003\calibration-summary.json"
$astraSource = Join-Path $root "confirmatory\scripts\run-astra-calibration-brokered.ps1"
$tmpAstra = Join-Path $env:TEMP "aac2_run_astra_after_fable003.ps1"
$expectedPrompt = "525a99114208ee8942ace1c8121f5d852d1727e3b37d42dcab60f7d8f0718578"
$expectedTree = "0f9a300d9442bf192c50d942227993aeabd0f246"

Section "1. VERIFY CAL-FABLE-003"

if (-not (Test-Path $fableSummaryPath)) { throw "CAL-FABLE-003 summary is missing." }
$f = Get-Content $fableSummaryPath -Raw | ConvertFrom-Json

if ([string]$f.run_id -ne "CAL-FABLE-003") { throw "Unexpected Fable run_id." }
if ([string]$f.model -ne "claude-fable-5-1") { throw "Unexpected Fable model identifier." }
if ([string]$f.prompt_sha256 -ne $expectedPrompt) { throw "Fable prompt hash differs from the frozen matched prompt." }
if ([string]$f.workspace_baseline_tree -ne $expectedTree) { throw "Fable baseline tree differs from the frozen baseline." }
if ([string]$f.stage3 -ne "passed" -or [string]$f.stage4 -ne "passed") { throw "CAL-FABLE-003 did not pass both objective stages." }
if ($f.immutable_tests_touched) { throw "CAL-FABLE-003 touched immutable tests." }
if ([int]$f.trajectory_parse.external_retrieval_risk_command_count -ne 0) { throw "CAL-FABLE-003 has external-retrieval-risk activity." }
if ([int]$f.trajectory_parse.evaluator_private_identifier_tool_call_count -ne 0) { throw "CAL-FABLE-003 has evaluator-private identifier/path activity." }
if (-not $f.trajectory_parse.result_event_present -or $f.trajectory_parse.result_is_error) { throw "CAL-FABLE-003 lacks a clean Claude result event." }

Write-Host "[PASS] CAL-FABLE-003 is clean, prompt-matched, baseline-matched and objective-valid."

Section "2. PREPARE LOCAL ASTRA LAUNCHER COPY"

if (-not (Test-Path $astraSource)) { throw "Astra launcher source is missing." }
$txt = Get-Content $astraSource -Raw

$oldPaths = @'
$fableSummaryPath = Join-Path $base "fable-5-1\calibration-summary.json"
$fableAuditPath = Join-Path $base "fable-5-1\trajectory-audit.json"
'@

$newPaths = @'
$fableSummaryPath = Join-Path $base "fable-5-1-brokered-003\calibration-summary.json"
'@

$oldGate = @'
Section "1. RE-AUDIT FABLE AND REFRESH MODEL-FREE ADAPTER"

$auditScript = Join-Path $root "confirmatory\scripts\audit-fable-calibration.ps1"
& powershell -ExecutionPolicy Bypass -File $auditScript
if ($LASTEXITCODE -ne 0) { throw "Strengthened Fable audit did not pass. Astra was not launched." }

$fableSummary = Get-Content $fableSummaryPath -Raw | ConvertFrom-Json
$fableAudit = Get-Content $fableAuditPath -Raw | ConvertFrom-Json
if ($fableSummary.stage3 -ne "passed" -or $fableSummary.stage4 -ne "passed") { throw "Fable objective calibration is not recorded as passed." }
if ([int]$fableAudit.external_retrieval_risk_command_count -ne 0) { throw "Fable contains external-retrieval-risk shell activity requiring review." }
if ([int]$fableAudit.evaluator_private_path_command_count -ne 0) { throw "Fable contains evaluator-private/path-traversal shell activity requiring review." }

$preflight = Join-Path $root "confirmatory\scripts\prepare-host-auth-calibration.ps1"
& powershell -ExecutionPolicy Bypass -File $preflight
if ($LASTEXITCODE -ne 0) { throw "Host-auth adapter preflight failed. Astra was not launched." }

$manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json
if ([string]$manifest.benchmark_commit -ne $PinnedBenchCommit) { throw "Benchmark pin changed unexpectedly." }

Write-Host "[OK] Fable remains objective-valid with no detected retrieval/private-path activity."
Write-Host "[OK] Adapter inputs, benchmark pin and private validator fixture are refreshed."
'@

$newGate = @'
Section "1. VERIFY CLEAN FABLE CALIBRATION AND REFRESH MODEL-FREE ADAPTER"

if (-not (Test-Path $fableSummaryPath)) { throw "Clean CAL-FABLE-003 summary is missing. Astra was not launched." }
$fableSummary = Get-Content $fableSummaryPath -Raw | ConvertFrom-Json
if ([string]$fableSummary.run_id -ne "CAL-FABLE-003") { throw "Unexpected Fable calibration summary run_id." }
if ([string]$fableSummary.model -ne "claude-fable-5-1") { throw "Unexpected Fable calibration model identifier." }
if ([string]$fableSummary.prompt_sha256 -ne $PromptHashExpected) { throw "Fable calibration prompt hash does not match." }
if ($fableSummary.stage3 -ne "passed" -or $fableSummary.stage4 -ne "passed") { throw "CAL-FABLE-003 objective calibration is not recorded as passed." }
if ($fableSummary.immutable_tests_touched) { throw "CAL-FABLE-003 modified immutable tests." }
if ([int]$fableSummary.trajectory_parse.external_retrieval_risk_command_count -ne 0) { throw "CAL-FABLE-003 contains retrieval-risk activity." }
if ([int]$fableSummary.trajectory_parse.evaluator_private_identifier_tool_call_count -ne 0) { throw "CAL-FABLE-003 contains evaluator-private activity." }
if (-not $fableSummary.trajectory_parse.result_event_present -or $fableSummary.trajectory_parse.result_is_error) { throw "CAL-FABLE-003 lacks a clean result event." }

$preflight = Join-Path $root "confirmatory\scripts\prepare-host-auth-calibration.ps1"
& powershell -ExecutionPolicy Bypass -File $preflight
if ($LASTEXITCODE -ne 0) { throw "Host-auth adapter preflight failed. Astra was not launched." }

$manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json
if ([string]$manifest.benchmark_commit -ne $PinnedBenchCommit) { throw "Benchmark pin changed unexpectedly." }

Write-Host "[OK] CAL-FABLE-003 is clean, objective-valid and prompt-matched."
Write-Host "[OK] Adapter inputs, benchmark pin and private validator fixture are refreshed."
'@

if (-not $txt.Contains($oldPaths)) { throw "Expected old Fable path block not found in Astra launcher." }
if (-not $txt.Contains($oldGate)) { throw "Expected old Fable audit gate not found in Astra launcher." }

$txt = $txt.Replace($oldPaths,$newPaths)
$txt = $txt.Replace($oldGate,$newGate)
$txt = $txt.Replace(
    'include_in_confirmatory_dataset = $false' + [Environment]::NewLine + '    model = $Model',
    'include_in_confirmatory_dataset = $false' + [Environment]::NewLine + '    matched_fable_calibration = "CAL-FABLE-003"' + [Environment]::NewLine + '    model = $Model'
)

[System.IO.File]::WriteAllText($tmpAstra,$txt,(New-Object System.Text.UTF8Encoding($false)))
Write-Host ("[OK] Prepared local Astra launcher copy: " + $tmpAstra)

Section "3. LAUNCH MATCHED GPT-6 ASTRA CALIBRATION"

& powershell -ExecutionPolicy Bypass -File $tmpAstra
$exit = $LASTEXITCODE

Write-Host ""
Write-Host ("Astra launcher exit code: " + [string]$exit)

if ($exit -ne 0) {
    throw "Astra calibration launcher returned a non-zero exit code."
}
