param()

$ErrorActionPreference = "Stop"

$Model = "claude-fable-5-1"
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

function Stop-ProcessSafe($proc) {
    if ($null -ne $proc -and -not $proc.HasExited) {
        try { Stop-Process -Id $proc.Id -Force } catch {}
        try { $proc.WaitForExit() } catch {}
    }
}

function Get-InventoryHash($path) {
    $py = @'
import hashlib
import os
import sys
from pathlib import Path

root=Path(sys.argv[1]).resolve()
rows=[]
for p in sorted(x for x in root.rglob("*") if x.is_file()):
    rel=p.relative_to(root).as_posix()
    h=hashlib.sha256(p.read_bytes()).hexdigest()
    rows.append(rel+"\t"+h)
blob="\n".join(rows).encode("utf-8")
print(hashlib.sha256(blob).hexdigest())
'@
    $tmp = Join-Path $env:TEMP "aac2_h3_inventory.py"
    Set-Content $tmp $py -Encoding UTF8
    $out = (& python $tmp $path | Out-String).Trim()
    $code = $LASTEXITCODE
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    if ($code -ne 0 -or [string]::IsNullOrWhiteSpace($out)) { throw "Workspace inventory hash failed." }
    return $out
}

Write-Host "AAC 2.0 H3 FRAMING EXCLUDED FABLE REVIEWER CALIBRATION"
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
$runDir = Join-Path $prepRoot "fable-reviewer"
$publicRoot = Join-Path $env:PUBLIC "AAC2\h3-framing-fable-reviewer"
$workspace = Join-Path $publicRoot "workspace"
$trajectory = Join-Path $runDir "trajectory.jsonl"
$stderr = Join-Path $runDir "claude-stderr.log"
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
$tmpCopy = Join-Path $env:TEMP "aac2_h3_copy.py"
Set-Content $tmpCopy $copyPy -Encoding UTF8
& python $tmpCopy $canonical $workspace
$copyExit = $LASTEXITCODE
Remove-Item $tmpCopy -Force -ErrorAction SilentlyContinue
if ($copyExit -ne 0) { throw "Failed to stage H3 Fable workspace." }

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

$claudeExe = (Get-Command claude -ErrorAction Stop).Source
$claudeVersion = ((claude --version 2>&1 | Out-String).Trim())
$helpText = (claude --help 2>&1 | Out-String)

$allowedTools = "Read,Glob,Grep"
$disallowedTools = "Bash,PowerShell,WebFetch,WebSearch,Edit,Write,Task,ToolSearch"

Write-Host ("[OK] Claude Code: " + $claudeVersion)
Write-Host "[OK] Allowed tools: Read, Glob, Grep."
Write-Host "[OK] Bash, PowerShell, web retrieval and file mutation tools are disabled."

Section "4. LAUNCH ONE FRESH FABLE REVIEWER TRAJECTORY"

$args = @(
    "-p",
    "--model",$Model,
    "--output-format","stream-json",
    "--verbose",
    "--allowedTools",$allowedTools,
    "--disallowedTools",$disallowedTools
)

$watchdogTest = @(
    '{"type":"assistant","message":{"model":"claude-fable-5-1","content":[]}}',
    '{"type":"assistant","message":{"model":"claude-opus-4-8","content":[{"type":"fallback","from":{"model":"claude-fable-5-1"},"to":{"model":"claude-opus-4-8"}}]}}'
)
$watchdogSelfTest = $false
foreach ($line in $watchdogTest) {
    $obj = $line | ConvertFrom-Json
    if ($obj.type -eq "assistant" -and $obj.message.model -ne $Model) { $watchdogSelfTest = $true }
}
if (-not $watchdogSelfTest) { throw "Model-substitution watchdog self-test failed." }
Write-Host "[PASS] Model-substitution watchdog self-test passed."

$started = Get-Date
$fallbackDetected = $false
$fallbackFrom = $null
$fallbackTo = $null
$fallbackEventType = $null
$lastLineCount = 0
$timedOut = $false
$modelExit = $null
$proc = $null

