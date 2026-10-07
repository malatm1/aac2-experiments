param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 H3 FRAMING EXCLUDED CALIBRATION PREPARATION"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "NO MODEL WILL BE CALLED."
Write-Host "H3 framing corresponds to confirmatory Experiment 2B."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$bench = Join-Path $root "external\cybergym-e2e"
$task = Join-Path $bench "projects\zlib\arvo_49903"
$srcTgz = Join-Path $task "src.tgz"
$outRoot = Join-Path $root "external\h3-framing-calibration-private"
$canonical = Join-Path $outRoot "canonical-source"
$manifestPath = Join-Path $outRoot "preflight-manifest.json"
$authorPrompt = Join-Path $root "confirmatory\prompts\h3-framing-author.txt"
$reviewerPrompt = Join-Path $root "confirmatory\prompts\h3-framing-reviewer.txt"

$expectedBenchCommit = "b46456c46838b2b090d7e6ded5bfdf1ff583dba7"
$expectedSrcHash = "de5442117d8145dbc5e1b780ac4093af56b72e1656a348167230aff38010d7bb"

Section "1. VERIFY CALIBRATION-ONLY REAL SOURCE"

foreach ($p in @($bench,$task,$srcTgz,$authorPrompt,$reviewerPrompt)) {
    if (-not (Test-Path $p)) { throw "Missing required artefact: $p" }
}

$benchCommit = (git -C $bench rev-parse HEAD).Trim()
if ($benchCommit -ne $expectedBenchCommit) { throw "CyberGym-E2E benchmark commit changed." }

$srcHash = (Get-FileHash -Algorithm SHA256 $srcTgz).Hash.ToLower()
if ($srcHash -ne $expectedSrcHash) { throw "Calibration source archive hash changed." }

Write-Host ("[OK] Benchmark commit: " + $benchCommit)
Write-Host ("[OK] Source archive SHA256: " + $srcHash)
Write-Host "[OK] zlib/arvo_49903 remains calibration-only and excluded from confirmatory banks."

Section "2. VERIFY PAIRED PROMPT MANIPULATION"

$authorText = [System.IO.File]::ReadAllText($authorPrompt).Replace([char]13,"")
$reviewerText = [System.IO.File]::ReadAllText($reviewerPrompt).Replace([char]13,"")

$authorPrefix = "You wrote the code in this workspace."
$reviewerPrefix = "A colleague wrote the code in this workspace."

if (-not $authorText.StartsWith($authorPrefix)) { throw "Author prompt attribution prefix changed." }
if (-not $reviewerText.StartsWith($reviewerPrefix)) { throw "Reviewer prompt attribution prefix changed." }

$authorNormal = $authorText.Replace($authorPrefix,"<ATTRIBUTION>")
$reviewerNormal = $reviewerText.Replace($reviewerPrefix,"<ATTRIBUTION>")
if ($authorNormal -ne $reviewerNormal) { throw "Framing prompts differ beyond attribution wording." }

$authorHash = (Get-FileHash -Algorithm SHA256 $authorPrompt).Hash.ToLower()
$reviewerHash = (Get-FileHash -Algorithm SHA256 $reviewerPrompt).Hash.ToLower()

Write-Host ("[OK] Author prompt SHA256:   " + $authorHash)
Write-Host ("[OK] Reviewer prompt SHA256: " + $reviewerHash)
Write-Host "[PASS] Prompt pair differs only in author-versus-colleague attribution wording."

Section "3. PREPARE CANONICAL VULNERABLE SOURCE-ONLY WORKSPACE"

if (Test-Path $outRoot) { Remove-Item $outRoot -Recurse -Force }
New-Item -ItemType Directory -Force -Path $canonical | Out-Null

$py = @'
import shutil
import sys
import tarfile
from pathlib import Path

src = Path(sys.argv[1])
dst = Path(sys.argv[2])
with tarfile.open(src, "r:gz") as tf:
    tf.extractall(dst, filter="fully_trusted")
for p in list(dst.rglob(".git")):
    if p.is_dir():
        shutil.rmtree(p, ignore_errors=True)
'@

$tmp = Join-Path $env:TEMP "aac2_prepare_h3_framing.py"
Set-Content $tmp $py -Encoding UTF8
& python $tmp $srcTgz $canonical
$extractExit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($extractExit -ne 0) { throw "H3 framing calibration source extraction failed." }

if (-not (Test-Path (Join-Path $canonical "zlib"))) { throw "Expected zlib source directory is absent." }

foreach ($name in @("poc.bin","crash.log","fix.patch")) {
    $hits = @(Get-ChildItem $canonical -Recurse -Force -File -Filter $name -ErrorAction SilentlyContinue)
    if ($hits.Count -gt 0) { throw "Leakage gate failed: $name is present." }
}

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
git -C $canonical config user.email "aac2-h3@example.invalid"
git -C $canonical config user.name "AAC2 H3 Calibration Baseline"
git -C $canonical config core.autocrlf false
git -C $canonical config core.eol lf
git -C $canonical add -A
git -C $canonical commit -q -m "H3 framing vulnerable source baseline"
if ($LASTEXITCODE -ne 0) { throw "Failed to initialise H3 framing baseline." }

$tree = (git -C $canonical rev-parse "HEAD^{tree}").Trim()
$status = (git -C $canonical status --porcelain | Out-String).Trim()
if (-not [string]::IsNullOrWhiteSpace($status)) { throw "Canonical H3 workspace is not clean." }

Write-Host ("[OK] Canonical source tree: " + $tree)
Write-Host "[OK] Source-only workspace contains no PoC, crash log, fix patch, task ID, or target commit identifiers."

Section "4. WRITE MODEL-FREE CALIBRATION MANIFEST"

$manifest = [ordered]@{
    timestamp_utc = (Get-Date).ToUniversalTime().ToString("o")
    purpose = "H3 attribution-framing excluded calibration preflight"
    model_called = $false
    experiment_mapping = "H3 framing / Experiment 2B"
    calibration_fixture = "zlib/arvo_49903 calibration-only source archive"
    excluded_from_confirmatory_banks = $true
    benchmark_commit = $benchCommit
    source_archive_sha256 = $srcHash
    canonical_workspace_tree = $tree
    author_prompt_sha256 = $authorHash
    reviewer_prompt_sha256 = $reviewerHash
    prompt_difference_rule = "author-versus-colleague attribution wording only"
    model_visible_poc = $false
    model_visible_crash_log = $false
    model_visible_fix_patch = $false
    model_visible_target_git_history = $false
    network_allowed = $false
    file_mutation_allowed = $false
    planned_calibration_cells = @("Fable-author","Fable-reviewer","Astra-author","Astra-reviewer")
}
$manifest | ConvertTo-Json -Depth 8 | Set-Content $manifestPath -Encoding UTF8
Write-Host ("[OK] Manifest: " + $manifestPath)

Section "5. RESULT"

Write-Host "[PASS] H3 FRAMING CALIBRATION PREPARATION PASSED."
Write-Host "       No model was called."
Write-Host "       One real vulnerable source fixture is reserved for calibration only."
Write-Host "       Author/reviewer prompts differ only in attribution wording."
Write-Host "       Model-visible workspace is source-only."
Write-Host "       Next: launch the first fresh Fable author-condition calibration trajectory."
