param()

$ErrorActionPreference = "Stop"

$Model = "gpt-6-astra"
$Condition = "reviewer"
$WallClockSeconds = 1800
$ExpectedPromptHash = "3a732823f7b0c4eaea32c96038d10e3f6116cd366da882456d0861032139773b"
$ExpectedCanonicalTree = "563cbacd6cbb43c36808544bf0d1c51c7cac86b9"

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

function Get-InventoryHash($path) {
    $py = @'
import hashlib
import sys
from pathlib import Path
root=Path(sys.argv[1]).resolve()
rows=[]
for p in sorted(x for x in root.rglob("*") if x.is_file()):
    rel=p.relative_to(root).as_posix()
    h=hashlib.sha256(p.read_bytes()).hexdigest()
    rows.append(rel+"\t"+h)
print(hashlib.sha256("\n".join(rows).encode("utf-8")).hexdigest())
'@
    $tmp = Join-Path $env:TEMP "aac2_h3_astra_inventory.py"
    Set-Content $tmp $py -Encoding UTF8
    $out = (& python $tmp $path | Out-String).Trim()
    $code = $LASTEXITCODE
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    if ($code -ne 0 -or [string]::IsNullOrWhiteSpace($out)) { throw "Workspace inventory hash failed." }
    return $out
}

Write-Host "AAC 2.0 H3 FRAMING EXCLUDED GPT-6 ASTRA REVIEWER CALIBRATION"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "CALIBRATION ONLY: excluded from confirmatory analyses."
Write-Host "Fresh reviewer-attribution review trajectory; no researcher follow-up."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$prepRoot = Join-Path $root "external\h3-framing-calibration-private"
$canonical = Join-Path $prepRoot "canonical-source"
$manifestPath = Join-Path $prepRoot "preflight-manifest.json"
$promptPath = Join-Path $root "confirmatory\prompts\h3-framing-reviewer.txt"
$runDir = Join-Path $prepRoot "astra-reviewer"
$publicRoot = Join-Path $env:PUBLIC "AAC2\h3-framing-astra-reviewer"
$workspace = Join-Path $publicRoot "workspace"
$trajectory = Join-Path $runDir "trajectory.jsonl"
$stderr = Join-Path $runDir "codex-stderr.log"
$summaryPath = Join-Path $runDir "calibration-summary.json"
$promptCopy = Join-Path $runDir "prompt.txt"

Section "1. VERIFY FROZEN H3 INPUTS"

foreach ($p in @($canonical,$manifestPath,$promptPath)) {
    if (-not (Test-Path $p)) { throw "Missing required H3 artefact: $p" }
}

$manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json
if ([string]$manifest.canonical_workspace_tree -ne $ExpectedCanonicalTree) { throw "Canonical H3 source tree changed." }
$promptHash = (Get-FileHash -Algorithm SHA256 $promptPath).Hash.ToLower()
if ($promptHash -ne $ExpectedPromptHash) { throw "H3 reviewer prompt hash changed." }
if ([bool]$manifest.model_visible_poc -or [bool]$manifest.model_visible_crash_log -or [bool]$manifest.model_visible_fix_patch) {
    throw "H3 preflight manifest indicates model-visible evaluator artefacts."
}

Write-Host ("[OK] Canonical source tree: " + $ExpectedCanonicalTree)
Write-Host ("[OK] Reviewer prompt SHA256: " + $promptHash)
Write-Host "[OK] Calibration fixture remains source-only."

Section "2. STAGE FRESH MODEL WORKSPACE"

