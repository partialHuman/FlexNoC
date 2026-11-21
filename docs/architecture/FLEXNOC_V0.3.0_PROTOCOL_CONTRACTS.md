# FlexNoC v0.3.0 — Behavioral Protocol Contracts & Timing Verification Specifications

- **Document Version**: 1.0 (Implementation Readiness Baseline)
- **Status**: **APPROVED FORMAL PROTOCOL CONTRACTS**
- **Milestone**: M0 (Readiness Audit & Plan Freeze)
- **Target Release**: FlexNoC v0.3.0
- **Base Commit**: `1d0cb0a777d638ac83e03d83a4dd565e3c050831` (v0.2.0 Baseline)
- **Branch**: `planning/v0.3.0-implementation-readiness`
- **Associated Documents**:
  - `docs/architecture/FLEXNOC_V0.3.0_MULTI_FLIT_SPEC.md`
  - `docs/architecture/FLEXNOC_V0.3.0_PACKET_FORMAT.md`
  - `docs/architecture/FLEXNOC_V0.3.0_ROUTER_STATE_MACHINE.md`
  - `docs/architecture/FLEXNOC_V0.3.0_IMPLEMENTATION_READINESS.md`
  - `docs/architecture/FLEXNOC_V0.3.0_RTL_IMPACT_ANALYSIS.md`
  - `docs/architecture/FLEXNOC_V0.3.0_IMPLEMENTATION_ROADMAP.md`

---

## 1. Overview & Formal Contract Framework

This document establishes the binding cycle-accurate behavioral contracts for the **FlexNoC v0.3.0 multi-flit wormhole switching protocol**. Each contract defines the exact pre-conditions, input triggers, cycle-by-cycle signal sequences, state updates, post-conditions, and mathematical invariants governing router hardware and verification scoreboards.

### Contract Format Standard:
Every scenario is specified with:
- **Identifier**: `CTR-xx` (Contracts 01 through 12).
- **Formal Invariant**: Mathematical boolean statement required to hold across all cycles.
- **Pre-Conditions**: Required hardware state prior to event trigger.
- **Trigger**: Dynamic signal transition initiating the behavior.
- **Cycle-Accurate Signal Sequence**: Detailed ASCII timing diagram or cycle trace.
- **Hardware State Updates**: Sequential register transitions at `posedge clk`.
- **Post-Conditions**: Resulting architectural state following completion.

---

## 2. Behavioral Protocol Contracts

### 2.1 Contract 01: Packet Acceptance and FIFO Ingress (`CTR-01`)
- **Objective**: Flits arriving from an upstream link enter the ingress FIFO without affecting forwarding counters or crossbar reservations.
- **Formal Invariant**:
  $$\text{in\_valid}[i] \land \text{in\_ready}[i] \implies (\text{mem}[\text{wr\_ptr}] \le \text{in\_data}[i]) \land (\Delta \text{flit\_count}[i] == 0) \land (\Delta \text{output\_locked} == 0)$$
- **Pre-Conditions**: `in_ready[i] == 1` (`fifo_count[i] < DEPTH`).
- **Trigger**: Upstream asserts `in_valid[i] = 1`.
- **Cycle-Accurate Timing**:
  ```
  Cycle:          T0       T1       T2
  clk:         ___/¯¯¯\___/¯¯¯\___/¯¯¯\___
  in_valid:    ____/¯¯¯¯¯¯¯\_______________
  in_data:     ====< FLIT0 >===============
  in_ready:    ¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯
  wr_ptr:      ---<   0   >---<   1   >----
  fifo_count:  ---<   0   >---<   1   >----
  flit_count:  ---<   0   >---<   0   >----  (INVARIANT: Counter unchanged!)
  ```
- **Actions at `posedge clk` (T0 $\rightarrow$ T1)**:
  - `mem[wr_ptr] <= in_data[i]`
  - `wr_ptr <= wr_ptr + 1`
  - `fifo_count <= fifo_count + 1`
