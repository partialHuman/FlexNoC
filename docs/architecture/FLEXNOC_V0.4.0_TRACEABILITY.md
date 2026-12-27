# FlexNoC v0.4.0 — Maintained Findings Register and Traceability Matrix

**Status:** `PROPOSED — PENDING INDEPENDENT CODEX REVIEW AND PROJECT OWNER APPROVAL`
**Baseline:** `v0.3.0` (`93c9b7572720f5157d96ceaafb5a1128613330e2`)

---

## 1. Evidence Classification Legend

- **IR** — Independently reproduced by Antigravity on `93c9b75`.
- **CS** — Directly confirmed through source inspection of `93c9b75`.
- **CX** — Cited from Codex independent audit summary (standalone audit file not present in workspace).
- **AD** — Analytical derivation from RTL state transitions.
- **HM** — Hypothesis requiring measurement.
- **OD** — Open architectural decision.

---

## 2. Maintained `v0.4.0` Findings Register

| ID | Related Historical | Class | Severity | Affected Source | Evidence | Impact | Proposed Resolution | Milestone | Acceptance Evidence | Disposition |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `IA-RTL-01` | — | Protocol | **Critical** | `flexnoc_router.sv`, `output_reservation_controller.sv` | **IR + CS + CX** | Output data changes under `out_valid && !out_ready` in both modes (`e5004001 -> e5408002`, `94010001 -> 95020002`) | Alt A retained unlocked grant (`hold_valid`, `hold_idx`) | V04-M2 | Formal P1 fail on `v0.3.0`, pass on `v0.4.0`; directed sim; full regression | OPEN |
| `IA-RTL-02` | `F-C5A-01` | Config | High | `mesh_ni_top.sv:103`, `ingress_port_controller.sv:56-57` | **CS + CX** | Noncanonical `X_WIDTH`/`Y_WIDTH != 2` silently overlaps 32-bit header fields | Explicit `X_WIDTH==2 && Y_WIDTH==2 && DATA_WIDTH==32` guards for multi-flit | V04-M2 | Legal pass (`2x2`,`4x4`,`3x2`), invalid reject (`X=3`,`Y=1`,`W=1`,`W=5`) | OPEN |
| `IA-DV-01` | — | Regression | High | `scripts/run_regression.py` | **IR + CS + CX** | 6 existing `v0.3.0` suites omitted (`tb_pkg_framing`, `tb_output_reservation_controller`, `tb_ingress_port_controller`, `tb_router_v03`, `tb_mesh_2x2_v03`, `tb_mesh_4x4_v03`) | Register all 6 -> `20` suites / `22` executions | V04-M1 | `20/20` suites, `22/22` executions green | OPEN |
| `IA-DV-02` | — | Coverage | High | `tb/` reset scenarios | **CX + CS** | State-qualified reset coverage incomplete (`TX_COLLECT`, `TX_INJECT`, `TX_ABORT`, full skid, stalled `TAIL`, active reservation) | Explicit precondition-observed reset tests | V04-M3 | Precondition hit assertions + pass | OPEN |
| `IA-DV-03` | `ANOM-08`, `F-C4-01` | Coverage | High | `ingress_port_controller.sv`, `flexnoc_ni.sv` | **CX + CS** | Anomaly/malformed-HEAD/error-recovery contracts partially verified | Reconcile `ANOM-08`, define `F-C4-01`, test recovery | V04-M2/M3 | Directed anomaly & recovery tests | OPEN |
| `IA-DV-04` | — | Scoreboard | High | System TBs | **CX** | Same-cycle aggregate counter collapse risk | Explicit simultaneous-transfer accounting | V04-M3 | Independent ledger + negative controls | OPEN |
| `IA-DV-05` | — | Coverage | High | `flexnoc_ni.sv`, `output_reservation_controller.sv` | **CX** | Sustained RX backpressure / ORC watchdog path under-exercised in system sim | Directed watchdog & sustained stall tests | V04-M3 | Watchdog alert observed & verified | OPEN |
| `IA-DV-06` | — | Scoreboard | High | System TBs | **CX** | Same-flow ordering & cross-source PID reuse assumptions | Key ledger by unique global `txn_id` (not `pkt_id` alone) | V04-M3 | Ordering & PID-reuse negative controls | OPEN |
| `IA-DV-07` | — | Sampling | High | System TBs | **CX** | Monitor sampling / edge alignment consistency | Standard rising-edge sampled monitor contract | V04-M3 | Verified monitor timing tests | OPEN |
| `IA-AUTO-01` | `F-P5CR-01` | Automation | High | `tests/test_run_synthesis.py`, `scripts/run_synthesis.py` | **CS + CX** | Mocked tests risk contaminating `results/synthesis/` | Mandatory `tempfile.TemporaryDirectory` isolation | V04-M1 | Clean `results/` after `unittest` | OPEN |
| `IA-AUTO-02` | — | Automation | High | `scripts/run_experiments.py` | **CS + CX** | Hardcoded default output paths (`results/sim_perf.vvp`, `results/*_summary.*`) | Unique per-run directories + freshness & promotion policy | V04-M1/M5 | Negative controls + untouched historical files | OPEN |
| `IA-AUTO-03` | `F-R3E-02`, `F-P5B-01` | Automation | High | `scripts/run_regression.py` | **IR + CS + CX** | Need strict exit + marker + unexpected RTL error check + log retention | Extend runner checks without false-failing negative controls | V04-M1 | 8 focused runner negative controls | OPEN |
| `IA-PERF-01` | — | Performance | High | New `tb/perf/` | **AD + CX** | No integrated open-loop NI+Mesh benchmark baseline (`I_max(L) = L/(2L+1)`) | Dedicated open-loop env & multi-seed sweep | V04-M4–M7 | Qualified datasets + manifest provenance | OPEN |
| `IA-PERF-02` | — | Performance | High | `tb_system_2x2_v03.sv`, `tb_system_4x4_v03.sv` | **CX** | `7`-cycle non-hop latency discrepancy from differing payload drivers | Common continuous-payload driver contract | V04-M4 | Microbenchmark matches `H+2L+2` | OPEN |
| `IA-DOC-01` | — | Docs | Supporting | `docs/` | **CX** | 82 `v0.3.0` docs hinder navigation | Compact `v0.4.0` doc set (6 files in M0, single report/gate) | V04-M0–M8 | Valid links, clear ownership | IN PROGRESS |
| `IA-PHY-01` | — | Physical | Future | — | **CX** | No FPGA/ASIC mapping or timing closure | Explicitly deferred to `v0.5.0` | Deferred | N/A in `v0.4.0` | DEFERRED |

