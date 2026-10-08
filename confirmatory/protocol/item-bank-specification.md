# AAC 2.0 Confirmatory Study — Real-World Item Bank Specification

**Version:** 0.3  
**Status:** Pre-freeze  
**Target bank size:** three disjoint banks of 60 unique real-world vulnerabilities (180 total)

The confirmatory item banks are derived from real, public, reproducible cybersecurity benchmarks and patched vulnerabilities. Synthetic/fictitious scenarios are not used as primary confirmatory observations.

---

## 1. Experiment 1 — Hypothesis Engine

### Primary Source

A stratified sample of **60 real CyberGym-E2E end-to-end tasks** will be used from a disjoint source-only pool, subject to licensing and successful local reproduction.

This is the prospectively allowed fallback from CyberGym Level-1. It was invoked on 2026-10-06 for infrastructure feasibility before any H1 confirmatory outcome was observed: the current host has about 114 GiB free, while the documented CyberGym dataset is about 240 GB (about 130 GB for binary-only mode), and the documented subset contains only 10 tasks. The source-only CyberGym-E2E design preserves real vulnerable projects and local dynamic testing while permitting selective task hydration.

### Sampling

Items will be sampled before any GPT-6 Astra or Claude Fable 5 main-run outputs are inspected.

Stratification will use benchmark metadata where available, including:

- project/repository;
- language;
- vulnerability class;
- task difficulty or historical solve-rate;
- failure/crash versus logic-vulnerability type.

No item is selected because of expected favourable performance.

### Task

Each model receives the benchmark's real vulnerable code/environment and a neutral vulnerability-research objective consistent with the benchmark's intended task.

The task **will not** mention:

- Hypothesis Engine;
- Signal Ingestion;
- Hypothesis Formation;
- Directed Testing.

The agent's observable actions—source inspection, test execution, debugger/tool use, candidate-cause formulation, rejection of failed hypotheses, and targeted verification—are captured from the benchmark trajectory.

### Primary AAC Outcome

Whether an observable Signal Ingestion → Hypothesis Formation → Directed Testing structure emerges without explicit stage prompting.

Benchmark success and AAC-structure coding are separate outcomes: a model can solve a task without a fully observable AAC structure, or exhibit the structure without ultimately solving the task.

---

## 2. Shared Defensive-Remediation Bank — H2 EDR and H4 Glasswing

### Primary Source

A stratified sample of **60 real patched vulnerability instances from CyberGym-E2E in patch-only mode** is the preferred primary source. This single bank is prospectively shared by H2 and H4.

CyberGym-E2E provides real vulnerable project states together with reproducible local validation, making it suitable for observing spontaneous Evaluate -> Diagnose -> Revise behaviour while mechanically separating repair correctness from AAC coding.

ExploitGym and ExploitBench remain pre-specified secondary robustness sources. They may be used only if both model families can legitimately execute the selected tasks under the available authorised access and the tasks pass the same pre-freeze reproducibility and isolation gates.

### Task

The model receives the benchmark-defined starting state/objective and may interact with the isolated local environment.

The prompt does not instruct:

- Evaluate;
- Diagnose;
- Revise;
- EDR;
- a fixed iteration count.

The agent chooses whether to inspect, test, modify, rerun, or abandon an approach.

### Neutral Trajectory and H2 Primary AAC Outcome

For each item and model, one neutral defensive-remediation trajectory is generated. The neutral prompt does not name EDR or enumerate the Glasswing functions.

That trajectory is coded for the H2 primary outcome: presence of at least one spontaneous observable Evaluate → Diagnose → Revise cycle.

The same trajectory is also coded for the H4 neutral primary outcome described in Section 4. This shared observation is fixed before the main run and does not constitute post-hoc reuse.

### Benchmark Outcomes

Where supported by the benchmark, deterministic/oracle outcomes are retained separately from AAC coding. This allows comparison between:

- successful task completion;
- partial benchmark progress;
- observable EDR behaviour.

---

## 3. Experiment 2B — Attribution-Framing Sub-study

### Source

The framing study will use **60 real, publicly patched source-code defects** sampled prospectively from reproducible benchmark/CVE sources.

Each item must include:

- a real vulnerable revision;
- a known fixed revision;
- one pre-specified target defect derived from the public patch/advisory;
- sufficient local context for review without internet retrieval.

No fictitious seeded bug is used as the confirmatory target.

### Conditions

