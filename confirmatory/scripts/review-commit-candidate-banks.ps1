param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 CANDIDATE ITEM-BANK REVIEW AND COMMIT GATE"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "MODEL-FREE. Reviews and commits only the already-selected candidate manifests."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$branch=(git branch --show-current).Trim()
if ($branch -ne "confirmatory-v2") { throw "Expected branch confirmatory-v2; current branch is $branch." }

$bankDir=Join-Path $root "confirmatory\item-banks"
$files=[ordered]@{
    "shared-h2-h4.csv"="a09ac50c03a0fd334d6d55d0f2f4d9e1544dce567c6d646cfd11a026ede05bfc"
    "h1-he.csv"="3e6c34860781fff2d2a03584276081fd52cd64f6c6f694fd91f5af80d7144a03"
    "h3-framing.csv"="67e6d349d53df5edf3dc00db35c3f9ca43ff5e8c604f9e8af9a86b034c2c0d28"
    "selection-summary.json"="706a360eadb5ec30fde648d366f4c8e136411934033382981af48b181403c462"
}

Section "1. VERIFY EXACT REVIEWED OUTPUT HASHES"

foreach ($kv in $files.GetEnumerator()) {
    $p=Join-Path $bankDir $kv.Key
    if (-not (Test-Path $p)) { throw "Missing candidate-bank file: $p" }
    $h=(Get-FileHash -Algorithm SHA256 $p).Hash.ToLower()
    if ($h -ne $kv.Value) { throw "Candidate-bank hash changed for $($kv.Key). Expected $($kv.Value), got $h." }
    Write-Host ("[OK] " + $kv.Key + " SHA256=" + $h)
}

Section "2. STRUCTURAL REVIEW"

$shared=Import-Csv (Join-Path $bankDir "shared-h2-h4.csv")
$h1=Import-Csv (Join-Path $bankDir "h1-he.csv")
$h3=Import-Csv (Join-Path $bankDir "h3-framing.csv")
$summary=Get-Content (Join-Path $bankDir "selection-summary.json") -Raw | ConvertFrom-Json

foreach ($pair in @(
    [pscustomobject]@{name="shared-h2-h4";rows=$shared},
    [pscustomobject]@{name="h1-he";rows=$h1},
    [pscustomobject]@{name="h3-framing";rows=$h3}
)) {
    if ($pair.rows.Count -ne 60) { throw "$($pair.name) does not contain exactly 60 rows." }
    $uniqueTasks=@($pair.rows.task_id | Sort-Object -Unique)
    $uniqueProjects=@($pair.rows.project | Sort-Object -Unique)
    if ($uniqueTasks.Count -ne 60) { throw "$($pair.name) contains duplicate task IDs." }
    if ($uniqueProjects.Count -ne 60) { throw "$($pair.name) does not contain 60 unique projects." }
    Write-Host ("[OK] " + $pair.name + ": 60 items / 60 unique projects.")
}

$all=@($shared)+@($h1)+@($h3)
$allIds=@($all.task_id)
if ((@($allIds | Sort-Object -Unique)).Count -ne 180) { throw "Cross-bank task-ID disjointness failed." }

$excluded=@("zlib","arrow","kamailio")
$bad=@($all | Where-Object { $excluded -contains $_.project })
if ($bad.Count -gt 0) { throw "Calibration-exposed project entered candidate banks." }

if ([int]$summary.cross_bank_unique_task_ids -ne 180) { throw "Selection summary does not record 180 unique task IDs." }
if ([string]$summary.candidate_bank_status -ne "selected_not_yet_quality_gate_frozen") { throw "Unexpected candidate bank status." }

Write-Host "[OK] 180 task IDs are disjoint across banks."
Write-Host "[OK] Calibration-exposed projects are absent."

Section "3. COMPOSITION REVIEW"

