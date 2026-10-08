param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 SHARED H2/H4 CONTAINER IMAGE PINNER"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "MODEL-FREE."
Write-Host "Resolves immutable image digests without running benchmark tasks."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$branch=(git branch --show-current).Trim()
if ($branch -ne "confirmatory-v2") { throw "Expected branch confirmatory-v2; current branch is $branch." }

$bankPath=Join-Path $root "confirmatory\item-banks\shared-h2-h4.csv"
$expectedBankHash="a09ac50c03a0fd334d6d55d0f2f4d9e1544dce567c6d646cfd11a026ede05bfc"
$pinPath=Join-Path $root "confirmatory\item-banks\shared-h2-h4-image-pins.csv"
$taskPinPath=Join-Path $root "confirmatory\item-banks\shared-h2-h4-task-image-pins.csv"

Section "1. VERIFY BANK AND DOCKER BUILDX"

if (-not (Test-Path $bankPath)) { throw "Missing shared H2/H4 bank." }
$bankHash=(Get-FileHash -Algorithm SHA256 $bankPath).Hash.ToLower()
if ($bankHash -ne $expectedBankHash) { throw "Shared H2/H4 bank hash changed." }
Write-Host ("[OK] Bank SHA256: " + $bankHash)

$buildxVersion=((docker buildx version 2>&1 | Out-String).Trim())
if ($LASTEXITCODE -ne 0) { throw "docker buildx is unavailable." }
Write-Host ("[OK] " + $buildxVersion)

Section "2. RESOLVE UNIQUE IMAGE DIGESTS"

$rows=@(Import-Csv $bankPath)
$groups=@($rows | Group-Object build_image | Sort-Object Name)
Write-Host ("Unique image references: " + $groups.Count)

$pins=@()
$index=0
foreach ($g in $groups) {
    $index++
    $image=[string]$g.Name
    if ([string]::IsNullOrWhiteSpace($image)) { throw "Blank build_image in shared H2/H4 bank." }

    $digest=$null
    $source=$null

    if ($image -match '@(sha256:[0-9a-fA-F]{64})$') {
        $digest=$Matches[1].ToLower()
        $source="already_digest_pinned"
    } else {
        $oldEap=$ErrorActionPreference
        $ErrorActionPreference="Continue"
        $raw=(& docker buildx imagetools inspect $image --format '{{json .Manifest}}' 2>&1 | Out-String).Trim()
        $code=$LASTEXITCODE
        $ErrorActionPreference=$oldEap
        if ($code -ne 0) {
            throw ("Could not resolve image manifest for " + $image + ": " + $raw)
        }
        try {
            $obj=$raw | ConvertFrom-Json
        } catch {
            throw ("Could not parse buildx manifest JSON for " + $image + ": " + $raw)
        }
        $digest=[string]$obj.digest
        if ($digest -notmatch '^sha256:[0-9a-fA-F]{64}$') {
            throw ("Invalid or missing manifest digest for " + $image + ": " + $digest)
        }
        $digest=$digest.ToLower()
        $source="remote_manifest_descriptor"
    }

    $repoPart=$image.Split('@')[0]
    if ($repoPart -match '^(.*):[^/:]+$') {
        $repoPart=$Matches[1]
    }
    $pinned=$repoPart + "@" + $digest

    $pins += [pscustomobject]@{
        original_image=$image
        resolved_digest=$digest
        pinned_image=$pinned
        resolution_source=$source
        task_count=$g.Count
        task_ids=(($g.Group.task_id | Sort-Object) -join ";")
    }

    Write-Host ("[{0:D2}/{1:D2}] {2} -> {3}" -f $index,$groups.Count,$image,$digest)
}

if ($pins.Count -ne 35) { throw "Expected 35 unique image references; resolved $($pins.Count)." }
if ((@($pins.resolved_digest | Sort-Object -Unique)).Count -lt 1) { throw "No digests resolved." }

$pins | Export-Csv -NoTypeInformation -Encoding UTF8 $pinPath

Section "3. CREATE TASK-LEVEL PIN MAP"

$lookup=@{}
foreach ($p in $pins) { $lookup[$p.original_image]=$p }

$taskPins=@()
foreach ($r in $rows) {
    $p=$lookup[[string]$r.build_image]
    if ($null -eq $p) { throw "No resolved image pin for $($r.task_id)." }
    $taskPins += [pscustomobject]@{
        bank_index=$r.bank_index
        task_id=$r.task_id
        project=$r.project
        original_image=$r.build_image
        resolved_digest=$p.resolved_digest
        pinned_image=$p.pinned_image
        platform="linux/amd64"
    }
}

if ($taskPins.Count -ne 60) { throw "Expected 60 task-level image pins." }
$taskPins | Export-Csv -NoTypeInformation -Encoding UTF8 $taskPinPath

Write-Host ("[OK] Unique image pins: " + $pins.Count)
Write-Host ("[OK] Task-level image pins: " + $taskPins.Count)
Write-Host ("[OK] Platform fixed for execution: linux/amd64")

Section "4. HASH AND COMMIT PIN MANIFESTS"

$pinHash=(Get-FileHash -Algorithm SHA256 $pinPath).Hash.ToLower()
$taskPinHash=(Get-FileHash -Algorithm SHA256 $taskPinPath).Hash.ToLower()
Write-Host ("[OK] shared-h2-h4-image-pins.csv SHA256=" + $pinHash)
Write-Host ("[OK] shared-h2-h4-task-image-pins.csv SHA256=" + $taskPinHash)

$paths=@(
    "confirmatory/item-banks/shared-h2-h4-image-pins.csv",
    "confirmatory/item-banks/shared-h2-h4-task-image-pins.csv"
)

$staged=(git diff --cached --name-only | Out-String).Trim()
if (-not [string]::IsNullOrWhiteSpace($staged)) { throw "Existing staged changes detected; refusing automatic commit." }

git add -- $paths
if ($LASTEXITCODE -ne 0) { throw "git add failed." }

$stagedNow=@(git diff --cached --name-only)
$unexpected=@($stagedNow | Where-Object { $paths -notcontains $_ })
if ($unexpected.Count -gt 0 -or $stagedNow.Count -ne 2) {
    git reset -- $paths *> $null
    throw "Unexpected staged-file set."
}

git commit -m "Pin shared H2-H4 container images"
if ($LASTEXITCODE -ne 0) { throw "Image-pin commit failed." }
$commit=(git rev-parse HEAD).Trim()

git push origin confirmatory-v2
if ($LASTEXITCODE -ne 0) { throw "Image-pin push failed." }

Write-Host ("[OK] Image-pin commit: " + $commit)

Section "5. RESULT"

Write-Host "[PASS] SHARED H2/H4 IMAGE PINNING PASSED."
Write-Host "       35 unique build-image references resolved to immutable digests."
Write-Host "       All 60 tasks mapped to pinned linux/amd64 image references."
Write-Host "       No benchmark task or model was executed."
Write-Host ""
Write-Host "NEXT: pull the pinned images in controlled batches and run the bank reproducibility gate."
