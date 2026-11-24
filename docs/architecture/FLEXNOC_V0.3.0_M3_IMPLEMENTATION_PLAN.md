# FlexNoC v0.3.0 — Milestone M3 Implementation Plan
## Router Pipeline & FSM Integration Architecture Specification

- **Milestone:** M3 (Router Pipeline & FSM Integration)
- **Document Version:** 1.0 (Implementation Plan Baseline)
- **Target Release:** FlexNoC v0.3.0
- **Base Commit:** `6806151cc72d7a188605bc650b00f6351ddba1ed` (Independent M2 Remediation Review Approval)
- **Branch:** `planning/v0.3.0-implementation-readiness`
- **Associated Documents:**
  - `docs/architecture/FLEXNOC_V0.3.0_MULTI_FLIT_SPEC.md`
  - `docs/architecture/FLEXNOC_V0.3.0_PACKET_FORMAT.md`
  - `docs/architecture/FLEXNOC_V0.3.0_ROUTER_STATE_MACHINE.md`
  - `docs/architecture/FLEXNOC_V0.3.0_PROTOCOL_CONTRACTS.md`
  - `docs/architecture/FLEXNOC_V0.3.0_RTL_IMPACT_ANALYSIS.md`
  - `docs/architecture/FLEXNOC_V0.3.0_VERIFICATION_PLAN.md`
  - `docs/architecture/FLEXNOC_V0.3.0_IMPLEMENTATION_ROADMAP.md`
  - `docs/architecture/FLEXNOC_V0.3.0_INDEPENDENT_M2_REMEDIATION_REVIEW.md`

---

## 1. Executive Summary & Architectural Scope

Milestone M3 bridges the low-level framing definitions established in M1 and the dedicated Output Reservation Controller (ORC) verified in M2 into a fully integrated, multi-flit wormhole switching router pipeline.

In Milestone M3, `flexnoc_router.sv` transitions from a stateless single-flit router into a **decoupled dual-controller architecture**:
1. **Ingress Port Controller (IPC)**: Five independent instances ($i \in [0, 4]$) managing per-ingress packet context, extracting and validating routing from `FLIT_HEAD` and `FLIT_SINGLE`, tracking packet length with 5-bit combinational next-state counters (`flit_count_next`), detecting framing anomalies (`ANOM-01` through `ANOM-09`), and generating FIFO read enables.
2. **Output Reservation Controller (ORC)**: Five independent instances ($o \in [0, 4]$) arbitrating contending ingress requests, enforcing atomic exclusive crossbar ownership for the full duration of multi-flit packets, advancing the round-robin priority pointer strictly upon tail acceptance, and monitoring hang conditions via configurable watchdog counters.
3. **5x5 Combinational Crossbar Switch**: Preserved from v0.2.0, driven directly by ORC grant vectors.
4. **FWFT Input Buffers**: Preserved from v0.2.0, providing combinational head-of-line visibility to the IPC and crossbar.

---

## 2. Router Structural Hierarchy & Integration Architecture

```
+---------------------------------------------------------------------------------------------------------+
|                                              flexnoc_router                                             |
|                                                                                                         |
|   INGRESS SUBSYSTEM (5x Ports: Local, North, East, South, West)                                         |
|                                                                                                         |
|   in_*_data   +------------+ fifo_data[i]  +------------------------------+  ipc_req[i][4:0]            |
|   in_*_valid >| input_fifo |-------------->| ingress_port_controller (IPC)|===================\         |
|   in_*_ready <|   (FWFT)   |<--------------| - Route compute & latch      |                   |         |
|               +------------+  fifo_rd_en[i]| - Length counter (flit_count)|                   |         |
|                                            | - Framing anomaly check      |                   |         |
|                                            +------------------------------+                   |         |
|                                                                                               |         |
|   EGRESS SUBSYSTEM (5x Ports: Local, North, East, South, West)                                |         |
|                                                                                               |         |
|                                            +------------------------------+                   |         |
|                                            | output_reservation_ctrl (ORC)|<==================/         |
|                               out_ready[o] | - 5-way round-robin arbiter  |   orc_req[o][4:0]           |
|                              ------------->| - Atomic reservation lock    |                             |
|                               out_valid[o] | - Priority pointer advance   |                             |
|                              <-------------| - Watchdog hang timer        |                             |
|                                            +--------------+---------------+                             |
|                                                           | orc_grant[o][4:0]                           |
|                                                           v                                             |
|   CROSSBAR DATAPATH                        +------------------------------+                             |
|   fifo_data[0..4] ========================>| 5x5 crossbar_switch          |=====> out_*_data            |
|                                            +------------------------------+                             |
|                                                                                                         |
|   ROUTER-LEVEL DIAGNOSTICS & RESET HANDSHAKE                                                            |
|   - status_fifo_full  = {fifo_full[4:0]}          - status_framing_err = {ipc_framing_err[4:0]}         |
|   - status_fifo_empty = {fifo_empty[4:0]}         - status_hang_alert  = {orc_hang_alert[4:0]}          |
|   - status_route_err  = {ipc_route_err[4:0]}      - router_ready       = rst_n & empty & idle & !locked |
+---------------------------------------------------------------------------------------------------------+
```

