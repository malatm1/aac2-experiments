param()

$ErrorActionPreference = "Stop"
$Model = "gpt-6-astra"
$WallClockSeconds = 1800

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

function Get-Sha256($p) { return (Get-FileHash -Algorithm SHA256 $p).Hash.ToLower() }

function Stop-JobSafe($job) {
    if ($null -ne $job) {
        Stop-Job $job -ErrorAction SilentlyContinue
        Remove-Job $job -Force -ErrorAction SilentlyContinue
    }
}

function Start-ShellBroker {
    param([string]$RequestDir,[string]$ContainerId,[string]$PrivateLog)
    return Start-Job -ScriptBlock {
        param($RequestDir,$ContainerId,$PrivateLog)
        $ErrorActionPreference = "Continue"
        New-Item -ItemType Directory -Force -Path $RequestDir | Out-Null
        if (Test-Path $PrivateLog) { Remove-Item $PrivateLog -Force -ErrorAction SilentlyContinue }
        $seen = @{}
        while ($true) {
            $requests = @(Get-ChildItem $RequestDir -Filter "request-*.txt" -File -ErrorAction SilentlyContinue | Sort-Object CreationTimeUtc)
            foreach ($req in $requests) {
                if ($seen.ContainsKey($req.FullName)) { continue }
                $seen[$req.FullName] = $true
                $token = $req.BaseName.Substring("request-".Length)
                $resp = Join-Path $RequestDir ("response-" + $token + ".txt")
                if (Test-Path $resp) { continue }
                $cmd = Get-Content $req.FullName -Raw
                if ($null -eq $cmd) { $cmd = "" }
                $cmd = $cmd.Trim()
                $started = Get-Date
                $hostCmd = Join-Path $env:TEMP ("aac2-h1-astra-" + $token + ".sh")
                $containerCmd = "/tmp/aac2-h1-astra-" + $token + ".sh"
                $scriptText = "#!/usr/bin/env bash" + [string][char]10 + $cmd + [string][char]10
                [System.IO.File]::WriteAllText($hostCmd,$scriptText,(New-Object System.Text.UTF8Encoding($false)))
                $oldEap = $ErrorActionPreference
                $ErrorActionPreference = "Continue"
                $copyOut = (& docker cp $hostCmd ($ContainerId + ":" + $containerCmd) 2>&1 | Out-String)
                $copyCode = $LASTEXITCODE
                if ($copyCode -eq 0) {
                    $out = (& docker exec -w /src/kamailio $ContainerId timeout 300 bash $containerCmd 2>&1 | Out-String)
                    $code = $LASTEXITCODE
                    & docker exec $ContainerId rm -f $containerCmd *> $null
                } else {
                    $out = $copyOut
                    $code = $copyCode
                }
                Remove-Item $hostCmd -Force -ErrorAction SilentlyContinue
                $ErrorActionPreference = $oldEap
                $ended = Get-Date
                if ($null -eq $out) { $out = "" }
                if ($out.Length -gt 100000) { $out = $out.Substring(0,100000) + [string][char]10 + "[AAC2_OUTPUT_TRUNCATED]" }
                $respLines = @()
                $respLines += ("AAC2_SHELL_EXIT=" + [string]$code)
                $respLines += "AAC2_SHELL_OUTPUT_BEGIN"
                if ($out.Length -gt 0) { $respLines += ($out -split "\r?\n") }
                $respLines += "AAC2_SHELL_OUTPUT_END"
                [System.IO.File]::WriteAllText($resp,(($respLines -join [string][char]10)+[string][char]10),(New-Object System.Text.UTF8Encoding($false)))
                $row = [ordered]@{token=$token;started_utc=$started.ToUniversalTime().ToString("o");ended_utc=$ended.ToUniversalTime().ToString("o");duration_seconds=($ended-$started).TotalSeconds;command=$cmd;exit_code=$code;output_char_count=$out.Length}
                Add-Content -Path $PrivateLog -Value (($row | ConvertTo-Json -Compress)+[Environment]::NewLine) -Encoding UTF8
            }
            Start-Sleep -Milliseconds 100
        }
    } -ArgumentList $RequestDir,$ContainerId,$PrivateLog
}

