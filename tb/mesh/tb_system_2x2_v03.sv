// ==============================================================================
// File: tb_system_2x2_v03.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: Self-checking 2x2 end-to-end system verification suite for
//              FlexNoC v0.3.0 (C5-B: mesh_ni_top with 4 NIs + multi-flit mesh).
//              Validates reset/readiness, all 12 directed pairs, lengths 1..16,
//              XY routing paths, concurrency, contention, backpressure,
//              cut-through RX timing, tx_done semantics, invalid requests,
//              active-traffic reset, F-C5P-02 controlled fault injection, and
//              deterministic randomized traffic (SEED=0xc5b22026).
// ==============================================================================

`timescale 1ns/1ps
`default_nettype none

module tb_system_2x2_v03;

    import flexnoc_pkg::*;

    localparam int unsigned DATA_WIDTH            = DEFAULT_FLIT_WIDTH;
    localparam int unsigned X_WIDTH               = DEFAULT_X_WIDTH;
    localparam int unsigned Y_WIDTH               = DEFAULT_Y_WIDTH;
    localparam int unsigned FIFO_DEPTH            = DEFAULT_FIFO_DEPTH;
    localparam int unsigned PKT_BUF_DEPTH         = MAX_PKT_LEN;
    localparam int unsigned MESH_WIDTH            = 2;
    localparam int unsigned MESH_HEIGHT           = 2;
    localparam int unsigned NUM_NODES             = MESH_WIDTH * MESH_HEIGHT; // 4
    localparam int unsigned TB_HANG_TIMEOUT_CYCLES = 200;
    localparam int unsigned ENDPOINT_HANG_TIMEOUT  = 10;
    localparam int unsigned RNG_SEED               = 32'hC5B2_2026;
    localparam int unsigned GLOBAL_WATCHDOG_CYC    = 40000;
    localparam logic [31:0] FAULT_BODY_FLIT        = {FLIT_BODY, 8'hF4, 22'h3F_DEAD};

    logic clk;
    logic rst_n;

    // Endpoint TX
    logic [NUM_NODES-1:0]                        tx_req_valid;
    wire  [NUM_NODES-1:0]                        tx_req_ready;
    logic [(NUM_NODES*X_WIDTH)-1:0]              tx_dest_x;
    logic [(NUM_NODES*Y_WIDTH)-1:0]              tx_dest_y;
    logic [(NUM_NODES*DEFAULT_PKT_ID_WIDTH)-1:0] tx_pkt_id;
    logic [(NUM_NODES*DECODED_LEN_WIDTH)-1:0]    tx_len;
    logic [(NUM_NODES*SINGLE_PAYLOAD_WIDTH)-1:0] tx_head_payload;
    logic [NUM_NODES-1:0]                        tx_data_valid;
    wire  [NUM_NODES-1:0]                        tx_data_ready;
    logic [(NUM_NODES*STREAM_PAYLOAD_WIDTH)-1:0] tx_data;
    wire  [NUM_NODES-1:0]                        tx_done;
    wire  [NUM_NODES-1:0]                        tx_error;

    // Endpoint RX
    wire  [NUM_NODES-1:0]                        rx_rsp_valid;
    logic [NUM_NODES-1:0]                        rx_rsp_ready;
    wire  [(NUM_NODES*X_WIDTH)-1:0]              rx_src_x;
    wire  [(NUM_NODES*Y_WIDTH)-1:0]              rx_src_y;
    wire  [(NUM_NODES*DEFAULT_PKT_ID_WIDTH)-1:0] rx_pkt_id;
    wire  [(NUM_NODES*DECODED_LEN_WIDTH)-1:0]    rx_len;
    wire  [(NUM_NODES*SINGLE_PAYLOAD_WIDTH)-1:0] rx_head_payload;
    wire  [NUM_NODES-1:0]                        rx_data_valid;
    logic [NUM_NODES-1:0]                        rx_data_ready;
    wire  [(NUM_NODES*STREAM_PAYLOAD_WIDTH)-1:0] rx_data;
    wire  [NUM_NODES-1:0]                        rx_last;
    wire  [NUM_NODES-1:0]                        rx_error;

    // Status & Diagnostics
    wire                                         mesh_ready;
    wire                                         system_init_done;
    wire                                         system_quiescent;
    wire  [NUM_NODES-1:0]                        ni_ready;
    wire  [NUM_NODES-1:0]                        status_err;
    wire  [NUM_NODES-1:0]                        status_framing_err;
    wire  [NUM_NODES-1:0]                        status_hang_alert;
    wire  [(NUM_NODES*4)-1:0]                    ni_status_framing_err;
    wire  [NUM_NODES-1:0]                        status_tx_busy;
    wire  [NUM_NODES-1:0]                        status_rx_busy;

    mesh_ni_top #(
        .DATA_WIDTH            (DATA_WIDTH),
        .X_WIDTH               (X_WIDTH),
        .Y_WIDTH               (Y_WIDTH),
        .FIFO_DEPTH            (FIFO_DEPTH),
        .PKT_BUF_DEPTH         (PKT_BUF_DEPTH),
        .MESH_WIDTH            (MESH_WIDTH),
        .MESH_HEIGHT           (MESH_HEIGHT),
        .HANG_TIMEOUT_CYCLES   (TB_HANG_TIMEOUT_CYCLES),
        .ENDPOINT_HANG_TIMEOUT (ENDPOINT_HANG_TIMEOUT)
    ) dut (
        .clk                   (clk),
        .rst_n                 (rst_n),
        .tx_req_valid          (tx_req_valid),
        .tx_req_ready          (tx_req_ready),
        .tx_dest_x             (tx_dest_x),
        .tx_dest_y             (tx_dest_y),
        .tx_pkt_id             (tx_pkt_id),
        .tx_len                (tx_len),
        .tx_head_payload       (tx_head_payload),
        .tx_data_valid         (tx_data_valid),
        .tx_data_ready         (tx_data_ready),
        .tx_data               (tx_data),
        .tx_done               (tx_done),
        .tx_error              (tx_error),
        .rx_rsp_valid          (rx_rsp_valid),
        .rx_rsp_ready          (rx_rsp_ready),
        .rx_src_x              (rx_src_x),
        .rx_src_y              (rx_src_y),
        .rx_pkt_id             (rx_pkt_id),
        .rx_len                (rx_len),
        .rx_head_payload       (rx_head_payload),
        .rx_data_valid         (rx_data_valid),
        .rx_data_ready         (rx_data_ready),
        .rx_data               (rx_data),
        .rx_last               (rx_last),
        .rx_error              (rx_error),
        .mesh_ready            (mesh_ready),
        .system_init_done      (system_init_done),
        .system_quiescent      (system_quiescent),
        .ni_ready              (ni_ready),
        .status_err            (status_err),
        .status_framing_err    (status_framing_err),
        .status_hang_alert     (status_hang_alert),
        .ni_status_framing_err (ni_status_framing_err),
        .status_tx_busy        (status_tx_busy),
        .status_rx_busy        (status_rx_busy)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    int test_count;
    int pass_count;
    int fail_count;
    int rng_seed = RNG_SEED;
    int cyc_cnt;

    // Independent End-to-End Scoreboard Storage [dst][pkt_id]
    bit                              exp_valid      [0:NUM_NODES-1][0:255];
    int                              exp_src        [0:NUM_NODES-1][0:255];
    int                              exp_len        [0:NUM_NODES-1][0:255];
    logic [SINGLE_PAYLOAD_WIDTH-1:0] exp_head_pld   [0:NUM_NODES-1][0:255];
    logic [STREAM_PAYLOAD_WIDTH-1:0] exp_body_pld   [0:NUM_NODES-1][0:255][0:MAX_PKT_LEN-1];
    int                              exp_req_cyc    [0:NUM_NODES-1][0:255];
    bit                              exp_rsp_seen   [0:NUM_NODES-1][0:255];
    int                              exp_rx_idx     [0:NUM_NODES-1][0:255];

    logic [7:0]                      active_rx_pid  [0:NUM_NODES-1];
    int                              exp_sent_per_dst [0:NUM_NODES-1];
    int                              exp_recv_per_dst [0:NUM_NODES-1];
    int                              pkts_sent_cnt;
    int                              pkts_delivered_cnt [0:NUM_NODES-1];
    int                              flits_delivered_cnt[0:NUM_NODES-1];
    int                              tx_done_cnt    [0:NUM_NODES-1];
    int                              tx_err_cnt     [0:NUM_NODES-1];
    int                              rx_err_cnt     [0:NUM_NODES-1];
    int                              rx_rsp_fire_cyc_last [0:NUM_NODES-1];
    int                              rx_last_fire_cyc_last[0:NUM_NODES-1];
    int                              tx_done_cyc_last     [0:NUM_NODES-1];

    function automatic int get_exp_pending();
        int total;
        total = 0;
        for (int n = 0; n < int'(NUM_NODES); n++) begin
            total = total + (exp_sent_per_dst[n] - exp_recv_per_dst[n]);
        end
        return total;
    endfunction

    function automatic int get_total_pkts_delivered();
        int total;
        total = 0;
        for (int n = 0; n < int'(NUM_NODES); n++) total = total + pkts_delivered_cnt[n];
        return total;
    endfunction

    function automatic int get_total_flits_delivered();
        int total;
        total = 0;
        for (int n = 0; n < int'(NUM_NODES); n++) total = total + flits_delivered_cnt[n];
        return total;
    endfunction

    // Coverage Counters
    int                              cov_pair_cnt   [0:NUM_NODES-1][0:NUM_NODES-1];
    int                              cov_len_cnt    [1:MAX_PKT_LEN];
    int                              cov_bp_stalls  [0:NUM_NODES-1];
    int                              cov_conc_cycles;
    int                              cov_ew_hops;
    int                              cov_sn_hops;

    // Performance Counters
    int                              lat_min_uncontended = 999999;
    int                              lat_max_uncontended = 0;
    int                              lat_sum_per_dst [0:NUM_NODES-1];
    int                              lat_cnt_per_dst [0:NUM_NODES-1];

    // Stability & Protocol Monitor Registers
    logic [NUM_NODES-1:0]                        prev_tx_req_stall;
    logic [X_WIDTH-1:0]                          prev_tx_dx     [0:NUM_NODES-1];
    logic [Y_WIDTH-1:0]                          prev_tx_dy     [0:NUM_NODES-1];
    logic [7:0]                                  prev_tx_pid    [0:NUM_NODES-1];
    logic [4:0]                                  prev_tx_len    [0:NUM_NODES-1];
    logic [SINGLE_PAYLOAD_WIDTH-1:0]             prev_tx_hpld   [0:NUM_NODES-1];
    logic [NUM_NODES-1:0]                        prev_tx_data_stall;
    logic [STREAM_PAYLOAD_WIDTH-1:0]             prev_tx_data   [0:NUM_NODES-1];

    logic [NUM_NODES-1:0]                        prev_rx_rsp_stall;
    logic [X_WIDTH-1:0]                          prev_rx_sx     [0:NUM_NODES-1];
    logic [Y_WIDTH-1:0]                          prev_rx_sy     [0:NUM_NODES-1];
    logic [7:0]                                  prev_rx_pid    [0:NUM_NODES-1];
    logic [4:0]                                  prev_rx_len    [0:NUM_NODES-1];
    logic [SINGLE_PAYLOAD_WIDTH-1:0]             prev_rx_hpld   [0:NUM_NODES-1];
    logic [NUM_NODES-1:0]                        prev_rx_data_stall;
    logic [STREAM_PAYLOAD_WIDTH-1:0]             prev_rx_data   [0:NUM_NODES-1];
    logic [NUM_NODES-1:0]                        prev_rx_last;

    bit expect_errors_phase;
    bit init_done_must_stay_high;

    task automatic check(input string msg, input logic cond);
        test_count = test_count + 1;
        if (cond === 1'b1) begin
            pass_count = pass_count + 1;
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] cyc=%0d (%0t) | %s (pend=%0d init=%0b quies=%0b tx_err=%b rx_err=%b)",
                     cyc_cnt, $time, msg, get_exp_pending(), system_init_done, system_quiescent,
                     tx_error, rx_error);
        end
    endtask

    task automatic clear_scoreboard();
        for (int d = 0; d < int'(NUM_NODES); d++) begin
            active_rx_pid[d]    = 8'd0;
            exp_sent_per_dst[d] = 0;
            for (int p = 0; p < 256; p++) begin
                exp_valid[d][p]    = 1'b0;
                exp_rsp_seen[d][p] = 1'b0;
                exp_rx_idx[d][p]   = 0;
            end
        end
    endtask

    task automatic apply_reset(input int hold_cycles = 3);
        init_done_must_stay_high = 1'b0;
        rst_n           = 1'b0;
        tx_req_valid    = '0;
        tx_dest_x       = '0;
        tx_dest_y       = '0;
        tx_pkt_id       = '0;
        tx_len          = '0;
        tx_head_payload = '0;
        tx_data_valid   = '0;
        tx_data         = '0;
        rx_rsp_ready    = {NUM_NODES{1'b1}};
        rx_data_ready   = {NUM_NODES{1'b1}};
        clear_scoreboard();
        repeat (hold_cycles) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
    endtask

    // Global Simulation Watchdog
    always @(posedge clk) begin
        if (cyc_cnt >= int'(GLOBAL_WATCHDOG_CYC)) begin
            $display("[FATAL] Global watchdog expired at cycle %0d!", cyc_cnt);
            $finish(1);
        end
    end

    // Continuous Scoreboard, Protocol Stability & Status Monitor
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cyc_cnt            <= 0;
            cov_conc_cycles    <= 0;
            cov_ew_hops        <= 0;
            cov_sn_hops        <= 0;
            prev_tx_req_stall  <= '0;
            prev_tx_data_stall <= '0;
            prev_rx_rsp_stall  <= '0;
            prev_rx_data_stall <= '0;
            prev_rx_last       <= '0;
            for (int n = 0; n < int'(NUM_NODES); n++) begin
                exp_recv_per_dst[n]      <= 0;
                pkts_delivered_cnt[n]    <= 0;
                flits_delivered_cnt[n]   <= 0;
                cov_bp_stalls[n]         <= 0;
                lat_sum_per_dst[n]       <= 0;
                lat_cnt_per_dst[n]       <= 0;
                tx_done_cnt[n]           <= 0;
                tx_err_cnt[n]            <= 0;
                rx_err_cnt[n]            <= 0;
                rx_rsp_fire_cyc_last[n]  <= -1;
                rx_last_fire_cyc_last[n] <= -1;
                tx_done_cyc_last[n]      <= -1;
                prev_tx_dx[n]            <= '0;
                prev_tx_dy[n]            <= '0;
                prev_tx_pid[n]           <= '0;
                prev_tx_len[n]           <= '0;
                prev_tx_hpld[n]          <= '0;
                prev_tx_data[n]          <= '0;
                prev_rx_sx[n]            <= '0;
                prev_rx_sy[n]            <= '0;
                prev_rx_pid[n]           <= '0;
                prev_rx_len[n]           <= '0;
                prev_rx_hpld[n]          <= '0;
                prev_rx_data[n]          <= '0;
            end
        end else begin
            cyc_cnt <= cyc_cnt + 1;

            if (init_done_must_stay_high) begin
                check("MON: system_init_done stayed HIGH during traffic", system_init_done === 1'b1);
            end

            // Track multi-source concurrency and link activity
            if ((tx_req_valid & tx_req_ready) != 0 && ((tx_req_valid & tx_req_ready) & ((tx_req_valid & tx_req_ready) - 4'd1)) != 0) begin
                cov_conc_cycles <= cov_conc_cycles + 1;
            end
            if (dut.u_mesh.ew_valid[0][0] || dut.u_mesh.we_valid[0][0] ||
                dut.u_mesh.ew_valid[1][0] || dut.u_mesh.we_valid[1][0]) begin
                cov_ew_hops <= cov_ew_hops + 1;
            end
            if (dut.u_mesh.sn_valid[0][0] || dut.u_mesh.ns_valid[0][0] ||
                dut.u_mesh.sn_valid[0][1] || dut.u_mesh.ns_valid[0][1]) begin
                cov_sn_hops <= cov_sn_hops + 1;
            end

            if (!expect_errors_phase) begin
                if (|tx_error || |rx_error || |status_err || |status_framing_err || |status_hang_alert) begin
                    check("MON: zero unexpected errors during legal traffic", 1'b0);
                end
            end

            for (int n = 0; n < int'(NUM_NODES); n++) begin
                if (tx_done[n]) begin
                    tx_done_cnt[n]      <= tx_done_cnt[n] + 1;
                    tx_done_cyc_last[n] <= cyc_cnt;
                end
                if (tx_error[n]) tx_err_cnt[n] <= tx_err_cnt[n] + 1;
                if (rx_error[n]) rx_err_cnt[n] <= rx_err_cnt[n] + 1;

                // TX stall stability
                if (prev_tx_req_stall[n]) begin
                    check($sformatf("MON: TX req stable under stall node %0d", n),
                          tx_req_valid[n] === 1'b1 &&
                          tx_dest_x[(n*X_WIDTH)+:X_WIDTH] === prev_tx_dx[n] &&
                          tx_dest_y[(n*Y_WIDTH)+:Y_WIDTH] === prev_tx_dy[n] &&
                          tx_pkt_id[(n*8)+:8] === prev_tx_pid[n] &&
                          tx_len[(n*5)+:5] === prev_tx_len[n] &&
                          tx_head_payload[(n*14)+:14] === prev_tx_hpld[n]);
                end
                prev_tx_req_stall[n] <= tx_req_valid[n] && !tx_req_ready[n];
                prev_tx_dx[n]        <= tx_dest_x[(n*X_WIDTH)+:X_WIDTH];
                prev_tx_dy[n]        <= tx_dest_y[(n*Y_WIDTH)+:Y_WIDTH];
                prev_tx_pid[n]       <= tx_pkt_id[(n*8)+:8];
                prev_tx_len[n]       <= tx_len[(n*5)+:5];
                prev_tx_hpld[n]      <= tx_head_payload[(n*14)+:14];

                if (prev_tx_data_stall[n]) begin
                    check($sformatf("MON: TX data stable under stall node %0d", n),
                          tx_data_valid[n] === 1'b1 && tx_data[(n*22)+:22] === prev_tx_data[n]);
                end
                prev_tx_data_stall[n] <= tx_data_valid[n] && !tx_data_ready[n];
                prev_tx_data[n]       <= tx_data[(n*22)+:22];

                // RX stall stability
                if (prev_rx_rsp_stall[n]) begin
                    cov_bp_stalls[n] <= cov_bp_stalls[n] + 1;
                    check($sformatf("MON: RX rsp stable under stall node %0d", n),
                          rx_rsp_valid[n] === 1'b1 &&
                          rx_src_x[(n*X_WIDTH)+:X_WIDTH] === prev_rx_sx[n] &&
                          rx_src_y[(n*Y_WIDTH)+:Y_WIDTH] === prev_rx_sy[n] &&
                          rx_pkt_id[(n*8)+:8] === prev_rx_pid[n] &&
                          rx_len[(n*5)+:5] === prev_rx_len[n] &&
                          rx_head_payload[(n*14)+:14] === prev_rx_hpld[n]);
                end
                prev_rx_rsp_stall[n] <= rx_rsp_valid[n] && !rx_rsp_ready[n];
                prev_rx_sx[n]        <= rx_src_x[(n*X_WIDTH)+:X_WIDTH];
                prev_rx_sy[n]        <= rx_src_y[(n*Y_WIDTH)+:Y_WIDTH];
                prev_rx_pid[n]       <= rx_pkt_id[(n*8)+:8];
                prev_rx_len[n]       <= rx_len[(n*5)+:5];
                prev_rx_hpld[n]      <= rx_head_payload[(n*14)+:14];

                if (prev_rx_data_stall[n]) begin
                    cov_bp_stalls[n] <= cov_bp_stalls[n] + 1;
                    check($sformatf("MON: RX data stable under stall node %0d", n),
                          rx_data_valid[n] === 1'b1 &&
                          rx_data[(n*22)+:22] === prev_rx_data[n] &&
                          rx_last[n] === prev_rx_last[n]);
                end
                prev_rx_data_stall[n] <= rx_data_valid[n] && !rx_data_ready[n];
                prev_rx_data[n]       <= rx_data[(n*22)+:22];
                prev_rx_last[n]       <= rx_last[n];

                // RX Scoreboard matching
                if (rx_rsp_valid[n] && rx_rsp_ready[n]) begin
                    logic [7:0] pid;
                    int esrc;
                    pid = rx_pkt_id[(n*8)+:8];
                    rx_rsp_fire_cyc_last[n] <= cyc_cnt;
                    if (!exp_valid[n][pid]) begin
                        check($sformatf("SB: unexpected rx_rsp on node %0d pid=0x%02x", n, pid), 1'b0);
                    end else begin
                        esrc = exp_src[n][pid];
                        check($sformatf("SB: rx_rsp match dst=%0d src=%0d pid=0x%02x len=%0d",
                                        n, esrc, pid, exp_len[n][pid]),
                              rx_src_x[(n*X_WIDTH)+:X_WIDTH] === X_WIDTH'(esrc % MESH_WIDTH) &&
                              rx_src_y[(n*Y_WIDTH)+:Y_WIDTH] === Y_WIDTH'(esrc / MESH_WIDTH) &&
                              rx_len[(n*5)+:5] === 5'(exp_len[n][pid]) &&
                              rx_head_payload[(n*14)+:14] === exp_head_pld[n][pid] &&
                              rx_last[n] === (exp_len[n][pid] == 1));
                        if (exp_len[n][pid] == 1) begin
                            int lat;
                            lat = cyc_cnt - exp_req_cyc[n][pid];
                            lat_sum_per_dst[n]       <= lat_sum_per_dst[n] + lat;
                            lat_cnt_per_dst[n]       <= lat_cnt_per_dst[n] + 1;
                            exp_valid[n][pid]        <= 1'b0;
                            exp_recv_per_dst[n]      <= exp_recv_per_dst[n] + 1;
                            pkts_delivered_cnt[n]    <= pkts_delivered_cnt[n] + 1;
                            flits_delivered_cnt[n]   <= flits_delivered_cnt[n] + 1;
                            rx_last_fire_cyc_last[n] <= cyc_cnt;
                        end else begin
                            exp_rsp_seen[n][pid]     <= 1'b1;
                            exp_rx_idx[n][pid]       <= 1;
                            active_rx_pid[n]         <= pid;
                            flits_delivered_cnt[n]   <= flits_delivered_cnt[n] + 1;
                        end
                    end
                end

                if (rx_data_valid[n] && rx_data_ready[n]) begin
                    logic [7:0] pid;
                    int idx;
                    pid = active_rx_pid[n];
                    idx = exp_rx_idx[n][pid];
                    if (!exp_valid[n][pid] || !exp_rsp_seen[n][pid]) begin
                        check($sformatf("SB: unexpected rx_data on node %0d pid=0x%02x", n, pid), 1'b0);
                    end else begin
                        check($sformatf("SB: rx_data match dst=%0d pid=0x%02x idx=%0d", n, pid, idx),
                              rx_data[(n*22)+:22] === exp_body_pld[n][pid][idx] &&
                              rx_last[n] === (idx == exp_len[n][pid] - 1));
                        flits_delivered_cnt[n] <= flits_delivered_cnt[n] + 1;
                        if (idx == exp_len[n][pid] - 1) begin
                            int lat;
                            lat = cyc_cnt - exp_req_cyc[n][pid];
                            lat_sum_per_dst[n]       <= lat_sum_per_dst[n] + lat;
                            lat_cnt_per_dst[n]       <= lat_cnt_per_dst[n] + 1;
                            exp_valid[n][pid]        <= 1'b0;
                            exp_rsp_seen[n][pid]     <= 1'b0;
                            exp_recv_per_dst[n]      <= exp_recv_per_dst[n] + 1;
                            pkts_delivered_cnt[n]    <= pkts_delivered_cnt[n] + 1;
                            rx_last_fire_cyc_last[n] <= cyc_cnt;
                        end else begin
                            exp_rx_idx[n][pid] <= idx + 1;
                        end
                    end
                end
            end
        end
    end

    // Register expected transaction & drive TX endpoint cleanly on negedge clk
    task automatic send_packet(
        input int                        src,
        input int                        dst,
        input logic [7:0]                pid,
        input int                        len,
        input logic [13:0]               hpld,
        input logic [21:0]               seed_base,
        input bit                        record_sb = 1'b1
    );
        logic [X_WIDTH-1:0] dx;
        logic [Y_WIDTH-1:0] dy;
        dx = X_WIDTH'(dst % MESH_WIDTH);
        dy = Y_WIDTH'(dst / MESH_WIDTH);

        if (record_sb) begin
            exp_valid[dst][pid]    = 1'b1;
            exp_src[dst][pid]      = src;
            exp_len[dst][pid]      = len;
            exp_head_pld[dst][pid] = (len == 1) ? hpld : {4'b0000, hpld[9:0]};
            exp_rsp_seen[dst][pid] = 1'b0;
            exp_rx_idx[dst][pid]   = 0;
            for (int i = 1; i < len; i++) begin
                exp_body_pld[dst][pid][i] = seed_base ^ (22'(i) * 22'h01_0101);
            end
            exp_sent_per_dst[dst] = exp_sent_per_dst[dst] + 1;
            pkts_sent_cnt         = pkts_sent_cnt + 1;
            cov_pair_cnt[src][dst] = cov_pair_cnt[src][dst] + 1;
            if (len >= 1 && len <= int'(MAX_PKT_LEN)) cov_len_cnt[len] = cov_len_cnt[len] + 1;
        end

        @(negedge clk);
        tx_req_valid[src]                   = 1'b1;
        tx_dest_x[(src*X_WIDTH)+:X_WIDTH]   = dx;
        tx_dest_y[(src*Y_WIDTH)+:Y_WIDTH]   = dy;
        tx_pkt_id[(src*8)+:8]               = pid;
        tx_len[(src*5)+:5]                  = 5'(len);
        tx_head_payload[(src*14)+:14]       = hpld;
        do begin
            @(posedge clk);
        end while (!tx_req_ready[src]);
        if (record_sb) exp_req_cyc[dst][pid] = cyc_cnt;
        @(negedge clk);
        tx_req_valid[src] = 1'b0;

        for (int i = 1; i < len; i++) begin
            tx_data_valid[src]      = 1'b1;
            tx_data[(src*22)+:22]   = seed_base ^ (22'(i) * 22'h01_0101);
            do begin
                @(posedge clk);
            end while (!tx_data_ready[src]);
            @(negedge clk);
            tx_data_valid[src] = 1'b0;
        end
    endtask

    task automatic wait_system_drain(input int max_cycles = 500);
        int c;
        c = 0;
        while ((get_exp_pending() > 0 || !system_quiescent) && c < max_cycles) begin
            @(posedge clk);
            c++;
        end
        #1;
        check("DRAIN: all expected packets delivered and system_quiescent=1",
              get_exp_pending() == 0 && system_quiescent === 1'b1 &&
              status_tx_busy === 4'b0000 && status_rx_busy === 4'b0000);
    endtask

    // Deterministic unique packet ID generator per destination
    byte next_pid[0:NUM_NODES-1];
    function automatic logic [7:0] alloc_pid(input logic [1:0] dst);
        logic [7:0] p;
        p = next_pid[dst];
        next_pid[dst] = next_pid[dst] + 8'd1;
        return p;
    endfunction

    initial begin
        test_count               = 0;
        pass_count               = 0;
        fail_count               = 0;
        expect_errors_phase      = 1'b0;
        init_done_must_stay_high = 1'b0;
        pkts_sent_cnt            = 0;
        for (int i = 0; i < int'(NUM_NODES); i++) begin
            next_pid[i] = 8'h10;
            for (int j = 0; j < int'(NUM_NODES); j++) cov_pair_cnt[i][j] = 0;
        end
        for (int l = 1; l <= int'(MAX_PKT_LEN); l++) cov_len_cnt[l] = 0;

        $display("==========================================================");
        $display(" Starting tb_system_2x2_v03 Verification (SEED=0x%08x)", RNG_SEED);
        $display("==========================================================");

        // ----------------------------------------------------------------------
        // A. Reset & Tri-Tier Readiness (SYS-2X2-RESET)
        // ----------------------------------------------------------------------
        apply_reset(3);
        #1;
        check("A1: rst_n released -> mesh_ready=1 & ni_ready=4'b1111",
              mesh_ready === 1'b1 && ni_ready === 4'b1111 && system_quiescent === 1'b1 &&
              ni_status_framing_err === 16'h0);
        check("A2: cycle 1 post-reset -> system_init_done still 0 before posedge",
              system_init_done === 1'b0);
        @(posedge clk); #1;
        check("A3: cycle 2 post-reset -> system_init_done latched HIGH & tx_req_ready=4'b1111",
              system_init_done === 1'b1 && tx_req_ready === 4'b1111);
        init_done_must_stay_high = 1'b1;

        // ----------------------------------------------------------------------
        // B. SINGLE Packet Delivery Across All 12 Directed Pairs + Local Loopback
        // ----------------------------------------------------------------------
        for (int s = 0; s < 4; s++) begin
            for (int d = 0; d < 4; d++) begin
                if (s != d) begin
                    send_packet(s, d, alloc_pid(2'(d)), 1, 14'(32'h2A00 | (s << 4) | d), 22'h0);
                    wait_system_drain();
                end
            end
        end
        // Local loopback (0 -> 0)
        send_packet(0, 0, alloc_pid(0), 1, 14'h3555, 22'h0);
        wait_system_drain();

        // ----------------------------------------------------------------------
        // C. Complete Legal Length Sweep (L=1..16) with Nontrivial Bit Patterns
        // ----------------------------------------------------------------------
        for (int l = 1; l <= 16; l++) begin
            send_packet(0, 3, alloc_pid(3), l, 14'(14'h3A50 ^ l), 22'(22'h2A_A555 ^ (l << 12)));
            wait_system_drain();
        end

        // ----------------------------------------------------------------------
        // D & E. Horizontal, Vertical, and Diagonal Multi-Hop XY Routing Proof
        // ----------------------------------------------------------------------
        begin
            bit saw_ew_only, saw_sn_only;
            // Horizontal 0 -> 1
            send_packet(0, 1, alloc_pid(1), 3, 14'h0111, 22'h11_1111);
            wait_system_drain();
            // Vertical 0 -> 2
            send_packet(0, 2, alloc_pid(2), 3, 14'h0222, 22'h22_2222);
            wait_system_drain();
            // Diagonal XY 0 -> 3: must traverse East link (0->1) then South link (1->3), never 0->2!
            saw_ew_only = 1'b0;
            saw_sn_only = 1'b0;
            fork
                send_packet(0, 3, alloc_pid(3), 4, 14'h0333, 22'h05_5555);
                begin
                    for (int k = 0; k < 25; k++) begin
                        @(posedge clk);
                        if (dut.u_mesh.ew_valid[0][0]) saw_ew_only = 1'b1;
                        if (dut.u_mesh.sn_valid[0][1]) saw_sn_only = 1'b1;
                        check("E: XY 0->3 never uses South link from Node 0", !dut.u_mesh.sn_valid[0][0]);
                    end
                end
            join
            wait_system_drain();
            check("E: XY 0->3 traversed East(0->1) then South(1->3)", saw_ew_only && saw_sn_only);

            // Remaining diagonal pairs 3->0, 1->2, 2->1
            send_packet(3, 0, alloc_pid(0), 4, 14'h0123, 22'h0A_AAAA);
            wait_system_drain();
            send_packet(1, 2, alloc_pid(2), 4, 14'h0234, 22'h15_5555);
            wait_system_drain();
            send_packet(2, 1, alloc_pid(1), 4, 14'h0345, 22'h33_3333);
            wait_system_drain();
        end

        // ----------------------------------------------------------------------
        // F. Concurrent Independent Traffic & Non-Quiescent Admission
        // ----------------------------------------------------------------------
        fork
            send_packet(0, 3, alloc_pid(3), 6, 14'h00A0, 22'h10_0001);
            send_packet(3, 0, alloc_pid(0), 6, 14'h00A3, 22'h10_0002);
            send_packet(1, 2, alloc_pid(2), 6, 14'h00A1, 22'h10_0003);
            send_packet(2, 1, alloc_pid(1), 6, 14'h00A2, 22'h10_0004);
        join
        wait_system_drain();
        check("F: observed simultaneous multi-node injection", cov_conc_cycles > 0);

        // Demonstrate locally idle Node 1 admits while Node 0->3 keeps system_quiescent=0
        begin
            bit admitted_non_quiescent;
            admitted_non_quiescent = 1'b0;
            fork
                send_packet(0, 3, alloc_pid(3), 12, 14'h00F0, 22'h20_0000);
                begin
                    repeat (3) @(posedge clk);
                    if (!system_quiescent && tx_req_ready[1]) admitted_non_quiescent = 1'b1;
                    send_packet(1, 2, alloc_pid(2), 2, 14'h00F1, 22'h21_0000);
                end
            join
            wait_system_drain();
            check("F2: idle NI admitted request while system_quiescent=0", admitted_non_quiescent);
        end

        // ----------------------------------------------------------------------
        // G. Shared-Output Contention (Nodes 0, 1, 2 -> Node 3 simultaneously)
        // ----------------------------------------------------------------------
        fork
            send_packet(0, 3, alloc_pid(3), 6, 14'h0100, 22'h30_0000);
            send_packet(1, 3, alloc_pid(3), 6, 14'h0101, 22'h31_0000);
            send_packet(2, 3, alloc_pid(3), 6, 14'h0102, 22'h32_0000);
        join
        wait_system_drain();

        // ----------------------------------------------------------------------
        // H. Destination Endpoint Backpressure (rx_rsp_ready & rx_data_ready on L=16)
        // ----------------------------------------------------------------------
        begin
            int bp_before;
            bp_before = cov_bp_stalls[3];
            @(negedge clk);
            rx_rsp_ready[3]  = 1'b0;
            rx_data_ready[3] = 1'b0;
            fork
                send_packet(0, 3, alloc_pid(3), 16, 14'h02AA, 22'h07_7777);
                begin
                    // Wait for rx_rsp_valid[3] to assert, hold 4 cycles, then release rsp
                    while (!rx_rsp_valid[3]) @(posedge clk);
                    repeat (4) @(posedge clk);
                    @(negedge clk);
                    rx_rsp_ready[3] = 1'b1;
                    // Wait until RX FIFO fills (local_out_ready[3]==0) under rx_data_ready=0
                    while (dut.local_out_ready[3] === 1'b1) @(posedge clk);
                    repeat (6) @(posedge clk);
                    @(negedge clk);
                    rx_data_ready[3] = 1'b1;
                end
            join
            wait_system_drain();
            check("H: endpoint backpressure stalled rx_rsp & filled RX FIFO losslessly",
                  cov_bp_stalls[3] > bp_before);
        end

        // ----------------------------------------------------------------------
        // I & J. Cut-Through RX Timing Proof & tx_done Local Semantics
        // ----------------------------------------------------------------------
        begin
            int head_arr_cyc, tail_arr_cyc, rsp_cyc, last_cyc, txd_cyc;
            int lat_uncont;
            logic [7:0] pid_ij;
            pid_ij = alloc_pid(3);
            head_arr_cyc = -1;
            tail_arr_cyc = -1;

            fork
                send_packet(0, 3, pid_ij, 8, 14'h0355, 22'h19_9999);
                begin
                    for (int k = 0; k < 60; k++) begin
                        @(posedge clk);
                        if (dut.local_out_valid[3] && dut.local_out_ready[3]) begin
                            if (dut.local_out_data[(3*32)+30 +: 2] == FLIT_HEAD) head_arr_cyc = cyc_cnt;
                            if (dut.local_out_data[(3*32)+30 +: 2] == FLIT_TAIL) tail_arr_cyc = cyc_cnt;
                        end
                    end
                end
            join
            wait_system_drain();
            rsp_cyc  = rx_rsp_fire_cyc_last[3];
            last_cyc = rx_last_fire_cyc_last[3];
            txd_cyc  = tx_done_cyc_last[0];
            lat_uncont = last_cyc - exp_req_cyc[3][pid_ij];
            if (lat_uncont < lat_min_uncontended) lat_min_uncontended = lat_uncont;
            if (lat_uncont > lat_max_uncontended) lat_max_uncontended = lat_uncont;
            check("I: cut-through RX delivered HEAD before TAIL arrived at dst",
                  (head_arr_cyc >= 0) && (tail_arr_cyc > head_arr_cyc) &&
                  (rsp_cyc > head_arr_cyc) && (rsp_cyc < tail_arr_cyc));
            check("J: tx_done pulsed at local injection before destination rx_last",
                  (txd_cyc > 0) && (txd_cyc < last_cyc));
            $display("  [INFO] Cut-Through Trace (0->3, L=8): head_arr=%0d, rsp_fire=%0d, tx_done=%0d, tail_arr=%0d, rx_last=%0d, lat=%0d cyc",
                     head_arr_cyc, rsp_cyc, txd_cyc, tail_arr_cyc, last_cyc, lat_uncont);
        end

        // ----------------------------------------------------------------------
        // K. Invalid Endpoint Requests & TX Watchdog Abort
        // ----------------------------------------------------------------------
        expect_errors_phase = 1'b1;
        begin
            int e0, e1, e2, e3;
            e0 = tx_err_cnt[0]; e1 = tx_err_cnt[1]; e2 = tx_err_cnt[2]; e3 = tx_err_cnt[3];
            // K1: L=0
            @(negedge clk);
            tx_req_valid[0] = 1'b1; tx_len[4:0] = 5'd0; tx_dest_x[1:0] = 2'd1; tx_dest_y[1:0] = 2'd1;
            @(posedge clk); #1;
            // K2: L=17
            @(negedge clk);
            tx_len[4:0] = 5'd17;
            @(posedge clk); #1;
            // K3: OOB dest_x=2
            @(negedge clk);
            tx_len[4:0] = 5'd2; tx_dest_x[1:0] = 2'd2;
            @(posedge clk); #1;
            // K4: Legal request followed by TX_COLLECT hang timeout
            @(negedge clk);
            tx_dest_x[1:0] = 2'd1; tx_dest_y[1:0] = 2'd1; tx_len[4:0] = 5'd3; tx_pkt_id[7:0] = 8'hEE;
            @(posedge clk);
            @(negedge clk);
            tx_req_valid[0] = 1'b0;
            repeat (ENDPOINT_HANG_TIMEOUT + 3) @(posedge clk);
            #1;
            check("K: node 0 flagged 4 tx_errors with 0 mesh leaks & 0 errors on nodes 1..3",
                  tx_err_cnt[0] == e0 + 4 && tx_err_cnt[1] == e1 &&
                  tx_err_cnt[2] == e2 && tx_err_cnt[3] == e3 &&
                  get_exp_pending() == 0 && system_quiescent === 1'b1);
        end
        expect_errors_phase = 1'b0;
        // Post-abort valid packet
        send_packet(0, 3, alloc_pid(3), 3, 14'h01AA, 22'h0B_BBBB);
        wait_system_drain();

        // ----------------------------------------------------------------------
        // F-C5P-02. Controlled Fault Injection (SYS-2X2-ERR)
        // ----------------------------------------------------------------------
        expect_errors_phase = 1'b1;
        begin
            int r0, r1, r2, r3;
            r0 = rx_err_cnt[0]; r1 = rx_err_cnt[1]; r2 = rx_err_cnt[2]; r3 = rx_err_cnt[3];
            @(negedge clk);
            force dut.local_out_data[(3*32)+:32] = FAULT_BODY_FLIT;
            force dut.local_out_valid[3]         = 1'b1;
            do begin
                @(posedge clk);
            end while (!dut.local_out_ready[3]);
            @(negedge clk);
            release dut.local_out_data[(3*32)+:32];
            release dut.local_out_valid[3];
            repeat (3) @(posedge clk); #1;
            check("F-C5P-02: orphan BODY triggered rx_error[3] & ANOM_04_ORPHAN_BODY only on node 3",
                  rx_err_cnt[3] == r3 + 1 && rx_err_cnt[0] == r0 && rx_err_cnt[1] == r1 && rx_err_cnt[2] == r2 &&
                  ni_status_framing_err[(3*4)+:4] === ANOM_04_ORPHAN_BODY);
        end
        expect_errors_phase = 1'b0;
        send_packet(1, 3, alloc_pid(3), 2, 14'h02CC, 22'h0C_CCCC);
        wait_system_drain();
        check("F-C5P-02 recovery: ni_status_framing_err[3] cleared to ANOM_NONE",
              ni_status_framing_err[(3*4)+:4] === ANOM_NONE);

        // ----------------------------------------------------------------------
        // L. Coordinated Reset During Active Traffic (TX_COLLECT, TX_INJECT, Flight, RX Stall)
        // ----------------------------------------------------------------------
        begin : blk_active_reset
            @(negedge clk);
            rx_data_ready[3] = 1'b0;
            // Node 2 -> Node 3 in flight / stalled
            send_packet(2, 3, alloc_pid(3), 4, 14'h0111, 22'h01_0001, 1'b0);
            // Node 1 -> Node 0 in TX_INJECT + Node 0 in TX_COLLECT
            fork : fk_rst
                send_packet(1, 0, alloc_pid(0), 6, 14'h0222, 22'h02_0002, 1'b0);
                begin
                    @(negedge clk);
                    tx_req_valid[0] = 1'b1; tx_dest_x[1:0] = 2'd1; tx_dest_y[1:0] = 2'd1;
                    tx_len[4:0] = 5'd4; tx_pkt_id[7:0] = 8'h77;
                    @(posedge clk);
                    @(negedge clk);
                    tx_req_valid[0] = 1'b0;
                end
            join_none
            repeat (3) @(posedge clk);
            disable fk_rst;
            apply_reset(3);
            repeat (2) @(posedge clk); #1;
            check("L: active-traffic reset restored clean idle & system_init_done=1 with 0 stale flits",
                  system_init_done === 1'b1 && system_quiescent === 1'b1 &&
                  rx_rsp_valid === 4'b0000 && rx_data_valid === 4'b0000);
            init_done_must_stay_high = 1'b1;
            pkts_sent_cnt = get_total_pkts_delivered();
            send_packet(0, 3, alloc_pid(3), 3, 14'h0333, 22'h03_0003);
            wait_system_drain();
        end

        // ----------------------------------------------------------------------
        // M. Deterministic Randomized Multi-Endpoint Traffic (120 Packets)
        // ----------------------------------------------------------------------
        for (int batch = 0; batch < 30; batch++) begin
            fork
                begin
                    int d0, l0;
                    d0 = $urandom(rng_seed) % 4;
                    l0 = ($urandom(rng_seed) % 16) + 1;
                    send_packet(0, d0, alloc_pid(2'(d0)), l0, 14'($urandom(rng_seed)), 22'($urandom(rng_seed)));
                end
                begin
                    int d1, l1;
                    d1 = $urandom(rng_seed) % 4;
                    l1 = ($urandom(rng_seed) % 16) + 1;
                    send_packet(1, d1, alloc_pid(2'(d1)), l1, 14'($urandom(rng_seed)), 22'($urandom(rng_seed)));
                end
                begin
                    int d2, l2;
                    d2 = $urandom(rng_seed) % 4;
                    l2 = ($urandom(rng_seed) % 16) + 1;
                    send_packet(2, d2, alloc_pid(2'(d2)), l2, 14'($urandom(rng_seed)), 22'($urandom(rng_seed)));
                end
                begin
                    int d3, l3;
                    d3 = $urandom(rng_seed) % 4;
                    l3 = ($urandom(rng_seed) % 16) + 1;
                    send_packet(3, d3, alloc_pid(2'(d3)), l3, 14'($urandom(rng_seed)), 22'($urandom(rng_seed)));
                end
                begin
                    for (int k = 0; k < 20; k++) begin
                        @(negedge clk);
                        for (int n = 0; n < 4; n++) begin
                            rx_rsp_ready[n]  = (($urandom(rng_seed) % 100) < 75);
                            rx_data_ready[n] = (($urandom(rng_seed) % 100) < 70);
                        end
                        @(posedge clk);
                    end
                    @(negedge clk);
                    rx_rsp_ready  = 4'b1111;
                    rx_data_ready = 4'b1111;
                end
            join
            if ((batch % 10) == 9) wait_system_drain(600);
        end
        wait_system_drain(600);

        // Post-drain observation window for late duplicates/stale flits
        repeat (20) @(posedge clk);
        check("END: zero pending packets & exact sent==delivered",
              get_exp_pending() == 0 && pkts_sent_cnt == get_total_pkts_delivered() && system_quiescent === 1'b1);

        begin
            int tot_bp, tot_lat, tot_lcnt;
            tot_bp = cov_bp_stalls[0] + cov_bp_stalls[1] + cov_bp_stalls[2] + cov_bp_stalls[3];
            tot_lat = lat_sum_per_dst[0] + lat_sum_per_dst[1] + lat_sum_per_dst[2] + lat_sum_per_dst[3];
            tot_lcnt = lat_cnt_per_dst[0] + lat_cnt_per_dst[1] + lat_cnt_per_dst[2] + lat_cnt_per_dst[3];
            $display("==========================================================");
            $display(" Coverage & Performance Summary (SEED=0x%08x)", RNG_SEED);
            $display("  Packets Sent=%0d, Delivered=%0d, Flits Delivered=%0d",
                     pkts_sent_cnt, get_total_pkts_delivered(), get_total_flits_delivered());
            $display("  Concurrent Cycles=%0d, BP Stalls=%0d, EW Hops=%0d, SN Hops=%0d",
                     cov_conc_cycles, tot_bp, cov_ew_hops, cov_sn_hops);
            $display("  Uncontended Lat (0->3, L=8)=%0d cyc, Overall Avg Lat=%0d cyc",
                     lat_min_uncontended, (tot_lcnt > 0) ? (tot_lat / tot_lcnt) : 0);
            $display(" tb_system_2x2_v03 Complete: Total=%0d, Pass=%0d, Fail=%0d",
                     test_count, pass_count, fail_count);
            $display("==========================================================");
        end

        if (fail_count == 0) begin
            $display("[ALL TESTS PASSED]");
            $finish(0);
        end else begin
            $display("[TEST SUITE FAILED] fail_count=%0d", fail_count);
            $finish(1);
        end
    end

endmodule : tb_system_2x2_v03

`default_nettype wire
