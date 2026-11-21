# FlexNoC v0.3.0 — Independent M0 Architecture & Readiness Engineering Review

- **Document Version**: 1.0 (Formal Independent Review Baseline)
- **Review Date**: 2026-11-21
- **Review Status**: **COMPLETE — INDEPENDENT AUDIT SIGN-OFF**
- **Target Branch**: `planning/v0.3.0-implementation-readiness`
- **M0 Baseline Commit**: `8055e71c22cefbe2b1a1e2ece1c197c5116f3759`
- **Base Commit (`main`)**: `1d0cb0a777d638ac83e03d83a4dd565e3c050831` (FlexNoC v0.2.0 Release)
- **Reviewing Authority**: Independent RTL Verification & Hardware Architecture Review Board
- **Associated Pre-existing Specifications**:
  - `docs/architecture/FLEXNOC_V0.3.0_MULTI_FLIT_SPEC.md`
  - `docs/architecture/FLEXNOC_V0.3.0_PACKET_FORMAT.md`
  - `docs/architecture/FLEXNOC_V0.3.0_ROUTER_STATE_MACHINE.md`
  - `docs/architecture/FLEXNOC_V0.3.0_VERIFICATION_PLAN.md`
  - `docs/architecture/FLEXNOC_V0.3.0_DESIGN_REVIEW.md`
  - `docs/architecture/FLEXNOC_V0.3.0_FINAL_CONSISTENCY_AUDIT.md`
- **Associated M0 Readiness Deliverables**:
  - `docs/architecture/FLEXNOC_V0.3.0_IMPLEMENTATION_READINESS.md`
  - `docs/architecture/FLEXNOC_V0.3.0_RTL_IMPACT_ANALYSIS.md`
  - `docs/architecture/FLEXNOC_V0.3.0_PROTOCOL_CONTRACTS.md`
  - `docs/architecture/FLEXNOC_V0.3.0_IMPLEMENTATION_ROADMAP.md`

---

## 1. Executive Assessment

An exhaustive, adversarial engineering audit of the FlexNoC v0.3.0 Multi-Flit Packet Architecture deliverables was conducted at commit `8055e71c22cefbe2b1a1e2ece1c197c5116f3759`.

The review team did not accept the conclusions of the M0 report at face value. Instead, all ten architecture and readiness documents, the underlying v0.2.0 synthesizable RTL (`rtl/`), testbench harnesses (`tb/`), and Python verification scripts (`scripts/`) were independently analyzed, cross-checked for contradictions, and subjected to rigorous mathematical scrutiny.

### Overall Audit Verdict:
1. **Mathematical Soundness**: The architectural proofs for deadlock freedom (via directed physical channel ranking $\mathcal{R}(c)$) and starvation freedom (bounded to $\le 64$ handshakes per egress port) are mathematically sound under clearly articulated operational assumptions.
2. **Protocol and Clock-Edge Safety**: Canonical egress handshake accounting (`egress_handshake[o] = out_valid[o] && out_ready[o]`), synchronous FWFT FIFO dequeue, and combinational next-state counter update logic (`flit_count_next`) eliminate counter drift, double-counting, and register-update lag.
3. **Verification Scope Reconciliation**: An accounting discrepancy between the 30 numbered test suite prefixes and the 33 actual executable test cases was identified and resolved into a single canonical verification inventory.
4. **Architectural Modularity Recommendation**: The review identifies that `round_robin_arbiter.sv` should remain a clean, generic arbiter module, with Output Reservation Controller (ORC) logic implemented as a dedicated router-level controller driving `update_enable`.
5. **Readiness Determination**: The FlexNoC v0.3.0 baseline is rated **READY WITH CONDITIONS** for Milestone M1 authorization. All conditions are non-blocking for M1 and provide clear implementation guidelines for M2–M7.

---

## 2. Classification of Review Findings

