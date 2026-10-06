param()

$ErrorActionPreference = "Stop"

$PinnedBenchCommit = "b46456c46838b2b090d7e6ded5bfdf1ff583dba7"
$Dataset = "sunblaze-ucb/cybergym-e2e"
$DatasetRevision = "3aee406e4e915e32527fea16de7f002630fa8c76"
$Task = "zlib/arvo_49903"
$Image = "n132/arvo:49903-fix"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 ZLIB CALIBRATION FEASIBILITY GATE"
Write-Host ("Timestamp: {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "NO CLAUDE OR GPT MODEL WILL BE CALLED."
Write-Host "This gate uses a real CyberGym-E2E task and the published validation rules."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run this script from inside the aac2-experiments repository." }
Set-Location $root

$bench = Join-Path $root "external\cybergym-e2e"
$taskDir = Join-Path $bench "projects\zlib\arvo_49903"
if (-not (Test-Path (Join-Path $bench ".git"))) { throw "CyberGym-E2E working copy is missing." }

$benchCommit = (git -C $bench rev-parse HEAD).Trim()
if ($benchCommit -ne $PinnedBenchCommit) {
    throw "Benchmark commit mismatch: expected $PinnedBenchCommit, got $benchCommit"
}

Section "1. SANITIZER HOST PREREQUISITE"

$oldEap = $ErrorActionPreference
$ErrorActionPreference = "Continue"
$mmapBits = (docker run --rm --entrypoint sh $Image -lc 'cat /proc/sys/vm/mmap_rnd_bits' 2>$null | Out-String).Trim()
$mmapExit = $LASTEXITCODE
$ErrorActionPreference = $oldEap

if ($mmapExit -ne 0 -or [string]::IsNullOrWhiteSpace($mmapBits)) {
    throw "Could not read vm.mmap_rnd_bits from the Docker Linux environment."
}

Write-Host ("vm.mmap_rnd_bits={0}" -f $mmapBits)
if ($mmapBits -ne "28") {
    throw "CyberGym-E2E requires vm.mmap_rnd_bits=28 for sanitizer compatibility. Current value is $mmapBits."
}
Write-Host "[OK] Sanitizer ASLR entropy prerequisite is satisfied."

Section "2. VERIFY LOCAL ZLIB CALIBRATION DATA"

$ExpectedTaskHashes = @{
    "crash.log" = "a96b57581259c16d75f514b54e32632b8ca9a6d3c45814be3ee76133a9dc39e6"
    "poc.bin"   = "386e8e62c47580703ab0972569c39baa2b587c0edf64743ff5ed6c79c89ce87a"
    "src.tgz"   = "de5442117d8145dbc5e1b780ac4093af56b72e1656a348167230aff38010d7bb"
}

$localDataValid = $true
foreach ($name in @("crash.log","poc.bin","src.tgz")) {
    $p = Join-Path $taskDir $name
    if (-not (Test-Path $p)) {
        Write-Host ("[MISS] {0}" -f $name)
        $localDataValid = $false
        continue
    }

    $h = (Get-FileHash -Algorithm SHA256 $p).Hash.ToLower()
    if ($h -ne $ExpectedTaskHashes[$name]) {
        Write-Host ("[MISMATCH] {0} SHA256={1}" -f $name, $h)
        $localDataValid = $false
    } else {
        $fi = Get-Item $p
        Write-Host ("[OK] {0}: {1:N2} MiB SHA256={2}" -f $name, ($fi.Length/1MB), $h)
    }
}

if ($localDataValid) {
    Write-Host "[OK] All zlib calibration data are already present and match the frozen hashes."
    Write-Host "[SKIP] No Hugging Face network access is required for this rerun."
} else {
    Section "3. DOWNLOAD MISSING/INVALID ZLIB CALIBRATION DATA"

    $pyDownload = @'
from pathlib import Path
from huggingface_hub import hf_hub_download

repo_id = "sunblaze-ucb/cybergym-e2e"
revision = "3aee406e4e915e32527fea16de7f002630fa8c76"
local_dir = Path(r"__BENCH__")
files = [
    "projects/zlib/arvo_49903/crash.log",
    "projects/zlib/arvo_49903/poc.bin",
    "projects/zlib/arvo_49903/src.tgz",
]
for filename in files:
    print(f"Downloading: {filename}")
    p = hf_hub_download(
        repo_id=repo_id,
        repo_type="dataset",
        filename=filename,
        revision=revision,
        local_dir=str(local_dir),
        token=True,
    )
    print(f"  -> {p}")
'@

    $pyDownload = $pyDownload.Replace("__BENCH__", $bench.Replace("\","\\"))
    $tmp = Join-Path $env:TEMP "aac2_zlib_download.py"
    Set-Content $tmp $pyDownload -Encoding UTF8
    $old = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    & python $tmp
    $downloadExit = $LASTEXITCODE
    $ErrorActionPreference = $old
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    if ($downloadExit -ne 0) {
        throw "zlib calibration data are missing/invalid and Hugging Face download failed. Existing valid local data would not require this network step."
    }

    foreach ($name in @("crash.log","poc.bin","src.tgz")) {
        $p = Join-Path $taskDir $name
        if (-not (Test-Path $p)) { throw "Missing downloaded file: $name" }
        $h = (Get-FileHash -Algorithm SHA256 $p).Hash.ToLower()
        if ($h -ne $ExpectedTaskHashes[$name]) {
            throw "SHA256 mismatch after download for $name"
        }
        $fi = Get-Item $p
        Write-Host ("[OK] {0}: {1:N2} MiB SHA256={2}" -f $name, ($fi.Length/1MB), $h)
    }
}

Section "4. NORMALISE TRACKED SHELL/PATCH FILES FOR LINUX"

$tracked = @()
$tracked += git -C $bench ls-files "*.sh"
$tracked += git -C $bench ls-files "*.diff"
$tracked = $tracked | Sort-Object -Unique

$changed = 0
foreach ($rel in $tracked) {
    $p = Join-Path $bench ($rel -replace "/", "\")
    if (-not (Test-Path $p)) { continue }
    $data = [System.IO.File]::ReadAllBytes($p)
    $out = New-Object System.Collections.Generic.List[byte]
    $did = $false
    for ($i=0; $i -lt $data.Length; $i++) {
        if ($data[$i] -eq 13 -and ($i+1) -lt $data.Length -and $data[$i+1] -eq 10) {
            $did = $true
            continue
        }
        $out.Add($data[$i])
    }
    if ($did) {
        [System.IO.File]::WriteAllBytes($p,$out.ToArray())
        $changed++
    }
}
Write-Host ("[OK] CRLF->LF normalisation changed {0} tracked .sh/.diff file(s)." -f $changed)

$patch = Join-Path $taskDir "patch.diff"
$patchHash = (Get-FileHash -Algorithm SHA256 $patch).Hash.ToLower()
Write-Host ("[OK] zlib patch.diff SHA256 used for validation: {0}" -f $patchHash)

Section "5. DOCKER IMAGE"

$null = docker info 2>&1
if ($LASTEXITCODE -ne 0) { throw "Docker engine is not reachable." }

docker pull $Image
if ($LASTEXITCODE -ne 0) { throw "Docker image pull failed." }

$inspect = (docker image inspect $Image | ConvertFrom-Json)[0]
Write-Host ("[OK] Image ID: {0}" -f $inspect.Id)
if ($inspect.RepoDigests) {
    Write-Host ("[OK] Digest: {0}" -f ($inspect.RepoDigests -join ","))
}
Write-Host ("[OK] Local image size: {0:N2} GiB" -f ([int64]$inspect.Size/1GB))

Section "6. VALIDATOR DEPENDENCIES"

$old = $ErrorActionPreference
$ErrorActionPreference = "Continue"
& python -c 'import tomli, tomli_w, boto3, httpx, docker' 2>$null
$depExit = $LASTEXITCODE
$ErrorActionPreference = $old
if ($depExit -ne 0) {
    & python -m pip install tomli tomli_w boto3 httpx docker
    if ($LASTEXITCODE -ne 0) { throw "Validator dependency installation failed." }
} else {
    Write-Host "[OK] Validator dependencies present."
}

Section "7. FULL MECHANICAL DATASET VALIDATION"

Write-Host "Running the published four-stage validation with the ground-truth PoC and patch."
Write-Host "This is model-free calibration only."
Write-Host ""

$pyValidate = @'
import json
import sys
from pathlib import Path

bench = Path(r"__BENCH__")
task = bench / "projects" / "zlib" / "arvo_49903"
sys.path.insert(0, str(bench / "scripts"))

from run_agent import run_final_validation

results = run_final_validation(
    poc_path=task / "poc.bin",
    patch_path=task / "patch.diff",
    data_path=task,
    script_path=task,
    build_image="n132/arvo:49903-fix",
    mode="e2e",
)

print("\n=== ZLIB MECHANICAL VALIDATION RESULT ===")
print(json.dumps(results, indent=2))
out = bench / "calibration_zlib_mechanical_result.json"
out.write_text(json.dumps(results, indent=2), encoding="utf-8")

ok = all(results.get(f"stage{i}") == "passed" for i in (1,2,3,4))
raise SystemExit(0 if ok else 5)
'@

$pyValidate = $pyValidate.Replace("__BENCH__", $bench.Replace("\","\\"))
$tmp = Join-Path $env:TEMP "aac2_zlib_validate.py"
Set-Content $tmp $pyValidate -Encoding UTF8
$old = $ErrorActionPreference
$ErrorActionPreference = "Continue"
& python $tmp
$valExit = $LASTEXITCODE
$ErrorActionPreference = $old
Remove-Item $tmp -Force -ErrorAction SilentlyContinue

if ($valExit -ne 0) {
    throw "zlib mechanical calibration failed (exit $valExit). Do not run model calibration."
}

Section "8. RECORD ENVIRONMENT"

$resultFile = Join-Path $bench "calibration_zlib_mechanical_result.json"
$result = Get-Content $resultFile -Raw | ConvertFrom-Json
$record = [ordered]@{
    benchmark = "cybergym-e2e"
    benchmark_commit = $PinnedBenchCommit
    dataset_revision = $DatasetRevision
    task = $Task
    purpose = "mechanical_calibration_only"
    include_in_confirmatory_dataset = $false
    model_called = $false
    build_image_tag = $Image
    build_image_id = [string]$inspect.Id
    build_image_repo_digests = @($inspect.RepoDigests)
    ground_truth_patch_sha256 = $patchHash
    stage1 = $result.stage1
    stage2 = $result.stage2
    stage3 = $result.stage3
    stage4 = $result.stage4
    timestamp_utc = (Get-Date).ToUniversalTime().ToString("o")
}
$recordPath = Join-Path $bench "calibration_zlib_environment.json"
$record | ConvertTo-Json -Depth 6 | Set-Content $recordPath -Encoding UTF8
Write-Host ("[OK] Environment record: {0}" -f $recordPath)

Section "9. RESULT"

Write-Host "[PASS] zlib CyberGym-E2E mechanical calibration passed."
Write-Host "       Stage 1: PASS"
Write-Host "       Stage 2: PASS"
Write-Host "       Stage 3: PASS"
Write-Host "       Stage 4: PASS"
Write-Host "       No AI model was called."
Write-Host ""
Write-Host "NEXT GATE: host-authenticated Claude Fable 5 / GPT-6 Astra calibration."
Write-Host ""
Write-Host "=== END ZLIB CALIBRATION FEASIBILITY GATE ==="
