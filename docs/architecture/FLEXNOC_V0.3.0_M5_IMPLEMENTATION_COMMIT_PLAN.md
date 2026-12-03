# FlexNoC v0.3.0 — M5 Implementation Commit Plan
## Staged Atomic Commits, Verification Gates & Rollback Strategy

- **Document Version:** 1.0.0
- **Status:** Commit & Gate Plan (Pre-RTL)
- **Date:** 2026-12-03
- **Approved Architecture Baseline:** `025605f06a47b22d5a2a56f31c1e82a4c772bea8`

---

### 1. Atomic Commit Policy

All M5 implementation commits must follow strict atomicity:
- **Zero modification** to approved M1–M4 RTL (`flexnoc_pkg.sv`, `input_fifo.sv`, `route_compute.sv`, `round_robin_arbiter.sv`, `output_reservation_controller.sv`, `crossbar_switch.sv`, `ingress_port_controller.sv`, `flexnoc_router.sv`, `mesh_top.sv`), scripts, or CI workflows.
- **No `git reset --hard`, `git rebase`, `git commit --amend`, or `git push`.**
- **Mandatory Gate Before Every Commit:** Clean compile under `iverilog -g2012 -Irtl/common`, self-checking simulation `[ALL TESTS PASSED]`, Verilator `--lint-only -Wall -Wno-DECLFILENAME`, and `git diff --check`.

---

### 2. Staged Implementation Commit Sequence

| Seq | Phase Gate | Files Created | Commit Message | Mandatory Pre-Commit Verification |
|:---:|:---:|---|---|---|
| **C1** | **Gate 1: TX Packet Buffer** | `rtl/ni/tx_pkt_buffer.sv`<br>`tb/unit/tb_tx_pkt_buffer.sv` | `feat(ni): implement 16-flit flushable TX packet admission buffer and unit tests` | `iverilog` compile + `vvp` `tb_tx_pkt_buffer` 100% PASS (depth 16, wraparound, synchronous flush, reset); Verilator lint 0 warnings/errors. |
| **C2** | **Gate 2: TX Skid Buffer** | `rtl/ni/tx_skid_buffer.sv`<br>`tb/unit/tb_tx_skid_buffer.sv` | `feat(ni): implement 2-entry registered TX skid buffer and unit tests` | `iverilog` compile + `vvp` `tb_tx_skid_buffer` 100% PASS (simultaneous `2'b11` push/pop at 1 flit/cycle, stall/resume); Verilator lint 0 warnings/errors. |
| **C3** | **Gate 3: NI Core RTL** | `rtl/ni/flexnoc_ni.sv` | `feat(ni): implement flexnoc_ni with TX admission, F-R3-01 priority, and cut-through RX` | Verilator `--lint-only -Wall` clean across `flexnoc_ni` + dependencies; Yosys `proc; opt; memory; opt; check -assert` passes with 0 latches and captures `stat` (F-R3-03). |
| **C4** | **Gate 4: NI Unit & Loopback TB** | `tb/unit/tb_flexnoc_ni.sv`<br>`tb/ni/tb_ni_loopback.sv` | `test(ni): add standalone and dual-NI loopback verification suites` | All unit and loopback `TC-NI` + `TC-NI-31..33` tests pass cleanly (`[ALL TESTS PASSED]`, 0 interleaving, 0 assertions failed). |
| **C5** | **Gate 5: System Wrapper** | `rtl/network/mesh_ni_top.sv` | `feat(mesh): integrate NI array with mesh_top in mesh_ni_top` | Verilator `--lint-only -Wall` clean across full M1–M5 tree; Yosys `check -assert; stat` clean for 2×2 and 4×4 `mesh_ni_top` (F-R3-03). |
| **C6** | **Gate 6: 2×2 System Verification** | `tb/mesh/tb_system_2x2_v03.sv` | `test(mesh): implement 2x2 NI-mesh system verification suite` | `vvp` `tb_system_2x2_v03` 100% PASS (`system_init_done` stability, `system_quiescent`, concurrent injection, all 12 pairs). |
| **C7** | **Gate 7: 4×4 System & Full Regression** | `tb/mesh/tb_system_4x4_v03.sv` | `test(mesh): implement 4x4 NI-mesh system verification suite` | `tb_system_4x4_v03` 240-pair + hotspot + backpressure 100% PASS; baseline `scripts/run_regression.py all` (8/8) + all M1–M4 tests pass; latency `H + 2L + 3` verified. |
| **C8** | **Gate 8: M5 Completion Report** | `docs/architecture/FLEXNOC_V0.3.0_M5_IMPLEMENTATION_REPORT.md` | `docs(arch): record M5 implementation verification and synthesis summary` | Re-verify clean working tree, tag immutability (`v0.1.0`, `v0.2.0`), and whole-tree `git diff --check`. |

---

### 3. Phase Exit Gates & Rollback Strategy

#### 3.1 Mandatory Phase Gates
- **Gate G1–G2 (Buffer Primitives):** Must achieve 0 lint warnings and 100% boundary/overflow/underflow/flush pass before starting `flexnoc_ni.sv`.
- **Gate G3–G4 (`flexnoc_ni` Core):** Must prove F-R3-01 (`tx_data_fire > watchdog_hit`), `TX_ABORT` zero-flit injection, `FLIT_SINGLE` 14-bit preservation, and `RX` 16-flit cut-through with 4-flit `input_fifo` before instantiating `mesh_ni_top`.
- **Gate G5–G7 (System Integration):** Must verify 2×2 and 4×4 end-to-end integrity, zero regression on `scripts/run_regression.py all` (8/8) and M3/M4 suites (`tb_router_v03`, `tb_mesh_2x2_v03`, `tb_mesh_4x4_v03`), and record measured Yosys `stat` resource counts against the `794` / `282` FF analytical baselines.

#### 3.2 Rollback / Recovery Strategy
If a defect is found at any gate:
1. Never amend published history; add a targeted corrective fix commit referencing the failing test case.
2. Because `rtl/ni/*` and `rtl/network/mesh_ni_top.sv` are cleanly isolated from frozen M1–M4 files, M4 remains 100% operational throughout M5 development.
