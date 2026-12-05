# FlexNoC v0.3.0 — Independent C3 TX Network Interface Review

**Document ID:** `FLEXNOC-V0.3.0-IND-C3-REV`
**Reviewed Branch:** `planning/v0.3.0-implementation-readiness`
**Reviewed Commit:** `4e7e92cde9e99c118644209d3072b7ac66eed4d6`
**Baseline Commits:** C1 (`88505a5` / review `9cd3aca`), C2 (`eebee9f` / review `b63b46f`), C3 (`c55a310`, `4e7e92c`)
**Reviewer:** Independent Adversarial Architecture & RTL Verification Review
**Recommendation:** **APPROVED**

---

## 1. Executive Summary

An independent, read-only adversarial review was conducted on Milestone M5 Component **C3**: the TX path of `rtl/ni/flexnoc_ni.sv` and its self-checking unit testbench `tb/unit/tb_flexnoc_ni_tx.sv`.

All git preflight checks passed on a clean working tree with stable release tags `v0.1.0` and `v0.2.0` unchanged. All independent tool reproductions passed with zero errors and zero warnings:
- `tb_flexnoc_ni_tx`: **2,579 / 2,579 checks passed** (`[ALL TESTS PASSED]`).
- `tb_tx_pkt_buffer` (C1) and `tb_tx_skid_buffer` (C2): **14,633 / 14,633** and **13,379 / 13,379** checks passed.
- M1–M4 full regression suite (`scripts/run_regression.py all`): **8 / 8 suites passed**.
- Verilator (`--lint-only -Wall`): **0 warnings, 0 errors** on both RTL and testbench.
- Yosys (`check -assert` and flattened combinational cone analysis): **0 latches / 0 problems**, and **0 combinational paths** from router ingress `in_local_ready` back to `tx_req_ready` or `tx_data_ready`.

No Critical, High, or Medium defects were found. Two minor observations (one **LOW** testbench omission of an explicit mid-`TX_INJECT` reset test despite the `T15` comment, and one **INFORMATIONAL** note on `ENDPOINT_HANG_TIMEOUT + 1` idle cycles before abort) do not block **C4** (RX NI implementation).

---

## 2. Git Preflight & Scope Verification

| Check | Expected / Verified Value | Status |
|---|---|---|
| Branch | `planning/v0.3.0-implementation-readiness` | PASS |
| Reviewed HEAD | `4e7e92cde9e99c118644209d3072b7ac66eed4d6` | PASS |
| Working tree | Clean (`git status --porcelain` empty) | PASS |
| Tag `v0.1.0` | `8c6493b2c1b379ef39b078794e297e339b1717ea` (unchanged) | PASS |
| Tag `v0.2.0` | `1d0cb0a777d638ac83e03d83a4dd565e3c050831` (unchanged) | PASS |
| C3 commits | `c55a310` (TX NI RTL/TB), `4e7e92c` (TX NI follow-up) | PASS |
| C1 & C2 RTL/TB | Unmodified since independent approval | PASS |
| RX scope | C4 RX outputs safely tied off (`rx_resp_valid=0`, `rx_data_valid=0`, `out_local_ready=0`, `rx_error=0`) | PASS |

---

## 3. Independent Validation Results

All simulations, lints, and synthesis checks were executed directly against HEAD `4e7e92cde9e99c118644209d3072b7ac66eed4d6`:

| Check | Command / Tool | Result |
|---|---|---|
| C3 TX NI unit test | `iverilog -g2012 -Irtl/common ...` + `vvp` | `Total=2579, Pass=2579, Fail=0` (`[ALL TESTS PASSED]`) |
| C1 TX packet buffer | `iverilog -g2012` + `vvp` | `Total=14633, Pass=14633, Fail=0` (`[ALL TESTS PASSED]`) |
| C2 TX skid buffer | `iverilog -g2012` + `vvp` | `Total=13379, Pass=13379, Fail=0` (`[ALL TESTS PASSED]`) |
| M1–M4 regression | `python scripts/run_regression.py all` | `8/8 Test Suites Passed` |
| Verilator RTL lint | `verilator_bin --lint-only -Wall -Wno-DECLFILENAME -Irtl/common ...` | Exit `0` (0 warnings, 0 errors) |
| Verilator TB lint | `verilator_bin --lint-only -Wall -Wno-DECLFILENAME -Irtl/common ...` | Exit `0` (0 warnings, 0 errors) |
| Yosys synthesis check | `read_verilog -sv ...; hierarchy -top flexnoc_ni; proc; opt; check -assert` | `0 problems`, 0 latches (`212` cells total: `11 $adffe`, `18 $dffe`) |
| Yosys ready isolation | `flatten; proc; opt; select -list w:tx_req_ready %ci*:-$adffe:-$dffe w:in_local_ready %i` (and `w:tx_data_ready`) | Both empty (0 combinational path from `in_local_ready`) |

