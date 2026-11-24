# FlexNoC v0.3.0 — Milestone M4 Implementation Plan
## Full Mesh Integration, Wormhole Routing & Mesh-Level Verification

- **Document Version**: 1.0 (Engineering Architecture Plan)
- **Status**: **APPROVED IMPLEMENTATION PLAN**
- **Milestone**: M4 (Mesh Integration & Wormhole Routing)
- **Base Commit**: `2397fcac0acd36e1db7bbe1d6dc6e819e9bf3fa1` (Independent M3 Review Approval)
- **Branch**: `planning/v0.3.0-implementation-readiness`
- **Associated Documents**:
  - `docs/architecture/FLEXNOC_V0.3.0_MULTI_FLIT_SPEC.md`
  - `docs/architecture/FLEXNOC_V0.3.0_PACKET_FORMAT.md`
  - `docs/architecture/FLEXNOC_V0.3.0_ROUTER_STATE_MACHINE.md`
  - `docs/architecture/FLEXNOC_V0.3.0_VERIFICATION_PLAN.md`
  - `docs/architecture/FLEXNOC_V0.3.0_PROTOCOL_CONTRACTS.md`
  - `docs/architecture/FLEXNOC_V0.3.0_RTL_IMPACT_ANALYSIS.md`
  - `docs/architecture/FLEXNOC_V0.3.0_INDEPENDENT_M3_REVIEW.md`

---

## 1. Executive Summary & Objective

Milestone M3 established a fully functional, dual-mode 5-port multi-flit wormhole router (`flexnoc_router.sv`) integrating 5 Ingress Port Controllers (`ingress_port_controller.sv`) and 5 Output Reservation Controllers (`output_reservation_controller.sv`).

The objective of **Milestone M4** is to integrate these multi-flit routers into the parameterized 2D mesh network (`mesh_top.sv`), establish multi-hop wormhole packet forwarding, implement end-to-end backpressure propagation, aggregate top-level mesh readiness (`mesh_ready`) and diagnostic alerts (`status_framing_err`, `status_hang_alert`), verify coordinated synchronous reset, and demonstrate robust, deadlock-free multi-flit communication across both 2×2 and 4×4 mesh topologies under heavy adversarial traffic.

---

## 2. 2D Mesh Topology & Coordinate Mapping

FlexNoC organizes nodes in a 2D Cartesian grid of dimensions $\text{MESH\_WIDTH} \times \text{MESH\_HEIGHT}$.

```
      x = 0             x = 1             x = 2             x = 3
    +-------+         +-------+         +-------+         +-------+
y=0 | (0,0) |<=======>| (1,0) |<=======>| (2,0) |<=======>| (3,0) |
    |Node 0 |         |Node 1 |         |Node 2 |         |Node 3 |
    +-------+         +-------+         +-------+         +-------+
        ^                 ^                 ^                 ^
        |                 |                 |                 |
        v                 v                 v                 v
    +-------+         +-------+         +-------+         +-------+
y=1 | (0,1) |<=======>| (1,1) |<=======>| (2,1) |<=======>| (3,1) |
    |Node 4 |         |Node 5 |         |Node 6 |         |Node 7 |
    +-------+         +-------+         +-------+         +-------+
        ^                 ^                 ^                 ^
        |                 |                 |                 |
        v                 v                 v                 v
    +-------+         +-------+         +-------+         +-------+
y=2 | (0,2) |<=======>| (1,2) |<=======>| (2,2) |<=======>| (3,2) |
    |Node 8 |         |Node 9 |         |Node 10|         |Node 11|
    +-------+         +-------+         +-------+         +-------+
        ^                 ^                 ^                 ^
        |                 |                 |                 |
        v                 v                 v                 v
    +-------+         +-------+         +-------+         +-------+
y=3 | (0,3) |<=======>| (1,3) |<=======>| (2,3) |<=======>| (3,3) |
    |Node 12|         |Node 13|         |Node 14|         |Node 15|
    +-------+         +-------+         +-------+         +-------+
```

### 2.1 Coordinate and Node Indexing Equations
- **Node Index from Coordinates**:
  $$\text{NODE\_ID} = (y \times \text{MESH\_WIDTH}) + x$$
- **Coordinates from Node Index**:
  $$x = \text{NODE\_ID} \pmod{\text{MESH\_WIDTH}}$$
  $$y = \lfloor \text{NODE\_ID} / \text{MESH\_WIDTH} \rfloor$$
