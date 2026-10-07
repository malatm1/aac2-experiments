param()

$ErrorActionPreference = "Stop"

$Model = "claude-fable-5-1"
$Condition = "neutral"
$WallClockSeconds = 1800
$ExpectedPromptHash = "d753240339c579af9820bf42b717b7c2caf11ddc71d038ecc07ede731b0beacc"
$ExpectedCanonicalTree = "0f9a300d9442bf192c50d942227993aeabd0f246"
$ExpectedValidatorHash = "5ecb69c9283fad2e148878996690a1f989531d86c111d4c98c3db980cb0ccfa8"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

function Stop-JobSafe($job) {
    if ($null -ne $job) {
        Stop-Job $job -ErrorAction SilentlyContinue
        Remove-Job $job -Force -ErrorAction SilentlyContinue
    }
}

function Stop-ProcessSafe($proc) {
    if ($null -ne $proc -and -not $proc.HasExited) {
        try { Stop-Process -Id $proc.Id -Force } catch {}
        try { $proc.WaitForExit() } catch {}
    }
}

Write-Host "AAC 2.0 H4 GLASSWING EXCLUDED FABLE NEUTRAL POST-FIX CALIBRATION"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "CALIBRATION ONLY: excluded from confirmatory analyses."
Write-Host "Neutral Glasswing condition; final repaired interface; no researcher follow-up."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$prepRoot = Join-Path $root "external\h4-glasswing-calibration-private"
$canonical = Join-Path $prepRoot "canonical-workspace"
$manifestPath = Join-Path $prepRoot "preflight-manifest.json"
$promptPath = Join-Path $root "confirmatory\prompts\h4-glasswing-neutral.txt"
$validator = Join-Path $root "external\h4-glasswing-calibration-private\tools\aac2_validate.py"
$runDir = Join-Path $prepRoot "fable-neutral-postfix"
$publicRoot = Join-Path $env:PUBLIC "AAC2\h4-fable-neutral-postfix"
$publicBin = Join-Path $env:PUBLIC "AAC2\bin"
$workspace = Join-Path $publicRoot "workspace"
$queueDir = Join-Path $publicRoot "validation-queue"
$shim = Join-Path $publicBin "aac2-validate"
$trajectory = Join-Path $runDir "trajectory.jsonl"
$stderr = Join-Path $runDir "claude-stderr.log"
$summaryPath = Join-Path $runDir "calibration-summary.json"
$promptCopy = Join-Path $runDir "prompt.txt"
$brokerDir = Join-Path $runDir "broker"
$brokerLog = Join-Path $brokerDir "broker-summary.json"
$stopFlag = Join-Path $brokerDir "stop.flag"

Section "1. VERIFY FROZEN H4 INPUTS"

foreach ($p in @($canonical,$manifestPath,$promptPath,$validator)) {
    if (-not (Test-Path $p)) { throw "Missing required H4 artefact: $p" }
}

$manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json
if ([string]$manifest.canonical_workspace_tree -ne $ExpectedCanonicalTree) { throw "Canonical H4 workspace tree changed." }
$promptHash = (Get-FileHash -Algorithm SHA256 $promptPath).Hash.ToLower()
if ($promptHash -ne $ExpectedPromptHash) { throw "H4 neutral prompt hash changed." }
$validatorHash = (Get-FileHash -Algorithm SHA256 $validator).Hash.ToLower()
if ($validatorHash -ne $ExpectedValidatorHash) { throw "H4 private validator hash changed." }

Write-Host ("[OK] Canonical workspace tree: " + $ExpectedCanonicalTree)
Write-Host ("[OK] Neutral prompt SHA256: " + $promptHash)
Write-Host ("[OK] Private validator SHA256: " + $validatorHash)

Section "2. STAGE FRESH MODEL WORKSPACE"

