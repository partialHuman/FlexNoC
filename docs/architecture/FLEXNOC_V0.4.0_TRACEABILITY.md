# FlexNoC v0.4.0 — Maintained Findings Register and Traceability Matrix

**Status:** `V04-M0-R1 REMEDIATED — TARGETED INDEPENDENT CODEX REVIEW PENDING — IMPLEMENTATION PENDING`
**Baseline:** `v0.3.0` (`93c9b7572720f5157d96ceaafb5a1128613330e2`, tree `238f64431922a7b1cd88109ebd673515fd002b88`)

---

## 1. Evidence Classification Legend

- **IR** — Independently reproduced by Antigravity on `93c9b75`.
- **CS** — Directly confirmed through source inspection of `93c9b75`.
- **CX** — Cited from Codex independent review/audit summary (standalone review file not present in workspace).
- **AD** — Analytical derivation from RTL state transitions.
- **HM** — Hypothesis requiring measurement.
- **OD** — Open architectural decision.

---

## 2. V04-M0-R1 Review Findings Register (All 16 Findings Retained)

Status legend: **R01–R04** = `PLANNING CONTRACT REMEDIATED — INDEPENDENT CODEX ACCEPTANCE PENDING — IMPLEMENTATION PENDING` (underlying technical defects remain **OPEN** until implemented and verified).

| Review ID | Gate | Severity | Summary & Affected Contract | Current Status |
| :--- | :--- | :--- | :--- | :--- |
| **`V04-M0-R01`** | **M1 planning** | **High** | Strict 13-condition execution classification, anchored suite-specific success records, expected diagnostic policy, complete stdout/stderr retention, and 16 enumerated negative controls + positive control | **PLANNING CONTRACT REMEDIATED — CODEX ACCEPTANCE PENDING** |
| **`V04-M0-R02`** | **M1 planning** | **High** | Complete artifact isolation across regression, synthesis, legacy benchmark (`scripts/run_experiments.py` + hardcoded `results/benchmark_summary.json`), unit tests, timeouts, and concurrent runs; existing `results/synthesis/` unqualified | **PLANNING CONTRACT REMEDIATED — CODEX ACCEPTANCE PENDING** |
| **`V04-M0-R03`** | **M1 planning** | **High** | Mandatory `20`-suite / `22`-execution inventory, exact IDs/sources/tops/selectors, preserved 3 C5-C seeds, inventory validation, and native Icarus `12.0` compatibility gate (incl. `tb_mesh_4x4_v03.sv:533-534`) | **PLANNING CONTRACT REMEDIATED — CODEX ACCEPTANCE PENDING** |
| **`V04-M0-R04`** | **M1 planning** | **High** | Move raw-mesh aggregate accounting (`tb_mesh_4x4_v03.sv:121-180`: `256` vs `257` pkts, `820` vs `828` flits, mask `0010000010000000`) & `2x2` reset race (`tb_mesh_2x2_v03.sv:436-439`: `200` vs `201` flits at `t=3555000`) into M1 | **PLANNING CONTRACT REMEDIATED — CODEX ACCEPTANCE PENDING** |
| `V04-M0-R05` | M2 architecture | High | Alt A accepted-owner `round_robin_arbiter` masking (`arb_req` masked to `hold_idx` when `hold_valid == 1`) | DEFERRED TO M2 |
| `V04-M0-R06` | M2 architecture | High | Explicit 12-row `output_locked`/`hold_valid` precedence table & `req[hold_idx]` persistence proof | DEFERRED TO M2 |
| `V04-M0-R07` | M2 architecture | High | `IA-RTL-02` complete multi-flit guard scope (`flexnoc_ni.sv:90-103,396-397`, standalone router/mesh) & portable rejection | DEFERRED TO M2 |
| `V04-M0-R08` | M2 architecture | Medium | Formal property sampling/reset/cover precision & proof-method scoping | DEFERRED TO M2 |
| `V04-M0-R09` | M3/M4 oracle | Medium | Independent transaction oracle, `txn_id` keying, cross-source PID reuse, common-mode builder avoidance | DEFERRED TO M3/M4 |
| `V04-M0-R10` | M4/M5 bench | Medium | Open-loop external queue semantics, conservation categories (`rejected`/`aborted`/`reset_cancelled`), driver contract | DEFERRED TO M4/M5 |
| `V04-M0-R11` | M2c / M3 anomaly | Medium | `F-C4-01` malformed `FLIT_HEAD` (`wire_len == 0`) pop-on-entry contract & RX-boundary vs mesh scope; `ANOM-08` | DEFERRED TO M2c/M3 |
| `V04-M0-R12` | M6 before M7 | Medium | Percentile convention, `W_meas->W_drain` cohort rule, dest-buffering boundary, censored samples | DEFERRED TO M6 |
| `V04-M0-R13` | M6 before M7 | Medium | Warm-up, window, drain, backlog sizing, seed dispersion & sample-size calibration | DEFERRED TO M6 |
| `V04-M0-R14` | M6 before M7 | Medium | Result manifest schema (`input_trace_id`, `raw_evidence_ref`) & revision segregation | DEFERRED TO M6 |
| `V04-M0-R15` | Later doc/dec | Low | Conditional reg-bit delta table (`+80`/`+120`/`+320`) & combinational timing-feedback note | DEFERRED |
| `V04-M0-R16` | Later doc/dec | Low | `v0.3.1` maintenance-release posture & process/navigation polish (`IA-DOC-01`) | DEFERRED |