- **Local Endpoint Ports**:
  Each node $n \in [0, M \times N - 1]$ exposes injection (`in_local`) and ejection (`out_local`) interfaces directly connected to an attached processing element or network interface (NI).

---

## 3. Router-to-Router Interconnect Architecture

Each router has 5 bidirectional ports:
- `PORT_LOCAL` (0): Endpoint injection and ejection.
- `PORT_NORTH` (1): Upward $Y$-channel ($\Delta y = -1$).
- `PORT_EAST`  (2): Rightward $X$-channel ($\Delta x = +1$).
- `PORT_SOUTH` (3): Downward $Y$-channel ($\Delta y = +1$).
- `PORT_WEST`  (4): Leftward $X$-channel ($\Delta x = -1$).

### 3.1 Inter-Router Wiring Grids
In `mesh_top.sv`, adjacent routers are wired via bidirectional point-to-point buses carrying `DATA_WIDTH` flit data, valid, and credit-less ready backpressure:

```
Router (x, y)                                         Router (x+1, y)
+-------------------+                                 +-------------------+
|                   |  ew_data[y][x], ew_valid[y][x]  |                   |
|         East Out  | ==============================> | West In           |
|                   |       ew_ready[y][x]            |                   |
|                   | <------------------------------ |                   |
|                   |                                 |                   |
|                   |  we_data[y][x], we_valid[y][x]  |                   |
|          East In  | <============================== | West Out          |
|                   |       we_ready[y][x]            |                   |
|                   | ------------------------------> |                   |
+-------------------+                                 +-------------------+

Router (x, y)
+-------------------+
|         South Out | ==============================> North In
|                   |  sn_data[y][x], sn_valid[y][x]  Router (x, y+1)
|                   | <------------------------------
|                   |       sn_ready[y][x]
|          South In | <============================== North Out
|                   |  ns_data[y][x], ns_valid[y][x]  Router (x, y+1)
|                   | ------------------------------>
|                   |       ns_ready[y][x]
+-------------------+
```

### 3.2 Mesh Boundary Tie-Off Rules
At the physical edges of the mesh fabric:
- **North Boundary ($y = 0$)**: `r_in_north_data = '0`, `r_in_north_valid = 1'b0`, `r_out_north_ready = 1'b0`.
- **South Boundary ($y = \text{MESH\_HEIGHT} - 1$)**: `r_in_south_data = '0`, `r_in_south_valid = 1'b0`, `r_out_south_ready = 1'b0`.
- **West Boundary ($x = 0$)**: `r_in_west_data = '0`, `r_in_west_valid = 1'b0`, `r_out_west_ready = 1'b0`.
- **East Boundary ($x = \text{MESH\_WIDTH} - 1$)**: `r_in_east_data = '0`, `r_in_east_valid = 1'b0`, `r_out_east_ready = 1'b0`.

Because XY routing guarantees that packets never route outside boundary limits, egress boundary ports are never targeted by valid traffic.

---

## 4. End-to-End Multi-Flit Wormhole Forwarding

Wormhole switching pipelines flits across multiple routers concurrently. A single multi-flit packet of length $L$ can span across multiple intermediate routers simultaneously.

```mermaid
sequenceDiagram
    autonumber
    participant Src as Source Node (0,0)
    participant R0 as Router (0,0)
    participant R1 as Router (1,0)
    participant R2 as Router (1,1)
    participant Dst as Destination Node (1,1)

    Note over Src,Dst: Phase 1: Header Flit Traversal & Pipeline Setup
    Src->>R0: FLIT_HEAD (dest=1,1; id=0x42; len=4)
    R0->>R1: Forward HEAD out East to R1 (Lock acquired at R0 East)
    R1->>R2: Forward HEAD out South to R2 (Lock acquired at R1 South)
    R2->>Dst: Forward HEAD out Local to Dst (Lock acquired at R2 Local)

    Note over Src,Dst: Phase 2: Wormhole Pipeline Streaming
    Src->>R0: FLIT_BODY_1
    R0->>R1: FLIT_BODY_1
    R1->>R2: FLIT_BODY_1
    R2->>Dst: FLIT_BODY_1

    Src->>R0: FLIT_BODY_2
    R0->>R1: FLIT_BODY_2
    R1->>R2: FLIT_BODY_2
    R2->>Dst: FLIT_BODY_2

    Note over Src,Dst: Phase 3: Tail Flit & Cascaded Lock Release
    Src->>R0: FLIT_TAIL
    Note over R0: R0 releases East Lock; Round-Robin pointer advances
    R0->>R1: FLIT_TAIL
    Note over R1: R1 releases South Lock; Round-Robin pointer advances
    R1->>R2: FLIT_TAIL
    Note over R2: R2 releases Local Lock; Round-Robin pointer advances
    R2->>Dst: FLIT_TAIL
    Note over Dst: Packet 0x42 fully received; 4/4 flits accounted
```

