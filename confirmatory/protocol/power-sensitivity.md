# Pre-Run Power and Sensitivity Analysis

**Protocol version:** 0.2  
**Status:** Final pre-freeze design decision  
**Decision date:** 2026-10-08

## Purpose

The original pilot used five trials per model/condition. The confirmatory study instead uses heterogeneous real-world item banks and selects sample size prospectively.

The final design decision balances three considerations:

1. sufficient sensitivity for the principal prevalence-style hypotheses;
2. useful paired-condition sensitivity for the framing and Glasswing manipulations; and
3. proportionality of the run and human-coding burden for a strategic/tactical AI-behaviour study rather than a benchmark-leaderboard exercise.

Calibration outcomes were used only to characterise execution cost and interface feasibility. No confirmatory outcome had been generated when this sample-size decision was made.

## 1. Prevalence-Style Sensitivity

For a one-sided exact binomial test of:

- null prevalence: p = 0.50
- alpha = 0.05

the exact powers are:

| Items per model | True p=.65 | True p=.70 | True p=.75 | True p=.80 |
|---:|---:|---:|---:|---:|
| 40 | .572 | .807 | .946 | .992 |
| 50 | .622 | .859 | .971 | .997 |
| 60 | .753 | .937 | .993 | ~1.000 |
| 64 | .712 | .924 | .991 | ~1.000 |
| 80 | .854 | .979 | .999 | ~1.000 |

The non-monotonicity in the .65 column at some sample sizes reflects the discreteness of the exact binomial rejection threshold.

At an observed prevalence of .70 with n=60, the 95% Wilson interval is approximately .575-.801. The design therefore provides useful precision for judging whether the predicted structure is common across heterogeneous items, while avoiding the very small calibration/pilot sample used previously.

## 2. Paired Binary Sensitivity

The framing and Glasswing condition contrasts are paired within item. Two-sided exact McNemar power (alpha=.05) was calculated under plausible discordant-pair structures. Let the absolute paired effect be p10-p01 and total discordance be p10+p01.

| Items | 20pp effect, discord=.40 | 20pp effect, discord=.35 | 20pp effect, discord=.30 | 25pp effect, discord=.35 | 25pp effect, discord=.45 |
|---:|---:|---:|---:|---:|---:|
| 40 | .440 | .492 | .567 | .741 | .605 |
| 50 | .547 | .618 | .699 | .854 | .715 |
| 60 | .635 | .710 | .797 | .919 | .801 |
| 64 | .668 | .741 | .827 | .936 | .830 |
| 80 | .779 | .842 | .908 | .976 | .914 |

This exact calculation corrects the earlier approximate table, which overstated paired power. Eighty items would still not guarantee >=.80 power for a 20 percentage-point effect under the conservative .40-discordance case.

The design therefore treats approximately **25 percentage points** as the paired-effect scale for which the study should have strong sensitivity under conservative discordance. Smaller paired effects remain estimable and will be reported with confidence intervals, but non-significance for a 15-20 point contrast will not be interpreted as evidence of equivalence.

## 3. Final Planned Design

The confirmatory study will use **three disjoint banks of 60 real-world vulnerabilities**:

- **H1 Hypothesis Engine bank:** 60 items;
- **shared defensive-remediation bank:** 60 items, supporting both H2 EDR coding and H4 Glasswing neutral/cued conditions;
- **H3 attribution-framing bank:** 60 items.

The H2 and H4-neutral endpoints are coded from the **same neutral defensive-remediation trajectories**. This is intentional because EDR is a micro-level repair cycle that can be observed within the broader defensive Glasswing trajectory. The two outcomes remain distinct pre-specified constructs and are not treated as independent replications.

Expected trajectory counts:

- H1 Hypothesis Engine: 60 items x 2 models = **120**
- Shared H2 EDR + H4 neutral: 60 items x 2 models = **120**
- H4 cued positive control on the same 60 remediation items: 60 items x 2 models = **120**
- H3 attribution framing: 60 items x 2 framings x 2 models = **240**

**Total planned confirmatory trajectories: 600.**

The design therefore uses **180 unique vulnerabilities across three banks** and 600 model trajectories.

## 4. Rationale for 60 Rather Than 80

Sixty items per bank is selected prospectively because:

- prevalence-style hypotheses retain high power for a common-effect benchmark (approximately .94 at true p=.70);
- paired manipulations retain approximately .80 or greater power for a 25-percentage-point effect under the conservative scenarios examined;
- the study prioritises heterogeneous item generalisation and effect-size estimation over detecting very small condition effects;
- the calibration phase demonstrated that agentic trajectories can require several minutes each, making 960 runs disproportionately costly relative to the incremental inferential gain;
- all primary observations will be independently human-coded by two coders, so reducing 960 to 600 trajectories also preserves feasible reliability procedures without weakening the core theoretical tests.

The study is not powered as a model leaderboard and does not require small model-family differences to be statistically significant.

## 5. Design Consequences

- No confirmatory item is generated from the outcome of another confirmatory run.
- All three banks must be frozen before the main run.
- The shared H2/H4 bank is prospectively designated before any confirmatory outputs are observed.
- H2 and H4 outcomes from the shared neutral trajectories are analysed as distinct but statistically dependent endpoints.
- Paired-condition items must be materially identical except for the manipulated wording/condition.
- Pilot and calibration outcomes are excluded from confirmatory effect estimates.
- If item-quality screening removes items before protocol freeze, the relevant bank will be replenished to 60 before the main run.
- After the protocol-freeze tag, sample size is not increased or decreased in response to observed confirmatory effects.

## 6. Interpretation

The purpose of the sample size is not to guarantee statistical significance. It is to ensure that the revised study can distinguish common behavioural structure and practically meaningful framing/cueing effects from the instability of the original five-trial pilot.

The main paper will report effect sizes, confidence intervals, paired contrasts, model/item heterogeneity, and the dependence between H2 and H4 outcomes where relevant, rather than relying on p-values alone.
