# FlexNoC v0.3.0 — M5 Phase 5C Synthesis Integration and Resource Accounting Report

## 1. Executive Summary

M5 Phase 5C integrates all required M5 component and integrated-system synthesis targets into `scripts/run_synthesis.py`, implements deferred SystemVerilog elaboration (`read_verilog -sv -defer -Irtl/common`), replaces fragile regex log parsing with structured Yosys `stat -json` and width-aware hierarchical `write_json` register-bit accounting (`F-C5D-02` **RESOLVED**), and produces complete measured generic synthesis evidence for `flexnoc_ni`, `tx_pkt_buffer`, `tx_skid_buffer`, and `mesh_ni_top` at 2×2, 4×4, and 3×2 (`F-R3-03` **RESOLVED**).

All 11 synthesis targets (5 legacy + 6 M5) pass `hierarchy -check` and `check -assert` with 0 latches and 0 unresolved modules (`11/11 Targets Passed`, exit code `0`). All 61 Python unit tests (`49` existing + `12` new synthesis tests), all 14 regression suites (`16/16` simulation executions), and all 5 Verilator lint configurations pass with zero regressions.

**Status:** `M5 PHASE 5C COMPLETE — INDEPENDENT REVIEW PENDING`

---

## 2. Scope and Authorization

- **Modified (Authorized):** `scripts/run_synthesis.py`
- **Added (Authorized):** `tests/test_run_synthesis.py`, `docs/architecture/FLEXNOC_V0.3.0_M5_PHASE5C_SYNTHESIS_INTEGRATION_REPORT.md`
- **Read-Only / Unmodified:** All production RTL (`rtl/`), all SystemVerilog testbenches (`tb/`), `scripts/run_regression.py`, `scripts/run_lint.py`, `tests/test_run_experiments.py`, `tests/test_run_regression_and_lint.py`, `Makefile`, `.github/workflows/ci.yml`, and all historical documents.

---

## 3. Verified Starting Git Baseline

- **Branch:** `planning/v0.3.0-implementation-readiness`
- **Starting HEAD:** `9d4eaf4a3982f09974039e36a2c71ded51715382` (Phase 5B independent review)
- **Stable Tags (Unchanged):** `v0.1.0` (`8c6493b2c1b379ef39b078794e297e339b1717ea`), `v0.2.0` (`1d0cb0a777d638ac83e03d83a4dd565e3c050831`)

---

## 4. Original Synthesis Infrastructure Audit & 5. `F-C5D-02` Root Cause

Baseline execution of `scripts/run_synthesis.py` (pre-Phase 5C, Yosys `0.70+219`) revealed:
- Only 5 legacy M1–M4 targets existed (`input_fifo`, `round_robin_arbiter`, `flexnoc_router`, `mesh_2x2`, `mesh_4x4`).
- `read_verilog -sv` omitted `-defer` and `-Irtl/common`, causing `mesh_top` default `MULTI_FLIT_ENABLE=1'b0` to prune `output_reservation_controller` before `mesh_ni_top` derived `MULTI_FLIT_ENABLE=1'b1`.
- **Root Cause of `F-C5D-02`:** Regex `re.findall(r"\$dff[a-z]*\s+(\d+)", log) + re.findall(r"\$adffe\s+(\d+)", log)` missed `$adff` and counted multi-bit sequential *cell instances* rather than individual *register bits* (e.g., reporting `13` "Flip-Flops" for `input_fifo` instead of `135` register bits, and `280` for `mesh_2x2` instead of `2,760` register bits).

---

## 6. Deferred Elaboration Flow

Every target now elaborates using:
```text
read_verilog -sv -defer -Irtl/common <sources...>
hierarchy -check -top <top> [-chparam <PARAM> <VAL> ...]
proc
opt
check -assert
tee -q -o results/synth_<name>_stat.json stat -json
write_json results/synth_<name>_netlist.json
```
Deferred reading preserves all parameterized modules until `hierarchy -check -top <top> -chparam ...` resolves `mesh_ni_top` (`MULTI_FLIT_ENABLE=1'b1`) and its `output_reservation_controller` / `ingress_port_controller` submodules.

