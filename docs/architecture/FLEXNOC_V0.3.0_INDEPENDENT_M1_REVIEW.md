# FlexNoC v0.3.0 — Independent M1 Implementation & Code-Level Engineering Review

- **Document Version**: 1.0 (Formal Code-Level Review Baseline)
- **Review Date**: 2026-11-21
- **Review Status**: **COMPLETE — INDEPENDENT M1 AUDIT SIGN-OFF**
- **Target Branch**: `planning/v0.3.0-implementation-readiness`
- **Reviewed HEAD Commit**: `0258cd4c20d30cac20640ad24bb1d92e16d761ea`
- **M0 Baseline Commit**: `cd992c9406122ba50006895d43bb71b3da6dca5f`
- **Base Release Commit (`main`)**: `1d0cb0a777d638ac83e03d83a4dd565e3c050831` (FlexNoC v0.2.0 Release)
- **Reviewing Authority**: Independent RTL Verification & Hardware Architecture Review Board
- **Associated Implementation Files**:
  - `rtl/common/flexnoc_pkg.sv` (Commit `7a0eb53`)
  - `tb/unit/tb_pkg_framing.sv` (Commit `0258cd4`)

---

## 1. Executive Summary

An independent code-level engineering review of the **FlexNoC v0.3.0 Milestone M1 (Packet Format & Framing Infrastructure)** deliverables was conducted at commit `0258cd4c20d30cac20640ad24bb1d92e16d761ea`.

The review team inspected the actual source code modifications in `flexnoc_pkg.sv` and the new unit verification suite `tb_pkg_framing.sv`, cross-checked them against the approved v0.3.0 architecture specifications and protocol contracts, verified backward compatibility against the v0.2.0 baseline RTL, and independently executed linting, unit simulation, and full regression suites.