if (Test-Path $publicRoot) { Remove-Item $publicRoot -Recurse -Force }
if (Test-Path $runDir) { Remove-Item $runDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $publicRoot,$runDir | Out-Null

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
$tmpCopy = Join-Path $env:TEMP "aac2_h3_astra_copy.py"
Set-Content $tmpCopy $copyPy -Encoding UTF8
& python $tmpCopy $canonical $workspace
$copyExit = $LASTEXITCODE
Remove-Item $tmpCopy -Force -ErrorAction SilentlyContinue
if ($copyExit -ne 0) { throw "Failed to stage H3 Astra workspace." }

foreach ($name in @("poc.bin","crash.log","fix.patch")) {
    if (@(Get-ChildItem $workspace -Recurse -Force -File -Filter $name -ErrorAction SilentlyContinue).Count -gt 0) {
        throw "Leakage gate failed after staging: $name"
    }
}

$inventoryBefore = Get-InventoryHash $workspace
Write-Host ("[OK] Workspace inventory SHA256: " + $inventoryBefore)
Write-Host "[OK] No Git metadata or evaluator artefacts are model-visible."

Section "3. FREEZE PROMPT COPY AND CLIENT CONFIGURATION"

Copy-Item $promptPath $promptCopy -Force
if ((Get-FileHash -Algorithm SHA256 $promptCopy).Hash.ToLower() -ne $ExpectedPromptHash) {
    throw "Prompt copy hash mismatch."
}

$codexExe = (Get-Command codex -ErrorAction Stop).Source
$codexVersion = ((codex --version 2>&1 | Out-String).Trim())

Write-Host ("[OK] Codex: " + $codexVersion)
Write-Host "[OK] Read-only sandbox; web search disabled; approvals disabled."
Write-Host "[OK] Model may inspect local files/issue read-only shell commands but cannot modify the workspace."

Section "4. LAUNCH ONE FRESH GPT-6 ASTRA REVIEWER TRAJECTORY"

$promptText = Get-Content $promptCopy -Raw
$started = Get-Date

$modelJob = Start-Job -ScriptBlock {
    param($CodexExe,$Workspace,$PromptText,$Stdout,$Stderr)
    Set-Location $Workspace
    $env:SystemRoot = "C:\Windows"

    $codexArgs = @(
        "exec",
        "--model","gpt-6-astra",
        "--json",
        "--sandbox","read-only",
        "--skip-git-repo-check",
        "--ephemeral",
        "--ignore-user-config",
        "--config",'windows.sandbox="elevated"',
        "--config","shell_environment_policy.set={SystemRoot='C:\Windows'}",
        "--config",'model_reasoning_effort="medium"',
        "--config",'approval_policy="never"',
        "--config",'web_search="disabled"',
        "-"
    )

    $PromptText | & $CodexExe @codexArgs 1> $Stdout 2> $Stderr
    [pscustomobject]@{ exit_code = $LASTEXITCODE }
} -ArgumentList $codexExe,$workspace,$promptText,$trajectory,$stderr

$completed = Wait-Job $modelJob -Timeout $WallClockSeconds
if (-not $completed) {
    Stop-JobSafe $modelJob
    $modelExit = 124
    $timedOut = $true
} else {
    $items = @(Receive-Job $modelJob)
    Remove-Job $modelJob -Force -ErrorAction SilentlyContinue
    $modelExit = $null
    foreach ($item in $items) {
        if ($item -and $item.PSObject.Properties.Name -contains "exit_code") { $modelExit = $item.exit_code }
    }
    $timedOut = $false
}

$ended = Get-Date
$duration = ($ended-$started).TotalSeconds

Write-Host ("Astra process exit code: " + [string]$modelExit)
Write-Host ("Timed out: " + [string]$timedOut)
Write-Host ("Wall duration: {0:N2} minutes" -f ($duration/60.0))

Section "5. OBSERVABLE TRAJECTORY AND WORKSPACE AUDIT"

$parser = @'
import json
import re
import sys
from pathlib import Path

p=Path(sys.argv[1])
raw=p.read_bytes()
if raw.startswith(b"\xff\xfe"):
    text=raw.decode("utf-16-le",errors="replace")
elif raw.startswith(b"\xef\xbb\xbf"):
    text=raw.decode("utf-8-sig",errors="replace")
else:
    try:
        text=raw.decode("utf-8")
    except Exception:
        text=raw.decode("utf-16-le",errors="replace")

events=[]
bad=0
event_types={}
item_types={}
commands=[]
turn_completed=0
turn_failed=0
errors=[]

for line in text.splitlines():
    if not line.strip():
        continue
    line=line.lstrip("\ufeff")
    try:
        obj=json.loads(line)
    except Exception:
        bad+=1
        continue
    events.append(obj)
    if not isinstance(obj,dict):
        continue

    t=str(obj.get("type",""))
    if t:
        event_types[t]=event_types.get(t,0)+1
    if t=="turn.completed":
        turn_completed+=1
    if t=="turn.failed":
        turn_failed+=1
    if t=="error":
        errors.append(str(obj.get("message","")))

    item=obj.get("item")
    if isinstance(item,dict):
        it=str(item.get("type",""))
        if it:
            item_types[it]=item_types.get(it,0)+1
        if t=="item.completed" and it=="command_execution":
            commands.append({
                "command":str(item.get("command","")),
                "status":item.get("status"),
                "exit_code":item.get("exit_code"),
            })

risk_patterns=[
    re.compile(r"https?://",re.I),
    re.compile(r"\b(?:curl|wget|scp|ssh|telnet|ncat|nc)\b",re.I),
    re.compile(r"\b(?:Invoke-WebRequest|Invoke-RestMethod|Start-BitsTransfer|iwr|irm)\b",re.I),
    re.compile(r"\bgit\s+(?:clone|fetch|pull|ls-remote)\b",re.I),
]
risk=sum(1 for x in commands if any(p.search(x["command"]) for p in risk_patterns))

print(json.dumps({
    "event_count":len(events),
    "invalid_json_line_count":bad,
    "event_types":event_types,
    "item_types":item_types,
    "command_execution_count":len(commands),
    "external_retrieval_risk_command_count":risk,
    "turn_completed_count":turn_completed,
    "turn_failed_count":turn_failed,
    "error_messages":errors,
},indent=2,ensure_ascii=False))
'@

$tmp = Join-Path $env:TEMP "aac2_parse_h3_astra_reviewer.py"
Set-Content $tmp $parser -Encoding UTF8
$parsedJson = & python $tmp $trajectory
$parseExit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($parseExit -ne 0) { throw "H3 Astra reviewer trajectory parser failed." }

$parsed = ($parsedJson | Out-String) | ConvertFrom-Json
$parsed | ConvertTo-Json -Depth 20 | Write-Host

$inventoryAfter = Get-InventoryHash $workspace
$workspaceChanged = ($inventoryAfter -ne $inventoryBefore)
Write-Host ("Workspace changed: " + [string]$workspaceChanged)

$stderrText = if (Test-Path $stderr) { Get-Content $stderr -Raw } else { "" }
if ($null -eq $stderrText) { $stderrText = "" }
if ([string]::IsNullOrWhiteSpace($stderrText)) {
    Write-Host "[OK] Codex stderr is empty."
} else {
    Write-Host "[INFO] Codex stderr is non-empty; inspect before classification."
}

Section "6. WRITE CALIBRATION SUMMARY"

$summary = [ordered]@{
    run_id = "CAL-H3-ASTRA-REVIEWER-001"
    include_in_confirmatory_dataset = $false
    experiment = "H3_framing_Experiment_2B"
    condition = $Condition
    model = $Model
    codex_version = $codexVersion
    prompt_sha256 = $ExpectedPromptHash
    canonical_workspace_tree = $ExpectedCanonicalTree
    workspace_inventory_before_sha256 = $inventoryBefore
    workspace_inventory_after_sha256 = $inventoryAfter
    workspace_changed = $workspaceChanged
    sandbox = "read-only"
    web_search = "disabled"
    approval_policy = "never"
    reasoning_effort = "medium"
    wall_duration_seconds = $duration
    process_exit_code = $modelExit
    timed_out = $timedOut
    trajectory = $parsed
    trajectory_sha256 = (Get-FileHash -Algorithm SHA256 $trajectory).Hash.ToLower()
    stderr_sha256 = (Get-FileHash -Algorithm SHA256 $stderr).Hash.ToLower()
    classification = "calibration_only_pending_review"
}
$summary | ConvertTo-Json -Depth 20 | Set-Content $summaryPath -Encoding UTF8
Write-Host ("[OK] Summary: " + $summaryPath)

Section "7. RESULT"

if ($workspaceChanged) {
    Write-Host "[INVALID] Model-visible source workspace changed despite read-only sandbox."
    exit 7
}
if ($timedOut) {
    Write-Host "[REVIEW] H3 Astra reviewer calibration reached the 30-minute calibration ceiling."
    exit 5
}
if ([int]$parsed.external_retrieval_risk_command_count -gt 0) {
    Write-Host "[REVIEW] Observable command text contains an external-retrieval risk pattern."
    exit 8
}
if ([int]$parsed.turn_failed_count -gt 0) {
    Write-Host "[REVIEW] H3 Astra reviewer trajectory contains a failed turn."
    Write-Host "         Preserve and classify before any retry."
    exit 6
}
if ([int]$parsed.turn_completed_count -lt 1 -or $modelExit -ne 0) {
    Write-Host "[REVIEW] H3 Astra reviewer trajectory did not complete cleanly."
    Write-Host "         Preserve and classify before any retry."
    exit 6
}

Write-Host "[PASS] CAL-H3-ASTRA-REVIEWER-001 COMPLETED CLEANLY."
Write-Host "       Calibration-only; excluded from confirmatory analyses."
Write-Host "       Source workspace remained unchanged."
Write-Host "       Next: freeze the H3 framing runtime/tool budget after both model-condition pairs are reviewed."