---

## 3. Detailed Sub-Block Interfaces & Interconnect

### 3.1 Ingress Port Controller (IPC) Interface
File: `rtl/router/ingress_port_controller.sv`

```systemverilog
module ingress_port_controller #(
    parameter int unsigned DATA_WIDTH  = 32,
    parameter int unsigned X_WIDTH     = 2,
    parameter int unsigned Y_WIDTH     = 2,
    parameter int unsigned ROUTER_X    = 0,
    parameter int unsigned ROUTER_Y    = 0,
    parameter int unsigned MESH_WIDTH  = 4,
    parameter int unsigned MESH_HEIGHT = 4
)(
    input  wire                         clk,
    input  wire                         rst_n,

    // Ingress FIFO interface (First-Word-Fall-Through)
    input  wire [DATA_WIDTH-1:0]        fifo_data,
    input  wire                         fifo_valid,
    output logic                        fifo_rd_en,

    // Interface to 5 Output Reservation Controllers
    output logic [4:0]                  orc_req,            // One-hot request to egress ports [4:0]
    output flexnoc_pkg::flit_type_e     current_flit_type,  // Flit type at head of FIFO
    input  wire  [4:0]                  orc_grant,          // Active grant bits from ORCs [4:0]
    input  wire  [4:0]                  egress_ready,       // Downstream out_ready from egress ports [4:0]

    // Context & Diagnostic Outputs
    output flexnoc_pkg::ipc_state_e     state,
    output logic [4:0]                  flit_count,
    output logic [4:0]                  decoded_len,
    output logic [7:0]                  latched_pkt_id,
    output logic [4:0]                  latched_route,
    output logic                        status_framing_err,
    output logic                        status_route_err
);
```

### 3.2 Output Reservation Controller (ORC) Interface
File: `rtl/arbitration/output_reservation_controller.sv` (Independently Approved in M2)

```systemverilog
module output_reservation_controller #(
    parameter int unsigned NUM_INPUTS          = 5,
    parameter int unsigned HANG_TIMEOUT_CYCLES = flexnoc_pkg::DEFAULT_HANG_TIMEOUT_CYCLES
)(
    input  wire                   clk,
    input  wire                   rst_n,
    input  wire [NUM_INPUTS-1:0]  req,
    input  wire [(NUM_INPUTS*2)-1:0] in_flit_type,
    input  wire                   out_ready,
    output logic                  out_valid,
    output logic [NUM_INPUTS-1:0] grant,
    output logic                  grant_valid,
    output logic [$clog2(NUM_INPUTS)-1:0] grant_idx,
    output logic                  output_locked,
    output logic [$clog2(NUM_INPUTS)-1:0] locked_owner,
    output logic                  hang_alert
);
```

### 3.3 Request / Grant Interconnect Mapping
The router connects the 5 IPCs to the 5 ORCs using an orthogonal cross-matrix:
- **Egress Request Matrix**: For each egress port $o \in [0, 4]$ and ingress port $i \in [0, 4]$:
  $$\text{orc\_req}[o][i] = \text{ipc\_req}[i][o]$$
- **Egress Flit Type Matrix**: For each egress port $o$, the 10-bit vector `in_flit_type` is packed:
  $$\text{orc\_in\_flit\_type}[o][i \times 2 +: 2] = \text{ipc\_current\_flit\_type}[i]$$
- **Ingress Grant Vector**: For each ingress port $i$, the grant feedback from the 5 ORCs is:
  $$\text{ipc\_orc\_grant}[i][o] = \text{orc\_grant}[o][i]$$
- **Egress Ready Feedback**: For each ingress port $i$:
  $$\text{ipc\_egress\_ready}[i][o] = \text{out\_ready\_arr}[o]$$
- **Crossbar Select Matrix**: The 25-bit flat crossbar control vector is driven directly by the 5 ORC grants:
  $$\text{grant\_matrix}[o \times 5 +: 5] = \text{orc\_grant}[o]$$

