# FlexNoC v0.3.0 — Atomic Implementation Roadmap & Performance Methodology

- **Document Version**: 1.0 (Architecture Implementation Baseline)
- **Status**: **APPROVED ROADMAP SPECIFICATION**
- **Milestone**: M0 (Readiness Audit & Plan Freeze)
- **Target Release**: FlexNoC v0.3.0
- **Base Commit**: `1d0cb0a777d638ac83e03d83a4dd565e3c050831` (v0.2.0 Baseline)
- **Branch**: `planning/v0.3.0-implementation-readiness`
- **Associated Documents**:
  - `docs/architecture/FLEXNOC_V0.3.0_MULTI_FLIT_SPEC.md`
  - `docs/architecture/FLEXNOC_V0.3.0_PACKET_FORMAT.md`
  - `docs/architecture/FLEXNOC_V0.3.0_ROUTER_STATE_MACHINE.md`
  - `docs/architecture/FLEXNOC_V0.3.0_VERIFICATION_PLAN.md`
  - `docs/architecture/FLEXNOC_V0.3.0_IMPLEMENTATION_READINESS.md`
  - `docs/architecture/FLEXNOC_V0.3.0_RTL_IMPACT_ANALYSIS.md`
  - `docs/architecture/FLEXNOC_V0.3.0_PROTOCOL_CONTRACTS.md`

---

## 1. Executive Summary & Gated Milestone Methodology

This roadmap defines the atomic, staged execution plan for implementing **FlexNoC v0.3.0 Multi-Flit Packet Switching**. To eliminate integration risks, each milestone (M0 through M7) is completely decoupled, contains strict entry and exit criteria, mandates unit verification and synthesis checks, and requires explicit maintainer authorization before subsequent milestone execution commences.

```mermaid
flowchart TD
    M0["M0: Readiness Audit & Plan Freeze (CURRENT)"] --> M1["M1: Package & Framing Types"]
    M1 --> M2["M2: Output Reservation Logic (ORC)"]
    M2 --> M3["M3: Router Multi-Flit Integration (IPC + Router)"]
    M3 --> M4["M4: Mesh Multi-Flit Integration (2x2 & 4x4)"]
    M4 --> M5["M5: Multi-Flit Verification Suite (30 Test Suites)"]
    M5 --> M6["M6: Performance Sweeps (L=1,2,4,8,16)"]
    M6 --> M7["M7: Synthesis Gate Audit & Release Notes"]
```

---

## 2. Atomic Milestone Breakdown (M0 to M7)

### Milestone M0: Readiness Audit and Plan Freeze
- **Scope**: Comprehensive specification consistency audit, RTL impact breakdown, protocol behavioral contracts, and execution roadmap authoring.
- **Prerequisites**: Stable v0.2.0 tag (`1d0cb0a777d638ac83e03d83a4dd565e3c050831`) on `main`.
- **Target Files**:
  - `docs/architecture/FLEXNOC_V0.3.0_IMPLEMENTATION_READINESS.md`
  - `docs/architecture/FLEXNOC_V0.3.0_RTL_IMPACT_ANALYSIS.md`
  - `docs/architecture/FLEXNOC_V0.3.0_PROTOCOL_CONTRACTS.md`
  - `docs/architecture/FLEXNOC_V0.3.0_IMPLEMENTATION_ROADMAP.md`
- **Verification Deliverables**:
  - `git diff --check` passes with zero whitespace/formatting defects.
  - Zero modifications to synthesizable RTL (`rtl/`) or existing testbenches (`tb/`).
- **Entry Criteria**: v0.2.0 release merged and published.
- **Exit Criteria**: All four architecture deliverables authored, committed to `planning/v0.3.0-implementation-readiness`, and reviewed for readiness sign-off.

---

### Milestone M1: Package and Framing Definitions
- **Scope**: Update `flexnoc_pkg.sv` to support `flit_type_e` encodings, bitfield widths, next-state counter sizing, framing constructors, and payload getters. Author unit testbench for framing validation.
- **Dependencies**: Approved M0 milestone.
- **Target Files**:
  - `rtl/common/flexnoc_pkg.sv`
  - `tb/unit/tb_pkg_framing.sv` (new unit testbench)
