// ==============================================================================
// File: tb_system_4x4_v03.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: Self-checking 4x4 end-to-end system verification suite for
//              FlexNoC v0.3.0 (C5-C: mesh_ni_top with 16 NIs + 16 routers).
//              Addresses C5-B findings F-C5B-01 ($fatal on failure), F-C5B-02
//              (collision-free packet-ID allocator + wraparound test), and
//              F-C5B-03 (+SEED= plusarg deterministic PRNG).
// ==============================================================================

`timescale 1ns/1ps
`default_nettype none

module tb_system_4x4_v03;

    import flexnoc_pkg::*;

    localparam int unsigned DATA_WIDTH            = DEFAULT_FLIT_WIDTH;
    localparam int unsigned X_WIDTH               = DEFAULT_X_WIDTH;
    localparam int unsigned Y_WIDTH               = DEFAULT_Y_WIDTH;
    localparam int unsigned FIFO_DEPTH            = DEFAULT_FIFO_DEPTH;
    localparam int unsigned PKT_BUF_DEPTH         = MAX_PKT_LEN;
    localparam int unsigned MESH_WIDTH            = 4;
    localparam int unsigned MESH_HEIGHT           = 4;
    localparam int unsigned NUM_NODES             = MESH_WIDTH * MESH_HEIGHT; // 16
    localparam int unsigned TB_HANG_TIMEOUT       = 400;
    localparam int unsigned ENDPOINT_HANG_TIMEOUT = 12;
    localparam int unsigned DEFAULT_SEED          = 32'hC5C4_2026;
    localparam int unsigned GLOBAL_WATCHDOG_CYC   = 120000;
    localparam logic [31:0] FAULT_BODY_FLIT       = {FLIT_BODY, 8'hF5, 22'h3A_DEAD};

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
        .HANG_TIMEOUT_CYCLES   (TB_HANG_TIMEOUT),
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
    int rng_seed;
    int node_seed [0:NUM_NODES-1];
    int bp_seed;
    int cyc_cnt;

    // Independent End-to-End Scoreboard [dst][pkt_id]
    bit                              exp_valid      [0:NUM_NODES-1][0:255];
    bit                              pid_reserved   [0:NUM_NODES-1][0:255];
    int                              exp_src        [0:NUM_NODES-1][0:255];
    int                              exp_len        [0:NUM_NODES-1][0:255];
    logic [SINGLE_PAYLOAD_WIDTH-1:0] exp_head_pld   [0:NUM_NODES-1][0:255];
    logic [STREAM_PAYLOAD_WIDTH-1:0] exp_body_pld   [0:NUM_NODES-1][0:255][0:MAX_PKT_LEN-1];
    int                              exp_req_cyc    [0:NUM_NODES-1][0:255];
    bit                              exp_rsp_seen   [0:NUM_NODES-1][0:255];
    int                              exp_rx_idx     [0:NUM_NODES-1][0:255];
    byte                             next_pid       [0:NUM_NODES-1];

    logic [7:0]                      active_rx_pid  [0:NUM_NODES-1];
    int                              exp_sent_per_dst    [0:NUM_NODES-1];
    int                              exp_recv_per_dst    [0:NUM_NODES-1];
    int                              pkts_delivered_cnt  [0:NUM_NODES-1];
    int                              flits_delivered_cnt [0:NUM_NODES-1];
    int                              tx_done_cnt         [0:NUM_NODES-1];
    int                              tx_err_cnt          [0:NUM_NODES-1];
    int                              rx_err_cnt          [0:NUM_NODES-1];
    int                              rx_rsp_fire_cyc_last [0:NUM_NODES-1];
    int                              rx_last_fire_cyc_last[0:NUM_NODES-1];
    int                              tx_done_cyc_last     [0:NUM_NODES-1];

    // Lifetime & Epoch Accounting
    int life_dir_sent;
    int life_rand_sent;
    int life_recov_sent;
    int life_aborted;
    int life_rejected;
    int life_rst_cancelled;
    int life_fault_inj;
    int life_total_delivered;
    int life_total_flits;

    // Coverage & Performance Counters
    int cov_pair_dir   [0:NUM_NODES-1][0:NUM_NODES-1];
    int cov_pair_rand  [0:NUM_NODES-1][0:NUM_NODES-1];
    int cov_len_dir    [1:MAX_PKT_LEN];
    int cov_len_rand   [1:MAX_PKT_LEN];
    int cov_hops_dir   [0:6];
    int cov_hops_rand  [0:6];
    int cov_bp_stalls  [0:NUM_NODES-1];
    int cov_max_active_src;
    int cov_conc_cycles;
    int cov_hotspot_cont_cycles;
    int lat_sum_per_dst[0:NUM_NODES-1];
    int lat_cnt_per_dst[0:NUM_NODES-1];
    int lat_6hop_l8;

    // Stability Monitor Registers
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

    function automatic int get_exp_pending();
        int total;
        total = 0;
        for (int n = 0; n < int'(NUM_NODES); n++) begin
            total = total + (exp_sent_per_dst[n] - exp_recv_per_dst[n]);
        end
        return total;
    endfunction

    function automatic int get_epoch_delivered();
        int total;
        total = 0;
        for (int n = 0; n < int'(NUM_NODES); n++) total = total + pkts_delivered_cnt[n];
        return total;
    endfunction

    function automatic int get_epoch_flits();
        int total;
        total = 0;
        for (int n = 0; n < int'(NUM_NODES); n++) total = total + flits_delivered_cnt[n];
        return total;
    endfunction

    function automatic int get_reserved_count();
        int total;
        total = 0;
        for (int d = 0; d < int'(NUM_NODES); d++) begin
            for (int p = 0; p < 256; p++) begin
                if (pid_reserved[d][p] || exp_valid[d][p]) total = total + 1;
            end
        end
        return total;
    endfunction

    function automatic int manhattan_hops(input int src, input int dst);
        int sx, sy, dx, dy, hx, hy;
        sx = src % MESH_WIDTH; sy = src / MESH_WIDTH;
        dx = dst % MESH_WIDTH; dy = dst / MESH_WIDTH;
        hx = (sx > dx) ? (sx - dx) : (dx - sx);
        hy = (sy > dy) ? (sy - dy) : (dy - sy);
        return hx + hy;
    endfunction

    task automatic check(input string msg, input logic cond);
        test_count = test_count + 1;
        if (cond === 1'b1) begin
            pass_count = pass_count + 1;
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] cyc=%0d (%0t) | %s (pend=%0d init=%0b quies=%0b tx_err=%h rx_err=%h)",
                     cyc_cnt, $time, msg, get_exp_pending(), system_init_done, system_quiescent,
                     tx_error, rx_error);
        end
    endtask

    // F-C5B-02: Collision-free packet-ID allocator with atomic reservation
    task automatic alloc_pid(input logic [3:0] dst, output logic [7:0] pid, output bit ok);
        logic [7:0] cand;
        ok  = 1'b0;
        pid = 8'd0;
        for (int k = 0; k < 256; k++) begin
            cand = next_pid[dst] + 8'(k);
            if (!pid_reserved[dst][cand] && !exp_valid[dst][cand]) begin
                pid_reserved[dst][cand] = 1'b1;
                next_pid[dst]           = cand + 8'd1;
                pid                     = cand;
                ok                      = 1'b1;
                return;
            end
        end
    endtask

    task automatic clear_scoreboard();
        for (int d = 0; d < int'(NUM_NODES); d++) begin
            active_rx_pid[d]    = 8'd0;
            exp_sent_per_dst[d] = 0;
            for (int p = 0; p < 256; p++) begin
                exp_valid[d][p]    = 1'b0;
                pid_reserved[d][p] = 1'b0;
                exp_rsp_seen[d][p] = 1'b0;
                exp_rx_idx[d][p]   = 0;
            end
        end
    endtask

    task automatic apply_reset(input int hold_cycles = 3);
        life_total_delivered = life_total_delivered + get_epoch_delivered();
        life_total_flits     = life_total_flits + get_epoch_flits();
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

    // Global Watchdog (F-C5B-01: $fatal on expiration)
    always @(posedge clk) begin
        if (cyc_cnt >= int'(GLOBAL_WATCHDOG_CYC)) begin
            $fatal(1, "[FATAL] Global watchdog expired at cycle %0d!", cyc_cnt);
        end
    end

    // Continuous Scoreboard, Protocol Stability & Status Monitor
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cyc_cnt                 <= 0;
            cov_conc_cycles         <= 0;
            cov_max_active_src      <= 0;
            cov_hotspot_cont_cycles <= 0;
            prev_tx_req_stall       <= '0;
            prev_tx_data_stall      <= '0;
            prev_rx_rsp_stall       <= '0;
            prev_rx_data_stall      <= '0;
            prev_rx_last            <= '0;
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
            int act_cnt;
            cyc_cnt <= cyc_cnt + 1;

            if (init_done_must_stay_high) begin
                check("MON: system_init_done stayed HIGH during traffic", system_init_done === 1'b1);
            end

            act_cnt = 0;
            for (int n = 0; n < int'(NUM_NODES); n++) begin
                if (status_tx_busy[n] || tx_req_valid[n]) act_cnt = act_cnt + 1;
            end
            if (act_cnt > cov_max_active_src) cov_max_active_src <= act_cnt;
            if (act_cnt >= 2) cov_conc_cycles <= cov_conc_cycles + 1;

            // Observe hotspot contention on interior Node 5 PORT_LOCAL ORC
            begin
                logic [4:0] n5_req;
                n5_req = dut.u_mesh.gen_row[1].gen_col[1].u_router.gen_multi_flit_router.gen_orcs[0].req_for_orc;
                if (((n5_req & (n5_req - 5'd1)) != 5'd0) ||
                    (dut.u_mesh.gen_row[1].gen_col[1].u_router.gen_multi_flit_router.orc_output_locked[0] && (n5_req != 5'd0))) begin
                    cov_hotspot_cont_cycles <= cov_hotspot_cont_cycles + 1;
                end
            end

            if (!expect_errors_phase) begin
                if (|tx_error || |rx_error || |status_err || |status_framing_err || |status_hang_alert) begin
                    $fatal(1, "[FATAL] Unexpected error/alert at cyc=%0d tx_err=%h rx_err=%h s_err=%h f_err=%h hang=%h",
                           cyc_cnt, tx_error, rx_error, status_err, status_framing_err, status_hang_alert);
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
                        $fatal(1, "[FATAL] Unexpected rx_rsp on node %0d pid=0x%02x cyc=%0d", n, pid, cyc_cnt);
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
                            pid_reserved[n][pid]     <= 1'b0;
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
                        $fatal(1, "[FATAL] Unexpected rx_data on node %0d pid=0x%02x cyc=%0d", n, pid, cyc_cnt);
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
                            pid_reserved[n][pid]     <= 1'b0;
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
        input int          src,
        input int          dst,
        input logic [7:0]  pid,
        input int          len,
        input logic [13:0] hpld,
        input logic [21:0] seed_base,
        input bit          is_rand = 1'b0,
        input bit          record_sb = 1'b1,
        input int          collect_delay = 0
    );
        logic [X_WIDTH-1:0] dx;
        logic [Y_WIDTH-1:0] dy;
        logic [2:0] hops;
        dx   = X_WIDTH'(dst % MESH_WIDTH);
        dy   = Y_WIDTH'(dst / MESH_WIDTH);
        hops = 3'(manhattan_hops(src, dst));

        if (record_sb) begin
            if (exp_valid[dst][pid]) begin
                $fatal(1, "[FATAL] Scoreboard collision on dst=%0d pid=0x%02x!", dst, pid);
            end
            exp_valid[dst][pid]    = 1'b1;
            pid_reserved[dst][pid] = 1'b1;
            exp_src[dst][pid]      = src;
            exp_len[dst][pid]      = len;
            exp_head_pld[dst][pid] = (len == 1) ? hpld : {4'b0000, hpld[9:0]};
            exp_rsp_seen[dst][pid] = 1'b0;
            exp_rx_idx[dst][pid]   = 0;
            for (int i = 1; i < len; i++) begin
                exp_body_pld[dst][pid][i] = seed_base ^ (22'(i) * 22'h01_0101);
            end
            exp_sent_per_dst[dst] = exp_sent_per_dst[dst] + 1;
            if (is_rand) begin
                life_rand_sent             = life_rand_sent + 1;
                cov_pair_rand[src][dst]    = cov_pair_rand[src][dst] + 1;
                cov_len_rand[len]          = cov_len_rand[len] + 1;
                cov_hops_rand[hops]        = cov_hops_rand[hops] + 1;
            end else begin
                life_dir_sent              = life_dir_sent + 1;
                cov_pair_dir[src][dst]     = cov_pair_dir[src][dst] + 1;
                cov_len_dir[len]           = cov_len_dir[len] + 1;
                cov_hops_dir[hops]         = cov_hops_dir[hops] + 1;
            end
        end

        @(negedge clk);
        tx_req_valid[src]                 = 1'b1;
        tx_dest_x[(src*X_WIDTH)+:X_WIDTH] = dx;
        tx_dest_y[(src*Y_WIDTH)+:Y_WIDTH] = dy;
        tx_pkt_id[(src*8)+:8]             = pid;
        tx_len[(src*5)+:5]                = 5'(len);
        tx_head_payload[(src*14)+:14]     = hpld;
        do begin
            @(posedge clk);
        end while (!tx_req_ready[src]);
        if (record_sb) exp_req_cyc[dst][pid] = cyc_cnt;
        @(negedge clk);
        tx_req_valid[src] = 1'b0;

        for (int i = 1; i < len; i++) begin
            if (collect_delay > 0 && i == 1) repeat (collect_delay) @(posedge clk);
            @(negedge clk);
            tx_data_valid[src]    = 1'b1;
            tx_data[(src*22)+:22] = seed_base ^ (22'(i) * 22'h01_0101);
            do begin
                @(posedge clk);
            end while (!tx_data_ready[src]);
            @(negedge clk);
            tx_data_valid[src] = 1'b0;
        end
    endtask

    task automatic send_checked(
        input int          src,
        input int          dst,
        input int          len,
        input logic [13:0] hpld,
        input logic [21:0] seed_base,
        input bit          is_rand = 1'b0
    );
        logic [7:0] pid;
        bit ok;
        alloc_pid(4'(dst), pid, ok);
        while (!ok) begin
            @(posedge clk);
            alloc_pid(4'(dst), pid, ok);
        end
        send_packet(src, dst, pid, len, hpld, seed_base, is_rand, 1'b1, 0);
    endtask

    task automatic wait_system_drain(input int max_cycles = 1200);
        int c;
        c = 0;
        while ((get_exp_pending() > 0 || !system_quiescent) && c < max_cycles) begin
            @(posedge clk);
            c++;
        end
        #1;
        if (get_exp_pending() != 0 || system_quiescent !== 1'b1 ||
            status_tx_busy !== 16'h0 || status_rx_busy !== 16'h0) begin
            $fatal(1, "[FATAL] Drain timeout/mismatch: pend=%0d quies=%0b tx_busy=%h rx_busy=%h",
                   get_exp_pending(), system_quiescent, status_tx_busy, status_rx_busy);
        end
        check("DRAIN: all expected packets delivered and system_quiescent=1", 1'b1);
    endtask

    initial begin
        test_count               = 0;
        pass_count               = 0;
        fail_count               = 0;
        expect_errors_phase      = 1'b0;
        init_done_must_stay_high = 1'b0;
        life_dir_sent            = 0;
        life_rand_sent           = 0;
        life_recov_sent          = 0;
        life_aborted             = 0;
        life_rejected            = 0;
        life_rst_cancelled       = 0;
        life_fault_inj           = 0;
        life_total_delivered     = 0;
        life_total_flits         = 0;
        lat_6hop_l8              = 0;

        if (!$value$plusargs("SEED=%x", rng_seed)) begin
            rng_seed = DEFAULT_SEED;
        end
        bp_seed = rng_seed ^ 32'hA5A5_5A5A;
        for (int i = 0; i < int'(NUM_NODES); i++) begin
            next_pid[i]  = 8'h10;
            node_seed[i] = rng_seed ^ (32'(i + 1) * 32'h9E37_79B9);
            for (int j = 0; j < int'(NUM_NODES); j++) begin
                cov_pair_dir[i][j]  = 0;
                cov_pair_rand[i][j] = 0;
            end
        end
        for (int l = 1; l <= int'(MAX_PKT_LEN); l++) begin
            cov_len_dir[l]  = 0;
            cov_len_rand[l] = 0;
        end
        for (int h = 0; h <= 6; h++) begin
            cov_hops_dir[h]  = 0;
            cov_hops_rand[h] = 0;
        end

        $display("==========================================================");
        $display(" Starting tb_system_4x4_v03 Verification (SEED=0x%08x)", rng_seed);
        $display("==========================================================");

        // ----------------------------------------------------------------------
        // A. Reset & Tri-Tier Readiness
        // ----------------------------------------------------------------------
        apply_reset(3);
        #1;
        check("A1: mesh_ready=1 & ni_ready=16'hFFFF post-reset",
              mesh_ready === 1'b1 && ni_ready === 16'hFFFF && system_quiescent === 1'b1 &&
              ni_status_framing_err === 64'h0);
        check("A2: cycle 1 -> system_init_done=0 before posedge", system_init_done === 1'b0);
        @(posedge clk); #1;
        check("A3: cycle 2 -> system_init_done=1 & tx_req_ready=16'hFFFF",
              system_init_done === 1'b1 && tx_req_ready === 16'hFFFF);
        init_done_must_stay_high = 1'b1;

        // ----------------------------------------------------------------------
        // B. Exhaustive 256-Pair Connectivity Sweep (240 Directed + 16 Loopback)
        // ----------------------------------------------------------------------
        for (int s = 0; s < 16; s++) begin
            for (int d = 0; d < 16; d++) begin
                send_checked(s, d, 1, 14'(32'h2A00 | (s << 4) | d), 22'h0);
            end
            wait_system_drain();
        end

        // ----------------------------------------------------------------------
        // C. Legal Packet-Length Sweep (L=1..16) + 6-Hop L=16
        // ----------------------------------------------------------------------
        for (int l = 1; l <= 16; l++) begin
            send_checked(0, 15, l, 14'(32'h3550 ^ l), 22'(22'h2A_A555 ^ (l << 12)));
        end
        wait_system_drain();

        // ----------------------------------------------------------------------
        // D & E. Maximum-Distance 6-Hop Corner & Interior XY Routing Proof
        // ----------------------------------------------------------------------
        begin
            bit saw_ew0, saw_ew1, saw_ew2, saw_sn03, saw_sn13, saw_sn23;
            saw_ew0 = 0; saw_ew1 = 0; saw_ew2 = 0;
            saw_sn03 = 0; saw_sn13 = 0; saw_sn23 = 0;
            fork
                send_checked(0, 15, 4, 14'h03AA, 22'h15_5555);
                begin
                    for (int k = 0; k < 40; k++) begin
                        @(posedge clk);
                        if (dut.u_mesh.ew_valid[0][0]) saw_ew0 = 1'b1;
                        if (dut.u_mesh.ew_valid[0][1]) saw_ew1 = 1'b1;
                        if (dut.u_mesh.ew_valid[0][2]) saw_ew2 = 1'b1;
                        if (dut.u_mesh.sn_valid[0][3]) saw_sn03 = 1'b1;
                        if (dut.u_mesh.sn_valid[1][3]) saw_sn13 = 1'b1;
                        if (dut.u_mesh.sn_valid[2][3]) saw_sn23 = 1'b1;
                        check("D: XY 0->15 never turns South early at x=0", !dut.u_mesh.sn_valid[0][0]);
                    end
                end
            join
            wait_system_drain();
            check("D: XY 0->15 traversed all 6 X-first hops (ew[0][0..2] -> sn[0..2][3])",
                  saw_ew0 && saw_ew1 && saw_ew2 && saw_sn03 && saw_sn13 && saw_sn23);

            // Other 6-hop corners + interior-to-interior
            send_checked(15, 0, 4, 14'h0123, 22'h0A_AAAA);
            send_checked(3, 12, 4, 14'h0234, 22'h11_1111);
            send_checked(12, 3, 4, 14'h0345, 22'h22_2222);
            send_checked(5, 10, 4, 14'h005A, 22'h33_3333);
            wait_system_drain();
        end

        // ----------------------------------------------------------------------
        // F & G. 16-Endpoint Concurrent Permutation & Non-Quiescent Admission
        // ----------------------------------------------------------------------
        fork
            send_checked(0,  5,  4, 14'h0100, 22'h10_0000);
            send_checked(1,  6,  4, 14'h0101, 22'h10_0001);
            send_checked(2,  7,  4, 14'h0102, 22'h10_0002);
            send_checked(3,  8,  4, 14'h0103, 22'h10_0003);
            send_checked(4,  9,  4, 14'h0104, 22'h10_0004);
            send_checked(5,  10, 4, 14'h0105, 22'h10_0005);
            send_checked(6,  11, 4, 14'h0106, 22'h10_0006);
            send_checked(7,  12, 4, 14'h0107, 22'h10_0007);
            send_checked(8,  13, 4, 14'h0108, 22'h10_0008);
            send_checked(9,  14, 4, 14'h0109, 22'h10_0009);
            send_checked(10, 15, 4, 14'h010A, 22'h10_000A);
            send_checked(11, 0,  4, 14'h010B, 22'h10_000B);
            send_checked(12, 1,  4, 14'h010C, 22'h10_000C);
            send_checked(13, 2,  4, 14'h010D, 22'h10_000D);
            send_checked(14, 3,  4, 14'h010E, 22'h10_000E);
            send_checked(15, 4,  4, 14'h010F, 22'h10_000F);
        join
        wait_system_drain();
        check("F: all 16 sources observed concurrently active", cov_max_active_src == 16);

        begin
            bit non_q_admit;
            non_q_admit = 1'b0;
            fork
                send_checked(0, 15, 14, 14'h00F0, 22'h20_0000);
                begin
                    repeat (3) @(posedge clk);
                    if (!system_quiescent && tx_req_ready[9]) non_q_admit = 1'b1;
                    send_checked(9, 6, 2, 14'h00F9, 22'h29_0000);
                end
            join
            wait_system_drain();
            check("G: locally idle NI admitted while system_quiescent=0", non_q_admit);
        end

        // ----------------------------------------------------------------------
        // H & I. 15-to-1 Hotspot Contention on Interior Node 5 + Central-Link Contention
        // ----------------------------------------------------------------------
        fork
            send_checked(0,  5, 4, 14'h0200, 22'h30_0000);
            send_checked(1,  5, 4, 14'h0201, 22'h30_0001);
            send_checked(2,  5, 4, 14'h0202, 22'h30_0002);
            send_checked(3,  5, 4, 14'h0203, 22'h30_0003);
            send_checked(4,  5, 4, 14'h0204, 22'h30_0004);
            send_checked(6,  5, 4, 14'h0206, 22'h30_0006);
            send_checked(7,  5, 4, 14'h0207, 22'h30_0007);
            send_checked(8,  5, 4, 14'h0208, 22'h30_0008);
            send_checked(9,  5, 4, 14'h0209, 22'h30_0009);
            send_checked(10, 5, 4, 14'h020A, 22'h30_000A);
            send_checked(11, 5, 4, 14'h020B, 22'h30_000B);
            send_checked(12, 5, 4, 14'h020C, 22'h30_000C);
            send_checked(13, 5, 4, 14'h020D, 22'h30_000D);
            send_checked(14, 5, 4, 14'h020E, 22'h30_000E);
            send_checked(15, 5, 4, 14'h020F, 22'h30_000F);
        join
        wait_system_drain(2500);
        check("H: hotspot contention observed on Node 5", cov_hotspot_cont_cycles > 0);

        // ----------------------------------------------------------------------
        // J. Destination Backpressure (L=16 filling RX FIFO) + Independent Route Progress
        // ----------------------------------------------------------------------
        begin
            int bp_before;
            bp_before = cov_bp_stalls[15];
            @(negedge clk);
            rx_rsp_ready[15]  = 1'b0;
            rx_data_ready[15] = 1'b0;
            fork
                send_checked(0, 15, 16, 14'h02AA, 22'h07_7777);
                begin
                    while (!rx_rsp_valid[15]) @(posedge clk);
                    repeat (3) @(posedge clk);
                    @(negedge clk);
                    rx_rsp_ready[15] = 1'b1;
                    while (dut.local_out_ready[15] === 1'b1) @(posedge clk);
                    // Unrelated route 1->2 completes while Node 15 is stalled!
                    send_checked(1, 2, 2, 14'h0112, 22'h01_0000);
                    @(negedge clk);
                    rx_data_ready[15] = 1'b1;
                end
            join
            wait_system_drain();
            check("J: backpressure stalled Node 15 & filled RX FIFO while 1->2 progressed",
                  cov_bp_stalls[15] > bp_before);
        end

        // ----------------------------------------------------------------------
        // K, L, M. Cut-Through RX & Local tx_done on 6-Hop 0->15 (L=8)
        // ----------------------------------------------------------------------
        begin
            int head_arr_cyc, tail_arr_cyc, rsp_cyc, last_cyc, txd_cyc;
            logic [7:0] pid_klm;
            bit ok;
            alloc_pid(4'd15, pid_klm, ok);
            check("KLM: allocated pid for 0->15", ok);
            head_arr_cyc = -1;
            tail_arr_cyc = -1;
            fork
                send_packet(0, 15, pid_klm, 8, 14'h0355, 22'h19_9999);
                begin
                    for (int k = 0; k < 80; k++) begin
                        @(posedge clk);
                        if (dut.local_out_valid[15] && dut.local_out_ready[15]) begin
                            if (dut.local_out_data[(15*32)+30 +: 2] == FLIT_HEAD) head_arr_cyc = cyc_cnt;
                            if (dut.local_out_data[(15*32)+30 +: 2] == FLIT_TAIL) tail_arr_cyc = cyc_cnt;
                        end
                    end
                end
            join
            wait_system_drain();
            rsp_cyc     = rx_rsp_fire_cyc_last[15];
            last_cyc    = rx_last_fire_cyc_last[15];
            txd_cyc     = tx_done_cyc_last[0];
            lat_6hop_l8 = last_cyc - exp_req_cyc[15][pid_klm];
            check("L: cut-through RX delivered HEAD before TAIL arrived at Node 15",
                  (head_arr_cyc >= 0) && (tail_arr_cyc > head_arr_cyc) &&
                  (rsp_cyc > head_arr_cyc) && (rsp_cyc < tail_arr_cyc));
            check("M: tx_done pulsed locally before destination rx_last",
                  (txd_cyc > 0) && (txd_cyc < last_cyc));
            $display("  [INFO] 6-Hop Cut-Through (0->15, L=8): head_arr=%0d rsp_fire=%0d tx_done=%0d tail_arr=%0d rx_last=%0d lat=%0d cyc",
                     head_arr_cyc, rsp_cyc, txd_cyc, tail_arr_cyc, last_cyc, lat_6hop_l8);
        end

        // ----------------------------------------------------------------------
        // N. Invalid Requests (L=0, L=17, TX_COLLECT Timeout)
        // ----------------------------------------------------------------------
        expect_errors_phase = 1'b1;
        begin
            int e0;
            e0 = tx_err_cnt[0];
            @(negedge clk);
            tx_req_valid[0] = 1'b1; tx_len[4:0] = 5'd0; tx_dest_x[1:0] = 2'd3; tx_dest_y[1:0] = 2'd3;
            @(posedge clk); #1;
            @(negedge clk);
            tx_len[4:0] = 5'd17;
            @(posedge clk); #1;
            @(negedge clk);
            tx_len[4:0] = 5'd3; tx_pkt_id[7:0] = 8'hEE;
            @(posedge clk);
            @(negedge clk);
            tx_req_valid[0] = 1'b0;
            repeat (ENDPOINT_HANG_TIMEOUT + 3) @(posedge clk);
            #1;
            life_rejected = life_rejected + 2;
            life_aborted  = life_aborted + 1;
            check("N: node 0 flagged L=0, L=17, and TX_COLLECT abort with 0 mesh leaks",
                  tx_err_cnt[0] == e0 + 3 && get_exp_pending() == 0 && system_quiescent === 1'b1);
        end
        expect_errors_phase = 1'b0;

        // ----------------------------------------------------------------------
        // P1. F-C5P-02 Fault Injection at Interior Node 5
        // ----------------------------------------------------------------------
        expect_errors_phase = 1'b1;
        begin
            int r5;
            r5 = rx_err_cnt[5];
            @(negedge clk);
            force dut.local_out_data[(5*32)+:32] = FAULT_BODY_FLIT;
            force dut.local_out_valid[5]         = 1'b1;
            do begin
                @(posedge clk);
            end while (!dut.local_out_ready[5]);
            @(negedge clk);
            release dut.local_out_data[(5*32)+:32];
            release dut.local_out_valid[5];
            life_fault_inj = life_fault_inj + 1;
            repeat (3) @(posedge clk); #1;
            check("P1 (F-C5P-02): ANOM_04_ORPHAN_BODY isolated to Node 5",
                  rx_err_cnt[5] == r5 + 1 && ni_status_framing_err[(5*4)+:4] === ANOM_04_ORPHAN_BODY);
        end
        expect_errors_phase = 1'b0;
        send_checked(1, 5, 2, 14'h02CC, 22'h0C_CCCC);
        wait_system_drain();
        check("P1 recovery: ni_status_framing_err[5] cleared to ANOM_NONE",
              ni_status_framing_err[(5*4)+:4] === ANOM_NONE);

        // ----------------------------------------------------------------------
        // P2. F-C5B-02 Directed Packet-ID Wraparound Collision Test (254->255->0->1)
        // ----------------------------------------------------------------------
        begin
            logic [7:0] p_hold, p_wrap1, p_wrap2, p_coll;
            bit ok;
            next_pid[5] = 8'd254;
            alloc_pid(4'd5, p_hold, ok); // 254
            check("P2a: allocated ID 254", ok && p_hold == 8'd254);
            alloc_pid(4'd5, p_wrap1, ok); // 255
            alloc_pid(4'd5, p_wrap2, ok); // 0 (wrapped!)
            check("P2b: wrapped 255 -> 0 cleanly", ok && p_wrap1 == 8'd255 && p_wrap2 == 8'd0);

            // Keep 254 in-flight via 8-cycle TX_COLLECT pause while testing collision!
            fork
                send_packet(0, 5, p_hold, 3, 14'h0254, 22'h02_5400, 1'b0, 1'b1, 8);
                begin
                    send_packet(1, 5, p_wrap1, 1, 14'h0255, 22'h0, 1'b0, 1'b1, 0);
                    send_packet(2, 5, p_wrap2, 1, 14'h0000, 22'h0, 1'b0, 1'b1, 0);
                    // Force allocator pointer back to 254 while 254 is STILL outstanding!
                    next_pid[5] = 8'd254;
                    alloc_pid(4'd5, p_coll, ok);
                    check("P2c: allocator skipped occupied ID 254 & chose free ID",
                          ok && p_coll != 8'd254 && exp_valid[5][p_hold] === 1'b1);
                    send_packet(3, 5, p_coll, 2, 14'h0111, 22'h01_1100, 1'b0, 1'b1, 0);
                end
            join
            wait_system_drain();
        end

        // ----------------------------------------------------------------------
        // O. Reset During Active Traffic (TX_COLLECT, TX_INJECT, Flight, RX Stall)
        // ----------------------------------------------------------------------
        begin : blk_rst_4x4
            @(negedge clk);
            rx_data_ready[15] = 1'b0;
            fork : fk_rst4
                send_packet(12, 15, 8'hA0, 4, 14'h0111, 22'h01_0001, 1'b0, 1'b0, 0);
                send_packet(1,  0,  8'hA1, 6, 14'h0222, 22'h02_0002, 1'b0, 1'b0, 0);
                begin
                    @(negedge clk);
                    tx_req_valid[0] = 1'b1; tx_dest_x[1:0] = 2'd3; tx_dest_y[1:0] = 2'd3;
                    tx_len[4:0] = 5'd4; tx_pkt_id[7:0] = 8'h77;
                    @(posedge clk);
                    @(negedge clk);
                    tx_req_valid[0] = 1'b0;
                end
            join_none
            repeat (3) @(posedge clk);
            disable fk_rst4;
            life_rst_cancelled = life_rst_cancelled + 3;
            apply_reset(3);
            repeat (2) @(posedge clk); #1;
            check("O: active-traffic reset cleared state & re-latched system_init_done",
                  system_init_done === 1'b1 && system_quiescent === 1'b1 &&
                  get_reserved_count() == 0 && rx_rsp_valid === 16'h0 && rx_data_valid === 16'h0);
            init_done_must_stay_high = 1'b1;
            life_recov_sent = life_recov_sent + 1;
            life_dir_sent   = life_dir_sent - 1; // send_checked below counts into life_dir_sent
            send_checked(0, 15, 3, 14'h0333, 22'h03_0003);
            wait_system_drain();
        end

        // ----------------------------------------------------------------------
        // Q. Deterministic Randomized 16-Node Traffic (32 batches x 16 = 512 Pkts)
        // ----------------------------------------------------------------------
        begin
            int rand_dst   [0:15];
            int rand_len   [0:15];
            logic [13:0] rand_hpld  [0:15];
            logic [21:0] rand_sbase [0:15];
            for (int batch = 0; batch < 32; batch++) begin
                for (int s = 0; s < 16; s++) begin
                    int cur_seed;
                    cur_seed = node_seed[s];
                    if ((batch % 4) == 0) begin
                        rand_dst[s] = (s + (batch / 4) + 1) % 16; // Permutation
                    end else if ((batch % 4) == 1) begin
                        rand_dst[s] = 5; // Hotspot interior
                    end else begin
                        rand_dst[s] = $urandom(cur_seed) % 16; // Uniform
                    end
                    rand_len[s]   = ($urandom(cur_seed) % 16) + 1;
                    rand_hpld[s]  = 14'($urandom(cur_seed));
                    rand_sbase[s] = 22'($urandom(cur_seed));
                    node_seed[s]  = cur_seed;
                end
                fork
                    send_checked(0,  rand_dst[0],  rand_len[0],  rand_hpld[0],  rand_sbase[0],  1'b1);
                    send_checked(1,  rand_dst[1],  rand_len[1],  rand_hpld[1],  rand_sbase[1],  1'b1);
                    send_checked(2,  rand_dst[2],  rand_len[2],  rand_hpld[2],  rand_sbase[2],  1'b1);
                    send_checked(3,  rand_dst[3],  rand_len[3],  rand_hpld[3],  rand_sbase[3],  1'b1);
                    send_checked(4,  rand_dst[4],  rand_len[4],  rand_hpld[4],  rand_sbase[4],  1'b1);
                    send_checked(5,  rand_dst[5],  rand_len[5],  rand_hpld[5],  rand_sbase[5],  1'b1);
                    send_checked(6,  rand_dst[6],  rand_len[6],  rand_hpld[6],  rand_sbase[6],  1'b1);
                    send_checked(7,  rand_dst[7],  rand_len[7],  rand_hpld[7],  rand_sbase[7],  1'b1);
                    send_checked(8,  rand_dst[8],  rand_len[8],  rand_hpld[8],  rand_sbase[8],  1'b1);
                    send_checked(9,  rand_dst[9],  rand_len[9],  rand_hpld[9],  rand_sbase[9],  1'b1);
                    send_checked(10, rand_dst[10], rand_len[10], rand_hpld[10], rand_sbase[10], 1'b1);
                    send_checked(11, rand_dst[11], rand_len[11], rand_hpld[11], rand_sbase[11], 1'b1);
                    send_checked(12, rand_dst[12], rand_len[12], rand_hpld[12], rand_sbase[12], 1'b1);
                    send_checked(13, rand_dst[13], rand_len[13], rand_hpld[13], rand_sbase[13], 1'b1);
                    send_checked(14, rand_dst[14], rand_len[14], rand_hpld[14], rand_sbase[14], 1'b1);
                    send_checked(15, rand_dst[15], rand_len[15], rand_hpld[15], rand_sbase[15], 1'b1);
                    begin
                        for (int k = 0; k < 18; k++) begin
                            @(negedge clk);
                            for (int n = 0; n < 16; n++) begin
                                rx_rsp_ready[n]  = (($urandom(bp_seed) % 100) < 80);
                                rx_data_ready[n] = (($urandom(bp_seed) % 100) < 75);
                            end
                            @(posedge clk);
                        end
                        @(negedge clk);
                        rx_rsp_ready  = 16'hFFFF;
                        rx_data_ready = 16'hFFFF;
                    end
                join
                if ((batch % 8) == 7) wait_system_drain(2000);
            end
        end
        wait_system_drain(2000);

        // Post-drain observation window
        repeat (20) @(posedge clk);
        if (get_exp_pending() != 0 || get_reserved_count() != 0 || system_quiescent !== 1'b1) begin
            $fatal(1, "[FATAL] Final drain/reservation leak: pend=%0d resv=%0d quies=%0b",
                   get_exp_pending(), get_reserved_count(), system_quiescent);
        end

        begin
            int tot_bp, tot_lat, tot_lcnt, ep_deliv, ep_flits;
            tot_bp   = 0; tot_lat = 0; tot_lcnt = 0;
            for (int n = 0; n < 16; n++) begin
                tot_bp   = tot_bp + cov_bp_stalls[n];
                tot_lat  = tot_lat + lat_sum_per_dst[n];
                tot_lcnt = tot_lcnt + lat_cnt_per_dst[n];
            end
            ep_deliv = life_total_delivered + get_epoch_delivered();
            ep_flits = life_total_flits + get_epoch_flits();
            $display("==========================================================");
            $display(" 4x4 Accounting & Coverage (SEED=0x%08x)", rng_seed);
            $display("  Directed=%0d, Rand=%0d, Recov=%0d, TotalDelivered=%0d, TotalFlits=%0d",
                     life_dir_sent, life_rand_sent, life_recov_sent, ep_deliv, ep_flits);
            $display("  Rejected=%0d, Aborted=%0d, RstCancelled=%0d, FaultInj=%0d",
                     life_rejected, life_aborted, life_rst_cancelled, life_fault_inj);
            $display("  MaxActiveSrc=%0d, ConcCycles=%0d, HotspotContCycles=%0d, BPStalls=%0d",
                     cov_max_active_src, cov_conc_cycles, cov_hotspot_cont_cycles, tot_bp);
            $display("  6-Hop Uncontended Lat (0->15, L=8)=%0d cyc, Post-Reset Avg Lat=%0d cyc",
                     lat_6hop_l8, (tot_lcnt > 0) ? (tot_lat / tot_lcnt) : 0);
            $display(" tb_system_4x4_v03 Complete: Total=%0d, Pass=%0d, Fail=%0d",
                     test_count, pass_count, fail_count);
            $display("==========================================================");
        end

        if (fail_count == 0) begin
            $display("[ALL TESTS PASSED]");
            $finish;
        end else begin
            $fatal(1, "[TEST SUITE FAILED] fail_count=%0d", fail_count);
        end
    end

endmodule : tb_system_4x4_v03

`default_nettype wire