---

## 4. Ingress Port Controller (IPC) State Machine

```
               +--------------------------------------------------------+
               |                                                        |
               |                        IPC_IDLE                        |
               |                                                        |
               +--------------------------------------------------------+
                  |                 |                 |              |
     FLIT_HEAD    |    FLIT_SINGLE  |     FLIT_SINGLE |              | Orphan BODY
     granted &    |    granted &    |     not granted |              | or Orphan TAIL
     ready        |    ready        |                 |              |
                  v                 v                 v              v
         +------------+       (Stay IDLE)      +------------+  +-----------+
         |  IPC_BODY  |                        | IPC_HEADER |  | IPC_ERROR |
         +------------+                        +------------+  +-----------+
            |      ^                                  |              ^
  FLIT_BODY |      | FLIT_BODY                        | granted &    | Unexpected
  handshake |      | handshake                        | ready        | HEAD or
            +------+                                  v              | Anomaly
            |                                  +------------+        |
            | FLIT_TAIL                        |  IPC_BODY  |--------+
            | handshake                        +------------+
            v
       (Return IDLE)
```

### 4.1 State Descriptions & Transitions

#### State 1: `IPC_IDLE` (`3'b000`)
- **Condition**: Ingress buffer empty or waiting for new packet initiation.
- **Actions**:
  - `flit_count <= '0; latched_route <= '0;`
  - If `fifo_valid == 1`:
    - Sample `current_flit_type = fifo_data[31:30]`.
    - **`FLIT_HEAD`**:
      - Extract coordinates: `dest_x = fifo_data[29:28]`, `dest_y = fifo_data[27:26]`.
      - Compute dimension-order XY route vector `target_route[4:0]`.
      - Assert `orc_req = target_route`.
      - Decode `decoded_len = flexnoc_pkg::decode_pkt_len(fifo_data[13:10])`.
      - If `active_grant && active_ready` (immediate handshake):
        - `fifo_rd_en = 1'b1;`
        - `flit_count <= 5'd1; latched_pkt_id <= fifo_data[21:14]; latched_route <= target_route;`
        - Transition to `IPC_BODY`.
      - Else:
        - `fifo_rd_en = 1'b0;`
        - `decoded_len <= dec_len; latched_pkt_id <= fifo_data[21:14]; latched_route <= target_route;`
        - Transition to `IPC_HEADER`.
    - **`FLIT_SINGLE`**:
      - Compute route `target_route[4:0]`.
      - Assert `orc_req = target_route`.
      - If `active_grant && active_ready`:
        - `fifo_rd_en = 1'b1;`
        - Remain in `IPC_IDLE`.
      - Else:
        - `fifo_rd_en = 1'b0;`
        - `latched_pkt_id <= fifo_data[21:14]; latched_route <= target_route;`
        - Transition to `IPC_HEADER`.
    - **`FLIT_BODY` or `FLIT_TAIL`**:
      - Orphan flit anomaly (`ANOM-04` or `ANOM-05`).
      - Inhibit pop (`fifo_rd_en = 1'b0`).
      - Assert sticky `status_framing_err <= 1'b1`.
      - Transition to `IPC_ERROR`.

#### State 2: `IPC_HEADER` (`3'b001`)
- **Condition**: Header flit (or single flit) waiting for arbitration grant and egress readiness.
- **Actions**:
  - Assert `orc_req = latched_route`.
  - When `active_grant && active_ready`:
    - `fifo_rd_en = 1'b1;`
    - If `current_flit_type == FLIT_SINGLE`:
      - Transition to `IPC_IDLE`; clear `latched_route <= '0;`
    - Else (`FLIT_HEAD`):
      - `flit_count <= 5'd1;`
      - Transition to `IPC_BODY`.
  - Else:
    - Hold `fifo_rd_en = 1'b0;` hold all latched registers.

