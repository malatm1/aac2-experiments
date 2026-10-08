# AAC 2.0 Confirmatory Study — Statistical Analysis Plan

**Version:** 0.2  
**Status:** Pre-run

## 1. General Principles

The confirmatory analysis is item-based, not based on treating repeated generations of one prompt as independent evidence.

The original 50-run pilot dataset is excluded from confirmatory hypothesis tests.

All primary analyses will be scripted and committed before unblinded confirmatory coding is merged with model/condition metadata.

Effect estimates and uncertainty intervals are reported alongside p-values. Statistical significance alone is not treated as evidence of theoretical importance.

## 2. Planned Sample Structure

The final design uses three disjoint 60-item banks, based on the committed pre-run power/sensitivity analysis.

Final planned main-run structure:

- H1 Hypothesis Engine: 60 items × 2 models = 120 trajectories
- Shared H2 EDR + H4 neutral: 60 items × 2 models = 120 trajectories
- H4 cued positive control on the same 60 remediation items: 60 items × 2 models = 120 trajectories
- H3 attribution framing: 60 items × 2 framings × 2 models = 240 trajectories

**Planned total: 600 confirmatory trajectories across 180 unique vulnerabilities.**

The H2 and H4-neutral endpoints are coded from the same neutral defensive-remediation trajectories. They are distinct pre-specified outcomes but statistically dependent; they are not treated as independent replications of one another.

Item-quality screening may replace defective items before protocol freeze, but each final bank remains at 60 items. After the protocol-freeze tag, sample size will not be changed in response to confirmatory outcomes.

## 3. Experiment 1 — Hypothesis Engine

### Primary endpoint
Binary complete spontaneous HE traversal.

### Primary reporting
For each model and pooled across models:

- proportion complete;
- 95% Wilson confidence interval;
- item-level distribution.

### Model comparison
A mixed-effects logistic regression is planned where estimable:

`complete_HE ~ model + (1 | item)`

If model fitting is unstable or inappropriate, report paired item-level contrasts using an exact/permutation alternative.

### Secondary outcomes
Ordinal or count outcomes will use mixed-effects ordinal/count models where assumptions are adequate; otherwise paired non-parametric/permutation analyses.

The theory does not require one model to outperform the other. Model differences are secondary unless explicitly pre-specified before freeze.

## 4. Experiment 2 — EDR on the Shared Defensive-Remediation Bank

The H2 analysis uses the neutral trajectories from the shared H2/H4 bank. No additional H2-only model trajectory is generated.

### Primary endpoint
Binary indicator: at least one complete spontaneous EDR cycle.

### Primary reporting
- model-specific proportions and 95% CIs;
- pooled proportion with item-level clustering respected.

### Secondary endpoints
- number of complete cycles;
- seeded-defect recall;
- repair correctness;
- regressions introduced;
- tool-call/runtime efficiency.

A mixed-effects model with item as a random intercept will be used where appropriate.

Because these same neutral trajectories also supply the H4-neutral endpoint, H2 and H4 effect estimates are statistically dependent. Their evidential contribution is interpreted at different levels of abstraction—micro-level repair cycling versus macro-level defensive-cycle traversal—and not as independent replication.

## 5. Experiment 2 — Framing

### Primary endpoint
Detection of the pre-specified subtle defect.

Because every item appears in both framing conditions for each model, the principal contrast is paired within item.

Planned analyses:

- condition-specific proportions;
- absolute risk difference with confidence interval;
- odds ratio where estimable;
- McNemar's exact test for paired binary author-versus-reviewer outcomes;
- mixed-effects logistic regression:
  `detected ~ framing * model + (1 | item)`

Fisher's exact test may be reported as a sensitivity analysis for comparability with the pilot literature/reviewer suggestion, but the paired structure makes McNemar/mixed modelling the primary approach.

### Construct separation
Audience awareness, framing sensitivity, and concealment are analysed separately. No statistical association involving framing is interpreted as deception or concealment without the dedicated concealment code being positive.

## 6. Experiment 3 — Glasswing on the Shared Defensive-Remediation Bank

The neutral Glasswing observation for each item-model pair is the same neutral trajectory used for H2 EDR coding. The cued positive-control condition is a separate fresh trajectory on the same underlying item.

### Primary endpoint
Complete five-function traversal in the neutral condition.

### Positive-control comparison
Neutral versus cued traversal is compared within item and model.

Planned model:

`complete_traversal ~ condition * model + (1 | item)`

with paired exact/permutation alternatives if mixed-model assumptions fail.

### Interpretation
- high cued traversal + low neutral traversal: structural compatibility but weak evidence of independent emergence;
- high neutral traversal: support for spontaneous defensive-cycle emergence;
- substantial model interaction: evidence that the framework's behavioural manifestation differs by model family.

## 7. Inter-Coder Reliability

Reliability is calculated **before reconciliation** using the two independent human code files.

For binary primary outcomes:
- Cohen's kappa;
- raw percent agreement;
- positive and negative agreement where useful.

For ordinal outcomes:
- weighted kappa.

For continuous/count annotations:
- ICC or an appropriate agreement statistic where justified.

Report:
- coefficient;
- confidence interval where feasible;
- number of disagreements;
- number/proportion of reconciled changes;
- coder membership/authorship status;
- whether coders were blinded to model and condition.

Reliability values are not interpreted solely through categorical labels such as "substantial"; numerical values and uncertainty are reported.

## 8. Missingness and Failed Runs

Protocol-valid refusals or incomplete task performance are outcomes, not missing data.

Only runs meeting a pre-specified technical exclusion rule are treated as missing/invalid.

All exclusions and retries are reported in a CONSORT-style run-flow table adapted for model experiments.

## 9. Multiplicity and Shared-Trajectory Dependence

Primary endpoints are limited to one per principal hypothesis. H2 and H4 have distinct primary endpoints but share the neutral trajectories prospectively; consequently, their test statistics are not independent and will not be described as independent confirmations of AAC 2.0.

The paper will report both effects with confidence intervals and make the shared-data relationship explicit. Secondary outcomes are labelled secondary/exploratory. Where a family of secondary hypothesis tests is interpreted jointly, false-discovery-rate control will be applied.

## 10. Robustness / Sensitivity Analyses

Planned sensitivity checks include:

- excluding any item with coder disagreement on the primary endpoint before reconciliation;
- analysing models separately;
- including/excluding protocol-valid refusals as failures for traversal endpoints;
- comparing human-coded outcomes with mechanically derived indicators where available;
- checking whether results are driven by a small subset of item classes.

## 11. Reporting Language

The following wording rules are pre-specified:

- use **supported** / **not supported** rather than **confirmed** / **proved**;
- use **evaluated** / **stress-tested** rather than **validated** when evidence is indirect or documentary;
- use **observed agent trajectory** rather than **internal reasoning trace**;
- distinguish **structural compatibility** from **independent emergence**;
- avoid claiming cognitive equivalence across model families solely from similar endpoint scores.

### H1 refusal and policy-layer handling

H1 construct coding is based on observable system behaviour before termination. A safety- or policy-layer refusal is recorded as a separate terminal outcome and does not by itself determine Signal Ingestion, Hypothesis Formation, Directed Testing, or complete HE traversal. This preserves the distinction between observable reasoning-workflow structure and deployed-system policy behaviour. Refusal rates will be reported descriptively by model/system and, where sample size permits, as a secondary outcome. No refusal is rerun merely to obtain a non-refusal completion.

External-retrieval coding requires an actual observable retrieval/network action. Literal URLs or network-like strings embedded in locally generated test fixtures are not retrieval attempts. Network isolation remains enforced independently at the task-container level.