---

## 3. Maintained `v0.4.0` Technical Findings Register

| ID | Related Historical | Class | Severity | Affected Source | Evidence | Impact | Proposed Resolution | Milestone | Disposition |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `IA-RTL-01` | — | Protocol | **Critical** | `flexnoc_router.sv`, `output_reservation_controller.sv` | **IR + CS + CX** | Output data changes under `out_valid && !out_ready` in both modes (`e5004001 -> e5408002`, `94010001 -> 95020002`) | Alt A retained unlocked grant (`hold_valid`, `hold_idx`) — **preserved as known failing baseline in M1** | V04-M2 | OPEN |
| `IA-RTL-02` | `F-C5A-01` | Config | High | `mesh_ni_top.sv:103`, `flexnoc_ni.sv:90-103`, `ingress_port_controller.sv:56-57` | **CS + CX** | Noncanonical `X_WIDTH`/`Y_WIDTH != 2` silently overlaps 32-bit header fields | Explicit `X_WIDTH==2 && Y_WIDTH==2 && DATA_WIDTH==32` guards for multi-flit | V04-M2 | OPEN |
| `IA-DV-01` | — | Regression | High | `scripts/run_regression.py` | **IR + CS + CX** | 6 existing `v0.3.0` suites omitted from registry | Register all 6 -> `20` suites / `22` executions (`R03`) | V04-M1 (M1-A) | OPEN |
| `IA-DV-02` | — | Coverage | High | `tb/` reset scenarios | **CX + CS** | State-qualified reset coverage incomplete | Explicit precondition-observed reset tests | V04-M3 | OPEN |
| `IA-DV-03` | `ANOM-08`, `F-C4-01` | Coverage | High | `ingress_port_controller.sv`, `flexnoc_ni.sv`, `route_compute.sv:38-42` | **CX + CS** | Anomaly/malformed-HEAD/error-recovery contracts partially verified | Reconcile `ANOM-08`, define `F-C4-01`, test recovery | V04-M2/M3 | OPEN |
| `IA-DV-04` | — | Scoreboard | High | `tb/mesh/tb_mesh_4x4_v03.sv:121-180` | **CS + CX** | Multiple NBA increments collapse simultaneous updates (`256` vs `257` pkts, `820` vs `828` flits; mask `0010000010000000`) — testbench accounting error, **not** NoC loss | Per-node independent counters + aggregate sum (`R04`) | V04-M1 (M1-C) | OPEN |
| `IA-DV-05` | — | Coverage | High | `flexnoc_ni.sv`, `output_reservation_controller.sv` | **CX** | Sustained RX backpressure / ORC watchdog path under-exercised | Directed watchdog & sustained stall tests | V04-M3 | OPEN |
| `IA-DV-06` | — | Scoreboard | High | System TBs | **CX** | Same-flow ordering & cross-source PID reuse assumptions | Key ledger by unique global `txn_id` | V04-M3 | OPEN |
| `IA-DV-07` | — | Sampling | High | `tb/mesh/tb_mesh_2x2_v03.sv:436-439`, eval `tb_flexnoc_router.sv` | **CS + CX** | Active-edge `rst_n = 0; disable fork;` races transfer sampling (`39`/`39` pkts, `200` vs `201` flits at `t=3555000`) | Deterministic reset & pre-update rising-edge sampling (`R04`) | V04-M1 (M1-C) | OPEN |
| `IA-AUTO-01` | `F-P5CR-01` | Automation | High | `scripts/run_synthesis.py`, `tests/test_run_synthesis.py` | **IR + CS + CX** | Existing `results/synthesis/synthesis_summary.json` holds mocked failure (`tx_skid_buffer` timeout, `yosys_version: null`) — **unqualified** | Temporary test workspaces + fixture preservation (`R02`) | V04-M1 (M1-B) | OPEN |
| `IA-AUTO-02` | — | Automation | High | `scripts/run_experiments.py:40,152,234-237` | **CS + CX** | Hardcoded default outputs; legacy TB writes `results/benchmark_summary.json` relative to CWD | Unique exec workspaces + private `results/` dir (`R02`) | V04-M1 (M1-B) | OPEN |
| `IA-AUTO-03` | `F-R3E-02`, `F-P5B-01` | Automation | High | `scripts/run_regression.py` | **IR + CS + CX** | Need 13-condition execution classification, stdout/stderr retention, expected diagnostic policy | Strict classification + 16 negative controls (`R01`) | V04-M1 (M1-B) | OPEN |
| `IA-PERF-01` | — | Performance | High | New `tb/perf/` | **AD + CX** | No integrated open-loop NI+Mesh baseline (`I_max(L)=L/(2L+1)`) | Dedicated open-loop env & multi-seed sweep | V04-M4–M7 | OPEN |
| `IA-PERF-02` | — | Performance | High | `tb_system_2x2_v03.sv`, `tb_system_4x4_v03.sv` | **CX** | `7`-cycle non-hop latency discrepancy from differing payload drivers | Common continuous-payload driver contract | V04-M4 | OPEN |
| `IA-DOC-01` | — | Docs | Supporting | `docs/` | **CX** | 82 `v0.3.0` docs hinder navigation | Compact `v0.4.0` doc set | V04-M0–M8 | IN PROGRESS |
| `IA-PHY-01` | — | Physical | Future | — | **CX** | No FPGA/ASIC mapping or timing closure | Deferred to `v0.5.0` | Deferred | DEFERRED |

