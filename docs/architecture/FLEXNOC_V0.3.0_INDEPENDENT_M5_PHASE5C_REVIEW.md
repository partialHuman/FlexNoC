# FlexNoC v0.3.0 — Independent M5 Phase 5C Synthesis and Resource Accounting Review

## 1. Executive Summary

**Verdict:** **APPROVED**

**Phase 5D Authorization:** **AUTHORIZED** — M5 Phase 5D (Full Infrastructure, CI/Makefile Alignment, and Final Validation) may begin.

Independent inspection, flattened-netlist cross-checks, known-reference HDL synthesis experiments, isolated negative controls, and full reproduction confirm that M5 Phase 5C (`9189f3e`, `9657ff6`, `b74d6d4`) cleanly resolves `F-C5D-02` and `F-R3-03` at the generic RTLIL synthesis stage (`proc; opt; check -assert`) without modifying any production RTL, SystemVerilog testbenches, `scripts/run_regression.py`, `scripts/run_lint.py`, `Makefile`, or `.github/workflows/ci.yml`.

---

## 2. Verified Git Baseline & 3. Reviewed Source Inventory

| Item | Verified Value | Status |
|---|---|---|
| Branch | `planning/v0.3.0-implementation-readiness` | Verified |
| Reviewed HEAD | `b74d6d49ea7e1bfe9dcb3e8ad15727d1ccf376e5` | Verified |
| Prior Baseline | `9d4eaf4a3982f09974039e36a2c71ded51715382` (Ancestor: `True`) | Verified |
| Phase 5C Commits | `9189f3e34a2f38de0d682490a89a963b89c54740`, `9657ff656c6c89dd82b5efcd0e6de90d3ee68b2c`, `b74d6d49ea7e1bfe9dcb3e8ad15727d1ccf376e5` | Verified |
| Stable Tags | `v0.1.0` (`8c6493b2...`), `v0.2.0` (`1d0cb0a7...`) | Unchanged |

---

## 4. Implementation Scope Audit

`git diff 9d4eaf4a3982f09974039e36a2c71ded51715382..b74d6d49ea7e1bfe9dcb3e8ad15727d1ccf376e5 --stat`:
- `scripts/run_synthesis.py` (`+521/-81`, `602` changed lines)
- `tests/test_run_synthesis.py` (`+261`)
- `docs/architecture/FLEXNOC_V0.3.0_M5_PHASE5C_SYNTHESIS_INTEGRATION_REPORT.md` (`+229`)

`git diff --check` is clean. Zero changes occurred to `rtl/`, `tb/`, `scripts/run_regression.py`, `scripts/run_lint.py`, `Makefile`, `.github/workflows/ci.yml`, or historical documents.

---

## 5. Synthesis Target Assessment & 6. Deferred Elaboration Assessment

All 11 targets (5 legacy + 6 M5: `tx_pkt_buffer`, `tx_skid_buffer`, `flexnoc_ni`, `mesh_ni_top_2x2`, `mesh_ni_top_4x4`, and optional structural `mesh_ni_top_3x2`) are registered with accurate source dependencies and `-chparam` overrides. `build_yosys_script` emits `read_verilog -sv -defer -Irtl/common` followed by `hierarchy -check -top <top> [-chparam ...]`, preserving `output_reservation_controller` and `ingress_port_controller` until `mesh_ni_top` derives `MULTI_FLIT_ENABLE=1'b1`.

---

## 7. Measurement-Stage Definition

All targets are measured at `proc; opt; check -assert` (generic RTLIL, pre-techmap, pre-`memory_map`). Both `stat -json` and `write_json` execute on the exact same post-`check -assert` design state. Results are generic RTLIL metrics, not physical FPGA LUT/FF/BRAM or ASIC area/timing figures.

---

## 8. Structured Statistics, 9. Sequential Classification, 10. Width Extraction, & 11. Hierarchy Accounting

- `parse_yosys_outputs` reads `stat -json` (`design.num_cells`, `num_memories`, `num_memory_bits`, `num_wires`, `num_wire_bits`, `num_cells_by_type`) and raises `SynthesisParseError` on missing or malformed fields.
- `count_hierarchy_registers` walks recursively from `target["top"]` across `write_json` `modules`, preserving exact instance multiplicity, rejecting cycles, unresolved non-primitive modules, latches (`$dlatch*`/`$sr`), and unsupported `$*dff*` types.
- `decode_yosys_param_int` parses Yosys binary bitstrings (e.g., `"00000000000000000000000000100000"`) in base 2 (`32`), never decimal (`100000`), and raises `SynthesisParseError` on missing, zero, or invalid widths.
- `parse_yosys_outputs` cross-checks that hierarchical `sequential_instances` equals `stat -json` sequential totals.

---

## 12. Independent Accounting Cross-Checks (Flattened Yosys Verification)

An independent checker ran `yosys` with `flatten; opt; check -assert; write_json` and summed `int(WIDTH, 2)` directly from the flattened top module:

