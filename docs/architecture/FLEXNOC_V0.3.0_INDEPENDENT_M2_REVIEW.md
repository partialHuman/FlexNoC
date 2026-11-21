# FlexNoC v0.3.0 — Independent Milestone M2 Review
## Output Reservation Controller (ORC)

**Review Date:** 2026-11-21  
**Reviewer:** Antigravity Independent Verification Agent  
**Repository:** `C:\Users\User\Documents\Projects\FlexNoC`  
**Branch:** `planning/v0.3.0-implementation-readiness`  
**Target HEAD:** `138a07d5b04e3a0be4a929a8d3212329325c0c88`  
**Baseline Parent Commit:** `6d5de3c15e4b52dac5d94d8f861e882e79575347` (Independent M1 Review)  
**Stable Baselines:**
- `v0.2.0` = `1d0cb0a777d638ac83e03d83a4dd565e3c050831`
- `v0.1.0` = `8c6493b2c1b379ef39b078794e297e339b1717ea`

---

## 1. Executive Summary & Disposition

An independent, evidence-based engineering audit was conducted on Milestone M2 of FlexNoC v0.3.0. The audit evaluated the dedicated Output Reservation Controller (`rtl/arbitration/output_reservation_controller.sv`), the packet length encoder arithmetic refactor in `rtl/common/flexnoc_pkg.sv`, the comprehensive unit testbench `tb/unit/tb_output_reservation_controller.sv`, and the framing testbench `tb/unit/tb_pkg_framing.sv`.

All automated validation gates (Icarus Verilog simulations, v0.2.0 regression suite, Verilator RTL lint, Verilator TB lint, and Yosys synthesis and latch checks) cleanly exit with code 0. Furthermore, all 5 baseline v0.2.0 architectural files remain strictly untouched, and no M3 router integration has begun.

However, deep code inspection and targeted proof-of-defect simulations uncovered **one critical architectural defect** in the arbitration control path:
- **Priority Pointer Freeze on Multi-Flit Packets**: While `output_locked` is active, `arb_req` is driven to `5'b00000`. Consequently, `round_robin_arbiter` generates `grant_valid = 1'b0`. When `arb_update_enable` asserts upon `FLIT_TAIL` handshake, the arbiter condition `else if (update_enable && grant_valid)` evaluates to `false`. The round-robin priority pointer `priority_ptr` **never advances for multi-flit packets**, causing arbitration to collapse to static fixed-priority where Port 0 can indefinitely starve all other contending ingress ports.
- **Testbench Masking**: Unit test Section 3 in `tb_output_reservation_controller.sv` failed to detect this bug because completed ports left their flit type set to `FLIT_TAIL` rather than immediately requesting new `FLIT_HEAD` packets, allowing non-competing lowest-index priority to mimic round-robin rotation.

### Final Recommendation
**CHANGES REQUIRED**

Remediation of the priority pointer advancement mechanism and testbench strengthening is required before Milestone M3 (Router Pipeline & FSM Integration) can be authorized.

---

## 2. Preflight & Repository Integrity

| Check | Requirement | Actual Value | Status |
| :--- | :--- | :--- | :--- |
| **Current Branch** | `planning/v0.3.0-implementation-readiness` | `planning/v0.3.0-implementation-readiness` | **PASS** |
| **Working Tree** | Clean (zero uncommitted files) | Clean (`git status --short` empty) | **PASS** |
| **Commit HEAD** | `138a07d5b04e3a0be4a929a8d3212329325c0c88` | `138a07d5b04e3a0be4a929a8d3212329325c0c88` | **PASS** |
| **Parent Commit** | `6d5de3c15e4b52dac5d94d8f861e882e79575347` (M1 Review) | `6d5de3c15e4b52dac5d94d8f861e882e79575347` | **PASS** |
| **Tag `v0.2.0`** | `1d0cb0a777d638ac83e03d83a4dd565e3c050831` | `1d0cb0a777d638ac83e03d83a4dd565e3c050831` | **PASS** |
| **Tag `v0.1.0`** | `8c6493b2c1b379ef39b078794e297e339b1717ea` | `8c6493b2c1b379ef39b078794e297e339b1717ea` | **PASS** |

### M2 Commit Log Audit
1. `31c0726`: `fix(arch): refactor encode_pkt_len to avoid unsigned underflow and expand tests`
2. `319333a`: `feat(arch): add dedicated output_reservation_controller module`
3. `138a07d`: `test(arch): add comprehensive unit testbench for output_reservation_controller`

---

## 3. Scope & Methodology