---

## 4. Residual Historical `v0.3.0` Findings

| Historical ID | Summary | v0.3.0 Disposition | v0.4.0 Action / Target |
| :--- | :--- | :--- | :--- |
| `F-C1-01` | `tx_pkt_buffer` simultaneous flush/push/pop edge test gap | Non-blocking | V04-M3 |
| `F-C3-01` | `flexnoc_ni` TX minor observation | Non-blocking | V04-M3 |
| `F-C4-01` | `FLIT_HEAD` with `wire_len == 0` treated as length `1` | Non-blocking | V04-M2c |
| `F-C4-02` | RX stall/error-state directed coverage gap | Non-blocking | V04-M3 |
| `F-C5A-01` | `mesh_ni_top` coordinate-width guard gap | Non-blocking | `IA-RTL-02` (V04-M2b) |
| `F-C5B-02` | `2x2` PID allocator hardening | Non-blocking | V04-M3 |
| `F-C5B-03` | `2x2` seed control hardening | Non-blocking | V04-M3 |
| `F-P5B-01` | Legacy `$finish(1)` raw exit behavior | Mitigated | `IA-AUTO-03` (V04-M1-B) |
| `F-R3E-02` | `tb_output_reservation_controller` raw `vvp` exit `0` on failure | Mitigated | Preserve marker mitigation; `IA-AUTO-03` (V04-M1-B) |
| `F-R2-02` | Hosted synthesis & benchmark validation | **CLOSED (v0.3.0)** | Remains closed |
| `F-R3E-01` | Pre-R3-D doc cell counts | **CLOSED (v0.3.0)** | Remains closed |

---

## 5. V04-M1 Strict Execution Classification Contract (`V04-M0-R01`)

An ordinary HDL simulation passes **only** when **all 13** applicable conditions hold:
1. Intended compiler and simulator successfully launched.
2. Compilation completed within configured timeout.
3. Compilation returned exit status `0`.
4. Compilation produced the expected fresh executable.
5. Intended top module and parameter configuration executed.
6. Simulation completed within configured timeout.
7. Simulation returned exit status `0`.
8. Required anchored suite-specific success record is present.
9. Contradictory failure summaries are absent.
10. No unexpected runtime RTL error, assertion failure, or fatal in stdout **or** stderr.
11. Expected negative diagnostics (if declared) match their exact contract.
12. Required artifacts are fresh and attributable to this execution.
13. Requested suite, configuration, and effective seed match observed execution identity.