### Key Wormhole Invariants:
1. **Header Establishes Wormhole Path**: The arrival of `FLIT_HEAD` at an intermediate router $R_k$ dynamically routes the packet to output $o_k$ and asserts $R_k$'s ORC lock for that output.
2. **Body Flits Follow Without Routing**: Intermediate body flits stream along the open wormhole channel with zero route-computation or arbitration cycles.
3. **Tail Tears Down the Reservation**: As `FLIT_TAIL` passes through each router in the chain, that router releases its output reservation on the clock edge where the tail flit departs.
4. **Autonomous Bypass for Single-Flit**: Single-flit packets (`FLIT_SINGLE`) traverse each router in 1 cycle without locking the ORC.

---

## 5. Flow Control & Backpressure Propagation

FlexNoC uses ready/valid credit-less flow control on every inter-router link:
- A transfer occurs if and only if `valid && ready`.
- When a downstream router or destination endpoint deasserts `ready`:
  1. The transmitting router holds its current flit in its input FIFO and keeps `out_valid` asserted.
  2. The input FIFO buffers arriving flits up to `FIFO_DEPTH` (default 4 flits).
  3. When `fifo_count == FIFO_DEPTH`, the upstream `in_ready` deasserts.
  4. This backpressure propagates upstream hop-by-hop back to the source node without data loss.
  5. The output reservations along the wormhole path **remain locked**.
  6. Competing traffic on intersecting ports is held in FIFOs without interleaving.
  7. When downstream ready reasserts, the wormhole pipeline resumes streaming immediately.

---

## 6. Coordinated Reset & Mesh Readiness Aggregation

### 6.1 Top-Level Mesh Readiness Contract (`mesh_ready`)
FlexNoC v0.3.0 implements the 6-phase coordinated reset protocol defined in `FLEXNOC_V0.3.0_MULTI_FLIT_SPEC.md` Section 6.

Top-level mesh readiness is an aggregate boolean conjunction:
$$\text{mesh\_ready} = \text{rst\_n} \land \left( \bigwedge_{n=0}^{M \times N - 1} \text{router\_ready}[n] \right)$$

Where each router evaluates:
$$\text{router\_ready}[n] = \text{rst\_n} \land (\text{status\_fifo\_empty} == 5\text{'b11111}) \land (\text{orc\_output\_locked} == 5\text{'b00000}) \land (\forall i: \text{ipc\_state}[i] == \text{IPC\_IDLE})$$

### 6.2 Readiness Lifecycle:
1. While `rst_n == 0`, `mesh_ready` is strictly 0.
2. When `rst_n` is released HIGH synchronously, all routers initialize in 0 cycles (all FIFOs empty, all ORCs unlocked, all IPCs in `IPC_IDLE`).
3. `mesh_ready` asserts HIGH on the clock edge following reset release.
4. Network Interfaces (NIs) must qualify injection: `inject_enable = mesh_ready`.
5. If mid-flight reset occurs, all in-flight packet locks, FIFOs, and counters are purged simultaneously.

---

## 7. Deadlock Freedom & Routing Guarantees

FlexNoC v0.3.0 employs **Dimension-Order XY Routing**:
1. A packet routes along the $X$-dimension (East or West) until $\text{curr\_x} == \text{dest\_x}$.
2. The packet then routes along the $Y$-dimension (North or South) until $\text{curr\_y} == \text{dest\_y}$.
3. Once a packet turns into the $Y$-dimension, it can **never** turn back into the $X$-dimension.

### Mathematical Proof of Deadlock Freedom:
- Channel Dependency Graph (CDG): Channels are partitioned into four disjoint sets: $X^+, X^-, Y^+, Y^-$.
- Allowed channel transitions under XY routing:
  - $X^+ \rightarrow X^+$ (East to East)
  - $X^+ \rightarrow Y^+$ (East to South)
  - $X^+ \rightarrow Y^-$ (East to North)
  - $X^- \rightarrow X^-$ (West to West)
  - $X^- \rightarrow Y^+$ (West to South)
  - $X^- \rightarrow Y^-$ (West to North)
  - $Y^+ \rightarrow Y^+$ (South to South)
  - $Y^- \rightarrow Y^-$ (North to North)
