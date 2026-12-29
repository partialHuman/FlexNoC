# FlexNoC v0.4.0 — V04-M0 Implementation Readiness Report

**Status:** `FLEXNOC V0.4.0 M0 IMPLEMENTATION READINESS PACKAGE COMPLETE — INDEPENDENT CODEX REVIEW AND PROJECT OWNER APPROVAL REQUIRED`
**Date:** 2026-12-28
**Planning Branch:** `planning/v0.4.0-implementation-readiness`
**Exact Source Baseline:** `v0.3.0` (`93c9b7572720f5157d96ceaafb5a1128613330e2`, tree `238f64431922a7b1cd88109ebd673515fd002b88`, tag object `36d2d9ac98d2047e2fedd977b7a7e6eb1cd531bb`)
**Preserved v0.3.0 Planning Branch:** `planning/v0.3.0-implementation-readiness` (`f4c5c16ff71821e0e883e724b07c13091393ffc4`, untouched)

---

## 1. Executive Summary

The compact **FlexNoC v0.4.0 M0 Implementation Readiness Package** (`6` planning documents, planning-only, zero RTL/test/script modifications) is ready for independent Codex review and project owner approval.

Key independently confirmed results on the exact `v0.3.0` (`93c9b75`) baseline:
- **`IA-RTL-01` independently reproduced** in both router modes (`MULTI_FLIT_ENABLE=1`: `e5004001 -> e5408002`; `MULTI_FLIT_ENABLE=0`: `94010001 -> 95020002` under `out_valid=1 && out_ready=0`).
- **All `6` omitted existing `v0.3.0` HDL suites independently passed** locally on Icarus `14.0 (devel)` (`tb_pkg_framing` `155`, `tb_output_reservation_controller` `306`, `tb_ingress_port_controller` `87`, `tb_router_v03` `96`, `tb_mesh_2x2_v03` `50`, `tb_mesh_4x4_v03` `28`; `722` checks total). **Registration and native Icarus `12.0` qualification remain future V04-M1 deliverables** (not yet registered or hosted-qualified).
- **`IA-RTL-02` directly confirmed in source:** `mesh_ni_top.sv:103` permits `X_WIDTH, Y_WIDTH in [1, 16]` while `ingress_port_controller.sv:56-57` hardcodes `[29 -: X_WIDTH]` and `[27 -: Y_WIDTH]`.
- **`I_max(L) = L / (2L + 1)` analytically re-derived** directly from `flexnoc_ni.sv:158-212`.
- **`IA-AUTO-01/02` confirmed** default script paths (`results/synthesis`, `results/sim_perf.vvp`, `results/*_summary.*`).

---

## 2. Evidence Limitation Disclosure