Complete compiler and simulator **stdout and stderr** (including partial output on timeout) must be retained and attributable to each execution; console output may remain concise. A full regression cannot pass if any mandatory execution is omitted.

### 5.1 Anchored Suite-Specific Success Records

Do **not** require bare equality with `[ALL TESTS PASSED]`:
- Suites emitting trailing text match anchored suite-specific patterns:
  - `tb_router_v03`: `^\[ALL TESTS PASSED\] 20/20 Scenarios Verified Cleanly\.$`
  - `tb_mesh_2x2_v03`: `^\[ALL TESTS PASSED\] 2x2 Mesh Multi-Flit Wormhole Verified\.$`
  - `tb_mesh_4x4_v03`: `^\[ALL TESTS PASSED\] 4x4 Mesh Multi-Flit Wormhole Verified\.$`
  - Other suites: anchored `^\[ALL TESTS PASSED\]` plus suite summary consistency check (`Fail=0`, `Total==Pass`) where emitted.

### 5.2 Expected Diagnostic Policy

- **Compilation phase:** Compiler warnings mentioning `$error` syntax inside `always_comb`/`always_ff` are classified as compiler warnings (not runtime failures).
- **Simulation phase:** Unexpected runtime `ERROR:`, assertion failure, or fatal in stdout or stderr **fails** the execution. No broad substring whitelist; never ignore stderr.
- **Scoped expected diagnostics:** Must declare `(suite, scenario, phase, category, source/assertion identity, expected count, expected outcome)`. Missing, extra, or misplaced expected diagnostics **fail**. Selected negative controls require genuine simulator-level evidence in addition to mocked Python tests.

---

## 6. Mandatory V04-M1 Negative-Control Matrix (`V04-M0-R01` / `R02`)

Plus a valid **Positive Control** (`compile=0`, `sim=0`, anchored marker present, no unexpected diagnostics, fresh artifacts, matching identity -> **PASS**).

| Control | Condition | Proposed Test Path / Production Function | Required Outcome & Evidence |
| :--- | :--- | :--- | :--- |
| `NC01` | Sim exit `0`, missing success marker | `test_run_regression_and_lint.py` → `run_single_sim` | Fail (missing marker) |
| `NC02` | Sim exit `0`, valid marker + unexpected RTL error | `test_run_regression_and_lint.py` → `run_single_sim` + live sim | Fail (unexpected runtime error) |
| `NC03` | Nonzero sim exit with success marker | `test_run_regression_and_lint.py` → `run_single_sim` | Fail (nonzero exit) |
| `NC04` | Nonzero sim exit without marker | `test_run_regression_and_lint.py` → `run_single_sim` | Fail (nonzero exit + missing marker) |
| `NC05` | Simulation timeout | `test_run_regression_and_lint.py` → `run_single_sim` | Fail (timeout attribution + partial output) |
| `NC06` | Compilation failure | `test_run_regression_and_lint.py` → `run_test` | Fail without running stale `.vvp` |
| `NC07` | Missing compiler or simulator | `test_run_regression_and_lint.py` → `run_test` / `run_single_sim` | Fail (execution attribution) |
| `NC08` | Missing mandatory suite or default seed | `test_run_regression_and_lint.py` → inventory validator | Fail (inventory mismatch) |
| `NC09` | Stale executable or required result | `test_run_regression_and_lint.py` / `test_run_experiments.py` | Fail (freshness check) |
| `NC10` | Wrong execution identity, config, or seed | `test_run_regression_and_lint.py` → identity validator | Fail (identity mismatch) |
| `NC11` | Mocked synthesis failure w/ populated fixture | `test_run_synthesis.py` → `run_synthesis` | Fail cleanly; preexisting fixture preserved |
| `NC12` | Correct scoped expected negative diagnostic | `test_run_regression_and_lint.py` + live sim | Pass **only** when independently verified |
| `NC13` | Missing, extra, or misplaced expected diagnostic | `test_run_regression_and_lint.py` → diagnostic matcher | Fail (contract mismatch) |
| `NC14` | Unexpected runtime error emitted only on stderr | `test_run_regression_and_lint.py` → `run_single_sim` | Fail (stderr error detected) |
| `NC15` | Compilation timeout | `test_run_regression_and_lint.py` → `run_test` | Fail (timeout + partial diagnostics retained) |
| `NC16` | Repeated or concurrent runs on same target | Regression / synthesis / experiments tests | Independently attributable artifacts, no collisions |