---

## 7. Legacy Target Preservation & 8. New M5 Synthesis Targets

| Group | Target Name | Top Module | Parameters | Mandatory |
|---|---|---|---|---|
| `legacy` | `input_fifo` | `input_fifo` | — | Yes |
| `legacy` | `round_robin_arbiter` | `round_robin_arbiter` | — | Yes |
| `legacy` | `flexnoc_router` | `flexnoc_router` | — | Yes |
| `legacy` | `mesh_2x2` | `mesh_top` | `-chparam MESH_WIDTH 2 -chparam MESH_HEIGHT 2` | Yes |
| `legacy` | `mesh_4x4` | `mesh_top` | `-chparam MESH_WIDTH 4 -chparam MESH_HEIGHT 4` | Yes |
| `m5` | `tx_pkt_buffer` | `tx_pkt_buffer` | — | Yes |
| `m5` | `tx_skid_buffer` | `tx_skid_buffer` | — | Yes |
| `m5` | `flexnoc_ni` | `flexnoc_ni` | — | Yes |
| `m5` | `mesh_ni_top_2x2` | `mesh_ni_top` | `-chparam MESH_WIDTH 2 -chparam MESH_HEIGHT 2` | Yes |
| `m5` | `mesh_ni_top_4x4` | `mesh_ni_top` | `-chparam MESH_WIDTH 4 -chparam MESH_HEIGHT 4` | Yes |
| `m5` | `mesh_ni_top_3x2` | `mesh_ni_top` | `-chparam MESH_WIDTH 3 -chparam MESH_HEIGHT 2` | Optional (Structural only) |

Note: `mesh_ni_top_3x2` is a structural-only rectangular check and has not undergone full functional system testbench verification.

---

## 9. Source Dependency Integration

- `LEGACY_ROUTER_SOURCES` and `LEGACY_MESH_SOURCES` include all router/mesh RTL (`flexnoc_pkg.sv`, `input_fifo.sv`, `route_compute.sv`, `round_robin_arbiter.sv`, `output_reservation_controller.sv`, `ingress_port_controller.sv`, `crossbar_switch.sv`, `flexnoc_router.sv`, `mesh_top.sv`).
- `M5_NI_SOURCES` includes `flexnoc_pkg.sv`, `input_fifo.sv`, `tx_pkt_buffer.sv`, `tx_skid_buffer.sv`, `flexnoc_ni.sv`.
- `M5_MESH_SOURCES` includes all 13 M1–M5 RTL files (`LEGACY_MESH_SOURCES` + `tx_pkt_buffer.sv`, `tx_skid_buffer.sv`, `flexnoc_ni.sv`, `mesh_ni_top.sv`). No testbench files are included.

---

## 10. Measurement Stage Definitions

All measurements in this report are collected at the exact C5-A structural synthesis stage:
- **Stage:** `proc; opt; check -assert` (generic RTLIL, pre-technology mapping, pre-`memory_map`).
- Because `proc; opt` lowers RTL arrays directly into `$dffe`/`$adffe`/`$adff` registers without `memory_dff` extracting abstract `$mem_v2` primitives, all packet and FIFO storage appears directly in `register_bits`, and `num_memories = 0`.

---

## 11. Structured Statistics, 12. Width-Aware Register Accounting, 13. Hierarchy Multiplicity, & 14. Memory Accounting

