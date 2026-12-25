# FlexNoC v0.3.0 — Multi-Flit Network Interfaces and Integrated Mesh Verification

> [!NOTE]
> **PUBLICATION-READY DRAFT — STABLE RELEASE NOT YET AUTHORIZED**
> FlexNoC `v0.3.0` has completed local and hosted engineering acceptance ([RC3 hosted CI run `51799164482`](https://github.com/partialHuman/FlexNoC/actions/runs/51799164482) on `6d85adcb82a8c7679720ce2c513f198aa3d3c7fc`). Final documentation review, stable tagging (`v0.3.0`), and GitHub Release publication remain pending separate authorization. **`v0.2.0` remains the latest published stable release.**

---

## 1. Release Overview

FlexNoC `v0.3.0` extends the `v0.2.0` single-flit 2D mesh baseline with **multi-flit (`1`–`16` flit) wormhole packet transport**, **packet-aware 5-port routers**, and **endpoint Network Interfaces (`flexnoc_ni` / `mesh_ni_top`)**.

## 2. Major Architecture Improvements

- **Multi-Flit Framing (`rtl/common/flexnoc_pkg.sv`):** Canonical 32-bit `FLIT_HEAD` (`2'b00`), `FLIT_BODY` (`2'b01`), `FLIT_TAIL` (`2'b10`), and `FLIT_SINGLE` (`2'b11`) encodings with `1`–`16` flit lengths (`4`-bit wire `L - 1`) and 22-bit `BODY`/`TAIL` payloads.
- **Packet-Aware Router (`rtl/router/flexnoc_router.sv`):** Added `ingress_port_controller.sv` and `output_reservation_controller.sv` for wormhole output reservation, packet-boundary tracking, framing anomaly detection, and `MULTI_FLIT_ENABLE` parameterization on `mesh_top.sv`.
- **Integrated System Wrapper (`rtl/network/mesh_ni_top.sv`):** Connects `mesh_top` (`.MULTI_FLIT_ENABLE(1'b1)`) to `MESH_WIDTH * MESH_HEIGHT` `flexnoc_ni` endpoints (`NODE_ID = y * MESH_WIDTH + x`) with `mesh_ready`, latched `system_init_done`, diagnostic-only `system_quiescent`, and un-gated `tx_req_ready`.

## 3. Multi-Flit Transport & Network Interface Integration

- **Store-and-Forward TX (`tx_pkt_buffer.sv`, `tx_skid_buffer.sv`):** 16-entry flushable packet buffer collects all $L$ flits before injection into the registered 2-entry skid buffer (zero combinational path from `in_local_ready`). Stalled endpoint collections abort locally (`TX_ABORT`, `tx_error = 1`, `0` mesh flits injected).
- **Cut-Through RX (`flexnoc_ni.sv`):** Independent depth-4 FWFT `input_fifo` asserts `rx_rsp_valid` immediately on `FLIT_HEAD` or `FLIT_SINGLE` arrival without waiting for `FLIT_TAIL`, with framing anomaly reporting (`rx_error`, `status_framing_err`).
- **Interface Semantics:** `tx_done` indicates local `in_local` handoff (not remote destination receipt). `mesh_ready` indicates mesh quiescence under the M4 contract; `system_init_done` and `system_quiescent` are separate indications.

## 4. Supported Configurations

| Configuration | Functional System Verification | Lint | Synthesis |
|---|---|---|---|
| **2×2 (`mesh_ni_top`)** | Yes (`tb_system_2x2_v03`, `3,811` checks) | Yes | Yes |
| **3×2 (`mesh_ni_top`)** | Not established | Yes | Yes |
| **4×4 (`mesh_ni_top`)** | Yes (`tb_system_4x4_v03`, `40,340` checks, 3 seeds) | Yes | Yes |

- **Bounds:** `MESH_WIDTH >= 2 && MESH_HEIGHT >= 2` (1×1 excluded) and canonical 2-bit wire coordinates ($\le 4\times 4$).

## 5. Verification and Regression Evidence

- **Local Validation (`make validate`, exit `0`):**
  - **HDL Regression:** `14/14` logical suites (`8` legacy M1–M4 + `6` M5), `16/16` simulation executions (`c5c42026`, `11223344`, `deadbeef` for C5-C), **78,342** M5 passing check evaluations (`14,633` C1 + `13,379` C2 + `2,579` C3 + `3,600` C4 + `3,811` C5-B + `40,340` C5-C).
  - **C5-C Aggregate:** `2,493` delivered packets (`1,536` randomized), `14,852` delivered flits.
  - **Verilator Lint:** `5/5` configurations (`0` warnings, `0` errors).
  - **Python Automation Tests:** `66/66` passed (`34` benchmark + `17` regression/lint + `15` synthesis).
  - **Remediation Proofs (Separate from M5 Check Total):** `179` proven Yosys formal equivalence obligations across 3 `output_reservation_controller` parameterizations (`0` unproven) and `266` differential `alloc_pid` checks (`0` failures), plus adversarial negative controls.
- **Hosted CI Validation ([Run `51799164482`](https://github.com/partialHuman/FlexNoC/actions/runs/51799164482) on `release/v0.3.0-rc3`):**
  - **9/9** primary workflow steps passed on `6d85adcb82a8c7679720ce2c513f198aa3d3c7fc`: `66/66` Python tests, `5/5` lint configs, `14/14` HDL suites (`16/16` executions on native Icarus Verilog `12.0`), `11/11` Yosys `0.52` synthesis targets, and `24/24` legacy benchmark points (`0.00%` loss). Passing-run per-suite stdout is suppressed by `run_regression.py`.

## 6. Cross-Platform Compatibility

Tested toolchains:
- **Hosted Linux (`ubuntu-26.04`):** Python `3.11.18`, Icarus Verilog `12.0` (stable), Verilator `5.032`, Yosys `0.52`, GNU Make `4.4.1`.
- **Local Windows:** Python `3.14.7`, Icarus Verilog `14.0` (devel), Verilator `5.053`, Yosys `0.70+219`, GNU Make `4.4.1`.

Compatibility fixes included in `v0.3.0`: consistent `os.pathsep` mocking in Python platform tests, explicit enum casts in `output_reservation_controller.sv` for Icarus Verilog `12.0`, and structured loop-termination control flow replacing `return;` in task `alloc_pid` (`tb_system_4x4_v03.sv`).

## 7. Synthesis Resource Measurements (`proc; opt; check -assert`)

| Configuration | Local Cells (`Yosys 0.70+219`) | Hosted Cells (`Yosys 0.52`) | Sequential Instances | Register Bits |
|---|---:|---:|---:|---:|
| Standalone NI (`flexnoc_ni`) | 379 | 376 | 44 | 784 |
| Integrated 2×2 (`mesh_ni_top`) | 7,369 | 7,337 | 557 | 6,837 |
| Integrated 3×2 (`mesh_ni_top`) | 11,051 | 11,003 | 835 | 10,255 |
| Integrated 4×4 (`mesh_ni_top`) | 29,461 | 29,333 | 2,225 | 27,345 |

Local `Yosys 0.70+219` measurements serve as the primary resource reference; hosted `Yosys 0.52` measurements are from Run `51799164482`. Sequential instance counts and register bits agree identically across all 11 targets (`0` abstract memories, `0` latches). The integrated generic cell deltas (`-32`, `-48`, `-128`) are consistent with `-8` cells per tile across the measured configurations. These are unmapped generic RTLIL measurements, not FPGA LUT utilization, ASIC area, power, or timing closure.

## 8. Benchmark Regression Evidence

Hosted RC3 executed `scripts/run_experiments.py` across **3 legacy single-flit workloads** (`Uniform Random`, `Hotspot Contention`, `Neighbor Traffic`) × **8 injection rates** (`5%`–`50%`): **`24/24` points passed** with **`0.00%` packet loss**. This is legacy single-flit regression evidence, not new multi-flit NI performance characterization.

## 9. Known Limitations

- Canonical 2-bit coordinates ($\le 4\times 4$), `>= 2x2`, packet lengths `1`–`16`, and `3x2` structural-only verification.
- Exhaustive malformed-packet recovery, physical implementation/timing/power closure, and multi-flit NI performance characterization are deferred.
- Compatibility claims apply only to the tested toolchains above.
- Accepted non-blocking unit/testbench items (`F-C1-01`, `F-C3-01`, `F-C4-01`, `F-C4-02`, `F-C5B-02`, `F-C5B-03`), mitigated legacy `$finish(1)` behavior (`F-P5B-01`), and mitigated raw ORC unit exit-zero behavior (`F-R3E-02`) remain documented.

## 10. Compatibility and Usage Notes

- Legacy single-flit modules (`mesh_top` default `MULTI_FLIT_ENABLE=1'b0`) and all 8 M1–M4 test suites remain compatible and passing.
- `make validate` executes `lint`, `test-python`, `test`, and `synth` with fail-fast propagation. Current synthesis artifacts write to git-ignored `results/synthesis/`, preserving tracked historical `results/synthesis_summary.json` unchanged.

## 11. Engineering Acceptance and Evidence Links

- [FLEXNOC_V0.3.0_R4A_INDEPENDENT_FINAL_ENGINEERING_ACCEPTANCE.md](FLEXNOC_V0.3.0_R4A_INDEPENDENT_FINAL_ENGINEERING_ACCEPTANCE.md)
- [FLEXNOC_V0.3.0_R3F_RC3_HOSTED_CI_VALIDATION_REPORT.md](FLEXNOC_V0.3.0_R3F_RC3_HOSTED_CI_VALIDATION_REPORT.md)
- [FLEXNOC_V0.3.0_INDEPENDENT_R3E_SYSTEMVERILOG_REMEDIATION_REVIEW.md](FLEXNOC_V0.3.0_INDEPENDENT_R3E_SYSTEMVERILOG_REMEDIATION_REVIEW.md)
- [FLEXNOC_V0.3.0_M5_IMPLEMENTATION_REPORT.md](../architecture/FLEXNOC_V0.3.0_M5_IMPLEMENTATION_REPORT.md)
- [FLEXNOC_V0.3.0_INDEPENDENT_M5_COMPLETION_REVIEW.md](../architecture/FLEXNOC_V0.3.0_INDEPENDENT_M5_COMPLETION_REVIEW.md)
- [FLEXNOC_V0.3.0_M5_IMPLEMENTATION_TRACEABILITY.md](../architecture/FLEXNOC_V0.3.0_M5_IMPLEMENTATION_TRACEABILITY.md)
- [FLEXNOC_V0.3.0_M5_INTERFACE_CONTRACTS.md](../architecture/FLEXNOC_V0.3.0_M5_INTERFACE_CONTRACTS.md)
- [FLEXNOC_V0.3.0_PACKET_FORMAT.md](../architecture/FLEXNOC_V0.3.0_PACKET_FORMAT.md)
