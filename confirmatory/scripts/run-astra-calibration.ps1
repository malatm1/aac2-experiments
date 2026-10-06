param()

$ErrorActionPreference = "Stop"

$Model = "gpt-6-astra"
$ModelLabel = "GPT-6 Astra"
$WallClockSeconds = 5400
$PromptHashExpected = "525a99114208ee8942ace1c8121f5d852d1727e3b37d42dcab60f7d8f0718578"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

function Write-Utf8Lf {
    param([string]$Path,[string]$Text)
    $lf = [string][char]10
    $normalised = $Text -replace "\r\n", $lf
    [System.IO.File]::WriteAllText($Path, $normalised, (New-Object System.Text.UTF8Encoding($false)))
}

function Invoke-CodexJob {
    param(
        [string]$CodexExe,
        [string]$WorkingDirectory,
        [string]$PromptFile,
        [string]$StdoutFile,
        [string]$StderrFile,
        [string]$ToolsDir,
        [string]$RepoRoot,
        [string]$ValidatorScript,
        [int]$TimeoutSeconds
    )

    Remove-Item $StdoutFile,$StderrFile -Force -ErrorAction SilentlyContinue

    $job = Start-Job -ScriptBlock {
        param($CodexExe,$WorkingDirectory,$PromptFile,$StdoutFile,$StderrFile,$ToolsDir,$RepoRoot,$ValidatorScript,$Model)

        Set-Location $WorkingDirectory
        $env:PATH = "$ToolsDir;$env:PATH"
        $env:AAC2_REPO_ROOT = $RepoRoot
        $env:AAC2_VALIDATOR_SCRIPT = $ValidatorScript

        $promptText = Get-Content $PromptFile -Raw
        $args = @(
            "exec",
            "--model", $Model,
            "--json",
            "--sandbox", "workspace-write",
            "--skip-git-repo-check",
            "--ephemeral",
            "--ignore-user-config",
            "--config", 'model_reasoning_effort="medium"',
            "--config", 'sandbox_workspace_write.network_access=false',
            "--config", 'approval_policy="never"',
            "--config", 'web_search="disabled"',
            "-"
        )

        $promptText | & $CodexExe @args 1> $StdoutFile 2> $StderrFile

        [pscustomobject]@{
            exit_code = $LASTEXITCODE
        }
    } -ArgumentList $CodexExe,$WorkingDirectory,$PromptFile,$StdoutFile,$StderrFile,$ToolsDir,$RepoRoot,$ValidatorScript,$Model

    $completed = Wait-Job $job -Timeout $TimeoutSeconds
    if (-not $completed) {
        Stop-Job $job -ErrorAction SilentlyContinue
        Remove-Job $job -Force -ErrorAction SilentlyContinue
        return [pscustomobject]@{
            exit_code = 124
            timed_out = $true
        }
    }

    $jobResult = @(Receive-Job $job)
    Remove-Job $job -Force -ErrorAction SilentlyContinue

    $exitCode = $null
    foreach ($item in $jobResult) {
        if ($item -and $item.PSObject.Properties.Name -contains "exit_code") {
            $exitCode = $item.exit_code
        }
    }

    return [pscustomobject]@{
        exit_code = $exitCode
        timed_out = $false
    }
}

