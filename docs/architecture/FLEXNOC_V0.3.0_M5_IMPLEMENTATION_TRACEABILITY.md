# FlexNoC v0.3.0 — M5 Implementation Traceability Matrix
## Requirements-to-RTL-to-Verification Mapping (34 Planned Scenarios)

- **Document Version:** 1.0.0
- **Status:** Traceability & Verification Plan (Pre-RTL — No Tests Executed Yet)
- **Date:** 2026-12-03
- **Approved Architecture Baseline:** `025605f06a47b22d5a2a56f31c1e82a4c772bea8`

---

### 1. Summary of Planned Coverage

- **Baseline Scenarios (`TC-NI-01` through `TC-NI-30`):** 30 scenarios from `FLEXNOC_V0.3.0_M5_VERIFICATION_PLAN.md` v1.2.0.
- **Additional Implementation-Level Scenarios (`TC-NI-31` through `TC-NI-34`):** 4 implementation-specific tests covering the F-R3-01 exact boundary priority race, standalone `tx_pkt_buffer` boundary/overflow/underflow/flush verification, standalone `tx_skid_buffer` boundary/throughput verification, and end-to-end `Latency_total(H, L) = H + 2L + 3` verification across $H=1..6, L \in \{1, 2, 4, 8, 16\}$.
- **Total Planned Scenarios:** **34 scenarios** across 6 testbenches (`tb_tx_pkt_buffer`, `tb_tx_skid_buffer`, `tb_flexnoc_ni`, `tb_ni_loopback`, `tb_system_2x2_v03`, `tb_system_4x4_v03`). *(Zero tests executed during planning.)*

---

### 2. Full End-to-End Traceability Matrix