#### State 3: `IPC_BODY` (`3'b010`)
- **Condition**: Multi-flit packet actively streaming through established crossbar path.
- **Actions**:
  - If `fifo_valid == 1`:
    - Drive `orc_req = latched_route`.
    - When `current_flit_type == FLIT_BODY`:
      - Verify `fifo_data[29:22] == latched_pkt_id` (`ANOM-07`).
      - When `active_grant && active_ready`:
        - `fifo_rd_en = 1'b1;`
        - If `flit_count >= decoded_len`:
          - Flag `ANOM-03_EXCESS_BODY`: `status_framing_err <= 1'b1;`
        - Advance counter: `flit_count <= (flit_count == 5'd31) ? 5'd31 : (flit_count + 5'd1);`
    - When `current_flit_type == FLIT_TAIL`:
      - Verify `fifo_data[29:22] == latched_pkt_id`.
      - When `active_grant && active_ready`:
        - `fifo_rd_en = 1'b1;`
        - Evaluate length:
          `next_count = (flit_count == 5'd31) ? 5'd31 : (flit_count + 5'd1);`
          - If `next_count < decoded_len`:
            - Flag `ANOM-01_EARLY_TAIL`: `status_framing_err <= 1'b1;`
          - Else if `next_count > decoded_len`:
            - Flag `ANOM-03_EXCESS_BODY`: `status_framing_err <= 1'b1;`
        - Clear context: `flit_count <= 5'd0; latched_route <= '0;`
        - Transition to `IPC_IDLE`. (ORC releases lock simultaneously on this clock edge).
    - When `current_flit_type == FLIT_HEAD`:
      - Flag `ANOM-06_UNEXPECTED_HEAD`: `status_framing_err <= 1'b1;`
      - Inhibit pop (`fifo_rd_en = 1'b0`).
      - Transition to `IPC_ERROR`.
  - If `fifo_valid == 0` (Sender Bubble):
    - Deassert request: `orc_req = '0;`
    - In ORC: `comb_has_flit = 0`, suppressing `grant_valid` and `out_valid` while holding lock.
    - Hold all counter and state registers completely stable.

#### State 4: `IPC_ERROR` (`3'b100`)
- **Condition**: Framing violation latched.
- **Actions**:
  - `orc_req = '0;`
  - `fifo_rd_en = 1'b0;`
  - Hold `status_framing_err = 1'b1` until `rst_n` assertion.

---

## 5. Canonical Synchronization & FWFT Dequeue Equivalence

FlexNoC uses First-Word-Fall-Through (FWFT) buffers and a combinational crossbar.
Consequently:
$$\text{fifo\_rd\_en}[i] \equiv \text{egress\_handshake}[o] = \text{fifo\_valid}[i] \land \text{orc\_grant}[o][i] \land \text{out\_ready}[o]$$
Both events occur on the **exact same clock edge**:
1. When downstream asserts `out_ready[o] == 0`, `fifo_rd_en[i]` is suppressed immediately in the same cycle. Zero flits are dequeued, and `flit_count` holds its value with zero drift.
2. Ingress enqueue (`in_valid && in_ready`) pushes flits into the FIFO but has **zero connection** to `flit_count` or ORC locks.
3. Length checking against `decoded_len` occurs combinatorially on the cycle `FLIT_TAIL` is presented, evaluating `next_count` and latching errors synchronously with lock release.

---

## 6. Coordinated Reset & Readiness Propagation

### 6.1 Router Ready Output Definition
In `flexnoc_router.sv`, the diagnostic output `router_ready` satisfies:
$$\text{router\_ready} = \text{rst\_n} \land (\text{status\_fifo\_empty} == 5'\text{b11111}) \land (\text{orc\_output\_locked} == 5'\text{b00000}) \land \left(\bigwedge_{i=0}^4 \text{ipc\_state}[i] == \text{IPC\_IDLE}\right)$$

### 6.2 Top-Level Mesh Handshake
In `mesh_top.sv` (Milestone M4), `mesh_ready` aggregates router readiness across all $M \times N$ tiles:
$$\text{mesh\_ready} = \bigwedge_{x=0}^{M-1} \bigwedge_{y=0}^{N-1} \text{router\_ready}(x, y)$$
Traffic injection is held quiescent until `mesh_ready == 1`.

---

## 7. Backward Compatibility Strategy

To preserve 100% regression compatibility with the existing v0.2.0 test suites in `scripts/run_regression.py` while supporting full v0.3.0 wormhole switching:
- `flexnoc_router.sv` introduces the parameter:
  ```systemverilog
  parameter bit MULTI_FLIT_ENABLE = 1'b0
  ```
- **When `MULTI_FLIT_ENABLE == 1'b0`**:
  - Executes the stateless single-flit v0.2.0 routing and arbitration logic.
  - Guarantees that `tb_flexnoc_router.sv`, `tb_mesh_2x2.sv`, `tb_mesh_4x4.sv`, and `tb_scoreboard_fault_injection.sv` continue to pass with 100% success rate without modification.
- **When `MULTI_FLIT_ENABLE == 1'b1`**:
  - Activates the full decoupled dual-controller pipeline (5 IPCs + 5 ORCs).
  - Enforces atomic multi-flit wormhole switching, packet length verification, framing anomaly detection, and hang watchdog protection.
