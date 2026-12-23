# FlexNoC v0.3.0 — Multi-Flit Network Interfaces and Integrated Mesh Verification (DRAFT)

> [!WARNING]
> **DRAFT — NOT YET AUTHORIZED FOR PUBLICATION.**  
> Local M5 implementation and `make validate` pass on `planning/v0.3.0-implementation-readiness`, but **hosted GitHub Actions execution on `ubuntu-latest` has not yet run**. Stable tagging (`v0.3.0`) and release publication remain blocked until hosted CI passes and final release-readiness approval is granted.

---

## 1. Release Overview

FlexNoC `v0.3.0` introduces full **multi-flit (`1`–`16` flit) packet transport** and **packet-level endpoint Network Interfaces (`flexnoc_ni` / `mesh_ni_top`)** on top of the `v0.2.0` single-flit baseline.

## 2. Major Architectural Additions (M0–M5)

- **Multi-Flit Protocol (`flexnoc_pkg.sv`):** 32-bit `FLIT_HEAD` (`2'b00`), `FLIT_BODY` (`2'b01`), `FLIT_TAIL` (`2'b10`), and `FLIT_SINGLE` (`2'b11`) framing with `1`–`16` flit lengths (`4`-bit wire `L-1`) and 22-bit BODY/TAIL payloads.
- **Packet-Aware Router (`flexnoc_router.sv`):** Added `ingress_port_controller.sv` and `output_reservation_controller.sv` for wormhole output reservation, packet-boundary tracking, and `MULTI_FLIT_ENABLE` selection on `mesh_top.sv`.
- **Integrated System Wrapper (`mesh_ni_top.sv`):** Connects `mesh_top` (`.MULTI_FLIT_ENABLE(1'b1)`) to `MESH_WIDTH * MESH_HEIGHT` `flexnoc_ni` endpoints (`NODE_ID = y * MESH_WIDTH + x`) with `mesh_ready`, latched `system_init_done`, diagnostic-only `system_quiescent`, and independent `tx_req_ready`.

## 3. Network Interface Functionality (`flexnoc_ni.sv`)

- **Store-and-Forward TX:** 16-entry flushable `tx_pkt_buffer` + registered 2-entry `tx_skid_buffer` (zero combinational `in_local_ready` path) + local `TX_ABORT` watchdog (0 flits injected on endpoint stall).
- **Cut-Through RX:** Independent depth-4 FWFT `input_fifo` presenting `rx_rsp_valid` immediately on `FLIT_HEAD`/`FLIT_SINGLE` with framing anomaly detection (`rx_error`, `status_framing_err`).

## 4. Supported Configurations

- **2×2 (`mesh_ni_top`):** Functionally verified (`tb_system_2x2_v03`), Verilator clean, Yosys synthesized.
- **4×4 (`mesh_ni_top`):** Functionally verified across 3 deterministic seeds (`tb_system_4x4_v03`), Verilator clean, Yosys synthesized.
- **3×2 (`mesh_ni_top`):** Structural elaboration, Verilator lint, and Yosys synthesis only (no functional system TB).
- **Bounds:** `MESH_WIDTH >= 2 && MESH_HEIGHT >= 2` and canonical 2-bit coordinates ($\le 4\times 4$).

## 5. Verification Results (Local `make validate`)

- **HDL Regression:** `14/14` logical suites (`8` legacy M1–M4 + `6` M5), `16/16` simulation executions (`c5c42026`, `11223344`, `deadbeef` for C5-C), **78,342** M5 passing check evaluations.
- **Verilator Lint:** `5/5` configurations (`0` warnings, `0` errors).
- **Python Tests:** `66/66` passed (`34` benchmark + `17` regression/lint + `15` synthesis).
- **Yosys Synthesis:** `11/11` targets passed `hierarchy -check` and `check -assert`.

## 6. Generic Resource Evidence (`Yosys 0.70+219`, `proc; opt; check -assert`)

| Configuration | Generic Cells | Sequential Instances | Register Bits |
|---|---:|---:|---:|
| Standalone NI (`flexnoc_ni`) | 379 | 44 | 784 |
| Integrated 2×2 (`mesh_ni_top`) | 7,389 | 557 | 6,837 |
| Integrated 3×2 (`mesh_ni_top`) | 11,081 | 835 | 10,255 |
| Integrated 4×4 (`mesh_ni_top`) | 29,541 | 2,225 | 27,345 |

*(Unmapped generic RTLIL only; `0` latches and `0` abstract memories at this stage; flattened `flatten; opt` counts are `5,541` [2×2] and `24,753` [4×4] register bits.)*

## 7. Developer Workflow Improvements

- `make validate` executes `lint`, `test-python`, `test`, and `synth` sequentially with fail-fast propagation.
- Current synthesis artifacts write to git-ignored `results/synthesis/synthesis_summary.json`, preserving historical `results/synthesis_summary.json` unchanged.

## 8. Compatibility & Migration Notes

- Legacy single-flit modules (`mesh_top` default `MULTI_FLIT_ENABLE=1'b0`) and all 8 M1–M4 test suites remain compatible and passing.
- `tx_done` indicates local `in_local` router handoff, not remote destination delivery.

## 9. Known Limitations

- Canonical 2-bit coordinates ($\le 4\times 4$), `>= 2x2`, `1`–`16` flit length limits, `3x2` structural-only coverage, non-blocking unit/TB items (`F-C1-01`, `F-C3-01`, `F-C4-01`, `F-C4-02`, `F-C5B-02`, `F-C5B-03`), mitigated legacy `$finish(1)` behavior (`F-P5B-01`), generic synthesis only (no FPGA/ASIC PPA), and **pending hosted Ubuntu CI validation**.

## 10. Documentation Links

- [FLEXNOC_V0.3.0_M5_IMPLEMENTATION_REPORT.md](../architecture/FLEXNOC_V0.3.0_M5_IMPLEMENTATION_REPORT.md)
- [FLEXNOC_V0.3.0_INDEPENDENT_M5_COMPLETION_REVIEW.md](../architecture/FLEXNOC_V0.3.0_INDEPENDENT_M5_COMPLETION_REVIEW.md)
- [FLEXNOC_V0.3.0_M5_IMPLEMENTATION_TRACEABILITY.md](../architecture/FLEXNOC_V0.3.0_M5_IMPLEMENTATION_TRACEABILITY.md)
- [FLEXNOC_V0.3.0_M5_INTERFACE_CONTRACTS.md](../architecture/FLEXNOC_V0.3.0_M5_INTERFACE_CONTRACTS.md)
- [FLEXNOC_V0.3.0_PACKET_FORMAT.md](../architecture/FLEXNOC_V0.3.0_PACKET_FORMAT.md)