| Architecture Requirement | Target RTL Module(s) | Testbench | Test Case(s) | Expected Result, Scoreboard & Assertions |
|---|---|---|---|---|
| **TX Store-and-Forward Collection & Header/Body/Tail Assembly** (`F-R2-01`) | `flexnoc_ni` (`TX_COLLECT`), `tx_pkt_buffer` | `tb_flexnoc_ni` | `TC-NI-01`, `TC-NI-09`, `TC-NI-11` | Complete $L=4$ packet collected before `TX_INJECT`; 50 consecutive packets preserve exact HEAD/BODY/TAIL bit fields & `tx_done` 1-cycle mutex pulse (`p_tx_done_mutex_pulse`). |
| **Cut-Through RX Streaming & Reassembly** (`F-01`) | `flexnoc_ni` (`RX_IDLE`, `RX_STREAM_*`), `input_fifo` | `tb_flexnoc_ni`, `tb_ni_loopback` | `TC-NI-02`, `TC-NI-05`, `TC-NI-10` | `rx_rsp_valid=1` on `FLIT_HEAD` (`p_cut_through_rx_immediate`); $L=16$ streams through Depth-4 `input_fifo` with `fifo_count <= 1` and zero deadlock. |
| **`FLIT_SINGLE` 14-Bit Payload Symmetry** (`F-R2-02`) | `flexnoc_ni` | `tb_flexnoc_ni`, `tb_ni_loopback` | `TC-NI-03` | `L=1` checkerboard `14'h2AAA`, `14'h1555` preserved across `tx_head_payload[13:0]` -> `FLIT_SINGLE` -> `rx_head_payload[13:0]` with zero loss of `[13:10]`. |
| **Minimum Multi-Flit ($L=2$) & Boundary Padding** (`F-06`) | `flexnoc_ni` | `tb_flexnoc_ni`, `tb_ni_loopback` | `TC-NI-04`, `TC-NI-06` | $L=2$ delivers $10+22=32$ bits (`FLIT_HEAD` + `FLIT_TAIL`, 0 BODYs); all-0, all-1, alternating, and partial-word padding match bit-exact. |
| **Real `FLIT_TAIL` Stability Under Backpressure** (`F-R2-01`) | `flexnoc_ni` (`TX_INJECT`), `tx_skid_buffer` | `tb_flexnoc_ni` | `TC-NI-07` | With `in_local_ready=0` when real `FLIT_TAIL` presents, `in_local_valid` & `in_local_data` hold strictly stable until `in_local_ready=1`; `tx_done` fires on handshake. |
| **RX Backpressure Propagation at All Phases** (`F-01`) | `flexnoc_ni`, `input_fifo` | `tb_flexnoc_ni`, `tb_system_4x4_v03` | `TC-NI-08` | Deasserting `rx_rsp_ready` / `rx_data_ready` on HEAD, BODY1, mid-BODY, TAIL fills `u_rx_fifo` to `4`, sets `out_local_ready=0`, resumes with 0 drops/corruptions. |
| **Same-NI Full-Duplex TX & RX Concurrency** | `flexnoc_ni` | `tb_flexnoc_ni`, `tb_ni_loopback` | `TC-NI-12` | Outgoing TX stalled on `in_local_ready=0` does not impede incoming RX $L=8$ cut-through streaming on same NI. |
| **Tri-Tier Readiness & Quiescence Ownership** (`F-02`, `F-R2-03`) | `mesh_ni_top`, `flexnoc_ni` | `tb_system_2x2_v03` | `TC-NI-13`, `TC-NI-14`, `TC-NI-15` | 4 NIs assert `tx_req_ready=1` simultaneously; `system_init_done` remains `1'b1` (`p_system_init_done_stability`); `system_quiescent=0` during active/skid/buffered traffic and `1` only post-drain. |
| **Invalid Request & Malformed Framing Guard** | `flexnoc_ni` | `tb_flexnoc_ni` | `TC-NI-17`, `TC-NI-18`, `TC-NI-23` | `tx_dest >= MESH_WIDTH/HEIGHT` or `tx_len == 0 / 17` pulses `tx_error=1` with 0 flits injected; ANOM-01/04/07 at RX asserts `rx_error=1` & `status_framing_err != 0`. |
| **Endpoint Timeout & Local `TX_ABORT` (No Emergency TAIL)** (`F-R2-01`) | `flexnoc_ni` (`TX_COLLECT`, `TX_ABORT`), `tx_pkt_buffer` | `tb_flexnoc_ni`, `tb_system_2x2_v03` | `TC-NI-19`, `TC-NI-20`, `TC-NI-21` | Stall after HEAD, mid-BODY, or before TAIL hits `ENDPOINT_HANG_TIMEOUT` -> `TX_ABORT` flushes buffer, pulses `tx_error=1`, injects 0 flits (`p_tx_abort_no_inject`), even when `in_local_ready=0`; router `status_framing_err == 0`. |
| **Timeout Boundary Priority (`tx_data_fire > watchdog_hit`)** (`F-R3-01`) | `flexnoc_ni` (`TX_COLLECT`) | `tb_flexnoc_ni` | `TC-NI-22`, `TC-NI-31` | (a) Final `FLIT_TAIL` `tx_data_fire` on `watchdog_cnt == ENDPOINT_HANG_TIMEOUT` enters `TX_INJECT` cleanly (`tx_error=0`, `tx_done=1`); (b) Non-final BODY `tx_data_fire` on exact boundary resets `watchdog_cnt=0` and completes packet. |
| **Reset Across TX, Abort, RX & Router Watchdog** | `flexnoc_ni`, `mesh_ni_top` | `tb_flexnoc_ni`, `tb_system_2x2_v03` | `TC-NI-24`, `TC-NI-25` | `rst_n=0` mid-`TX_COLLECT`/`TX_ABORT`/`TX_INJECT`/`RX_STREAM` clears all buffers/FSMs & re-inits `system_init_done`; stalled `TX_INJECT` holds real TAIL while router ORC `hang_alert=1`. |
| **Local `tx_done` vs. End-to-End Completion** (`F-04`) | `flexnoc_ni`, `mesh_ni_top` | `tb_ni_loopback`, `tb_system_2x2_v03` | `TC-NI-26` | `tx_done` pulses on local `in_local` handoff; application request/response correlated via 8-bit `pkt_id`. |
| **2-Entry TX Skid Buffer Mechanics** (`F-R2-04`) | `tx_skid_buffer`, `flexnoc_ni` | `tb_tx_skid_buffer`, `tb_flexnoc_ni` | `TC-NI-27`, `TC-NI-28`, `TC-NI-32` | Simultaneous push/pop sustains 1 flit/cycle (`skid_count=1`); `0->1->2->1->0` full/empty transitions, pointer wraparound, zero `in_local_ready` combinational path. |
| **16-Flit TX Packet Buffer Primitive** (`F-R2-01`) | `tx_pkt_buffer` | `tb_tx_pkt_buffer` | `TC-NI-33` | Standalone unit test: fill to `16` (`full=1`), overflow guard, read to `0` (`empty=1`), underflow guard, pointer wraparound across bursts, 1-cycle synchronous `flush`, async/sync `rst_n`. |
| **RX FIFO `2'b11` Occupancy Semantics** (`F-R2-05`) | `input_fifo`, `flexnoc_ni` | `tb_flexnoc_ni` | `TC-NI-29` | Continuous 16-flit RX streaming keeps `rx_fifo_count == 1` (`0->1->1..1->0`); full `2'b01` drops `4->3`. |
| **System-Level 2×2 & 4×4 Contention, Integrity & Latency** | `mesh_ni_top`, `flexnoc_ni`, `mesh_top` | `tb_system_2x2_v03`, `tb_system_4x4_v03` | `TC-NI-16`, `TC-NI-30`, `TC-NI-34` | 12-pair (2×2) & 240-pair (4×4) sweeps + 4-way hotspot at Node 5 pass with 100% bit-exact payload, 0 interleaving, and `Latency_total(H, L) = H + 2L + 3` verified across $H=1..6, L \in \{1,2,4,8,16\}$. |

---

### 3. Baseline Verification & Synthesis Acceptance Requirements (`F-R3-03`)

- **Baseline Preservation:** `scripts/run_regression.py all` (8/8 suites), `tb_router_v03` (96/96), `tb_mesh_2x2_v03` (50/50), and `tb_mesh_4x4_v03` (28/28) must continue to pass 100%.
- **Structural & Lint Gates:** Verilator `--lint-only -Wall -Wno-DECLFILENAME` 0 errors/warnings; Yosys `check -assert` 0 latches/loops; Yosys `stat` recorded and compared against analytical baselines (`794` FFs all-FF / `282` FFs LUTRAM, `~240` LUTs per NI).