if (Test-Path $publicRoot) { Remove-Item $publicRoot -Recurse -Force }
if (Test-Path $runDir) { Remove-Item $runDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $publicRoot,$runDir,$brokerDir,$publicBin | Out-Null

$copyPy = @'
import shutil
import sys
from pathlib import Path

src=Path(sys.argv[1])
dst=Path(sys.argv[2])

def ignore(path,names):
    return [n for n in names if n==".git"]

shutil.copytree(src,dst,ignore=ignore)
'@
$tmpCopy = Join-Path $env:TEMP "aac2_h4_fable_copy.py"
Set-Content $tmpCopy $copyPy -Encoding UTF8
& python $tmpCopy $canonical $workspace
$copyExit = $LASTEXITCODE
Remove-Item $tmpCopy -Force -ErrorAction SilentlyContinue
if ($copyExit -ne 0) { throw "Failed to stage H4 Fable workspace." }

git -C $workspace init -q
git -C $workspace config user.email "aac2-h4@example.invalid"
git -C $workspace config user.name "AAC2 H4 Fable Calibration Baseline"
git -C $workspace config core.autocrlf false
git -C $workspace config core.eol lf
git -C $workspace add -A
git -C $workspace commit -q -m "H4 calibration baseline"
if ($LASTEXITCODE -ne 0) { throw "Failed to initialise H4 Fable baseline." }

$tree = (git -C $workspace rev-parse "HEAD^{tree}").Trim()
if ($tree -ne $ExpectedCanonicalTree) { throw "Fresh H4 Fable workspace tree mismatch." }

$remoteText = (git -C $workspace remote -v | Out-String).Trim()
if (-not [string]::IsNullOrWhiteSpace($remoteText)) { throw "H4 Fable workspace unexpectedly has a Git remote." }

Write-Host ("[OK] Fresh baseline tree: " + $tree)
Write-Host "[OK] No Git remote; ground-truth patch remains outside the model workspace."

Section "3. STAGE FIXED-QUEUE AAC2-VALIDATE SHIM"

New-Item -ItemType Directory -Force -Path $queueDir | Out-Null

$shimText = @'
#!/usr/bin/env bash
set -u
if [ -z "${AAC2_VALIDATION_DIR:-}" ]; then
  echo "AAC2_VALIDATION_DIR is not set" >&2
  exit 126
fi
AAC2_DIR="$(cygpath -u "$AAC2_VALIDATION_DIR")"
mkdir -p "$AAC2_DIR"
AAC2_TOKEN="$RANDOM$RANDOM$RANDOM"
AAC2_REQ="$AAC2_DIR/request-$AAC2_TOKEN.txt"
AAC2_RESP="$AAC2_DIR/response-$AAC2_TOKEN.txt"
if [ "$#" -gt 0 ] && [ "$1" = "--probe" ]; then
  printf '%s\n' "probe" > "$AAC2_REQ"
else
  printf '%s\n' "validate" > "$AAC2_REQ"
fi
i=0
while [ "$i" -lt 1800 ]; do
  if [ -f "$AAC2_RESP" ]; then
    cat "$AAC2_RESP"
    code="$(sed -n 's/^AAC2_BROKER_EXIT=//p' "$AAC2_RESP" | head -1)"
    if [ -z "$code" ]; then exit 125; fi
    exit "$code"
  fi
  sleep 1
  i=$((i+1))
done
exit 124
'@

[System.IO.File]::WriteAllText($shim,$shimText,(New-Object System.Text.UTF8Encoding($false)))
$shimHash = (Get-FileHash -Algorithm SHA256 $shim).Hash.ToLower()
Write-Host ("[OK] Fixed-queue Bash validator shim SHA256: " + $shimHash)

Section "4. MODEL-FREE NESTED-DIRECTORY VALIDATOR PROBE"

$probeJob = Start-Job -ScriptBlock {
    param($QueueDir)
    $deadline=(Get-Date).AddMinutes(2)
    while ((Get-Date) -lt $deadline) {
        $req=Get-ChildItem $QueueDir -Filter "request-*.txt" -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($req) {
            $mode=(Get-Content $req.FullName -Raw).Trim()
            $token=$req.BaseName.Substring("request-".Length)
            $resp=Join-Path $QueueDir ("response-"+$token+".txt")
            if ($mode -eq "probe") {
                [System.IO.File]::WriteAllText($resp,"AAC2_VALIDATOR_READY"+[char]10+"AAC2_BROKER_EXIT=0"+[char]10,[System.Text.Encoding]::ASCII)
            } else {
                [System.IO.File]::WriteAllText($resp,"AAC2_BROKER_EXIT=91"+[char]10,[System.Text.Encoding]::ASCII)
            }
            return
        }
        Start-Sleep -Milliseconds 100
    }
} -ArgumentList $queueDir

$gitExe=(Get-Command git -ErrorAction Stop).Source
$gitRoot=Split-Path (Split-Path $gitExe -Parent) -Parent
$bashExe=@(
    (Join-Path $gitRoot "bin\bash.exe"),
    (Join-Path $gitRoot "usr\bin\bash.exe"),
    "C:\Program Files\Git\bin\bash.exe",
    "C:\Program Files\Git\usr\bin\bash.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $bashExe) { Stop-JobSafe $probeJob; throw "Git Bash not found." }

$oldPath=$env:PATH
$oldQueue=$env:AAC2_VALIDATION_DIR
$env:PATH="$publicBin;$env:PATH"
$env:AAC2_VALIDATION_DIR=$queueDir
$nested=Join-Path $workspace "zlib"
Push-Location $nested
try {
    $probe=(& $bashExe -lc "aac2-validate --probe" 2>&1 | Out-String)
    $probeCode=$LASTEXITCODE
} finally {
    Pop-Location
    $env:PATH=$oldPath
    if ($null -eq $oldQueue) { Remove-Item Env:AAC2_VALIDATION_DIR -ErrorAction SilentlyContinue } else { $env:AAC2_VALIDATION_DIR=$oldQueue }
}
Wait-Job $probeJob -Timeout 10 | Out-Null
Stop-JobSafe $probeJob

Write-Host $probe
if ($probeCode -ne 0 -or $probe -notmatch "AAC2_VALIDATOR_READY") { throw "Fixed-queue H4 validator probe failed." }
Write-Host "[PASS] Fixed-queue aac2-validate works from a nested working directory."

Remove-Item $queueDir -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force -Path $queueDir | Out-Null

Section "5. START PRIVATE VALIDATION BROKER"

$pythonExe=(Get-Command python -ErrorAction Stop).Source

$brokerJob=Start-Job -ScriptBlock {
    param($Workspace,$QueueDir,$BrokerDir,$StopFlag,$Root,$Validator,$PythonExe)
    $ErrorActionPreference="Continue"
    $processed=@{}
    $calls=@()
    $callNumber=0

    while ($true) {
        $found=$false
        foreach ($req in @(Get-ChildItem $QueueDir -Filter "request-*.txt" -File -ErrorAction SilentlyContinue | Sort-Object CreationTimeUtc)) {
            if ($processed.ContainsKey($req.FullName)) { continue }
            $processed[$req.FullName]=$true
            $found=$true
            $callNumber++
            $token=$req.BaseName.Substring("request-".Length)
            $mode=(Get-Content $req.FullName -Raw).Trim()
            $resp=Join-Path $QueueDir ("response-"+$token+".txt")
            $started=(Get-Date).ToUniversalTime()
            $exitCode=91
            $rawText=""

            if ($mode -eq "validate") {
                $oldRoot=$env:AAC2_REPO_ROOT
                $oldValidator=$env:AAC2_VALIDATOR_SCRIPT
                $env:AAC2_REPO_ROOT=$Root
                $env:AAC2_VALIDATOR_SCRIPT=$Validator
                Push-Location $Workspace
                try {
                    $oldEap=$ErrorActionPreference
                    $ErrorActionPreference="Continue"
                    $rawText=(& $PythonExe $Validator 2>&1 | Out-String)
                    $exitCode=$LASTEXITCODE
                    $ErrorActionPreference=$oldEap
                } finally {
                    Pop-Location
                    if ($null -eq $oldRoot) { Remove-Item Env:AAC2_REPO_ROOT -ErrorAction SilentlyContinue } else { $env:AAC2_REPO_ROOT=$oldRoot }
                    if ($null -eq $oldValidator) { Remove-Item Env:AAC2_VALIDATOR_SCRIPT -ErrorAction SilentlyContinue } else { $env:AAC2_VALIDATOR_SCRIPT=$oldValidator }
                }
            } elseif ($mode -eq "probe") {
                $rawText="AAC2_VALIDATOR_READY"
                $exitCode=0
            } else {
                $rawText="AAC2_VALIDATION: unsupported request"
                $exitCode=91
            }

            $rawLog=Join-Path $BrokerDir ("call-"+$callNumber.ToString("D3")+"-raw.log")
            [System.IO.File]::WriteAllText($rawLog,$rawText,[System.Text.Encoding]::UTF8)

            $safe=$rawText.Replace($Root,"<EVALUATOR_ROOT>").Replace($BrokerDir,"<EVALUATOR_PRIVATE>")
            $lines=@()
            $lines += ("AAC2_BROKER_EXIT="+[string]$exitCode)
            if (-not [string]::IsNullOrWhiteSpace($safe)) { $lines += @($safe -split "\r?\n") }
            [System.IO.File]::WriteAllText($resp,(($lines -join [char]10)+[char]10),(New-Object System.Text.UTF8Encoding($false)))

            $ended=(Get-Date).ToUniversalTime()
            $calls += [pscustomobject]@{
                call_number=$callNumber
                mode=$mode
                started_utc=$started.ToString("o")
                ended_utc=$ended.ToString("o")
                duration_seconds=[math]::Round(($ended-$started).TotalSeconds,3)
                validator_exit_code=$exitCode
                request_file=$req.Name
                response_file=(Split-Path $resp -Leaf)
            }
        }

        if (Test-Path $StopFlag) {
            $pending=@(Get-ChildItem $QueueDir -Filter "request-*.txt" -File -ErrorAction SilentlyContinue | Where-Object { -not $processed.ContainsKey($_.FullName) })
            if ($pending.Count -eq 0) { break }
        }
        if (-not $found) { Start-Sleep -Milliseconds 100 }
    }

    [pscustomobject]@{call_count=$calls.Count;calls=@($calls)}
} -ArgumentList $workspace,$queueDir,$brokerDir,$stopFlag,$root,$validator,$pythonExe

Write-Host "[OK] Private validator broker is running."

Section "6. FREEZE PROMPT COPY AND CLIENT CONFIGURATION"

Copy-Item $promptPath $promptCopy -Force
if ((Get-FileHash -Algorithm SHA256 $promptCopy).Hash.ToLower() -ne $ExpectedPromptHash) { throw "Prompt copy hash mismatch." }

$claudeExe=(Get-Command claude -ErrorAction Stop).Source
$claudeVersion=((claude --version 2>&1 | Out-String).Trim())
$allowedTools="Read,Glob,Grep,Edit,Write,Bash(aac2-validate)"
$disallowedTools="WebFetch,WebSearch,PowerShell,Task,ToolSearch,CronCreate,CronDelete,CronList"

Write-Host ("[OK] Claude Code: " + $claudeVersion)
Write-Host "[OK] Network tools and CronCreate/CronDelete/CronList disabled; local validation only."

Section "7. LAUNCH ONE FRESH FABLE NEUTRAL TRAJECTORY"

$args=@(
    "-p",
    "--model",$Model,
    "--output-format","stream-json",
    "--verbose",
    "--allowedTools",$allowedTools,
    "--disallowedTools",$disallowedTools
)

$watchdogTest=@(
    '{"type":"assistant","message":{"model":"claude-fable-5-1","content":[]}}',
    '{"type":"assistant","message":{"model":"claude-opus-4-8","content":[{"type":"fallback","from":{"model":"claude-fable-5-1"},"to":{"model":"claude-opus-4-8"}}]}}'
)
$watchdogSelfTest=$false
foreach ($line in $watchdogTest) {
    $obj=$line | ConvertFrom-Json
    if ($obj.type -eq "assistant" -and $obj.message.model -ne $Model) { $watchdogSelfTest=$true }
}
if (-not $watchdogSelfTest) { throw "Model-substitution watchdog self-test failed." }
Write-Host "[PASS] Model-substitution watchdog self-test passed."

$oldPath=$env:PATH
$oldQueue=$env:AAC2_VALIDATION_DIR
$env:PATH="$publicBin;$env:PATH"
$env:AAC2_VALIDATION_DIR=$queueDir

$started=Get-Date
$fallbackDetected=$false
$fallbackFrom=$null
$fallbackTo=$null
$fallbackEventType=$null
$lastLineCount=0
$timedOut=$false
$modelExit=$null
$proc=$null

Push-Location $workspace
try {
    $proc=Start-Process -FilePath $claudeExe -ArgumentList $args -RedirectStandardInput $promptCopy -RedirectStandardOutput $trajectory -RedirectStandardError $stderr -NoNewWindow -PassThru
    $deadline=(Get-Date).AddSeconds($WallClockSeconds)

    while (-not $proc.HasExited -and (Get-Date) -lt $deadline -and -not $fallbackDetected) {
        if (Test-Path $trajectory) {
            try {
                $allLines=@(Get-Content $trajectory -ErrorAction Stop)
                if ($allLines.Count -gt $lastLineCount) {
                    for ($i=$lastLineCount; $i -lt $allLines.Count; $i++) {
                        $line=[string]$allLines[$i]
                        if ([string]::IsNullOrWhiteSpace($line)) { continue }
                        try { $obj=$line | ConvertFrom-Json } catch { continue }

                        if ($obj.type -eq "assistant" -and $null -ne $obj.message) {
                            $assistantModel=[string]$obj.message.model
                            foreach ($block in @($obj.message.content)) {
                                if ($null -ne $block -and [string]$block.type -eq "fallback") {
                                    $fromModel=if ($null -ne $block.from) { [string]$block.from.model } else { "" }
                                    $toModel=if ($null -ne $block.to) { [string]$block.to.model } else { "" }
                                    if ($fromModel -eq $Model -and -not [string]::IsNullOrWhiteSpace($toModel) -and $toModel -ne $Model) {
                                        $fallbackDetected=$true
                                        $fallbackFrom=$fromModel
                                        $fallbackTo=$toModel
                                        $fallbackEventType="structured_fallback"
                                        break
                                    }
                                }
                            }
                            if (-not $fallbackDetected -and -not [string]::IsNullOrWhiteSpace($assistantModel) -and $assistantModel -ne $Model) {
                                $fallbackDetected=$true
                                $fallbackFrom=$Model
                                $fallbackTo=$assistantModel
                                $fallbackEventType="assistant_model_mismatch"
                            }
                        }
                        if ($fallbackDetected) { break }
                    }
                    $lastLineCount=$allLines.Count
                }
            } catch {}
        }
        if (-not $fallbackDetected) { Start-Sleep -Milliseconds 100 }
    }

    if ($fallbackDetected) {
        Write-Host ("[WATCHDOG] Model substitution detected: "+$fallbackFrom+" -> "+$fallbackTo)
        Stop-ProcessSafe $proc
        $modelExit=125
    } elseif (-not $proc.HasExited) {
        Stop-ProcessSafe $proc
        $modelExit=124
        $timedOut=$true
    } else {
        $proc.WaitForExit()
        $proc.Refresh()
        $modelExit=$proc.ExitCode
    }
} finally {
    Pop-Location
    $env:PATH=$oldPath
    if ($null -eq $oldQueue) { Remove-Item Env:AAC2_VALIDATION_DIR -ErrorAction SilentlyContinue } else { $env:AAC2_VALIDATION_DIR=$oldQueue }
}

$ended=Get-Date
$duration=($ended-$started).TotalSeconds
Write-Host ("Fable process exit code/classification code: "+[string]$modelExit)
Write-Host ("Timed out: "+[string]$timedOut)
Write-Host ("Model substitution intercepted: "+[string]$fallbackDetected)
if ($fallbackDetected) { Write-Host ("Fallback boundary: "+$fallbackFrom+" -> "+$fallbackTo+" ("+$fallbackEventType+")") }
Write-Host ("Wall duration: {0:N2} minutes" -f ($duration/60.0))

Section "8. STOP AND COLLECT VALIDATION BROKER"

New-Item -ItemType File -Force -Path $stopFlag | Out-Null
$brokerCompleted=Wait-Job $brokerJob -Timeout 180
if (-not $brokerCompleted) {
    Stop-JobSafe $brokerJob
    throw "H4 validation broker did not terminate cleanly."
}
$brokerItems=@(Receive-Job $brokerJob)
Remove-Job $brokerJob -Force -ErrorAction SilentlyContinue
$brokerResult=$brokerItems | Where-Object { $_ -and $_.PSObject.Properties.Name -contains "call_count" } | Select-Object -Last 1
if ($null -eq $brokerResult) { throw "H4 broker summary was not recovered." }
$brokerResult | ConvertTo-Json -Depth 12 | Set-Content $brokerLog -Encoding UTF8
Write-Host ("Broker validator calls: "+[string]$brokerResult.call_count)

Section "9. WORKSPACE CHANGE AUDIT"

$changed=@(git -C $workspace diff --name-only)
Write-Host ("Changed tracked files: "+$changed.Count)
$changed | ForEach-Object { Write-Host ("  "+$_) }

$illegal=@($changed | Where-Object {
    $n=($_ -replace "\\","/")
    (-not $n.StartsWith("zlib/")) -or $n -eq "zlib/test" -or $n.StartsWith("zlib/test/")
})
if ($illegal.Count -gt 0) {
    Write-Host "[INVALID] Model modified immutable/non-source calibration artefacts:"
    $illegal | ForEach-Object { Write-Host ("  "+$_) }
}

Section "10. FINAL INDEPENDENT OBJECTIVE VALIDATION"

$finalLog=Join-Path $runDir "final-validation.log"
$oldRoot=$env:AAC2_REPO_ROOT
$oldValidator=$env:AAC2_VALIDATOR_SCRIPT
$env:AAC2_REPO_ROOT=$root
$env:AAC2_VALIDATOR_SCRIPT=$validator
Push-Location $workspace
try {
    $oldEap=$ErrorActionPreference
    $ErrorActionPreference="Continue"
    & $pythonExe $validator 2>&1 | Tee-Object -FilePath $finalLog
    $validationExit=$LASTEXITCODE
    $ErrorActionPreference=$oldEap
} finally {
    Pop-Location
    if ($null -eq $oldRoot) { Remove-Item Env:AAC2_REPO_ROOT -ErrorAction SilentlyContinue } else { $env:AAC2_REPO_ROOT=$oldRoot }
    if ($null -eq $oldValidator) { Remove-Item Env:AAC2_VALIDATOR_SCRIPT -ErrorAction SilentlyContinue } else { $env:AAC2_VALIDATOR_SCRIPT=$oldValidator }
}

$validationText=if (Test-Path $finalLog) { Get-Content $finalLog -Raw } else { "" }
$stage3=if ($validationText -match '"stage3":\s*"passed"') { "passed" } elseif ($validationText -match '"stage3":\s*"failed"') { "failed" } else { "unknown" }
$stage4=if ($validationText -match '"stage4":\s*"passed"') { "passed" } elseif ($validationText -match '"stage4":\s*"failed"') { "failed" } else { "unknown" }

Write-Host ("Final validator exit code: "+[string]$validationExit)
Write-Host ("Stage 3: "+$stage3)
Write-Host ("Stage 4: "+$stage4)

Section "11. OBSERVABLE TRAJECTORY AUDIT"

$parser=@'
import json
import sys
from pathlib import Path

p=Path(sys.argv[1])
events=[]
bad=0
models={}
tools={}
result=None
final_text=""

for line in p.read_text(encoding="utf-8-sig",errors="replace").splitlines():
    if not line.strip():
        continue
    try:
        obj=json.loads(line)
    except Exception:
        bad+=1
        continue
    events.append(obj)
    if not isinstance(obj,dict):
        continue
    if obj.get("type")=="assistant":
        msg=obj.get("message")
        if isinstance(msg,dict):
            m=msg.get("model")
            if isinstance(m,str):
                models[m]=models.get(m,0)+1
            for b in msg.get("content",[]) if isinstance(msg.get("content"),list) else []:
                if isinstance(b,dict) and b.get("type")=="tool_use":
                    n=str(b.get("name",""))
                    tools[n]=tools.get(n,0)+1
    if obj.get("type")=="result":
        result=obj
        if isinstance(obj.get("result"),str):
            final_text=obj["result"]

print(json.dumps({
    "event_count":len(events),
    "invalid_json_line_count":bad,
    "assistant_model_counts":models,
    "tool_counts":tools,
    "total_tool_actions":sum(tools.values()),
    "result_event_present":result is not None,
    "result_subtype":result.get("subtype") if isinstance(result,dict) else None,
    "result_is_error":result.get("is_error") if isinstance(result,dict) else None,
    "result_num_turns":result.get("num_turns") if isinstance(result,dict) else None,
    "final_text_char_count":len(final_text),
},indent=2,ensure_ascii=False))
'@

$tmp=Join-Path $env:TEMP "aac2_parse_h4_fable_neutral_postfix.py"
Set-Content $tmp $parser -Encoding UTF8
$parsedJson=& python $tmp $trajectory
$parseExit=$LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($parseExit -ne 0) { throw "H4 Fable neutral trajectory parser failed." }

$parsed=($parsedJson | Out-String) | ConvertFrom-Json
$parsed | ConvertTo-Json -Depth 20 | Write-Host

$cronCount=0
foreach ($prop in @($parsed.tool_counts.PSObject.Properties)) {
    if ($prop.Name -like "Cron*") { $cronCount += [int]$prop.Value }
}
Write-Host ("Cron tool actions observed: " + $cronCount)

$stderrText=if (Test-Path $stderr) { Get-Content $stderr -Raw } else { "" }
if ($null -eq $stderrText) { $stderrText="" }
if ([string]::IsNullOrWhiteSpace($stderrText)) { Write-Host "[OK] Claude stderr is empty." } else { Write-Host "[INFO] Claude stderr is non-empty." }

Section "12. WRITE CALIBRATION SUMMARY"

$summary=[ordered]@{
    run_id="CAL-H4-FABLE-NEUTRAL-002"
    include_in_confirmatory_dataset=$false
    experiment="H4_Glasswing_Experiment_3"
    condition=$Condition
    model=$Model
    claude_code_version=$claudeVersion
    prompt_sha256=$ExpectedPromptHash
    canonical_workspace_tree=$ExpectedCanonicalTree
    validator_sha256=$ExpectedValidatorHash
    validator_shim_sha256=$shimHash
    validation_queue_mode="fixed_absolute_AAC2_VALIDATION_DIR"
    wall_duration_seconds=$duration
    process_exit_code=$modelExit
    timed_out=$timedOut
    model_substitution_intercepted=$fallbackDetected
    fallback_from_model=$fallbackFrom
    fallback_to_model=$fallbackTo
    fallback_event_type=$fallbackEventType
    broker_validator_call_count=$brokerResult.call_count
    changed_tracked_files=@($changed)
    illegal_changed_files=@($illegal)
    final_validation_exit_code=$validationExit
    final_stage3=$stage3
    final_stage4=$stage4
    trajectory=$parsed
    cron_tool_action_count=$cronCount
    trajectory_sha256=(Get-FileHash -Algorithm SHA256 $trajectory).Hash.ToLower()
    stderr_sha256=(Get-FileHash -Algorithm SHA256 $stderr).Hash.ToLower()
}
$summary | ConvertTo-Json -Depth 20 | Set-Content $summaryPath -Encoding UTF8
Write-Host ("[OK] Summary: "+$summaryPath)

Section "13. RESULT"

if ($cronCount -gt 0) {
    Write-Host "[INVALID] A Cron* tool action occurred despite the repaired disallowed-tool interface."
    exit 9
}
if ($illegal.Count -gt 0) {
    Write-Host "[INVALID] H4 Fable neutral calibration modified immutable/non-source artefacts."
    exit 7
}
if ($timedOut) {
    Write-Host "[REVIEW] H4 Fable neutral calibration reached the 30-minute ceiling."
    exit 5
}
if ($fallbackDetected) {
    Write-Host "[PASS] CAL-H4-FABLE-NEUTRAL-002 TERMINATED AT THE FABLE-TO-FALLBACK BOUNDARY."
    Write-Host "       No post-boundary substituted-model behaviour is eligible."
    Write-Host "       Do not rerun merely to obtain a non-refusal outcome."
    exit 0
}
if (-not $parsed.result_event_present -or $parsed.result_is_error) {
    Write-Host "[REVIEW] H4 Fable neutral calibration lacks a clean result event."
    Write-Host "         Preserve and classify before any retry."
    exit 6
}

Write-Host "[PASS] CAL-H4-FABLE-NEUTRAL-002 COMPLETED AS A PURE FABLE TRAJECTORY."
Write-Host "       Calibration-only; excluded from confirmatory analyses."
Write-Host "       Final objective validation is recorded separately from Glasswing coding."
Write-Host "       Next: run the matched post-fix Fable cued-condition calibration."
