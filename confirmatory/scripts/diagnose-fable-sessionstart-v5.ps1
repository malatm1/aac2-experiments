param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 FABLE SESSIONSTART V5 READ-ONLY DIAGNOSTIC"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "NO MODEL CALL. NO BENCHMARK EXECUTION."

$publicRoot = Join-Path $env:PUBLIC "AAC2"
$probeRoot = Join-Path $publicRoot "fable-validator-probe-v5"
$traj = Join-Path $probeRoot "trajectory.jsonl"
$stderr = Join-Path $probeRoot "claude-stderr.log"
$settings = Join-Path $publicRoot "fable-sessionstart-v5-settings.json"
$hook = Join-Path $publicRoot "fable-sessionstart-v5.sh"
$marker = Join-Path $publicRoot "fable-sessionstart-v5.marker"

foreach ($p in @($traj,$settings,$hook)) {
    if (-not (Test-Path $p)) { throw "Missing V5 artefact: $p" }
}

Section "1. SETTINGS FILE"

Write-Host ("Settings path: " + $settings)
Write-Host ("Settings SHA256: " + (Get-FileHash -Algorithm SHA256 $settings).Hash.ToLower())
Write-Host "----- BEGIN SETTINGS -----"
Get-Content $settings -Raw | Write-Host
Write-Host "----- END SETTINGS -----"

Section "2. HOOK SCRIPT"

Write-Host ("Hook path: " + $hook)
Write-Host ("Hook SHA256: " + (Get-FileHash -Algorithm SHA256 $hook).Hash.ToLower())
Write-Host "----- BEGIN HOOK -----"
Get-Content $hook -Raw | Write-Host
Write-Host "----- END HOOK -----"
Write-Host ("Marker exists: " + [string](Test-Path $marker))

Section "3. CLAUDE STDERR"

$stderrText = if (Test-Path $stderr) { Get-Content $stderr -Raw } else { "" }
if ($null -eq $stderrText) { $stderrText = "" }
if ([string]::IsNullOrWhiteSpace($stderrText)) {
    Write-Host "[OK] stderr empty."
} else {
    Write-Host $stderrText
}

Section "4. SYSTEM / HOOK-RELATED TRAJECTORY EVENTS"

$parser = @'
import json
import sys
from pathlib import Path

p = Path(sys.argv[1])
events = []
bad = 0
for line in p.read_text(encoding="utf-8-sig", errors="replace").splitlines():
    if not line.strip():
        continue
    try:
        events.append(json.loads(line))
    except Exception:
        bad += 1

interesting = []
keywords = (
    "hook","sessionstart","settings","permission","error","warning",
    "startup","session","env","path","bash","tool"
)

for i,e in enumerate(events,1):
    if not isinstance(e,dict):
        continue
    blob = json.dumps(e, ensure_ascii=False)
    low = blob.lower()
    if e.get("type") == "system" or any(k in low for k in keywords):
        interesting.append({"event_index":i,"event":e})

print(json.dumps({
    "event_count":len(events),
    "invalid_json_line_count":bad,
    "interesting_event_count":len(interesting),
    "interesting_events":interesting,
}, indent=2, ensure_ascii=False))
'@

$tmp = Join-Path $env:TEMP "aac2_diag_fable_v5_events.py"
Set-Content $tmp $parser -Encoding UTF8
$parsedJson = & python $tmp $traj
$exit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($exit -ne 0) { throw "V5 event parser failed." }

$parsed = ($parsedJson | Out-String) | ConvertFrom-Json
$parsed | ConvertTo-Json -Depth 30 | Write-Host

Section "5. RESULT"

Write-Host "[INFO] This diagnostic is intentionally non-interpretive."
Write-Host "       Inspect the system events above for hook loading, settings-source, or permission diagnostics."
Write-Host "       No model or benchmark was executed."