- **Post-Conditions**: Flit stored in FIFO; `pop_valid[i] = 1` asserted combinational via FWFT.

---

### 2.2 Contract 02: Header Flit Processing and Output Arbitration (`CTR-02`)
- **Objective**: `FLIT_HEAD` at FIFO head computes route, requests target egress port, wins arbitration, and acquires atomic reservation.
- **Formal Invariant**:
  $$\text{egress\_handshake}[o] \land (\text{type} == \text{FLIT\_HEAD}) \implies (\text{output\_locked}[o] \le 1) \land (\text{locked\_owner}[o] \le i) \land (\text{flit\_count}[i] \le 1)$$
- **Pre-Conditions**: `fifo_valid[i] == 1`, `fifo_data[i][31:30] == FLIT_HEAD`, `output_locked[o] == 0`.
- **Trigger**: Arbiter evaluates `arb_req[o][i]` and grants input $i$; downstream asserts `out_ready[o] = 1`.
- **Cycle-Accurate Timing**:
  ```
  Cycle:              T0       T1       T2
  clk:             ___/¯¯¯\___/¯¯¯\___/¯¯¯\___
  fifo_data[i]:    ===<  HEAD  >===<  BODY1 >===
  rc_req[i]:       ---< Port E >----------------
  arb_grant[o][i]: ___/¯¯¯¯¯¯¯¯\________________
  out_valid[o]:    ___/¯¯¯¯¯¯¯¯\________________
  out_ready[o]:    ¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯
  output_locked[o]:____________/¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯  (Atomic lock acquired!)
  locked_owner[o]: ------------<   i   >--------
  flit_count[i]:   ---<   0   >---<   1   >-----
  priority_ptr[o]: ---<   0   >---<   0   >-----  (INVARIANT: Pointer holds!)
  ```
- **Actions at `posedge clk` (T0 $\rightarrow$ T1)**:
  - `output_locked[o] <= 1'b1`
  - `locked_owner[o] <= i`
  - `flit_count[i] <= 5'd1`
  - `decoded_len[i] <= {1'b0, fifo_data[i][13:10]} + 5'd1`
  - `ipc_state[i] <= IPC_BODY`
  - `fifo_rd_en[i] <= 1'b1` (dequeues HEAD from FWFT FIFO)
- **Post-Conditions**: Output $o$ locked to input $i$; competing requests masked.

---