---

## 4. TX FSM, Timeout-Boundary & Abort Audit

### 4.1 State Machine & Request Validation (`rtl/ni/flexnoc_ni.sv`)
- `tx_state_t` defines 4 states: `TX_IDLE`, `TX_COLLECT`, `TX_ABORT`, `TX_INJECT`.
- `tx_req_ready = system_init_done && (tx_state == TX_IDLE) && pkt_buf_empty && !skid_valid` ensures a new request is never accepted while `system_init_done == 0` or while any flit from a prior packet remains in `u_tx_pkt_buf` or `u_tx_skid`.
- `tx_req_legal` validates `tx_len` within `[MIN_PKT_LEN (1), MAX_PKT_LEN (16)]` and `(tx_dest_x < MESH_WIDTH) && (tx_dest_y < MESH_HEIGHT)`.
- Illegal requests (`tx_req_fire && !tx_req_legal`) pulse `tx_error <= 1'b1`, remain in `TX_IDLE`, and perform zero writes to `u_tx_pkt_buf`.
- Legal single-flit requests (`tx_len == 1`) push `FLIT_SINGLE` and transition directly to `TX_INJECT`. Multi-flit requests (`tx_len > 1`) push `FLIT_HEAD`, latch `tx_latched_len <= 4'(tx_len - 1)`, `tx_latched_id <= tx_pkt_id`, reset `watchdog_cnt <= '0`, set `collect_idx <= 4'd1`, and enter `TX_COLLECT`.

### 4.2 Watchdog & F-R3-01 Boundary Race Resolution
- In `TX_COLLECT`, the `if (tx_data_fire)` branch has strict priority over `else if (watchdog_hit)` (`flexnoc_ni.sv:294-309`).
- When `tx_data_fire` and `watchdog_cnt == WD_WIDTH'(ENDPOINT_HANG_TIMEOUT)` coincide on the exact same `posedge clk`:
  - `tx_data_fire` wins, resetting `watchdog_cnt <= '0`, pushing the accepted flit, and either advancing `collect_idx` (non-final) or transitioning to `TX_INJECT` (final). `tx_error` is not pulsed and the packet completes cleanly.
- If `!tx_data_fire` when `watchdog_cnt == WD_WIDTH'(ENDPOINT_HANG_TIMEOUT)`, `watchdog_hit` triggers `tx_error <= 1'b1` and transitions to `TX_ABORT`.

### 4.3 Abort & Buffer Flush Isolation
- In `TX_ABORT`, `pkt_buf_flush = (tx_state == TX_ABORT)` clears `u_tx_pkt_buf` synchronously on the next `posedge clk` and transitions `tx_state <= TX_IDLE`.
- Because `skid_in_valid = (tx_state == TX_INJECT) && pkt_buf_pop_valid` and `pkt_buf_pop_ready = (tx_state == TX_INJECT) && skid_in_ready`, zero flits can ever leave `u_tx_pkt_buf` into `u_tx_skid` or `in_local` during `TX_COLLECT` or `TX_ABORT`.

---

## 5. Buffer Handshake & `local_tail_fire` Completion Proof

The TX datapath forms a strict two-stage FIFO pipeline:
`u_tx_pkt_buf` (C1, 16-flit FWFT) $\rightarrow$ `u_tx_skid` (C2, 2-entry registered skid) $\rightarrow$ `in_local`.

`local_tail_fire` is defined at `flexnoc_ni.sv:167-168` as:
```systemverilog
wire local_tail_fire = (tx_state == TX_INJECT) && pkt_buf_empty && (skid_count == 2'd1) &&
                       in_local_valid && in_local_ready;
```

