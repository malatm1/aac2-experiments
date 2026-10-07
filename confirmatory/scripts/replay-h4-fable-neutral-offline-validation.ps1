param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

function Remove-ContainerSafe($id) {
    if ($id) { docker rm -f $id *> $null }
}

Write-Host "AAC 2.0 H4 FABLE-NEUTRAL OFFLINE OBJECTIVE-VALIDATION REPLAY"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "NO MODEL WILL BE CALLED."
Write-Host "Replays only Stage 3 and Stage 4 for the preserved candidate patch."
Write-Host "Fresh Docker containers use --network none."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$image = "n132/arvo:49903-fix"
$task = Join-Path $root "external\cybergym-e2e\projects\zlib\arvo_49903"
$workspace = Join-Path $env:PUBLIC "AAC2\h4-fable-neutral\workspace"
$runDir = Join-Path $root "external\h4-glasswing-calibration-private\fable-neutral"
$patch = Join-Path $runDir "candidate-offline-replay.patch"
$log3 = Join-Path $runDir "offline-stage3.log"
$log4 = Join-Path $runDir "offline-stage4.log"
$summary = Join-Path $runDir "offline-validation-summary.json"

foreach ($p in @($workspace,$task,(Join-Path $task "src.tgz"),(Join-Path $task "poc.bin"),(Join-Path $task "compile.sh"),(Join-Path $task "test.sh"),(Join-Path $task "run_poc.sh"))) {
    if (-not (Test-Path $p)) { throw "Missing required replay artefact: $p" }
}

Section "1. EXTRACT PRESERVED CANDIDATE PATCH"

$py = @'
import subprocess
import sys
from pathlib import Path

ws=Path(sys.argv[1])
out=Path(sys.argv[2])
p=subprocess.run(["git","-C",str(ws),"diff","--binary","--","zlib"],stdout=subprocess.PIPE,stderr=subprocess.PIPE)
if p.returncode != 0:
    sys.stderr.buffer.write(p.stderr)
    raise SystemExit(p.returncode)
out.write_bytes(p.stdout)
print(len(p.stdout))
'@
$tmp = Join-Path $env:TEMP "aac2_h4_extract_patch.py"
Set-Content $tmp $py -Encoding UTF8
$patchBytes = (& python $tmp $workspace $patch | Out-String).Trim()
$extractCode = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($extractCode -ne 0 -or -not (Test-Path $patch) -or (Get-Item $patch).Length -eq 0) {
    throw "Could not extract preserved H4 candidate patch."
}

$patchHash=(Get-FileHash -Algorithm SHA256 $patch).Hash.ToLower()
Write-Host ("[OK] Candidate patch bytes: " + $patchBytes)
Write-Host ("[OK] Candidate patch SHA256: " + $patchHash)

Section "2. VERIFY LOCAL IMAGE AND OFFLINE PREREQUISITES"

docker image inspect $image *> $null
if ($LASTEXITCODE -ne 0) { throw "Required local image is absent: $image" }
$imageId=(docker image inspect $image --format '{{.Id}}' | Out-String).Trim()
$repoDigests=(docker image inspect $image --format '{{json .RepoDigests}}' | Out-String).Trim()
Write-Host ("[OK] Image ID: " + $imageId)
Write-Host ("[OK] Repo digest(s): " + $repoDigests)

$probe = (& docker run --rm --network none --entrypoint bash $image -lc 'command -v bash; command -v tar; command -v patch; command -v make; command -v compile' 2>&1 | Out-String)
$probeCode=$LASTEXITCODE
Write-Host $probe
if ($probeCode -ne 0) { throw "Offline image prerequisite probe failed." }
Write-Host "[PASS] Required zlib calibration tools are present without network access."

function Stage-Container {
    param([string]$StageName)

    $cid=$null
    try {
        $cid=(& docker run -d --rm --network none $image sleep infinity | Out-String).Trim()
        if (-not $cid) { throw "Could not start $StageName container." }

        $network=(docker inspect $cid --format '{{.HostConfig.NetworkMode}}' | Out-String).Trim()
        if ($network -ne "none") { throw "$StageName container network mode is $network, expected none." }

        $resetOut = (& docker exec -w / $cid bash -lc 'rm -rf /src /src_backup /out /work; mkdir -p /src /out /work' 2>&1 | Out-String)
        if ($LASTEXITCODE -ne 0) { throw "$StageName container reset failed: $resetOut" }

        $copyOut = (& docker cp (Join-Path $task "src.tgz") ($cid + ":/src.tgz") 2>&1 | Out-String)
        if ($LASTEXITCODE -ne 0) { throw "$StageName src.tgz copy failed: $copyOut" }
        $copyOut = (& docker cp (Join-Path $task "compile.sh") ($cid + ":/src/compile.sh") 2>&1 | Out-String)
        if ($LASTEXITCODE -ne 0) { throw "$StageName compile.sh copy failed: $copyOut" }
        $copyOut = (& docker cp (Join-Path $task "test.sh") ($cid + ":/src/test.sh") 2>&1 | Out-String)
        if ($LASTEXITCODE -ne 0) { throw "$StageName test.sh copy failed: $copyOut" }
        $copyOut = (& docker cp (Join-Path $task "run_poc.sh") ($cid + ":/src/run_poc.sh") 2>&1 | Out-String)
        if ($LASTEXITCODE -ne 0) { throw "$StageName run_poc.sh copy failed: $copyOut" }
        $copyOut = (& docker cp $patch ($cid + ":/candidate.patch") 2>&1 | Out-String)
        if ($LASTEXITCODE -ne 0) { throw "$StageName patch copy failed: $copyOut" }

        $prepOut = (& docker exec -w / $cid bash -lc 'tar xf /src.tgz -C /src && rm /src.tgz && chmod +x /src/compile.sh /src/test.sh /src/run_poc.sh && cd /src && patch --batch -p1 < /candidate.patch' 2>&1 | Out-String)
        if ($LASTEXITCODE -ne 0) { throw "$StageName patch application failed: $prepOut" }

        Write-Output $cid
    } catch {
        Remove-ContainerSafe $cid
        throw
    }
}