### Key Audit Conclusions:
1. **Source Code Compliance**: The four flit framing enumerations (`FLIT_HEAD`, `FLIT_BODY`, `FLIT_TAIL`, `FLIT_SINGLE`), 5-bit decoded length and counter sizing, combinational next-state counter update logic with non-wrapping saturation at 31, and the nine canonical framing anomaly identifiers (`ANOM-01` to `ANOM-09`) are implemented with strict SystemVerilog type safety in [flexnoc_pkg.sv](file:///C:/Users/User/Documents/Projects/FlexNoC/rtl/common/flexnoc_pkg.sv).
2. **Watchdog Parameterization Audit**: The review identified that `HANG_TIMEOUT_CYCLES` in `flexnoc_pkg.sv` is currently a package-level constant, and the 50-cycle unit test exercised a testbench-local model rather than synthesizable RTL. A strict module parameterization strategy is mandated for the future reservation controller in Milestone M2/M3.
3. **Verification Integrity**: All 146 checks in [tb_pkg_framing.sv](file:///C:/Users/User/Documents/Projects/FlexNoC/tb/unit/tb_pkg_framing.sv) were independently verified to be self-checking, exhaustive, non-vacuous, and passing.
4. **Architectural Isolation**: All six existing synthesizable RTL modules (`round_robin_arbiter.sv`, `input_fifo.sv`, `crossbar_switch.sv`, `route_compute.sv`, `flexnoc_router.sv`, `mesh_top.sv`) remain 100% bit-for-bit identical to the v0.2.0 baseline. The existing 8-suite regression passed with zero regressions.
5. **Final Recommendation**: **APPROVED WITH CONDITIONS**. Authorization for Milestone M2 is recommended under explicit conditions defined herein.

---

## 2. Classification of Review Findings

| Finding ID | Classification | Subsystem / Area | Finding Summary | Resolution Strategy |
| :---: | :---: | :--- | :--- | :--- |
| **REV-M1-01** | **High** | Watchdog Architecture | `HANG_TIMEOUT_CYCLES` is a package constant, not a per-instance configurable parameter. The 50-cycle test tested a testbench model. | Mandate that the synthesizable ORC/router module in M2/M3 exposes `parameter int unsigned HANG_TIMEOUT = flexnoc_pkg::DEFAULT_HANG_TIMEOUT_CYCLES`. |
| **REV-M1-02** | **Medium** | Arithmetic Safety | `encode_pkt_len` performs `pkt_len[3:0] - 4'd1`. For $L=16$, it relies on 4-bit unsigned underflow ($0 - 1 = 15$). | Refactor to `(pkt_len - 5'd1)[WIRE_LEN_WIDTH-1:0]` during the next package maintenance pass. |
| **REV-M1-03** | **Low** | Shell Artifact | Initial preflight command exit code 1 was caused by PowerShell parsing unquoted `^{commit}` as an encoded scriptblock. | Harmless shell artifact. Quote revisions as `"v0.2.0^{commit}"` in CLI commands. |
| **REV-M1-04** | **Low** | Test Coverage | `tb_pkg_framing.sv` does not test out-of-range length encoding ($L > 16$) or legacy `get_payload()`. | Low risk; backward compatibility confirmed by full 8-suite regression. |

---

## 3. Git State & Preflight Command Investigation

### 3.1 Git Preflight Verification
- **Branch**: `planning/v0.3.0-implementation-readiness` (Clean working tree).
- **Starting HEAD Commit**: `cd992c9406122ba50006895d43bb71b3da6dca5f` (M0 Independent Review).
- **Current HEAD Commit**: `0258cd4c20d30cac20640ad24bb1d92e16d761ea`.
- **M1 Commits**:
  - `7a0eb53`: `feat(arch): introduce v0.3.0 packet format and framing infrastructure in flexnoc_pkg`
  - `0258cd4`: `test(arch): add unit testbench for v0.3.0 packet framing and watchdog timeout`
- **Tag Integrity**:
  - `git rev-parse "v0.2.0^{commit}"` $\to$ `1d0cb0a777d638ac83e03d83a4dd565e3c050831` (Unmodified).
  - `git rev-parse "v0.1.0^{commit}"` $\to$ `8c6493b2c1b379ef39b078794e297e339b1717ea` (Unmodified).

### 3.2 Preflight Exit Code 1 Root Cause Analysis
During initial M1 preflight, the compound shell command:
`git branch --show-current && git rev-parse HEAD && git status --short && git rev-parse v0.2.0^{commit} && git rev-parse v0.1.0^{commit}`
exited with code 1 and produced:
```
fatal: ambiguous argument 'YwBvAG0AbQBpAHQA': unknown revision or path not in the working tree.
-encodedCommand YwBvAG0AbQBpAHQA
```
**Investigation Findings**:
1. Base64 decoding `YwBvAG0AbQBpAHQA` in UTF-16LE yields the string `"commit"`.
2. In PowerShell, unquoted curly braces `{commit}` are parsed as an internal script block. When passed to an external native executable inside a chained expression, PowerShell serialized the block into `-encodedCommand YwBvAG0AbQBpAHQA`.
3. `git rev-parse` received `-encodedCommand` and `YwBvAG0AbQBpAHQA` as positional arguments, which it rejected as an unknown revision.
4. When properly escaped or quoted as `"v0.2.0^{commit}"`, the command succeeds with exit code 0.
5. **Conclusion**: This was an entirely harmless Windows PowerShell CLI argument interpretation artifact. The Git repository state and tags were completely intact and verified.

---

## 4. Code-Level Review of `flexnoc_pkg.sv`

### 4.1 Flit Framing Types & Bit Allocation (Lines 53–61)
- `flit_type_e` is declared as a strongly typed 2-bit logic enumeration:
  - `FLIT_HEAD   = 2'b00`
  - `FLIT_BODY   = 2'b01`
  - `FLIT_TAIL   = 2'b10`
  - `FLIT_SINGLE = 2'b11`
- Occupies the most significant bit positions `[31:30]` of the 32-bit flit.
- Conforms 100% to `docs/architecture/FLEXNOC_V0.3.0_PACKET_FORMAT.md` Section 2.

### 4.2 Ingress Port Controller States & Anomalies (Lines 64–85)
- `ipc_state_e` (3 bits): `IPC_IDLE` (`3'b000`), `IPC_HEADER` (`3'b001`), `IPC_BODY` (`3'b010`), `IPC_TAIL` (`3'b011`), `IPC_ERROR` (`3'b100`).
- `framing_anomaly_e` (4 bits): Explicitly assigns canonical codes `ANOM_01_EARLY_TAIL` (`4'd1`) through `ANOM_09_UNKNOWN_FLIT_TYPE` (`4'd9`).
- Values are strictly distinct, non-overlapping, and fully aligned with `docs/architecture/FLEXNOC_V0.3.0_FINAL_CONSISTENCY_AUDIT.md` Section 5.

### 4.3 Packet Length Arithmetic & Underflow Audit (Lines 90–104)
- **Decoding Function** (`decode_pkt_len`):
  ```systemverilog
  function automatic logic [DECODED_LEN_WIDTH-1:0] decode_pkt_len(
      input logic [WIRE_LEN_WIDTH-1:0] wire_len
  );
      decode_pkt_len = {1'b0, wire_len} + 5'd1;
  endfunction
  ```
  Zero-extends the 4-bit wire length ($0..15$) to 5 bits and increments by 1. For wire `4'd0`, decoded length is `5'd1`. For wire `4'd15`, decoded length is `5'd16` (`5'b10000`). Correct and free of signedness issues.
- **Encoding Function** (`encode_pkt_len`):
  ```systemverilog
  function automatic logic [WIRE_LEN_WIDTH-1:0] encode_pkt_len(
      input logic [DECODED_LEN_WIDTH-1:0] pkt_len
  );
      encode_pkt_len = (pkt_len > 5'd0) ? (pkt_len[WIRE_LEN_WIDTH-1:0] - 4'd1) : 4'd0;
  endfunction
  ```
  - **Finding REV-M1-02 (Medium)**: For $L=16$ (`5'd16` = `5'b10000`), `pkt_len[3:0]` slices as `4'b0000` (`4'd0`). Slicing before subtracting results in `4'd0 - 4'd1`, which wraps around modulo 16 to `4'd15`.
  - While this produces the correct wire value `4'd15` due to unsigned two's-complement arithmetic, relying on 4-bit unsigned underflow wraparound is suboptimal.
  - **Recommendation**: Refactor to subtract on the 5-bit input before slicing:
    ```systemverilog
    encode_pkt_len = (pkt_len > 5'd0) ? 4'(pkt_len - 5'd1) : 4'd0;
    ```

### 4.4 Next-State Flit Counter Logic (Lines 107–124)
- Sizing: `current_count` and return value are 5 bits (`logic [4:0]`).
- Semantics:
  - When `handshake_fire == 0`: Holds `current_count` stable (prevents counter drift during stalls).
  - On `FLIT_HEAD` with fire: Initializes count to `5'd1`.
  - On `FLIT_BODY` or `FLIT_TAIL` with fire: Clamps at `FLIT_COUNT_MAX` (`5'd31`) if saturated; otherwise increments by `5'd1`.
  - On `FLIT_SINGLE` with fire: Initializes count to `5'd1`.
  - Default branch: Returns `current_count` safely, preventing latch inference in synthesizable logic.
- Conforms 100% to Protocol Contract `CTR-03` and `CTR-07`.

### 4.5 Constructors and Field Extractors (Lines 126–218)
- Header Flit: `{FLIT_HEAD (2b), dx (2b), dy (2b), sx (2b), sy (2b), id (8b), len (4b), pld (10b)}` = Exactly 32 bits.
- Body Flit: `{FLIT_BODY (2b), id (8b), pld (22b)}` = Exactly 32 bits.
- Tail Flit: `{FLIT_TAIL (2b), id (8b), pld (22b)}` = Exactly 32 bits.
- Single Flit: `{FLIT_SINGLE (2b), dx (2b), dy (2b), sx (2b), sy (2b), id (8b), pld (14b)}` = Exactly 32 bits.
- Field extraction logic (`get_flit_pkt_id`) correctly discriminates between header/single packets (`[21:14]`) and body/tail streaming flits (`[29:22]`).

---

## 5. Critical Watchdog Configuration Audit

### 5.1 Package Constants vs Module Parameterization (Finding REV-M1-01)
Lines 49–51 of `flexnoc_pkg.sv` define:
```systemverilog
localparam int unsigned DEFAULT_HANG_TIMEOUT_CYCLES = 10000;
localparam int unsigned HANG_TIMEOUT_CYCLES         = DEFAULT_HANG_TIMEOUT_CYCLES;
localparam int unsigned HANG_COUNTER_WIDTH          = 14; // 2^14 = 16384 >= 10000
```

**Independent Architectural Analysis**:
1. In SystemVerilog, a `localparam` inside a `package` cannot be overridden per-module instance. It is a package-wide constant.
2. The implementation report claimed that configurable watchdog timeout behavior was verified.
3. However, inspecting [tb/unit/tb_pkg_framing.sv](file:///C:/Users/User/Documents/Projects/FlexNoC/tb/unit/tb_pkg_framing.sv) lines 14–33 reveals that the test instantiated a **testbench-local helper model** (`watchdog_timer_model`), overriding that model's parameter to 50 cycles:
   ```systemverilog
   watchdog_timer_model #(.TIMEOUT_CYCLES(50)) u_wd_custom (...);
   ```
4. **Audit Conclusion**: No synthesizable watchdog logic exists in RTL yet (which is correct for M1, as reservation controllers belong to M2/M3). However, describing the package constant as "configurable timeout behavior" is inaccurate.
5. **Mandated Strategy for Milestone M2/M3**:
   When the Output Reservation Controller (`output_reservation_controller.sv`) or router (`flexnoc_router.sv`) is authored in M2/M3, it **must** expose an explicit module parameter:
   ```systemverilog
   module output_reservation_controller #(
       parameter int unsigned HANG_TIMEOUT_CYCLES = flexnoc_pkg::DEFAULT_HANG_TIMEOUT_CYCLES
   )( ... );
   ```
   This guarantees that synthesis uses the 10,000-cycle default while unit testbenches can pass `.HANG_TIMEOUT_CYCLES(50)` directly to the synthesizable RTL instance without re-synthesizing or hacking package files.

---

## 6. Review of Unit Testbench `tb_pkg_framing.sv`

The testbench [tb/unit/tb_pkg_framing.sv](file:///C:/Users/User/Documents/Projects/FlexNoC/tb/unit/tb_pkg_framing.sv) (437 lines) was reviewed for rigor, test coverage, and self-checking assertions:

1. **Self-Checking Structure**: All 146 checks route through the `check(string test_name, bit condition)` task. Failure increments `fail_count` and triggers an explicit non-zero exit code (`$finish(1)`).
2. **Exhaustive Length Sweep**: Tests 3.6 and 3.7 execute a 16-iteration loop verifying that `decode_pkt_len(encode_pkt_len(L)) == L` and `encode_pkt_len(L) == L - 1` hold for every integer $L \in [1, 16]$.
3. **Sequential Saturation Sweep**: Tests 5.4 and 5.5 sequentially step the counter through all 31 states ($1 \to 2 \dots \to 31$). Tests 5.6a–c confirm that attempting to increment past 31 on subsequent `FLIT_BODY` or `FLIT_TAIL` flits clamps at 31 and does not roll over to 0.
4. **Metavalue Simulation vs Synthesizable Logic**:
   Test 9.1 correctly exercises 4-state simulation detection via `$isunknown()`, mapping to `ANOM_09_UNKNOWN_FLIT_TYPE`.
   Test 9.3 immediately verifies that in synthesizable 2-state logic, all four binary states (`2'b00`, `2'b01`, `2'b10`, `2'b11`) map to valid flit types with zero latch generation.
5. **No Vacuous Passes**: All conditions were verified to sample active expressions rather than constant TRUE values.

---

## 7. Architectural Compatibility & Baseline Non-Regression

The review verified that the existing v0.2.0 baseline remains completely intact:

| RTL Module | Path | Baseline Status | Verilator Lint Status |
| :--- | :--- | :---: | :---: |
| `flexnoc_pkg.sv` | `rtl/common/flexnoc_pkg.sv` | **Updated (M1)** | Clean (0 err / 0 warn) |
| `input_fifo.sv` | `rtl/fifo/input_fifo.sv` | **100% Unchanged** | Clean (0 err / 0 warn) |
| `route_compute.sv` | `rtl/routing/route_compute.sv` | **100% Unchanged** | Clean (0 err / 0 warn) |
| `round_robin_arbiter.sv` | `rtl/arbitration/round_robin_arbiter.sv` | **100% Unchanged** | Clean (0 err / 0 warn) |
| `crossbar_switch.sv` | `rtl/switch/crossbar_switch.sv` | **100% Unchanged** | Clean (0 err / 0 warn) |
| `flexnoc_router.sv` | `rtl/router/flexnoc_router.sv` | **100% Unchanged** | Clean (0 err / 0 warn) |
| `mesh_top.sv` | `rtl/network/mesh_top.sv` | **100% Unchanged** | Clean (0 err / 0 warn) |

- **Automated Regression**: Executed `python scripts/run_regression.py`. All 8 baseline test suites passed 100%:
  - `tb_input_fifo`: PASS
  - `tb_route_compute`: PASS
  - `tb_round_robin_arbiter`: PASS
  - `tb_crossbar_switch`: PASS
  - `tb_flexnoc_router`: PASS
  - `tb_mesh_2x2`: PASS
  - `tb_mesh_4x4`: PASS
  - `tb_scoreboard_fault_injection`: PASS

---

## 8. Independent Validation Logs

The independent review executed the following commands:

```powershell
# 1. Compile and run M1 Unit Testbench (Icarus Verilog + vvp)
iverilog -g2012 -Irtl/common -o results/tb_pkg_framing.vvp rtl/common/flexnoc_pkg.sv tb/unit/tb_pkg_framing.sv
vvp results/tb_pkg_framing.vvp
# Outcome: 146 / 146 checks passed ([ALL TESTS PASSED]), exit code 0.

# 2. Run Full Existing v0.2.0 Regression Suite
python scripts/run_regression.py
# Outcome: 8 / 8 suites passed (100% pass), exit code 0.

# 3. Run Verilator Lint on All RTL Files
python scripts/run_lint.py
# Outcome: Zero warnings, zero errors across all modules, exit code 0.

# 4. Run Verilator Lint on M1 Unit Testbench
verilator_bin --lint-only -Wall -Wno-DECLFILENAME rtl/common/flexnoc_pkg.sv tb/unit/tb_pkg_framing.sv
# Outcome: Zero warnings, zero errors, exit code 0.

# 5. Check Git Whitespace and Formatting
git diff --check
# Outcome: Clean, exit code 0.
```

---

## 9. Milestone M2 Entry Criteria

Authorization to proceed to **Milestone M2 (Output Reservation Logic)** requires satisfaction of the following entry conditions:

- [x] M1 infrastructure verified and committed to `planning/v0.3.0-implementation-readiness`.
- [x] Full v0.2.0 regression remains 100% clean.
- [x] Verilator lint clean across RTL and testbenches.
- [x] `round_robin_arbiter.sv` remains clean, generic, and unchanged.
- [x] M2 implementation must author a dedicated synthesizable controller module (`rtl/arbitration/output_reservation_controller.sv`) exposing `parameter int unsigned HANG_TIMEOUT_CYCLES` rather than modifying `round_robin_arbiter.sv`.

---

## 10. Final Recommendation

$$\Huge \textbf{RECOMMENDATION: APPROVED WITH CONDITIONS}$$

### Specific Conditions for M2 Execution:
1. **Dedicated ORC Module**: Author `output_reservation_controller.sv` as a separate, parameterizable module in `rtl/arbitration/` that drives the generic arbiter's `update_enable` input. Do not hardcode framing or watchdog logic into `round_robin_arbiter.sv`.
2. **Expose Watchdog Parameter**: Ensure `output_reservation_controller` defines `parameter int unsigned HANG_TIMEOUT_CYCLES = flexnoc_pkg::DEFAULT_HANG_TIMEOUT_CYCLES`.
3. **Refactor Length Encoding Arithmetic**: In the next package update, adjust `encode_pkt_len` to `(pkt_len - 5'd1)[WIRE_LEN_WIDTH-1:0]` for arithmetic cleanliness.

Milestone M1 is **APPROVED**. Awaiting maintainer authorization before beginning Milestone M2.
