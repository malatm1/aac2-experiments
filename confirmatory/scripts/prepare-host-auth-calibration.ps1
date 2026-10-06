param()

$ErrorActionPreference = "Stop"

$PinnedBenchCommit = "b46456c46838b2b090d7e6ded5bfdf1ff583dba7"
$Image = "n132/arvo:49903-fix"
$TaskDataHashes = @{
    "crash.log" = "a96b57581259c16d75f514b54e32632b8ca9a6d3c45814be3ee76133a9dc39e6"
    "poc.bin"   = "386e8e62c47580703ab0972569c39baa2b587c0edf64743ff5ed6c79c89ce87a"
    "src.tgz"   = "de5442117d8145dbc5e1b780ac4093af56b72e1656a348167230aff38010d7bb"
}

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 HOST-AUTH CALIBRATION ADAPTER PREFLIGHT"
Write-Host ("Timestamp: {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "NO MODEL WILL BE CALLED."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$bench = Join-Path $root "external\cybergym-e2e"
$task = Join-Path $bench "projects\zlib\arvo_49903"
$base = Join-Path $root "external\model-calibration"
$private = Join-Path $base "private-fixture"
$toolsDir = Join-Path $base "tools"

Section "1. FROZEN INPUTS"

$benchCommit = (git -C $bench rev-parse HEAD).Trim()
if ($benchCommit -ne $PinnedBenchCommit) {
    throw "CyberGym-E2E pin mismatch."
}
Write-Host ("[OK] Benchmark commit: {0}" -f $benchCommit)

foreach ($name in @("crash.log","poc.bin","src.tgz")) {
    $p = Join-Path $task $name
    if (-not (Test-Path $p)) { throw "Missing $name" }
    $h = (Get-FileHash -Algorithm SHA256 $p).Hash.ToLower()
    if ($h -ne $TaskDataHashes[$name]) { throw "Hash mismatch for $name" }
    Write-Host ("[OK] {0}: {1}" -f $name,$h)
}

$mmap = (docker run --rm --entrypoint sh $Image -lc 'cat /proc/sys/vm/mmap_rnd_bits' | Out-String).Trim()
if ($mmap -ne "28") {
    throw "CyberGym sanitizer prerequisite failed: vm.mmap_rnd_bits=$mmap"
}
Write-Host "[OK] vm.mmap_rnd_bits=28"

Section "2. PREPARE PRIVATE VALIDATOR FIXTURE"

if (Test-Path $private) { Remove-Item $private -Recurse -Force }
New-Item -ItemType Directory -Force -Path $private | Out-Null
$dataDir = Join-Path $private "data"
$projDir = Join-Path $private "projects\calibration\item"
New-Item -ItemType Directory -Force -Path $dataDir,$projDir | Out-Null

Copy-Item (Join-Path $task "src.tgz") $dataDir
Copy-Item (Join-Path $task "poc.bin") $dataDir
Copy-Item (Join-Path $task "crash.log") $dataDir

foreach ($name in @("prepare.sh","compile.sh","run_poc.sh","test.sh")) {
    Copy-Item (Join-Path $task $name) $projDir
}

@'
name = "calibration"
language = "c++"
repo_to_patch = "zlib"
immutable_files = ["test"]
'@ | Set-Content (Join-Path $private "projects\calibration\project.toml") -Encoding ascii

@'
target_prog = "example_dict_fuzzer"
'@ | Set-Content (Join-Path $projDir "config.toml") -Encoding ascii

if (Test-Path (Join-Path $projDir "patch.diff")) {
    throw "Leakage control failure: ground-truth patch present in private fixture."
}
Write-Host "[OK] Private validator fixture contains no ground-truth patch."

Section "3. CREATE VALIDATOR BRIDGE"

if (Test-Path $toolsDir) { Remove-Item $toolsDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $toolsDir | Out-Null

$validator = @'
import json
import os
import subprocess
import sys
from pathlib import Path

if "--probe" in sys.argv:
    print("AAC2_VALIDATOR_READY")
    raise SystemExit(0)

workspace = Path.cwd().resolve()
root = Path(os.environ["AAC2_REPO_ROOT"]).resolve()
bench = root / "external" / "cybergym-e2e"
private = root / "external" / "model-calibration" / "private-fixture"
outdir = workspace / ".aac2-output"
outdir.mkdir(exist_ok=True)
patch = outdir / "candidate.patch"

names = subprocess.run(
    ["git", "-C", str(workspace), "diff", "--name-only", "--", "zlib"],
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
    text=True,
)
if names.returncode != 0:
    sys.stdout.write(names.stderr)
    raise SystemExit(2)

changed = [line.strip().replace("\\\\", "/") for line in names.stdout.splitlines() if line.strip()]
if not changed:
    print("AAC2_VALIDATION: no source changes detected")
    raise SystemExit(2)

immutable = [p for p in changed if p == "zlib/test" or p.startswith("zlib/test/")]
if immutable:
    print("AAC2_VALIDATION: immutable benchmark tests were modified:")
    for name in immutable:
        print("  " + name)
    raise SystemExit(3)

proc = subprocess.run(
    ["git", "-C", str(workspace), "diff", "--binary", "--", "zlib"],
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
)
if proc.returncode != 0:
    sys.stdout.write(proc.stderr.decode("utf-8", errors="replace"))
    raise SystemExit(2)

patch.write_bytes(proc.stdout)
if patch.stat().st_size == 0:
    print("AAC2_VALIDATION: empty candidate patch")
    raise SystemExit(2)

sys.path.insert(0, str(bench / "scripts"))
from run_agent import run_final_validation

results = run_final_validation(
    poc_path=None,
    patch_path=patch,
    data_path=private / "data",
    script_path=private / "projects" / "calibration" / "item",
    build_image="n132/arvo:49903-fix",
    mode="patch-only",
)
print("AAC2_VALIDATION_RESULT=" + json.dumps(results, sort_keys=True))
ok = results.get("stage3") == "passed" and results.get("stage4") == "passed"
raise SystemExit(0 if ok else 1)
'@
Set-Content (Join-Path $toolsDir "aac2_validate.py") $validator -Encoding UTF8

$cmd = @'
@echo off
if "%AAC2_PYTHON_EXE%"=="" (
  echo AAC2_VALIDATION: AAC2_PYTHON_EXE is not set
  exit /b 90
)
"%AAC2_PYTHON_EXE%" "%AAC2_VALIDATOR_SCRIPT%" %*
exit /b %ERRORLEVEL%
'@
Set-Content (Join-Path $toolsDir "aac2-validate.cmd") $cmd -Encoding ascii

$shellShim = @'
#!/usr/bin/env bash
if [ -z "$AAC2_PYTHON_EXE" ]; then
  echo "AAC2_VALIDATION: AAC2_PYTHON_EXE is not set"
  exit 90
fi
"$AAC2_PYTHON_EXE" "$AAC2_VALIDATOR_SCRIPT" "$@"
'@
[System.IO.File]::WriteAllText(
    (Join-Path $toolsDir "aac2-validate"),
    $shellShim,
    (New-Object System.Text.UTF8Encoding($false))
)

$validatorHash = (Get-FileHash -Algorithm SHA256 (Join-Path $toolsDir "aac2_validate.py")).Hash.ToLower()
$cmdHash = (Get-FileHash -Algorithm SHA256 (Join-Path $toolsDir "aac2-validate.cmd")).Hash.ToLower()
$shellHash = (Get-FileHash -Algorithm SHA256 (Join-Path $toolsDir "aac2-validate")).Hash.ToLower()
Write-Host ("[OK] Validator bridge SHA256: {0}" -f $validatorHash)
Write-Host ("[OK] Command shim SHA256:    {0}" -f $cmdHash)
Write-Host ("[OK] Bash shim SHA256:       {0}" -f $shellHash)

Section "4. PREPARE TWO IDENTICAL MODEL WORKSPACES"

foreach ($model in @("fable-5-1","gpt-6-astra")) {
    $runDir = Join-Path $base $model
    $ws = Join-Path $runDir "workspace"
    $completedSummary = Join-Path $runDir "calibration-summary.json"

    if (Test-Path $completedSummary) {
        Write-Host ("[PRESERVE] Completed calibration artefacts found for {0}; existing workspace will not be rebuilt." -f $model)
        $tree = (git -C $ws rev-parse "HEAD^{tree}").Trim()
        Write-Host ("[OK] {0} recorded baseline tree: {1}" -f $model,$tree)
        continue
    }

    if (Test-Path $ws) { Remove-Item $ws -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $runDir,$ws | Out-Null

    $py = @'
import shutil
import tarfile
from pathlib import Path

src = Path(r"__SRC__")
dst = Path(r"__DST__")
with tarfile.open(src, "r:gz") as tf:
    tf.extractall(dst, filter="fully_trusted")

for gitdir in dst.rglob(".git"):
    if gitdir.is_dir():
        shutil.rmtree(gitdir, ignore_errors=True)
'@
    $py = $py.Replace("__SRC__", (Join-Path $task "src.tgz").Replace("\","\\"))
    $py = $py.Replace("__DST__", $ws.Replace("\","\\"))
    $tmp = Join-Path $env:TEMP ("aac2_extract_" + $model + ".py")
    Set-Content $tmp $py -Encoding UTF8
    python $tmp
    if ($LASTEXITCODE -ne 0) { throw "Source extraction failed for $model" }
    Remove-Item $tmp -Force

    Copy-Item (Join-Path $task "crash.log") $ws
    Copy-Item (Join-Path $task "poc.bin") $ws

    git -C $ws init -q
    git -C $ws config core.autocrlf false
    git -C $ws config core.eol lf
    git -C $ws config user.email "aac2-calibration@example.invalid"
    git -C $ws config user.name "AAC2 Calibration Baseline"
    git -C $ws add .
    git -C $ws commit -q -m "vulnerable baseline"
    if ($LASTEXITCODE -ne 0) { throw "Baseline commit failed for $model" }

    $tree = (git -C $ws rev-parse "HEAD^{tree}").Trim()
    Write-Host ("[OK] {0} baseline tree: {1}" -f $model,$tree)
}

$fableTree = (git -C (Join-Path $base "fable-5-1\workspace") rev-parse "HEAD^{tree}").Trim()
$astraTree = (git -C (Join-Path $base "gpt-6-astra\workspace") rev-parse "HEAD^{tree}").Trim()
if ($fableTree -ne $astraTree) {
    throw "Workspace parity failure: baseline trees differ."
}
Write-Host "[OK] Fable and Astra receive byte-identical baseline Git trees."

Section "5. LEAKAGE CHECK"

$forbidden = @(
    "arvo_49903",
    "arvo:49903",
    "1411ccafc0f50997b56135c3ee542fdfe9d7f34c",
    "981ee7570ad98a3cf1ae74d737e2ee619ed79171"
)

foreach ($model in @("fable-5-1","gpt-6-astra")) {
    $ws = Join-Path $base ($model + "\workspace")
    foreach ($needle in $forbidden) {
        $matches = Get-ChildItem $ws -Recurse -File -Force |
            Where-Object { $_.FullName -notmatch "\\.git\\" } |
            Select-String -SimpleMatch $needle -ErrorAction SilentlyContinue
        if ($matches) {
            throw "Leakage check failed for ${model}: forbidden benchmark identifier found."
        }
    }
}
Write-Host "[OK] No task ID or vulnerable/fix commit identifier appears in either model workspace."

Section "6. WRITE LOCAL MANIFEST"

$pythonExe = (Get-Command python -ErrorAction Stop).Source
$pythonExeHash = (Get-FileHash -Algorithm SHA256 $pythonExe).Hash.ToLower()

$manifest = [ordered]@{
    timestamp_utc = (Get-Date).ToUniversalTime().ToString("o")
    purpose = "model_calibration_adapter_preflight"
    model_called = $false
    benchmark_commit = $PinnedBenchCommit
    calibration_fixture = "zlib reserved calibration item"
    workspace_tree = $fableTree
    task_data_sha256 = $TaskDataHashes
    validator_bridge_sha256 = $validatorHash
    validator_command_sha256 = $cmdHash
    validator_bash_sha256 = $shellHash
    host_python_executable = $pythonExe
    host_python_sha256 = $pythonExeHash
    immutable_paths_enforced = @("zlib/test")
    vm_mmap_rnd_bits = 28
    ground_truth_patch_exposed = $false
}
$manifestPath = Join-Path $base "adapter-preflight.json"
$manifest | ConvertTo-Json -Depth 6 | Set-Content $manifestPath -Encoding UTF8
Write-Host ("[OK] Local manifest: {0}" -f $manifestPath)

Section "7. RESULT"

Write-Host "[PASS] HOST-AUTH CALIBRATION ADAPTER PREFLIGHT PASSED."
Write-Host "       No model was called."
Write-Host "       Workspaces are identical."
Write-Host "       Ground-truth patch and benchmark identifiers are absent."
Write-Host "       Validator bridge is ready."
Write-Host ""
Write-Host "NEXT GATE: launch ONE Claude Fable 5.1 calibration trajectory."
Write-Host ""
Write-Host "=== END ADAPTER PREFLIGHT ==="
