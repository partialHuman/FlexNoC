# FlexNoC v0.4.0 — Implementation Roadmap (M0–M8)

**Status:** `V04-M0-R1 REMEDIATED — TARGETED INDEPENDENT CODEX REVIEW PENDING — IMPLEMENTATION PENDING`
**Process:** Antigravity implements → Codex independently reviews each meaningful gate → Project Owner approves scope/decisions/remote operations. One primary report per milestone; follow-up reviews limited to changed findings.

---

## 1. Milestone Matrix

| Milestone | Objective | Key Dependencies | Existing Files Modified | Proposed New Files | Effort | Key Risks & Gate |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **V04-M0** | Implementation readiness, protocol reconciliation, measurement spec (+ M0-R1 M1 readiness remediation) | `v0.3.0` (`93c9b75`) | None | 6 `v0.4.0` planning docs | S | Targeted Codex M0-R1 review + Owner approval |
| **V04-M1** | Regression (`20` suites / `22` execs), strict execution classification (`R01`), artifact isolation (`R02`), raw-mesh accounting & reset race (`R04`) | M0-R1 acceptance + Owner auth | `scripts/run_regression.py`, `scripts/run_synthesis.py`, `scripts/run_experiments.py`, `tests/test_run_regression_and_lint.py`, `tests/test_run_synthesis.py`, `tests/test_run_experiments.py`, `tb/mesh/tb_mesh_2x2_v03.sv`, `tb/mesh/tb_mesh_4x4_v03.sv`, (conditional: `tb/router/tb_flexnoc_router.sv`) | M1 implementation report | M–L | Native Icarus `12.0` compatibility (`tb_mesh_4x4_v03.sv:533-534`); Codex M1 review |
| **V04-M2** | Split into 3 reviewable commits: **M2a** `IA-RTL-01` (Alt A + `arb_req` masking + formal), **M2b** `IA-RTL-02` guards, **M2c** `F-C4-01` malformed `HEAD` | M1 + M0-R05–R08, R11 closure | `output_reservation_controller.sv`, `flexnoc_router.sv`, `mesh_ni_top.sv`, `flexnoc_ni.sv`, `ingress_port_controller.sv` | `tb/formal/*`, invalid-param tests | L | `req[hold_idx]` & rotation invariants; Codex M2 review |
| **V04-M3** | Coverage completion (`IA-DV-02/03/05/06/07`, `F-C1-01`, `F-C3-01`, `F-C4-02`, `F-C5B-02/03`) & independent oracle | M2 | Relevant unit/system TBs | Reusable ledger/scoreboard include | L | Reset-precondition false credit; Codex M3 review |
| **V04-M4** | Dedicated open-loop integrated benchmark env around `mesh_ni_top` (`IA-PERF-01/02`) | M3 + R09/R10 closure | None in `rtl/` | `tb/perf/tb_system_perf_v04.sv` | L | Queue overflow / driver bubble bias; Codex M4 review |
| **V04-M5** | Perf automation runner, manifest schema, validation & CI smoke | M4 | `.github/workflows/ci.yml`, `Makefile` (smoke) | `scripts/run_perf_v04.py`, `tests/test_run_perf_v04.py` | M | CI runtime blowup; Codex M5 review |
| **V04-M6** | Pilot calibration (cost, warm-up, window, drain, backlog, Tier 1 microbenchmarks) | M5 + R12–R14 closure | None | `results/perf_v04/pilot/` (manifested) | M | Under-sampled tails / cost overrun; Codex trace-level repro |
| **V04-M7** | Standard characterization (Tier 3 calibrated matrix, bottleneck attribution, optional raw-mesh diag) | M6 | None | `results/perf_v04/standard/` + analysis | L | Confounding NI ceiling w/ mesh saturation; Codex M7 review |
| **V04-M8** | Evidence-based `v0.5.0` optimization decision, `v0.3.1` evaluation & `v0.4.0` release acceptance | M7 | `README.md`, `CHANGELOG.md`, release notes | `v0.4.0` completion report | M | Release integrity; Codex M8 final review |

---

## 2. Proposed V04-M1 Breakdown (3 Reviewable Increments)

**Production RTL remains 100% frozen (identical to `v0.3.0` `93c9b75`) throughout M1.** `IA-RTL-01` remains preserved as a known failing protocol baseline until M2a.

### M1-A — Regression Inventory & Compatibility
- Register the 6 omitted existing `v0.3.0` suites (`pkg_framing`, `output_reservation_controller`, `ingress_port_controller`, `router_v03`, `mesh_2x2_v03`, `mesh_4x4_v03`) under group `v03_core`, preserving `legacy` (8) and `m5` (6) groups and all 3 default C5-C seeds (`c5c42026`, `11223344`, `deadbeef`).
- Implement mandatory inventory validation (detect missing suite or omitted default seed), unknown-selector rejection, and partial vs full regression distinction.
- Audit Icarus `12.0` compatibility risks — especially procedural unpacked-array assignment literals in `tb/mesh/tb_mesh_4x4_v03.sv:533-534` (`target_nodes = '{...}; hop_counts = '{...};`), enum casts, task/function syntax, fork cancellation, and reset scheduling. **Never modify production RTL for omitted-TB syntax.**