---

## 3. Residual Historical `v0.3.0` Findings Reconciliation

| Historical ID | Summary | v0.3.0 Disposition | v0.4.0 Action / Target |
| :--- | :--- | :--- | :--- |
| `F-C1-01` | `tx_pkt_buffer` simultaneous flush/push/pop edge test gap | Non-blocking | Close with directed test in V04-M3 |
| `F-C3-01` | `flexnoc_ni` TX minor observation | Non-blocking | Re-verify in V04-M3 reset/stall matrix |
| `F-C4-01` | `FLIT_HEAD` with `wire_len == 0` treated as length `1` | Non-blocking | Define & implement rejection contract in V04-M2 |
| `F-C4-02` | RX stall/error-state directed coverage gap | Non-blocking | Close with `RX_STREAM_*`/`RX_ERROR` tests in V04-M3 |
| `F-C5A-01` | `mesh_ni_top` coordinate-width guard gap | Non-blocking | Tracked under `IA-RTL-02` in V04-M2 |
| `F-C5B-02` | `2x2` PID allocator hardening | Non-blocking | Upgrade with collision-free allocator in V04-M3 |
| `F-C5B-03` | `2x2` seed control hardening | Non-blocking | Add `+SEED=` override support in V04-M3 |
| `F-P5B-01` | Legacy `$finish(1)` raw exit behavior | Mitigated | Tracked under `IA-AUTO-03` in V04-M1 |
| `F-R3E-02` | `tb_output_reservation_controller` raw `vvp` exit `0` on failure | Mitigated | Keep marker mitigation; add strict runner checks in V04-M1 |
| `F-R2-02` | Hosted synthesis & benchmark validation | **CLOSED (v0.3.0)** | Remains closed |
| `F-R3E-01` | Pre-R3-D doc cell counts | **CLOSED (v0.3.0)** | Remains closed |

---

## 4. Artifact & Hash Convention

- Historical tracked evidence: `results/synthesis_summary.json` (checked-out SHA256: `73E7A633C0BA5E05C1934CBEE7E4A30F88195117CD014359380F9FE7163C3548`).
- Distinguish checked-out file bytes from Git blob bytes where CRLF/LF differs.
- All negative-control runs use temporary directories; accepted benchmark datasets are promoted explicitly with full provenance manifests.