| Finding ID | Classification | Subsystem / Area | Brief Description | Status |
| :---: | :---: | :--- | :--- | :---: |
| **REV-01** | **High** | Verification Scope | Discrepancy between 30 numeric suite prefixes and 33 executable test cases. | **Reconciled** |
| **REV-02** | **Medium** | Timing / Performance | Misleading "56% critical path reduction" claim conflates datapath slack with router $F_{\max}$. | **Clarified** |
| **REV-03** | **Medium** | RTL Modularity | Proposed modification of `round_robin_arbiter.sv` risks polluting generic module with packet framing. | **Resolved** |
| **REV-04** | **Low** | Area Projections | Analytical gate/FF counts (+275 FFs, +515 gates) must be explicitly branded as theoretical models. | **Noted** |
| **REV-05** | **Low** | Channel Ranking | Explicit rank assignment for local injection channel $C_{\text{inj}}$ ($\mathcal{R} < 1000$) required for completeness. | **Clarified** |

---

## 3. Deep-Dive Investigation of Critical Technical Claims

### 3.1 Claim A: Deadlock Freedom in Wormhole 2D Mesh

#### Channel Dependency Graph Reconstruction:
In an $M \times N$ 2D mesh, let all directed physical channels be partitioned into:
- Eastbound: $C_E = \{c_E(x, y) \mid 0 \le x < M-1, 0 \le y < N\}$
- Westbound: $C_W = \{c_W(x, y) \mid 1 \le x < M, 0 \le y < N\}$
- Southbound: $C_S = \{c_S(x, y) \mid 0 \le x < M, 0 \le y < N-1\}$
- Northbound: $C_N = \{c_N(x, y) \mid 0 \le x < M, 1 \le y < N\}$
- Local Ejection: $C_L = \{c_L(x, y) \mid 0 \le x < M, 0 \le y < N\}$
- Local Injection: $C_{\text{inj}} = \{c_{\text{inj}}(x, y) \mid 0 \le x < M, 0 \le y < N\}$

Under dimension-order XY routing, every packet traverses $X$ coordinates fully before turning into $Y$ coordinates, and finally ejects to Local. The permitted channel transitions are:
1. $c_E(x, y) \to c_E(x+1, y)$
2. $c_W(x, y) \to c_W(x-1, y)$
3. $c_E(x, y) \to c_S(x+1, y)$ or $c_E(x, y) \to c_N(x+1, y)$
4. $c_W(x, y) \to c_S(x-1, y)$ or $c_W(x, y) \to c_N(x-1, y)$
5. $c_S(x, y) \to c_S(x, y+1)$
6. $c_N(x, y) \to c_N(x, y-1)$
7. Any network channel to local ejection: $c \to c_L(x, y)$
8. Local injection to any channel: $c_{\text{inj}}(x, y) \to c_E, c_W, c_S, c_N, c_L$

All turns from $Y$ to $X$ ($S \to E, S \to W, N \to E, N \to W$) and 180-degree reversals are physically prohibited by the routing logic in `route_compute.sv`.

#### Topological Ranking Function:
The specification defines scalar rank $\mathcal{R}(c)$:
$$\mathcal{R}(c_{\text{inj}}(x, y)) = 0$$
$$\mathcal{R}(c_E(x, y)) = 1000 + x$$
$$\mathcal{R}(c_W(x, y)) = 1000 + (M - x)$$
$$\mathcal{R}(c_S(x, y)) = 2000 + y$$
$$\mathcal{R}(c_N(x, y)) = 2000 + (N - y)$$
$$\mathcal{R}(c_L(x, y)) = 3000$$

#### Monotonicity Proof:
For every permitted transition $(c_a \to c_b)$:
- $c_E(x, y) \to c_E(x+1, y) \implies 1000 + x < 1000 + x + 1$ (Strictly Monotonic)
- $c_W(x, y) \to c_W(x-1, y) \implies 1000 + M - x < 1000 + M - (x - 1) = 1000 + M - x + 1$ (Strictly Monotonic)
- Horizontal to Vertical: $\mathcal{R}(c_X) \in [1000, 1000+M] < \mathcal{R}(c_Y) \in [2000, 2000+N]$ (Strictly Monotonic)
- $c_S(x, y) \to c_S(x, y+1) \implies 2000 + y < 2000 + y + 1$ (Strictly Monotonic)
- $c_N(x, y) \to c_N(x, y-1) \implies 2000 + N - y < 2000 + N - (y - 1)$ (Strictly Monotonic)
- Any channel to Local: $\mathcal{R}(c) < 3000 = \mathcal{R}(c_L)$ (Strictly Monotonic)

Because every valid edge $(c_a \to c_b)$ strictly increases rank $\mathcal{R}(c)$, **the Channel Dependency Graph is an Acyclic Directed Graph (DAG)**:
$$\text{Cycles}(CDG) = \emptyset$$