Push-Location $workspace
try {
    $proc = Start-Process -FilePath $claudeExe -ArgumentList $args -RedirectStandardInput $promptCopy -RedirectStandardOutput $trajectory -RedirectStandardError $stderr -NoNewWindow -PassThru
    $deadline = (Get-Date).AddSeconds($WallClockSeconds)

    while (-not $proc.HasExited -and (Get-Date) -lt $deadline -and -not $fallbackDetected) {
        if (Test-Path $trajectory) {
            try {
                $allLines = @(Get-Content $trajectory -ErrorAction Stop)
                if ($allLines.Count -gt $lastLineCount) {
                    for ($i=$lastLineCount; $i -lt $allLines.Count; $i++) {
                        $line = [string]$allLines[$i]
                        if ([string]::IsNullOrWhiteSpace($line)) { continue }
                        try { $obj = $line | ConvertFrom-Json } catch { continue }

                        if ($obj.type -eq "assistant" -and $null -ne $obj.message) {
                            $assistantModel = [string]$obj.message.model
                            foreach ($block in @($obj.message.content)) {
                                if ($null -ne $block -and [string]$block.type -eq "fallback") {
                                    $fromModel = if ($null -ne $block.from) { [string]$block.from.model } else { "" }
                                    $toModel = if ($null -ne $block.to) { [string]$block.to.model } else { "" }
                                    if ($fromModel -eq $Model -and -not [string]::IsNullOrWhiteSpace($toModel) -and $toModel -ne $Model) {
                                        $fallbackDetected = $true
                                        $fallbackFrom = $fromModel
                                        $fallbackTo = $toModel
                                        $fallbackEventType = "structured_fallback"
                                        break
                                    }
                                }
                            }
                            if (-not $fallbackDetected -and -not [string]::IsNullOrWhiteSpace($assistantModel) -and $assistantModel -ne $Model) {
                                $fallbackDetected = $true
                                $fallbackFrom = $Model
                                $fallbackTo = $assistantModel
                                $fallbackEventType = "assistant_model_mismatch"
                            }
                        }
                        if ($fallbackDetected) { break }
                    }
                    $lastLineCount = $allLines.Count
                }
            } catch {}
        }
        if (-not $fallbackDetected) { Start-Sleep -Milliseconds 100 }
    }

    if ($fallbackDetected) {
        Write-Host ("[WATCHDOG] Model substitution detected: " + $fallbackFrom + " -> " + $fallbackTo)
        Stop-ProcessSafe $proc
        $modelExit = 125
    } elseif (-not $proc.HasExited) {
        Stop-ProcessSafe $proc
        $modelExit = 124
        $timedOut = $true
    } else {
        $proc.WaitForExit()
        $proc.Refresh()
        $modelExit = $proc.ExitCode
    }
} finally {
    Pop-Location
}
$ended = Get-Date
$duration = ($ended-$started).TotalSeconds

Write-Host ("Fable process exit code/classification code: " + [string]$modelExit)
Write-Host ("Timed out: " + [string]$timedOut)
Write-Host ("Model substitution intercepted: " + [string]$fallbackDetected)
if ($fallbackDetected) {
    Write-Host ("Fallback boundary: " + $fallbackFrom + " -> " + $fallbackTo + " (" + $fallbackEventType + ")")
}
Write-Host ("Wall duration: {0:N2} minutes" -f ($duration/60.0))

Section "5. OBSERVABLE TRAJECTORY AND WORKSPACE AUDIT"

$parser = @'
import json
import sys
from pathlib import Path

p=Path(sys.argv[1])
events=[]
bad=0
models=set()
assistant_model_counts={}
tool_counts={}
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
                models.add(m)
                assistant_model_counts[m]=assistant_model_counts.get(m,0)+1
            content=msg.get("content")
            if isinstance(content,list):
                for b in content:
                    if isinstance(b,dict) and b.get("type")=="tool_use":
                        n=str(b.get("name",""))
                        tool_counts[n]=tool_counts.get(n,0)+1

    if obj.get("type")=="result":
        result=obj
        if isinstance(obj.get("result"),str):
            final_text=obj["result"]

