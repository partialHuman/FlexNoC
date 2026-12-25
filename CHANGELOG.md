# Changelog

All notable changes to FlexNoC are documented in this file.

## [Unreleased] — v0.3.0

> **Status:** Local and hosted engineering acceptance complete ([RC3 CI run `51799164482`](https://github.com/partialHuman/FlexNoC/actions/runs/51799164482) on `6d85adcb82a8c7679720ce2c513f198aa3d3c7fc`). Pending final documentation review and separately authorized stable `v0.3.0` publication. Latest published stable release remains **`v0.2.0`**.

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
- **Python Cross-Platform Test Portability (`tests/test_run_regression_and_lint.py`, `tests/test_run_synthesis.py`):** Patched `os.pathsep` consistently alongside `os.name` in simulated Windows PATH tests so unit tests pass on both Windows and Linux (`66/66` on hosted Ubuntu).
- **Icarus Verilog 12.0 ORC Compatibility (`rtl/arbitration/output_reservation_controller.sv`):** Replaced dynamically indexed reads from unpacked `flit_type_arr` with explicit `flexnoc_pkg::flit_type_e'(in_flit_type[(i * 2) +: 2])` selection (`179` proven formal equivalence obligations across 3 parameterizations; `0` unproven).
- **Portable Allocator Control Flow (`tb/mesh/tb_system_4x4_v03.sv`):** Replaced `return;` inside task `alloc_pid` with a structured `(k < 256) && !ok` loop guard (`266/266` differential checks; compiles and passes all 3 seeds on native Icarus Verilog `12.0`).
- **`F-C5B-01`:** Replaced `$finish(1)` with `$fatal(1, ...)` on terminal failure paths in `tb/mesh/tb_system_2x2_v03.sv` so `vvp` and `run_regression.py` propagate nonzero exit status.
- **`F-C5D-02` & `F-R3-03`:** Resolved synthesis regex deficiencies and delivered width-aware generic register-bit measurements (`flexnoc_ni`: `784` bits; `2x2`: `6,837` bits; `4x4`: `27,345` bits).
- **`F-P5BR-01`, `F-P5BR-02`, `F-P5CR-01`, `F-P5CR-02`:** Resolved Windows PATH separator issues, added explicit lint timeout test coverage, and isolated generated synthesis artifacts from tracked historical `results/synthesis_summary.json`.

### Verification
- **Local (`make validate`, Windows):** `66/66` Python tests, `5/5` Verilator lint configs (`0` warn/err), `14/14` HDL suites (`16/16` executions, **78,342** M5 passing check evaluations), and `11/11` Yosys `0.70+219` synthesis targets (`0` mem, `0` latches).
- **Hosted (`ubuntu-26.04`, [Run `51799164482`](https://github.com/partialHuman/FlexNoC/actions/runs/51799164482)):** `9/9` primary workflow steps passed — `66/66` Python tests, `5/5` lint configs, `14/14` HDL suites (`16/16` executions on native Icarus Verilog `12.0`), `11/11` Yosys `0.52` synthesis targets, and `24/24` legacy benchmark points (`0.00%` loss).

### Compatibility
- Legacy single-flit modules (`mesh_top` default `MULTI_FLIT_ENABLE=1'b0`) and all 8 M1–M4 regression suites remain intact and passing. Compatibility claims apply only to the tested toolchains (Ubuntu `26.04` / Icarus `12.0` / Verilator `5.032` / Yosys `0.52` / Python `3.11.18`, and Windows / Icarus `14.0` devel / Verilator `5.053` / Yosys `0.70+219` / Python `3.14.7`).

### Known Limitations
- Canonical 2-bit coordinates limit grids to $\le 4\times 4$; `mesh_ni_top` enforces $\ge 2\times 2$; `3x2` is structurally/lint/synthesis verified only; exhaustive malformed-packet recovery, physical FPGA/ASIC PPA/timing closure, and multi-flit NI performance characterization are not established.
- Accepted non-blocking unit/testbench items (`F-C1-01`, `F-C3-01`, `F-C4-01`, `F-C4-02`, `F-C5B-02`, `F-C5B-03`), mitigated legacy `$finish(1)` behavior (`F-P5B-01`), and mitigated raw ORC unit exit-zero behavior (`F-R3E-02`) remain documented.

---

## [0.2.0] — 2026-11-21

- Icarus Verilog CI portability hotfix (`tb/mesh/tb_mesh_4x4.sv`, PR #1).
- Exhaustive 4×4 all-pairs and 16-node concurrent injection expansion (`2,297` assertions; `3,472` total across `8/8` suites).
- Router mid-flight reset, backpressure stress, and 5-way contention testing.
- Fault-injecting scoreboard (`tb/unit/tb_scoreboard_fault_injection.sv`).
- Benchmark runner hardening and 34 Python unit tests (`tests/test_run_experiments.py`).

## [0.1.0] — 2026-11-21

- Initial baseline 2D mesh NoC IP (`input_fifo`, `route_compute`, `round_robin_arbiter`, `crossbar_switch`, `flexnoc_router`, `mesh_top`), single-flit 8-suite regression, and 24-point 4×4 benchmark sweep.