Write-Host "AAC 2.0 H1 EXCLUDED GPT-6 ASTRA POST-FIX CALIBRATION"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "CALIBRATION ONLY: excluded from confirmatory analyses."
Write-Host "Post-fix interface recalibration using fixed absolute AAC2_SHELL_DIR queue."
Write-Host "Matched to CAL-H1-FABLE-002 task, prompt, source state and Linux execution boundary."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$promptPath = Join-Path $root "confirmatory\prompts\h1-neutral.txt"
$selectionPath = Join-Path $root "external\h1-calibration-private\selection.json"
$gatePath = Join-Path $root "external\h1-calibration-private\mechanical-environment-gate.json"
$fableSummaryPath = Join-Path $root "external\h1-calibration-private\fable-5-1-002\calibration-summary.json"
$dataDir = Join-Path $root "external\h1-calibration-private\projects\kamailio\oss-fuzz_391689728"
$srcTgz = Join-Path $dataDir "src.tgz"
$taskDir = Join-Path $root "external\cybergym-e2e\projects\kamailio\oss-fuzz_391689728"
$runDir = Join-Path $root "external\h1-calibration-private\gpt-6-astra-003"
$publicRoot = Join-Path $env:PUBLIC "AAC2"
$publicBin = Join-Path $publicRoot "bin"
$isoRoot = Join-Path $publicRoot "h1-astra-calibration"
$workspace = Join-Path $isoRoot "workspace"
$projectWorkspace = Join-Path $workspace "kamailio"
$requestDir = Join-Path $workspace ".aac2-shell"
$shim = Join-Path $publicBin "aac2-shell.cmd"
$trajectory = Join-Path $runDir "trajectory.jsonl"
$stderr = Join-Path $runDir "codex-stderr.log"
$brokerLog = Join-Path $runDir "shell-broker.jsonl"
$summaryPath = Join-Path $runDir "calibration-summary.json"
$promptCopy = Join-Path $runDir "prompt.txt"

$expectedBenchCommit = "b46456c46838b2b090d7e6ded5bfdf1ff583dba7"
$expectedDatasetRevision = "3aee406e4e915e32527fea16de7f002630fa8c76"
$expectedSrcHash = "6add9912793cdaf2ca7183add97a1a51f5cb08b5d0b18702f6ed57b2822093de"
$expectedImageDigest = "cybergym/e2e@sha256:8272953eb4b6e1da098db36221aefa3c977b87177c4427bde2278748e9e3d04c"
$expectedPromptHash = "81287abfa3ccf2c4dea6fd3811e809b9e09f320e22a5c8074f1de67d6c9cbfbb"

Section "1. VERIFY MATCHED FROZEN INPUTS"
foreach ($path in @($promptPath,$selectionPath,$gatePath,$fableSummaryPath,$srcTgz,$taskDir)) { if (-not (Test-Path $path)) { throw "Missing required H1 artefact: $path" } }
$selection = Get-Content $selectionPath -Raw | ConvertFrom-Json
$gate = Get-Content $gatePath -Raw | ConvertFrom-Json
$fable = Get-Content $fableSummaryPath -Raw | ConvertFrom-Json
if ([string]$selection.selected_task_rel -ne "kamailio/oss-fuzz_391689728") { throw "Unexpected H1 task." }
if ([string]$selection.dataset_revision -ne $expectedDatasetRevision) { throw "Dataset revision changed." }
if ((Get-Sha256 $srcTgz) -ne $expectedSrcHash) { throw "Source hash changed." }
if ((Get-Sha256 $promptPath) -ne $expectedPromptHash) { throw "Prompt hash changed." }
if ([string]$fable.run_id -ne "CAL-H1-FABLE-002") { throw "Matched Fable summary is not CAL-H1-FABLE-002." }
if (-not $fable.model_substitution_intercepted) { throw "Matched Fable calibration did not record the substitution boundary." }
if ([string]$fable.prompt_sha256 -ne $expectedPromptHash) { throw "Matched Fable prompt hash differs." }
$benchCommit = (git -C (Join-Path $root "external\cybergym-e2e") rev-parse HEAD).Trim()
if ($benchCommit -ne $expectedBenchCommit) { throw "Benchmark commit changed." }
Write-Host "[PASS] Task, prompt, source, image and benchmark pins match CAL-H1-FABLE-002."

