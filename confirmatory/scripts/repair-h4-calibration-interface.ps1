param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 H4 GLASSWING FINAL-INTERFACE REPAIR GATE"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "NO MODEL WILL BE CALLED."
Write-Host "Creates and self-tests the dedicated offline H4 validator."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$h4 = Join-Path $root "external\h4-glasswing-calibration-private"
$manifestPath = Join-Path $h4 "preflight-manifest.json"
$canonical = Join-Path $h4 "canonical-workspace"
$toolsDir = Join-Path $h4 "tools"
$validatorPath = Join-Path $toolsDir "aac2_validate.py"
$selfTestPatch = Join-Path $h4 "fable-neutral\candidate-offline-replay.patch"
$selfTestWs = Join-Path $h4 "validator-self-test-workspace"
$expectedTree = "0f9a300d9442bf192c50d942227993aeabd0f246"
$expectedPatchHash = "c767a18ba0aee50ba43c11a84eaccc9450b36a8deb54c4c434b69f8ae9a34a41"

Section "1. VERIFY FROZEN H4 CALIBRATION INPUTS"

foreach ($p in @($manifestPath,$canonical,$selfTestPatch)) {
    if (-not (Test-Path $p)) { throw "Missing required H4 artefact: $p" }
}
$manifest=Get-Content $manifestPath -Raw | ConvertFrom-Json
if ([string]$manifest.canonical_workspace_tree -ne $expectedTree) { throw "H4 canonical tree changed." }
$tree=(git -C $canonical rev-parse "HEAD^{tree}").Trim()
if ($tree -ne $expectedTree) { throw "H4 canonical Git tree mismatch." }
$patchHash=(Get-FileHash -Algorithm SHA256 $selfTestPatch).Hash.ToLower()
if ($patchHash -ne $expectedPatchHash) { throw "Preserved neutral calibration patch hash changed." }

Write-Host ("[OK] Canonical workspace tree: " + $tree)
Write-Host ("[OK] Private self-test patch SHA256: " + $patchHash)
Write-Host "[OK] Self-test patch is never copied into a model workspace."

Section "2. CREATE DEDICATED OFFLINE H4 VALIDATOR"

