# FlexNoC: Configurable Network-on-Chip IP for Multicore SoCs

[![CI (`main`)](https://github.com/partialHuman/FlexNoC/actions/workflows/ci.yml/badge.svg)](https://github.com/partialHuman/FlexNoC/actions)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![SystemVerilog](https://img.shields.io/badge/Language-SystemVerilog-purple.svg)](rtl/)
[![Lint: Verilator Clean](https://img.shields.io/badge/Lint-Verilator%20Clean-brightgreen.svg)](scripts/run_lint.py)
[![Regression](https://img.shields.io/badge/Regression-100%25%20Passing-success.svg)](scripts/run_regression.py)

> [!NOTE]
> **FlexNoC `v0.3.0`:** Introduces multi-flit (`1`–`16` flit) wormhole packet transport, packet-aware 5-port routers, and integrated Network Interfaces (`flexnoc_ni` / `mesh_ni_top`) on top of the `v0.2.0` single-flit baseline. Its engineering baseline has completed local and hosted verification ([RC3 CI run `51799164482`](https://github.com/partialHuman/FlexNoC/actions/runs/51799164482) on `6d85adcb82a8c7679720ce2c513f198aa3d3c7fc`).

**FlexNoC** is a standalone, parameterizable, packet-switched Network-on-Chip (NoC) hardware IP core implemented in synthesizable SystemVerilog. Designed for on-chip communication across multicore processors, distributed accelerators, and memory tiles, FlexNoC combines deterministic X-first XY dimension-order routing, starvation-free round-robin arbitration with per-packet output reservation, and credit-less ready/valid flow control.

---

## 1. Project Highlights & v0.3.0 Architecture

- **Multi-Flit Packet Framing (1–16 Flits):** Canonical 32-bit `FLIT_HEAD`, `FLIT_BODY`, `FLIT_TAIL`, and `FLIT_SINGLE` encoding with 22-bit BODY/TAIL payloads and 14-bit `FLIT_SINGLE` payloads.
- **Packet-Aware 5-Port Router (`flexnoc_router`):** Synchronous FWFT ingress queues (`input_fifo`), ingress packet controller (`ingress_port_controller`), combinational X-first XY routing (`route_compute`), per-output round-robin arbitration (`round_robin_arbiter`), output reservation controller (`output_reservation_controller`), and non-blocking $5\times 5$ crossbar (`crossbar_switch`).
- **Endpoint Network Interface (`flexnoc_ni`):**
  - **Store-and-Forward TX Path:** Collects all $L \in [1, 16]$ flits into a flushable 16-entry packet buffer (`tx_pkt_buffer`) before injection, uses a registered 2-entry `tx_skid_buffer` (zero combinational path from `in_local_ready`), and aborts stalled endpoint collections locally (`TX_ABORT`, `tx_error=1`, 0 mesh flits injected).
  - **Cut-Through RX Path:** Depth-4 FWFT `input_fifo` operates independently of TX, asserting `rx_rsp_valid` immediately upon `FLIT_HEAD` or `FLIT_SINGLE` arrival without waiting for `FLIT_TAIL`, with framing anomaly detection (`rx_error`, `status_framing_err`).
- **System-Level Wrapper (`mesh_ni_top`):** Integrates `mesh_top` (`.MULTI_FLIT_ENABLE(1'b1)`) with `MESH_WIDTH * MESH_HEIGHT` `flexnoc_ni` instances (`NODE_ID = y * MESH_WIDTH + x`), providing `mesh_ready`, latched `system_init_done`, diagnostic-only `system_quiescent`, and un-gated per-node `tx_req_ready`.

```mermaid
flowchart LR
    EP_TX["Endpoint TX"] -->|"tx_req / tx_data"| NI_TX["flexnoc_ni TX\n(tx_pkt_buffer[16] + tx_skid_buffer[2])"]
    NI_TX -->|"in_local (registered)"| RTR_SRC["Source Router\n(PORT_LOCAL -> IPC -> XY + ORC -> XBar)"]
    RTR_SRC -->|"X-first XY Mesh"| RTR_DST["Destination Router\n(PORT_LOCAL)"]
    RTR_DST -->|"out_local"| NI_RX["flexnoc_ni RX\n(Cut-Through input_fifo[4])"]
    NI_RX -->|"rx_rsp / rx_data"| EP_RX["Endpoint RX"]
```

---

## 2. Protocol, Packet Format, & Compatibility

### Canonical 32-Bit Wire Format ([FLEXNOC_V0.3.0_PACKET_FORMAT.md](docs/architecture/FLEXNOC_V0.3.0_PACKET_FORMAT.md))
- **`[31:30]` `flit_type`:** `2'b00` (`FLIT_HEAD`), `2'b01` (`FLIT_BODY`), `2'b10` (`FLIT_TAIL`), `2'b11` (`FLIT_SINGLE`).
- **`FLIT_HEAD` (`2'b00`):** `[29:28]` `dest_x`, `[27:26]` `dest_y`, `[25:24]` `src_x`, `[23:22]` `src_y`, `[21:14]` `pkt_id[7:0]`, `[13:10]` `pkt_len[3:0]` (4-bit wire encoding `L - 1`, decoded to 5-bit `1..16`), `[9:0]` `head_payload[9:0]` (RX zero-padded to `14` bits).
- **`FLIT_SINGLE` (`2'b11`):** `[29:22]` coords, `[21:14]` `pkt_id[7:0]`, `[13:0]` `payload[13:0]` (14-bit symmetric payload).
- **`FLIT_BODY` (`2'b01`) / `FLIT_TAIL` (`2'b10`):** `[29:22]` `pkt_id[7:0]`, `[21:0]` `payload[21:0]`.

### Interface Semantics & Legacy Compatibility
- Full endpoint signals and reset/readiness contracts are specified in [FLEXNOC_V0.3.0_M5_INTERFACE_CONTRACTS.md](docs/architecture/FLEXNOC_V0.3.0_M5_INTERFACE_CONTRACTS.md).
- **`tx_done` vs. Delivery:** `tx_done` pulses for 1 cycle upon local `in_local` handoff of `FLIT_SINGLE` or real `FLIT_TAIL`; it signals local router injection completion, not remote destination receipt.
- **`mesh_ready` vs. `system_init_done`:** `mesh_ready` preserves M4 router quiescence (`rst_n && (&r_router_ready_all)`), while `system_init_done` latches HIGH on cycle 2 post-reset and persists during active traffic.
- **v0.2.0 Compatibility:** Legacy single-flit modules (`mesh_top` with default `MULTI_FLIT_ENABLE=1'b0`) and all 8 legacy M1–M4 regression suites remain intact and passing. New multi-flit NI integration (`mesh_ni_top`) is additive.

---

## 3. Supported Configurations

| Configuration | Functional Verification | Elaboration & Lint | Synthesis (Generic) | Notes |
|---|---|---|---|---|
| **2×2 (`mesh_ni_top`)** | `tb_system_2x2_v03` (`3,811` checks, fixed seed) | `iverilog` + Verilator (`0` warn) | `7,369` cells / `6,837` bits | All 12 directed pairs + loopback |
| **4×4 (`mesh_ni_top`)** | `tb_system_4x4_v03` (`40,340` checks, 3 seeds) | `iverilog` + Verilator (`0` warn) | `29,461` cells / `27,345` bits | 240 directed pairs, 6-hop XY, 16-src |
| **3×2 (`mesh_ni_top`)** | Not functionally verified | `iverilog` + Verilator (`0` warn) | `11,051` cells / `10,255` bits | Structural/lint/synthesis only |

- **Constraints:** `mesh_ni_top` enforces `MESH_WIDTH >= 2 && MESH_HEIGHT >= 2` (1×1 excluded), and canonical 2-bit wire coordinates limit supported grids to $\le 4\times 4$.

---

## 4. Repository Structure

```text
FlexNoC/
├── Makefile                        # env, lint, test-unit, test-router, test-mesh, test-python, test, synth, validate
├── CHANGELOG.md                    # Release changelog (v0.1.0, v0.2.0, v0.3.0 candidate)
├── README.md                       # Project overview and quick-start guide
├── pyproject.toml                  # Python project metadata
├── rtl/
│   ├── common/flexnoc_pkg.sv       # Canonical 32-bit flit types, encodings, helpers
│   ├── fifo/input_fifo.sv          # Synchronous FWFT queue
│   ├── routing/route_compute.sv    # X-first XY route computation
│   ├── arbitration/                # round_robin_arbiter.sv, output_reservation_controller.sv
│   ├── switch/crossbar_switch.sv   # 5x5 crossbar switch
│   ├── router/                     # flexnoc_router.sv, ingress_port_controller.sv
│   ├── ni/                         # tx_pkt_buffer.sv, tx_skid_buffer.sv, flexnoc_ni.sv
│   └── network/                    # mesh_top.sv, mesh_ni_top.sv
├── tb/                             # M1-M4 + M5 unit (C1-C4) and system (C5-B 2x2, C5-C 4x4) testbenches
├── scripts/                        # check_environment.py, run_regression.py, run_lint.py, run_synthesis.py, run_experiments.py
├── tests/                          # Python unit tests (66 total across 3 test modules)
├── docs/architecture/              # M5 specifications, traceability, implementation reports, independent reviews
├── docs/releases/                  # Release notes and v0.3.0 release preparation artifacts
└── results/
    ├── synthesis_summary.json      # Tracked historical baseline evidence (preserved unchanged)
    └── synthesis/                  # Current generated synthesis artifacts (git-ignored)
```

---

## 5. Quick-Start & Reproducibility Commands

### Prerequisites
- Python 3.9+ (`pyyaml` for CI/config parsing if used)
- Icarus Verilog (`iverilog`, `vvp`)
- Verilator (`verilator_bin` / `verilator`)
- Yosys (`yosys` `0.70+219` tested locally)
- GNU Make (`make`)

### Standard Validation Commands (Run from Repo Root)

```bash
# Full local validation (lint + python tests + 14-suite regression + 11-target synthesis)
make validate

# Individual Makefile targets
make env          # Check EDA toolchain availability
make lint         # Verilator --lint-only -Wall across 5 configurations
make test-python  # Python unittest suite (66 tests)
make test         # Full 14-suite / 16-execution HDL regression
make synth        # Yosys 11-target generic synthesis & register-bit accounting

# Direct Python equivalents
python scripts/run_lint.py
python -m unittest discover -s tests -v
python scripts/run_regression.py all
python scripts/run_synthesis.py
```

- **Exit Codes:** All runners return `0` only when all selected checks/targets succeed and return nonzero (`1`) on any compile, simulation, lint, timeout, or parsing failure.
- **Synthesis Artifact Separation:** Current synthesis metrics are written to `results/synthesis/synthesis_summary.json` (git-ignored), leaving the tracked historical `results/synthesis_summary.json` (`SHA256: 73e7a633c0ba5e05c1934cbee7e4a30f88195117cd014359380f9fe7163c3548`) unmodified.

---

## 6. Verification & Generic Resource Evidence

### Local Validation Baseline (`make validate`, exit `0`)
- **HDL Regression (`run_regression.py all`):** **14/14** logical suites (`8` legacy M1–M4 + `6` M5), **16/16** simulation executions (including C5-C seeds `c5c42026`, `11223344`, `deadbeef`), and **78,342** M5 passing check evaluations (`34,191` C1–C4 unit + `3,811` C5-B 2×2 + `40,340` C5-C 4×4). Check evaluations are dynamically executed simulation checks, not unique assertions or code-coverage percentages.
- **Compatibility Remediation Proofs (Separate from M5 Check Total):** **179** proven Yosys formal equivalence obligations across 3 `output_reservation_controller` parameterizations (`69` + `61` + `49`, `0` unproven) and **266** differential `alloc_pid` checks (`0` failures), plus adversarial negative controls.
- **Verilator Lint (`run_lint.py`):** **5/5** configurations passed (`mesh_top`, `flexnoc_ni`, `mesh_ni_top_2x2`, `mesh_ni_top_4x4`, `mesh_ni_top_3x2`) with zero warnings and zero errors.
- **Python Automation Tests (`unittest`):** **66/66** passed (`34` benchmark + `17` regression/lint + `15` synthesis).
- **Traceability:** Grouped requirement classifications are consolidated in [FLEXNOC_V0.3.0_M5_IMPLEMENTATION_REPORT.md](docs/architecture/FLEXNOC_V0.3.0_M5_IMPLEMENTATION_REPORT.md), while all 34 individual `TC-NI-01`–`TC-NI-34` scenario mappings reside in [FLEXNOC_V0.3.0_M5_IMPLEMENTATION_TRACEABILITY.md](docs/architecture/FLEXNOC_V0.3.0_M5_IMPLEMENTATION_TRACEABILITY.md).

### Hosted CI Validation ([Run `51799164482`](https://github.com/partialHuman/FlexNoC/actions/runs/51799164482) on `release/v0.3.0-rc3`)
- **Tested Candidate:** `6d85adcb82a8c7679720ce2c513f198aa3d3c7fc` (Ubuntu 26.04, Python `3.11.18`, Icarus Verilog `12.0` stable, Verilator `5.032`, Yosys `0.52`, GNU Make `4.4.1`). Final publication-revision CI status is tracked externally on the GitHub Actions workflow page and release notes.
- **Outcomes:** **9/9** primary workflow steps passed — **66/66** Python tests, **5/5** Verilator lint configs (`0` warn/err), **14/14** HDL suites (**16/16** executions on native Icarus `12.0`), **11/11** Yosys `0.52` synthesis targets, and **24/24** legacy benchmark points (`0.00%` loss). Passing-run per-suite stdout is suppressed by `run_regression.py`; exact `78,342` check counts are from the local baseline above.

### Generic Synthesis Summary (`proc; opt; check -assert`)

| Configuration | Local Cells (`Yosys 0.70+219`) | Hosted Cells (`Yosys 0.52`) | Sequential Instances | Register Bits |
|---|---:|---:|---:|---:|
| **Standalone NI (`flexnoc_ni`)** | 379 | 376 | 44 | 784 |
| **Integrated 2×2 (`mesh_ni_top`)** | 7,369 | 7,337 | 557 | 6,837 |
| **Integrated 3×2 (`mesh_ni_top`)** | 11,051 | 11,003 | 835 | 10,255 |
| **Integrated 4×4 (`mesh_ni_top`)** | 29,461 | 29,333 | 2,225 | 27,345 |

> [!NOTE]
> Local `Yosys 0.70+219` measurements serve as the primary resource reference; hosted `Yosys 0.52` measurements are from [Run `51799164482`](https://github.com/partialHuman/FlexNoC/actions/runs/51799164482). Sequential instance counts and register bits agree identically across all 11 targets (`0` abstract memories, `0` latches). The integrated generic cell deltas (`-32`, `-48`, `-128`) are consistent with `-8` cells per tile across the measured configurations. These are unmapped generic RTLIL measurements, not physical FPGA LUT/FF/BRAM utilization, timing closure (`Fmax`), ASIC area, or power.

### Performance & Benchmark Context
- Hosted RC3 executed `scripts/run_experiments.py` (**24/24** legacy single-flit 4×4 benchmark points across `Uniform Random`, `Hotspot Contention`, and `Neighbor Traffic` at `5%`–`50%`, `0.00%` loss), preserving parity with [docs/releases/FLEXNOC_V0.2.0_RELEASE_NOTES.md](docs/releases/FLEXNOC_V0.2.0_RELEASE_NOTES.md). These characterize legacy single-flit `mesh_top`, not multi-flit NI+Mesh performance.
- `v0.3.0` functional cycle traces show uncontended end-to-end delivery of `20` cycles (`0->3`, $H=2$, $L=8$ in 2×2) and `31` cycles (`0->15`, $H=6$, $L=8$ in 4×4). Hardware `Fmax`, sustainable multi-flit throughput, and power remain unmeasured.

---

## 7. Known Limitations & Documentation Links

- **Coordinate & Dimension Bounds:** Canonical 2-bit coordinates limit grids to $\le 4\times 4$; `mesh_ni_top` requires $\ge 2\times 2$; packet lengths are bounded to `1`–`16` flits; `3x2` is structurally/lint/synthesis verified only.
- **Engineering Scope:** Exhaustive malformed-packet recovery, physical implementation/timing/power closure, and multi-flit NI performance characterization are not established. Compatibility claims apply only to the tested toolchains.
- **Acceptance & Validation Reports:** See [FLEXNOC_V0.3.0_R4A_INDEPENDENT_FINAL_ENGINEERING_ACCEPTANCE.md](docs/releases/FLEXNOC_V0.3.0_R4A_INDEPENDENT_FINAL_ENGINEERING_ACCEPTANCE.md), [FLEXNOC_V0.3.0_R3F_RC3_HOSTED_CI_VALIDATION_REPORT.md](docs/releases/FLEXNOC_V0.3.0_R3F_RC3_HOSTED_CI_VALIDATION_REPORT.md), [FLEXNOC_V0.3.0_M5_IMPLEMENTATION_REPORT.md](docs/architecture/FLEXNOC_V0.3.0_M5_IMPLEMENTATION_REPORT.md), and [FLEXNOC_V0.3.0_INDEPENDENT_M5_COMPLETION_REVIEW.md](docs/architecture/FLEXNOC_V0.3.0_INDEPENDENT_M5_COMPLETION_REVIEW.md) for full findings registers and accepted non-blocking limitations.

---

## 8. License

FlexNoC is released under the [MIT License](LICENSE).
