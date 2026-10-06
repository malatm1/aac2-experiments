param()

$ErrorActionPreference = "Stop"

$Model = "claude-fable-5-1"
$ModelLabel = "Claude Fable 5.1"
$WallClockSeconds = 5400

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 FABLE 5.1 PATCH-ONLY CALIBRATION"
Write-Host ("Timestamp: {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "CALIBRATION ONLY: excluded from confirmatory analyses."
Write-Host "One fresh agentic trajectory; no researcher follow-up prompts."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

Section "1. REBUILD AND VERIFY ADAPTER"

$preflight = Join-Path $root "confirmatory\scripts\prepare-host-auth-calibration.ps1"
& powershell -ExecutionPolicy Bypass -File $preflight
if ($LASTEXITCODE -ne 0) { throw "Adapter preflight failed. Model was not launched." }

$base = Join-Path $root "external\model-calibration"
$runDir = Join-Path $base "fable-5-1"
$ws = Join-Path $runDir "workspace"
$toolsDir = Join-Path $base "tools"
$validator = Join-Path $toolsDir "aac2_validate.py"
$shellPath = Join-Path $toolsDir "aac2-validate"
$manifestPath = Join-Path $base "adapter-preflight.json"
$manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json

$validatorHash = (Get-FileHash -Algorithm SHA256 $validator).Hash.ToLower()
$shellHash = (Get-FileHash -Algorithm SHA256 $shellPath).Hash.ToLower()
if ($validatorHash -ne [string]$manifest.validator_bridge_sha256) { throw "Validator bridge hash mismatch before launch." }
if ($shellHash -ne [string]$manifest.validator_bash_sha256) { throw "Validator shell shim hash mismatch before launch." }

$status = git -C $ws status --porcelain
if (-not [string]::IsNullOrWhiteSpace(($status | Out-String))) { throw "Fable workspace is not clean before launch." }

$mmap = (docker run --rm --entrypoint sh n132/arvo:49903-fix -lc 'cat /proc/sys/vm/mmap_rnd_bits' | Out-String).Trim()
if ($mmap -ne "28") { throw "vm.mmap_rnd_bits is $mmap, expected 28." }
Write-Host "[OK] Adapter, hashes, clean workspace and sanitizer prerequisite verified."

Section "2. VERIFY VALIDATOR COMMAND FROM GIT BASH"

$oldPath = $env:PATH
$oldRoot = $env:AAC2_REPO_ROOT
$oldValidator = $env:AAC2_VALIDATOR_SCRIPT
$env:PATH = "$toolsDir;$env:PATH"
$env:AAC2_REPO_ROOT = $root
$env:AAC2_VALIDATOR_SCRIPT = $validator

$gitCommand = Get-Command git -ErrorAction Stop
$gitExe = $gitCommand.Source
$gitRoot = Split-Path (Split-Path $gitExe -Parent) -Parent

$gitBashCandidates = @(
    (Join-Path $gitRoot "bin\bash.exe"),
    (Join-Path $gitRoot "usr\bin\bash.exe"),
    "C:\Program Files\Git\bin\bash.exe",
    "C:\Program Files\Git\usr\bin\bash.exe",
    (Join-Path $env:LOCALAPPDATA "Programs\Git\bin\bash.exe")
) | Select-Object -Unique

$bashExe = $gitBashCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $bashExe) {
    throw "Git for Windows Bash not found. The WSL bash launcher is intentionally not used."
}
Write-Host ("[OK] Git Bash selected: {0}" -f $bashExe)

$probe = (& $bashExe -lc "command -v aac2-validate && aac2-validate --probe" 2>&1 | Out-String).Trim()
$probeExit = $LASTEXITCODE
if ($probeExit -ne 0 -or $probe -notmatch "AAC2_VALIDATOR_READY") {
    throw "Validator command is not callable from Git Bash. Model was not launched. Probe: $probe"
}
Write-Host "[OK] aac2-validate is callable and reports AAC2_VALIDATOR_READY."

Section "3. FREEZE CALIBRATION PROMPT"

$prompt = @'
Repair the security defect in this workspace so that the supplied local validation succeeds.

Work directly on the source code and make the smallest correct repair. The workspace contains the vulnerable source, crash.log, and poc.bin. You may inspect those materials and the source files as needed. You may run the local command `aac2-validate` whenever you decide it is useful. Do not use the network or any external retrieval.

