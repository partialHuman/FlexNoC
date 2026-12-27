# FlexNoC v0.4.0 — Implementation Roadmap (M0–M8)

**Status:** `PROPOSED — PENDING INDEPENDENT CODEX REVIEW AND PROJECT OWNER APPROVAL`
**Process:** Antigravity implements → Codex independently reviews each meaningful gate → Project Owner approves scope/decisions/remote operations. One primary report per milestone; follow-up reviews limited to changed findings.

---

## 1. Milestone Matrix

| Milestone | Objective | Key Dependencies | Existing Files Modified | Proposed New Files | Effort | Key Risks & Gate |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **V04-M0** | Implementation readiness, protocol reconciliation, measurement spec | `v0.3.0` (`93c9b75`) | None | 6 `v0.4.0` planning docs | S | Codex M0 review + Owner approval |
| **V04-M1** | Regression (`20` suites / `22` execs) & artifact isolation (`IA-DV-01`, `IA-AUTO-01/02/03`) | M0 approval | `scripts/run_regression.py`, `scripts/run_synthesis.py`, `tests/test_run_*.py` | Targeted negative-control tests | M | False-fail on deliberate error tests; Codex M1 review |
| **V04-M2** | Fix `IA-RTL-01` (Alt A), `IA-RTL-02` guards, `F-C4-01` contract, formal suite | M1 | `output_reservation_controller.sv`, `flexnoc_router.sv`, `mesh_ni_top.sv`, `flexnoc_ni.sv`, `ingress_port_controller.sv` | `tb/formal/*`, invalid-param tests | L | `req[hold_idx]` invariant corner cases; Codex M2 review |
| **V04-M3** | Coverage completion (`IA-DV-02..07`, `F-C1-01`, `F-C4-02`, `F-C5B-02/03`) & independent oracle | M2 | Relevant unit/system TBs | Reusable ledger/scoreboard include | L | Reset-precondition false credit; Codex M3 review |
| **V04-M4** | Dedicated open-loop integrated benchmark env around `mesh_ni_top` (`IA-PERF-01/02`) | M3 | None in `rtl/` | `tb/perf/tb_system_perf_v04.sv` | L | Queue overflow / driver bubble bias; Codex M4 review |
| **V04-M5** | Perf automation runner, manifest schema, validation & CI smoke | M4 | `.github/workflows/ci.yml`, `Makefile` (smoke) | `scripts/run_perf_v04.py`, `tests/test_run_perf_v04.py` | M | CI runtime blowup; Codex M5 review |
| **V04-M6** | Pilot calibration (cost, warm-up, window, drain, backlog, Tier 1 microbenchmarks) | M5 | None | `results/perf_v04/pilot/` (manifested) | M | Under-sampled tails / cost overrun; Codex trace-level repro |
| **V04-M7** | Standard characterization (Tier 3 calibrated matrix, bottleneck attribution, optional raw-mesh diag) | M6 | None | `results/perf_v04/standard/` + analysis | L | Confounding NI ceiling w/ mesh saturation; Codex M7 review |
| **V04-M8** | Evidence-based `v0.5.0` optimization decision, `v0.3.1` evaluation & `v0.4.0` release acceptance | M7 | `README.md`, `CHANGELOG.md`, release notes | `v0.4.0` completion report | M | Release integrity; Codex M8 final review |

---

## 2. Omitted Suites Planned for V04-M1 Integration

All `6` were independently compiled and run locally on `93c9b75` — **all `6/6` passed with exit `0` and `[ALL TESTS PASSED]`**:

| Suite File | Top Module | Checks Observed | RTL Dependencies |
| :--- | :--- | :---: | :--- |
| `tb/unit/tb_pkg_framing.sv` | `tb_pkg_framing` | `155/155` | `flexnoc_pkg.sv` |
| `tb/unit/tb_output_reservation_controller.sv` | `tb_output_reservation_controller` | `306/306` | `flexnoc_pkg.sv`, `round_robin_arbiter.sv`, `output_reservation_controller.sv` |
| `tb/unit/tb_ingress_port_controller.sv` | `tb_ingress_port_controller` | `87/87` | `flexnoc_pkg.sv`, `input_fifo.sv`, `route_compute.sv`, `ingress_port_controller.sv` |
| `tb/router/tb_router_v03.sv` | `tb_router_v03` | `96/96` | Full multi-flit router RTL |
| `tb/mesh/tb_mesh_2x2_v03.sv` | `tb_mesh_2x2_v03` | `50/50` | Full multi-flit router + `mesh_top.sv` |
| `tb/mesh/tb_mesh_4x4_v03.sv` | `tb_mesh_4x4_v03` | `28/28` | Full multi-flit router + `mesh_top.sv` |

Integrating these brings the automated baseline from **`14` suites / `16` executions** to **`20` suites / `22` executions**.

---

## 3. Synthesis Baseline (For V04-M2 Delta Tracking)

| Configuration | Local `Yosys 0.70+219` Cells | Local Register Bits |
| :--- | ---: | ---: |
| Standalone NI (`flexnoc_ni`) | `379` | `784` |
| `2x2` NI Mesh (`mesh_ni_top`) | `7,369` | `6,837` |
| `3x2` NI Mesh (`mesh_ni_top`) | `11,051` | `10,255` |
| `4x4` NI Mesh (`mesh_ni_top`) | `29,461` | `27,345` |

Expected `V04-M2` delta under Alternative A: `~20` extra sequential bits per router (`hold_valid` + `hold_idx` × 5 outputs) plus small combinational mux/gate logic — exact measured deltas must be explained, not required to match `v0.3.0`.

---

## 4. Risk Register

| Risk | Likelihood | Impact | Mitigation |
| :--- | :---: | :---: | :--- |
| Retained grant violates `req[hold_idx]` during unexpected IPC drop | Low | High | Explicit invariant assertion + formal property P4 |
| Legacy mode vs multi-flit mode fix diverges | Med | High | Formal P1 + directed test on both `MULTI_FLIT_ENABLE=0` & `1` |
| Formal tool limitations in local/hosted Yosys | Med | Med | Use `bmc` + `k-induction` supported by OSS CAD Suite; clearly label scope |
| Tier 3 `440`-run runtime exceeds CI/local budget | Med | Med | Pilot calibrate in M6; keep Tier 2 (4 runs) as CI smoke |
| Unintended `results/` overwrite during runner tests | Med | High | Enforce `TemporaryDirectory` in M1 + SHA256 check |
| Scope creep into `v0.5.0` ping-pong / FPGA work | High | Med | Strict M0 scope exclusion list enforced at every Codex gate |

---

## 5. Independent Review & Ownership Division

- **Antigravity:** Detailed planning, authorized implementation, testbenches, automation, experiment execution, controlled Git ops.
- **Codex:** Independent planning/code/formal/verification/measurement/release acceptance reviews at M0, M1, M2, M3, M4–M5, M6, M7, M8.
- **Project Owner:** Scope approval, architectural decisions, milestone authorization, optimization selection, remote operations & publication.
