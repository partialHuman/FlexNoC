// ==============================================================================
// File: tb_flexnoc_ni_rx.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: Self-checking unit testbench for FlexNoC v0.3.0 C4 RX Network
//              Interface (flexnoc_ni RX cut-through path).
//              Validates SINGLE/HEAD/BODY/TAIL reception, cut-through delivery
//              before TAIL arrival, L>4 (L=16) progress under depth-4 FIFO,
//              endpoint & router backpressure stability, ANOM-01/03/04/05/06/07/09
//              anomaly detection & recovery, reset, TX+RX concurrency, and
//              deterministic-seed randomized traffic with an independent scoreboard.
// ==============================================================================

`timescale 1ns/1ps
`default_nettype none

module tb_flexnoc_ni_rx;

    import flexnoc_pkg::*;

    localparam int unsigned DATA_WIDTH            = DEFAULT_FLIT_WIDTH;
    localparam int unsigned X_WIDTH               = DEFAULT_X_WIDTH;
    localparam int unsigned Y_WIDTH               = DEFAULT_Y_WIDTH;
    localparam int unsigned FIFO_DEPTH            = DEFAULT_FIFO_DEPTH;
    localparam int unsigned PKT_BUF_DEPTH         = MAX_PKT_LEN;
    localparam int unsigned NI_NODE_X             = 1;
    localparam int unsigned NI_NODE_Y             = 1;
    localparam int unsigned MESH_WIDTH            = 3;
    localparam int unsigned MESH_HEIGHT           = 3;
    localparam int unsigned ENDPOINT_HANG_TIMEOUT = 8;
    localparam int unsigned RNG_SEED              = 32'hC403_2026;

    logic clk;
    logic rst_n;

    // TX signals (driven for concurrency test; idle otherwise)
    logic                                    tx_req_valid;
    wire                                     tx_req_ready;
    logic [X_WIDTH-1:0]                      tx_dest_x;
    logic [Y_WIDTH-1:0]                      tx_dest_y;
    logic [DEFAULT_PKT_ID_WIDTH-1:0]         tx_pkt_id;
    logic [DECODED_LEN_WIDTH-1:0]            tx_len;
    logic [SINGLE_PAYLOAD_WIDTH-1:0]         tx_head_payload;
    logic                                    tx_data_valid;
    wire                                     tx_data_ready;
    logic [STREAM_PAYLOAD_WIDTH-1:0]         tx_data;
    wire                                     tx_done;
    wire                                     tx_error;

    // RX signals
    wire                                     rx_rsp_valid;
    logic                                    rx_rsp_ready;
    wire  [X_WIDTH-1:0]                      rx_src_x;
    wire  [Y_WIDTH-1:0]                      rx_src_y;
    wire  [DEFAULT_PKT_ID_WIDTH-1:0]         rx_pkt_id;
    wire  [DECODED_LEN_WIDTH-1:0]            rx_len;
    wire  [SINGLE_PAYLOAD_WIDTH-1:0]         rx_head_payload;
    wire                                     rx_data_valid;
    logic                                    rx_data_ready;
    wire  [STREAM_PAYLOAD_WIDTH-1:0]         rx_data;
    wire                                     rx_last;
    wire                                     rx_error;

    // Router Local Port
    wire  [DATA_WIDTH-1:0]                   in_local_data;
    wire                                     in_local_valid;
    logic                                    in_local_ready;
    logic [DATA_WIDTH-1:0]                   out_local_data;
    logic                                    out_local_valid;
    wire                                     out_local_ready;

    // Status
    logic                                    system_init_done;
    wire                                     ni_ready;
    wire  [3:0]                              status_framing_err;
    wire                                     status_tx_busy;
    wire                                     status_rx_busy;

    flexnoc_ni #(
        .DATA_WIDTH            (DATA_WIDTH),
        .X_WIDTH               (X_WIDTH),
        .Y_WIDTH               (Y_WIDTH),
        .FIFO_DEPTH            (FIFO_DEPTH),
        .PKT_BUF_DEPTH         (PKT_BUF_DEPTH),
        .NI_NODE_X             (NI_NODE_X),
        .NI_NODE_Y             (NI_NODE_Y),
        .MESH_WIDTH            (MESH_WIDTH),
        .MESH_HEIGHT           (MESH_HEIGHT),
        .ENDPOINT_HANG_TIMEOUT (ENDPOINT_HANG_TIMEOUT)
    ) dut (
        .clk                (clk),
        .rst_n              (rst_n),
        .tx_req_valid       (tx_req_valid),
        .tx_req_ready       (tx_req_ready),
        .tx_dest_x          (tx_dest_x),
        .tx_dest_y          (tx_dest_y),
        .tx_pkt_id          (tx_pkt_id),
        .tx_len             (tx_len),
        .tx_head_payload    (tx_head_payload),
        .tx_data_valid      (tx_data_valid),
        .tx_data_ready      (tx_data_ready),
        .tx_data            (tx_data),
        .tx_done            (tx_done),
        .tx_error           (tx_error),
        .rx_rsp_valid       (rx_rsp_valid),
        .rx_rsp_ready       (rx_rsp_ready),
        .rx_src_x           (rx_src_x),
        .rx_src_y           (rx_src_y),
        .rx_pkt_id          (rx_pkt_id),
        .rx_len             (rx_len),
        .rx_head_payload    (rx_head_payload),
        .rx_data_valid      (rx_data_valid),
        .rx_data_ready      (rx_data_ready),
        .rx_data            (rx_data),
        .rx_last            (rx_last),
        .rx_error           (rx_error),
        .in_local_data      (in_local_data),
        .in_local_valid     (in_local_valid),
        .in_local_ready     (in_local_ready),
        .out_local_data     (out_local_data),
        .out_local_valid    (out_local_valid),
        .out_local_ready    (out_local_ready),
        .system_init_done   (system_init_done),
        .ni_ready           (ni_ready),
        .status_framing_err (status_framing_err),
        .status_tx_busy     (status_tx_busy),
        .status_rx_busy     (status_rx_busy)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    int test_count = 0;
    int pass_count = 0;
    int fail_count = 0;
    int rng_seed   = RNG_SEED;

    // Independent Expected Scoreboard Queues
    logic [X_WIDTH-1:0]              exp_src_x_q[$];
    logic [Y_WIDTH-1:0]              exp_src_y_q[$];
    logic [DEFAULT_PKT_ID_WIDTH-1:0] exp_pkt_id_q[$];
    logic [DECODED_LEN_WIDTH-1:0]    exp_len_q[$];
    logic [SINGLE_PAYLOAD_WIDTH-1:0] exp_head_pld_q[$];
    logic                            exp_rsp_last_q[$];

    logic [STREAM_PAYLOAD_WIDTH-1:0] exp_data_q[$];
    logic                            exp_data_last_q[$];

    int rx_rsp_cnt;
    int rx_data_cnt;
    int rx_err_cnt;
    int tx_done_cnt;
    int tx_inj_cnt;

    // Stall-stability tracking
    logic                            prev_rsp_stall;
    logic [X_WIDTH-1:0]              prev_src_x;
    logic [Y_WIDTH-1:0]              prev_src_y;
    logic [DEFAULT_PKT_ID_WIDTH-1:0] prev_pkt_id;
    logic [DECODED_LEN_WIDTH-1:0]    prev_len;
    logic [SINGLE_PAYLOAD_WIDTH-1:0] prev_head_payload;
    logic                            prev_rsp_last;

    logic                            prev_data_stall;
    logic [STREAM_PAYLOAD_WIDTH-1:0] prev_data;
    logic                            prev_data_last;

    task automatic check(input string msg, input logic cond);
        test_count++;
        if (cond === 1'b1) begin
            pass_count++;
        end else begin
            fail_count++;
            $display("[FAIL] %0t | %s (rsp_v=%0b data_v=%0b err=%0b anom=%0d exp_rsp=%0d exp_data=%0d)",
                     $time, msg, rx_rsp_valid, rx_data_valid, rx_error,
                     status_framing_err, exp_pkt_id_q.size(), exp_data_q.size());
        end
    endtask

    task automatic push_exp_rsp(
        input logic [X_WIDTH-1:0]              sx,
        input logic [Y_WIDTH-1:0]              sy,
        input logic [DEFAULT_PKT_ID_WIDTH-1:0] pid,
        input logic [DECODED_LEN_WIDTH-1:0]    len,
        input logic [SINGLE_PAYLOAD_WIDTH-1:0] hpld,
        input logic                            last
    );
        exp_src_x_q.push_back(sx);
        exp_src_y_q.push_back(sy);
        exp_pkt_id_q.push_back(pid);
        exp_len_q.push_back(len);
        exp_head_pld_q.push_back(hpld);
        exp_rsp_last_q.push_back(last);
    endtask

    task automatic push_exp_data(
        input logic [STREAM_PAYLOAD_WIDTH-1:0] data,
        input logic                            last
    );
        exp_data_q.push_back(data);
        exp_data_last_q.push_back(last);
    endtask

    task automatic apply_reset();
        rst_n            = 1'b0;
        tx_req_valid     = 1'b0;
        tx_dest_x        = '0;
        tx_dest_y        = '0;
        tx_pkt_id        = '0;
        tx_len           = '0;
        tx_head_payload  = '0;
        tx_data_valid    = 1'b0;
        tx_data          = '0;
        rx_rsp_ready     = 1'b1;
        rx_data_ready    = 1'b1;
        in_local_ready   = 1'b1;
        out_local_valid  = 1'b0;
        out_local_data   = '0;
        system_init_done = 1'b1;
        exp_src_x_q.delete();
        exp_src_y_q.delete();
        exp_pkt_id_q.delete();
        exp_len_q.delete();
        exp_head_pld_q.delete();
        exp_rsp_last_q.delete();
        exp_data_q.delete();
        exp_data_last_q.delete();
        repeat (3) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        #1;
    endtask

    // Continuous RX scoreboard & protocol invariant monitor
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            prev_rsp_stall    <= 1'b0;
            prev_src_x        <= '0;
            prev_src_y        <= '0;
            prev_pkt_id       <= '0;
            prev_len          <= '0;
            prev_head_payload <= '0;
            prev_rsp_last     <= 1'b0;
            prev_data_stall   <= 1'b0;
            prev_data         <= '0;
            prev_data_last    <= 1'b0;
            rx_rsp_cnt        <= 0;
            rx_data_cnt       <= 0;
            rx_err_cnt        <= 0;
            tx_done_cnt       <= 0;
            tx_inj_cnt        <= 0;
        end else begin
            // 1. Mutual exclusion of rx_rsp_valid and rx_data_valid
            check("INV: rx_rsp_valid & rx_data_valid mutex", !(rx_rsp_valid && rx_data_valid));

            // 2. Stall stability for rx_rsp_*
            if (prev_rsp_stall) begin
                check("INV: rx_rsp_valid held stable under stall", rx_rsp_valid === 1'b1);
                check("INV: rx_rsp metadata held stable under stall",
                      (rx_src_x === prev_src_x) &&
                      (rx_src_y === prev_src_y) &&
                      (rx_pkt_id === prev_pkt_id) &&
                      (rx_len === prev_len) &&
                      (rx_head_payload === prev_head_payload) &&
                      (rx_last === prev_rsp_last));
            end
            prev_rsp_stall    <= rx_rsp_valid && !rx_rsp_ready;
            prev_src_x        <= rx_src_x;
            prev_src_y        <= rx_src_y;
            prev_pkt_id       <= rx_pkt_id;
            prev_len          <= rx_len;
            prev_head_payload <= rx_head_payload;
            prev_rsp_last     <= rx_last;

            // 3. Stall stability for rx_data_*
            if (prev_data_stall) begin
                check("INV: rx_data_valid held stable under stall", rx_data_valid === 1'b1);
                check("INV: rx_data & rx_last held stable under stall",
                      (rx_data === prev_data) && (rx_last === prev_data_last));
            end
            prev_data_stall <= rx_data_valid && !rx_data_ready;
            prev_data       <= rx_data;
            prev_data_last  <= rx_last;

            // 4. Scoreboard checks on handshakes
            if (rx_rsp_valid && rx_rsp_ready) begin
                rx_rsp_cnt <= rx_rsp_cnt + 1;
                if (exp_pkt_id_q.size() == 0) begin
                    check("SB: unexpected rx_rsp handshake", 1'b0);
                end else begin
                    logic [X_WIDTH-1:0]              esx;
                    logic [Y_WIDTH-1:0]              esy;
                    logic [DEFAULT_PKT_ID_WIDTH-1:0] epid;
                    logic [DECODED_LEN_WIDTH-1:0]    elen;
                    logic [SINGLE_PAYLOAD_WIDTH-1:0] ehpld;
                    logic                            elast;
                    esx   = exp_src_x_q.pop_front();
                    esy   = exp_src_y_q.pop_front();
                    epid  = exp_pkt_id_q.pop_front();
                    elen  = exp_len_q.pop_front();
                    ehpld = exp_head_pld_q.pop_front();
                    elast = exp_rsp_last_q.pop_front();
                    check($sformatf("SB: rx_rsp match pid=0x%02x len=%0d", epid, elen),
                          (rx_src_x        === esx) &&
                          (rx_src_y        === esy) &&
                          (rx_pkt_id       === epid) &&
                          (rx_len          === elen) &&
                          (rx_head_payload === ehpld) &&
                          (rx_last         === elast));
                end
            end

            if (rx_data_valid && rx_data_ready) begin
                rx_data_cnt <= rx_data_cnt + 1;
                if (exp_data_q.size() == 0) begin
                    check("SB: unexpected rx_data handshake", 1'b0);
                end else begin
                    logic [STREAM_PAYLOAD_WIDTH-1:0] edata;
                    logic                            elast;
                    edata = exp_data_q.pop_front();
                    elast = exp_data_last_q.pop_front();
                    check($sformatf("SB: rx_data match last=%0b", elast),
                          (rx_data === edata) && (rx_last === elast));
                end
            end

            if (rx_error) rx_err_cnt <= rx_err_cnt + 1;
            if (tx_done)  tx_done_cnt <= tx_done_cnt + 1;
            if (in_local_valid && in_local_ready && (in_local_data !== 32'h0)) begin
                tx_inj_cnt <= tx_inj_cnt + 1;
            end
        end
    end

    // Drive a single 32-bit flit into out_local_* honoring out_local_ready
    task automatic push_router_flit(input logic [DATA_WIDTH-1:0] flit, input int bubble_cycles = 0);
        repeat (bubble_cycles) @(posedge clk);
        @(negedge clk);
        out_local_valid = 1'b1;
        out_local_data  = flit;
        do begin
            @(posedge clk);
        end while (!out_local_ready);
        @(negedge clk);
        out_local_valid = 1'b0;
    endtask

    // Generate & stream a complete legal packet (L=1..16) and enqueue independent expected outputs
    task automatic send_rx_packet(
        input logic [X_WIDTH-1:0]              sx,
        input logic [Y_WIDTH-1:0]              sy,
        input logic [DEFAULT_PKT_ID_WIDTH-1:0] pid,
        input int                              len,
        input logic [SINGLE_PAYLOAD_WIDTH-1:0] hpld,
        input logic [STREAM_PAYLOAD_WIDTH-1:0] seed_base,
        input int                              bubble_cycles = 0
    );
        push_exp_rsp(sx, sy, pid, DECODED_LEN_WIDTH'(len),
                     (len == 1) ? hpld : {4'b0000, hpld[9:0]}, (len == 1));

        if (len == 1) begin
            push_router_flit(create_single_flit(X_WIDTH'(NI_NODE_X), Y_WIDTH'(NI_NODE_Y), sx, sy, pid, hpld),
                             bubble_cycles);
        end else begin
            push_router_flit(create_head_flit(X_WIDTH'(NI_NODE_X), Y_WIDTH'(NI_NODE_Y), sx, sy, pid,
                                              encode_pkt_len(DECODED_LEN_WIDTH'(len)), hpld[9:0]),
                             bubble_cycles);
            for (int i = 2; i <= len; i++) begin
                logic [STREAM_PAYLOAD_WIDTH-1:0] pld;
                pld = seed_base + STREAM_PAYLOAD_WIDTH'(i);
                push_exp_data(pld, (i == len));
                if (i == len) begin
                    push_router_flit(create_tail_flit(pid, pld), bubble_cycles);
                end else begin
                    push_router_flit(create_body_flit(pid, pld), bubble_cycles);
                end
            end
        end
    endtask

    task automatic wait_for_rx_idle(input int max_cycles = 200);
        int cyc;
        cyc = 0;
        while ((status_rx_busy || exp_pkt_id_q.size() > 0 || exp_data_q.size() > 0) && cyc < max_cycles) begin
            @(posedge clk);
            cyc++;
        end
        #1;
        check("Wait: RX idle and scoreboard drained",
              (status_rx_busy === 1'b0) && (exp_pkt_id_q.size() == 0) && (exp_data_q.size() == 0));
    endtask

    initial begin
        $display("==================================================");
        $display(" Starting tb_flexnoc_ni_rx Verification (SEED=0x%08x)", RNG_SEED);
        $display("==================================================");

        // ----------------------------------------------------------------------
        // 1. Reset & Idle Readiness
        // ----------------------------------------------------------------------
        apply_reset();
        check("R01a: ni_ready high after reset", ni_ready === 1'b1);
        check("R01b: out_local_ready high at idle", out_local_ready === 1'b1);
        check("R01c: rx_rsp_valid/rx_data_valid/rx_error low at idle",
              rx_rsp_valid === 1'b0 && rx_data_valid === 1'b0 && rx_error === 1'b0);
        check("R01d: status_framing_err == ANOM_NONE at idle", status_framing_err === ANOM_NONE);
        check("R01e: status_rx_busy low and TX idle at reset",
              status_rx_busy === 1'b0 && status_tx_busy === 1'b0 &&
              tx_req_ready === 1'b1 && tx_data_ready === 1'b0 && tx_error === 1'b0);

        // ----------------------------------------------------------------------
        // 2. Basic Protocol: SINGLE (L=1), Min Multi-Flit (L=2), L=4, Max (L=16)
        // ----------------------------------------------------------------------
        send_rx_packet(2'd0, 2'd2, 8'h11, 1, 14'h3555, 22'h0);
        wait_for_rx_idle();

        send_rx_packet(2'd2, 2'd0, 8'h22, 2, 14'h01AB, 22'h01_0000);
        wait_for_rx_idle();

        for (int len = 1; len <= 16; len++) begin
            send_rx_packet(2'd1, 2'd2, 8'(8'h30 + len), len, 14'(14'h2A00 + len), 22'(len << 8));
            wait_for_rx_idle();
        end

        // ----------------------------------------------------------------------
        // 3. Cut-Through Proof: rx_rsp_valid asserts BEFORE TAIL arrives
        // ----------------------------------------------------------------------
        begin
            push_exp_rsp(2'd0, 2'd1, 8'h55, 5'd6, 14'h02AA, 1'b0);

            rx_rsp_ready  = 1'b0; // Hold so we can observe rx_rsp_valid before BODY/TAIL
            rx_data_ready = 1'b1;
            push_router_flit(create_head_flit(2'd1, 2'd1, 2'd0, 2'd1, 8'h55, 4'd5, 10'h2AA));
            #1;
            check("R03a: Cut-through rx_rsp_valid=1 immediately after HEAD (before BODY/TAIL)",
                  rx_rsp_valid === 1'b1 && rx_last === 1'b0 && rx_len === 5'd6 && status_rx_busy === 1'b1);
            // Hold stall for 3 cycles, then accept header
            repeat (3) @(posedge clk);
            @(negedge clk);
            rx_rsp_ready = 1'b1;
            @(posedge clk); #1;

            // Stream remaining 5 flits (4 BODY + 1 TAIL)
            for (int i = 2; i <= 6; i++) begin
                logic [STREAM_PAYLOAD_WIDTH-1:0] pld;
                pld = 22'(22'h10_0000 + i);
                push_exp_data(pld, (i == 6));
                push_router_flit((i == 6) ? create_tail_flit(8'h55, pld) : create_body_flit(8'h55, pld));
            end
            wait_for_rx_idle();
        end

        // ----------------------------------------------------------------------
        // 4. Router Bubbles (10-cycle pause mid-packet)
        // ----------------------------------------------------------------------
        send_rx_packet(2'd2, 2'd2, 8'h66, 6, 14'h00FF, 22'h05_0000, 10);
        wait_for_rx_idle(300);

        // ----------------------------------------------------------------------
        // 5. Endpoint Backpressure on L=16 (> FIFO_DEPTH=4) & Lossless Recovery
        // ----------------------------------------------------------------------
        begin
            int r_before;
            r_before = rx_data_cnt;
            rx_rsp_ready  = 1'b1;
            rx_data_ready = 1'b0; // Stall endpoint data sink!

            fork
                send_rx_packet(2'd0, 2'd0, 8'h77, 16, 14'h0333, 22'h12_3400);
                begin
                    // Wait until RX FIFO fills completely and deasserts out_local_ready
                    int wait_c;
                    wait_c = 0;
                    while (out_local_ready === 1'b1 && wait_c < 30) begin
                        @(posedge clk);
                        wait_c++;
                    end
                    #1;
                    check("R05a: out_local_ready deasserted when depth-4 RX FIFO fills under stall",
                          out_local_ready === 1'b0 && rx_data_valid === 1'b1);
                    repeat (8) @(posedge clk);
                    check("R05b: zero data transferred while rx_data_ready=0", rx_data_cnt == r_before);
                    @(negedge clk);
                    rx_data_ready = 1'b1;
                end
            join
            wait_for_rx_idle(300);
            check("R05c: all 15 BODY/TAIL flits of L=16 delivered after stall release",
                  rx_data_cnt == r_before + 15);
        end

        // ----------------------------------------------------------------------
        // 6. Framing Anomalies: ANOM-01, ANOM-03, ANOM-04, ANOM-05, ANOM-06, ANOM-07, ANOM-09
        // ----------------------------------------------------------------------
        // 6a. ANOM-04: Orphan BODY in RX_IDLE
        begin
            int e_before;
            e_before = rx_err_cnt;
            push_router_flit(create_body_flit(8'hA4, 22'h3F_0001));
            @(posedge clk); #1;
            check("ANOM-04: rx_error pulsed and status_framing_err == ANOM_04_ORPHAN_BODY",
                  rx_error === 1'b1 && status_framing_err === ANOM_04_ORPHAN_BODY &&
                  rx_rsp_valid === 1'b0 && rx_data_valid === 1'b0);
            @(posedge clk); #1;
            check("ANOM-04: rx_err_cnt incremented once", rx_err_cnt == e_before + 1);
            wait_for_rx_idle();
            send_rx_packet(2'd1, 2'd0, 8'hE4, 2, 14'h0011, 22'h01_1000);
            wait_for_rx_idle();
            check("ANOM-04 recovery: status_framing_err cleared by subsequent valid packet",
                  status_framing_err === ANOM_NONE);
        end

        // 6b. ANOM-05: Orphan TAIL in RX_IDLE
        begin
            int e_before;
            e_before = rx_err_cnt;
            push_router_flit(create_tail_flit(8'hA5, 22'h3F_0002));
            @(posedge clk); #1;
            check("ANOM-05: rx_error pulsed and status_framing_err == ANOM_05_ORPHAN_TAIL",
                  rx_error === 1'b1 && status_framing_err === ANOM_05_ORPHAN_TAIL);
            @(posedge clk); #1;
            check("ANOM-05: rx_err_cnt incremented once", rx_err_cnt == e_before + 1);
            wait_for_rx_idle();
            send_rx_packet(2'd0, 2'd1, 8'hE5, 1, 14'h1234, 22'h0);
            wait_for_rx_idle();
            check("ANOM-05 recovery: status_framing_err cleared", status_framing_err === ANOM_NONE);
        end

        // 6c. ANOM-01: Early TAIL (L=5 declared, TAIL arrives at flit 3)
        begin
            int e_before;
            e_before = rx_err_cnt;
            push_exp_rsp(2'd1, 2'd2, 8'hA1, 5'd5, 14'h0042, 1'b0);
            push_exp_data(22'h00_1111, 1'b0);

            push_router_flit(create_head_flit(2'd1, 2'd1, 2'd1, 2'd2, 8'hA1, 4'd4, 10'h042));
            push_router_flit(create_body_flit(8'hA1, 22'h00_1111));
            push_router_flit(create_tail_flit(8'hA1, 22'h00_DEAD)); // Early TAIL!
            repeat (2) @(posedge clk); #1;
            check("ANOM-01: rx_error pulsed and status_framing_err == ANOM_01_EARLY_TAIL",
                  rx_err_cnt == e_before + 1 && status_framing_err === ANOM_01_EARLY_TAIL);
            wait_for_rx_idle();
            send_rx_packet(2'd2, 2'd1, 8'hE1, 3, 14'h0077, 22'h02_0000);
            wait_for_rx_idle();
        end

        // 6d. ANOM-03: Excess BODY (L=3 declared, BODY arrives at flit 3, followed by TAIL)
        begin
            int e_before;
            e_before = rx_err_cnt;
            push_exp_rsp(2'd0, 2'd2, 8'hA3, 5'd3, 14'h0055, 1'b0);
            push_exp_data(22'h00_2222, 1'b0);

            push_router_flit(create_head_flit(2'd1, 2'd1, 2'd0, 2'd2, 8'hA3, 4'd2, 10'h055));
            push_router_flit(create_body_flit(8'hA3, 22'h00_2222));
            push_router_flit(create_body_flit(8'hA3, 22'h00_BAD1)); // Excess BODY!
            push_router_flit(create_tail_flit(8'hA3, 22'h00_BAD2)); // Trailing TAIL drained
            repeat (2) @(posedge clk); #1;
            check("ANOM-03: rx_error pulsed and status_framing_err == ANOM_03_EXCESS_BODY",
                  rx_err_cnt == e_before + 1 && status_framing_err === ANOM_03_EXCESS_BODY);
            wait_for_rx_idle();
            send_rx_packet(2'd1, 2'd1, 8'hE3, 2, 14'h0088, 22'h03_0000);
            wait_for_rx_idle();
        end

        // 6e. ANOM-06: Unexpected HEAD during active packet (new valid SINGLE preserved!)
        begin
            int e_before;
            e_before = rx_err_cnt;
            push_exp_rsp(2'd2, 2'd0, 8'hA6, 5'd4, 14'h0010, 1'b0);
            push_exp_rsp(2'd0, 2'd0, 8'hE6, 5'd1, 14'h2BEE, 1'b1);

            push_router_flit(create_head_flit(2'd1, 2'd1, 2'd2, 2'd0, 8'hA6, 4'd3, 10'h010));
            // Unexpected SINGLE arrives instead of BODY!
            push_router_flit(create_single_flit(2'd1, 2'd1, 2'd0, 2'd0, 8'hE6, 14'h2BEE));
            repeat (3) @(posedge clk); #1;
            check("ANOM-06: rx_error pulsed and boundary packet preserved",
                  rx_err_cnt == e_before + 1 && exp_pkt_id_q.size() == 0);
            wait_for_rx_idle();
        end

        // 6f. ANOM-07: Packet ID Mismatch
        begin
            int e_before;
            e_before = rx_err_cnt;
            push_exp_rsp(2'd1, 2'd0, 8'hA7, 5'd3, 14'h0033, 1'b0);

            push_router_flit(create_head_flit(2'd1, 2'd1, 2'd1, 2'd0, 8'hA7, 4'd2, 10'h033));
            push_router_flit(create_body_flit(8'hFE, 22'h00_DEAD)); // Wrong PID!
            push_router_flit(create_tail_flit(8'hA7, 22'h00_BEEF)); // Drained
            repeat (2) @(posedge clk); #1;
            check("ANOM-07: rx_error pulsed and status_framing_err == ANOM_07_PKT_ID_MISMATCH",
                  rx_err_cnt == e_before + 1 && status_framing_err === ANOM_07_PKT_ID_MISMATCH);
            wait_for_rx_idle();
        end

        // 6g. ANOM-09: Unknown / Metavalue Flit Type (simulation-only 4-state check)
        begin
            int e_before;
            e_before = rx_err_cnt;
            push_router_flit({2'bxx, 30'h1234_5678});
            @(posedge clk); #1;
            check("ANOM-09: rx_error pulsed and status_framing_err == ANOM_09_UNKNOWN_FLIT_TYPE",
                  rx_error === 1'b1 && status_framing_err === ANOM_09_UNKNOWN_FLIT_TYPE);
            @(posedge clk); #1;
            check("ANOM-09: rx_err_cnt incremented once", rx_err_cnt == e_before + 1);
            wait_for_rx_idle();
            send_rx_packet(2'd0, 2'd0, 8'hE9, 1, 14'h1111, 22'h0);
            wait_for_rx_idle();
        end

        // ----------------------------------------------------------------------
        // 7. Reset Tests (during RX_IDLE, partial RX_STREAM_BODY, stalled endpoint)
        // ----------------------------------------------------------------------
        apply_reset();
        check("RST-01: clean idle after reset from RX_IDLE",
              ni_ready === 1'b1 && rx_rsp_valid === 1'b0 && rx_data_valid === 1'b0);

        // Reset mid-packet (RX_STREAM_BODY) while rx_data_ready=0 (stalled!)
        begin
            push_exp_rsp(2'd1, 2'd1, 8'hC1, 5'd5, 14'h0001, 1'b0);
            push_router_flit(create_head_flit(2'd1, 2'd1, 2'd1, 2'd1, 8'hC1, 4'd4, 10'h001));
            rx_data_ready = 1'b0;
            push_router_flit(create_body_flit(8'hC1, 22'h00_CAFE));
            #1;
            check("RST-02a: rx_data_valid=1 before mid-stall reset", rx_data_valid === 1'b1);
            apply_reset();
            check("RST-02b: zero stale valid/error after mid-stall reset",
                  ni_ready === 1'b1 && rx_rsp_valid === 1'b0 && rx_data_valid === 1'b0 &&
                  status_rx_busy === 1'b0 && status_framing_err === ANOM_NONE);
        end

        // ----------------------------------------------------------------------
        // 8. Concurrent TX + RX Operation (and RX Stall Independence)
        // ----------------------------------------------------------------------
        begin
            int tx_d_before;
            tx_d_before = tx_done_cnt;
            rx_rsp_ready  = 1'b1;
            rx_data_ready = 1'b0; // Stall RX endpoint!

            fork
                // RX stream (stalled on BODY)
                send_rx_packet(2'd2, 2'd2, 8'hD1, 4, 14'h0101, 22'h0A_0000);
                // Independent TX packet must complete without waiting on RX!
                begin
                    @(negedge clk);
                    tx_req_valid    = 1'b1;
                    tx_dest_x       = 2'd0;
                    tx_dest_y       = 2'd2;
                    tx_pkt_id       = 8'hD2;
                    tx_len          = 5'd3;
                    tx_head_payload = 14'h0202;
                    @(posedge clk); #1;
                    @(negedge clk);
                    tx_req_valid = 1'b0;
                    for (int t = 2; t <= 3; t++) begin
                        tx_data_valid = 1'b1;
                        tx_data       = 22'(t);
                        @(posedge clk); #1;
                    end
                    @(negedge clk);
                    tx_data_valid = 1'b0;
                    repeat (10) @(posedge clk);
                    check("CONC-01: TX completed while RX endpoint was stalled",
                          tx_done_cnt == tx_d_before + 1 && tx_inj_cnt >= 3);
                    @(negedge clk);
                    rx_data_ready = 1'b1;
                end
            join
            wait_for_rx_idle(200);
        end

        // ----------------------------------------------------------------------
        // 9. Deterministic-Seed Randomized Traffic (50 Packets)
        // ----------------------------------------------------------------------
        for (int p = 0; p < 50; p++) begin
            int rlen;
            logic [1:0] rsx, rsy;
            logic [7:0] rpid;
            logic [13:0] rhpld;
            logic [21:0] rseed;
            int rbub;

            rlen  = ($urandom(rng_seed) % 16) + 1;
            rsx   = 2'($urandom(rng_seed) % MESH_WIDTH);
            rsy   = 2'($urandom(rng_seed) % MESH_HEIGHT);
            rpid  = 8'(p + 1);
            rhpld = 14'($urandom(rng_seed));
            rseed = 22'($urandom(rng_seed));
            rbub  = ($urandom(rng_seed) % 3);

            fork
                send_rx_packet(rsx, rsy, rpid, rlen, rhpld, rseed, rbub);
                begin
                    for (int k = 0; k < (rlen * 4); k++) begin
                        @(negedge clk);
                        rx_rsp_ready  = (($urandom(rng_seed) % 100) < 70);
                        rx_data_ready = (($urandom(rng_seed) % 100) < 65);
                        @(posedge clk);
                    end
                    @(negedge clk);
                    rx_rsp_ready  = 1'b1;
                    rx_data_ready = 1'b1;
                end
            join
            wait_for_rx_idle(300);
        end

        $display("==================================================");
        $display(" tb_flexnoc_ni_rx Complete: Total=%0d, Pass=%0d, Fail=%0d",
                 test_count, pass_count, fail_count);
        $display("==================================================");

        if (fail_count == 0) begin
            $display("[ALL TESTS PASSED]");
            $finish(0);
        end else begin
            $display("[TEST SUITE FAILED] fail_count=%0d", fail_count);
            $finish(1);
        end
    end

endmodule : tb_flexnoc_ni_rx

`default_nettype wire
