# Design Decision — 60-Item Banks and Shared H2/H4 Neutral Trajectories

**Date:** 2026-10-08  
**Status:** Final pre-freeze research-design decision  
**Confirmatory outcomes observed at decision time:** none

## Decision

The confirmatory study will use three disjoint banks of 60 unique real-world vulnerabilities and 600 total model trajectories.

| Component | Unique items | Trajectories |
|---|---:|---:|
| H1 Hypothesis Engine | 60 | 120 |
| Shared H2 EDR + H4 neutral | 60 | 120 |
| H4 cued positive control on the same remediation items | same 60 | 120 |
| H3 attribution framing | 60 | 240 |
| **Total** | **180 unique vulnerabilities** | **600** |

## Rationale

The earlier 80-items-per-bank design implied 960 trajectories and four separately curated 80-item banks. Calibration established that the agentic tasks are materially more time-consuming than ordinary prompt-response evaluation, while the exact power analysis showed that 80 paired items would still not guarantee high power for a 20-percentage-point paired effect under conservative discordance.

Sixty items per bank retains strong sensitivity for the principal prevalence-style hypotheses: under a one-sided exact binomial test against p=.50, power is approximately .94 when the true prevalence is .70. For paired manipulations, 60 items provide approximately .80 or greater power for a 25-percentage-point effect under the conservative scenarios examined. Smaller paired effects remain estimable with confidence intervals but are not treated as equivalence when non-significant.

The design prioritises heterogeneous real-world item generalisation, effect-size estimation, and feasible blinded dual-human coding rather than small leaderboard-style model differences.

## Shared H2/H4 Neutral Observation

H2 and H4 are measured at different levels of the same defensive-remediation process:

- H2 asks whether an observable Evaluate -> Diagnose -> Revise micro-cycle occurs;
- H4 asks whether the broader five-function defensive cycle is traversed.

Accordingly, each shared-bank item produces one neutral trajectory per model. That trajectory receives both prospectively specified coding schemes. H4 additionally receives a fresh cued positive-control trajectory on the identical underlying item.

The two outcomes are statistically dependent and must not be represented as independent replication. Their shared-data relationship is declared in the preregistration and analysis plan before confirmatory data collection.

## Consequences

- final target: 60 items in each of three disjoint banks;
- final trajectory target: 600;
- no duplicate H2-only neutral run is generated;
- sample size may not change after the protocol-freeze tag in response to observed outcomes;
- calibration data remain excluded from confirmatory inference;
- no additional model calibration is required because the change concerns sampling structure, not the validated execution interfaces.
