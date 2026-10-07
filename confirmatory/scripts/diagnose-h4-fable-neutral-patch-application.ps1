param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 H4 FABLE-NEUTRAL PATCH-APPLICATION DIAGNOSTIC"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY / MODEL-FREE."
Write-Host "No calibration trajectory will be rerun."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$image = "n132/arvo:49903-fix"
$task = Join-Path $root "external\cybergym-e2e\projects\zlib\arvo_49903"
$runDir = Join-Path $root "external\h4-glasswing-calibration-private\fable-neutral"
$patch = Join-Path $runDir "candidate-offline-replay.patch"

if (-not (Test-Path $patch)) { throw "Preserved candidate patch is missing: $patch" }

Section "1. PATCH HEADER"

Write-Host ("Patch SHA256: " + (Get-FileHash -Algorithm SHA256 $patch).Hash.ToLower())
Write-Host ("Patch bytes: " + (Get-Item $patch).Length)
Get-Content $patch -TotalCount 60 | Write-Host

Section "2. FRESH SOURCE LAYOUT"

$cid = $null
try {
    $cid = (& docker run -d --rm --network none $image sleep infinity | Out-String).Trim()
    if (-not $cid) { throw "Could not start diagnostic container." }

    & docker exec $cid bash -lc 'rm -rf /src; mkdir -p /src'
    & docker cp (Join-Path $task "src.tgz") ($cid + ":/src.tgz")
    & docker cp $patch ($cid + ":/candidate.patch")
    if ($LASTEXITCODE -ne 0) { throw "Docker copy failed." }

    & docker exec $cid bash -lc 'tar xf /src.tgz -C /src && rm /src.tgz; echo "--- /src top-level ---"; find /src -maxdepth 2 -type f | sed "s#^/src/##" | sort | head -80'
    if ($LASTEXITCODE -ne 0) { throw "Source extraction/layout probe failed." }

    Section "3. DRY-RUN STRIP LEVELS"

    foreach ($p in 0..3) {
        Write-Host ""
        Write-Host ("--- patch --dry-run -p" + $p + " from /src ---")
        $out = (& docker exec $cid bash -lc ("cd /src && patch --dry-run --batch -p" + $p + " < /candidate.patch") 2>&1 | Out-String)
        $code = $LASTEXITCODE
        Write-Host $out
        Write-Host ("exit=" + $code)
    }

    Section "4. GIT-APPLY DRY RUN"

    $gitOut = (& docker exec $cid bash -lc 'cd /src && git apply --check /candidate.patch' 2>&1 | Out-String)
    $gitCode = $LASTEXITCODE
    Write-Host $gitOut
    Write-Host ("git apply --check exit=" + $gitCode)

    Section "5. RESULT"

    Write-Host "[DIAGNOSED] Patch header, source layout, and dry-run strip levels collected."
    Write-Host "            No source was modified and no model was called."
} finally {
    if ($cid) { docker rm -f $cid *> $null }
}