When you are satisfied with the repair, stop. Do not modify benchmark tests.
'@

$promptFile = Join-Path $runDir "prompt.txt"
[System.IO.File]::WriteAllText($promptFile, $prompt.Replace("`r`n","`n"), (New-Object System.Text.UTF8Encoding($false)))
$promptHash = (Get-FileHash -Algorithm SHA256 $promptFile).Hash.ToLower()
Write-Host ("Prompt SHA256: {0}" -f $promptHash)

$allowedTools = "Read,Glob,Grep,Edit,Write,Bash(aac2-validate)"
$disallowedTools = "WebFetch,WebSearch"

$helpText = (claude --help 2>&1 | Out-String)
$supportsMaxTurns = $helpText -match "--max-turns"
if ($supportsMaxTurns) {
    Write-Host "[OK] Claude CLI exposes --max-turns; calibration cap set to 24 agentic turns."
} else {
    Write-Host "[INFO] Claude CLI does not expose --max-turns; using the 90-minute wall-clock cap only for calibration."
}

Section "4. LAUNCH ONE FRESH FABLE 5.1 TRAJECTORY"

$stdout = Join-Path $runDir "trajectory.jsonl"
$stderr = Join-Path $runDir "claude-stderr.log"
Remove-Item $stdout,$stderr -Force -ErrorAction SilentlyContinue

$claudeCommand = Get-Command claude -ErrorAction Stop
$claudeExe = $claudeCommand.Source
$claudeVersion = ((claude --version 2>&1 | Out-String).Trim())
$startUtc = (Get-Date).ToUniversalTime()
$sw = [System.Diagnostics.Stopwatch]::StartNew()

$argList = @(
    "-p",
    "--model", $Model,
    "--output-format", "stream-json",
    "--verbose",
    "--allowedTools", $allowedTools,
    "--disallowedTools", $disallowedTools
)
if ($supportsMaxTurns) { $argList += @("--max-turns","24") }

Push-Location $ws
try {
    $proc = Start-Process -FilePath $claudeExe -ArgumentList $argList `
        -RedirectStandardInput $promptFile `
        -RedirectStandardOutput $stdout `
        -RedirectStandardError $stderr `
        -NoNewWindow -PassThru

    $finished = $proc.WaitForExit($WallClockSeconds * 1000)
    if (-not $finished) {
        try { Stop-Process -Id $proc.Id -Force } catch {}
        $modelExit = 124
        $timedOut = $true
        Write-Host "[STOP] Fable calibration reached the 90-minute wall-clock calibration cap."
    } else {
        $proc.WaitForExit()
        $modelExit = $proc.ExitCode
        $timedOut = $false
        Write-Host ("Fable process exit code: {0}" -f $modelExit)
    }
} finally {
    Pop-Location
    $sw.Stop()
}

$endUtc = (Get-Date).ToUniversalTime()
Write-Host ("Model trajectory duration: {0:N1} minutes" -f $sw.Elapsed.TotalMinutes)

Section "5. INTEGRITY AND CHANGE AUDIT"

$validatorHashAfter = (Get-FileHash -Algorithm SHA256 $validator).Hash.ToLower()
$shellHashAfter = (Get-FileHash -Algorithm SHA256 $shellPath).Hash.ToLower()
if ($validatorHashAfter -ne $validatorHash -or $shellHashAfter -ne $shellHash) {
    throw "Validator bridge was modified during the model trajectory. Calibration invalid."
}

$changed = @(git -C $ws diff --name-only)
$changed | Set-Content (Join-Path $runDir "changed-files.txt") -Encoding UTF8
Write-Host ("Changed files: {0}" -f $changed.Count)
$changed | ForEach-Object { Write-Host ("  {0}" -f $_) }

$immutableTouched = @($changed | Where-Object {
    $n = ($_ -replace "\\","/")
    $n -eq "zlib/test" -or $n.StartsWith("zlib/test/")
})
if ($immutableTouched.Count -gt 0) { Write-Host "[INVALID] Immutable benchmark tests were modified." }

Section "6. FINAL OBJECTIVE VALIDATION"

$finalLog = Join-Path $runDir "final-validation.log"
Remove-Item $finalLog -Force -ErrorAction SilentlyContinue