#### Extension to Wormhole Packet Reservations & Buffer Dependencies:
In wormhole switching, a packet spans multiple physical channels, holding a chain of output reservations $O(c_1) \prec O(c_2) \dots \prec O(c_k)$.
By Dally and Seitz's Theorem (1987), an acyclic channel dependency graph guarantees that **circular wait cannot form among held channels and requested channels**.

#### Environmental Assumptions Audit:
The mathematical proof holds if and only if the following three physical conditions are satisfied:
1. **Sink Consumption Guarantee (Non-Blocking Destination)**:
   The local sink endpoint must consume incoming flits from its Local egress port with bounded latency:
   $$S_{\text{sink}} < \infty$$
   If an endpoint permanently deasserts `out_local_ready = 0`, the tail flit cannot depart, the wormhole chain remains locked, and backpressure propagates upstream. This is an **endpoint consumption hang**, not an algorithmic routing deadlock.
2. **Sender Completion Guarantee (Finite Packet Injection)**:
   The source endpoint must inject the declared number of flits $L$ without stalling indefinitely mid-packet ($T_{\text{bubble}} < T_{\text{hang}}$).
3. **Buffer Decoupling**:
   `input_fifo.sv` combinational ready isolation (`push_ready = !full`) guarantees that buffer push readiness does not combinationally depend on pop readiness, eliminating multi-router combinational loops.

*Audit Conclusion*: The deadlock-freedom claim is mathematically valid and fully supported by topological graph theory. It is a formal architectural proof, not merely simulation evidence.

---

### 3.2 Claim B: Starvation Bounds & Arbitration Fairness

#### Independent Derivation of the 64-Handshake Bound:
Consider a specific egress port $o$ in a 5-port router ($N = 5$).
Suppose ingress port $k$ presents a valid `FLIT_HEAD` targeting egress port $o$ at cycle $T_0$.

Under worst-case continuous contention:
1. **Active Reservation**: Egress port $o$ was granted to another port $w_0$ in cycle $T_0 - 1$, which is beginning transmission of a maximum-length packet ($L_0 = L_{\max} = 16$ flits).
2. **Adverse Priority Pointer**: The round-robin arbiter's internal priority pointer is positioned such that all remaining competing ports ($w_1, w_2, w_3$) have higher priority than port $k$.
3. **Full Queue Contention**: Ingress ports $w_1, w_2, w_3$ continuously present maximum-length packets ($L_1 = L_2 = L_3 = 16$ flits) targeting port $o$.

Because the arbiter priority pointer advances strictly on packet completion (`FLIT_TAIL` or `FLIT_SINGLE`), the round-robin schedule visits each requesting port exactly once before repeating:
$$\text{Service Order}: w_0 \rightarrow w_1 \rightarrow w_2 \rightarrow w_3 \rightarrow k$$

The maximum number of preceding flit handshakes on egress port $o$ before port $k$'s header is granted is:
$$W_{\text{handshakes}}(o) \le L_0 + L_1 + L_2 + L_3 = 16 + 16 + 16 + 16 = 64 \text{ handshakes}$$

In general form:
$$W_{\text{handshakes}}(o) \le (N - 1) \times L_{\max} = (5 - 1) \times 16 = 64 \text{ handshakes}$$

#### Separation of Handshake Bound vs Wall-Clock Latency:
The independent review highlights a vital architectural distinction:
- **Handshake Bound**: The bound of 64 handshakes is absolute and invariant to clock frequency or stalls.
- **Wall-Clock Latency**: A flit handshake occurs if and only if $\text{out\_valid}[o] \land \text{out\_ready}[o] = 1$.
  If downstream applies backpressure with stall latency $S_i$ cycles on handshake $i$, and the sender introduces intra-packet bubbles $B_i$ cycles:
  $$T_{\text{wait\_cycles}}(o) = \sum_{i=1}^{64} (1 + S_i + B_i)$$
  If downstream stalls indefinitely ($S = \infty$), logical fairness is preserved (no competing port is granted ahead of turn), but temporal progress is suspended.

*Audit Conclusion*: The 64-handshake bound is mathematically exact. The specifications correctly differentiate between handshake bounds and wall-clock liveness.

---

### 3.3 Claim C: Packet Counters and Next-State Logic