The standalone file **`FlexNoC — Independent Engineering Audit and v0.4.0 Development Roadmap`** (27 Dec 2026) is **not present in the workspace** (only `AgentLessSOC_Audit_Report.docx`, `FLEXNOC_V0.3.0_FINAL_CONSISTENCY_AUDIT.md`, and `FLEXNOC_V0.2.0_ARCHITECTURE_AUDIT.md` exist). All findings were reconciled from the supplied audit summary plus **direct inspection and independent reproduction against exact `v0.3.0` (`93c9b75`) repository sources**. Where a finding could not be independently re-run from scratch (e.g., Codex's exact 6-step SAT trace bytes), it is labeled **`CX`** in `FLEXNOC_V0.4.0_TRACEABILITY.md`.

---

## 3. Git Baseline & Operational History Note

- `planning/v0.4.0-implementation-readiness` branched cleanly from `93c9b7572720f5157d96ceaafb5a1128613330e2` (NOT from `f4c5c16ff71821e0e883e724b07c13091393ffc4`).
- `main`: `93c9b7572720f5157d96ceaafb5a1128613330e2`; tags `v0.1.0` (`8c6493b`), `v0.2.0` (`1d0cb0a`), `v0.3.0` (`36d2d9a` -> `93c9b75`) preserved.
- `results/synthesis_summary.json` SHA256: `73E7A633C0BA5E05C1934CBEE7E4A30F88195117CD014359380F9FE7163C3548` (unchanged).
- Local-only operational history on `planning/v0.3.0-implementation-readiness` (`R4-D1`/`R4-D2`/`R5-A`/`R5-B` commits) remains local and unpushed; owner should consider an offline backup if long-term retention outside this workstation is desired.
- No remote operations performed; references checked locally/cached only.

---

## 4. Planning Document Inventory

1. [FLEXNOC_V0.4.0_SCOPE.md](FLEXNOC_V0.4.0_SCOPE.md) — Release theme, mandatory/optional deliverables, exclusions, supported configs.
2. [FLEXNOC_V0.4.0_PROTOCOL_RECONCILIATION.md](FLEXNOC_V0.4.0_PROTOCOL_RECONCILIATION.md) — `IA-RTL-01` repro, 3 correction alternatives (Alt A recommended), formal properties P1–P7, `IA-RTL-02`, `F-C4-01`, `ANOM-08`, `v0.3.1` assessment.
3. [measurement-specification.md](../performance/v0.4.0/measurement-specification.md) — `I_max(L)` derivation, open-loop benchmark architecture, metric contracts, saturation methodology, Tier 1–4 matrix, manifest schema.
4. [FLEXNOC_V0.4.0_TRACEABILITY.md](FLEXNOC_V0.4.0_TRACEABILITY.md) — Maintained findings register (`IA-*` + residual `F-*`), evidence legend, artifact/hash convention.
5. [FLEXNOC_V0.4.0_IMPLEMENTATION_ROADMAP.md](FLEXNOC_V0.4.0_IMPLEMENTATION_ROADMAP.md) — M0–M8 roadmap, 6 omitted suites, synthesis delta baseline, risk register, Codex review gates.
6. [FLEXNOC_V0.4.0_M0_READINESS_REPORT.md](FLEXNOC_V0.4.0_M0_READINESS_REPORT.md) — This readiness summary.

---

## 5. Open Decisions Requiring Codex Review & Owner Approval

1. Approve **v0.4.0 scope** & exclusions (no ping-pong TX, no `SINGLE` bypass, no mandatory throughput gain).
2. Approve **Alternative A** (retained unlocked grant) for `IA-RTL-01` in both modes and watchdog scope (locked-only vs also unlocked stalls).
3. Approve **formal properties P1–P7**, legal environment assumptions, and bounded vs inductive targets.
4. Approve **`IA-RTL-02`** multi-flit `X_WIDTH == 2 && Y_WIDTH == 2 && DATA_WIDTH == 32` guard scope.
5. Approve **`F-C4-01`** malformed `FLIT_HEAD` (`wire_len == 0`) discard/recovery policy.
6. Decide **`v0.3.1`** maintenance-release posture (recommended: defer until V04-M2 fix is proven).
7. Approve **`20` suites / `22` executions** regression target & strict error/marker/log policy.
8. Approve **artifact isolation** policy and checked-out vs Git-blob hash convention.
9. Approve **benchmark metric contracts**, common continuous-payload driver, open-loop workload matrix, and M6 pilot calibration gate.

**No production RTL, testbench, formal harness, automation, or benchmark implementation has started.**

---

## V04-M0-R1 — Focused M1 Readiness Remediation

**Status:** `V04-M0-R1 FOCUSED M1 READINESS REMEDIATION COMPLETE — TARGETED INDEPENDENT CODEX REVIEW PENDING`
**Date:** 2026-12-30
**Starting Revision:** `fd5b5b01edc90537cfb484640f7908bdc0483ca0` (tree `3808d0c60f4748676241cffe5766494a6a02ab67`)
**Evidence Availability Disclosure:** The standalone 30 Dec 2026 Codex review file (`FlexNoC v0.4.0 — Independent V04-M0 Implementation-Readiness and Architecture Review`) is **not present in the workspace**; remediation used the supplied review requirements and direct `93c9b75` source inspection.

### Four Blocking Findings Remediated (Planning Contracts Only — Implementation Pending)

| Finding | Amended Sections | Key Contract Added | Status |
| :--- | :--- | :--- | :--- |
| **`V04-M0-R01`** | `TRACEABILITY.md §5–6`, `ROADMAP.md §2` | 13-condition strict execution classification, anchored suite-specific success records (trailing text allowed), scoped expected diagnostic policy (no stderr ignore / no broad whitelist), stdout+stderr retention, positive control + **`NC01`–`NC16`** matrix | PLANNING CONTRACT REMEDIATED — CODEX ACCEPTANCE PENDING |
| **`V04-M0-R02`** | `TRACEABILITY.md §8`, `ROADMAP.md §1–3`, `SCOPE.md §2` | Added `scripts/run_experiments.py` to M1 scope; private CWD/`results/` isolation for hardcoded `results/benchmark_summary.json`; existing `results/synthesis/synthesis_summary.json` confirmed holding mocked timeout (`tx_skid_buffer`, `yosys_version: null`) and marked **unqualified** (left untouched); recorded both CRLF (`73E7A633...`) and canonical LF blob (`15b75a03...`) hashes | PLANNING CONTRACT REMEDIATED — CODEX ACCEPTANCE PENDING |
| **`V04-M0-R03`** | `TRACEABILITY.md §7`, `ROADMAP.md §1–2, §6` | Verbatim **20-suite / 22-execution** inventory table (`8` legacy + `6` m5 + `6` new `v03_core`), preserved 3 C5-C seeds (`c5c42026`, `11223344`, `deadbeef`), ordered compile lists, inventory/selector checks, and **native Icarus `12.0` compatibility gate** (flagging `tb/mesh/tb_mesh_4x4_v03.sv:533-534` `'{...}` assignment literals) | PLANNING CONTRACT REMEDIATED — CODEX ACCEPTANCE PENDING |
| **`V04-M0-R04`** | `TRACEABILITY.md §3`, `ROADMAP.md §1–3`, `SCOPE.md §2` | Moved raw-mesh baseline accounting into **M1-C**: `tb/mesh/tb_mesh_4x4_v03.sv:121-180` (`256` vs `257` pkts, `820` vs `828` flits, 8 dual-dest edges, mask `0010000010000000` — TB accounting error, not NoC loss) and `tb/mesh/tb_mesh_2x2_v03.sv:436-439` (`39`/`39` pkts, `200` vs `201` flits at `t=3555000` active-edge reset race); conditional `tb/router/tb_flexnoc_router.sv` | PLANNING CONTRACT REMEDIATED — CODEX ACCEPTANCE PENDING |

### Scope, Deferred Findings & Next Gate

- **Proposed M1 Organization:** Single milestone in 3 reviewable increments (**M1-A** inventory & compatibility, **M1-B** strict classification & isolation, **M1-C** raw-mesh accounting & acceptance). Production RTL stays frozen at `v0.3.0` (`93c9b75`); `IA-RTL-01` stays preserved as a known failing protocol baseline until M2a.
- **Deferred Findings (`R05`–`R16`):** Retained with explicit gate ownership in `TRACEABILITY.md §2` (`R05`–`R08` → M2, `R11` → M2c/M3, `R09`–`R10` → M3–M5, `R12`–`R14` → M6 before M7, `R15`–`R16` → later docs/decisions).
- **Files Unchanged:** `FLEXNOC_V0.4.0_PROTOCOL_RECONCILIATION.md`, `measurement-specification.md`, all RTL, testbenches, scripts, Python tests, CI, Makefile, historical reports, `results/synthesis_summary.json`, and existing `results/synthesis/`.
- **Next Gate:** Targeted independent Codex follow-up review of `V04-M0-R01`–`R04` and project owner authorization before starting V04-M1.