| Target | Hierarchical (`run_synthesis.py`) | Flattened Cross-Check (`flatten; opt`) | Reconciliation |
|---|---|---|---|
| `tx_pkt_buffer` | `19` inst / `525` bits | `19` inst / `525` bits | Exact match |
| `tx_skid_buffer` | `5` inst / `68` bits | `5` inst / `68` bits | Exact match |
| `flexnoc_ni` | `44` inst / `784` bits | `44` inst / `784` bits | Exact match |
| `mesh_ni_top_2x2` | `557` inst / `6837` bits | `453` inst / `5541` bits | `-1296` bits = `8 × 162` bits pruned on 8 tied-off perimeter router ports after `flatten; opt` |
| `mesh_ni_top_4x4` | `2225` inst / `27345` bits | `2017` inst / `24753` bits | `-2592` bits = `16 × 162` bits pruned on 16 tied-off perimeter router ports after `flatten; opt` |

This independently proves exact register-bit accounting and explains why unflattened `proc; opt` retains the 8 (2×2) and 16 (4×4) perimeter router port registers (`162` bits/port).

---

## 13. Reproduced Eleven-Target Results (`Yosys 0.70+219`, exit `0`)

| Target | Cells | SeqInst | RegBits | MemBits | Latches |
|---|---:|---:|---:|---:|---:|
| `input_fifo` | `36` | `7` | `135` | `0` | `0` |
| `round_robin_arbiter` | `24` | `1` | `3` | `0` | `0` |
| `flexnoc_router` | `517` | `40` | `690` | `0` | `0` |
| `mesh_2x2` | `2082` | `160` | `2760` | `0` | `0` |
| `mesh_4x4` | `8322` | `640` | `11040` | `0` | `0` |
| `tx_pkt_buffer` | `93` | `19` | `525` | `0` | `0` |
| `tx_skid_buffer` | `23` | `5` | `68` | `0` | `0` |
| `flexnoc_ni` | `379` | `44` | `784` | `0` | `0` |
| `mesh_ni_top_2x2` | `7389` | `557` | `6837` | `0` | `0` |
| `mesh_ni_top_4x4` | `29541` | `2225` | `27345` | `0` | `0` |
| `mesh_ni_top_3x2` | `11081` | `835` | `10255` | `0` | `0` |

---

## 14. Known-Reference Synthesis Experiments

- **Strengthened `NC-SYN-3` (3 distinct 8, 16, 32-bit registers with separate enables):** `seq_inst=3`, `reg_bits=56` (exact match).
- **Nested `NC-SYN-4` (`3 × (2 × 6b + 4b) = 48b`):** `seq_inst=9`, `reg_bits=48` (exact match).

---

## 15. Historical C5-A Reproduction

Reproduced `mesh_ni_top_2x2` (`7389` cells, `557` SeqInst: `32 $adff`, `357 $adffe`, `168 $dffe`) and `mesh_ni_top_4x4` (`29541` cells, `2225` SeqInst: `128 $adff`, `1425 $adffe`, `672 $dffe`) to the exact cell.

---

## 16–18. Standalone NI Resource Analysis & `F-R3-03` Acceptance

- Measured `flexnoc_ni`: `379` cells, `44` SeqInst, `784` RegBits (`704 $dffe + 77 $adffe + 3 $adff`).
- Component breakdown: `tx_pkt_buffer` (`525`) + `tx_skid_buffer` (`68`) + `input_fifo` (`135`) + `flexnoc_ni` top control (`56`) = `784` bits (`10` bits / `1.26%` below the `794`-bit analytical estimate due to actual RTL control-state/counter encoding).
- **`F-R3-03` Disposition:** **RESOLVED** for generic RTLIL synthesis resource accounting (actual measured cells, sequential instances, and width-aware register bits). Physical FPGA technology-mapped LUT/FF/BRAM metrics remain outside M5 generic synthesis scope unless targeted in a future platform-specific flow.

---

## 19. Memory Accounting, 20. Scaling, 21. Legacy-vs-M5, & 22. Structural Validation

- **Memory Accounting:** At `proc; opt`, RTL arrays are already lowered to `$dffe` registers (`num_memories=0`, `num_memory_bits=0`), so no double-counting occurs.
- **Scaling:** Verified `generic_cells = 1846 × N + 5` (`7389`, `11081`, `29541`), `sequential_instances = 139 × N + 1` (`557`, `835`, `2225`), and `register_bits = 1709 × N + 1` (`6837`, `10255`, `27345`) for `N in {4, 6, 16}` under identical `flexnoc_router` (`925` bits) + `flexnoc_ni` (`784` bits) = `1,709` bits/pair plus `1` `system_init_done` bit (`5` wrapper cells).
- **Legacy vs M5 (4×4):** `29541 / 8322 = 3.550x` cells, `27345 / 11040 = 2.477x` register bits (reflecting both multi-flit router IPC/ORC additions and 16 NIs).
- **Structural Checks:** `hierarchy -check` + `check -assert` + latch rejection pass on all 11 targets.

