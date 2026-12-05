# FlexNoC v0.3.0 — C5 Implementation Traceability Matrix

**Document ID:** `FLEXNOC-V0.3.0-C5-TRACE`
**Branch:** `planning/v0.3.0-implementation-readiness`
**Baseline HEAD:** `c315ae5590b59837c67c6ff7785f1431d51b9f11`

---

| Architecture Requirement | Authoritative Source | C5 RTL / Signal | C5 Verification Scenario | Acceptance Criterion |
|---|---|---|---|---|
| Unmodified M4 `mesh_top` instantiation | `M5_IMPLEMENTATION_PLAN.md` §3.6 | `mesh_ni_top.u_mesh` (`.MULTI_FLIT_ENABLE(1'b1)`) | `tb_system_2x2_v03`, `tb_system_4x4_v03`, `run_regression.py all` | `mesh_top.sv` diff empty; 8/8 baseline green |
| $M \times N$ NI grid & `NODE_ID = y*W + x` | `M5_IMPLEMENTATION_PLAN.md` §3.6 | `gen_row`/`gen_col` `u_ni`, `NI_NODE_X=x`, `NI_NODE_Y=y` | `SYS-2X2-ALLPAIRS`, `SYS-4X4-ALLPAIRS` | 12 pairs (2×2) and 240 pairs (4×4) bit-exact |
| Router `PORT_LOCAL` bidirectional wiring | `M5_INTERFACE_CONTRACTS.md` §2.5–2.6 | `in_local_*[NODE_ID]`, `out_local_*[NODE_ID]` | `SYS-2X2-SINGLE`, `SYS-2X2-MULTI` | 0 port swaps; XY routing lands at exact `(dx, dy)` |
| Tri-tier readiness (`mesh_ready`, `system_init_done`, `system_quiescent`) | `M5_NI_ARCHITECTURE.md` §5.2 | `system_init_done` FF, `system_quiescent` comb | `SYS-2X2-RESET`, `SYS-2X2-CONC` | `system_init_done` latches cycle 2 and stays `1` under traffic; `system_quiescent=0` during flight |
| Concurrent multi-node injection | `M5_NI_ARCHITECTURE.md` §5.1–5.2 | Per-NI `tx_req_ready[n]` independent of `system_quiescent` | `SYS-2X2-CONC`, `SYS-4X4-HOTSPOT` | All 4 / 16 NIs assert `tx_req_ready=1` simultaneously; 0 false serialization |
| Per-node error & diagnostic visibility | `M5_INTERFACE_CONTRACTS.md` §2.7 | `tx_error[n]`, `rx_error[n]`, `ni_status_framing_err`, `status_err`, `status_framing_err`, `status_hang_alert` | `SYS-2X2-ERR` | Errors remain per-node attributable; never collapsed |
| Local `tx_done` vs end-to-end delivery | `M5_INTERFACE_CONTRACTS.md` §2.3 | `tx_done[n]` on `in_local` TAIL/SINGLE fire | `SYS-2X2-TXDONE` | `tx_done` fires at local ingress before remote `rx_last` |
| End-to-end cut-through latency | `M5_IMPLEMENTATION_PLAN.md` §5.3 | `flexnoc_ni` + `mesh_top` | `SYS-4X4-LATENCY` | Measured `Latency_total(H, L) = H + 2L + 3` for uncontended traffic |
| Structural synthesis & non-PPA accounting | `INDEPENDENT_M5_REVIEW_3.md` F-R3-03 | `mesh_ni_top` (2×2 & 4×4) | Yosys `check -assert; stat` | 0 latches, 0 problems; generic cell & FF counts recorded |