### 2.3 Contract 03: Body Flit Forwarding Along Locked Paths (`CTR-03`)
- **Objective**: Intermediate `FLIT_BODY` flits stream through the crossbar with zero re-arbitration latency.
- **Formal Invariant**:
  $$\text{output\_locked}[o] \land (\text{locked\_owner}[o] == i) \implies (\text{grant}[o] == (5'\text{b1} \ll i)) \land (\text{out\_data}[o] == \text{fifo\_data}[i])$$
- **Pre-Conditions**: `output_locked[o] == 1`, `locked_owner[o] == i`, `ipc_state[i] == IPC_BODY`.
- **Trigger**: `fifo_valid[i] == 1` with `type == FLIT_BODY`; downstream `out_ready[o] == 1`.
- **Cycle-Accurate Timing**:
  ```
  Cycle:              T1       T2       T3
  clk:             ___/¯¯¯\___/¯¯¯\___/¯¯¯\___
  fifo_data[i]:    ===<  BODY1 >===<  BODY2 >===
  output_locked[o]:¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯  (Held continuously)
  out_valid[o]:    ¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯
  out_ready[o]:    ¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯
  flit_count[i]:   ---<   1   >---<   2   >-----
  flit_count_next: ---<   2   >---<   3   >-----
  ```
- **Actions at `posedge clk`**:
  - `flit_count[i] <= flit_count_next[i]`
  - `fifo_rd_en[i] <= 1'b1` (dequeues current body flit)
- **Post-Conditions**: Path remains reserved; counter accurately tracks transmitted flit count.

---

### 2.4 Contract 04: Tail Flit Processing and Reservation Release (`CTR-04`)
- **Objective**: `FLIT_TAIL` completes the packet, performs same-cycle length verification, releases the crossbar reservation, and advances the round-robin arbiter pointer.
- **Formal Invariant**:
  $$\text{egress\_handshake}[o] \land (\text{type} == \text{FLIT\_TAIL}) \implies (\text{output\_locked}[o] \le 0) \land (\text{priority\_ptr}[o] \le (i+1)\%5) \land (\text{ipc\_state}[i] \le \text{IPC\_IDLE})$$
- **Pre-Conditions**: `output_locked[o] == 1`, `locked_owner[o] == i`, `fifo_data[i][31:30] == FLIT_TAIL`.
- **Trigger**: Downstream asserts `out_ready[o] = 1` during tail presentation.
- **Cycle-Accurate Timing**:
  ```
  Cycle:              Tn       Tn+1
  clk:             ___/¯¯¯\___/¯¯¯\___
  fifo_data[i]:    ===<  TAIL  >===<  IDLE  >===
  flit_count[i]:   ---<  L-1  >---<   0   >-----
  flit_count_next: ---<   L   >-----------------
  decoded_len[i]:  ---<   L   >-----------------
  length_match:    ___/¯¯¯¯¯¯¯\_________________  (Evaluated same-cycle!)
  output_locked[o]:¯¯¯¯¯¯¯¯¯¯¯\_________________  (Lock released at edge)
  priority_ptr[o]: ---<   i   >---< (i+1)%5 >---  (Pointer advances!)
  ipc_state[i]:    ---<  BODY >---<  IDLE >-----
  ```
- **Actions at `posedge clk` (Tn $\rightarrow$ Tn+1)**:
  - `output_locked[o] <= 1'b0`
  - `locked_owner[o] <= 3'd0`
  - `priority_ptr[o] <= (i + 1'b1) % 5`
  - `flit_count[i] <= 5'd0`
  - `ipc_state[i] <= IPC_IDLE`
- **Post-Conditions**: Output $o$ returned to free arbitration pool; zero unreserved cycle gap for next request.

---

### 2.5 Contract 05: Single-Flit Autonomous Packet Handling (`CTR-05`)
- **Objective**: `FLIT_SINGLE` traverses the crossbar in a single cycle without asserting persistent output locks.
- **Formal Invariant**:
  $$\text{egress\_handshake}[o] \land (\text{type} == \text{FLIT\_SINGLE}) \implies (\text{output\_locked}[o] \text{ remains } 0) \land (\text{priority\_ptr}[o] \le (i+1)\%5)$$
- **Pre-Conditions**: `output_locked[o] == 0`, `fifo_data[i][31:30] == FLIT_SINGLE`.
- **Trigger**: Arbiter grants input $i$; downstream `out_ready[o] == 1`.
- **Cycle-Accurate Timing**:
  ```
  Cycle:              T0       T1
  clk:             ___/¯¯¯\___/¯¯¯\___
  fifo_data[i]:    ===< SINGLE >===<  IDLE  >===
  arb_grant[o][i]: ___/¯¯¯¯¯¯¯\________________
  output_locked[o]:_____________________________  (INVARIANT: Stays 0!)
  priority_ptr[o]: ---<   i   >---< (i+1)%5 >---  (Advances immediately)
  ipc_state[i]:    ---<  IDLE >---<  IDLE >-----
  ```
- **Actions at `posedge clk`**:
  - `output_locked[o] <= 1'b0` (no lock acquired)
  - `priority_ptr[o] <= (i + 1'b1) % 5`
  - `fifo_rd_en[i] <= 1'b1`
- **Post-Conditions**: Packet successfully forwarded; arbiter advances cleanly.

---

### 2.6 Contract 06: Invalid Framing Sequences Handling (`CTR-06`)
- **Objective**: Traps orphaned body flits (`ANOM-04`), orphaned tail flits (`ANOM-05`), and unexpected header flits (`ANOM-06`).
- **Formal Invariants**:
  $$(\text{ipc\_state}[i] == \text{IPC\_IDLE}) \land (\text{type} \in \{\text{FLIT\_BODY}, \text{FLIT\_TAIL}\}) \implies (\text{fifo\_rd\_en}[i] == 0) \land (\text{status\_framing\_err}[i] \le 1)$$
  $$(\text{ipc\_state}[i] == \text{IPC\_BODY}) \land (\text{type} == \text{FLIT\_HEAD}) \implies (\text{fifo\_rd\_en}[i] == 0) \land (\text{status\_framing\_err}[i] \le 1)$$
- **Pre-Conditions**: Router operating in normal state.
- **Trigger**: Ingress presents malformed flit sequence.
- **Hardware Response**:
  1. `fifo_rd_en[i]` is inhibited (malformed flit is not popped onto crossbar).
  2. No output reservation lock is acquired on network ports.
  3. `status_framing_err[i]` is asserted sticky.
  4. IPC transitions to `IPC_ERROR`.
- **Post-Conditions**: Corrupt flits blocked from propagating across mesh; channel held until reset.

---

### 2.7 Contract 07: Packet Length Mismatch Handling (`CTR-07`)
- **Objective**: Handles early tail (`ANOM-01`) and excess body flits (`ANOM-03`) safely.
- **Sub-Contract 07A (Early TAIL)**:
  - Trigger: `FLIT_TAIL` accepted when `flit_count_next < decoded_len`.
  - Action: Lock is released immediately (`output_locked <= 0`) to prevent channel hanging; `status_framing_err` is latched; IPC returns to `IPC_IDLE`.
- **Sub-Contract 07B (Excess BODY)**:
  - Trigger: `FLIT_BODY` accepted when `flit_count >= decoded_len`.
  - Action: Flit is streamed forward along locked crossbar; lock is maintained; `flit_count` increments up to 31 and saturates without wrapping to 0; `status_framing_err` is latched.
- **Post-Conditions**: Port resources are not permanently orphaned; downstream receives corrupt flag.

---

### 2.8 Contract 08: Simultaneous Multi-Port Arrivals & Contention (`CTR-08`)
- **Objective**: When multiple ingress ports present `FLIT_HEAD` targeting the same egress port simultaneously, the round-robin arbiter selects exactly one winner; losers are blocked without data loss.
- **Formal Invariant**:
  $$\sum_{i=0}^{4} \text{arb\_grant}[o][i] \le 1 \quad \land \quad (\forall j \ne \text{winner}: \text{fifo\_rd\_en}[j] == 0)$$
- **Cycle-Accurate Timing**:
  ```
  Cycle:              T0       T1
  clk:             ___/¯¯¯\___/¯¯¯\___
  Ingress 0 HEAD:  ===< HEAD0 to E >===  (Winner by priority_ptr=0)
  Ingress 1 HEAD:  ===< HEAD1 to E >===  (Loser, holds in FIFO)
  arb_grant[E]:    ---<  5'b00001  >---
  output_locked[E]:____________/¯¯¯¯¯¯  (Locked to Ingress 0)
  locked_owner[E]: ------------<   0  >
  fifo_rd_en[0]:   ___/¯¯¯¯¯¯¯\________
  fifo_rd_en[1]:   ____________________  (Inhibited!)
  ```
- **Post-Conditions**: Winner streams entire multi-flit packet; loser waits safely in FIFO.

---

### 2.9 Contract 09: Downstream Backpressure Propagation (`CTR-09`)
- **Objective**: When downstream deasserts `out_ready[o]`, crossbar forwarding, FIFO popping, and counter advancement pause with zero state drift.
- **Formal Invariant**:
  $$\text{out\_ready}[o] == 0 \implies (\text{egress\_handshake}[o] == 0) \land (\text{fifo\_rd\_en} == 0) \land (\Delta \text{flit\_count} == 0) \land (\Delta \text{output\_locked} == 0)$$
- **Cycle-Accurate Timing**:
  ```
  Cycle:              T0       T1       T2       T3
  clk:             ___/¯¯¯\___/¯¯¯\___/¯¯¯\___/¯¯¯\___
  out_valid[o]:    ¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯
  out_ready[o]:    ¯¯¯¯¯¯¯¯\________________/¯¯¯¯¯¯¯¯  (Backpressure applied)
  fifo_rd_en[i]:   ¯¯¯¯¯¯¯¯\________________/¯¯¯¯¯¯¯¯
  flit_count[i]:   ---< 2  >---< 2  >---< 2 >---< 3 >-  (Holds perfectly stable)
  output_locked[o]:¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯¯  (Lock maintained)
  ```
- **Post-Conditions**: Zero data corruption; transmission resumes immediately when ready returns HIGH.

---

### 2.10 Contract 10: Mid-Flight Reset Handling and Recovery (`CTR-10`)
- **Objective**: Synchronous assertion of `rst_n = 0` during active packet streaming cleans all locks, FIFOs, and FSM states across the mesh.
- **Formal Invariant**:
  $$\text{rst\_n} == 0 \implies (\forall o: \text{output\_locked}[o] \le 0) \land (\forall i: \text{ipc\_state}[i] \le \text{IPC\_IDLE}) \land (\text{mesh\_ready} \le 0)$$
- **Recovery Handshake**:
  1. `rst_n` asserted LOW for $\ge 8$ clock cycles.
  2. All routers clear registers to default states.
  3. `rst_n` released HIGH synchronously.
  4. Each router asserts `router_ready` when buffers are clear and locks are 0.
  5. Top-level asserts `mesh_ready = &router_ready[0:M*N-1]`.
  6. Injection unblocks if and only if `mesh_ready == 1`.
- **Post-Conditions**: Interconnect returns to pristine initial state; post-reset packets route with 100% success.

---

### 2.11 Contract 11: Multi-Packet Fairness & Starvation Bounds (`CTR-11`)
- **Objective**: Starvation is mathematically bounded on every egress port under continuous maximum contention.
- **Formal Invariant**:
  $$W_{\text{handshakes}}(o) \le (N - 1) \times L_{\max} = 4 \times 16 = 64 \text{ flit handshakes on egress port } o$$
- **Proof Derivation**:
  1. Round-robin pointer advances strictly on packet completion (`FLIT_TAIL` or `FLIT_SINGLE`).
  2. Maximum service duration per grant is $L_{\max} = 16$ handshakes.
  3. For $N=5$ ports, an ingress port waits behind at most 4 competing packet transfers.
  4. $4 \times 16 = 64$ handshakes maximum wait.
- **Post-Conditions**: Strict starvation freedom guaranteed under forward progress.

---

### 2.12 Contract 12: Link-Level Flit Ordering & Packet Reconstruction (`CTR-12`)
- **Objective**: Receiving endpoints reconstruct the original byte stream without flit reordering or interleaving.
- **Formal Invariant**:
  $$\text{Sequence}(P) = \langle \text{FLIT\_HEAD}, \text{FLIT\_BODY}_1, \dots, \text{FLIT\_BODY}_{L-2}, \text{FLIT\_TAIL} \rangle$$
  $$\forall k \in [1, L-1]: \text{flit}_k.\text{pkt\_id} == \text{HEAD}.\text{pkt\_id}$$
- **Verification Rule**: Scoreboards track packet reassembly by indexing open buffers with `{src_x, src_y, pkt_id}`. Any interleaved flit from another transaction raises an immediate fatal assertion.
- **Post-Conditions**: Endpoints receive complete, byte-accurate, uncorrupted packets.