---

## 23. Negative-Control Results

In an isolated temporary copy of `rtl/` and `scripts/`:
- **`NC-SYN-1` + `NC-SYN-5`:** Ran `tx_skid_buffer` cleanly (exit `0`, created `synth_tx_skid_buffer_stat.json`/`netlist.json`), then injected `missing_sub` into `tx_skid_buffer.sv` and re-ran `python scripts/run_synthesis.py tx_skid_buffer`: runner returned exit **`1`**, `STAT_EXISTS_AFTER_FAIL=False`, `NET_EXISTS_AFTER_FAIL=False`, `targets_passed=0`, `targets_failed=1`.
- **`NC-SYN-2`:** Malformed JSON, missing `WIDTH`, and `$dlatch` rejection verified via `tests/test_run_synthesis.py`.

---

## 24–25. Python Test Quality & Reproduction

`python -m unittest discover -s tests -v`: **`61/61` tests passed in `0.060s`** (`34` `test_run_experiments.py` + `15` `test_run_regression_and_lint.py` + `12` `test_run_synthesis.py`), `0` failures, `0` errors, `0` skips, exit code **`0`**.

---

## 26–28. CLI, Tracked Artifacts, & Portability

- `python scripts/run_synthesis.py invalid_tgt` returned exit code **`1`**.
- `results/synthesis_summary.json` is tracked in Git with legacy v0.2.0 schema and gets overwritten by `run_synthesis.py` (see `F-P5CR-01`).
- `scripts/run_synthesis.py:139` uses `";"` in Scoop `setup_env()` (guarded by `if os.path.isdir(oss_bin):`, see `F-P5CR-02`).

---

## 29. Reproduced Regression & Lint Results

- `python scripts/run_regression.py all`: **`14/14 Test Suites Passed`**, **`16/16 Simulation Executions Passed`**, exit code **`0`**, `19s`.
- `python scripts/run_lint.py`: **`5/5 Configurations Passed`**, zero warnings, zero errors, exit code **`0`**.

---

## 30. Execution-Log Discrepancies

Early Phase 5C probe failure (`read_verilog` quoting in inline PowerShell) was a transient command-invocation error; the committed `scripts/run_synthesis.py` executes cleanly (`11/11`, exit `0`).

---

## 31. CI & Makefile Readiness & 34. Phase 5D Readiness Matrix

`Makefile` (`make synth`, `make lint`, `make test`) and `.github/workflows/ci.yml` (`run_lint.py`, `run_regression.py all`, `run_synthesis.py`) remain unmodified. Phase 5D should:
1. Add `python -m unittest discover -s tests -v` to CI/Makefile (`test-py` or `ci.yml`).
2. Resolve `F-P5CR-01` (tracked `results/synthesis_summary.json` and `.gitignore` for transient `results/synth_*.json` / `*.vvp` / `*.ys`).
3. Resolve `F-P5BR-01` & `F-P5CR-02` (`os.pathsep` in `setup_env()`), and `F-P5BR-02` (lint timeout test).
4. Execute final clean-workspace validation and prepare Original C8 completion.

---

## 32. Historical Finding Dispositions

- `F-C5D-02`: **RESOLVED** (structured `stat -json` + width-aware `write_json` accounting).
- `F-R3-03`: **RESOLVED** (complete measured generic cells, sequential instances, and register bits).
- `F-C1-01`..`F-C5D-01`, `F-P5B-01`, `F-P5BR-01`, `F-P5BR-02`: Preserved unchanged.

---

## 33. New Findings

- **`F-P5CR-01` (LOW, Non-blocking for Phase 5D):** `results/synthesis_summary.json` is tracked in Git with legacy v0.2.0 content, and `.gitignore` does not ignore `results/synth_*_stat.json` / `results/synth_*_netlist.json`. Running `python scripts/run_synthesis.py` leaves a dirty working tree. Remediate in Phase 5D.
- **`F-P5CR-02` (INFO, Non-blocking for Phase 5D):** `scripts/run_synthesis.py:139` uses `";"` instead of `os.pathsep` inside the `if os.path.isdir(oss_bin):` guard. Remediate alongside `F-P5BR-01` in Phase 5D.

---

## 35–38. Final Recommendation, Authorization, Reproduction Commands, & Status

**Recommendation:** **APPROVED**

**Authorization:** **M5 Phase 5D (Full Infrastructure, CI/Makefile Alignment, and Final Validation) is AUTHORIZED to begin.**

Reproduction commands:
```powershell
python scripts/run_synthesis.py
python scripts/run_synthesis.py invalid_tgt
python scripts/run_lint.py
python -m unittest discover -s tests -v
python scripts/run_regression.py all
```

Committed solely `docs/architecture/FLEXNOC_V0.3.0_INDEPENDENT_M5_PHASE5C_REVIEW.md` on `planning/v0.3.0-implementation-readiness` with clean working tree and unchanged `v0.1.0` / `v0.2.0` tags.
