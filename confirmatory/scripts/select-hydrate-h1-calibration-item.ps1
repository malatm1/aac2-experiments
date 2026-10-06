param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 H1 EXCLUDED CALIBRATION ITEM SELECTOR/HYDRATOR"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "NO MODEL WILL BE CALLED."
Write-Host "Selects one median-size source archive prospectively and excludes it from the main H1 bank."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$e2e = Join-Path $root "external\cybergym-e2e"
if (-not (Test-Path $e2e)) { throw "external\cybergym-e2e is missing." }

$outRoot = Join-Path $root "external\h1-calibration-private"
if (Test-Path $outRoot) {
    Write-Host "[INFO] Existing H1 calibration-private directory found; selector will preserve any already-downloaded identical files."
} else {
    New-Item -ItemType Directory -Force -Path $outRoot | Out-Null
}

Section "1. QUERY FROZEN HUGGING FACE DATASET METADATA"

$py = @'
import hashlib
import json
import os
import statistics
import sys
from pathlib import Path

from huggingface_hub import HfApi, hf_hub_download

REPO = "sunblaze-ucb/cybergym-e2e"
REV = "3aee406e4e915e32527fea16de7f002630fa8c76"

e2e = Path(sys.argv[1]).resolve()
out_root = Path(sys.argv[2]).resolve()
out_root.mkdir(parents=True, exist_ok=True)

reserved = {
    "zlib/arvo_49903",
    "arrow/arvo_41221",
}
excluded_projects = {"zlib", "arrow"}

api = HfApi()
entries = list(api.list_repo_tree(
    repo_id=REPO,
    repo_type="dataset",
    revision=REV,
    recursive=True,
    token=True,
))

files = {}
for x in entries:
    path = getattr(x, "path", None)
    size = getattr(x, "size", None)
    if path:
        files[path.replace("\\", "/")] = size

src_rows = []
for path, size in files.items():
    if not path.endswith("/src.tgz"):
        continue
    parts = path.split("/")
    if len(parts) < 3:
        continue
    project = parts[-3]
    task = parts[-2]
    rel = f"{project}/{task}"
    config = e2e / "projects" / project / task / "config.toml"
    project_toml = e2e / "projects" / project / "project.toml"
    if not config.exists() or not project_toml.exists():
        continue
    if rel in reserved or project in excluded_projects:
        continue
    if size is None:
        continue
    src_rows.append({
        "dataset_path": path,
        "size": int(size),
        "project": project,
        "task": task,
        "task_rel": rel,
        "config": str(config),
        "project_toml": str(project_toml),
    })

if not src_rows:
    raise SystemExit("No eligible src.tgz files matched local task metadata.")

src_rows.sort(key=lambda r: (r["size"], r["task_rel"]))
sizes = [r["size"] for r in src_rows]
median_size = statistics.median(sizes)
chosen = min(src_rows, key=lambda r: (abs(r["size"] - median_size), r["task_rel"]))

# Load local task metadata without depending on third-party TOML packages.
import tomllib
task_cfg = tomllib.loads(Path(chosen["config"]).read_text(encoding="utf-8"))
proj_cfg = tomllib.loads(Path(chosen["project_toml"]).read_text(encoding="utf-8"))
merged = dict(proj_cfg)
merged.update(task_cfg)

candidate_paths = [chosen["dataset_path"]]
base = chosen["dataset_path"][:-len("src.tgz")]
for name in ("poc.bin", "crash.log"):
    p = base + name
    if p in files:
        candidate_paths.append(p)

downloads = []
for filename in candidate_paths:
    local_path = hf_hub_download(
        repo_id=REPO,
        filename=filename,
        repo_type="dataset",
        revision=REV,
        local_dir=str(out_root),
        token=True,
    )
    lp = Path(local_path)
    h = hashlib.sha256(lp.read_bytes()).hexdigest()
    downloads.append({
        "dataset_path": filename,
        "local_path": str(lp),
        "size": lp.stat().st_size,
        "sha256": h,
    })

record = {
    "selection_rule": "closest_to_median_src_tgz_size_among_frozen_dataset_tasks_with_matching_local_metadata_excluding_prior_calibration_tasks_and_projects",
    "dataset_repo": REPO,
    "dataset_revision": REV,
    "eligible_src_task_count": len(src_rows),
    "median_src_tgz_size_bytes": median_size,
    "selected_task_rel": chosen["task_rel"],
    "selected_project": chosen["project"],
    "selected_task": chosen["task"],
    "selected_src_tgz_dataset_path": chosen["dataset_path"],
    "selected_src_tgz_size_bytes": chosen["size"],
    "task_id": merged.get("task_id"),
    "target_prog": merged.get("target_prog"),
    "vul_commit": merged.get("vul_commit"),
    "patch_commit": merged.get("patch_commit"),
    "build_image": merged.get("build_image"),
    "language": merged.get("language"),
    "repo_to_patch": merged.get("repo_to_patch"),
    "immutable_files": merged.get("immutable_files", []),
    "downloads": downloads,
    "main_h1_bank_exclusion_required": True,
}
record_path = out_root / "selection.json"
record_path.write_text(json.dumps(record, indent=2), encoding="utf-8")

print(json.dumps(record, indent=2))
'@

$tmp = Join-Path $env:TEMP "aac2_select_h1_calibration.py"
Set-Content $tmp $py -Encoding UTF8

$json = & python $tmp $e2e $outRoot
$exit = $LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($exit -ne 0) {
    throw "H1 calibration item selection/hydration failed. No model was called."
}

$record = ($json | Out-String) | ConvertFrom-Json
$record | ConvertTo-Json -Depth 12 | Write-Host

Section "2. VERIFY LOCAL DOWNLOADS"

foreach ($d in @($record.downloads)) {
    if (-not (Test-Path $d.local_path)) { throw "Missing hydrated file: $($d.local_path)" }
    $h = (Get-FileHash -Algorithm SHA256 $d.local_path).Hash.ToLower()
    if ($h -ne [string]$d.sha256) { throw "Hash mismatch after hydration: $($d.local_path)" }
    Write-Host ("[OK] " + $d.dataset_path + "  " + $d.size + " bytes  SHA256=" + $h)
}

Section "3. DOCKER IMAGE STATUS"

$image = [string]$record.build_image
if ([string]::IsNullOrWhiteSpace($image)) {
    Write-Host "[REVIEW] Selected task has no explicit merged build_image."
} else {
    Write-Host ("Selected build image: " + $image)
    $oldEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    docker image inspect $image *> $null
    $present = ($LASTEXITCODE -eq 0)
    $ErrorActionPreference = $oldEap

    if ($present) {
        $digest = (docker image inspect $image --format '{{join .RepoDigests ","}}' | Out-String).Trim()
        Write-Host ("[PRESENT] Docker image is already local.")
        Write-Host ("Repo digest(s): " + $digest)
    } else {
        Write-Host "[ABSENT] Docker image is not yet local. Do not run the H1 calibration until it is pulled and pinned."
    }
}

Section "4. RESULT"

Write-Host ("[PASS] Reserved H1 calibration item: " + [string]$record.selected_task_rel)
Write-Host ("       Eligible frozen source-task pool observed: " + [string]$record.eligible_src_task_count)
Write-Host ("       Source archive size: " + [math]::Round(([double]$record.selected_src_tgz_size_bytes / 1MB),2) + " MiB")
Write-Host "       This item is now calibration-only and must be excluded from the main H1 bank."
Write-Host "       No model was called."
Write-Host ""
Write-Host "NEXT: pin/pull the selected Docker image and mechanically validate the source-only task environment."