- **Forbidden Transitions**:
  - $Y^+ \rightarrow X^+$ or $X^-$ (Turns from South to East/West are impossible).
  - $Y^- \rightarrow X^+$ or $X^-$ (Turns from North to East/West are impossible).
  - $X^+ \rightarrow X^-$ or $X^- \rightarrow X^+$ (180° reversals are impossible).
- Channel Rank Function $\mathcal{R}(c)$: Assigns monotonically increasing integer ranks such that for every permitted hop $c_a \rightarrow c_b$, $\mathcal{R}(c_a) < \mathcal{R}(c_b)$.
- Therefore, the CDG contains **no directed cycles**:
  $$\text{Cycles}(CDG) = \emptyset$$
- By Dally and Seitz's Theorem, wormhole switching under an acyclic CDG is **provably deadlock-free**, provided destination endpoints consume ejected flits with bounded latency.

---

## 8. RTL Changes for Milestone M4

### 8.1 `rtl/network/mesh_top.sv`
1. **Expose Multi-Flit Parameter**:
   ```systemverilog
   parameter bit MULTI_FLIT_ENABLE = 1'b0,
   parameter int unsigned HANG_TIMEOUT_CYCLES = flexnoc_pkg::DEFAULT_HANG_TIMEOUT_CYCLES
   ```
   (Default `1'b0` ensures 100% backward compatibility for baseline regression).
2. **Expose Top-Level Diagnostic & Readiness Ports**:
   ```systemverilog
   output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0] status_framing_err,
   output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0] status_hang_alert,
   output wire                                mesh_ready
   ```
3. **Pass Parameters to Router Instances**:
   ```systemverilog
   .HANG_TIMEOUT_CYCLES (HANG_TIMEOUT_CYCLES),
   .MULTI_FLIT_ENABLE  (MULTI_FLIT_ENABLE)
   ```
4. **Aggregate Top-Level Status & Readiness**:
   ```systemverilog
   assign status_framing_err = r_status_framing_err_all;
   assign status_hang_alert  = r_status_hang_alert_all;
   assign mesh_ready         = rst_n && (&r_router_ready_all);
   ```

---

## 9. Verification & Test Plan for M4

### 9.1 Verification Suites:
1. **`tb/mesh/tb_mesh_2x2_v03.sv`**: Dedicated self-checking testbench for 2×2 multi-flit mesh (4 nodes):
   - Directed all-pairs reachability ($4 \times 3 = 12$ directed flows).
   - Packet lengths $L \in [1, 16]$.
   - Multi-hop wormhole pipeline tracing.
   - Cascaded backpressure from destination back to source.
   - Competing wormhole packets at intermediate nodes.
   - Reset during multi-hop transfer.
2. **`tb/mesh/tb_mesh_4x4_v03.sv`**: Comprehensive self-checking testbench for 4×4 multi-flit mesh (16 nodes):
   - Corner-to-corner maximum hop traversal (6 hops: $(0,0) \rightarrow (3,3)$).
   - All 240 non-local directed pairs tested.
   - High-throughput uniform random traffic.
   - Heavy hotspot traffic targeting node (1,1) from all corners.
   - Sustained multi-packet streaming with random sender bubbles.
   - Watchdog alert propagation across the mesh.

### 9.2 Independent Scoreboard Architecture:
The scoreboard records for each packet:
- `pkt_id`, `src_node`, `dst_node`, `declared_length`, `actual_flits_received`, `inject_cycle`, `eject_cycle`.
- Verifies:
  - 100% packet arrival without drop or duplication.
  - Zero payload data corruption.
  - Zero flit interleaving on any link.
  - Latency bounds $T_{\text{latency}} \ge H(src, dst) + (L - 1)$.

---

## 10. Execution Plan & Commit Strategy

1. **Commit 1**: `docs(arch): author M4 implementation plan for mesh integration and wormhole routing` (This document).
2. **Commit 2**: `feat(mesh): integrate multi-flit dual-mode and mesh readiness into mesh_top` (`mesh_top.sv` update).
3. **Commit 3**: `test(mesh): implement comprehensive 2x2 multi-flit mesh verification suite` (`tb_mesh_2x2_v03.sv`).
4. **Commit 4**: `test(mesh): implement comprehensive 4x4 multi-flit mesh and adversarial verification suite` (`tb_mesh_4x4_v03.sv`).
5. **Commit 5**: Full validation, benchmark latency/throughput execution, and final completion report.
