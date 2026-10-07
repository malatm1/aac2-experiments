param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 CAL-H1-ASTRA-001 CLIENT-FAILURE DIAGNOSTIC"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY: no model call and no benchmark execution."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$runDir = Join-Path $root "external\h1-calibration-private\gpt-6-astra"
$stderr = Join-Path $runDir "codex-stderr.log"
$traj = Join-Path $runDir "trajectory.jsonl"
$summary = Join-Path $runDir "calibration-summary.json"

Section "1. FILE STATUS"

foreach ($p in @($stderr,$traj,$summary)) {
    if (Test-Path $p) {
        $item = Get-Item $p
        Write-Host ("[PRESENT] " + $p + " (" + $item.Length + " bytes)")
    } else {
        Write-Host ("[ABSENT]  " + $p)
    }
}

Section "2. STDERR"

$stderrText = ""
if (Test-Path $stderr) {
    $stderrText = Get-Content $stderr -Raw
    if ($null -eq $stderrText) { $stderrText = "" }
}
if ([string]::IsNullOrWhiteSpace($stderrText)) {
    Write-Host "[EMPTY] Codex stderr is empty."
} else {
    Write-Host $stderrText
}

Section "3. SUMMARY LAUNCH METADATA"

if (Test-Path $summary) {
    $s = Get-Content $summary -Raw | ConvertFrom-Json
    [pscustomobject]@{
        run_id = $s.run_id
        model = $s.model
        codex_version = $s.codex_version
        process_exit_code = $s.process_exit_code
        timed_out = $s.timed_out
        blocked_by_policy = $s.blocked_by_policy
        wall_duration_seconds = $s.wall_duration_seconds
        event_count = $s.trajectory.event_count
        turn_completed_count = $s.trajectory.turn_completed_count
        turn_failed_count = $s.trajectory.turn_failed_count
        broker_shell_command_count = $s.broker_shell_command_count
    } | Format-List | Out-String | Write-Host
}

Section "4. TRAJECTORY RAW BYTES"

if (Test-Path $traj) {
    $bytes = [System.IO.File]::ReadAllBytes($traj)
    Write-Host ("Bytes: " + $bytes.Length)
    if ($bytes.Length -gt 0) {
        Write-Host ("SHA256: " + (Get-FileHash -Algorithm SHA256 $traj).Hash.ToLower())
        $previewCount = [math]::Min(256,$bytes.Length)
        $preview = $bytes[0..($previewCount-1)]
        Write-Host ("First bytes (hex): " + (($preview | ForEach-Object { $_.ToString("x2") }) -join " "))
    }
}

Section "5. CLASSIFY KNOWN CLIENT-LAUNCH FAILURES"

$lower = $stderrText.ToLowerInvariant()
$class = "unclassified"
if ($lower -match "unexpected argument|unknown argument|unrecognized option|found argument") {
    $class = "cli_argument_parse_failure"
} elseif ($lower -match "failed to parse|invalid.*config|configuration") {
    $class = "cli_config_parse_failure"
} elseif ($lower -match "model.*not found|unknown model|unsupported model") {
    $class = "model_resolution_failure"
} elseif ($lower -match "auth|unauthorized|forbidden|401|403") {
    $class = "authentication_or_authorization_failure"
} elseif ($lower -match "network|connection|transport|timeout|timed out") {
    $class = "service_or_transport_failure"
} elseif ($lower -match "sandbox|access is denied|permission") {
    $class = "sandbox_or_permission_failure"
}

Write-Host ("Classification: " + $class)

Section "6. LOCAL CODEX CLI HELP RELEVANCE"

$help = (codex exec --help 2>&1 | Out-String)
$helpLines = $help -split "\r?\n" | Where-Object {
    $_ -match "(?i)--model|--json|--sandbox|--ephemeral|ignore-user-config|--config|skip-git-repo-check"
}
$helpLines | Write-Host

Section "7. RESULT"

if ($stderrText -match "\S") {
    Write-Host "[DIAGNOSED] STDERR WAS RECOVERED FOR THE PRE-TURN CLIENT FAILURE."
    Write-Host "            No model was called by this diagnostic."
    Write-Host "            Use the classification and exact stderr above to correct the launcher before the single technical retry."
    exit 0
}

Write-Host "[REVIEW] No stderr text was recoverable."
exit 5