- Diagnostic ports `status_framing_err`, `status_hang_alert`, and `router_ready` are driven actively in both modes (tied to 0 / ready in v0.2 mode).

---

## 8. Milestone M3 Verification Strategy

A dedicated self-checking verification suite `tb/router/tb_router_v03.sv` will be constructed to validate all 20 required verification scenarios:

| Test ID | Verification Category | Test Scenario Description | Expected Outcome |
| :---: | :--- | :--- | :--- |
| **TC-01** | Reset & Init | Assert reset; inspect `router_ready`, `status_fifo_empty`, and initial states. | `router_ready == 1`, all IPCs in `IPC_IDLE`. |
| **TC-02** | SINGLE Packet | Inject `FLIT_SINGLE` ($L=1$) across all directional pairs. | Traverses in 1 cycle; pointer advances; 0 lock held. |
| **TC-03** | Route Latch | Inject `FLIT_HEAD`; verify route computation and persistent context latching. | Route latched to target egress; `IPC_BODY` entered. |
| **TC-04** | BODY Streaming | Stream intermediate `FLIT_BODY` flits at 1 flit/cycle throughput. | 0 re-arbitration latency; flit counter increments. |
| **TC-05** | TAIL Completion | Present `FLIT_TAIL`; verify clean lock release and arbiter pointer rotation. | Lock cleared at clock edge; pointer advances to $(i+1)\%5$. |
| **TC-06** | Length Sweep | Sweep packet lengths $L \in [1, 16]$ across varying payloads. | All lengths delivered accurately; byte integrity 100%. |
| **TC-07** | Max Length | Inject 16-flit maximum length packet (HEAD + 14 BODY + TAIL). | Flit counter reaches 16; zero overflow. |
| **TC-08** | Backpressure | Deassert `out_ready` during HEAD, BODY, and TAIL flits for 10 cycles each. | Lock held; 0 counter drift; resumes cleanly. |
| **TC-09** | Buffer Conditions | Test FIFO empty bubbles mid-packet and FIFO full backpressure. | Output valid deasserts during bubble; lock held. |
| **TC-10** | Early TAIL | Inject $L_{\text{decl}}=6$, but send `FLIT_TAIL` on flit #3 (`ANOM-01`). | Lock released immediately; `status_framing_err` flagged. |
| **TC-11** | Malformed TAIL | Inject unexpected HEAD mid-packet (`ANOM-06`) and orphan flits (`ANOM-04/05`). | Trapped cleanly into `IPC_ERROR`; FIFO pop inhibited. |
| **TC-12** | Competing Headers| Simultaneous `FLIT_HEAD` arrivals from Ports 0 and 1 to Port East. | Winner streams packet; loser held without interleaving. |
| **TC-13** | Lock Exclusivity | Verify zero packet interleaving on egress during multi-flit transfers. | All flits on egress match winner's `pkt_id`. |
| **TC-14** | Back-to-Back | Port 0 injects Packet A ($L=3$) immediately followed by Packet B ($L=3$). | Packet A completes; Packet B arbitrates and routes. |
| **TC-15** | Parallel Traffic | Simultaneous orthogonal packet transfers (e.g., N $\to$ S and W $\to$ E). | Full non-blocking crossbar throughput (2 flits/cycle). |
| **TC-16** | Reset During Pkt | Assert `rst_n = 0` mid-flight while multi-flit packet is streaming. | All locks and states synchronously cleared. |
| **TC-17** | Reset Under Stall| Assert `rst_n = 0` while downstream is stalled (`out_ready = 0`). | Pristine reset recovery; ready returns HIGH. |
| **TC-18** | Watchdog Alert | Hold downstream `out_ready = 0` for `HANG_TIMEOUT_CYCLES`. | `status_hang_alert` asserts without auto-unlock. |
| **TC-19** | Coordinated Reset| Verify `router_ready` handshakes cleanly after reset release. | `router_ready` asserts exactly when buffers empty & idle. |
| **TC-20** | Multi-Router | Multi-hop chaining testbench verifying router-to-router handshakes. | Inter-router ready/valid and lock propagation clean. |

---

## 9. Deliverables & Commit Grouping Strategy

The implementation will be committed in discrete atomic commits:
1. `docs(arch): author M3 implementation plan for router pipeline and FSM integration` (This document)
2. `feat(arch): implement ingress_port_controller module with framing and anomaly checks`
3. `feat(arch): integrate IPC and ORC into flexnoc_router with dual-mode support`
4. `test(arch): develop comprehensive M3 router unit and integration test suite`
5. `test(arch): execute full regression, lint, and synthesis validation gates`