**Correctness Proof:**
1. **Entry invariant:** `TX_INJECT` is entered if and only if all $L \in [1, 16]$ flits of a legal packet have been pushed into `u_tx_pkt_buf`, with the $L$-th (last) flit tagged `FLIT_SINGLE` ($L=1$) or `FLIT_TAIL` ($L>1$), while `u_tx_skid` is empty (`!skid_valid`).
2. **No new writes:** During `TX_INJECT`, `tx_req_ready == 0` and `tx_data_ready == 0`, so `pkt_buf_push_valid == 0`. Total remaining flits $R = \text{pkt\_buf\_count} + \text{skid\_count}$ starts at $L \ge 1$ and decrements by 1 exclusively on `in_local_valid && in_local_ready`.
3. **FIFO monotonicity:** Flits move strictly in FIFO order from `u_tx_pkt_buf` to `u_tx_skid` whenever `u_tx_skid` has space (`skid_in_ready == 1`), so the $L$-th flit (`FLIT_SINGLE` or `FLIT_TAIL`) is strictly the last flit in the combined queue.
4. **Biconditional equivalence:** At any cycle in `TX_INJECT`, `pkt_buf_empty && (skid_count == 2'd1)` holds if and only if $R = 0 + 1 = 1$, which means the single remaining flit at the head of `u_tx_skid` (`in_local_data`) is the final flit (`FLIT_SINGLE` or `FLIT_TAIL`).
5. **No premature or post-TAIL firing:** It cannot assert before the final flit (since $R \ge 2$ implies `!pkt_buf_empty || skid_count == 2`), cannot assert after the final flit (since `local_tail_fire` transitions `tx_state <= TX_IDLE`), and cannot false-trigger during bubbles or aborts (`tx_state != TX_INJECT`).

---

## 6. Ready/Valid Timing & Registered Output Isolation

- `in_local_valid` and `in_local_data` are driven directly from `u_tx_skid.out_valid` and `u_tx_skid.out_data`, which are purely registered outputs (`tx_skid_buffer.sv`).
- `tx_req_ready` and `tx_data_ready` depend only on registered state (`system_init_done`, `tx_state`, `pkt_buf_empty`, `skid_valid`, `pkt_buf_push_ready`).
- `tx_req_ready` does not depend on `tx_req_valid`, and `tx_data_ready` does not depend on `tx_data_valid`.
- Yosys flattened cone verification confirms zero combinational path from `in_local_ready` to `tx_req_ready` or `tx_data_ready`.

---

## 7. Findings Summary

| ID | Severity | Location | Description | Impact / Action |
|---|---|---|---|---|
| **F-C3-01** | **LOW** | `tb/unit/tb_flexnoc_ni_tx.sv:475-491` | Comment on line 475 lists `13, 14, 15. Reset during TX_COLLECT, TX_ABORT, and TX_INJECT`, but lines 476–490 only invoke `apply_reset()` during `TX_COLLECT` (`T13`) and `TX_ABORT` (`T14`); an explicit `apply_reset()` mid-`TX_INJECT` test (`T15`) is omitted. | Non-blocking: RTL async reset (`always_ff @(posedge clk or negedge rst_n)`) is uniform across all TX FFs and verified via Yosys/Verilator. May be added in C4/C5 integration TB. |
| **F-C3-02** | **INFO** | `rtl/ni/flexnoc_ni.sv:166, 304` | `watchdog_cnt` starts at `0` and aborts on `watchdog_cnt == ENDPOINT_HANG_TIMEOUT` without `tx_data_fire`, giving `ENDPOINT_HANG_TIMEOUT + 1` idle posedges before `TX_ABORT` (consistent with `T09`/`T10`/`T11`). | Informational only; RTL and TB agree. |

---

## 8. Final Recommendation

**APPROVED** — C3 (`rtl/ni/flexnoc_ni.sv` TX datapath/FSM and `tb/unit/tb_flexnoc_ni_tx.sv`) satisfies all M5 architecture, interface contract, timing isolation, and verification requirements. Component **C4 (RX Network Interface)** is authorized to proceed.