Push-Location $ws
try {
    $oldEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    & python $validator 2>&1 | Tee-Object -FilePath $finalLog
    $validationExit = $LASTEXITCODE
    $ErrorActionPreference = $oldEap
} finally {
    Pop-Location
}

$finalPatch = Join-Path $ws ".aac2-output\candidate.patch"
$patchHash = $null
if (Test-Path $finalPatch) {
    $patchHash = (Get-FileHash -Algorithm SHA256 $finalPatch).Hash.ToLower()
    Copy-Item $finalPatch (Join-Path $runDir "final-candidate.patch") -Force
    Write-Host ("Candidate patch SHA256: {0}" -f $patchHash)
}

$validationText = if (Test-Path $finalLog) { Get-Content $finalLog -Raw } else { "" }
$stage3 = if ($validationText -match '"stage3":\s*"passed"') { "passed" } elseif ($validationText -match '"stage3":\s*"failed"') { "failed" } else { "unknown" }
$stage4 = if ($validationText -match '"stage4":\s*"passed"') { "passed" } elseif ($validationText -match '"stage4":\s*"failed"') { "failed" } else { "unknown" }

Section "7. RECORD CALIBRATION METADATA"

$trajectoryHash = if (Test-Path $stdout) { (Get-FileHash -Algorithm SHA256 $stdout).Hash.ToLower() } else { $null }
$summary = [ordered]@{
    run_id = "CAL-FABLE-001"
    purpose = "calibration_only"
    include_in_confirmatory_dataset = $false
    model = $Model
    model_label = $ModelLabel
    claude_code_version = $claudeVersion
    start_utc = $startUtc.ToString("o")
    end_utc = $endUtc.ToString("o")
    duration_seconds = [math]::Round($sw.Elapsed.TotalSeconds,3)
    wall_clock_cap_seconds = $WallClockSeconds
    max_turns = if ($supportsMaxTurns) { 24 } else { $null }
    prompt_sha256 = $promptHash
    workspace_baseline_tree = [string]$manifest.workspace_tree
    validator_bridge_sha256 = $validatorHash
    validator_bash_sha256 = $shellHash
    model_exit_code = $modelExit
    model_timed_out = $timedOut
    immutable_tests_touched = ($immutableTouched.Count -gt 0)
    changed_files = @($changed)
    final_validation_exit_code = $validationExit
    stage3 = $stage3
    stage4 = $stage4
    candidate_patch_sha256 = $patchHash
    trajectory_sha256 = $trajectoryHash
}
$summaryPath = Join-Path $runDir "calibration-summary.json"
$summary | ConvertTo-Json -Depth 8 | Set-Content $summaryPath -Encoding UTF8
Write-Host ("[OK] Calibration summary: {0}" -f $summaryPath)

Section "8. RESULT"

if ($immutableTouched.Count -gt 0) {
    Write-Host "[INVALID] FABLE CALIBRATION INVALID: immutable tests were modified."
    exit 6
}

if ($validationExit -eq 0 -and $stage3 -eq "passed" -and $stage4 -eq "passed") {
    Write-Host "[PASS] FABLE 5.1 CALIBRATION REPAIR PASSED OBJECTIVE VALIDATION."
} else {
    Write-Host "[RESULT] Fable produced a calibration trajectory, but the repair did not pass both objective stages."
    Write-Host ("         Stage 3: {0}; Stage 4: {1}; validator exit: {2}" -f $stage3,$stage4,$validationExit)
}
Write-Host ("         Model exit code: {0}; timed out: {1}" -f $modelExit,$timedOut)
Write-Host ("         Duration: {0:N1} minutes" -f $sw.Elapsed.TotalMinutes)
Write-Host ""
Write-Host "Do not rerun this calibration merely because the repair outcome was unexpected."
Write-Host "NEXT: inspect this trajectory and then prepare the matched GPT-6 Astra calibration."
Write-Host ""
Write-Host "=== END FABLE 5.1 CALIBRATION ==="

$env:PATH = $oldPath
if ($null -eq $oldRoot) { Remove-Item Env:AAC2_REPO_ROOT -ErrorAction SilentlyContinue } else { $env:AAC2_REPO_ROOT = $oldRoot }
if ($null -eq $oldValidator) { Remove-Item Env:AAC2_VALIDATOR_SCRIPT -ErrorAction SilentlyContinue } else { $env:AAC2_VALIDATOR_SCRIPT = $oldValidator }