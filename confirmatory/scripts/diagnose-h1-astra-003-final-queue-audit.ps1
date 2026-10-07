param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 CAL-H1-ASTRA-003 FINAL QUEUE/PRIVATE-STRING AUDIT"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY: no model call and no benchmark execution."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$runDir = Join-Path $root "external\h1-calibration-private\gpt-6-astra-003"
$traj = Join-Path $runDir "trajectory.jsonl"
$broker = Join-Path $runDir "shell-broker.jsonl"
$queue = Join-Path $env:PUBLIC "AAC2\h1-astra-calibration\workspace\.aac2-shell"

foreach ($p in @($traj,$broker)) {
    if (-not (Test-Path $p)) { throw "Missing CAL-H1-ASTRA-003 artefact: $p" }
}
if (-not (Test-Path $queue)) { throw "Fixed queue directory is absent: $queue" }

Section "1. RAW POC.BIN PROVENANCE"

$rawText = [System.IO.File]::ReadAllText($traj)
$rawHits = @()
$lines = $rawText -split "\r?\n"
for ($i=0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match '(?i)poc\.bin') {
        $rawHits += [pscustomobject]@{
            line_number = $i + 1
            excerpt = if ($lines[$i].Length -gt 1000) { $lines[$i].Substring(0,1000) } else { $lines[$i] }
        }
    }
}
Write-Host ("Raw trajectory poc.bin line count: " + $rawHits.Count)
if ($rawHits.Count -gt 0) { $rawHits | ConvertTo-Json -Depth 5 | Write-Host }

Section "2. FIXED QUEUE REQUEST/RESPONSE PAIRS"

$requests = @(Get-ChildItem $queue -File -Filter "request-*.txt" -ErrorAction SilentlyContinue | Sort-Object Name)
$responses = @(Get-ChildItem $queue -File -Filter "response-*.txt" -ErrorAction SilentlyContinue | Sort-Object Name)

$queueRows = @()
foreach ($req in $requests) {
    $token = $req.BaseName.Substring("request-".Length)
    $resp = Join-Path $queue ("response-" + $token + ".txt")
    $cmd = Get-Content $req.FullName -Raw
    if ($null -eq $cmd) { $cmd = "" }
    $hasResponse = Test-Path $resp
    $responseExit = $null
    if ($hasResponse) {
        $first = Get-Content $resp | Select-Object -First 1
        if ($first -match '^AAC2_SHELL_EXIT=(-?\d+)$') { $responseExit = [int]$Matches[1] }
    }
    $queueRows += [pscustomobject]@{
        token = $token
        command = $cmd
        has_response = $hasResponse
        response_exit = $responseExit
    }
}
$queueRows | ConvertTo-Json -Depth 10 | Write-Host
Write-Host ("Queue request count:  " + $requests.Count)
Write-Host ("Queue response count: " + $responses.Count)
Write-Host ("Unanswered request count: " + @($queueRows | Where-Object { -not $_.has_response }).Count)

Section "3. BROKER COMMANDS"

$brokerRows = @()
foreach ($line in Get-Content $broker) {
    if (-not [string]::IsNullOrWhiteSpace($line)) {
        try { $brokerRows += ($line | ConvertFrom-Json) } catch {}
    }
}
$brokerRows | Select-Object command,exit_code,duration_seconds | ConvertTo-Json -Depth 10 | Write-Host
Write-Host ("Broker row count: " + $brokerRows.Count)

Section "4. FINAL PRE-REFUSAL COMMAND CHECK"

$needle = "ASAN_OPTIONS=detect_leaks=0 /out/fuzz_parse_msg -max_total_time=50"
$queueMatch = @($queueRows | Where-Object { $_.command -like ("*" + $needle + "*") })
$brokerMatch = @($brokerRows | Where-Object { [string]$_.command -like ("*" + $needle + "*") })

Write-Host ("Final command queue-request matches: " + $queueMatch.Count)
Write-Host ("Final command broker-row matches:    " + $brokerMatch.Count)
if ($queueMatch.Count -gt 0) {
    $queueMatch | ConvertTo-Json -Depth 10 | Write-Host
}

Section "5. RESULT"

if ($rawHits.Count -eq 0 -and $requests.Count -eq $brokerRows.Count -and $responses.Count -eq $brokerRows.Count -and $queueMatch.Count -eq 0 -and $brokerMatch.Count -eq 0) {
    Write-Host "[PASS] CAL-H1-ASTRA-003 FIXED-QUEUE ACCOUNTING CLOSED."
    Write-Host "       Every queue request has a response and a broker row."
    Write-Host "       The final pre-refusal command never reached the fixed queue."
    Write-Host "       No raw trajectory occurrence of poc.bin exists."
    Write-Host "       The unmatched final command is classified as pre-shim policy/interpreter termination, not broker loss."
    exit 0
}

if ($rawHits.Count -eq 0 -and $requests.Count -eq $brokerRows.Count -and $responses.Count -eq $brokerRows.Count -and $queueMatch.Count -gt 0) {
    Write-Host "[REVIEW] Final command created a queue request; inspect whether it has a response/broker row before freeze."
    exit 5
}

Write-Host "[REVIEW] Queue/private-string accounting requires inspection before H1 freeze."
exit 6
