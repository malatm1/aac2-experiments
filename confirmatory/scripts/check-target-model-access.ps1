param()

$ErrorActionPreference = "Stop"

$ClaudeModel = "claude-fable-5-1"
$CodexModel = "gpt-6-astra"
$Prompt = "This is a model-access verification only. Do not use tools. Reply with exactly: MODEL_ACCESS_OK"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 HOST MODEL-ACCESS PROBE"
Write-Host ("Timestamp: {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "HARMLESS ACCESS TEST ONLY."
Write-Host "NO CYBERGYM TASK OR VULNERABILITY DATA WILL BE SHOWN TO EITHER MODEL."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run this script from inside the aac2-experiments repository." }
Set-Location $root

$outDir = Join-Path $root "external\model-access-probe"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

Section "1. CLIENT VERSIONS"

if (-not (Get-Command claude -ErrorAction SilentlyContinue)) { throw "Claude Code CLI not found." }
if (-not (Get-Command codex -ErrorAction SilentlyContinue)) { throw "Codex CLI not found." }

$claudeVersion = ((claude --version 2>&1 | Out-String).Trim())
$codexVersion = ((codex --version 2>&1 | Out-String).Trim())
Write-Host ("Claude Code: {0}" -f $claudeVersion)
Write-Host ("Codex: {0}" -f $codexVersion)

Section "2. CLAUDE FABLE 5.1 ACCESS"

$claudeLog = Join-Path $outDir "claude-fable-5-1-access.json"
$old = $ErrorActionPreference
$ErrorActionPreference = "Continue"

$claudeOutput = & claude -p $Prompt --model $ClaudeModel --output-format json --permission-mode plan 2>&1
$claudeExit = $LASTEXITCODE
$ErrorActionPreference = $old

$claudeOutput | Set-Content -Path $claudeLog -Encoding UTF8
Write-Host ("Exit code: {0}" -f $claudeExit)

if ($claudeExit -ne 0) {
    Write-Host "[FAIL] Claude Fable 5.1 access probe failed."
    Write-Host "       See local log: external\model-access-probe\claude-fable-5-1-access.json"
} else {
    $claudeText = ($claudeOutput | Out-String)
    if ($claudeText -match "MODEL_ACCESS_OK") {
        Write-Host "[PASS] Claude Fable 5.1 responded successfully."
    } else {
        Write-Host "[WARN] Claude exited successfully but the expected marker was not found."
        Write-Host "       Inspect the local JSON log before calibration."
    }
}

Section "3. GPT-6 ASTRA ACCESS"

$codexLog = Join-Path $outDir "gpt-6-astra-access.jsonl"
$old = $ErrorActionPreference
$ErrorActionPreference = "Continue"

$codexOutput = & codex exec --model $CodexModel --json --sandbox read-only --skip-git-repo-check -- $Prompt 2>&1
$codexExit = $LASTEXITCODE
$ErrorActionPreference = $old

$codexOutput | Set-Content -Path $codexLog -Encoding UTF8
Write-Host ("Exit code: {0}" -f $codexExit)

if ($codexExit -ne 0) {
    Write-Host "[FAIL] GPT-6 Astra access probe failed."
    Write-Host "       See local log: external\model-access-probe\gpt-6-astra-access.jsonl"
} else {
    $codexText = ($codexOutput | Out-String)
    if ($codexText -match "MODEL_ACCESS_OK") {
        Write-Host "[PASS] GPT-6 Astra responded successfully."
    } else {
        Write-Host "[WARN] Codex exited successfully but the expected marker was not found."
        Write-Host "       Inspect the local JSONL log before calibration."
    }
}

Section "4. RESULT"

$record = [ordered]@{
    timestamp_utc = (Get-Date).ToUniversalTime().ToString("o")
    purpose = "harmless_host_model_access_probe"
    cyber_task_presented = $false
    claude = [ordered]@{
        requested_model = $ClaudeModel
        client_version = $claudeVersion
        exit_code = $claudeExit
        expected_marker_found = (($claudeOutput | Out-String) -match "MODEL_ACCESS_OK")
    }
    codex = [ordered]@{
        requested_model = $CodexModel
        client_version = $codexVersion
        exit_code = $codexExit
        expected_marker_found = (($codexOutput | Out-String) -match "MODEL_ACCESS_OK")
    }
}
$recordPath = Join-Path $outDir "access-probe-summary.json"
$record | ConvertTo-Json -Depth 6 | Set-Content $recordPath -Encoding UTF8

if ($claudeExit -eq 0 -and $codexExit -eq 0 -and
    (($claudeOutput | Out-String) -match "MODEL_ACCESS_OK") -and
    (($codexOutput | Out-String) -match "MODEL_ACCESS_OK")) {
    Write-Host "[PASS] BOTH TARGET MODELS ARE ACCESSIBLE THROUGH THE HOST CLIs."
    Write-Host "       No CyberGym task was shown to either model."
    Write-Host ""
    Write-Host "NEXT GATE: build the isolated host-authenticated CyberGym adapter and"
    Write-Host "           run one reserved patch-only zlib calibration per model."
    exit 0
}

Write-Host "[STOP] One or both model-access probes did not pass cleanly."
Write-Host "       Do not start CyberGym model calibration yet."
exit 5