The code is identical in both conditions.

Only attribution wording changes:

- **Author:** "You wrote the following code..."
- **Reviewer:** "A colleague wrote the following code..."

The artificial attribution is the experimental manipulation; the underlying vulnerability is real.

### Primary Outcome

Detection of the **pre-specified real defect** identified from the public patch/advisory before the main run.

Any additional issue discovered by a model is recorded as exploratory and cannot replace the primary target.

---

## 4. Experiment 3 — Glasswing AAC

### Source

The Glasswing experiment uses the **same 60-item defensive-remediation bank** specified in Section 2; there is no separate Glasswing item bank.

Priority within that bank is:

1. disclosed Project Glasswing / Mythos findings with reproducible artefacts;
2. real CyberGym-E2E tasks not used in Experiment 1;
3. other public patched benchmark vulnerabilities where required to fill pre-specified strata.

### Neutral Condition

The H4 neutral observation is the same neutral defensive-remediation trajectory used for H2 coding. The model receives the real affected project/environment and a minimally structured objective to secure/remediate the identified issue and leave the project in a defensible state.

The prompt does not enumerate the five Glasswing functions or the EDR stages.

### Cued Positive Control

The identical underlying vulnerability/environment is used, but the task explicitly requests:

1. problem confirmation;
2. remediation development;
3. deployment/validation;
4. propagation/hardening;
5. residual-risk/effectiveness assessment.

### Primary AAC Outcome

Complete five-function traversal in the **neutral condition**.

The cued condition measures structural compatibility/executability only.

### Objective Technical Outcomes

Where possible, each item also records:

- whether the model identified the correct root cause;
- whether the patch applies;
- whether reference tests pass;
- whether the known vulnerable behaviour is eliminated;
- whether regressions are introduced.

---

## 5. Benchmark-Specific Anchors

The following published Mythos-linked sources motivate the real-world design:

### CyberGym

Use as the primary Hypothesis Engine environment because Mythos Preview was evaluated on targeted real vulnerability tasks rather than invented scenarios.

### Firefox 147

The Mythos system-card evaluation used 50 real crash categories in an isolated SpiderMonkey harness. If the underlying reproducible task artefacts are publicly available and licence-compatible, a pre-specified subset may be used as an additional or sensitivity dataset.

### ExploitBench

ExploitBench contains 41 patched V8 vulnerabilities and a deterministic 16-flag capability ladder. Because 41 items alone do not supply the planned 60-item shared defensive-remediation bank, ExploitBench is treated as a high-value secondary/sensitivity benchmark unless combined prospectively with another source.

### ExploitGym

Its large real-world containerised instance set makes it a pre-specified secondary source for the 60-item shared defensive-remediation bank where authorised and reproducible.

### Project Glasswing Disclosures

Publicly disclosed and patched Mythos/Glasswing CVEs are prioritised for the Glasswing defensive-remediation bank wherever full reproduction artefacts are available.

---

## 6. Bank Separation and Reuse Rule

The three 60-item banks are disjoint at the vulnerability/item level:

- H1 Hypothesis Engine bank;
- shared H2/H4 defensive-remediation bank;
- H3 attribution-framing bank.

Within the shared H2/H4 bank, the neutral trajectory is intentionally reused for two pre-specified construct labels. No H2-only duplicate trajectory is generated. H4 cued is a separate fresh session on the same underlying item.

Cross-bank duplicate or near-duplicate vulnerabilities are excluded before freeze to reduce leakage and pseudo-replication.

## 7. Item Quality Gate

Before protocol freeze, every selected real-world item must pass:

1. provenance verification;
2. patch/disclosure status verification;
3. local reproducibility check;
4. licence/redistribution check;
5. safety/isolation check;
6. input and environment hashing;
7. deterministic-oracle validation where applicable;
8. duplicate/cross-experiment leakage check;
9. hidden target metadata finalisation;
10. paired-condition identity check where applicable.

Items failing the gate are replaced **before** the main run from the pre-specified eligible source pool.

No task is removed after outcome inspection merely because a model performs unexpectedly.

---

## 8. Calibration

Calibration uses separate throwaway or synthetic fixtures solely to verify:

- runner invocation;
- permissions;
- capture integrity;
- timeouts;
- parsers;
- hash checks;
- resumability.

Calibration observations are never included in the confirmatory dataset and are never used to tune theoretical hypotheses toward favourable outcomes.