- **Verification Deliverables**:
  - Verilator lint clean: `verilator --lint-only -Wall rtl/common/flexnoc_pkg.sv`.
  - 100% pass on `tb_pkg_framing.sv`: tests binary encodings, bitfield packing/unpacking, and length decoding ($4'(L-1) \to 5'd1..5'd16$).
- **Synthesis Checks**: None (package only).
- **Entry Criteria**: M0 sign-off approved.
- **Exit Criteria**: Verilator lint clean, unit framing tests passing, backward compatibility functions validated.

---

### Milestone M2: Output Reservation Logic (ORC)
- **Scope**: Implement Output Reservation Controller (ORC) logic. Integrate packet-completion priority pointer advance into `round_robin_arbiter.sv` control path.
- **Dependencies**: M1 completion.
- **Target Files**:
  - `rtl/arbitration/round_robin_arbiter.sv`
  - `tb/unit/tb_output_reservation.sv` (new unit testbench)
- **Verification Deliverables**:
  - Unit testbench verifying:
    1. Lock assertion on `FLIT_HEAD` acceptance edge.
    2. Zero unreserved cycle gap between header and first body flit.
    3. Complete masking of competing requests while locked.
    4. Release on `FLIT_TAIL` or early tail anomaly.
    5. Priority pointer advance strictly on packet completion.
- **Synthesis Checks**: Yosys synthesis of standalone arbiter + ORC block confirms zero inferred latches.
- **Entry Criteria**: M1 exit criteria satisfied.
- **Exit Criteria**: Unit tests pass 100%, zero latch inference, zero crossbar interleaving under continuous multi-port contention.

---

### Milestone M3: Router Multi-Flit Integration
- **Scope**: Integrate Ingress Port Controllers (IPCs) and ORCs into `flexnoc_router.sv`. Implement combinational `flit_count_next` evaluation and framing anomaly trapping (`ANOM-01` to `ANOM-09`).
- **Dependencies**: M2 completion.
- **Target Files**:
  - `rtl/router/flexnoc_router.sv`
  - `tb/router/tb_router_multi_flit.sv` (new router-level testbench)
- **Verification Deliverables**:
  - Verilator lint clean on `flexnoc_router.sv`.
  - Single-router multi-flit suite covering:
    - 2-to-16 flit streaming transfers.
    - Zero counter drift under backpressure stalls (`out_ready=0`).
    - FWFT dequeue and egress handshake synchronization.
    - Framing anomaly detection (`ANOM-01` to `ANOM-09`).
- **Synthesis Checks**: Yosys gate synthesis confirms router tile area scales within projected $+42.5\%$ envelope.
- **Entry Criteria**: M2 exit criteria satisfied.
- **Exit Criteria**: 100% single-router multi-flit tests pass, zero latch warnings, timing slack positive.

---

### Milestone M4: Mesh Multi-Flit Integration
- **Scope**: Integrate multi-flit routers into `mesh_top.sv`. Implement Coordinated Network Reset protocol aggregation and `mesh_ready` handshake logic.
- **Dependencies**: M3 completion.
- **Target Files**:
  - `rtl/network/mesh_top.sv`
  - `tb/network/tb_mesh_multi_flit.sv` (new multi-router testbench)
- **Verification Deliverables**:
  - Multi-hop wormhole traversal across 2x2 and 4x4 mesh topologies.
  - Coordinated reset validation: synchronous reset pulse clears active locks and returns `mesh_ready = 1`.
  - Channel rank monotonicity verification ($\mathcal{R}(c_a) < \mathcal{R}(c_b)$).
- **Synthesis Checks**: Yosys generic synthesis of 2x2 mesh confirms clean top-level netlist.
- **Entry Criteria**: M3 exit criteria satisfied.
- **Exit Criteria**: All multi-hop routes deliver packets with 100% data integrity; `mesh_ready` handshake clean.

---

### Milestone M5: Multi-Flit Verification Suite
- **Scope**: Expand verification environment to implement all 30 test suites (TC-MF-01 to TC-MF-30). Implement dedicated crossbar guard monitor and dynamic packet reassembly scoreboard.
- **Dependencies**: M4 completion.
- **Target Files**:
  - `tb/network/tb_mesh_regression.sv`
  - `tb/common/flexnoc_scoreboard.sv`
  - `tb/common/flexnoc_crossbar_guard.sv`
- **Verification Deliverables**:
  - 256 all-pairs regression across $L \in [1, 16]$.
  - Zero crossbar interleaving detected across $\ge 1,000,000$ simulated flits.
  - 100% pass on all 30 suites (TC-MF-01 through TC-MF-30).
- **Synthesis Checks**: Full testbench lint clean in Verilator.
- **Entry Criteria**: M4 exit criteria satisfied.
- **Exit Criteria**: Full regression passes with zero failures, zero warnings, zero dropped/duplicated flits.

---

### Milestone M6: Performance Sweep and Baseline Comparison
- **Scope**: Execute standardized benchmark sweeps comparing v0.3.0 against v0.2.0 baseline. Sweep packet lengths $L \in \{1, 2, 4, 8, 16\}$ across uniform random, transpose, and hotspot traffic patterns.
- **Dependencies**: M5 completion.
- **Target Files**:
  - `scripts/run_experiments.py` (multi-flit sweep enhancements)
  - `benchmarks/data/v0.3.0/multi_flit_sweep.csv`
  - `benchmarks/data/v0.3.0/multi_flit_sweep.json`
  - `docs/performance-methodology.md` (methodology update)
- **Verification Deliverables**:
  - Exported CSV/JSON benchmark data.
  - Automated validation via hardened `validate_benchmark_data()`.
- **Synthesis Checks**: Timing simulation validation under maximum injection rate.
- **Entry Criteria**: M5 exit criteria satisfied.
- **Exit Criteria**: Full 120-point benchmark sweep executed, validated, and documented.

---

### Milestone M7: Synthesis and Documentation Release
- **Scope**: Final Yosys gate-level synthesis audit, area/timing report generation, release documentation authoring, and v0.3.0 release packaging.
- **Dependencies**: M6 completion.
- **Target Files**:
  - `docs/releases/FLEXNOC_V0.3.0_RELEASE_NOTES.md`
  - `docs/synthesis-report.md`
  - `docs/verification-results.md`
- **Verification Deliverables**:
  - Formal gate count audit comparing v0.2.0 vs v0.3.0.
  - Final full RTL regression pass.
  - Clean `git diff --check`.
- **Synthesis Checks**: Formal Yosys generic gate count reports for single router, 2x2 mesh, and 4x4 mesh.
- **Entry Criteria**: M6 exit criteria satisfied.
- **Exit Criteria**: All release artifacts generated, signed off by architecture and verification leads.

---

## 3. Comparative Performance Methodology (v0.2.0 vs v0.3.0)

To rigorously quantify the architectural benefits and trade-offs of multi-flit switching, FlexNoC v0.3.0 adopts a standardized comparative performance methodology:

```
Performance Metric          Baseline v0.2.0 Single-Flit         v0.3.0 Multi-Flit Wormhole Switching
----------------------------------------------------------------------------------------------------
Payload Efficiency          14 bits / 32-bit flit (43.8%)        Head: 10b (31.3%), Body/Tail: 22b (68.8%)
                            (Single flit only)                   16-Flit Packet: 340b / 512b (66.4%) [+51.6%]
Arbitration Overhead        1 arbitration per 14b payload        1 arbitration per packet (up to 340b payload)
Network Saturation Point    ~0.42 flits/node/cycle               Characterized for L in {1, 2, 4, 8, 16}
Head-of-Line (HOL) Block    Limited to single-flit buffers       Analyzed across wormhole reservation chains
Zero-Load Packet Latency    H * 2 cycles                         H * 2 + (L - 1) cycles
```

### 3.1 Parameterized Sweep Matrix
1. **Packet Lengths**: $L \in \{1, 2, 4, 8, 16\}$ flits.
2. **Workload Patterns**:
   - **Uniform Random**: Destination uniformly distributed across all $N-1$ other nodes.
   - **Transpose**: Node $(x, y)$ targets node $(y, x)$. Stresses bisection bandwidth.
   - **Hotspot**: 30% of traffic directed to Node 0; remaining 70% uniformly distributed.
3. **Injection Rates**: 10 points per workload:
   $$\lambda \in [0.02, 0.05, 0.10, 0.15, 0.20, 0.25, 0.30, 0.35, 0.40, 0.50] \text{ packets/node/cycle}$$
4. **Simulation Horizon**: 10,000 cycles per point with 2,000 cycle warm-up.

### 3.2 Evaluation Metrics
- **Flit-Level Throughput ($\gamma_{\text{flit}}$)**: Total flits received / (total cycles $\times$ total nodes).
- **Packet-Level Throughput ($\gamma_{\text{pkt}}$)**: Total packets received / (total cycles $\times$ total nodes).
- **Useful Payload Throughput ($\gamma_{\text{payload}}$)**: Total payload bits delivered / total cycles.
- **Average Packet Latency ($T_{\text{avg}}$)**: $\frac{1}{P} \sum_{k=1}^P (T_{\text{tail\_eject}} - T_{\text{head\_inject}})$.
- **Buffer Occupancy Distribution**: Per-cycle histogram of FIFO occupancy across all mesh ingress ports.
- **Head-of-Line (HOL) Blocking Fraction**: Percentage of stalled cycles where FIFO head is blocked while downstream queue is available.

---

## 4. Synthesis and Area Tracking Plan

All gate counts will be tracked across milestones using Yosys generic technology synthesis (`synth -top <module>`):

```
Target Entity          Baseline v0.2.0 Area    Target v0.3.0 Area    Allowable Threshold    Tracking Point
----------------------------------------------------------------------------------------------------------
flexnoc_pkg            N/A                     N/A                   N/A                    M1
round_robin_arbiter    175 gates               175 gates             0% growth              M2
flexnoc_router         1,210 gates             1,725 gates           +45% max growth        M3
mesh_top (2x2)         4,840 gates             6,900 gates           +45% max growth        M4
mesh_top (4x4)         19,360 gates            27,600 gates          +45% max growth        M4, M7
```

- **Latches**: Zero inferred latches allowed (`check -assert` must pass).
- **Timing Closure**: Setup slack $\ge 3.0\text{ ns}$ at 100 MHz target clock in generic synthesis.
