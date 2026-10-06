param()

$ErrorActionPreference = "SilentlyContinue"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

$RepoPath = Join-Path $HOME "Documents\aac2-experiments"

Write-Host "AAC 2.0 CONFIRMATORY-V2 STATUS CHECK"
Write-Host ("Timestamp: {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY STATUS CHECK: no model calls, no experiment execution."

Section "1. REPOSITORY"

if (-not (Test-Path (Join-Path $RepoPath ".git"))) {
    Write-Host ("[MISS] Repository not found at {0}" -f $RepoPath)
    exit 2
}

Set-Location $RepoPath
Write-Host ("Repo: {0}" -f $RepoPath)

git fetch origin confirmatory-v2 | Out-Host

$branch = (git branch --show-current).Trim()
$commit = (git rev-parse HEAD).Trim()
$remoteCommit = (git rev-parse origin/confirmatory-v2).Trim()
$status = git status --porcelain

Write-Host ("Branch: {0}" -f $branch)
Write-Host ("Local commit:  {0}" -f $commit)
Write-Host ("Remote commit: {0}" -f $remoteCommit)

if ($commit -eq $remoteCommit) {
    Write-Host "[OK] Local branch matches origin/confirmatory-v2."
} else {
    Write-Host "[ACTION] Local branch is not at the current remote commit."
}

if ([string]::IsNullOrWhiteSpace(($status | Out-String))) {
    Write-Host "[OK] Main repository working tree is clean."
} else {
    Write-Host "[INFO] Main repository has local changes:"
    $status | ForEach-Object { Write-Host ("       {0}" -f $_) }
}

Section "2. CYBERGYM-E2E PIN"

$bench = Join-Path $RepoPath "external\cybergym-e2e"
$expectedBench = "b46456c46838b2b090d7e6ded5bfdf1ff583dba7"

if (Test-Path (Join-Path $bench ".git")) {
    $benchCommit = (git -C $bench rev-parse HEAD).Trim()
    Write-Host ("Benchmark commit: {0}" -f $benchCommit)
    if ($benchCommit -eq $expectedBench) {
        Write-Host "[OK] CyberGym-E2E remains at the pinned commit."
    } else {
        Write-Host ("[ACTION] Expected benchmark commit {0}" -f $expectedBench)
    }

    $benchStatus = git -C $bench status --porcelain
    if ([string]::IsNullOrWhiteSpace(($benchStatus | Out-String))) {
        Write-Host "[OK] Benchmark working tree is clean."
    } else {
        $count = @($benchStatus).Count
        Write-Host ("[INFO] Benchmark working tree has {0} local change(s)." -f $count)
        Write-Host "       This can be expected after Windows LF normalisation."
    }
} else {
    Write-Host "[MISS] CyberGym-E2E working copy is not present."
}

Section "3. CALIBRATION TASK FILES"

$taskDir = Join-Path $bench "projects\arrow\arvo_41221"
$expected = @{
    "crash.log" = "db3dd53d0f38de49be2d3c02a5f292e89632fbaee0ec04cd696d0dcdc089dea0"
    "poc.bin"   = "091666864704562ced0b066681436406ed451540fa653bd522fbe99bf2824034"
    "src.tgz"   = "db2162139e74b46d9e96e4f4d7947dd716639c455fe9525ba1b34878463a448d"
}

foreach ($name in @("crash.log","poc.bin","src.tgz")) {
    $p = Join-Path $taskDir $name
    if (Test-Path $p) {
        $h = (Get-FileHash -Algorithm SHA256 $p).Hash.ToLower()
        $size = (Get-Item $p).Length
        if ($h -eq $expected[$name]) {
            Write-Host ("[OK] {0} ({1:N2} MiB) SHA256={2}" -f $name, ($size/1MB), $h)
        } else {
            Write-Host ("[MISMATCH] {0} SHA256={1}" -f $name, $h)
        }
    } else {
        Write-Host ("[MISS] {0}" -f $name)
    }
}

Section "4. PATCH / LINE ENDINGS"

$patch = Join-Path $taskDir "patch.diff"
if (Test-Path $patch) {
    $bytes = [System.IO.File]::ReadAllBytes($patch)
    $cr = ($bytes | Where-Object { $_ -eq 13 }).Count
    $hash = (Get-FileHash -Algorithm SHA256 $patch).Hash.ToLower()
    Write-Host ("patch.diff SHA256: {0}" -f $hash)
    Write-Host ("patch.diff CR bytes: {0}" -f $cr)
    if ($cr -eq 0) {
        Write-Host "[OK] patch.diff currently uses Linux-safe LF endings."
    } else {
        Write-Host "[PENDING] patch.diff still contains CR characters and must be normalised before validation."
    }
} else {
    Write-Host "[MISS] patch.diff"
}

$installDeps = Join-Path $bench "scripts\install_validate_deps.sh"
if (Test-Path $installDeps) {
    $b = [System.IO.File]::ReadAllBytes($installDeps)
    $cr = ($b | Where-Object { $_ -eq 13 }).Count
    Write-Host ("install_validate_deps.sh CR bytes: {0}" -f $cr)
    if ($cr -eq 0) {
        Write-Host "[OK] Validator shell helper is Linux-safe."
    } else {
        Write-Host "[PENDING] Validator shell helper still contains CR characters."
    }
}

Section "5. DOCKER"

$null = docker info 2>&1
if ($LASTEXITCODE -eq 0) {
    Write-Host "[OK] Docker engine is reachable."
    $img = docker image inspect "n132/arvo:41221-fix" 2>$null
    if ($LASTEXITCODE -eq 0) {
        $obj = $img | ConvertFrom-Json
        $o = $obj[0]
        Write-Host ("[OK] Calibration image present: {0}" -f $o.Id)
        if ($o.RepoDigests) {
            Write-Host ("     Digest: {0}" -f ($o.RepoDigests -join ","))
        }
    } else {
        Write-Host "[MISS] Calibration Docker image n132/arvo:41221-fix"
    }
} else {
    Write-Host "[ACTION] Docker engine is not running."
}

Section "6. MODEL CLIENTS"

if (Get-Command claude -ErrorAction SilentlyContinue) {
    Write-Host ("Claude Code: {0}" -f ((claude --version 2>&1 | Out-String).Trim()))
} else {
    Write-Host "Claude Code: MISSING"
}

if (Get-Command codex -ErrorAction SilentlyContinue) {
    Write-Host ("Codex: {0}" -f ((codex --version 2>&1 | Out-String).Trim()))
} else {
    Write-Host "Codex: MISSING"
}

Section "7. PRIOR MECHANICAL VALIDATION"

$resultFile = Join-Path $bench "calibration_mechanical_result.json"
$envFile = Join-Path $bench "calibration_environment.json"

if (Test-Path $resultFile) {
    try {
        $res = Get-Content $resultFile -Raw | ConvertFrom-Json
        Write-Host ("Latest recorded Stage 3: {0}" -f $res.stage3)
        Write-Host ("Latest recorded Stage 4: {0}" -f $res.stage4)
    } catch {
        Write-Host "[INFO] Mechanical result file exists but could not be parsed."
    }
} else {
    Write-Host "[INFO] No successful mechanical result file recorded yet."
}

if (Test-Path $envFile) {
    try {
        $envrec = Get-Content $envFile -Raw | ConvertFrom-Json
        Write-Host ("Environment record Stage 3: {0}" -f $envrec.stage3)
        Write-Host ("Environment record Stage 4: {0}" -f $envrec.stage4)
        Write-Host ("Environment timestamp UTC: {0}" -f $envrec.timestamp_utc)
    } catch {}
} else {
    Write-Host "[INFO] No PASS environment record exists yet."
}

Section "8. CURRENT PROJECT STATUS"

if ((Test-Path $patch) -and (Test-Path $resultFile)) {
    try {
        $r = Get-Content $resultFile -Raw | ConvertFrom-Json
        if ($r.stage3 -eq "passed" -and $r.stage4 -eq "passed") {
            Write-Host "[STATUS] Mechanical calibration is COMPLETE."
            Write-Host "         Next: host-authenticated one-task model calibration."
        } else {
            Write-Host "[STATUS] Mechanical calibration is NOT YET COMPLETE."
            Write-Host "         Next: rerun the corrected mechanical validation gate."
        }
    } catch {
        Write-Host "[STATUS] Mechanical calibration state is unresolved."
    }
} else {
    Write-Host "[STATUS] Mechanical calibration is NOT YET COMPLETE."
    Write-Host "         Next: rerun the corrected mechanical validation gate."
}

Write-Host ""
Write-Host "=== END STATUS CHECK ==="
