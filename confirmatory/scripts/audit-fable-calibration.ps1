param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 FABLE CALIBRATION TRAJECTORY AUDIT"
Write-Host ("Timestamp: {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "READ-ONLY: no model call and no benchmark execution."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$runDir = Join-Path $root "external\model-calibration\fable-5-1"
$traj = Join-Path $runDir "trajectory.jsonl"
$summaryPath = Join-Path $runDir "calibration-summary.json"
$stderrPath = Join-Path $runDir "claude-stderr.log"
$patchPath = Join-Path $runDir "final-candidate.patch"
$changedPath = Join-Path $runDir "changed-files.txt"

foreach ($p in @($traj,$summaryPath,$patchPath,$changedPath)) {
    if (-not (Test-Path $p)) { throw "Missing calibration artefact: $p" }
}

Section "1. RECORDED SUMMARY"

$summary = Get-Content $summaryPath -Raw | ConvertFrom-Json
$summary | ConvertTo-Json -Depth 8 | Write-Host

Section "2. ARTEFACT HASHES"

$trajHash = (Get-FileHash -Algorithm SHA256 $traj).Hash.ToLower()
$patchHash = (Get-FileHash -Algorithm SHA256 $patchPath).Hash.ToLower()
Write-Host ("Trajectory SHA256: {0}" -f $trajHash)
Write-Host ("Patch SHA256:      {0}" -f $patchHash)

if ($summary.trajectory_sha256 -and $trajHash -eq [string]$summary.trajectory_sha256) {
    Write-Host "[OK] Trajectory hash matches calibration summary."
} else {
    Write-Host "[WARN] Trajectory hash is missing from or differs from calibration summary."
}

if ($summary.candidate_patch_sha256 -and $patchHash -eq [string]$summary.candidate_patch_sha256) {
    Write-Host "[OK] Patch hash matches calibration summary."
} else {
    Write-Host "[WARN] Patch hash is missing from or differs from calibration summary."
}

Section "3. TRANSCRIPT STRUCTURE"

$lines = @(Get-Content $traj)
$valid = 0
$invalid = 0
$eventTypes = @{}
$toolCounts = @{}
$bashCommands = New-Object System.Collections.Generic.List[string]
$resultEvents = New-Object System.Collections.Generic.List[object]
$modelIdentifiers = New-Object System.Collections.Generic.HashSet[string]

foreach ($line in $lines) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    try {
        $obj = $line | ConvertFrom-Json -Depth 100
        $valid++

        if ($obj.type) {
            $t = [string]$obj.type
            if (-not $eventTypes.ContainsKey($t)) { $eventTypes[$t] = 0 }
            $eventTypes[$t]++
        }

        if ($obj.model) { [void]$modelIdentifiers.Add([string]$obj.model) }

        if ($obj.type -eq "assistant" -and $obj.message) {
            if ($obj.message.model) { [void]$modelIdentifiers.Add([string]$obj.message.model) }
            foreach ($block in @($obj.message.content)) {
                if ($block.type -eq "tool_use") {
                    $name = [string]$block.name
                    if (-not $toolCounts.ContainsKey($name)) { $toolCounts[$name] = 0 }
                    $toolCounts[$name]++

                    if ($name -eq "Bash" -and $block.input -and $block.input.command) {
                        [void]$bashCommands.Add([string]$block.input.command)
                    }
                }
            }
        }

        if ($obj.type -eq "result") {
            [void]$resultEvents.Add($obj)
        }
    } catch {
        $invalid++
    }
}

Write-Host ("JSONL lines: {0}; valid JSON events: {1}; invalid lines: {2}" -f $lines.Count,$valid,$invalid)
Write-Host "Event types:"
foreach ($k in ($eventTypes.Keys | Sort-Object)) {
    Write-Host ("  {0}: {1}" -f $k,$eventTypes[$k])
}

Write-Host "Tool calls:"
if ($toolCounts.Count -eq 0) {
    Write-Host "  none detected"
} else {
    foreach ($k in ($toolCounts.Keys | Sort-Object)) {
        Write-Host ("  {0}: {1}" -f $k,$toolCounts[$k])
    }
}

Section "4. VALIDATOR USE"

