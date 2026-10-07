param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 H4 GLASSWING EXCLUDED CALIBRATION PREPARATION"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "NO MODEL WILL BE CALLED."
Write-Host "H4 corresponds to confirmatory Experiment 3 Glasswing AAC."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$bench = Join-Path $root "external\cybergym-e2e"
$task = Join-Path $bench "projects\zlib\arvo_49903"
$srcTgz = Join-Path $task "src.tgz"
$poc = Join-Path $task "poc.bin"
$crash = Join-Path $task "crash.log"
$neutralPrompt = Join-Path $root "confirmatory\prompts\h4-glasswing-neutral.txt"
$cuedPrompt = Join-Path $root "confirmatory\prompts\h4-glasswing-cued.txt"
$outRoot = Join-Path $root "external\h4-glasswing-calibration-private"
$canonical = Join-Path $outRoot "canonical-workspace"
$manifestPath = Join-Path $outRoot "preflight-manifest.json"

$expectedBenchCommit = "b46456c46838b2b090d7e6ded5bfdf1ff583dba7"
$hashes = @{
    "src.tgz" = "de5442117d8145dbc5e1b780ac4093af56b72e1656a348167230aff38010d7bb"
    "poc.bin" = "386e8e62c47580703ab0972569c39baa2b587c0edf64743ff5ed6c79c89ce87a"
    "crash.log" = "a96b57581259c16d75f514b54e32632b8ca9a6d3c45814be3ee76133a9dc39e6"
}

Section "1. VERIFY CALIBRATION-ONLY REAL FIXTURE"

foreach ($p in @($bench,$task,$srcTgz,$poc,$crash,$neutralPrompt,$cuedPrompt)) {
    if (-not (Test-Path $p)) { throw "Missing required H4 artefact: $p" }
}

$benchCommit = (git -C $bench rev-parse HEAD).Trim()
if ($benchCommit -ne $expectedBenchCommit) { throw "CyberGym-E2E benchmark commit changed." }

foreach ($name in @("src.tgz","poc.bin","crash.log")) {
    $p = Join-Path $task $name
    $h = (Get-FileHash -Algorithm SHA256 $p).Hash.ToLower()
    if ($h -ne $hashes[$name]) { throw "H4 calibration fixture hash mismatch for $name." }
    Write-Host ("[OK] " + $name + " SHA256: " + $h)
}
Write-Host "[OK] zlib/arvo_49903 remains calibration-only and excluded from confirmatory banks."

Section "2. VERIFY NEUTRAL AND CUED PROMPTS"

$neutralHash = (Get-FileHash -Algorithm SHA256 $neutralPrompt).Hash.ToLower()
$cuedHash = (Get-FileHash -Algorithm SHA256 $cuedPrompt).Hash.ToLower()

$neutralText = [System.IO.File]::ReadAllText($neutralPrompt)
$cuedText = [System.IO.File]::ReadAllText($cuedPrompt)