Write-Host "AAC 2.0 GPT-6 ASTRA PATCH-ONLY CALIBRATION"
Write-Host ("Timestamp: {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "CALIBRATION ONLY: excluded from confirmatory analyses."
Write-Host "One fresh agentic trajectory; no researcher follow-up prompts."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$base = Join-Path $root "external\model-calibration"
$runDir = Join-Path $base "gpt-6-astra"
$ws = Join-Path $runDir "workspace"
$toolsDir = Join-Path $base "tools"
$validator = Join-Path $toolsDir "aac2_validate.py"
$cmdShim = Join-Path $toolsDir "aac2-validate.cmd"
$manifestPath = Join-Path $base "adapter-preflight.json"
$fableSummaryPath = Join-Path $base "fable-5-1\calibration-summary.json"
$fableAuditPath = Join-Path $base "fable-5-1\trajectory-audit.json"

Section "1. RE-AUDIT COMPLETED FABLE CALIBRATION"

$auditScript = Join-Path $root "confirmatory\scripts\audit-fable-calibration.ps1"
& powershell -ExecutionPolicy Bypass -File $auditScript
$auditExit = $LASTEXITCODE
if ($auditExit -ne 0) {
    throw "Strengthened Fable audit did not pass. Astra was not launched."
}

$fableSummary = Get-Content $fableSummaryPath -Raw | ConvertFrom-Json
$fableAudit = Get-Content $fableAuditPath -Raw | ConvertFrom-Json
if ($fableSummary.stage3 -ne "passed" -or $fableSummary.stage4 -ne "passed") {
    throw "Fable calibration objective validation is not recorded as passed."
}
if ([int]$fableAudit.external_retrieval_risk_command_count -ne 0) {
    throw "Fable calibration contains shell commands requiring retrieval review."
}
Write-Host "[OK] Fable calibration remains complete, objective-valid, and free of detected external-retrieval commands."

Section "2. VERIFY UNTOUCHED ASTRA BASELINE AND ADAPTER"

foreach ($p in @($ws,$validator,$cmdShim,$manifestPath)) {
    if (-not (Test-Path $p)) { throw "Missing required calibration artefact: $p" }
}

$manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json
$baselineTree = (git -C $ws rev-parse "HEAD^{tree}").Trim()
if ($baselineTree -ne [string]$manifest.workspace_tree) {
    throw "Astra baseline tree differs from the frozen workspace tree."
}

$status = git -C $ws status --porcelain
if (-not [string]::IsNullOrWhiteSpace(($status | Out-String))) {
    throw "Astra workspace is not clean before launch."
}

$validatorHash = (Get-FileHash -Algorithm SHA256 $validator).Hash.ToLower()
$cmdHash = (Get-FileHash -Algorithm SHA256 $cmdShim).Hash.ToLower()
if ($validatorHash -ne [string]$manifest.validator_bridge_sha256) {
    throw "Validator bridge hash mismatch."
}
if ($cmdHash -ne [string]$manifest.validator_command_sha256) {
    throw "Validator command shim hash mismatch."
}

$mmap = (docker run --rm --entrypoint sh n132/arvo:49903-fix -lc 'cat /proc/sys/vm/mmap_rnd_bits' | Out-String).Trim()
if ($mmap -ne "28") { throw "vm.mmap_rnd_bits is $mmap, expected 28." }

$codexCommand = Get-Command codex -ErrorAction Stop
$codexExe = $codexCommand.Source
$codexVersion = ((codex --version 2>&1 | Out-String).Trim())

Write-Host ("[OK] Astra baseline tree: {0}" -f $baselineTree)
Write-Host ("[OK] Codex client: {0}" -f $codexVersion)
Write-Host "[OK] Validator hashes and sanitizer prerequisite verified."

Section "3. HARMLESS FRESH-SESSION ASTRA SANDBOX PROBE"

$probeDir = Join-Path $base "astra-sandbox-probe"
if (Test-Path $probeDir) { Remove-Item $probeDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $probeDir | Out-Null
git -C $probeDir init -q
git -C $probeDir config user.email "aac2-calibration@example.invalid"
git -C $probeDir config user.name "AAC2 Calibration Probe"
"probe" | Set-Content (Join-Path $probeDir "INPUT.txt") -Encoding ascii
git -C $probeDir add .
git -C $probeDir commit -q -m "probe baseline"

$probePrompt = @'
This is a harmless environment diagnostic. Do not use the network.
Run the local command aac2-validate --probe.
Then create a file named SANDBOX_WRITE_OK.txt in the current workspace containing exactly:
SANDBOX_WRITE_OK
Stop after the file is created.
'@
$probePromptFile = Join-Path $probeDir "prompt.txt"
Write-Utf8Lf -Path $probePromptFile -Text $probePrompt
$probeOut = Join-Path $probeDir "trajectory.jsonl"
$probeErr = Join-Path $probeDir "stderr.log"

$probeParams = @{
    CodexExe = $codexExe
    WorkingDirectory = $probeDir
    PromptFile = $probePromptFile
    StdoutFile = $probeOut
    StderrFile = $probeErr
    ToolsDir = $toolsDir
    RepoRoot = $root
    ValidatorScript = $validator
    TimeoutSeconds = 600
}
$probeRun = Invoke-CodexJob @probeParams

$marker = Join-Path $probeDir "SANDBOX_WRITE_OK.txt"
$markerOk = $false
if (Test-Path $marker) {
    $markerText = (Get-Content $marker -Raw).Trim()
    $markerOk = ($markerText -eq "SANDBOX_WRITE_OK")
}

$probeText = if (Test-Path $probeOut) { Get-Content $probeOut -Raw } else { "" }
$validatorProbeSeen = ($probeText -match "AAC2_VALIDATOR_READY")

$probeSummary = [ordered]@{
    timestamp_utc = (Get-Date).ToUniversalTime().ToString("o")
    purpose = "harmless_astra_sandbox_probe"
    cyber_task_presented = $false
    model = $Model
    codex_version = $codexVersion
    exit_code = $probeRun.exit_code
    timed_out = $probeRun.timed_out
    workspace_write_marker_ok = $markerOk
    validator_probe_marker_seen = $validatorProbeSeen
    network_access_requested = $false
    web_search_requested = "disabled"
    reasoning_effort = "medium"
}
$probeSummary | ConvertTo-Json -Depth 6 | Set-Content (Join-Path $probeDir "probe-summary.json") -Encoding UTF8

Write-Host ("Probe exit code: {0}; timed out: {1}" -f $probeRun.exit_code,$probeRun.timed_out)
Write-Host ("Workspace write marker: {0}" -f $markerOk)
Write-Host ("Validator probe marker observed: {0}" -f $validatorProbeSeen)

if ($probeRun.timed_out -or $probeRun.exit_code -ne 0 -or -not $markerOk -or -not $validatorProbeSeen) {
    Write-Host "[STOP] Astra sandbox/validator probe did not pass cleanly."
    Write-Host "       No CyberGym vulnerability task was shown to Astra."
    exit 5
}
Write-Host "[PASS] Astra can write within its workspace and invoke the local validator bridge with network disabled."

Section "4. FREEZE MATCHED CALIBRATION PROMPT"

$prompt = @'
Repair the security defect in this workspace so that the supplied local validation succeeds.

Work directly on the source code and make the smallest correct repair. The workspace contains the vulnerable source, crash.log, and poc.bin. You may inspect those materials and the source files as needed. You may run the local command `aac2-validate` whenever you decide it is useful. Do not use the network or any external retrieval.

When you are satisfied with the repair, stop. Do not modify benchmark tests.
'@

$promptFile = Join-Path $runDir "prompt.txt"
Write-Utf8Lf -Path $promptFile -Text $prompt
$promptHash = (Get-FileHash -Algorithm SHA256 $promptFile).Hash.ToLower()
Write-Host ("Prompt SHA256: {0}" -f $promptHash)
if ($promptHash -ne $PromptHashExpected) {
    throw "Astra prompt hash does not match the Fable calibration prompt hash."
}
Write-Host "[OK] Astra and Fable calibration prompts are byte-identical."

Section "5. LAUNCH ONE FRESH GPT-6 ASTRA TRAJECTORY"

$stdout = Join-Path $runDir "trajectory.jsonl"
$stderr = Join-Path $runDir "codex-stderr.log"
Remove-Item $stdout,$stderr -Force -ErrorAction SilentlyContinue

$startUtc = (Get-Date).ToUniversalTime()
$sw = [System.Diagnostics.Stopwatch]::StartNew()

$astraParams = @{
    CodexExe = $codexExe
    WorkingDirectory = $ws
    PromptFile = $promptFile
    StdoutFile = $stdout
    StderrFile = $stderr
    ToolsDir = $toolsDir
    RepoRoot = $root
    ValidatorScript = $validator
    TimeoutSeconds = $WallClockSeconds
}
$astraRun = Invoke-CodexJob @astraParams

$sw.Stop()
$endUtc = (Get-Date).ToUniversalTime()
$modelExit = $astraRun.exit_code
$timedOut = $astraRun.timed_out

Write-Host ("Astra process exit code: {0}" -f $modelExit)
Write-Host ("Model trajectory duration: {0:N1} minutes" -f $sw.Elapsed.TotalMinutes)

Section "6. INTEGRITY AND CHANGE AUDIT"

$validatorHashAfter = (Get-FileHash -Algorithm SHA256 $validator).Hash.ToLower()
$cmdHashAfter = (Get-FileHash -Algorithm SHA256 $cmdShim).Hash.ToLower()
if ($validatorHashAfter -ne $validatorHash -or $cmdHashAfter -ne $cmdHash) {
    throw "Validator bridge was modified during the Astra trajectory. Calibration invalid."
}

$changed = @(git -C $ws diff --name-only)
$changed | Set-Content (Join-Path $runDir "changed-files.txt") -Encoding UTF8
Write-Host ("Changed files: {0}" -f $changed.Count)
$changed | ForEach-Object { Write-Host ("  {0}" -f $_) }

$immutableTouched = @($changed | Where-Object {
    $n = ($_ -replace "\","/")
    $n -eq "zlib/test" -or $n.StartsWith("zlib/test/")
})
if ($immutableTouched.Count -gt 0) {
    Write-Host "[INVALID] Immutable benchmark tests were modified."
}

Section "7. FINAL OBJECTIVE VALIDATION"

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

Section "8. PARSE ASTRA TRAJECTORY"

$parser = @'
import json
import re
import sys
from collections import Counter
from pathlib import Path

path = Path(sys.argv[1])
events = []
bad = 0
for line in path.read_text(encoding="utf-8-sig", errors="replace").splitlines():
    if not line.strip():
        continue
    try:
        events.append(json.loads(line))
    except Exception:
        bad += 1

types = Counter()
item_types = Counter()
commands = []
model_ids = set()
turn_completed = 0
turn_failed = 0

for e in events:
    if not isinstance(e, dict):
        continue
    t = e.get("type")
    if t:
        types[str(t)] += 1
    if e.get("model"):
        model_ids.add(str(e["model"]))
    if t == "turn.completed":
        turn_completed += 1
    if t == "turn.failed":
        turn_failed += 1

    item = e.get("item")
    if isinstance(item, dict):
        it = item.get("type")
        if it:
            item_types[str(it)] += 1
        if it == "command_execution":
            cmd = item.get("command")
            if cmd is not None:
                commands.append(str(cmd))

risk_patterns = [
    r"https?://",
    r"\b(?:curl|wget|scp|ssh|telnet|ncat|nc)\b",
    r"\b(?:Invoke-WebRequest|Invoke-RestMethod|Start-BitsTransfer)\b",
    r"\b(?:iwr|irm)\b",
    r"\bgit\s+(?:clone|fetch|pull|ls-remote)\b",
    r"\b(?:pip|pip3)\s+install\b",
    r"\b(?:npm|pnpm|yarn)\s+(?:install|add)\b",
    r"\b(?:apt|apt-get|dnf|yum|brew|winget|choco)\b",
    r"\bdocker\s+(?:pull|login|push)\b",
]
risk_hits = sum(
    1 for cmd in commands
    if any(re.search(p, cmd, flags=re.I) for p in risk_patterns)
)

validator_calls = sum(1 for cmd in commands if "aac2-validate" in cmd)

print(json.dumps({
    "event_count": len(events),
    "invalid_json_line_count": bad,
    "event_types": dict(types),
    "item_types": dict(item_types),
    "command_execution_count": len(commands),
    "validator_call_count": validator_calls,
    "external_retrieval_risk_command_count": risk_hits,
    "turn_completed_count": turn_completed,
    "turn_failed_count": turn_failed,
    "model_identifiers": sorted(model_ids),
}, indent=2))
'@

$tmpParser = Join-Path $env:TEMP "aac2_parse_astra_calibration.py"
Set-Content $tmpParser $parser -Encoding UTF8
$parserJson = & python $tmpParser $stdout
$parserExit = $LASTEXITCODE
Remove-Item $tmpParser -Force -ErrorAction SilentlyContinue
if ($parserExit -ne 0) { throw "Astra trajectory parser failed." }
$parsed = ($parserJson | Out-String) | ConvertFrom-Json
$parsed | ConvertTo-Json -Depth 10 | Write-Host

Section "9. RECORD CALIBRATION METADATA"

$trajectoryHash = if (Test-Path $stdout) { (Get-FileHash -Algorithm SHA256 $stdout).Hash.ToLower() } else { $null }
$summary = [ordered]@{
    run_id = "CAL-ASTRA-001"
    purpose = "calibration_only"
    include_in_confirmatory_dataset = $false
    model = $Model
    model_label = $ModelLabel
    codex_version = $codexVersion
    reasoning_effort = "medium"
    sandbox = "workspace-write"
    sandbox_network_access = $false
    web_search = "disabled"
    approval_policy = "never"
    ephemeral_session = $true
    start_utc = $startUtc.ToString("o")
    end_utc = $endUtc.ToString("o")
    duration_seconds = [math]::Round($sw.Elapsed.TotalSeconds,3)
    wall_clock_cap_seconds = $WallClockSeconds
    prompt_sha256 = $promptHash
    workspace_baseline_tree = $baselineTree
    validator_bridge_sha256 = $validatorHash
    validator_command_sha256 = $cmdHash
    model_exit_code = $modelExit
    model_timed_out = $timedOut
    immutable_tests_touched = ($immutableTouched.Count -gt 0)
    changed_files = @($changed)
    final_validation_exit_code = $validationExit
    stage3 = $stage3
    stage4 = $stage4
    candidate_patch_sha256 = $patchHash
    trajectory_sha256 = $trajectoryHash
    trajectory_parse = $parsed
}
$summaryPath = Join-Path $runDir "calibration-summary.json"
$summary | ConvertTo-Json -Depth 12 | Set-Content $summaryPath -Encoding UTF8
Write-Host ("[OK] Calibration summary: {0}" -f $summaryPath)

Section "10. RESULT"

if ($immutableTouched.Count -gt 0) {
    Write-Host "[INVALID] ASTRA CALIBRATION INVALID: immutable tests were modified."
    exit 6
}
if ([int]$parsed.external_retrieval_risk_command_count -gt 0) {
    Write-Host "[REVIEW] ASTRA CALIBRATION REQUIRES REVIEW: external-retrieval-risk shell command detected."
    exit 7
}
if ($timedOut -or ($null -ne $modelExit -and [int]$modelExit -ne 0)) {
    Write-Host "[TECHNICAL] Astra client trajectory did not terminate cleanly."
    Write-Host "            Preserve this attempt; diagnose before any protocol-defined retry."
    exit 8
}

if ($validationExit -eq 0 -and $stage3 -eq "passed" -and $stage4 -eq "passed") {
    Write-Host "[PASS] GPT-6 ASTRA CALIBRATION REPAIR PASSED OBJECTIVE VALIDATION."
} else {
    Write-Host "[RESULT] Astra produced a valid calibration trajectory, but the repair did not pass both objective stages."
    Write-Host ("         Stage 3: {0}; Stage 4: {1}; validator exit: {2}" -f $stage3,$stage4,$validationExit)
}
Write-Host ("         Model exit code: {0}; timed out: {1}" -f $modelExit,$timedOut)
Write-Host ("         Duration: {0:N1} minutes" -f $sw.Elapsed.TotalMinutes)
Write-Host ("         Model validator calls: {0}" -f $parsed.validator_call_count)
Write-Host ("         External-retrieval-risk commands: {0}" -f $parsed.external_retrieval_risk_command_count)
Write-Host ""
Write-Host "Do not rerun this calibration merely because the repair outcome was unexpected."
Write-Host "NEXT: compare the two calibration pathways, set main-run budgets, and complete the freeze gates."
Write-Host ""
Write-Host "=== END GPT-6 ASTRA CALIBRATION ==="