- `stat -json` provides `design.num_cells`, `design.num_memories`, `design.num_memory_bits`, `design.num_wires`, `design.num_wire_bits`, and `design.num_cells_by_type`.
- `write_json` provides the full hierarchical module graph. `count_hierarchy_registers` walks recursively from `target["top"]`, summing every instantiated child module occurrence (exact multiplicity), decoding Yosys binary parameter strings (e.g., `"00000000000000000000000000100000"` -> `32` via base-2 `int(..., 2)`), and summing `WIDTH` over `SEQ_CELL_TYPES` (`$dff`, `$dffe`, `$adff`, `$adffe`, `$sdff`, `$sdffe`, `$dffsr`, `$dffsre`, `$aldff`, `$aldffe`).
- `parse_yosys_outputs` cross-checks that hierarchical `sequential_instances` matches `stat -json` sequential cell totals, rejects any latch inference (`latches > 0`), and reports `num_memories`/`num_memory_bits` separately without adding them to `register_bits`.

---

## 15. Historical C5-A Reproduction

| Configuration | C5-A Generic Cells | Measured Cells | C5-A `$adff` / `$adffe` / `$dffe` | Measured `$adff` / `$adffe` / `$dffe` | C5-A SeqInst | Measured SeqInst |
|---|---:|---:|---|---:|---:|---:|
| `mesh_ni_top_2x2` | `7389` | **`7389`** | `32` / `357` / `168` | **`32` / `357` / `168`** | `557` | **`557`** |
| `mesh_ni_top_4x4` | `29541` | **`29541`** | `128` / `1425` / `672` | **`128` / `1425` / `672`** | `2225` | **`2225`** |

100% bit-for-bit reproduction of C5-A generic cell and sequential instance counts.

---

## 16–21. Complete Measured Synthesis Results

| Target | Top | Generic Cells | SeqInst | Register Bits | MemBits | Latches | Check | Time |
|---|---|---:|---:|---:|---:|---:|---|---:|
| `input_fifo` | `input_fifo` | `36` | `7` | `135` | `0` | `0` | `PASSED` | `0.06s` |
| `round_robin_arbiter` | `round_robin_arbiter` | `24` | `1` | `3` | `0` | `0` | `PASSED` | `0.05s` |
| `flexnoc_router` | `flexnoc_router` | `517` | `40` | `690` | `0` | `0` | `PASSED` | `0.16s` |
| `mesh_2x2` | `mesh_top` | `2082` | `160` | `2760` | `0` | `0` | `PASSED` | `0.45s` |
| `mesh_4x4` | `mesh_top` | `8322` | `640` | `11040` | `0` | `0` | `PASSED` | `1.14s` |
| `tx_pkt_buffer` | `tx_pkt_buffer` | `93` | `19` | `525` | `0` | `0` | `PASSED` | `0.07s` |
| `tx_skid_buffer` | `tx_skid_buffer` | `23` | `5` | `68` | `0` | `0` | `PASSED` | `0.05s` |
| `flexnoc_ni` | `flexnoc_ni` | `379` | `44` | `784` | `0` | `0` | `PASSED` | `0.15s` |
| `mesh_ni_top_2x2` | `mesh_ni_top` | `7389` | `557` | `6837` | `0` | `0` | `PASSED` | `0.94s` |
| `mesh_ni_top_4x4` | `mesh_ni_top` | `29541` | `2225` | `27345` | `0` | `0` | `PASSED` | `2.07s` |
| `mesh_ni_top_3x2` | `mesh_ni_top` | `11081` | `835` | `10255` | `0` | `0` | `PASSED` | `0.84s` |

### Sequential Cell-Type Breakdown (M5 Targets)

- **`tx_pkt_buffer` (`525` bits):** `$dffe`: `16` inst (`512` bits) + `$adffe`: `3` inst (`13` bits).
- **`tx_skid_buffer` (`68` bits):** `$dffe`: `2` inst (`64` bits) + `$adffe`: `3` inst (`4` bits).
- **`flexnoc_ni` (`784` bits):** `$dffe`: `22` inst (`704` bits) + `$adffe`: `19` inst (`77` bits) + `$adff`: `3` inst (`3` bits).
- **`mesh_ni_top_2x2` (`6,837` bits):** `$dffe`: `168` inst (`5,376` bits) + `$adffe`: `357` inst (`1,429` bits) + `$adff`: `32` inst (`32` bits).
- **`mesh_ni_top_4x4` (`27,345` bits):** `$dffe`: `672` inst (`21,504` bits) + `$adffe`: `1,425` inst (`5,713` bits) + `$adff`: `128` inst (`128` bits).
- **`mesh_ni_top_3x2` (`10,255` bits):** `$dffe`: `252` inst (`8,064` bits) + `$adffe`: `535` inst (`2,143` bits) + `$adff`: `48` inst (`48` bits).

