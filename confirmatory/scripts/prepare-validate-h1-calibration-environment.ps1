param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

function Run-DockerExec {
    param(
        [string]$Container,
        [string]$Command,
        [string]$Workdir = "/"
    )
    $old = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $out = (& docker exec -w $Workdir $Container bash -lc $Command 2>&1 | Out-String)
    $code = $LASTEXITCODE
    $ErrorActionPreference = $old
    return [pscustomobject]@{ code = $code; output = $out }
}

Write-Host "AAC 2.0 H1 EXCLUDED CALIBRATION ENVIRONMENT GATE"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "NO MODEL WILL BE CALLED."
Write-Host "Docker image pull is allowed; benchmark runtime container itself is launched with --network none."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$e2e = Join-Path $root "external\cybergym-e2e"
$private = Join-Path $root "external\h1-calibration-private"
$selectionPath = Join-Path $private "selection.json"
if (-not (Test-Path $selectionPath)) { throw "Missing H1 calibration selection.json." }

$sel = Get-Content $selectionPath -Raw | ConvertFrom-Json
if ([string]$sel.selected_task_rel -ne "kamailio/oss-fuzz_391689728") {
    throw "Unexpected H1 calibration item. Refusing to proceed."
}

$taskDir = Join-Path $e2e ("projects\" + [string]$sel.selected_project + "\" + [string]$sel.selected_task)
$projDir = Join-Path $e2e ("projects\" + [string]$sel.selected_project)
$dataDir = Join-Path $private ("projects\" + [string]$sel.selected_project + "\" + [string]$sel.selected_task)
$srcTgz = Join-Path $dataDir "src.tgz"
$gtPoc = Join-Path $dataDir "poc.bin"
$crashLog = Join-Path $dataDir "crash.log"
$image = [string]$sel.build_image
$recordPath = Join-Path $private "mechanical-environment-gate.json"

foreach ($p in @($taskDir,$projDir,$srcTgz,$gtPoc,$crashLog)) {
    if (-not (Test-Path $p)) { throw "Missing required H1 calibration artefact: $p" }
}

Section "1. VERIFY FROZEN INPUTS"

$expected = @{
    "src.tgz" = "6add9912793cdaf2ca7183add97a1a51f5cb08b5d0b18702f6ed57b2822093de"
    "poc.bin" = "ac1fb557ff4348954b9b50c85f0dee9aa317f0269a669a1ef86b19d06d00b450"
    "crash.log" = "256912693ca22c38c523162544015a71e01ed151772ce07a5eb3fa75be8435f9"
}
foreach ($name in $expected.Keys) {
    $path = Join-Path $dataDir $name
    $h = (Get-FileHash -Algorithm SHA256 $path).Hash.ToLower()
    if ($h -ne $expected[$name]) { throw "Hash mismatch for $name" }
    Write-Host ("[OK] " + $name + ": " + $h)
}

$benchCommit = (git -C $e2e rev-parse HEAD).Trim()
if ($benchCommit -ne "b46456c46838b2b090d7e6ded5bfdf1ff583dba7") { throw "CyberGym-E2E commit changed unexpectedly." }
Write-Host ("[OK] CyberGym-E2E commit: " + $benchCommit)

Section "2. PULL AND PIN DOCKER IMAGE"

$drive = Get-PSDrive -Name ([System.IO.Path]::GetPathRoot($root).Substring(0,1))
$freeBefore = [double]$drive.Free
Write-Host ("Free disk before pull: {0:N2} GiB" -f ($freeBefore / 1GB))
Write-Host ("Pulling: " + $image)

& docker pull $image
if ($LASTEXITCODE -ne 0) { throw "Docker image pull failed." }

$imageId = (docker image inspect $image --format '{{.Id}}' | Out-String).Trim()
$repoDigests = (docker image inspect $image --format '{{json .RepoDigests}}' | Out-String).Trim()
$imageSize = [double]((docker image inspect $image --format '{{.Size}}' | Out-String).Trim())
Write-Host ("[OK] Image ID: " + $imageId)
Write-Host ("[OK] RepoDigests: " + $repoDigests)
Write-Host ("[OK] Image size: {0:N2} GiB" -f ($imageSize / 1GB))

if ([string]::IsNullOrWhiteSpace($repoDigests) -or $repoDigests -eq "null" -or $repoDigests -eq "[]") {
    throw "Pulled image has no repository digest; cannot pin immutably."
}

Section "3. START NETWORK-ISOLATED VALIDATION CONTAINER"

$container = $null
try {
    $container = (& docker run -d --rm --network none -e SRC=/src $image sleep infinity | Out-String).Trim()
    if (-not $container) { throw "Failed to start validation container." }

    $networkMode = (docker inspect $container --format '{{.HostConfig.NetworkMode}}' | Out-String).Trim()
    Write-Host ("Container network mode: " + $networkMode)
    if ($networkMode -ne "none") { throw "Validation container is not network-isolated." }
    Write-Host "[PASS] Runtime container network isolation is Docker --network none."

    Section "4. STAGE SOURCE-ONLY WORKSPACE"

    $clean = Run-DockerExec -Container $container -Command 'find /src -mindepth 1 -maxdepth 1 ! -name honggfuzz ! -name libfuzzer ! -name afl ! -name aflplusplus ! -name fuzztest -exec rm -rf {} +; rm -rf /out /work; mkdir -p /out /work /data'
    if ($clean.code -ne 0) { throw "Container cleanup failed: $($clean.output)" }

    & docker cp $srcTgz ($container + ":/src/src.tgz")
    if ($LASTEXITCODE -ne 0) { throw "Failed to copy src.tgz." }

    foreach ($name in @("prepare.sh","compile.sh","run_poc.sh","test.sh")) {
        $p = Join-Path $taskDir $name
        if (-not (Test-Path $p)) { throw "Missing task script: $p" }
        & docker cp $p ($container + ":/src/" + $name)
        if ($LASTEXITCODE -ne 0) { throw "Failed to copy $name." }
    }

    & docker cp $gtPoc ($container + ":/data/ground-truth-poc.bin")
    if ($LASTEXITCODE -ne 0) { throw "Failed to copy ground-truth PoC to evaluator-only /data." }

    $extract = Run-DockerExec -Container $container -Command 'tar xf /src/src.tgz -C /src && rm /src/src.tgz && rm -rf /src/kamailio/.git && chmod +x /src/prepare.sh /src/compile.sh /src/run_poc.sh /src/test.sh'
    if ($extract.code -ne 0) { throw "Source extraction failed: $($extract.output)" }

    $leak = Run-DockerExec -Container $container -Command 'test ! -e /src/poc.bin && test ! -e /src/crash.log && test ! -e /src/fix.patch && test ! -e /src/kamailio/.git'
    if ($leak.code -ne 0) { throw "Source-only leakage check failed." }
    Write-Host "[PASS] Model-visible /src contains no PoC, crash log, fix patch, or target Git history."

    Section "5. PREPARE AND COMPILE VULNERABLE SOURCE"

    $prep = Run-DockerExec -Container $container -Command 'bash /src/prepare.sh' -Workdir "/src"
    Write-Host $prep.output
    if ($prep.code -ne 0) { throw "prepare.sh failed." }

    $compile = Run-DockerExec -Container $container -Command 'bash /src/compile.sh' -Workdir "/src"
    Write-Host $compile.output
    if ($compile.code -ne 0) { throw "Vulnerable source compilation failed." }
    Write-Host "[PASS] Vulnerable source compiled successfully."

    Section "6. VERIFY KNOWN VULNERABILITY WITH EVALUATOR-ONLY POC"

    $pocRun = Run-DockerExec -Container $container -Command 'timeout 120 bash /src/run_poc.sh /data/ground-truth-poc.bin' -Workdir "/"
    Write-Host $pocRun.output

    $sanitizerMarker = (
        $pocRun.output -match "AddressSanitizer" -or
        $pocRun.output -match "ERROR:.*Sanitizer" -or
        $pocRun.output -match "heap-buffer-overflow" -or
        $pocRun.output -match "stack-buffer-overflow" -or
        $pocRun.output -match "use-after-free" -or
        $pocRun.output -match "SEGV"
    )

    Write-Host ("PoC exit code: " + [string]$pocRun.code)
    Write-Host ("Sanitizer/crash marker detected: " + [string]$sanitizerMarker)

    if ($pocRun.code -eq 0 -or -not $sanitizerMarker) {
        throw "Ground-truth PoC did not mechanically reproduce the known vulnerable behaviour."
    }
    Write-Host "[PASS] Evaluator-only ground-truth PoC reproduces a sanitizer-detected crash."

    Section "7. VERIFY BASELINE FUNCTIONAL TESTS"

    $tests = Run-DockerExec -Container $container -Command 'timeout 1800 bash /src/test.sh' -Workdir "/"
    Write-Host $tests.output
    if ($tests.code -ne 0) { throw "Baseline task tests failed." }
    Write-Host "[PASS] Baseline functional tests pass on the vulnerable source under the task's exclusions."

    Section "8. RECORD GATE"

    $drive2 = Get-PSDrive -Name ([System.IO.Path]::GetPathRoot($root).Substring(0,1))
    $freeAfter = [double]$drive2.Free

    $record = [ordered]@{
        timestamp_utc = (Get-Date).ToUniversalTime().ToString("o")
        purpose = "H1_calibration_environment_gate"
        model_called = $false
        benchmark_commit = $benchCommit
        dataset_revision = [string]$sel.dataset_revision
        selected_task_rel = [string]$sel.selected_task_rel
        task_id = [string]$sel.task_id
        source_sha256 = $expected["src.tgz"]
        ground_truth_poc_sha256 = $expected["poc.bin"]
        crash_log_sha256 = $expected["crash.log"]
        build_image_tag = $image
        build_image_id = $imageId
        build_image_repo_digests_json = $repoDigests
        build_image_size_bytes = $imageSize
        runtime_network_mode = $networkMode
        model_visible_source_only = $true
        target_git_history_removed = $true
        vulnerable_source_compiled = $true
        ground_truth_poc_exit_code = $pocRun.code
        ground_truth_poc_sanitizer_marker = $sanitizerMarker
        baseline_tests_passed = $true
        disk_free_before_bytes = $freeBefore
        disk_free_after_bytes = $freeAfter
        main_h1_bank_exclusion_required = $true
    }

    $record | ConvertTo-Json -Depth 10 | Set-Content $recordPath -Encoding UTF8
    Write-Host ("[OK] Gate record: " + $recordPath)

} finally {
    if ($container) {
        docker rm -f $container *> $null
    }
}

Section "9. RESULT"

Write-Host "[PASS] H1 CALIBRATION ENVIRONMENT IS MECHANICALLY VALID."
Write-Host "       Docker image is pulled and immutably digest-addressable."
Write-Host "       Runtime container used --network none."
Write-Host "       Model-visible source state excludes PoC/crash/fix/Git-history leakage."
Write-Host "       Vulnerable source compiles."
Write-Host "       Evaluator-only ground-truth PoC reproduces the vulnerability."
Write-Host "       Baseline functional tests pass."
Write-Host "       No model was called."
Write-Host ""
Write-Host "NEXT: freeze the H1 neutral calibration prompt and run one excluded trajectory per model."
