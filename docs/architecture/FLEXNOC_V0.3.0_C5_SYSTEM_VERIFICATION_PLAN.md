# FlexNoC v0.3.0 — C5 System-Level Verification Plan

**Document ID:** `FLEXNOC-V0.3.0-C5-VERIF-PLAN`
**Branch:** `planning/v0.3.0-implementation-readiness`
**Baseline HEAD:** `c315ae5590b59837c67c6ff7785f1431d51b9f11`

---

## 1. Verification Methodology & Scope

C5 verification validates end-to-end packet transport across `mesh_ni_top` (`flexnoc_ni` + `mesh_top` with `MULTI_FLIT_ENABLE = 1'b1`) using independent per-node scoreboards (`exp_pkt_q[NODE_ID]`) and bounded cycle watchdogs.

- **Architectural vs. Dynamic Evidence:** Deadlock freedom for $L > 4$ cut-through RX and wormhole XY routing is established architecturally (`M5_NI_ARCHITECTURE.md` §4.3); simulation provides bounded dynamic verification across directed, contention, backpressure, reset, and randomized scenarios.

---

## 2. System-Level Verification Matrix

| Scenario ID | Scenario | Topology | Observable Signals & Expected Results |
|---|---|---|---|
| `SYS-1X1-ELAB` | 1×1 elaboration & loopback check | 1×1 (if `mesh_top` compiles) | Compile/lint check of `MESH_WIDTH=1, MESH_HEIGHT=1`; document if `mesh_top` `[0:-1]` requires waiver/exclusion |
| `SYS-2X2-RESET` | Reset assertion, release & readiness | 2×2 | `rst_n=0` -> `mesh_ready=0`, `system_init_done=0`, `tx_req_ready=0`; cycle 1 `mesh_ready=1`; cycle 2 `system_init_done=1` & `system_quiescent=1` |
| `SYS-2X2-SINGLE` | Endpoint-to-endpoint `FLIT_SINGLE` ($L=1$) | 2×2 | `rx_rsp_valid=1`, `rx_last=1`, `rx_len=1`, 14-bit `rx_head_payload` exact |
| `SYS-2X2-MULTI` | Multi-flit $L=2$ and $L=16$ | 2×2 | `rx_rsp_valid` followed by `rx_data_valid` stream, `rx_last=1` on final flit, 0 interleaving |
| `SYS-2X2-XY` | Horizontal, vertical, and multi-hop XY routes | 2×2 | `(0,0)->(1,0)`, `(0,0)->(0,1)`, `(0,0)->(1,1)` deliver to exact destination `NODE_ID` |
| `SYS-2X2-OPP` | Opposite-direction simultaneous traffic | 2×2 | `(0,0)<->(1,1)` concurrent bidirectional streams complete without collision |
| `SYS-2X2-CONC` | Simultaneous 4-node injection | 2×2 | All 4 `tx_req_ready` high simultaneously; `system_init_done` stays `1`; `system_quiescent` drops to `0` during flight and returns to `1` after drain |
| `SYS-2X2-CONT` | Contention on shared output | 2×2 | Nodes `(0,0)` and `(1,0)` both target `(1,1)` simultaneously; atomic packet serialization, 0 flit interleaving |
| `SYS-2X2-BP` | Endpoint RX & router backpressure | 2×2 | Receiver stalls `rx_data_ready=0` on $L=16$ for 15 cycles; wormhole stalls upstream; lossless recovery when `rx_data_ready=1` |
| `SYS-2X2-TXDONE` | Local `tx_done` semantics | 2×2 | `tx_done[src]` pulses on `in_local` handoff before `rx_last[dst]` fires on multi-hop path |
| `SYS-2X2-ACTIVE-RST` | Reset while traffic is active | 2×2 | Assert `rst_n=0` mid-flight; all valids/readies clear, `system_init_done` re-latches after release, clean post-reset packet passes |
| `SYS-2X2-ERR` | Per-NI error & anomaly visibility | 2×2 | Invalid TX request (`L=0` / OOB) pulses `tx_error[n]` only on node `n` with 0 flits injected; RX anomaly flags `rx_error[m]` / `ni_status_framing_err` |
| `SYS-2X2-ALLPAIRS` | All 12 directed `(src != dst)` pairs | 2×2 | 100% bit-exact delivery, 0 loss/duplication/misdelivery |
| `SYS-4X4-ALLPAIRS` | All 240 directed `(src != dst)` pairs | 4×4 | 100% bit-exact delivery across $L \in \{1,2,4,8,16\}$ |
| `SYS-4X4-HOTSPOT` | 4-way hotspot onto Node 5 `(1,1)` | 4×4 | Nodes 1, 4, 6, 9 inject $L=8$ to Node 5 concurrently; fair arbitration, 0 interleaving |
| `SYS-4X4-LATENCY` | Uncontended latency sweep | 4×4 | Measure `tx_req_fire` to `rx_last` fire: verify $H + 2L + 3$ |
| `SYS-RAND` | Deterministic-seed randomized multi-endpoint traffic | 2×2 & 4×4 | Independent per-node scoreboards, random lengths/destinations/stalls, bounded watchdog |

---

## 3. Performance & Structural Resource Accounting

- **Dynamic Metrics (Simulation):** End-to-end packet latency ($H + 2L + 3$ baseline), injection & delivery throughput (flits/cycle/node), hotspot fairness, contention stall cycles, and buffer occupancy.
- **Structural Metrics (Yosys `stat`, Non-PPA):** Generic cell counts, sequential FF counts (`$adff`/`$adffe`/`$dffe`), 0 latches, and 0 combinational ready loops for 2×2 and 4×4 `mesh_ni_top`. (Not reported as FPGA LUTs, BRAM, timing, or physical PPA.)