### M1-B — Execution Reliability & Artifact Isolation
- Implement the **13-condition strict execution classification contract** (`FLEXNOC_V0.4.0_TRACEABILITY.md §5`), anchored suite-specific success records, scoped expected diagnostic policy, and full compiler/simulator stdout+stderr retention (including partial output on timeout).
- Isolate execution workspaces across `scripts/run_regression.py`, `scripts/run_synthesis.py`, and `scripts/run_experiments.py` (using private simulator CWDs with private `results/` directories for the legacy benchmark's hardcoded `results/benchmark_summary.json` — prefer CWD isolation over modifying `tb_mesh_performance.sv`).
- Implement `TemporaryDirectory` isolation across all writing Python unit tests and verify preservation of populated fixtures (`NC11`).
- Implement and verify the **Positive Control + 16 Negative Controls (`NC01`–`NC16`)** (with genuine simulator-level checks for selected controls alongside mocked Python tests).

### M1-C — Baseline Verification Accounting & Acceptance
- Fix `tb/mesh/tb_mesh_4x4_v03.sv:121-180` (`IA-DV-04`): eliminate multiple nonblocking increments to shared aggregate counters inside `for (int n = ...)` loops; accumulate independently per node and sum once (observed defect: `256` vs `257` pkts, `820` vs `828` flits across 8 simultaneous dual-destination edges, mask `0010000010000000` — testbench accounting error, **not** NoC loss).
- Fix `tb/mesh/tb_mesh_2x2_v03.sv:436-439` (`IA-DV-07`): eliminate active-edge `rst_n = 0; disable fork;` race at `t=3555000` (`39`/`39` pkts, `200` vs `201` flits); establish deterministic pre-update rising-edge sampling and distinguish completed vs cancelled transfers.
- Evaluate `tb/router/tb_flexnoc_router.sv` only if sampling change is specifically justified.
- Require independent observer agreement (`aggregate == sum of per-node`), a deliberate counter-collapse negative control, full local validation, **separately authorized native Icarus `12.0` qualification** (hosted CI if local 12.0 unavailable — distinguish `M1 locally complete` vs `M1 fully accepted`), and one consolidated M1 report.

---

## 3. Exact Proposed M1 File Scope

- **Automation:** `scripts/run_regression.py`, `scripts/run_synthesis.py`, `scripts/run_experiments.py`.
- **Python tests:** `tests/test_run_regression_and_lint.py`, `tests/test_run_synthesis.py`, `tests/test_run_experiments.py`.
- **HDL verification:** `tb/mesh/tb_mesh_2x2_v03.sv`, `tb/mesh/tb_mesh_4x4_v03.sv`, conditionally `tb/router/tb_flexnoc_router.sv` (only if justified).
- **Documentation:** `docs/architecture/FLEXNOC_V0.4.0_TRACEABILITY.md`, one future M1 implementation report.
- **Strictly excluded:** All `rtl/**`, `Makefile`/CI (unless separately justified for invocation compatibility), `results/synthesis_summary.json`, existing `results/synthesis/`.

---

## 4. Full M1 Acceptance Criteria

1. Production RTL byte-identical to `v0.3.0` (`93c9b7572720f5157d96ceaafb5a1128613330e2`).
2. Mandatory `>= 20` logical HDL suites registered and `>= 22` default executions passing.
3. All 3 default C5-C seeds preserved; all selectors and inventory validation tested.
4. All 13 execution conditions, positive control, and `NC01`–`NC16` demonstrated; full diagnostics retained.
5. Historical tracked result files preserved (CRLF `73E7A633...` / canonical LF `15b75a03...`).
6. Accepted generated artifacts protected from mocked/failed runs; legacy benchmark isolation demonstrated.
7. Raw `2x2` and `4x4` aggregate accounting reconciled with independent observer; deterministic reset/sampling established.
8. Local Icarus + Verilator (`5/5`) + Yosys (`11/11`) + **native Icarus `12.0` qualification** complete (separately authorized if hosted).
9. `IA-RTL-01` preserved transparently as known failing protocol baseline until M2a.
10. Independent Codex M1 acceptance.

---

## 5. Synthesis Baseline (For V04-M2 Delta Tracking)

| Configuration | Local `Yosys 0.70+219` Cells | Local Register Bits |
| :--- | ---: | ---: |
| Standalone NI (`flexnoc_ni`) | `379` | `784` |
| `2x2` NI Mesh (`mesh_ni_top`) | `7,369` | `6,837` |
| `3x2` NI Mesh (`mesh_ni_top`) | `11,051` | `10,255` |
| `4x4` NI Mesh (`mesh_ni_top`) | `29,461` | `27,345` |

---

## 6. Risk Register

| Risk | Likelihood | Impact | Mitigation |
| :--- | :---: | :---: | :--- |
| Omitted TB syntax fails under native Icarus `12.0` (`tb_mesh_4x4_v03.sv:533-534`) | High | Med | Audit & verify under native Icarus `12.0` (TB-only fix, RTL frozen) |
| Strict error regex false-fails deliberate negative controls | Med | Med | Scoped expected-diagnostic contracts (`NC12`/`NC13`) |
| Retained grant violates `req[hold_idx]` or rotates wrong input (M2a) | Low | High | Defer to M2a with `arb_req` masking + formal P1–P7 |
| Tier 3 `440`-run runtime exceeds budget | Med | Med | Pilot calibrate in M6; Tier 2 (4 runs) as CI smoke |
| Unintended `results/` overwrite during runner tests | Med | High | Workspace/CWD isolation + `NC11`/`NC16` + hash checks |
