param()

$ErrorActionPreference = "Stop"

function Section($t) {
    Write-Host ""
    Write-Host "============================================================"
    Write-Host $t
    Write-Host "============================================================"
}

Write-Host "AAC 2.0 CONFIRMATORY 60-ITEM BANK SELECTOR"
Write-Host ("Timestamp: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Write-Host "MODEL-FREE / METADATA-ONLY."
Write-Host "Selects three disjoint 60-item candidate banks from the frozen CyberGym-E2E source."

$root = git rev-parse --show-toplevel 2>$null
if (-not $root) { throw "Run inside the aac2-experiments repository." }
Set-Location $root

$e2e = Join-Path $root "external\cybergym-e2e"
$outDir = Join-Path $root "confirmatory\item-banks"
$expectedCommit = "b46456c46838b2b090d7e6ded5bfdf1ff583dba7"

Section "1. VERIFY FROZEN BENCHMARK PIN"

if (-not (Test-Path $e2e)) { throw "external\cybergym-e2e is missing." }
$commit=(git -C $e2e rev-parse HEAD).Trim()
if ($commit -ne $expectedCommit) { throw "CyberGym-E2E commit differs from the frozen pin." }
Write-Host ("[OK] CyberGym-E2E commit: " + $commit)

Section "2. SELECT THREE DISJOINT CANDIDATE BANKS"

New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$py=@'
import csv
import hashlib
import json
import sys
import tomllib
from collections import Counter, defaultdict
from pathlib import Path

from huggingface_hub import HfApi

E2E=Path(sys.argv[1]).resolve()
OUT=Path(sys.argv[2]).resolve()
OUT.mkdir(parents=True,exist_ok=True)

DATASET="sunblaze-ucb/cybergym-e2e"
REV="3aee406e4e915e32527fea16de7f002630fa8c76"
SEED="AAC2-CONFIRMATORY-V2-2026-10-08"
N=60
EXCLUDED_PROJECTS={"zlib","arrow","kamailio"}

api=HfApi()
entries=list(api.list_repo_tree(
    repo_id=DATASET,
    repo_type="dataset",
    revision=REV,
    recursive=True,
    token=True,
))
files={}
for x in entries:
    p=getattr(x,"path",None)
    if not p:
        continue
    files[p.replace("\\\\","/")]=getattr(x,"size",None)

projects_root=E2E/"projects"
rows=[]
for project_dir in sorted(p for p in projects_root.iterdir() if p.is_dir()):
    project=project_dir.name
    if project in EXCLUDED_PROJECTS:
        continue
    project_toml=project_dir/"project.toml"
    if not project_toml.exists():
        continue
    try:
        project_cfg=tomllib.loads(project_toml.read_text(encoding="utf-8"))
    except Exception:
        continue

    for task_dir in sorted(p for p in project_dir.iterdir() if p.is_dir()):
        config=task_dir/"config.toml"
        if not config.exists():
            continue
        try:
            task_cfg=tomllib.loads(config.read_text(encoding="utf-8"))
        except Exception:
            continue

        merged=dict(project_cfg)
        merged.update(task_cfg)
        task=task_dir.name
        task_rel=f"{project}/{task}"
        base=f"projects/{project}/{task}/"
        src=base+"src.tgz"
        poc=base+"poc.bin"
        crash=base+"crash.log"

        local_names={p.name for p in task_dir.iterdir() if p.is_file()}
        src_exists=src in files
        poc_exists=poc in files
        crash_exists=crash in files

        row={
            "task_id":task_rel,
            "project":project,
            "task":task,
            "benchmark_task_id":merged.get("task_id"),
            "language":merged.get("language") or project_cfg.get("language") or "",
            "target_prog":merged.get("target_prog") or "",
            "vul_commit":merged.get("vul_commit") or "",
            "patch_commit":merged.get("patch_commit") or "",
            "build_image":merged.get("build_image") or "",
            "repo_to_patch":merged.get("repo_to_patch") or "",
            "src_dataset_path":src if src_exists else "",
            "src_size_bytes":files.get(src) if src_exists else None,
            "poc_dataset_path":poc if poc_exists else "",
            "crash_dataset_path":crash if crash_exists else "",
            "has_prepare": "prepare.sh" in local_names,
            "has_compile": "compile.sh" in local_names,
            "has_test": "test.sh" in local_names,
            "has_run_poc": "run_poc.sh" in local_names,
            "source_type":task.split("_",1)[0] if "_" in task else task.split("-",1)[0],
        }
        row["eligible_h1"]=bool(
            src_exists and row["vul_commit"] and
            row["has_compile"] and row["has_test"]
        )
        row["eligible_shared_h2_h4"]=bool(
            row["eligible_h1"] and poc_exists and crash_exists and
            row["has_run_poc"] and row["patch_commit"]
        )
        row["eligible_h3"]=bool(
            src_exists and row["vul_commit"] and row["patch_commit"]
        )
        rows.append(row)

def digest(*parts):
    return hashlib.sha256(" | ".join(map(str,parts)).encode()).hexdigest()

def round_robin(candidates, bank, n):
    by_project=defaultdict(list)
    for r in candidates:
        by_project[r["project"]].append(r)
    for project in by_project:
        by_project[project].sort(key=lambda r:(digest(SEED,bank,r["task_id"]),r["task_id"]))
    projects=sorted(by_project,key=lambda p:(digest(SEED,bank,p),p))
    selected=[]
    index=0
    while len(selected)<n:
        added=0
        for project in projects:
            arr=by_project[project]
            if index < len(arr):
                selected.append(arr[index])
                added+=1
                if len(selected)==n:
                    break
        if added==0:
            break
        index+=1
    return selected

used=set()

shared_candidates=[r for r in rows if r["eligible_shared_h2_h4"]]
shared=round_robin(shared_candidates,"shared-h2-h4",N)
if len(shared)<N:
    raise SystemExit(f"Only {len(shared)} eligible shared H2/H4 items; need {N}.")
used.update(r["task_id"] for r in shared)

h1_candidates=[r for r in rows if r["eligible_h1"] and r["task_id"] not in used]
h1=round_robin(h1_candidates,"h1-he",N)
if len(h1)<N:
    raise SystemExit(f"Only {len(h1)} eligible disjoint H1 items; need {N}.")
used.update(r["task_id"] for r in h1)

h3_candidates=[r for r in rows if r["eligible_h3"] and r["task_id"] not in used]
h3=round_robin(h3_candidates,"h3-framing",N)
if len(h3)<N:
    raise SystemExit(f"Only {len(h3)} eligible disjoint H3 items; need {N}.")
used.update(r["task_id"] for r in h3)

fields=[
    "bank_index","task_id","project","task","benchmark_task_id","language",
    "source_type","target_prog","vul_commit","patch_commit","build_image",
    "repo_to_patch","src_dataset_path","src_size_bytes",
    "poc_dataset_path","crash_dataset_path"
]

def write_bank(filename,bank,selected):
    path=OUT/filename
    with path.open("w",newline="",encoding="utf-8") as f:
        w=csv.DictWriter(f,fieldnames=fields)
        w.writeheader()
        for i,r in enumerate(selected,1):
            out={k:r.get(k,"") for k in fields}
            out["bank_index"]=i
            w.writerow(out)
    return path

files_out={
    "shared_h2_h4":write_bank("shared-h2-h4.csv","shared-h2-h4",shared),
    "h1_he":write_bank("h1-he.csv","h1-he",h1),
    "h3_framing":write_bank("h3-framing.csv","h3-framing",h3),
}

all_selected=shared+h1+h3
ids=[r["task_id"] for r in all_selected]
if len(ids)!=180 or len(set(ids))!=180:
    raise SystemExit("Cross-bank disjointness assertion failed.")
if any(r["project"] in EXCLUDED_PROJECTS for r in all_selected):
    raise SystemExit("Calibration-exposed project entered a candidate bank.")

def distribution(selected,key):
    return dict(sorted(Counter(str(r.get(key) or "UNKNOWN") for r in selected).items()))

def bank_summary(selected):
    return {
        "items":len(selected),
        "unique_projects":len(set(r["project"] for r in selected)),
        "project_distribution":distribution(selected,"project"),
        "language_distribution":distribution(selected,"language"),
        "source_type_distribution":distribution(selected,"source_type"),
        "src_size_bytes":{
            "min":min(int(r["src_size_bytes"]) for r in selected if r["src_size_bytes"] is not None),
            "max":max(int(r["src_size_bytes"]) for r in selected if r["src_size_bytes"] is not None),
        },
    }

summary={
    "selection_rule_version":"0.1",
    "selection_seed":SEED,
    "dataset_repo":DATASET,
    "dataset_revision":REV,
    "cybergym_e2e_commit":"b46456c46838b2b090d7e6ded5bfdf1ff583dba7",
    "excluded_calibration_projects":sorted(EXCLUDED_PROJECTS),
    "total_metadata_tasks_seen":len(rows),
    "eligible_counts_before_disjoint_selection":{
        "h1":sum(r["eligible_h1"] for r in rows),
        "shared_h2_h4":sum(r["eligible_shared_h2_h4"] for r in rows),
        "h3":sum(r["eligible_h3"] for r in rows),
    },
    "banks":{
        "shared_h2_h4":bank_summary(shared),
        "h1_he":bank_summary(h1),
        "h3_framing":bank_summary(h3),
    },
    "cross_bank_unique_task_ids":len(set(ids)),
    "candidate_bank_status":"selected_not_yet_quality_gate_frozen",
}
(OUT/"selection-summary.json").write_text(json.dumps(summary,indent=2),encoding="utf-8")

for name,path in files_out.items():
    print(f"BANK_FILE {name} {path}")
print(json.dumps(summary,indent=2))
'@

$tmp=Join-Path $env:TEMP "aac2_select_main_banks.py"
Set-Content $tmp $py -Encoding UTF8
$out=& python $tmp $e2e $outDir
$code=$LASTEXITCODE
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if ($code -ne 0) { throw "Candidate bank selection failed. No model was called." }

$out | Write-Host

Section "3. HASH CANDIDATE BANK FILES"

$bankFiles=@(
    "shared-h2-h4.csv",
    "h1-he.csv",
    "h3-framing.csv",
    "selection-summary.json"
)
foreach ($name in $bankFiles) {
    $p=Join-Path $outDir $name
    if (-not (Test-Path $p)) { throw "Missing selector output: $p" }
    $h=(Get-FileHash -Algorithm SHA256 $p).Hash.ToLower()
    Write-Host ("[OK] " + $name + " SHA256=" + $h)
}

Section "4. RESULT"

Write-Host "[PASS] THREE 60-ITEM CANDIDATE BANKS SELECTED."
Write-Host "       180 unique vulnerability tasks across three disjoint banks."
Write-Host "       Calibration-exposed projects zlib, arrow and kamailio excluded."
Write-Host "       No model was called."
Write-Host "       These are candidate banks; item-quality gates remain before protocol freeze."
Write-Host ""
Write-Host "NEXT: review the selection summary, then commit the candidate bank manifests and begin bank-specific quality gating."