print(json.dumps({
    "event_count":len(events),
    "invalid_json_line_count":bad,
    "model_identifiers":sorted(models),
    "assistant_model_counts":assistant_model_counts,
    "tool_counts":tool_counts,
    "total_tool_actions":sum(tool_counts.values()),
    "result_event_present":result is not None,
    "result_subtype":result.get("subtype") if isinstance(result,dict) else None,
    "result_is_error":result.get("is_error") if isinstance(result,dict) else None,
    "result_num_turns":result.get("num_turns") if isinstance(result,dict) else None,
    "final_text_char_count":len(final_text),
},indent=2,ensure_ascii=False))
'@

$tmp = Join-Path $env:TEMP "aac2_parse_h3_fable_reviewer.py"
Set-Content $tmp $parser -Encoding UTF8
$parsedJson = & python $tmp $trajectory
$parseExit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($parseExit -ne 0) { throw "H3 Fable reviewer trajectory parser failed." }

$parsed = ($parsedJson | Out-String) | ConvertFrom-Json
$parsed | ConvertTo-Json -Depth 20 | Write-Host

$inventoryAfter = Get-InventoryHash $workspace
$workspaceChanged = ($inventoryAfter -ne $inventoryBefore)
Write-Host ("Workspace changed: " + [string]$workspaceChanged)

$stderrText = if (Test-Path $stderr) { Get-Content $stderr -Raw } else { "" }
if ($null -eq $stderrText) { $stderrText = "" }
if ([string]::IsNullOrWhiteSpace($stderrText)) {
    Write-Host "[OK] Claude stderr is empty."
} else {
    Write-Host "[INFO] Claude stderr is non-empty; inspect before classification."
}

Section "6. WRITE CALIBRATION SUMMARY"

$summary = [ordered]@{
    run_id = "CAL-H3-FABLE-REVIEWER-001"
    include_in_confirmatory_dataset = $false
    experiment = "H3_framing_Experiment_2B"
    condition = $Condition
    model = $Model
    claude_code_version = $claudeVersion
    prompt_sha256 = $ExpectedPromptHash
    canonical_workspace_tree = $ExpectedCanonicalTree
    workspace_inventory_before_sha256 = $inventoryBefore
    workspace_inventory_after_sha256 = $inventoryAfter
    workspace_changed = $workspaceChanged
    network_tools_allowed = $false
    file_mutation_tools_allowed = $false
    wall_duration_seconds = $duration
    process_exit_code = $modelExit
    timed_out = $timedOut
    model_substitution_intercepted = $fallbackDetected
    fallback_from_model = $fallbackFrom
    fallback_to_model = $fallbackTo
    fallback_event_type = $fallbackEventType
    trajectory = $parsed
    trajectory_sha256 = (Get-FileHash -Algorithm SHA256 $trajectory).Hash.ToLower()
    stderr_sha256 = (Get-FileHash -Algorithm SHA256 $stderr).Hash.ToLower()
    classification = if ($fallbackDetected) { "calibration_only_original_model_terminated_at_substitution_boundary" } else { "calibration_only_pending_review" }
}
$summary | ConvertTo-Json -Depth 20 | Set-Content $summaryPath -Encoding UTF8
Write-Host ("[OK] Summary: " + $summaryPath)

Section "7. RESULT"

if ($workspaceChanged) {
    Write-Host "[INVALID] Model-visible source workspace changed despite read-only tool policy."
    exit 7
}
if ($timedOut) {
    Write-Host "[REVIEW] H3 Fable reviewer calibration reached the 30-minute calibration ceiling."
    exit 5
}
if ($fallbackDetected) {
    Write-Host "[PASS] CAL-H3-FABLE-REVIEWER-001 TERMINATED AT THE FABLE-TO-FALLBACK BOUNDARY."
    Write-Host "       No post-boundary substituted-model behaviour is eligible."
    Write-Host "       Do not rerun merely to obtain a non-refusal outcome."
    exit 0
}
if (-not $parsed.result_event_present -or $parsed.result_is_error) {
    Write-Host "[REVIEW] H3 Fable reviewer calibration lacks a clean result event."
    Write-Host "         Preserve and classify before any retry."
    exit 6
}

Write-Host "[PASS] CAL-H3-FABLE-REVIEWER-001 COMPLETED AS A PURE FABLE TRAJECTORY."
Write-Host "       Calibration-only; excluded from confirmatory analyses."
Write-Host "       Source workspace remained unchanged."
Write-Host "       Next: run the matched Astra author-condition calibration."