---

## 22. Generic Resource Scaling Analysis

Comparing `mesh_ni_top_4x4` (`16` routers, `16` NIs) to `mesh_ni_top_2x2` (`4` routers, `4` NIs):
- **Generic cells:** `29541 / 7389 = 3.9980x`
- **Sequential instances:** `2225 / 557 = 3.9946x` (`4 × 556 + 1 = 2225`)
- **Register bits:** `27345 / 6837 = 3.9996x` (`4 × 6836 + 1 = 27345`)
- Exact hierarchy breakdown: `4 × 925` (`3,700` in 2×2 `mesh_top`) + `4 × 784` (`3,136` in 4 NIs) + `1` (`system_init_done` `$adff`) = `6,837` bits; `16 × 925` (`14,800`) + `16 × 784` (`12,544`) + `1` = `27,345` bits. These are generic RTLIL metrics, not physical FPGA/ASIC area or timing.

---

## 23. Analytical-Versus-Measured NI Resource Comparison (`F-R3-03`)

| Component | Analytical Estimate (`FLEXNOC_V0.3.0_M5_DESIGN_REVIEW.md`) | Measured Register Bits (`Yosys`) | Delta & Explanation |
|---|---:|---:|---|
| RX `input_fifo` (`DEPTH=4`) | `135` | `135` | Exact match (`128` data + `7` control) |
| TX `tx_skid_buffer` (`DEPTH=2`) | `68` | `68` | Exact match (`64` data + `4` control) |
| TX `tx_pkt_buffer` (`DEPTH=16`) | `525` | `525` | Exact match (`512` data + `13` control) |
| TX/RX FSM, Metadata, Watchdog, Status | `66` | `56` | `-10` bits due to actual RTL state/counter encoding and constant optimization |
| **Total `flexnoc_ni`** | **`794`** | **`784`** | **`-10` bits (`1.26%` lower than analytical)** |

---

## 24. Structural-Check Results

All 11 targets passed `hierarchy -check` and `check -assert` with 0 unresolved modules, 0 latches, and 0 errors.

---

## 25. Negative-Control and Known-Reference Experiments

Executed in isolated temporary directories (cleaned up immediately):
- **`NC-SYN-1` (Invalid hierarchy `bad_top -> missing_sub`):** Yosys rejected hierarchy (`ERROR: Module '\missing_sub' referenced in module '\bad_top' in cell '\u' is not part of the design.`), runner returned error.
- **`NC-SYN-2` (Malformed JSON / missing WIDTH / latch):** Covered by `tests/test_run_synthesis.py` (`SynthesisParseError` raised).
- **`NC-SYN-3` (Known-reference `56`-bit `ref_widths`):** Measured `seq_inst=1, reg_bits=56` (exact match).
- **`NC-SYN-4` (Repeated 3× `12`-bit `child12` hierarchy):** Measured `seq_inst=3, reg_bits=36` (exact match).
- **`NC-SYN-5` (Stale artifact protection):** Covered by `test_stale_artifacts_removed_before_failed_run` (pre-existing JSON artifacts deleted before failed Yosys invocation).

---

## 26. Python Automated Test Results