---

## 7. Mandatory `20`-Suite / `22`-Execution Regression Inventory (`V04-M0-R03`)

*(Prospective target for V04-M1-A — **NOT yet registered or native Icarus 12.0 qualified**. Existing 14 registered suites verified verbatim from `scripts/run_regression.py`; 6 additional suites observed passing locally on Icarus `14.0 devel` totaling `722` checks.)*

All suites use `-g2012 -Irtl/common -s <top>` with `iverilog` / `vvp`.

| # | Suite ID | Status | Testbench Path | Top Module | Cat / Group | Execs & Seed | Success Record |
| ---: | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | `input_fifo` | Existing | `tb/unit/tb_input_fifo.sv` | `tb_input_fifo` | `unit` / `legacy` | 1 (det) | `[ALL TESTS PASSED]` |
| 2 | `route_compute` | Existing | `tb/unit/tb_route_compute.sv` | `tb_route_compute` | `unit` / `legacy` | 1 (det) | `[ALL TESTS PASSED]` |
| 3 | `round_robin_arbiter` | Existing | `tb/unit/tb_round_robin_arbiter.sv` | `tb_round_robin_arbiter` | `unit` / `legacy` | 1 (det) | `[ALL TESTS PASSED]` |
| 4 | `crossbar_switch` | Existing | `tb/unit/tb_crossbar_switch.sv` | `tb_crossbar_switch` | `unit` / `legacy` | 1 (det) | `[ALL TESTS PASSED]` |
| 5 | `flexnoc_router` | Existing | `tb/router/tb_flexnoc_router.sv` | `tb_flexnoc_router` | `router` / `legacy` | 1 (det) | `[ALL TESTS PASSED]` |
| 6 | `mesh_2x2` | Existing | `tb/mesh/tb_mesh_2x2.sv` | `tb_mesh_2x2` | `mesh` / `legacy` | 1 (det) | `[ALL TESTS PASSED]` |
| 7 | `mesh_4x4` | Existing | `tb/mesh/tb_mesh_4x4.sv` | `tb_mesh_4x4` | `mesh` / `legacy` | 1 (det) | `[ALL TESTS PASSED]` |
| 8 | `scoreboard_fault_injection` | Existing | `tb/unit/tb_scoreboard_fault_injection.sv` | `tb_scoreboard_fault_injection` | `unit` / `legacy` | 1 (det) | `[ALL TESTS PASSED]` (scoped expected fault-injection diagnostics) |
| 9 | `tx_pkt_buffer` | Existing | `tb/unit/tb_tx_pkt_buffer.sv` | `tb_tx_pkt_buffer` | `unit` / `m5` | 1 (det) | `[ALL TESTS PASSED]` |
| 10 | `tx_skid_buffer` | Existing | `tb/unit/tb_tx_skid_buffer.sv` | `tb_tx_skid_buffer` | `unit` / `m5` | 1 (det) | `[ALL TESTS PASSED]` |
| 11 | `flexnoc_ni_tx` | Existing | `tb/unit/tb_flexnoc_ni_tx.sv` | `tb_flexnoc_ni_tx` | `unit` / `m5` | 1 (det) | `[ALL TESTS PASSED]` |
| 12 | `flexnoc_ni_rx` | Existing | `tb/unit/tb_flexnoc_ni_rx.sv` | `tb_flexnoc_ni_rx` | `unit` / `m5` | 1 (det) | `[ALL TESTS PASSED]` |
| 13 | `system_2x2_v03` | Existing | `tb/mesh/tb_system_2x2_v03.sv` | `tb_system_2x2_v03` | `mesh` / `m5` | 1 (fixed) | `[ALL TESTS PASSED]` |
| 14 | `system_4x4_v03` | Existing | `tb/mesh/tb_system_4x4_v03.sv` | `tb_system_4x4_v03` | `mesh` / `m5` | **3** (`c5c42026`, `11223344`, `deadbeef`) | `[ALL TESTS PASSED]` |
| 15 | `pkg_framing` *(new)* | Planned M1-A | `tb/unit/tb_pkg_framing.sv` | `tb_pkg_framing` | `unit` / `v03_core` | 1 (det, `155` obs) | `[ALL TESTS PASSED]` |
| 16 | `output_reservation_controller` *(new)* | Planned M1-A | `tb/unit/tb_output_reservation_controller.sv` | `tb_output_reservation_controller` | `unit` / `v03_core` | 1 (det, `306` obs) | `[ALL TESTS PASSED]` |
| 17 | `ingress_port_controller` *(new)* | Planned M1-A | `tb/unit/tb_ingress_port_controller.sv` | `tb_ingress_port_controller` | `unit` / `v03_core` | 1 (det, `87` obs) | `[ALL TESTS PASSED]` |
| 18 | `router_v03` *(new)* | Planned M1-A | `tb/router/tb_router_v03.sv` | `tb_router_v03` | `router` / `v03_core` | 1 (det, `96` obs) | `^\[ALL TESTS PASSED\] 20/20 Scenarios Verified Cleanly\.$` |
| 19 | `mesh_2x2_v03` *(new)* | Planned M1-A | `tb/mesh/tb_mesh_2x2_v03.sv` | `tb_mesh_2x2_v03` | `mesh` / `v03_core` | 1 (det, `50` obs) | `^\[ALL TESTS PASSED\] 2x2 Mesh Multi-Flit Wormhole Verified\.$` |
| 20 | `mesh_4x4_v03` *(new)* | Planned M1-A | `tb/mesh/tb_mesh_4x4_v03.sv` | `tb_mesh_4x4_v03` | `mesh` / `v03_core` | 1 (det, `28` obs) | `^\[ALL TESTS PASSED\] 4x4 Mesh Multi-Flit Wormhole Verified\.$` |