The review adhered to an evidence-based verification standard:
1. **Source Code Inspection**: Rigorous manual line-by-line inspection of:
   - [output_reservation_controller.sv](file:///C:/Users/User/Documents/Projects/FlexNoC/rtl/arbitration/output_reservation_controller.sv)
   - [round_robin_arbiter.sv](file:///C:/Users/User/Documents/Projects/FlexNoC/rtl/arbitration/round_robin_arbiter.sv)
   - [flexnoc_pkg.sv](file:///C:/Users/User/Documents/Projects/FlexNoC/rtl/common/flexnoc_pkg.sv)
   - [tb_output_reservation_controller.sv](file:///C:/Users/User/Documents/Projects/FlexNoC/tb/unit/tb_output_reservation_controller.sv)
   - [tb_pkg_framing.sv](file:///C:/Users/User/Documents/Projects/FlexNoC/tb/unit/tb_pkg_framing.sv)
2. **Contract Alignment**: Comparison against specifications established in `docs/architecture/`:
   - `FLEXNOC_V0.3.0_PROTOCOL_CONTRACTS.md`
   - `FLEXNOC_V0.3.0_ROUTER_STATE_MACHINE.md`
   - `FLEXNOC_V0.3.0_RTL_IMPACT_ANALYSIS.md`
   - `FLEXNOC_V0.3.0_INDEPENDENT_M0_REVIEW.md`
3. **Formal Invariant Verification**: Independent execution of all test suites, lint engines, and Yosys synthesis passes.
4. **Targeted Proof-of-Defect Simulation**: Dedicated scratch testbenches constructed to simulate edge conditions and prove behavioral claims.

---

## 4. Technical Findings

### Finding M2-RTL-01: Round-Robin Priority Pointer Freeze on Multi-Flit Packet Completion
- **Severity**: **CRITICAL**
- **Location**: [output_reservation_controller.sv:96-98](file:///C:/Users/User/Documents/Projects/FlexNoC/rtl/arbitration/output_reservation_controller.sv#L96-L98), [round_robin_arbiter.sv:83-90](file:///C:/Users/User/Documents/Projects/FlexNoC/rtl/arbitration/round_robin_arbiter.sv#L83-L90)
- **Classification**: Proven Behavior & Simulation Evidence
- **Description**:
  In `round_robin_arbiter.sv`, the priority pointer updates according to:
  ```systemverilog
  always_ff @(posedge clk or negedge rst_n) begin
      if (!rst_n) begin
          priority_ptr <= '0;
      end else if (update_enable && grant_valid) begin
          if (comb_grant_idx == PTR_WIDTH'(NUM_REQS - 1)) begin
              priority_ptr <= '0;
          end else begin
              priority_ptr <= comb_grant_idx + 1'b1;
          end
      end
  end
  ```
  `priority_ptr` requires both `update_enable` **and** `grant_valid` to be asserted simultaneously.
  However, in `output_reservation_controller.sv`, the request vector fed to the arbiter is masked to zero whenever the output is locked:
  ```systemverilog
  always_comb begin
      for (int i = 0; i < int'(NUM_INPUTS); i++) begin
          if (!output_locked) begin
              arb_req[i] = req[i] && (
                  (flit_type_arr[i] == flexnoc_pkg::FLIT_HEAD) ||
                  (flit_type_arr[i] == flexnoc_pkg::FLIT_SINGLE)
              );
          end else begin
              arb_req[i] = 1'b0; // <--- ALL arbiter requests forced to 0
          end
      end
  end
  ```
  During the cycle in which `FLIT_TAIL` is accepted (`egress_handshake == 1`), `output_locked` is still `1'b1`. Therefore, `arb_req == 5'b00000`, which forces `u_round_robin_arbiter.grant_valid == 1'b0`.
  Although `arb_update_enable` asserts on `FLIT_TAIL`:
  ```systemverilog
  arb_update_enable = egress_handshake && (
      (active_flit_type == flexnoc_pkg::FLIT_TAIL) ||
      (active_flit_type == flexnoc_pkg::FLIT_SINGLE)
  );
  ```
  The arbiter evaluates `update_enable && grant_valid` as `1'b1 && 1'b0 == 1'b0`. As a result, **`priority_ptr` never advances upon multi-flit packet completion**.
- **Impact & Proof of Defect**:
  A targeted simulation was executed where Port 0 transmitted a 2-flit packet (`HEAD` $\to$ `TAIL`) under 5-way contention. Immediately following `TAIL` acceptance, Port 0 presented another `HEAD`. Because `priority_ptr` remained frozen at 0, Port 0 was awarded the output again, completely starving Ports 1 through 4.
  This directly violates the core protocol contract defined in `FLEXNOC_V0.3.0_PROTOCOL_CONTRACTS.md:120`:
  $$\text{egress\_handshake}[o] \land (\text{type} == \text{FLIT\_TAIL}) \implies (\text{priority\_ptr}[o] \le (i+1)\%5)$$
- **Remediation**:
  In `output_reservation_controller.sv`, when `output_locked` is active, drive `arb_req[locked_owner] = 1'b1` during `FLIT_TAIL` transfers (or assert the locked owner bit during the tail handshake):
  ```systemverilog
  always_comb begin
      for (int i = 0; i < int'(NUM_INPUTS); i++) begin
          if (!output_locked) begin
              arb_req[i] = req[i] && (
                  (flit_type_arr[i] == flexnoc_pkg::FLIT_HEAD) ||
                  (flit_type_arr[i] == flexnoc_pkg::FLIT_SINGLE)
              );
          end else begin
              // Expose locked owner during TAIL so round_robin_arbiter sees a valid grant
              arb_req[i] = (i == int'(locked_owner)) && 
                           (flit_type_arr[locked_owner] == flexnoc_pkg::FLIT_TAIL);
          end
      end
  end
  ```
  This ensures `round_robin_arbiter` observes `comb_grant_idx == locked_owner` and `grant_valid == 1'b1` on the `FLIT_TAIL` clock edge, successfully advancing `priority_ptr <= (locked_owner + 1) % NUM_INPUTS`.

---

### Finding M2-TB-01: Unit Testbench Masks Priority Pointer Freezing
- **Severity**: **HIGH**
- **Location**: [tb_output_reservation_controller.sv:198-233](file:///C:/Users/User/Documents/Projects/FlexNoC/tb/unit/tb_output_reservation_controller.sv#L198-L233)
- **Classification**: Proven Behavior
- **Description**:
  In Section 3 of `tb_output_reservation_controller.sv`, the testbench asserts 5 simultaneous requests and checks that Ports 0, 1, 2, 3, 4 win in sequence.
  However, after each port completes its packet, the testbench leaves that port's `flit_type` set to `FLIT_TAIL`:
  ```systemverilog
  set_flit_type(exp_p, FLIT_TAIL);
  @(posedge clk);
  ```
  Because `flit_type_arr[exp_p]` remains `FLIT_TAIL`, line 91 of the ORC excludes it from `arb_req` in subsequent rounds. Consequently, Port 1 won after Port 0 simply because Port 0 was no longer presenting `FLIT_HEAD`, not because `priority_ptr` advanced!
  The test was structured such that static priority (lowest active index) produced the identical outcome as round-robin rotation, masking the critical bug documented in Finding M2-RTL-01.
- **Remediation**:
  Expand Section 3 into a multi-round test where all 5 ports maintain continuous `FLIT_HEAD` requests across at least two full rotations (10 consecutive packets), verifying that the winning order is strictly `0 -> 1 -> 2 -> 3 -> 4 -> 0 -> 1 -> 2 -> 3 -> 4`.

---

### Finding M2-RTL-02: `early_tail_err` Output Port Stubbed to Zero
- **Severity**: **MEDIUM**
- **Location**: [output_reservation_controller.sv:47, 163, 173](file:///C:/Users/User/Documents/Projects/FlexNoC/rtl/arbitration/output_reservation_controller.sv#L47)
- **Classification**: Engineering Judgment & Code Inspection
- **Description**:
  The module exposes `output logic early_tail_err`, but it is initialized to `1'b0` and never set to `1'b1` under any operational condition.
  In `docs/architecture/FLEXNOC_V0.3.0_RTL_IMPACT_ANALYSIS.md:221`, the lock release condition is specified as:
  $$\text{output\_locked}[o] \land \text{egress\_handshake}[o] \land ((\text{flit\_type} == \text{FLIT\_TAIL}) \lor \text{early\_tail\_err})$$
  In the router architecture, `early_tail_err` is an **input** from the Ingress Port Controller (IPC) to the ORC, instructing the ORC to release its output reservation when an anomaly (such as `ANOM_01_EARLY_TAIL`) terminates a packet prematurely.
  In M2, defining `early_tail_err` as an output stub creates an interface mismatch that must be rectified before M3 router integration.
- **Remediation**:
  Clarify whether ORC should accept an input signal `ingress_abort` / `early_tail_err` from the IPC to trigger lock release, or remove the dead output port from ORC.

---

### Finding M2-TB-02: Incomplete Reset Coverage During Downstream Backpressure
- **Severity**: **LOW**
- **Location**: [tb_output_reservation_controller.sv:453-485](file:///C:/Users/User/Documents/Projects/FlexNoC/tb/unit/tb_output_reservation_controller.sv#L453-L485)
- **Classification**: Engineering Judgment
- **Description**:
  Test 10 validates reset application while a packet is actively flowing with `out_ready == 1`. It does not test applying reset when `out_ready == 0` (reset during stall) or when `hang_alert == 1` (reset under active watchdog alert).
- **Remediation**:
  Add a test step asserting `rst_n` while `hang_alert == 1` and `out_ready == 0`, confirming that `hang_alert`, `hang_timer`, and `output_locked` clear synchronously regardless of downstream backpressure.

---

### Finding M2-RTL-03: Combinational Grant Unmasked During Active Reset
- **Severity**: **LOW**
- **Location**: [output_reservation_controller.sv:122-147](file:///C:/Users/User/Documents/Projects/FlexNoC/rtl/arbitration/output_reservation_controller.sv#L122-L147), [round_robin_arbiter.sv:44-75](file:///C:/Users/User/Documents/Projects/FlexNoC/rtl/arbitration/round_robin_arbiter.sv#L44-L75)
- **Classification**: Proven Behavior
- **Description**:
  The combinational priority and grant logic in `round_robin_arbiter` is purely combinational and does not inspect `rst_n`. If an ingress asserts `req` with `flit_type = FLIT_HEAD` while `rst_n == 0`, `grant` and `grant_valid` will evaluate to `1` combinatorially during reset. Although no sequential state is latched, gating `out_valid = grant_valid && rst_n` provides cleaner system-level reset containment.

---

## 5. Protocol & Architecture Contract Compliance Matrix

| Protocol Requirement | Reference Spec | RTL Compliance | Verification Status | Notes |
| :--- | :--- | :---: | :---: | :--- |
| **1. Atomic HEAD Lock** | `PROTOCOL_CONTRACTS.md:74` | **COMPLIANT** | **VERIFIED** | Locks on `out_valid && out_ready && FLIT_HEAD`. |
| **2. Exclusive Ownership** | `PROTOCOL_CONTRACTS.md:76` | **COMPLIANT** | **VERIFIED** | Competing requests masked; zero interleaving. |
| **3. BODY/TAIL Legality** | `PROTOCOL_CONTRACTS.md:100` | **COMPLIANT** | **VERIFIED** | Only owner routed; orphan flits rejected when unlocked. |
| **4. TAIL Lock Release** | `PROTOCOL_CONTRACTS.md:120` | **COMPLIANT** | **VERIFIED** | Lock holds during stall; releases on accepted TAIL. |
| **5. Stalled Flit Stability** | `PROTOCOL_CONTRACTS.md:104` | **COMPLIANT** | **VERIFIED** | Grant and valid remain asserted when `out_ready=0`. |
| **6. Intra-Packet Bubbles** | `PROTOCOL_CONTRACTS.md:107` | **COMPLIANT** | **VERIFIED** | Output valid deasserts; lock held; no theft. |
| **7. SINGLE Flit Bypass** | `PROTOCOL_CONTRACTS.md:149` | **COMPLIANT** | **VERIFIED** | Zero persistent lock; advances priority pointer. |
| **8. Priority Rotation** | `PROTOCOL_CONTRACTS.md:120` | **NON-COMPLIANT** | **DEFECT PROVEN** | **Finding M2-RTL-01: Multi-flit packets freeze pointer.** |
| **9. Watchdog Hang Alert** | `MULTI_FLIT_SPEC:140` | **COMPLIANT** | **VERIFIED** | Fires at timeout; no auto-unlock; clears on progress. |
| **10. Synchronous Reset** | `PROTOCOL_CONTRACTS.md:175` | **COMPLIANT** | **VERIFIED** | Clears lock, owner, timer, alert. |
| **11. Length Arithmetic** | `INDEPENDENT_M1_REVIEW:210` | **COMPLIANT** | **VERIFIED** | `4'(pkt_len - 5'd1)` avoids unsigned underflow. |
| **12. Configurable Timeout** | `INDEPENDENT_M1_REVIEW:215` | **COMPLIANT** | **VERIFIED** | Per-instance override cleanly parameterized. |

---

## 6. Independent Validation Results

All validation suites were independently executed from the command line.

### Validation Log Summary

```
======================================================================
 FLEXNOC v0.3.0 M2 INDEPENDENT VALIDATION SUITE
======================================================================
 1. ORC Unit Testbench (iverilog + vvp)     : [PASS] (Exit Code: 0)
    - Total Tests: 167 | Passed: 167 | Failed: 0
 2. Framing Testbench (iverilog + vvp)      : [PASS] (Exit Code: 0)
    - Total Tests: 155 | Passed: 155 | Failed: 0
 3. Baseline v0.2.0 Regression (8 suites)   : [PASS] (Exit Code: 0)
    - Unit: input_fifo                      : [PASSED] (0.05s)
    - Unit: route_compute                   : [PASSED] (0.07s)
    - Unit: round_robin_arbiter             : [PASSED] (0.06s)
    - Unit: crossbar_switch                 : [PASSED] (0.09s)
    - Router: flexnoc_router (5-port)       : [PASSED] (0.05s)
    - Mesh: 2x2 Network (All-Pairs)         : [PASSED] (0.14s)
    - Mesh: 4x4 Network (16 Nodes)          : [PASSED] (1.15s)
    - Unit: scoreboard_fault_injection      : [PASSED] (0.07s)
 4. Verilator Whole-Tree RTL Lint           : [PASS] (Exit Code: 0)
    - 0 warnings, 0 errors
 5. Verilator Standalone ORC Lint           : [PASS] (Exit Code: 0)
    - 0 warnings, 0 errors
 6. Verilator Testbench Lint                : [PASS] (Exit Code: 0)
    - 0 warnings, 0 errors
 7. Yosys Synthesis & Latch Check           : [PASS] (Exit Code: 0)
    - Check pass: 0 problems reported
    - Zero latches inferred (all registers synthesized as DFFs)
 8. Git Diff Check (whitespace & headers)   : [PASS] (Exit Code: 0)
======================================================================
 ALL 8 GATES EXECUTED; ALL RETURNED EXIT CODE 0
======================================================================
```

---

## 7. Baseline Preservation & Scope Audit

A strict diff was executed against baseline commit `6d5de3c15e4b52dac5d94d8f861e882e79575347`:

```
$ git diff 6d5de3c15e4b52dac5d94d8f861e882e79575347..HEAD -- rtl/arbitration/round_robin_arbiter.sv rtl/router/flexnoc_router.sv rtl/network/mesh_top.sv rtl/fifo/input_fifo.sv rtl/switch/crossbar_switch.sv
(Zero output - perfect baseline preservation)
```

- `round_robin_arbiter.sv`: **Unmodified** (generic arbiter preserved).
- `flexnoc_router.sv`: **Unmodified** (M3 integration has not begun).
- `mesh_top.sv`: **Unmodified**.
- `input_fifo.sv`: **Unmodified**.
- `crossbar_switch.sv`: **Unmodified**.
- Repository is completely free of M3 code or premature router pipeline modifications.

---

## 8. Required Actions for Milestone M2 Approval

To transition Milestone M2 from **CHANGES REQUIRED** to **APPROVED**, execute the following remediation plan:

1. **Fix Priority Pointer Advance in ORC RTL**:
   - In `rtl/arbitration/output_reservation_controller.sv`, assert `arb_req[locked_owner]` during `FLIT_TAIL` so `round_robin_arbiter` generates `grant_valid == 1'b1` and `comb_grant_idx == locked_owner` on the `FLIT_TAIL` completion edge.
2. **Reconcile `early_tail_err` Interface**:
   - Clarify the port definition of `early_tail_err` to match its intended role in the router pipeline (input abort from IPC).
3. **Strengthen Unit Testbench**:
   - Update Section 3 in `tb/unit/tb_output_reservation_controller.sv` to run multi-round persistent contention across multiple complete packet cycles, verifying genuine round-robin rotation.
   - Add back-to-back packet tests proving that Port 0 cannot monopolize the egress when other ports contend.
   - Add reset-during-stall and reset-during-hang-alert test cases in Section 10.
4. **Re-run Validation Suite**:
   - Confirm all unit tests, lint checks, regression runs, and synthesis checks pass cleanly.

---

## 9. Conclusion

Milestone M2 represents high-quality RTL engineering: the watchdog timer, length encoding arithmetic, bubble handling, and lock exclusivity were implemented rigorously and passed rigorous formal and structural validation.

However, because the primary architectural role of the Output Reservation Controller is fair multi-port arbitration, the failure of the priority pointer to rotate after multi-flit packets represents a critical defect that must be corrected before M3.