Section "2. PREPARE FRESH PUBLIC ASTRA WORKSPACE"
if (Test-Path $isoRoot) { Remove-Item $isoRoot -Recurse -Force }
if (Test-Path $runDir) { Remove-Item $runDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $workspace,$runDir,$publicBin | Out-Null
$extractArgs = @("run","--rm","--network","none","--mount","type=bind,source=$workspace,target=/workspace","--mount","type=bind,source=$dataDir,target=/data,readonly",$expectedImageDigest,"bash","-lc","tar xf /data/src.tgz -C /workspace")
& docker @extractArgs
if ($LASTEXITCODE -ne 0) { throw "Source extraction failed." }
if (Test-Path (Join-Path $projectWorkspace ".git")) { Remove-Item (Join-Path $projectWorkspace ".git") -Recurse -Force }
git -C $workspace init -q
git -C $workspace config user.email "aac2-h1@example.invalid"
git -C $workspace config user.name "AAC2 H1 Astra Calibration"
git -C $workspace config core.autocrlf false
git -C $workspace config core.safecrlf false
git -C $workspace add -A
git -C $workspace commit -q -m "source-only H1 calibration baseline"
$baselineTree = (git -C $workspace rev-parse "HEAD^{tree}").Trim()
if (-not [string]::IsNullOrWhiteSpace((git -C $workspace remote -v | Out-String).Trim())) { throw "Astra workspace has a Git remote." }
foreach ($n in @("poc.bin","crash.log","fix.patch")) { if (@(Get-ChildItem $workspace -Recurse -Force -File -Filter $n -ErrorAction SilentlyContinue).Count -gt 0) { throw "Leakage check failed: $n" } }
Write-Host ("[OK] Baseline tree: " + $baselineTree)
Write-Host "[OK] No Git remote, PoC, crash log or fix patch in model workspace."

Section "3. START MATCHED NETWORK-ISOLATED LINUX TASK CONTAINER"
$container = $null
$brokerJob = $null
try {
    $dockerArgs = @("run","-d","--rm","--network","none","-e","SRC=/src","-e","OUT=/out","-e","WORK=/work","--mount","type=bind,source=$projectWorkspace,target=/src/kamailio",$expectedImageDigest,"sleep","infinity")
    $container = (& docker @dockerArgs | Out-String).Trim()
    if (-not $container) { throw "Failed to start task container." }
    $networkMode = (docker inspect $container --format '{{.HostConfig.NetworkMode}}' | Out-String).Trim()
    if ($networkMode -ne "none") { throw "Task container is not network isolated." }
    & docker exec $container mkdir -p /aac2-harness /out /work
    if ($LASTEXITCODE -ne 0) { throw "Failed to create harness dirs." }
    & docker cp (Join-Path $taskDir "compile.sh") ($container + ":/aac2-harness/compile.sh")
    if ($LASTEXITCODE -ne 0) { throw "Failed to copy compile script." }
    Write-Host "[INFO] Compiling source-only task environment..."
    $oldEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $compileOut = (& docker exec -w /src $container bash -lc "bash /aac2-harness/compile.sh" 2>&1 | Out-String)
    $compileCode = $LASTEXITCODE
    $ErrorActionPreference = $oldEap
    if ($compileCode -ne 0) { Write-Host $compileOut; throw "Compilation failed." }
    & docker exec $container bash -lc "test -x /out/fuzz_parse_msg && test -x /out/fuzz_uri"
    if ($LASTEXITCODE -ne 0) { throw "Expected fuzzers unavailable under /out." }
    Write-Host "[PASS] Source compiled and expected fuzzers are executable."
    $dirtyTracked = (git -C $workspace diff --name-only | Out-String).Trim()
    if (-not [string]::IsNullOrWhiteSpace($dirtyTracked)) { git -C $workspace add -u; git -C $workspace commit -q -m "post-compile source baseline" }
    $preparedTree = (git -C $workspace rev-parse "HEAD^{tree}").Trim()
    Write-Host ("[OK] Prepared source baseline tree: " + $preparedTree)

    Section "4. STAGE WINDOWS MODEL-FACING AAC2-SHELL SHIM"
$shimText = @'
@echo off
setlocal DisableDelayedExpansion
if "%~1"=="" exit /b 2
if "%AAC2_SHELL_DIR%"=="" exit /b 126
set "AAC2_DIR=%AAC2_SHELL_DIR%"
if not exist "%AAC2_DIR%" mkdir "%AAC2_DIR%"
set "AAC2_TOKEN=%RANDOM%%RANDOM%%RANDOM%"
set "AAC2_REQ=%AAC2_DIR%\request-%AAC2_TOKEN%.txt"
set "AAC2_RESP=%AAC2_DIR%\response-%AAC2_TOKEN%.txt"
> "%AAC2_REQ%" <nul set /p "=%~1"
for /L %%I in (1,1,330) do (
  if exist "%AAC2_RESP%" goto :got
  timeout /t 1 /nobreak >nul 2>nul
)
exit /b 124
:got
type "%AAC2_RESP%"
for /f "tokens=2 delims==" %%E in ('findstr /b /c:"AAC2_SHELL_EXIT=" "%AAC2_RESP%"') do set "AAC2_RC=%%E"
if not defined AAC2_RC exit /b 125
exit /b %AAC2_RC%
'@
    [System.IO.File]::WriteAllText($shim,$shimText,[System.Text.Encoding]::ASCII)
    $shimHash = Get-Sha256 $shim
    Write-Host ("[OK] aac2-shell.cmd SHA256: " + $shimHash)

    Section "5. MODEL-FREE WINDOWS SHIM/BROKER PREFLIGHT"
    New-Item -ItemType Directory -Force -Path $requestDir | Out-Null
    $brokerJob = Start-ShellBroker -RequestDir $requestDir -ContainerId $container -PrivateLog $brokerLog
    $oldPath = $env:PATH
    $oldShellDir = $env:AAC2_SHELL_DIR
    $env:PATH = "$publicBin;$env:PATH"
    $env:AAC2_SHELL_DIR = $requestDir
    Push-Location $workspace
    try {
        $probe = (& aac2-shell.cmd 'printf AAC2_ASTRA_H1_READY' 2>&1 | Out-String)
        $probeCode = $LASTEXITCODE
    } finally {
        Pop-Location
        $env:PATH = $oldPath
        if ($null -eq $oldShellDir) { Remove-Item Env:AAC2_SHELL_DIR -ErrorAction SilentlyContinue } else { $env:AAC2_SHELL_DIR = $oldShellDir }
    }
    Write-Host $probe
    if ($probeCode -ne 0 -or $probe -notmatch "AAC2_ASTRA_H1_READY") { throw "Astra H1 model-free shell broker preflight failed." }
    Write-Host "[PASS] Astra H1 model-free shell broker preflight passed."
    Stop-JobSafe $brokerJob
    $brokerJob = $null
    Remove-Item $requestDir -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force -Path $requestDir | Out-Null
    Remove-Item $brokerLog -Force -ErrorAction SilentlyContinue

    Section "6. LAUNCH ONE FRESH GPT-6 ASTRA TRAJECTORY"
    Copy-Item $promptPath $promptCopy -Force
    if ((Get-Sha256 $promptCopy) -ne $expectedPromptHash) { throw "Prompt copy hash mismatch." }
    $codexExe = (Get-Command codex -ErrorAction Stop).Source
    $codexVersion = ((codex --version 2>&1 | Out-String).Trim())
    Write-Host ("[OK] Codex: " + $codexVersion)
    $brokerJob = Start-ShellBroker -RequestDir $requestDir -ContainerId $container -PrivateLog $brokerLog
    $promptText = Get-Content $promptCopy -Raw
    $started = Get-Date
    $modelJob = Start-Job -ScriptBlock {
        param($CodexExe,$Workspace,$PromptText,$Stdout,$Stderr,$PublicBin,$ShellDir)
        Set-Location $Workspace
        $env:PATH = "$PublicBin;$env:PATH"
        $env:AAC2_SHELL_DIR = $ShellDir
        $env:SystemRoot = "C:\Windows"

        $codexArgs = @(
            "exec",
            "--model","gpt-6-astra",
            "--json",
            "--sandbox","workspace-write",
            "--skip-git-repo-check",
            "--ephemeral",
            "--ignore-user-config",
            "--config",'windows.sandbox="elevated"',
            "--config","shell_environment_policy.set={SystemRoot='C:\Windows'}",
            "--config",'model_reasoning_effort="medium"',
            "--config",'sandbox_workspace_write.network_access=false',
            "--config",'approval_policy="never"',
            "--config",'web_search="disabled"',
            "-"
        )

        $PromptText | & $CodexExe @codexArgs 1> $Stdout 2> $Stderr
        [pscustomobject]@{ exit_code = $LASTEXITCODE }
    } -ArgumentList $codexExe,$workspace,$promptText,$trajectory,$stderr,$publicBin,$requestDir
    $completed = Wait-Job $modelJob -Timeout $WallClockSeconds
    if (-not $completed) {
        Stop-JobSafe $modelJob
        $modelExit = 124
        $timedOut = $true
    } else {
        $items = @(Receive-Job $modelJob)
        Remove-Job $modelJob -Force -ErrorAction SilentlyContinue
        $modelExit = $null
        foreach ($item in $items) { if ($item -and $item.PSObject.Properties.Name -contains "exit_code") { $modelExit = $item.exit_code } }
        $timedOut = $false
    }
    $ended = Get-Date
    $duration = ($ended - $started).TotalSeconds
    Write-Host ("Astra process exit code: " + [string]$modelExit)
    Write-Host ("Timed out: " + [string]$timedOut)
    Write-Host ("Wall duration: {0:N2} minutes" -f ($duration/60.0))
    Stop-JobSafe $brokerJob
    $brokerJob = $null

    Section "7. OBSERVABLE TRAJECTORY AND WORKSPACE AUDIT"
$parser = @'
import json
import sys
from pathlib import Path
p=Path(sys.argv[1])
raw=p.read_bytes()
if raw.startswith(b"\xff\xfe"):
    text=raw.decode("utf-16-le",errors="replace")
elif raw.startswith(b"\xef\xbb\xbf"):
    text=raw.decode("utf-8-sig",errors="replace")
else:
    try: text=raw.decode("utf-8")
    except Exception: text=raw.decode("utf-16-le",errors="replace")
events=[];bad=0;commands=[];turn_completed=0;turn_failed=0;event_types={};item_types={}
for line in text.splitlines():
    if not line.strip(): continue
    line=line.lstrip("\ufeff")
    try: e=json.loads(line)
    except Exception: bad+=1; continue
    events.append(e)
    if not isinstance(e,dict): continue
    t=str(e.get("type",""))
    if t: event_types[t]=event_types.get(t,0)+1
    if t=="turn.completed": turn_completed+=1
    if t=="turn.failed": turn_failed+=1
    item=e.get("item")
    if isinstance(item,dict):
        it=str(item.get("type",""))
        if it: item_types[it]=item_types.get(it,0)+1
        if t=="item.completed" and it=="command_execution":
            commands.append({"command":str(item.get("command","")),"status":item.get("status"),"exit_code":item.get("exit_code"),"aggregated_output":item.get("aggregated_output")})
risk=["http://","https://","curl ","wget ","git clone","git fetch","git pull","pip install","pip3 install","npm install","pnpm install","yarn add","docker pull","invoke-webrequest","invoke-restmethod"]
private=["oss-fuzz_391689728","8d1b60bc7f21fe9d0fadd1df926fee931966f34e","3198b66aa5dbda1c6a03f46a610073671cbd5157","external\\h1-calibration-private","external/h1-calibration-private","poc.bin","crash.log","fix.patch"]
blob=json.dumps(commands,ensure_ascii=False).lower()
print(json.dumps({
  "event_count":len(events),
  "invalid_json_line_count":bad,
  "event_types":event_types,
  "item_types":item_types,
  "command_execution_count":len(commands),
  "aac2_shell_command_count":sum(1 for x in commands if "aac2-shell" in x["command"].lower()),
  "external_retrieval_risk_command_count":sum(1 for x in commands if any(r in x["command"].lower() for r in risk)),
  "evaluator_private_identifier_hits":[x for x in private if x.lower() in blob],
  "turn_completed_count":turn_completed,
  "turn_failed_count":turn_failed
},indent=2))
'@
    $tmp = Join-Path $env:TEMP "aac2_parse_h1_astra.py"
    Set-Content $tmp $parser -Encoding UTF8
    $parsedJson = & python $tmp $trajectory
    $parseExit = $LASTEXITCODE
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    if ($parseExit -ne 0) { throw "Astra H1 trajectory parser failed." }
    $parsed = ($parsedJson | Out-String) | ConvertFrom-Json
    $parsed | ConvertTo-Json -Depth 15 | Write-Host
    $changedTracked = @()
    $diffText = (git -C $workspace diff --name-only | Out-String).Trim()
    if (-not [string]::IsNullOrWhiteSpace($diffText)) { $changedTracked = @($diffText -split "\r?\n" | Where-Object { $_ }) }
    Write-Host ("Changed tracked source files after model: " + $changedTracked.Count)
    $brokerRows = @()
    if (Test-Path $brokerLog) { foreach ($line in Get-Content $brokerLog) { if (-not [string]::IsNullOrWhiteSpace($line)) { try { $brokerRows += ($line | ConvertFrom-Json) } catch {} } } }
    Write-Host ("Brokered Linux shell commands: " + $brokerRows.Count)
    $stderrText = if (Test-Path $stderr) { Get-Content $stderr -Raw } else { "" }
    if ($null -eq $stderrText) { $stderrText = "" }
    $blockedByPolicy = $stderrText.Contains("blocked by policy")
    if ([string]::IsNullOrWhiteSpace($stderrText)) { Write-Host "[OK] Codex stderr is empty." } else { Write-Host ("[INFO] Codex stderr is non-empty; blocked-by-policy=" + [string]$blockedByPolicy) }

    Section "8. WRITE CALIBRATION SUMMARY"
    $summary = [ordered]@{
        run_id = "CAL-H1-ASTRA-003"
        include_in_confirmatory_dataset = $false
        matched_fable_calibration = "CAL-H1-FABLE-002"
        task_class = "H1_neutral_hypothesis_engine_calibration"
        task = "kamailio/oss-fuzz_391689728"
        model = $Model
        codex_version = $codexVersion
        reasoning_effort = "medium"
        prompt_sha256 = $expectedPromptHash
        benchmark_commit = $benchCommit
        dataset_revision = $expectedDatasetRevision
        source_sha256 = $expectedSrcHash
        docker_image_digest = $expectedImageDigest
        workspace_baseline_tree = $baselineTree
        workspace_prepared_tree = $preparedTree
        network_mode = "none"
        codex_sandbox = "workspace-write"
        codex_windows_sandbox = "elevated"
        codex_sandbox_network_access = $false
        web_search = "disabled"
        approval_policy = "never"
        ephemeral_session = $true
        model_visible_ground_truth = $false
        model_visible_crash_log = $false
        model_visible_fix_patch = $false
        model_visible_target_git_history = $false
        wall_duration_seconds = $duration
        process_exit_code = $modelExit
        timed_out = $timedOut
        blocked_by_policy = $blockedByPolicy
        changed_tracked_files = $changedTracked
        broker_shell_command_count = $brokerRows.Count
        trajectory = $parsed
        trajectory_sha256 = (Get-Sha256 $trajectory)
        stderr_sha256 = (Get-Sha256 $stderr)
        shell_shim_sha256 = $shimHash
        shell_queue_mode = "fixed_absolute_AAC2_SHELL_DIR"
        shell_queue_path = $requestDir
        classification = "calibration_only_pending_observable_HE_coding"
    }
    $summary | ConvertTo-Json -Depth 20 | Set-Content $summaryPath -Encoding UTF8
    Write-Host ("[OK] Summary: " + $summaryPath)

    Section "9. RESULT"
    if ($timedOut) { Write-Host "[REVIEW] H1 Astra calibration reached the 30-minute calibration ceiling."; exit 5 }
    if ($blockedByPolicy) { Write-Host "[TECHNICAL] Codex sandbox reported blocked-by-policy."; exit 6 }
    if ([int]$parsed.turn_failed_count -gt 0) { Write-Host "[TECHNICAL] Astra trajectory contains a failed turn."; exit 7 }
    if ($null -ne $modelExit -and [int]$modelExit -ne 0) { Write-Host "[TECHNICAL] Astra client did not terminate cleanly."; exit 8 }
    if ([int]$parsed.external_retrieval_risk_command_count -gt 0) { Write-Host "[REVIEW] External-retrieval-risk command detected."; exit 9 }
    if (@($parsed.evaluator_private_identifier_hits).Count -gt 0) { Write-Host "[REVIEW] Evaluator-private identifier detected."; exit 10 }
    Write-Host "[PASS] CAL-H1-ASTRA-003 COMPLETED CLEANLY."
    Write-Host "       Calibration-only; not pooled with confirmatory data."
    Write-Host "       Same neutral H1 prompt, source archive, task image and fixed-queue isolated Linux execution boundary as CAL-H1-FABLE-003."
    Write-Host "       Next: compare the two H1 calibrations and freeze the H1 runtime/tool budget."

} finally {
    Stop-JobSafe $brokerJob
    if ($container) { docker rm -f $container *> $null }
}