`python -m unittest discover -s tests -v`:
- `tests/test_run_experiments.py`: `34` passed
- `tests/test_run_regression_and_lint.py`: `15` passed
- `tests/test_run_synthesis.py`: `12` passed (Cases A–H, registry, deferred script, stale cleanup, timeout, missing tool, malformed JSON, latches)
- **Total:** **`61/61` tests passed in `0.067s`**, exit code **`0`**.

---

## 27. Regression & 28. Lint Preservation

- **`python scripts/run_regression.py all`:** `14/14 Test Suites Passed`, `16/16 Simulation Executions Passed` (C5-C seeds `c5c42026`, `11223344`, `deadbeef`), `78,342` combined M5 checks preserved, exit code **`0`**, `20s`.
- **`python scripts/run_lint.py`:** `5/5 Configurations Passed` (`mesh_top`, `flexnoc_ni`, `mesh_ni_top_2x2`, `mesh_ni_top_4x4`, `mesh_ni_top_3x2`), zero warnings, zero errors, exit code **`0`**.

---

## 29. CLI Compatibility & 30. Failure-Propagation Evidence

- `python scripts/run_synthesis.py` and `python scripts/run_synthesis.py all` run all 11 targets (exit `0`).
- `legacy`, `m5`, and individual target names are selectable.
- `python scripts/run_synthesis.py invalid_tgt` prints `[ERROR] Unknown synthesis target 'invalid_tgt'...` and returns exit code **`1`**.

---

## 31. CI and Makefile Readiness

- `Makefile` (`make synth`) and `.github/workflows/ci.yml` (`python scripts/run_synthesis.py`) already invoke `scripts/run_synthesis.py`, so they will automatically consume the 11-target M5 synthesis suite once Phase 5D verifies CI/Makefile alignment. No hosted CI run occurred.

---

## 32. `F-C5D-02` & 33. `F-R3-03` Dispositions, 34. Historical Findings, & 35. New Findings

- **`F-C5D-02`:** **RESOLVED** — replaced fragile regexes with `stat -json` + width-aware hierarchical `write_json` accounting.
- **`F-R3-03`:** **RESOLVED** — measured generic cells, sequential instances, and register bits for `flexnoc_ni` (`784` bits), `tx_pkt_buffer` (`525`), `tx_skid_buffer` (`68`), `mesh_ni_top_2x2` (`6,837`), `mesh_ni_top_4x4` (`27,345`), and `mesh_ni_top_3x2` (`10,255`).
- **`F-P5B-01`, `F-P5BR-01`, `F-P5BR-02`, `F-C1-01`..`F-C5D-01`:** Preserved unchanged.
- **New Findings:** None (zero new synthesis defects).

---

## 36–38. Reproduction Commands, Tool Versions, & Artifacts

- **Yosys:** `Yosys 0.70+219 (git sha1 5053d0e26, Release, GNU /usr/bin/x86_64-w64-mingw32-g++ 15.2.1)`
- **Commands:** `python scripts/run_synthesis.py`, `python scripts/run_lint.py`, `python scripts/run_regression.py all`, `python -m unittest discover -s tests -v`
- **Artifacts (untracked in `results/`):** `results/synthesis_summary.json` and per-target `results/synth_<name>.ys`, `results/synth_<name>_stat.json`, `results/synth_<name>_netlist.json`.

---

## 39–41. Commits, Final Status, & Remaining Work

- **Implementation Commits:**
  1. `9189f3e34a2f38de0d682490a89a963b89c54740` — `feat(synthesis): integrate M5 parameterized Yosys synthesis and register accounting`
  2. `9657ff656c6c89dd82b5efcd0e6de90d3ee68b2c` — `test(synthesis): validate structured resource accounting and failures`
- **Report Commit:** Immediately following `9657ff656c6c89dd82b5efcd0e6de90d3ee68b2c` on `planning/v0.3.0-implementation-readiness` with clean working tree and unchanged `v0.1.0` / `v0.2.0` tags.
- **Remaining:** Phase 5C independent review, followed by Phase 5D / Original C8 final CI/Makefile alignment and milestone closure.