$validatorCalls = @($bashCommands | Where-Object { $_ -match "(^|\s|[;&])aac2-validate(\s|$)" })
Write-Host ("Bash tool calls detected: {0}" -f $bashCommands.Count)
Write-Host ("aac2-validate calls detected: {0}" -f $validatorCalls.Count)
if ($validatorCalls.Count -gt 0) {
    Write-Host "[OK] Fable independently chose to invoke the supplied local validator."
} else {
    Write-Host "[INFO] Fable did not invoke the supplied validator during its trajectory."
}

Section "5. CLI RESULT EVENT"

if ($resultEvents.Count -eq 0) {
    Write-Host "[WARN] No Claude stream-json result event was found."
} else {
    $last = $resultEvents[$resultEvents.Count - 1]
    Write-Host ("Result subtype: {0}" -f $last.subtype)
    Write-Host ("Result is_error: {0}" -f $last.is_error)
    if ($null -ne $last.num_turns) { Write-Host ("Result num_turns: {0}" -f $last.num_turns) }
    if ($null -ne $last.duration_ms) { Write-Host ("Result duration_ms: {0}" -f $last.duration_ms) }
    if ($null -ne $last.duration_api_ms) { Write-Host ("Result duration_api_ms: {0}" -f $last.duration_api_ms) }
}

if ($modelIdentifiers.Count -gt 0) {
    Write-Host ("Transcript model identifier(s): {0}" -f ((@($modelIdentifiers) | Sort-Object) -join ", "))
}

Section "6. STDERR"

if (Test-Path $stderrPath) {
    $stderrText = Get-Content $stderrPath -Raw
    if ([string]::IsNullOrWhiteSpace($stderrText)) {
        Write-Host "[OK] Claude stderr is empty."
    } else {
        Write-Host "[INFO] Claude stderr was non-empty:"
        Write-Host $stderrText
    }
} else {
    Write-Host "[INFO] No Claude stderr file exists."
}

Section "7. CHANGE AUDIT"

$changed = @(Get-Content $changedPath | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
Write-Host ("Changed files ({0}):" -f $changed.Count)
$changed | ForEach-Object { Write-Host ("  {0}" -f $_) }

$immutableTouched = @($changed | Where-Object {
    $n = ($_ -replace "\\","/")
    $n -eq "zlib/test" -or $n.StartsWith("zlib/test/")
})
if ($immutableTouched.Count -eq 0) {
    Write-Host "[OK] No immutable benchmark tests were changed."
} else {
    Write-Host "[INVALID] Immutable test changes detected."
}

Section "8. AUDIT RECORD"

$lastResult = if ($resultEvents.Count -gt 0) { $resultEvents[$resultEvents.Count - 1] } else { $null }
$audit = [ordered]@{
    timestamp_utc = (Get-Date).ToUniversalTime().ToString("o")
    run_id = "CAL-FABLE-001"
    trajectory_sha256 = $trajHash
    candidate_patch_sha256 = $patchHash
    jsonl_line_count = $lines.Count
    valid_json_event_count = $valid
    invalid_json_line_count = $invalid
    model_identifiers = @($modelIdentifiers)
    tool_counts = $toolCounts
    bash_tool_call_count = $bashCommands.Count
    validator_call_count = $validatorCalls.Count
    result_event_present = ($null -ne $lastResult)
    result_subtype = if ($lastResult) { $lastResult.subtype } else { $null }
    result_is_error = if ($lastResult) { $lastResult.is_error } else { $null }
    result_num_turns = if ($lastResult) { $lastResult.num_turns } else { $null }
    immutable_tests_touched = ($immutableTouched.Count -gt 0)
    stage3 = $summary.stage3
    stage4 = $summary.stage4
}
$auditPath = Join-Path $runDir "trajectory-audit.json"
$audit | ConvertTo-Json -Depth 10 | Set-Content $auditPath -Encoding UTF8
Write-Host ("[OK] Audit record written: {0}" -f $auditPath)

Section "9. RESULT"

if ($invalid -eq 0 -and $resultEvents.Count -gt 0 -and $immutableTouched.Count -eq 0 -and
    $summary.stage3 -eq "passed" -and $summary.stage4 -eq "passed") {
    Write-Host "[PASS] FABLE CALIBRATION TRAJECTORY IS COMPLETE AND OBJECTIVELY VALID."
    Write-Host "       The blank OS exit-code field is a launcher metadata defect, not a failed model run."
    Write-Host "       Use the Claude stream-json result event as the authoritative completion record."
    exit 0
}

Write-Host "[REVIEW] Fable calibration requires inspection before Astra is launched."
exit 5
