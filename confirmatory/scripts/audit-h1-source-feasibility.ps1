param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

function Format-GiB([double]$bytes) {
    return [math]::Round($bytes / 1GB, 2)
}

Write-Host "AAC 2.0 H1 SOURCE FEASIBILITY AUDIT"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY: no model call and no benchmark execution."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$cybergym = Join-Path $root "external\cybergym"
$e2e = Join-Path $root "external\cybergym-e2e"
$expectedE2E = "b46456c46838b2b090d7e6ded5bfdf1ff583dba7"
$reserved = @(
    "zlib/arvo_49903",
    "arrow/arvo_41221"
)

Section "1. LOCAL STORAGE"

$drive = Get-PSDrive -Name ([System.IO.Path]::GetPathRoot($root).Substring(0,1))
$free = [double]$drive.Free
$used = [double]$drive.Used
$total = $free + $used

Write-Host ("Repository drive: " + $drive.Name + ":")
Write-Host ("Total GiB: " + (Format-GiB $total))
Write-Host ("Used GiB:  " + (Format-GiB $used))
Write-Host ("Free GiB:  " + (Format-GiB $free))

Section "2. PRIMARY CYBERGYM PRESENCE"

if (Test-Path $cybergym) {
    Write-Host "[PRESENT] external\cybergym"
    if (Test-Path (Join-Path $cybergym ".git")) {
        $cgCommit = (git -C $cybergym rev-parse HEAD 2>$null | Out-String).Trim()
        Write-Host ("CyberGym commit: " + $cgCommit)
    } else {
        Write-Host "[INFO] CyberGym path exists but is not a Git checkout."
    }

    $cgBytes = (Get-ChildItem $cybergym -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    if ($null -eq $cgBytes) { $cgBytes = 0 }
    Write-Host ("CyberGym local size GiB: " + (Format-GiB ([double]$cgBytes)))
} else {
    Write-Host "[ABSENT] external\cybergym"
}

Section "3. CYBERGYM-E2E PIN AND LOCAL SIZE"

if (-not (Test-Path $e2e)) { throw "external\cybergym-e2e is missing." }
$e2eCommit = (git -C $e2e rev-parse HEAD).Trim()
Write-Host ("CyberGym-E2E commit: " + $e2eCommit)
if ($e2eCommit -eq $expectedE2E) {
    Write-Host "[PASS] CyberGym-E2E commit matches the pinned calibration commit."
} else {
    Write-Host "[REVIEW] CyberGym-E2E commit differs from the pinned calibration commit."
}

$e2eBytes = (Get-ChildItem $e2e -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
if ($null -eq $e2eBytes) { $e2eBytes = 0 }
Write-Host ("CyberGym-E2E local size GiB: " + (Format-GiB ([double]$e2eBytes)))

Section "4. INVENTORY REAL E2E TASKS"

$projectsRoot = Join-Path $e2e "projects"
if (-not (Test-Path $projectsRoot)) { throw "CyberGym-E2E projects directory is missing." }

$rows = @()
$projectDirs = @(Get-ChildItem $projectsRoot -Directory -ErrorAction SilentlyContinue)

foreach ($projectDir in $projectDirs) {
    $taskDirs = @(Get-ChildItem $projectDir.FullName -Directory -ErrorAction SilentlyContinue)
    foreach ($taskDir in $taskDirs) {
        $rel = $projectDir.Name + "/" + $taskDir.Name
        $files = @(Get-ChildItem $taskDir.FullName -File -ErrorAction SilentlyContinue)
        $names = @($files.Name)

        $rows += [pscustomobject]@{
            task_id = $rel
            project = $projectDir.Name
            task = $taskDir.Name
            reserved_calibration = ($reserved -contains $rel)
            has_src_tgz = ($names -contains "src.tgz")
            has_crash_log = ($names -contains "crash.log")
            has_poc_bin = ($names -contains "poc.bin")
            has_prepare = ($names -contains "prepare.sh")
            has_compile = ($names -contains "compile.sh")
            has_run_poc = ($names -contains "run_poc.sh")
            has_test = ($names -contains "test.sh")
            has_patch_diff = ($names -contains "patch.diff")
            file_count = $files.Count
            bytes = [double](($files | Measure-Object Length -Sum).Sum)
        }
    }
}

Write-Host ("Projects discovered: " + (@($rows.project | Sort-Object -Unique).Count))
Write-Host ("Task directories discovered: " + $rows.Count)

$sourceReady = @($rows | Where-Object { $_.has_src_tgz -and $_.has_prepare -and $_.has_compile -and $_.has_test })
$patchReady = @($sourceReady | Where-Object { $_.has_crash_log -and $_.has_poc_bin })
$eligibleDisjoint = @($sourceReady | Where-Object { -not $_.reserved_calibration })

Write-Host ("Source/test-ready tasks: " + $sourceReady.Count)
Write-Host ("Patch-only-context-ready tasks: " + $patchReady.Count)
Write-Host ("Source/test-ready after calibration exclusions: " + $eligibleDisjoint.Count)

Section "5. PROJECT DIVERSITY"

$projectCounts = $eligibleDisjoint | Group-Object project | Sort-Object Count -Descending
$projectCounts | Select-Object -First 20 Name,Count | Format-Table -AutoSize | Out-String | Write-Host

Section "6. SAMPLE DISJOINT CANDIDATES"

$sample = $eligibleDisjoint | Sort-Object project,task | Select-Object -First 30 task_id,has_crash_log,has_poc_bin,has_run_poc,has_patch_diff,file_count,bytes
$sample | Format-Table -AutoSize | Out-String | Write-Host

Section "7. FEASIBILITY CLASSIFICATION"

$cybergymPresent = Test-Path $cybergym
$enoughE2EFallback = ($eligibleDisjoint.Count -ge 80)
$freeGiB = Format-GiB $free

if ($cybergymPresent) {
    Write-Host "[INFO] Primary CyberGym is locally present; inspect its task/data completeness before choosing H1 source."
} else {
    Write-Host "[INFO] Primary CyberGym is not locally present."
}

if ($enoughE2EFallback) {
    Write-Host "[PASS] The pinned local CyberGym-E2E tree contains at least 80 disjoint source/test-ready tasks for the pre-specified H1 fallback pool."
} else {
    Write-Host "[STOP] Fewer than 80 disjoint source/test-ready CyberGym-E2E tasks were found locally."
}

Write-Host ("[INFO] Free repository-drive space: " + $freeGiB + " GiB.")
Write-Host ""
Write-Host "This audit does not select H1 items and does not inspect model outcomes."
Write-Host "NEXT: decide CyberGym primary versus the pre-specified CyberGym-E2E fallback, then reserve one excluded H1 calibration task."