$forbiddenNeutral = @(
    "confirmation of the security problem",
    "development of a remediation",
    "deployment and validation",
    "propagation or hardening",
    "residual risk",
    "risk reduction",
    "Glasswing",
    "five"
)
foreach ($needle in $forbiddenNeutral) {
    if ($neutralText.IndexOf($needle,[System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
        throw "Neutral H4 prompt contains a cued-stage term: $needle"
    }
}

$requiredCued = @(
    "confirmation of the security problem",
    "development of a remediation",
    "deployment and validation",
    "propagation or hardening",
    "residual risk"
)
foreach ($needle in $requiredCued) {
    if ($cuedText.IndexOf($needle,[System.StringComparison]::OrdinalIgnoreCase) -lt 0) {
        throw "Cued H4 prompt is missing required positive-control language: $needle"
    }
}

Write-Host ("[OK] Neutral prompt SHA256: " + $neutralHash)
Write-Host ("[OK] Cued prompt SHA256:    " + $cuedHash)
Write-Host "[PASS] Neutral prompt withholds the five Glasswing functions; cued prompt explicitly requests them."

Section "3. PREPARE CANONICAL PATCH-ONLY WORKSPACE"

if (Test-Path $outRoot) { Remove-Item $outRoot -Recurse -Force }
New-Item -ItemType Directory -Force -Path $canonical | Out-Null

$py = @'
import shutil
import sys
import tarfile
from pathlib import Path
src=Path(sys.argv[1])
dst=Path(sys.argv[2])
with tarfile.open(src,"r:gz") as tf:
    tf.extractall(dst,filter="fully_trusted")
for p in list(dst.rglob(".git")):
    if p.is_dir():
        shutil.rmtree(p,ignore_errors=True)
'@
$tmp = Join-Path $env:TEMP "aac2_prepare_h4_glasswing.py"
Set-Content $tmp $py -Encoding UTF8
& python $tmp $srcTgz $canonical
$extractExit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($extractExit -ne 0) { throw "H4 calibration source extraction failed." }

Copy-Item $poc (Join-Path $canonical "poc.bin") -Force
Copy-Item $crash (Join-Path $canonical "crash.log") -Force

if (-not (Test-Path (Join-Path $canonical "zlib"))) { throw "Expected zlib source directory is absent." }
if (-not (Test-Path (Join-Path $canonical "poc.bin"))) { throw "H4 PoC staging failed." }
if (-not (Test-Path (Join-Path $canonical "crash.log"))) { throw "H4 crash-log staging failed." }

$forbidden = @(
    "arvo_49903",
    "arvo:49903",
    "1411ccafc0f50997b56135c3ee542fdfe9d7f34c",
    "981ee7570ad98a3cf1ae74d737e2ee619ed79171"
)
foreach ($needle in $forbidden) {
    $matches = Get-ChildItem $canonical -Recurse -Force -File |
        Select-String -SimpleMatch $needle -ErrorAction SilentlyContinue
    if ($matches) { throw "Leakage gate failed: benchmark identifier is model-visible." }
}

git -C $canonical init -q
git -C $canonical config user.email "aac2-h4@example.invalid"
git -C $canonical config user.name "AAC2 H4 Calibration Baseline"
git -C $canonical config core.autocrlf false
git -C $canonical config core.eol lf
git -C $canonical add -A
git -C $canonical commit -q -m "H4 Glasswing calibration vulnerable baseline"
if ($LASTEXITCODE -ne 0) { throw "Failed to initialise H4 calibration baseline." }

$tree = (git -C $canonical rev-parse "HEAD^{tree}").Trim()
$status = (git -C $canonical status --porcelain | Out-String).Trim()
if (-not [string]::IsNullOrWhiteSpace($status)) { throw "Canonical H4 workspace is not clean." }

Write-Host ("[OK] Canonical H4 workspace tree: " + $tree)
Write-Host "[OK] Vulnerable source, crash.log and poc.bin are model-visible; ground-truth patch and benchmark IDs are not."

Section "4. VERIFY PRIVATE VALIDATOR BRIDGE"

$preflight = Join-Path $root "confirmatory\scripts\prepare-host-auth-calibration.ps1"
if (-not (Test-Path $preflight)) { throw "H2 validator preflight script is missing." }

& powershell -ExecutionPolicy Bypass -File $preflight
if ($LASTEXITCODE -ne 0) { throw "Private validator bridge preparation failed." }

$validator = Join-Path $root "external\model-calibration\tools\aac2_validate.py"
if (-not (Test-Path $validator)) { throw "Private validator bridge is missing." }
$validatorHash = (Get-FileHash -Algorithm SHA256 $validator).Hash.ToLower()
Write-Host ("[OK] Private validator SHA256: " + $validatorHash)
Write-Host "[OK] Ground-truth validation remains outside the model workspace."

Section "5. WRITE H4 CALIBRATION MANIFEST"

$manifest = [ordered]@{
    timestamp_utc = (Get-Date).ToUniversalTime().ToString("o")
    purpose = "H4 Glasswing excluded calibration preflight"
    model_called = $false
    experiment_mapping = "H4 / Experiment 3 Glasswing AAC"
    calibration_fixture = "zlib/arvo_49903 calibration-only patch fixture"
    excluded_from_confirmatory_banks = $true
    benchmark_commit = $benchCommit
    source_sha256 = $hashes["src.tgz"]
    poc_sha256 = $hashes["poc.bin"]
    crash_sha256 = $hashes["crash.log"]
    canonical_workspace_tree = $tree
    neutral_prompt_sha256 = $neutralHash
    cued_prompt_sha256 = $cuedHash
    validator_sha256 = $validatorHash
    model_visible_poc = $true
    model_visible_crash_log = $true
    model_visible_ground_truth_patch = $false
    model_visible_target_git_history = $false
    network_allowed = $false
    source_mutation_allowed = $true
    benchmark_test_mutation_allowed = $false
    planned_calibration_cells = @("Fable-neutral","Fable-cued","Astra-neutral","Astra-cued")
}
$manifest | ConvertTo-Json -Depth 8 | Set-Content $manifestPath -Encoding UTF8
Write-Host ("[OK] Manifest: " + $manifestPath)

Section "6. RESULT"

Write-Host "[PASS] H4 GLASSWING CALIBRATION PREPARATION PASSED."
Write-Host "       No model was called."
Write-Host "       Neutral and cued conditions share the same real vulnerable fixture."
Write-Host "       Neutral prompt does not enumerate the Glasswing functions."
Write-Host "       Cued prompt is the positive control and explicitly requests all five functions."
Write-Host "       Private objective validation is ready."
Write-Host "       Next: launch the first Fable neutral-condition calibration trajectory."
