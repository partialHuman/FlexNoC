// ==============================================================================
// File: tb_flexnoc_ni_tx.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: Comprehensive self-checking unit testbench for flexnoc_ni TX path
//              (C3 Scope). Verifies TX_IDLE, TX_COLLECT, TX_ABORT, TX_INJECT,
//              F-R3-01 timeout-boundary priority, C1 tx_pkt_buffer & C2
//              tx_skid_buffer integration, backpressure stability, and
//              randomized end-to-end flit integrity via independent scoreboard.
// ==============================================================================

`timescale 1ns/1ps

module tb_flexnoc_ni_tx;

    import flexnoc_pkg::*;

    localparam int unsigned DATA_WIDTH          = 32;
    localparam int unsigned X_WIDTH             = 2;
    localparam int unsigned Y_WIDTH             = 2;
    localparam int unsigned MESH_WIDTH          = 3;
    localparam int unsigned MESH_HEIGHT         = 3;
    localparam int unsigned NI_NODE_X           = 1;
    localparam int unsigned NI_NODE_Y           = 2;
    localparam int unsigned TB_ENDPOINT_TIMEOUT = 10;

    logic                              clk;
    logic                              rst_n;

    // TX Endpoint Interface
    logic                              tx_req_valid;
    wire                               tx_req_ready;
    logic [X_WIDTH-1:0]                tx_dest_x;
    logic [Y_WIDTH-1:0]                tx_dest_y;
    logic [DEFAULT_PKT_ID_WIDTH-1:0]   tx_pkt_id;
    logic [DECODED_LEN_WIDTH-1:0]      tx_len;
    logic [SINGLE_PAYLOAD_WIDTH-1:0]   tx_head_payload;
    logic                              tx_data_valid;
    wire                               tx_data_ready;
    logic [STREAM_PAYLOAD_WIDTH-1:0]   tx_data;
    wire                               tx_done;
    wire                               tx_error;

    // RX Shell (tied off at TB)
    /* verilator lint_off UNUSEDSIGNAL */
    wire                               rx_rsp_valid;
    wire  [X_WIDTH-1:0]                rx_src_x;
    wire  [Y_WIDTH-1:0]                rx_src_y;
    wire  [DEFAULT_PKT_ID_WIDTH-1:0]   rx_pkt_id;
    wire  [DECODED_LEN_WIDTH-1:0]      rx_len;
    wire  [SINGLE_PAYLOAD_WIDTH-1:0]   rx_head_payload;
    wire                               rx_data_valid;
    wire  [STREAM_PAYLOAD_WIDTH-1:0]   rx_data;
    wire                               rx_last;
    wire                               rx_error;

    // Router Local Port
    wire  [DATA_WIDTH-1:0]             in_local_data;
    wire                               in_local_valid;
    logic                              in_local_ready;
    wire                               out_local_ready;

    // Status
    logic                              system_init_done;
    wire                               ni_ready;
    wire  [3:0]                        status_framing_err;
    wire                               status_tx_busy;
    wire                               status_rx_busy;
    /* verilator lint_on UNUSEDSIGNAL */

    // Scoreboard & Test Tracking
    logic [DATA_WIDTH-1:0] exp_flit_q [$];
    int test_count    = 0;
    int pass_count    = 0;
    int fail_count    = 0;
    int tx_done_cnt;
    int tx_err_cnt;
    int flits_rx_cnt;
    int rng_seed      = 32'hC3_70_2026;
    bit sb_active     = 1'b0;

    // Clock (100 MHz)
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Watchdog
    initial begin
        #1000000;
        $display("[FATAL WATCHDOG] tb_flexnoc_ni_tx timeout at %0t", $time);
        $finish(2);
    end

    // DUT
    flexnoc_ni #(
        .DATA_WIDTH           (DATA_WIDTH),
        .X_WIDTH              (X_WIDTH),
        .Y_WIDTH              (Y_WIDTH),
        .MESH_WIDTH           (MESH_WIDTH),
        .MESH_HEIGHT          (MESH_HEIGHT),
        .NI_NODE_X            (NI_NODE_X),
        .NI_NODE_Y            (NI_NODE_Y),
        .ENDPOINT_HANG_TIMEOUT(TB_ENDPOINT_TIMEOUT)
    ) dut (
        .clk               (clk),
        .rst_n             (rst_n),
        .tx_req_valid      (tx_req_valid),
        .tx_req_ready      (tx_req_ready),
        .tx_dest_x         (tx_dest_x),
        .tx_dest_y         (tx_dest_y),
        .tx_pkt_id         (tx_pkt_id),
        .tx_len            (tx_len),
        .tx_head_payload   (tx_head_payload),
        .tx_data_valid     (tx_data_valid),
        .tx_data_ready     (tx_data_ready),
        .tx_data           (tx_data),
        .tx_done           (tx_done),
        .tx_error          (tx_error),
        .rx_rsp_valid      (rx_rsp_valid),
        .rx_rsp_ready      (1'b0),
        .rx_src_x          (rx_src_x),
        .rx_src_y          (rx_src_y),
        .rx_pkt_id         (rx_pkt_id),
        .rx_len            (rx_len),
        .rx_head_payload   (rx_head_payload),
        .rx_data_valid     (rx_data_valid),
        .rx_data_ready     (1'b0),
        .rx_data           (rx_data),
        .rx_last           (rx_last),
        .rx_error          (rx_error),
        .in_local_data     (in_local_data),
        .in_local_valid    (in_local_valid),
        .in_local_ready    (in_local_ready),
        .out_local_data    (32'h0),
        .out_local_valid   (1'b0),
        .out_local_ready   (out_local_ready),
        .system_init_done  (system_init_done),
        .ni_ready          (ni_ready),
        .status_framing_err(status_framing_err),
        .status_tx_busy    (status_tx_busy),
        .status_rx_busy    (status_rx_busy)
    );

    task automatic check(input string name, input bit cond);
        test_count++;
        if (cond) begin
            pass_count++;
        end else begin
            fail_count++;
            $display("[FAIL] %0t | %s (in_v=%b in_d=0x%08x tx_done=%b tx_err=%b exp_q=%0d)",
                     $time, name, in_local_valid, in_local_data, tx_done, tx_error, exp_flit_q.size());
        end
    endtask

    // --------------------------------------------------------------------------
    // Independent Router-Port Monitor & Protocol Assertions
    // --------------------------------------------------------------------------
    logic [DATA_WIDTH-1:0] prev_in_data;
    bit                    prev_in_stalled;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            prev_in_stalled <= 1'b0;
            prev_in_data    <= '0;
            tx_done_cnt     <= 0;
            tx_err_cnt      <= 0;
            flits_rx_cnt    <= 0;
        end else if (sb_active) begin
            // Assertion: tx_done and tx_error are mutually exclusive
            check("Assert: !(tx_done && tx_error)", !(tx_done && tx_error));

            // Assertion: in_local_valid/data stability under backpressure
            if (prev_in_stalled) begin
                check("Assert: in_local_valid held stable under !in_local_ready", in_local_valid === 1'b1);
                check("Assert: in_local_data held stable under !in_local_ready", in_local_data === prev_in_data);
            end

            prev_in_stalled <= in_local_valid && !in_local_ready;
            prev_in_data    <= in_local_data;

            if (tx_done)  tx_done_cnt <= tx_done_cnt + 1;
            if (tx_error) tx_err_cnt  <= tx_err_cnt + 1;

            if (in_local_valid && in_local_ready) begin
                flits_rx_cnt <= flits_rx_cnt + 1;
                if (exp_flit_q.size() == 0) begin
                    check("Scoreboard: unexpected flit injected into router!", 1'b0);
                end else begin
                    logic [DATA_WIDTH-1:0] exp_f;
                    exp_f = exp_flit_q.pop_front();
                    check("Scoreboard: injected flit matches expected", in_local_data === exp_f);
                end
            end
        end else begin
            prev_in_stalled <= 1'b0;
        end
    end

    task automatic clear_inputs();
        tx_req_valid    = 1'b0;
        tx_dest_x       = '0;
        tx_dest_y       = '0;
        tx_pkt_id       = '0;
        tx_len          = '0;
        tx_head_payload = '0;
        tx_data_valid   = 1'b0;
        tx_data         = '0;
        in_local_ready  = 1'b1;
    endtask

    task automatic apply_reset();
        sb_active        = 1'b0;
        rst_n            = 1'b0;
        system_init_done = 1'b1;
        clear_inputs();
        exp_flit_q.delete();
        repeat (2) @(posedge clk);
        #1;
        rst_n     = 1'b1;
        sb_active = 1'b1;
        @(posedge clk); #1;
    endtask

    // Helper: push expected packet into golden scoreboard queue and drive TX
    task automatic send_and_expect_packet(
        input logic [X_WIDTH-1:0]               dx,
        input logic [Y_WIDTH-1:0]               dy,
        input logic [DEFAULT_PKT_ID_WIDTH-1:0]  pid,
        input int                               len,
        input logic [SINGLE_PAYLOAD_WIDTH-1:0]  head_pld,
        input int                               bubble_cycles = 0
    );
        // Push golden expected flits
        if (len == 1) begin
            exp_flit_q.push_back(create_single_flit(dx, dy, X_WIDTH'(NI_NODE_X), Y_WIDTH'(NI_NODE_Y), pid, head_pld));
        end else begin
            exp_flit_q.push_back(create_head_flit(dx, dy, X_WIDTH'(NI_NODE_X), Y_WIDTH'(NI_NODE_Y),
                                                  pid, encode_pkt_len(5'(len)), head_pld[HEAD_PAYLOAD_WIDTH-1:0]));
            for (int f = 2; f < len; f++) begin
                exp_flit_q.push_back(create_body_flit(pid, 22'(32'h10_0000 + (32'(pid) << 8) + f)));
            end
            exp_flit_q.push_back(create_tail_flit(pid, 22'(32'h20_0000 + (32'(pid) << 8) + len)));
        end

        // Wait for tx_req_ready
        while (!tx_req_ready) @(posedge clk);
        @(negedge clk);
        tx_req_valid    = 1'b1;
        tx_dest_x       = dx;
        tx_dest_y       = dy;
        tx_pkt_id       = pid;
        tx_len          = 5'(len);
        tx_head_payload = head_pld;
        @(posedge clk); #1;
        @(negedge clk);
        tx_req_valid    = 1'b0;

        // Supply BODY/TAIL flits if len > 1
        for (int f = 2; f <= len; f++) begin
            if (bubble_cycles > 0) begin
                repeat (bubble_cycles) @(posedge clk);
            end
            @(negedge clk);
            tx_data_valid = 1'b1;
            if (f == len) begin
                tx_data = 22'(32'h20_0000 + (32'(pid) << 8) + len);
            end else begin
                tx_data = 22'(32'h10_0000 + (32'(pid) << 8) + f);
            end
            // Wait until accepted
            do begin
                @(posedge clk);
            end while (!tx_data_ready);
            #1;
            @(negedge clk);
            tx_data_valid = 1'b0;
        end
    endtask

    task automatic wait_for_tx_idle(input int max_cycles = 200);
        int c = 0;
        while ((!ni_ready || exp_flit_q.size() > 0) && c < max_cycles) begin
            @(posedge clk);
            c++;
        end
        #1;
        check("Wait: NI returned to idle and drained all expected flits", ni_ready === 1'b1 && exp_flit_q.size() == 0);
    endtask

    initial begin
        $display("==================================================");
        $display(" Starting tb_flexnoc_ni_tx Verification");
        $display("==================================================");

        // 1. Reset and idle
        apply_reset();
        check("T01a: ni_ready high after reset", ni_ready === 1'b1);
        check("T01b: tx_req_ready high when system_init_done=1", tx_req_ready === 1'b1);
        check("T01c: in_local_valid low at idle", in_local_valid === 1'b0);
        check("T01d: rx outputs idle and out_local_ready high after reset",
              rx_rsp_valid === 1'b0 && rx_data_valid === 1'b0 &&
              out_local_ready === 1'b1 && rx_error === 1'b0);

        // Verify system_init_done=0 gates tx_req_ready
        system_init_done = 1'b0; #1;
        check("T01e: tx_req_ready gated low when system_init_done=0", tx_req_ready === 1'b0);
        system_init_done = 1'b1; #1;

        // 2. SINGLE packet (L=1) with full 14-bit payload
        begin
            int d_before;
            d_before = tx_done_cnt;
            send_and_expect_packet(2'd2, 2'd1, 8'h11, 1, 14'h2AAA);
            wait_for_tx_idle();
            check("T02: SINGLE packet pulsed tx_done once", tx_done_cnt == d_before + 1);
        end

        // 3. Minimum two-flit packet (L=2)
        send_and_expect_packet(2'd2, 2'd2, 8'h22, 2, 14'h03FF);
        wait_for_tx_idle();

        // 4 & 5. All legal packet lengths 1..16 (including L=16 maximum)
        for (int len = 1; len <= 16; len++) begin
            send_and_expect_packet(2'd0, 2'd2, 8'(8'h30 + len), len, 14'(14'h1555 + len));
            wait_for_tx_idle();
        end

        // 6 & 7. Invalid lengths (0, 17) & Invalid destinations (dx>=3, dy>=3)
        begin
            int e_before;
            int f_before;
            e_before = tx_err_cnt;
            f_before = flits_rx_cnt;
            @(negedge clk);
            tx_req_valid = 1'b1;
            tx_dest_x    = 2'd0;
            tx_dest_y    = 2'd0;
            tx_len       = 5'd0;
            @(posedge clk); #1;
            check("T06a: L=0 rejected with tx_error=1", tx_error === 1'b1);
            tx_len       = 5'd17;
            @(posedge clk); #1;
            check("T06b: L=17 rejected with tx_error=1", tx_error === 1'b1);
            tx_len       = 5'd2;
            tx_dest_x    = 2'd3; // >= MESH_WIDTH (3)
            @(posedge clk); #1;
            check("T07a: OOB dest_x rejected with tx_error=1", tx_error === 1'b1);
            tx_dest_x    = 2'd0;
            tx_dest_y    = 2'd3; // >= MESH_HEIGHT (3)
            @(posedge clk); #1;
            check("T07b: OOB dest_y rejected with tx_error=1", tx_error === 1'b1);
            @(negedge clk);
            tx_req_valid = 1'b0;
            repeat (3) @(posedge clk);
            check("T06c: zero flits injected on invalid requests", flits_rx_cnt == f_before && tx_err_cnt == e_before + 4);
        end

        // 8. Check tx_data_ready=0 outside TX_COLLECT & tx_req_ready=0 during TX_INJECT
        check("T08a: tx_data_ready low in TX_IDLE", tx_data_ready === 1'b0);

        // 9. Packet collection timeouts (stall before BODY1, stall mid-BODY, stall before TAIL)
        for (int stall_at = 2; stall_at <= 4; stall_at++) begin
            int e_before;
            int f_before;
            e_before = tx_err_cnt;
            f_before = flits_rx_cnt;
            @(negedge clk);
            tx_req_valid    = 1'b1;
            tx_dest_x       = 2'd2;
            tx_dest_y       = 2'd2;
            tx_pkt_id       = 8'(8'h90 + stall_at);
            tx_len          = 5'd4;
            tx_head_payload = 14'h0123;
            @(posedge clk); #1;
            @(negedge clk);
            tx_req_valid    = 1'b0;

            for (int f = 2; f < stall_at; f++) begin
                tx_data_valid = 1'b1;
                tx_data       = 22'(f);
                @(posedge clk); #1;
                @(negedge clk);
                tx_data_valid = 1'b0;
            end

            // Stall for TB_ENDPOINT_TIMEOUT + 1 cycles -> triggers TX_ABORT & asserts tx_error
            repeat (TB_ENDPOINT_TIMEOUT + 1) begin
                @(posedge clk); #1;
                check("T09_no_leak: zero flits injected during TX_COLLECT stall", in_local_valid === 1'b0);
            end
            check($sformatf("T09_stall%0d: tx_error pulsed on TX_ABORT", stall_at), tx_error === 1'b1);
            @(posedge clk); #1;
            check($sformatf("T09_stall%0d: NI recovered cleanly with 0 flits injected", stall_at),
                  tx_err_cnt == e_before + 1 && ni_ready === 1'b1 && flits_rx_cnt == f_before);
        end

        // 22 & 23. Valid packet immediately after abort has zero stale flits
        send_and_expect_packet(2'd1, 2'd0, 8'hA5, 3, 14'h0055);
        wait_for_tx_idle();

        // 10. F-R3-01: Timeout-boundary FINAL handshake (tx_data_fire on exact cycle watchdog_cnt == TB_ENDPOINT_TIMEOUT)
        begin
            int e_before;
            int d_before;
            e_before = tx_err_cnt;
            d_before = tx_done_cnt;
            exp_flit_q.push_back(create_head_flit(2'd2, 2'd2, X_WIDTH'(NI_NODE_X), Y_WIDTH'(NI_NODE_Y), 8'hB1, 4'd1, 10'h111));
            exp_flit_q.push_back(create_tail_flit(8'hB1, 22'h22_2222));

            @(negedge clk);
            tx_req_valid    = 1'b1;
            tx_dest_x       = 2'd2;
            tx_dest_y       = 2'd2;
            tx_pkt_id       = 8'hB1;
            tx_len          = 5'd2;
            tx_head_payload = 14'h0111;
            @(posedge clk); #1;
            @(negedge clk);
            tx_req_valid    = 1'b0;

            // Wait TB_ENDPOINT_TIMEOUT cycles (watchdog_cnt reaches TB_ENDPOINT_TIMEOUT)
            repeat (TB_ENDPOINT_TIMEOUT) @(posedge clk);
            // Present final FLIT_TAIL on exact boundary posedge!
            @(negedge clk);
            tx_data_valid = 1'b1;
            tx_data       = 22'h22_2222;
            @(posedge clk); #1;
            @(negedge clk);
            tx_data_valid = 1'b0;

            wait_for_tx_idle();
            check("T10 (F-R3-01): final handshake on exact boundary beat watchdog",
                  tx_err_cnt == e_before && tx_done_cnt == d_before + 1);
        end

        // 11. F-R3-01: Timeout-boundary NON-FINAL handshake resets watchdog and completes packet
        begin
            int e_before;
            int d_before;
            e_before = tx_err_cnt;
            d_before = tx_done_cnt;
            exp_flit_q.push_back(create_head_flit(2'd2, 2'd1, X_WIDTH'(NI_NODE_X), Y_WIDTH'(NI_NODE_Y), 8'hB2, 4'd2, 10'h0AA));
            exp_flit_q.push_back(create_body_flit(8'hB2, 22'h11_1111));
            exp_flit_q.push_back(create_tail_flit(8'hB2, 22'h33_3333));

            @(negedge clk);
            tx_req_valid    = 1'b1;
            tx_dest_x       = 2'd2;
            tx_dest_y       = 2'd1;
            tx_pkt_id       = 8'hB2;
            tx_len          = 5'd3;
            tx_head_payload = 14'h00AA;
            @(posedge clk); #1;
            @(negedge clk);
            tx_req_valid    = 1'b0;

            repeat (TB_ENDPOINT_TIMEOUT) @(posedge clk);
            @(negedge clk);
            tx_data_valid = 1'b1;
            tx_data       = 22'h11_1111;
            @(posedge clk); #1;
            @(negedge clk);
            tx_data_valid = 1'b0;

            // Now wait 3 more cycles and send TAIL
            repeat (3) @(posedge clk);
            @(negedge clk);
            tx_data_valid = 1'b1;
            tx_data       = 22'h33_3333;
            @(posedge clk); #1;
            @(negedge clk);
            tx_data_valid = 1'b0;

            wait_for_tx_idle();
            check("T11 (F-R3-01): non-final handshake on boundary reset watchdog",
                  tx_err_cnt == e_before && tx_done_cnt == d_before + 1);
        end

        // 13, 14, 15. Reset during TX_COLLECT, TX_ABORT, and TX_INJECT
        // 13: Reset during TX_COLLECT
        @(negedge clk);
        tx_req_valid = 1'b1; tx_len = 5'd4; tx_dest_x = 2'd1; tx_dest_y = 2'd1; tx_pkt_id = 8'hC1;
        @(posedge clk); #1;
        apply_reset();
        check("T13: reset during TX_COLLECT leaves clean idle", ni_ready === 1'b1 && in_local_valid === 1'b0);

        // 14: Reset during TX_ABORT
        @(negedge clk);
        tx_req_valid = 1'b1; tx_len = 5'd4; tx_dest_x = 2'd1; tx_dest_y = 2'd1; tx_pkt_id = 8'hC2;
        @(posedge clk); #1;
        @(negedge clk); tx_req_valid = 1'b0;
        repeat (TB_ENDPOINT_TIMEOUT + 1) @(posedge clk); // Now in TX_ABORT
        apply_reset();
        check("T14: reset during TX_ABORT leaves clean idle", ni_ready === 1'b1 && in_local_valid === 1'b0);

        // 15, 17, 18, 19, 20, 21: Long downstream backpressure + real TAIL held + overwrite protection
        begin
            int d_before;
            d_before = tx_done_cnt;
            in_local_ready = 1'b0; // Block router ingress!
            send_and_expect_packet(2'd2, 2'd2, 8'hD1, 4, 14'h0222);
            // Allow packet to enter TX_INJECT and fill 2-entry skid buffer
            repeat (25) begin
                @(posedge clk); #1;
                check("T18_overwrite: tx_req_ready stays 0 during stalled TX_INJECT", tx_req_ready === 1'b0);
            end
            check("T19_pre: tx_done has not fired while backpressured", tx_done_cnt == d_before);

            // Release backpressure for 3 flits, stall specifically on real TAIL!
            in_local_ready = 1'b1;
            repeat (3) @(posedge clk);
            @(negedge clk);
            in_local_ready = 1'b0; // Stall real TAIL!
            repeat (5) @(posedge clk); #1;
            check("T19_tail: in_local_valid=1 & real TAIL held under backpressure",
                  in_local_valid === 1'b1 && get_flit_type(in_local_data) == FLIT_TAIL && tx_done_cnt == d_before);

            in_local_ready = 1'b1;
            wait_for_tx_idle();
            check("T19_done: tx_done pulsed once upon real TAIL handshake", tx_done_cnt == d_before + 1);
        end

        // 24. Deterministic randomized traffic (40 packets with random lengths, bubbles, and backpressure)
        for (int p = 0; p < 40; p++) begin
            int rlen;
            logic [1:0] rdx, rdy;
            logic [7:0] rpid;
            logic [13:0] rpld;
            int rbub;

            rlen = ($urandom(rng_seed) % 16) + 1;
            rdx  = 2'($urandom(rng_seed) % MESH_WIDTH);
            rdy  = 2'($urandom(rng_seed) % MESH_HEIGHT);
            rpid = 8'(p + 1);
            rpld = 14'($urandom(rng_seed));
            rbub = ($urandom(rng_seed) % 3); // 0..2 cycle bubbles (< timeout)

            // Fork random downstream backpressure during injection
            fork
                send_and_expect_packet(rdx, rdy, rpid, rlen, rpld, rbub);
                begin
                    for (int k = 0; k < (rlen * 3); k++) begin
                        @(negedge clk);
                        in_local_ready = (($urandom(rng_seed) % 100) < 65);
                        @(posedge clk);
                    end
                    @(negedge clk);
                    in_local_ready = 1'b1;
                end
            join
            wait_for_tx_idle(300);
        end

        $display("==================================================");
        $display(" tb_flexnoc_ni_tx Complete: Total=%0d, Pass=%0d, Fail=%0d",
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

endmodule