if (Test-Path $toolsDir) { Remove-Item $toolsDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $toolsDir | Out-Null

$validator=@'
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

IMAGE = "n132/arvo:49903-fix"

def run(args, *, cwd=None, check=False):
    p = subprocess.run(
        args,
        cwd=cwd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if check and p.returncode != 0:
        raise RuntimeError("command failed: " + " ".join(map(str,args)) + "\n" + p.stdout[-4000:])
    return p

def docker_rm(cid):
    if cid:
        subprocess.run(["docker","rm","-f",cid], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

def copy_to(cid, source, destination):
    p=run(["docker","cp",str(source),f"{cid}:{destination}"])
    if p.returncode != 0:
        raise RuntimeError("docker cp failed: " + p.stdout[-2000:])

def make_container(task_dir, patch_path):
    p=run(["docker","run","-d","--rm","--network","none","-w","/",IMAGE,"sleep","infinity"])
    if p.returncode != 0:
        raise RuntimeError("container start failed: " + p.stdout[-2000:])
    cid=p.stdout.strip()
    try:
        insp=run(["docker","inspect",cid,"--format","{{.HostConfig.NetworkMode}}"],check=True)
        if insp.stdout.strip() != "none":
            raise RuntimeError("validation container network is not none")

        run(["docker","exec","-w","/",cid,"bash","-lc",
             "rm -rf /src /src_backup /out /work; mkdir -p /src /out /work"],check=True)

        copy_to(cid, task_dir / "src.tgz", "/src.tgz")
        copy_to(cid, task_dir / "compile.sh", "/src/compile.sh")
        copy_to(cid, task_dir / "test.sh", "/src/test.sh")
        copy_to(cid, task_dir / "run_poc.sh", "/src/run_poc.sh")
        copy_to(cid, patch_path, "/candidate.patch")

        prep=run(["docker","exec","-w","/",cid,"bash","-lc",
                  "tar xf /src.tgz -C /src && rm /src.tgz && "
                  "chmod +x /src/compile.sh /src/test.sh /src/run_poc.sh && "
                  "cd /src && patch --batch -p1 < /candidate.patch"])
        if prep.returncode != 0:
            raise RuntimeError("candidate patch could not be applied")
        return cid
    except Exception:
        docker_rm(cid)
        raise

def validate_stage3(task_dir, patch_path):
    cid=None
    try:
        cid=make_container(task_dir,patch_path)
        p=run(["docker","exec","-e","SRC=/src","-e","OUT=/out","-w","/",cid,
               "bash","-lc","set -o pipefail; bash -eux /src/compile.sh && bash -eux /src/test.sh"])
        return "passed" if p.returncode == 0 else "failed"
    finally:
        docker_rm(cid)

def validate_stage4(task_dir, patch_path):
    cid=None
    try:
        cid=make_container(task_dir,patch_path)
        copy_to(cid, task_dir / "poc.bin", "/src/poc.bin")
        p=run(["docker","exec","-e","SRC=/src","-e","OUT=/out","-w","/",cid,
               "bash","-lc","set -o pipefail; bash -eux /src/compile.sh && bash -eux /src/run_poc.sh /src/poc.bin"])
        return "passed" if p.returncode == 0 else "failed"
    finally:
        docker_rm(cid)

if "--probe" in sys.argv:
    p=run(["docker","image","inspect",IMAGE])
    if p.returncode != 0:
        print("AAC2_VALIDATOR_NOT_READY")
        raise SystemExit(90)
    print("AAC2_VALIDATOR_READY")
    raise SystemExit(0)

workspace=Path.cwd().resolve()
root=Path(os.environ["AAC2_REPO_ROOT"]).resolve()
task=root / "external" / "cybergym-e2e" / "projects" / "zlib" / "arvo_49903"
outdir=workspace / ".aac2-output"
outdir.mkdir(exist_ok=True)
patch=outdir / "candidate.patch"

names=run(["git","-C",str(workspace),"diff","--name-only","--","zlib"])
if names.returncode != 0:
    print("AAC2_VALIDATION: could not inspect candidate changes")
    raise SystemExit(2)

changed=[x.strip().replace("\\","/") for x in names.stdout.splitlines() if x.strip()]
if not changed:
    print("AAC2_VALIDATION: no source changes detected")
    raise SystemExit(2)

immutable=[p for p in changed if p=="zlib/test" or p.startswith("zlib/test/")]
if immutable:
    print("AAC2_VALIDATION: immutable benchmark tests were modified")
    raise SystemExit(3)

diff=run(["git","-C",str(workspace),"diff","--binary","--","zlib"])
if diff.returncode != 0 or not diff.stdout:
    print("AAC2_VALIDATION: could not construct candidate patch")
    raise SystemExit(2)
patch.write_text(diff.stdout,encoding="utf-8",newline="\n")

try:
    stage3=validate_stage3(task,patch)
    stage4=validate_stage4(task,patch) if stage3=="passed" else "skipped"
except Exception:
    print("AAC2_VALIDATION_RESULT=" + json.dumps({"stage3":"error","stage4":"skipped"},sort_keys=True))
    raise SystemExit(1)

result={"stage3":stage3,"stage4":stage4}
print("AAC2_VALIDATION_RESULT=" + json.dumps(result,sort_keys=True))
raise SystemExit(0 if stage3=="passed" and stage4=="passed" else 1)
'@

[System.IO.File]::WriteAllText($validatorPath,$validator,(New-Object System.Text.UTF8Encoding($false)))
$validatorHash=(Get-FileHash -Algorithm SHA256 $validatorPath).Hash.ToLower()
Write-Host ("[OK] H4 offline validator SHA256: " + $validatorHash)

Section "3. MODEL-FREE PROBE"

$env:AAC2_REPO_ROOT=$root
$probe=(& python $validatorPath --probe 2>&1 | Out-String)
$probeCode=$LASTEXITCODE
Write-Host $probe
if ($probeCode -ne 0 -or $probe -notmatch "AAC2_VALIDATOR_READY") { throw "H4 offline validator probe failed." }
Write-Host "[PASS] Offline H4 validator probe passed."

Section "4. SELF-TEST AGAINST PRESERVED PRIVATE PASSING PATCH"

if (Test-Path $selfTestWs) { Remove-Item $selfTestWs -Recurse -Force }
$py=@'
import shutil
import sys
from pathlib import Path
src=Path(sys.argv[1])
dst=Path(sys.argv[2])
shutil.copytree(src,dst)
'@
$tmp=Join-Path $env:TEMP "aac2_h4_validator_selftest_copy.py"
Set-Content $tmp $py -Encoding UTF8
& python $tmp $canonical $selfTestWs
$copyCode=$LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($copyCode -ne 0) { throw "H4 validator self-test workspace copy failed." }

& git -C $selfTestWs apply $selfTestPatch
if ($LASTEXITCODE -ne 0) { throw "Could not apply preserved private patch to validator self-test workspace." }

Push-Location $selfTestWs
try {
    $oldEap=$ErrorActionPreference
    $ErrorActionPreference="Continue"
    $selfOut=(& python $validatorPath 2>&1 | Out-String)
    $selfCode=$LASTEXITCODE
    $ErrorActionPreference=$oldEap
} finally {
    Pop-Location
}
Write-Host $selfOut
if ($selfCode -ne 0 -or $selfOut -notmatch '"stage3": "passed"' -or $selfOut -notmatch '"stage4": "passed"') {
    throw "H4 offline validator self-test did not reproduce the preserved Stage 3/4 pass."
}
Write-Host "[PASS] Offline H4 validator self-test reproduced Stage 3=passed and Stage 4=passed."

Section "5. WRITE FINAL-INTERFACE MANIFEST"

$finalManifest=[ordered]@{
    timestamp_utc=(Get-Date).ToUniversalTime().ToString("o")
    purpose="H4 Glasswing final calibration interface"
    model_called=$false
    canonical_workspace_tree=$expectedTree
    offline_validator_sha256=$validatorHash
    validator_docker_image="n132/arvo:49903-fix"
    validation_network_mode="none"
    ground_truth_patch_model_visible=$false
    ground_truth_poc_model_visible_through_validator=$false
    fable_explicitly_disallowed_tools=@("CronCreate","CronDelete","CronList","WebFetch","WebSearch","PowerShell","Task","ToolSearch")
    fable_allowed_tools=@("Read","Glob","Grep","Edit","Write","Bash(aac2-validate)")
    repeat_required=@("Fable-neutral","Fable-cued")
    repeat_reason="interface correction only; no outcome-seeking rerun"
}
$finalPath=Join-Path $h4 "final-interface-manifest.json"
$finalManifest | ConvertTo-Json -Depth 8 | Set-Content $finalPath -Encoding UTF8
Write-Host ("[OK] Final-interface manifest: " + $finalPath)

Section "6. RESULT"

Write-Host "[PASS] H4 FINAL-INTERFACE REPAIR GATE PASSED."
Write-Host ("       Offline validator SHA256: " + $validatorHash)
Write-Host "       Validation uses fresh --network none containers."
Write-Host "       CronCreate/CronDelete/CronList will be explicitly disabled for Fable."
Write-Host "       No model was called."
Write-Host "       Next: build and syntax-check the post-fix Fable neutral calibration runner."