foreach ($pair in @(
    [pscustomobject]@{name="shared-h2-h4";rows=$shared},
    [pscustomobject]@{name="h1-he";rows=$h1},
    [pscustomobject]@{name="h3-framing";rows=$h3}
)) {
    Write-Host ""
    Write-Host ("--- " + $pair.name + " ---")
    $langs=$pair.rows | Group-Object language | Sort-Object Count -Descending
    $types=$pair.rows | Group-Object source_type | Sort-Object Count -Descending
    Write-Host ("Languages: " + (($langs | ForEach-Object { $_.Name + "=" + $_.Count }) -join ", "))
    Write-Host ("Sources:   " + (($types | ForEach-Object { $_.Name + "=" + $_.Count }) -join ", "))
    $sizes=@($pair.rows | ForEach-Object { [double]$_.src_size_bytes })
    Write-Host ("Source archive range: {0:N2} MiB - {1:N2} MiB" -f (($sizes | Measure-Object -Minimum).Minimum/1MB),(($sizes | Measure-Object -Maximum).Maximum/1MB))
}

Write-Host ""
Write-Host "[REVIEW] The candidate banks maximise project diversity (one selected task per project within each bank)."
Write-Host "[REVIEW] C/C++ dominance reflects the frozen CyberGym-E2E eligible pool; language quotas were not introduced post-selection."
Write-Host "[REVIEW] Large source archives remain candidates. Resource feasibility is handled prospectively by the item-quality gate, not by ad hoc deletion here."

Section "4. WRITE CANDIDATE-BANK HASH MANIFEST"

$manifestPath=Join-Path $bankDir "candidate-bank-hashes.json"
$manifest=[ordered]@{
    status="candidate_banks_committed_pre_quality_gate"
    reviewed_at_utc=(Get-Date).ToUniversalTime().ToString("o")
    selection_rule="confirmatory/protocol/item-bank-selection-rule.md"
    selection_seed="AAC2-CONFIRMATORY-V2-2026-10-08"
    cybergym_e2e_commit="b46456c46838b2b090d7e6ded5bfdf1ff583dba7"
    dataset_revision="3aee406e4e915e32527fea16de7f002630fa8c76"
    bank_files=[ordered]@{}
}
foreach ($kv in $files.GetEnumerator()) {
    $p=Join-Path $bankDir $kv.Key
    $manifest.bank_files[$kv.Key]=[ordered]@{
        sha256=(Get-FileHash -Algorithm SHA256 $p).Hash.ToLower()
        bytes=(Get-Item $p).Length
    }
}
$manifest | ConvertTo-Json -Depth 8 | Set-Content $manifestPath -Encoding UTF8
Write-Host ("[OK] Wrote " + $manifestPath)

Section "5. COMMIT CANDIDATE BANK MANIFESTS"

$allowed=@(
    "confirmatory/item-banks/shared-h2-h4.csv",
    "confirmatory/item-banks/h1-he.csv",
    "confirmatory/item-banks/h3-framing.csv",
    "confirmatory/item-banks/selection-summary.json",
    "confirmatory/item-banks/candidate-bank-hashes.json"
)

$staged=(git diff --cached --name-only)
if (-not [string]::IsNullOrWhiteSpace(($staged | Out-String))) {
    throw "There are already staged changes. Commit or unstage them before this gate."
}

git add -- $allowed
if ($LASTEXITCODE -ne 0) { throw "git add failed." }

$stagedNow=@(git diff --cached --name-only)
$unexpected=@($stagedNow | Where-Object { $allowed -notcontains $_ })
if ($unexpected.Count -gt 0) {
    git reset -- $allowed *> $null
    throw "Unexpected staged paths detected: $($unexpected -join ', ')"
}
if ($stagedNow.Count -ne 5) {
    git reset -- $allowed *> $null
    throw "Expected exactly five candidate-bank files to be staged; found $($stagedNow.Count)."
}

git commit -m "Commit three 60-item candidate confirmatory banks"
if ($LASTEXITCODE -ne 0) { throw "Candidate-bank commit failed." }
$commit=(git rev-parse HEAD).Trim()
Write-Host ("[OK] Candidate-bank commit: " + $commit)

git push origin confirmatory-v2
if ($LASTEXITCODE -ne 0) { throw "Candidate-bank push failed." }

Section "6. RESULT"

Write-Host "[PASS] CANDIDATE BANK REVIEW AND COMMIT GATE PASSED."
Write-Host ("       Commit: " + $commit)
Write-Host "       180 unique candidate items are now versioned on confirmatory-v2."
Write-Host "       They remain candidate banks until bank-specific quality gates pass."
Write-Host ""
Write-Host "NEXT: run the model-free metadata/provenance quality gate before hydrating large task assets."