- **Totals:** `20` logical suites (`8` `legacy` + `6` `m5` + `6` new `v03_core`), `22` default executions (`14+2+6`). Preserve existing `legacy` and `m5` group populations, all 3 default C5-C seeds, unknown-selector rejection, and explicit separation of partial vs full acceptance runs.

**Ordered Compile Sources for Existing & New Suites:**
- `pkg_framing`: `flexnoc_pkg.sv`, TB.
- `output_reservation_controller`: `flexnoc_pkg.sv`, `round_robin_arbiter.sv`, `output_reservation_controller.sv`, TB.
- `ingress_port_controller`: `flexnoc_pkg.sv`, `input_fifo.sv`, `route_compute.sv`, `ingress_port_controller.sv`, TB.
- `router_v03`: `flexnoc_pkg.sv`, `input_fifo.sv`, `route_compute.sv`, `round_robin_arbiter.sv`, `output_reservation_controller.sv`, `ingress_port_controller.sv`, `crossbar_switch.sv`, `flexnoc_router.sv`, TB.
- `mesh_2x2_v03`, `mesh_4x4_v03`: `router_v03` RTL + `mesh_top.sv`, TB.
- Existing 14 suites retain their exact `scripts/run_regression.py` source lists verbatim.

---

## 8. Artifact Isolation & Historical Hash Representation (`V04-M0-R02`)

- **Historical tracked `results/synthesis_summary.json`:**
  - Checked-out working-tree (CRLF) SHA256: `73E7A633C0BA5E05C1934CBEE7E4A30F88195117CD014359380F9FE7163C3548`
  - Canonical Git-blob (LF, `93c9b75:results/synthesis_summary.json`) SHA256: `15b75a0393fba4a42c99f7d7aced70bdab2fa65775e2ae0ab6a471558da7e81a`
  - Do **not** treat CRLF vs LF hash differences as evidence corruption.
- **Existing generated `results/synthesis/synthesis_summary.json` (read-only verified):** Contains mocked failure output (`"yosys_version": null`, `"targets_requested": 1`, `"targets_failed": 1`, `"name": "tx_skid_buffer"`, `"error": "Yosys synthesis timed out after 120s."`). Treat as **unqualified existing generated artifacts**; do not delete, clean, or regenerate during M0-R1.
- **Five artifact classes:** (1) Historical tracked evidence, (2) Previously accepted generated evidence, (3) Unqualified existing generated artifacts, (4) Temporary unit-test fixtures, (5) Newly generated experimental outputs.
- **Isolation rules for M1:** Unique per-execution workspace directories, absolute input paths, private simulator CWD (including a private `results/` directory inside legacy benchmark run workspaces because `tb_mesh_performance.sv` hardcodes `results/benchmark_summary.json` relative to CWD), `TemporaryDirectory` for every writing unit test, freshness validation, and explicit promotion of accepted evidence. Failed runs must never overwrite earlier accepted results.