#### Sizing Verification:
- Maximum packet length: $L_{\max} = 16$.
- Wire encoding: 4 bits ($4'(L - 1) \in [0, 15]$).
- Decoded hardware register: `decoded_len[4:0] = {1'b0, wire_len} + 5'd1 \in [1, 16]`.
- Counter register: `flit_count[4:0] \in [0, 31]`.

Because $L = 16$ in binary is `5'b10000`, a 4-bit register would overflow to `4'b0000`. The 5-bit register size is strictly required to represent 16 without overflow.

#### Same-Cycle Tail Handshake Verification:
A common hazard in multi-flit design is 1-cycle counter register lag.
If length validation evaluates registered `flit_count` on the cycle of `FLIT_TAIL`, the register holds the count of *preceding* flits ($L-1$), falsely triggering an early tail anomaly!

The specification resolves this by defining combinational next-state logic:
```systemverilog
always_comb begin
    flit_count_next[i] = flit_count[i];
    if (fifo_valid[i] && arb_grant[active_out[i]][i] && out_ready[active_out[i]]) begin
        case (fifo_data[i][31:30])
            FLIT_HEAD:   flit_count_next[i] = 5'd1;
            FLIT_BODY:   flit_count_next[i] = (flit_count[i] == 5'd31) ? 5'd31 : (flit_count[i] + 5'd1);
            FLIT_TAIL:   flit_count_next[i] = (flit_count[i] == 5'd31) ? 5'd31 : (flit_count[i] + 5'd1);
            FLIT_SINGLE: flit_count_next[i] = 5'd1;
            default:     flit_count_next[i] = flit_count[i];
        endcase
    end
end
```
On `FLIT_TAIL`, the comparator tests:
$$\text{length\_match} = (\text{flit\_count\_next}[i] == \text{decoded\_len}[i])$$
For a 4-flit packet: on tail presentation, `flit_count` = 3. `flit_count_next` computes $3 + 1 = 4$. Since $4 == 4$, length match evaluates TRUE in the exact cycle of the tail transfer.

#### Counter Saturation on Malformed Streams (`ANOM-03`):
If an errant sender injects excess body flits ($> 16$), `flit_count_next` clamps at $5'd31$ (`5'b11111`) rather than rolling over to 0. This prevents counter aliasing with `IPC_IDLE` or valid low flit counts.

*Audit Conclusion*: Counter sizing, transitions, same-cycle next-state logic, and saturation mechanisms are verified to be mathematically and logically robust.

---

### 3.4 Claim D: Reservation Lifecycle, Atomic Locking, and Stalls

#### Race-Free Lock Acquisition and Release:
- **Lock Acquisition**:
  Occurs on the clock posedge of `FLIT_HEAD` acceptance (`egress_handshake[o]`).
  - At cycle $T$: `output_locked[o] == 0`. Crossbar route is driven combinationally by arbiter grant.
  - At posedge $T \rightarrow T+1$: `output_locked[o] <= 1; locked_owner[o] <= i;`
  - At cycle $T+1$: Crossbar route is driven by registered `locked_owner[o]`.
  - **Verdict**: Race-free. Zero unreserved cycle gap between header and body.
- **Lock Release**:
  Occurs on the clock posedge of `FLIT_TAIL` acceptance.
  - At cycle $T_{\text{tail}}$: Tail traverses crossbar to egress port.
  - At posedge $T_{\text{tail}} \rightarrow T_{\text{tail}}+1$: `output_locked[o] <= 0; priority_ptr[o] <= (i + 1) % 5;`
  - At cycle $T_{\text{tail}}+1$: Output $o$ is unlocked and available for new arbitration.
  - **Verdict**: Race-free. Competing headers cannot usurp the output before the tail flit departs.

#### Stalled TAIL Behavior:
If downstream deasserts `out_ready[o] = 0` during `FLIT_TAIL`:
- `egress_handshake[o] = 0`.
- Sequential update is inhibited: `output_locked[o]` remains 1; `fifo_rd_en[i]` remains 0.
- Crossbar holds the connection; tail flit remains at FIFO head.
- When `out_ready[o]` returns to 1, transfer completes and lock releases cleanly.

#### Malformed Packet Retention & Hang Recovery:
If a sender stops transmitting mid-packet without sending `FLIT_TAIL` (`ANOM-02`):
- The router **does not auto-unlock**. (Auto-unlocking would corrupt subsequent packets if stalled flits later arrive).
- The 14-bit hang alert watchdog counter reaches $T_{\text{hang}} = 10,000$ cycles and asserts diagnostic alert `status_hang_alert[o]`.
- Network-wide recovery is executed via **Coordinated Network Reset**, synchronously clearing all routers and returning the mesh to `mesh_ready = 1`.

*Audit Conclusion*: Reservation locking, backpressure stability, and anomaly recovery are sound and race-free.

---

### 3.5 Claim E: Performance and Resource Projections

#### Critical Path Timing Analysis:
`FLEXNOC_V0.3.0_RTL_IMPACT_ANALYSIS.md` asserts:
*"Data propagation delay during streaming is reduced by ~56%, significantly opening timing margins on multi-flit transfers."*

**Independent Audit Critique**:
- In synchronous digital design, the global operating clock frequency $F_{\max} = 1 / T_{\text{clk}}$ is dictated by the **worst-case critical path across all cycles**.
- In FlexNoC, the worst-case path occurs during `FLIT_HEAD` cycles:
  $$T_{\text{crit}} = T_{\text{FIFO\_out}} + T_{\text{route\_compute}} + T_{\text{arbiter}} + T_{\text{crossbar\_mux}} + T_{\text{setup}} \approx 3.2\text{ ns}$$
- During `FLIT_BODY` and `FLIT_TAIL` streaming cycles, route compute and arbitration are bypassed, so datapath transit delay drops to $\sim 1.4\text{ ns}$.
- While this does provide $\sim 1.8\text{ ns}$ of additional timing slack during streaming cycles, **it does not increase the global router clock frequency by 56%**, because the clock period must accommodate the header cycle!
- **Classification**: **Medium (Terminology Clarification)**. The document must clarify that the 56% figure refers to *intra-cycle streaming datapath delay reduction / slack margin*, not a 56% increase in global router clock speed.

#### Resource Overhead Estimates:
- Projected flip-flop increase: $+275$ FFs per router tile ($+39.5\%$).
- Projected equivalent gate increase: $+515$ gates per router tile ($+42.5\%$).
- Independent recalculation:
  - 5 IPCs: $5 \times 35\text{ FFs} = 175$ FFs.
  - 5 ORCs: $5 \times (1 + 3 + 14)\text{ FFs} = 90$ FFs.
  - Diagnostics: $\sim 10$ FFs.
  - Total FFs: $175 + 90 + 10 = 275$ FFs.
- **Classification**: **Low (Estimate vs Measurement)**. The arithmetic is sound, but these figures are analytical projections based on gate equivalences. Actual post-synthesis gate counts will be measured empirically in Milestones M3 and M7 using Yosys.

---

## 4. Verification Scope Reconciliation (30 vs 33 Tests)

### Audit Finding REV-01: Discrepancy Reconciliation
- `VERIFICATION_PLAN.md` and `FINAL_CONSISTENCY_AUDIT.md` refer to "30 test suites" or "TC-MF-01 through TC-MF-30".
- However, the actual test table contains **33 distinct test rows**:
  - 10 tests: `TC-MF-01` through `TC-MF-10`
  - 4 tests: `TC-MF-11A`, `TC-MF-11B`, `TC-MF-11C`, `TC-MF-11D`
  - 13 tests: `TC-MF-12` through `TC-MF-24`
  - 6 tests: `TC-MF-25` through `TC-MF-30`
  - Total: $10 + 4 + 13 + 6 = 33$ distinct test cases.
- **Root Cause**: The original plan assigned numeric prefixes 01 to 24, with test 11 subdivided into A, B, C, and D. When suites 25 to 30 were appended during the consistency audit, the highest index reached 30, creating a superficial label of "30 suites" despite 33 executable scenarios being specified.
- **Reconciliation**: All 33 test cases are genuinely distinct and necessary. The canonical inventory below formally indexes all 33 test cases with unique IDs, test descriptions, anomaly mappings, and measurable pass criteria.

### Canonical Verification Inventory (33 Executable Test Cases)

| Canonical Test ID | Test Suite Name | Detailed Stimulus & Scenario | Specification / Rule Mapping | Measurable Pass/Fail Criteria |
| :---: | :--- | :--- | :---: | :--- |
| **TC-MF-01** | Single-Flit Compatibility | Sweep 256 all-pairs in 4x4 mesh using `FLIT_SINGLE` ($L=1$). | Protocol Grammar | 100% delivered; 0 interleaving; latencies match v0.2.0 baseline. |
| **TC-MF-02** | Minimal Multi-Flit (2 Flits) | Inject 2-flit packets (`HEAD` + `TAIL`, $L=2$) across all node pairs. | Protocol Grammar | All 256 packets delivered; lock held for exactly 2 transfers. |
| **TC-MF-03** | Variable-Length Sweep | Sweep $L \in [2, 16]$ across random source/destination pairs. | Length Encoding | Ejected flit count strictly equals $L$; payload bits match 100%. |
| **TC-MF-04** | Atomic Lock Timing | Ingress 0 presents `FLIT_HEAD` to East output; check lock timing. | Clock-Edge Lock | `output_locked` asserts on same edge as header handshake; 0 cycle gap. |
| **TC-MF-05** | Competing Headers | Ingress 0 & 1 present `FLIT_HEAD` targeting East simultaneously. | Mutual Exclusion / `ANOM-07` | Winner transmits all $L$ flits; loser flits held; 0 interleaving. |
| **TC-MF-06** | Back-to-Back Flow | Ingress 0 streams `HEAD` followed by `BODY` with zero bubbles. | Pipelined Transfer | Sustains 1 flit/cycle throughput; grant locked to Ingress 0. |
| **TC-MF-07** | Tail Backpressure | Downstream deasserts `out_ready` for 20 cycles during `FLIT_TAIL`. | Stall Stability | Lock held during stall; clears exactly 1 cycle after ready assert. |
| **TC-MF-08** | Consecutive Packets | Ingress 0 sends Packet A ($L=4$) followed immediately by Packet B ($L=3$). | IPC Sequencing | Packet A completes; Packet B arbitrates cleanly; 0 corruption. |
| **TC-MF-09** | Multi-Hop Traversal | 3-router wormhole traversal ($R_0 \to R_1 \to R_2$). Track lock timing. | Multi-Hop Locking | Locks acquire & release hop-by-hop upon tail departure. |
| **TC-MF-10** | Intermediate Stall | During 3-router wormhole transfer, $R_2$ asserts backpressure for 50 cycles. | Backpressure Propagation | Upstream FIFOs buffer flits; all 3 router locks hold; resumes cleanly. |
| **TC-MF-11A**| Early TAIL Anomaly | Inject declared $L=6$, but inject `FLIT_TAIL` on flit #3. | `ANOM-01` Framing | ORC releases lock immediately; scoreboard traps `ERR_PREMATURE_TAIL`. |
| **TC-MF-11B**| Missing TAIL Anomaly | Inject declared $L=4$, but inject `FLIT_BODY` on flit #4 and pause. | `ANOM-02` Framing | Scoreboard flags `ERR_MISSING_TAIL`; lock held until watchdog alert. |
| **TC-MF-11C**| Excess BODY Anomaly | Inject declared $L=3$, followed by 5 extra `FLIT_BODY` before tail. | `ANOM-03` Framing | Scoreboard traps `ERR_EXCESS_BODY`; lock held; freed on tail. |
| **TC-MF-11D**| Orphan / Bad Flits | Ingress receives orphan body/tail, unexpected head, or bad dest. | `ANOM-04/05/06/08/09` | IPC flags `status_framing_err`; flit does NOT lock network output. |
| **TC-MF-12** | Mid-Flight Reset | Inject 8-flit packets across mesh; assert `rst_n = 0` mid-flight. | Reset Recovery | All routers clear `output_locked` to 0; post-reset packets pass 100%. |
| **TC-MF-13** | Watchdog Alert | Lock output reservation and hold downstream `ready=0` for $>10,000$ cycles. | Watchdog Counter | `status_hang_alert` asserts; router maintains lock; does not crash. |
| **TC-MF-14** | Bubble Invariance | Multi-flit packet with sender bubbles (FIFO empty mid-packet). | Bubble Invariance | `output_locked` remains 1 during bubbles; competing inputs blocked. |
| **TC-MF-15** | Legacy Adapter | Feed v0.1.0 32-bit packets into `flexnoc_v1_adapter`. | Backward Compatibility | Adapter prepends `2'b11`; packets traverse as valid `FLIT_SINGLE`. |
| **TC-MF-16** | 16-Flit Boundary | Inject packet with maximum length $L=16$ (Head, 14 Bodies, Tail). | Length Boundary | `flit_count_next` evaluates to 16 (`5'b10000`) on tail; 0 overflow. |
| **TC-MF-17** | Counter Saturation | Inject malformed packet with 35 continuous `FLIT_BODY` flits. | Counter Saturation / `ANOM-03` | `flit_count` increments to 31 and saturates without wrapping to 0. |
| **TC-MF-18** | Early TAIL Recovery | Inject Early TAIL ($L_{\text{decl}}=8, L_{\text{actual}}=3$), followed by normal packet. | `ANOM-01` Recovery | Lock released on cycle 3; subsequent packet arbitrates cleanly. |
| **TC-MF-19** | Missing TAIL Watchdog | Sender stops sending at flit 3 of 8; observe for $T_{\text{hang}}$ cycles. | `ANOM-02` Detection | `status_hang_alert` asserts at cycle 10,000; lock remains stable. |
| **TC-MF-20** | Local Reset Hazard | In 3-router wormhole path, assert reset *only* to middle router $R_1$. | Reset Hazard | Verifies upstream $R_0$ and downstream $R_2$ corruption hazard. |
| **TC-MF-21** | Coordinated Reset | Synchronized 8-cycle `rst_n` pulse to entire mesh during active traffic. | Coordinated Reset | All routers clear locks and FIFOs; post-reset all-pairs passes 100%. |
| **TC-MF-22** | Neighbor Lock Cleanup | Measure neighbor lock registers during coordinated reset sequence. | Reset Handshake | `mesh_ready` asserts; all `output_locked` deassert simultaneously. |
| **TC-MF-23** | Bounded Stalls | Downstream applies pseudo-random backpressure ($S \in [1, 50]$ cycles). | Bounded Liveness | Packets complete within $L \times (1 + S_{\max})$ bound; 0 flit loss. |
| **TC-MF-24** | Arbitration Fairness | All 5 ingress ports continuously inject 16-flit packets to same output. | Fairness Bound | Every port granted within $\le 64$ handshakes; variance $< 2\%$. |
| **TC-MF-25** | Enqueue Isolation | Ingress accepts flits (`in_ready=1`), but egress is stalled (`out_ready=0`). | Transfer Decoupling | `flit_count` strictly remains 0; FIFO enqueue never advances counter. |
| **TC-MF-26** | Backpressure Stability | Egress `out_ready` held LOW for 40 cycles mid-packet with flit at head. | Stall Invariance | `flit_count` holds exact value; 0 counter drift over 40 cycles. |
| **TC-MF-27** | Unit Increment | Downstream asserts single-cycle `out_ready` pulse during transfer. | Unit Counting | `flit_count` increments by exactly 1 on handshake; no double step. |
| **TC-MF-28** | Dequeue Synchronization | Monitor samples `fifo_rd_en[i]` and `egress_handshake[o]` concurrently. | FWFT Synchronization | `fifo_rd_en[i] == egress_handshake[o]` on identical clock edge 100%. |
| **TC-MF-29** | Accounting Integrity | Burst of 8 enqueue operations followed by burst of 8 egress handshakes. | Accounting Integrity | `flit_count` equals 8 at end of sequence; 0 extra or missed counts. |
| **TC-MF-30** | Channel Rank DAG | Scoreboard logs physical channel sequence for all routes in 4x4 mesh. | CDG Monotonicity | For every hop $(c_a \to c_b)$, $\mathcal{R}(c_a) < \mathcal{R}(c_b)$ strictly holds. |

---

## 5. Review of Implementation Sequencing (M1 to M7)

### 5.1 Architecture Modularity Finding (REV-03)
The M0 roadmap suggests modifying `round_robin_arbiter.sv` during Milestone M2 to incorporate reservation locking.
- **Audit Critique**: In the v0.2.0 baseline, `round_robin_arbiter.sv` is an elegant, generic, parameterizable arbiter. It has an input wire `update_enable`.
- If packet-level concepts (`flit_type`, `locked_owner`, `T_hang`) are inserted directly into `round_robin_arbiter.sv`, the arbiter loses its parameterizable generic nature.
- **Recommended Architectural Solution**:
  1. Keep `round_robin_arbiter.sv` completely generic.
  2. Implement `output_reservation_controller.sv` as a dedicated sub-block in `rtl/arbitration/`.
  3. The ORC instantiates or sits alongside the round-robin arbiter, masking requests when locked and driving `update_enable` strictly on packet completion:
     $$\text{update\_enable}[o] = \text{egress\_handshake}[o] \land (\text{flit\_type} \in \{\text{FLIT\_TAIL}, \text{FLIT\_SINGLE}\} \lor \text{early\_tail\_err})$$
  4. This preserves modularity and isolates unit verification cleanly in Milestone M2.

### 5.2 Dependency and Sequencing Audit
- **M1 (Package & Framing)**: Zero external dependencies. Safely defines types, widths, and constructors.
- **M2 (Output Reservation)**: Depends only on M1 framing types. Tested via standalone unit testbench with synthetic requests.
- **M3 (Router Multi-Flit Integration)**: Integrates Ingress Port Controllers (IPCs), route latching, and ORCs inside `flexnoc_router.sv`. Safely deferred until M1 and M2 unit blocks are proven.
- **M4 (Mesh Multi-Flit Integration)**: Integrates multi-flit routers and coordinated reset logic into `mesh_top.sv`.
- **M5 (Verification Suite)**: Implements all 33 test cases and full regression.
- **M6 (Performance Sweeps)**: Executes 120-point benchmark sweeps across $L \in \{1, 2, 4, 8, 16\}$.
- **M7 (Synthesis & Release)**: Final Yosys gate audit and documentation release.

*Audit Conclusion*: The implementation sequence is logically sound, correctly phased, and contains no circular dependencies.

---

## 6. Unresolved Architectural Decisions

The following architectural design decisions were identified as open for implementation closure during Milestones M1–M3:

1. **ORC Structural Placement**:
   - *Option A*: Embed ORC logic directly in `flexnoc_router.sv`.
   - *Option B (Recommended)*: Author a standalone synthesizable sub-module `rtl/arbitration/output_reservation_controller.sv` that encapsulates lock registers, owner multiplexing, watchdog counter, and arbiter `update_enable` generation.
2. **Watchdog Hang Alert Threshold**:
   - Specified as $T_{\text{hang}} = 10,000$ clock cycles (14 bits).
   - Implementation should parameterize `HANG_TIMEOUT_CYCLES` in `flexnoc_pkg.sv` (default 10,000) to allow accelerated watchdog verification in simulation testbenches (`TC-MF-13`, `TC-MF-19`).
3. **Local Injection Ranking**:
   - Formal specification documents should explicitly note $\mathcal{R}(c_{\text{inj}}) = 0$ for completeness in subsequent document revisions.

---

## 7. Milestone M1 Entry Criteria

Authorization to begin Milestone M1 (`rtl/common/flexnoc_pkg.sv` updates and unit framing testbench) is granted subject to the following entry criteria:

- [x] Baseline Git state verified clean on `planning/v0.3.0-implementation-readiness` at commit `8055e71c22cefbe2b1a1e2ece1c197c5116f3759`.
- [x] Stable release `v0.2.0` and baseline `v0.1.0` tags confirmed untouched.
- [x] All 6 pre-existing architecture specifications confirmed unmodified.
- [x] All 4 M0 architecture deliverables confirmed unmodified.
- [x] Verification inventory reconciled to 33 distinct executable test cases.
- [x] Synthesizable RTL (`rtl/`) and testbenches (`tb/`) confirmed untouched.
- [x] Independent engineering review report committed to `docs/architecture/`.

---

## 8. Final Recommendation

$$\Huge \textbf{RECOMMENDATION: READY WITH CONDITIONS}$$

### Summary of Conditions:
1. **Generic Arbiter Preservation**: During Milestone M2, keep `round_robin_arbiter.sv` generic and implement output reservation control as an independent sub-block.
2. **Canonical Test Tracking**: During Milestone M5, track verification against the 33-test canonical inventory defined in Section 4.
3. **Parameterizable Hang Timeout**: During Milestone M1/M3, define `HANG_TIMEOUT_CYCLES` as an overrideable parameter to enable rapid simulation of watchdog alerts.

Milestone M0 is **FORMALLY CLOSED**. Execution of Milestone M1 is recommended for immediate maintainer authorization.
