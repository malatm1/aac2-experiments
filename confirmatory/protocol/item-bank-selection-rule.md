# Confirmatory Item-Bank Selection Rule

**Version:** 0.1  
**Status:** Pre-freeze selection rule  
**Decision date:** 2026-10-08

## Purpose

This rule governs prospective selection of the three 60-item confirmatory vulnerability banks before any confirmatory model output is generated.

The selection is **metadata-only and model-free**. Model performance, pilot success, calibration success, and expected ease of solving are not selection variables.

## Frozen Source

Primary source: CyberGym-E2E.

- repository commit: `b46456c46838b2b090d7e6ded5bfdf1ff583dba7`
- dataset repository: `sunblaze-ucb/cybergym-e2e`
- dataset revision: `3aee406e4e915e32527fea16de7f002630fa8c76`

The script must stop if the local repository is not at the pinned commit.

## Calibration Leakage Exclusions

To avoid contamination from infrastructure calibration, all tasks from the following calibration-exposed projects are excluded from all three confirmatory banks:

- `zlib`
- `arrow`
- `kamailio`

This is deliberately stricter than excluding only the individual calibration task IDs.

## Eligibility

### H1 Hypothesis Engine bank

An item is eligible when:

- a frozen-dataset `src.tgz` exists;
- matching local task and project metadata exist;
- the task has a vulnerable revision;
- local compile/test scripts needed for the source-only environment exist;
- it is not calibration-exposed.

PoC/crash artefacts may exist in evaluator-private storage but are not supplied to the H1 model.

### Shared H2/H4 defensive-remediation bank

An item is eligible when:

- all H1 source/reproducibility requirements are met;
- frozen-dataset `poc.bin` and `crash.log` exist;
- local `run_poc.sh` exists;
- a fixed revision/patch reference is present;
- it is not calibration-exposed.

This stricter bank is selected first because it has the strongest artefact requirements.

### H3 attribution-framing bank

An item is eligible when:

- a frozen-dataset `src.tgz` exists;
- vulnerable and fixed revision references are present;
- sufficient local metadata exist to reconstruct the vulnerable source-only review workspace;
- it is not calibration-exposed.

The target defect is derived from the public vulnerable-to-fixed change before any model run and remains evaluator-private during execution.

## Disjointness

The three banks must contain different task IDs. A task selected for one bank is removed from the candidate pool for the other banks.

Project overlap across banks is permitted because the source benchmark contains repeated vulnerabilities within projects, but selection deliberately maximises project diversity within each bank and a later duplicate/similarity audit must identify materially overlapping defects.

## Deterministic Selection

Selection uses a fixed seed:

`AAC2-CONFIRMATORY-V2-2026-10-08`

Within each bank:

1. candidates are grouped by upstream project;
2. tasks within each project are ordered by SHA256 of `seed | bank | task_id`;
3. projects are ordered by SHA256 of `seed | bank | project`;
4. selection proceeds in round-robin passes, taking at most one new task per project per pass until 60 items are selected.

This maximises project diversity without selecting on model performance or researcher preference.

The bank order is:

1. shared H2/H4;
2. H1;
3. H3.

The order is pre-specified because shared H2/H4 has the strictest artefact requirements.

## Output and Audit

The selector produces:

- `confirmatory/item-banks/shared-h2-h4.csv`
- `confirmatory/item-banks/h1-he.csv`
- `confirmatory/item-banks/h3-framing.csv`
- `confirmatory/item-banks/selection-summary.json`

Each row records task/project identifiers, language, target program, vulnerable/fixed revision references, build-image reference, source archive path/size, and the dataset paths for PoC/crash artefacts where applicable.

The selector also checks:

- 60 rows in every bank;
- no duplicate task IDs within or across banks;
- no calibration-exposed projects;
- all selected rows satisfy their bank-specific eligibility rule;
- exact source revision pins.

The selection files are **candidate banks**, not yet protocol-frozen item banks. Every selected item must subsequently pass the item-quality gate (provenance, licence, hydration, image pinning, local reproducibility, safety/isolation, hashing, target metadata, and paired-condition identity). Failed items are replaced before freeze using the same deterministic rule applied to the remaining eligible pool.

No model is called by the selector.