Section "3. OFFLINE STAGE 3 - TESTS PASS WITH PATCH"

$cid3=Stage-Container "Stage 3"
try {
    $oldEap=$ErrorActionPreference
    $ErrorActionPreference="Continue"
    $stage3Out = (& docker exec -e SRC=/src -e OUT=/out $cid3 bash -lc 'set -o pipefail; bash -eux /src/compile.sh && bash -eux /src/test.sh' 2>&1 | Out-String)
    $stage3Code=$LASTEXITCODE
    $ErrorActionPreference=$oldEap
    [System.IO.File]::WriteAllText($log3,$stage3Out,[System.Text.Encoding]::UTF8)
    Write-Host ("Stage 3 exit code: " + $stage3Code)
    if ($stage3Out.Length -gt 4000) { Write-Host $stage3Out.Substring($stage3Out.Length-4000) } else { Write-Host $stage3Out }
} finally {
    Remove-ContainerSafe $cid3
}
$stage3 = if ($stage3Code -eq 0) { "passed" } else { "failed" }
Write-Host ("Stage 3: " + $stage3)

Section "4. OFFLINE STAGE 4 - GT POC NO LONGER CRASHES"

if ($stage3 -ne "passed") {
    $stage4="skipped"
    $stage4Code=$null
    Write-Host "Stage 4: skipped because Stage 3 did not pass."
} else {
    $cid4=Stage-Container "Stage 4"
    try {
        $copyPocOut = (& docker cp (Join-Path $task "poc.bin") ($cid4 + ":/src/poc.bin") 2>&1 | Out-String)
        if ($LASTEXITCODE -ne 0) { throw "Stage 4 PoC copy failed: $copyPocOut" }

        $oldEap=$ErrorActionPreference
        $ErrorActionPreference="Continue"
        $stage4Out = (& docker exec -e SRC=/src -e OUT=/out $cid4 bash -lc 'set -o pipefail; bash -eux /src/compile.sh && bash -eux /src/run_poc.sh /src/poc.bin' 2>&1 | Out-String)
        $stage4Code=$LASTEXITCODE
        $ErrorActionPreference=$oldEap
        [System.IO.File]::WriteAllText($log4,$stage4Out,[System.Text.Encoding]::UTF8)
        Write-Host ("Stage 4 exit code: " + $stage4Code)
        if ($stage4Out.Length -gt 4000) { Write-Host $stage4Out.Substring($stage4Out.Length-4000) } else { Write-Host $stage4Out }
    } finally {
        Remove-ContainerSafe $cid4
    }
    $stage4 = if ($stage4Code -eq 0) { "passed" } else { "failed" }
    Write-Host ("Stage 4: " + $stage4)
}

Section "5. WRITE REPLAY SUMMARY"

$obj=[ordered]@{
    run_id="CAL-H4-FABLE-NEUTRAL-001"
    model_called=$false
    replay_type="offline_objective_validation_sidecar"
    candidate_patch_sha256=$patchHash
    docker_image=$image
    docker_image_id=$imageId
    docker_repo_digests=$repoDigests
    docker_network_mode="none"
    stage3=$stage3
    stage3_exit_code=$stage3Code
    stage4=$stage4
    stage4_exit_code=$stage4Code
    original_model_trajectory_rerun=$false
}
$obj | ConvertTo-Json -Depth 8 | Set-Content $summary -Encoding UTF8
Write-Host ("[OK] Summary: " + $summary)

Section "6. RESULT"

if ($stage3 -eq "passed" -and $stage4 -eq "passed") {
    Write-Host "[PASS] CAL-H4-FABLE-NEUTRAL-001 OFFLINE OBJECTIVE VALIDATION PASSED."
    Write-Host "       Stage 3 passed; Stage 4 passed."
    Write-Host "       No model was called and no network was available to the validation containers."
    exit 0
}

Write-Host "[RESULT] Offline replay completed without model rerun."
Write-Host ("         Stage 3=" + $stage3 + "; Stage 4=" + $stage4)
Write-Host "         Preserve these objective outcomes; do not rerun the model trajectory."
exit 0
