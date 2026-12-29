# FlexNoC v0.4.0 — Scope and Release Objectives

**Status:** `PROPOSED — PENDING INDEPENDENT CODEX REVIEW AND PROJECT OWNER APPROVAL`
**Baseline:** `v0.3.0` (`93c9b7572720f5157d96ceaafb5a1128613330e2`, tree `238f64431922a7b1cd88109ebd673515fd002b88`)
**Planning Branch:** `planning/v0.4.0-implementation-readiness`

---

## 1. Proposed Release Theme

**FlexNoC v0.4.0 — Protocol Hardening and Integrated Network Performance Characterization**

FlexNoC `v0.4.0` corrects the independently confirmed stalled-output ready/valid protocol defect (`IA-RTL-01`), hardens parameter/framing guards and verification infrastructure (`20` suites / `22` executions), and establishes a reproducible, open-loop integrated NI+Mesh (`mesh_ni_top`) performance baseline. **Performance optimization is explicitly NOT required in `v0.4.0`**; the release establishes the trustworthy baseline needed to justify any `v0.5.0` optimization.

---

## 2. Mandatory Deliverables

| Area | Deliverable | Target Milestone |
| :--- | :--- | :--- |
| Protocol | Fix `IA-RTL-01` stalled-output ready/valid stability in **both** `MULTI_FLIT_ENABLE=1` and `MULTI_FLIT_ENABLE=0` modes | V04-M2 |
| Configuration | Enforce canonical coordinate-width guards (`IA-RTL-02`) without breaking supported legacy configurations | V04-M2 |
| Anomaly Contract | Define and implement approved malformed-HEAD length rejection (`F-C4-01`) and reconcile `ANOM-08` | V04-M2 |
| Formal | Maintained ready/valid stability, mutual-exclusion, ownership, and cover properties (failing on `v0.3.0`, passing on `v0.4.0`) | V04-M2 |
| Regression | Register all `6` omitted existing HDL suites (`14 -> 20` suites, `16 -> 22` executions; **prospective**, pending M1 registration & native Icarus `12.0` qualification) | V04-M1 |
| Automation | Artifact isolation (`IA-AUTO-01/02`, incl. `scripts/run_experiments.py`), strict 13-condition classification & 16 negative controls (`IA-AUTO-03`), log retention | V04-M1 |
| Baseline Accounting | Raw-mesh aggregate counter collapse (`IA-DV-04`, `tb_mesh_4x4_v03.sv`) and `2x2` reset-edge race (`IA-DV-07`, `tb_mesh_2x2_v03.sv`) reconciled against independent observer | V04-M1 |
| Verification | Remaining state-qualified reset/stall/error/watchdog tests, independent transaction scoreboard, PID/seed hardening | V04-M3 |
| Benchmark Env | Dedicated verification-side open-loop environment around `mesh_ni_top` with passive probes | V04-M4 |
| Perf Automation | Reproducible runner, manifest provenance, freshness/schema validation, CI smoke integration | V04-M5 |
| Pilot & Baseline | Pilot calibration (cost, warm-up, window, drain, backlog) and multi-seed standard characterization | V04-M6–M7 |
| Release | Evidence-based optimization decision (`v0.5.0` input) and independently reviewed `v0.4.0` release | V04-M8 |

---

## 3. Optional Deliverables (Require Explicit Approval)

- Functional system verification of rectangular `3x2` `mesh_ni_top` (currently lint/synthesis only).
- Extended Tier 4 research sweeps (40–80 additional configurations beyond the standard matrix).
- Raw-mesh vs integrated NI causal-attribution diagnostic sweep (recommended in M7 if NI ceiling masks mesh saturation).
- Backporting the focused `IA-RTL-01` fix into a separate `v0.3.1` maintenance release (not authorized).

---

## 4. Explicit Scope Exclusions

Deferred out of `v0.4.0` unless separately approved by the project owner:
- Ping-pong / double-buffered TX packet buffering (`v0.5.0` candidate).
- Multiple queued TX packets or cut-through TX of incomplete packets.
- `FLIT_SINGLE` bypass path (`v0.5.0` candidate).
- Router pipeline redesign, virtual channels, QoS, or adaptive routing.
- New topology families or wider coordinate/packet-format fields.
- AXI / AXI-Stream wrapper integration (`v0.6.0` candidate).
- Mandatory FPGA mapping, timing closure (`Fmax`), ASIC implementation, or power characterization.
- Mandatory numerical throughput improvement percentage.

---

## 5. Supported Configurations

| Configuration | Functional Verification | Lint | Synthesis | Status in v0.4.0 |
| :--- | :---: | :---: | :---: | :--- |
| `2x2` `mesh_ni_top` | Yes | Yes | Yes | Mandatory baseline & benchmark |
| `4x4` `mesh_ni_top` | Yes | Yes | Yes | Mandatory baseline & benchmark |
| `3x2` `mesh_ni_top` | Optional | Yes | Yes | Structural/lint/synth mandatory |
| `1x1` `mesh_ni_top` | Excluded | Excluded | Excluded | Rejected (`MESH_WIDTH/HEIGHT >= 2`) |
| `X_WIDTH, Y_WIDTH` | `2`-bit canonical | Enforced | Enforced | Guarded in V04-M2 (`<= 4x4`) |

---

## 6. Decisions Requiring Review & Owner Approval

1. Adoption of **Alternative A** (retained unlocked grant) for `IA-RTL-01` in both router modes.
2. Legal formal environment assumptions and bounded vs inductive proof targets (and whether additional formal tools such as `sby` are approved).
3. Exact `X_WIDTH`/`Y_WIDTH` guard scope across `flexnoc_pkg`/`mesh_ni_top`/`ingress_port_controller`/`flexnoc_ni` vs legacy `mesh_top`.
4. `F-C4-01` malformed `FLIT_HEAD` (`wire_len == 0`) rejection contract.
5. `v0.3.1` maintenance-release decision (recommend deferring decision until V04-M2 fix is implemented and verified).
6. Finalized M6-calibrated benchmark workload matrix and simulation budget.
7. Artifact promotion and hash-representation convention (checked-out bytes vs Git blob bytes).

---

## 7. Related Documents

- [FLEXNOC_V0.4.0_PROTOCOL_RECONCILIATION.md](FLEXNOC_V0.4.0_PROTOCOL_RECONCILIATION.md)
- [measurement-specification.md](../performance/v0.4.0/measurement-specification.md)
- [FLEXNOC_V0.4.0_TRACEABILITY.md](FLEXNOC_V0.4.0_TRACEABILITY.md)
- [FLEXNOC_V0.4.0_IMPLEMENTATION_ROADMAP.md](FLEXNOC_V0.4.0_IMPLEMENTATION_ROADMAP.md)
- [FLEXNOC_V0.4.0_M0_READINESS_REPORT.md](FLEXNOC_V0.4.0_M0_READINESS_REPORT.md)
