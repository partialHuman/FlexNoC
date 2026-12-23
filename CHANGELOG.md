# Changelog

All notable changes to FlexNoC are documented in this file.

## [Unreleased] — v0.3.0 candidate

> **Status:** Local M5 implementation and validation complete; **hosted GitHub Actions Ubuntu CI pending** prior to release tagging/publication.

### Added
- **Multi-Flit Framing (`rtl/common/flexnoc_pkg.sv`):** Canonical 32-bit `FLIT_HEAD` (`2'b00`), `FLIT_BODY` (`2'b01`), `FLIT_TAIL` (`2'b10`), and `FLIT_SINGLE` (`2'b11`) encodings supporting `1`–`16` flit packets (`4`-bit wire length `L-1`, `5`-bit decoded length).
- **Packet-Aware Router Control (`rtl/router/ingress_port_controller.sv`, `rtl/arbitration/output_reservation_controller.sv`, `rtl/router/flexnoc_router.sv`):** Multi-flit wormhole output reservation, packet-boundary tracking, framing anomaly detection, and `MULTI_FLIT_ENABLE` parameterization on `mesh_top.sv`.
- **Network Interface (`rtl/ni/tx_pkt_buffer.sv`, `rtl/ni/tx_skid_buffer.sv`, `rtl/ni/flexnoc_ni.sv`):**
  - Store-and-forward TX admission (`TX_COLLECT` -> `TX_INJECT`) with 16-entry flushable packet buffer and endpoint watchdog abort (`TX_ABORT`, 0 flits injected).
  - Registered 2-entry `tx_skid_buffer` eliminating combinational `in_local_ready` paths.
  - Independent cut-through RX streaming via depth-4 FWFT `input_fifo` with framing anomaly reporting.
- **System NI+Mesh Wrapper (`rtl/network/mesh_ni_top.sv`):** Row-major endpoint integration (`NODE_ID = y * MESH_WIDTH + x`), `.MULTI_FLIT_ENABLE(1'b1)`, `mesh_ready`, latched `system_init_done`, and diagnostic-only `system_quiescent`.
- **M5 Verification Suites:** Six new self-checking testbenches (`tb_tx_pkt_buffer`, `tb_tx_skid_buffer`, `tb_flexnoc_ni_tx`, `tb_flexnoc_ni_rx`, `tb_system_2x2_v03`, `tb_system_4x4_v03`) totaling **78,342** passing check evaluations (including 3 deterministic C5-C seeds: `c5c42026`, `11223344`, `deadbeef`).
- **Python Automation Tests:** Added `tests/test_run_regression_and_lint.py` (`17` tests) and `tests/test_run_synthesis.py` (`15` tests), bringing total Python unit tests to **66**.

### Changed
- **Regression Runner (`scripts/run_regression.py`):** Expanded from 8 legacy suites to **14 logical suites** (**16 simulation executions** with 3-seed C5-C orchestration), explicit invalid-target nonzero exit, and `os.pathsep` environment handling.
- **Lint Runner (`scripts/run_lint.py`):** Expanded to **5 Verilator configurations** (`mesh_top`, `flexnoc_ni`, `mesh_ni_top_2x2`, `mesh_ni_top_4x4`, `mesh_ni_top_3x2`) with `-Irtl/common` and timeout handling.
- **Synthesis Runner (`scripts/run_synthesis.py`):** Expanded to **11 targets** using deferred SystemVerilog elaboration (`read_verilog -sv -defer -Irtl/common`), `stat -json`, and width-aware hierarchical `write_json` register-bit accounting (`results/synthesis/`).
- **Makefile & CI (`Makefile`, `.github/workflows/ci.yml`, `.gitignore`):** Added `make test-python`, `make validate`, CI Python unittest step, `timeout-minutes: 15`, and `results/synthesis/` ignore isolation.

### Fixed
- **`F-C5B-01`:** Replaced `$finish(1)` with `$fatal(1, ...)` on terminal failure paths in `tb/mesh/tb_system_2x2_v03.sv` so `vvp` and `run_regression.py` propagate nonzero exit status.
- **`F-C5D-02` & `F-R3-03`:** Resolved synthesis regex deficiencies and delivered width-aware generic register-bit measurements (`flexnoc_ni`: `784` bits; `2x2`: `6,837` bits; `4x4`: `27,345` bits).
- **`F-P5BR-01`, `F-P5BR-02`, `F-P5CR-01`, `F-P5CR-02`:** Resolved Windows PATH separator issues, added explicit lint timeout test coverage, and isolated generated synthesis artifacts from tracked historical `results/synthesis_summary.json`.

### Known Limitations
- Canonical 2-bit coordinates limit grids to $\le 4\times 4$; `mesh_ni_top` enforces $\ge 2\times 2$; `3x2` is structurally/lint/synthesis verified only; hosted GitHub Actions Ubuntu CI remains pending prior to `v0.3.0` publication.
- Six non-blocking unit/testbench findings (`F-C1-01`, `F-C3-01`, `F-C4-01`, `F-C4-02`, `F-C5B-02`, `F-C5B-03`) and mitigated legacy `$finish(1)` behavior (`F-P5B-01`) remain documented.

---

## [0.2.0] — 2026-11-21

- Icarus Verilog CI portability hotfix (`tb/mesh/tb_mesh_4x4.sv`, PR #1).
- Exhaustive 4×4 all-pairs and 16-node concurrent injection expansion (`2,297` assertions; `3,472` total across `8/8` suites).
- Router mid-flight reset, backpressure stress, and 5-way contention testing.
- Fault-injecting scoreboard (`tb/unit/tb_scoreboard_fault_injection.sv`).
- Benchmark runner hardening and 34 Python unit tests (`tests/test_run_experiments.py`).

## [0.1.0] — 2026-11-21

- Initial baseline 2D mesh NoC IP (`input_fifo`, `route_compute`, `round_robin_arbiter`, `crossbar_switch`, `flexnoc_router`, `mesh_top`), single-flit 8-suite regression, and 24-point 4×4 benchmark sweep.
