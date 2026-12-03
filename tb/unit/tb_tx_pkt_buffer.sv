// ==============================================================================
// File: tb_tx_pkt_buffer.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: Self-checking unit testbench for rtl/ni/tx_pkt_buffer.sv.
//              Covers all 15 directed/randomized scenarios plus flush checks,
//              cycle-by-cycle occupancy/flag assertions, stall stability, and
//              reference-queue scoreboard verification.
// ==============================================================================

`timescale 1ns/1ps

module tb_tx_pkt_buffer;

    localparam int unsigned DATA_WIDTH  = 32;
    localparam int unsigned DEPTH       = 16;
    localparam int unsigned COUNT_WIDTH = $clog2(DEPTH + 1);

    logic                    clk;
    logic                    rst_n;
    logic                    flush;
    logic [DATA_WIDTH-1:0]   push_data;
    logic                    push_valid;
    wire                     push_ready;
    wire  [DATA_WIDTH-1:0]   pop_data;
    wire                     pop_valid;
    logic                    pop_ready;
    wire                     empty;
    wire                     full;
    wire  [COUNT_WIDTH-1:0]  count;

    // Scoreboard & Test Tracking
    logic [DATA_WIDTH-1:0] ref_q [$];
    int test_count = 0;
    int pass_count = 0;
    int fail_count = 0;
    int rng_seed   = 32'h5A17_C101;
    bit sb_active  = 1'b0;

    // Clock (100 MHz)
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Simulation Watchdog
    initial begin
        #500000;
        $display("[FATAL WATCHDOG] tb_tx_pkt_buffer timeout at %0t", $time);
        $finish(2);
    end

    // DUT
    tx_pkt_buffer #(
        .DATA_WIDTH(DATA_WIDTH),
        .DEPTH     (DEPTH)
    ) dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .flush     (flush),
        .push_data (push_data),
        .push_valid(push_valid),
        .push_ready(push_ready),
        .pop_data  (pop_data),
        .pop_valid (pop_valid),
        .pop_ready (pop_ready),
        .empty     (empty),
        .full      (full),
        .count     (count)
    );

    task automatic check(input string name, input bit cond);
        test_count++;
        if (cond) begin
            pass_count++;
        end else begin
            fail_count++;
            $display("[FAIL] %0t | %s (count=%0d ref=%0d empty=%b full=%b pop_v=%b push_r=%b pop_d=0x%08x)",
                     $time, name, count, ref_q.size(), empty, full, pop_valid, push_ready, pop_data);
        end
    endtask

    // Continuous cycle-by-cycle flag & reference-queue checker
    logic [DATA_WIDTH-1:0] prev_pop_data;
    bit                    prev_pop_stalled;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            prev_pop_stalled <= 1'b0;
            prev_pop_data    <= '0;
        end else if (sb_active) begin
            // Flag consistency checks every cycle
            check("Cycle check: empty == (ref_q.size() == 0)", empty === (ref_q.size() == 0));
            check("Cycle check: full == (ref_q.size() == DEPTH)", full === (ref_q.size() == DEPTH));
            check("Cycle check: count == ref_q.size()", count === COUNT_WIDTH'(ref_q.size()));
            check("Cycle check: push_ready == !full", push_ready === !full);
            check("Cycle check: pop_valid == !empty", pop_valid === !empty);

            if (ref_q.size() > 0) begin
                check("Cycle check: FWFT pop_data matches queue head", pop_data === ref_q[0]);
            end else begin
                check("Cycle check: empty pop_data is zero", pop_data === {DATA_WIDTH{1'b0}});
            end

            if (prev_pop_stalled) begin
                check("Cycle check: pop_data stable during stalled pop_valid", pop_data === prev_pop_data);
            end

            // Update reference queue on accepted handshakes (flush clears)
            if (flush) begin
                ref_q.delete();
                prev_pop_stalled <= 1'b0;
            end else begin
                bit do_push, do_pop;
                do_push = push_valid && push_ready;
                do_pop  = pop_valid  && pop_ready;

                prev_pop_stalled <= pop_valid && !pop_ready;
                prev_pop_data    <= pop_data;

                if (do_pop) begin
                    void'(ref_q.pop_front());
                end
                if (do_push) begin
                    ref_q.push_back(push_data);
                end
            end
        end else begin
            prev_pop_stalled <= 1'b0;
        end
    end

    task automatic apply_reset();
        sb_active  = 1'b0;
        rst_n      = 1'b0;
        flush      = 1'b0;
        push_valid = 1'b0;
        push_data  = '0;
        pop_ready  = 1'b0;
        ref_q.delete();
        repeat (2) @(posedge clk);
        #1;
        rst_n = 1'b1;
        sb_active = 1'b1;
    endtask

    task automatic step_cycle(
        input logic                  p_valid,
        input logic [DATA_WIDTH-1:0] p_data,
        input logic                  r_ready,
        input logic                  do_flush = 1'b0
    );
        @(negedge clk);
        push_valid = p_valid;
        push_data  = p_data;
        pop_ready  = r_ready;
        flush      = do_flush;
        @(posedge clk);
        #1;
    endtask

    initial begin
        $display("==================================================");
        $display(" Starting tb_tx_pkt_buffer Verification");
        $display("==================================================");

        // 1. Reset and initial empty state
        apply_reset();
        check("T01a: empty high after reset", empty === 1'b1);
        check("T01b: full low after reset", full === 1'b0);
        check("T01c: count == 0 after reset", count === 5'd0);
        check("T01d: pop_valid low after reset", pop_valid === 1'b0);
        check("T01e: push_ready high after reset", push_ready === 1'b1);
        check("T01f: pop_data zero after reset", pop_data === 32'h0);

        // 2. One write and one read
        step_cycle(1'b1, 32'hDEAD_BEEF, 1'b0);
        check("T02a: count == 1 after one write", count === 5'd1);
        check("T02b: FWFT pop_data == 0xDEADBEEF", pop_data === 32'hDEAD_BEEF);
        step_cycle(1'b0, 32'h0, 1'b1);
        check("T02c: count == 0 after one read", count === 5'd0);

        // 3. Empty read rejection
        step_cycle(1'b0, 32'h0, 1'b1);
        step_cycle(1'b0, 32'h0, 1'b1);
        check("T03: empty read rejected cleanly", count === 5'd0 && empty === 1'b1);

        // 4 & 5. Fill all 16 entries + Full write rejection
        for (int i = 0; i < DEPTH; i++) begin
            step_cycle(1'b1, 32'hA000_0000 + i, 1'b0);
        end
        check("T05: full high at 16 entries", full === 1'b1 && count === 5'd16 && push_ready === 1'b0);

        // Attempt write while full (must be rejected)
        step_cycle(1'b1, 32'hBAD0_BAD0, 1'b0);
        step_cycle(1'b1, 32'hBAD1_BAD1, 1'b0);
        check("T04: full write rejected without corruption", full === 1'b1 && count === 5'd16);

        // 6. Drain all 16 entries in order
        for (int i = 0; i < DEPTH; i++) begin
            check($sformatf("T06[%0d]: FWFT head matches", i), pop_data === (32'hA000_0000 + i));
            step_cycle(1'b0, 32'h0, 1'b1);
        end
        check("T06_end: empty after draining all 16", empty === 1'b1 && count === 5'd0);

        // 7 & 15. Pointer wraparound and data integrity across repeated wraparound
        for (int round = 0; round < 4; round++) begin
            for (int i = 0; i < 11; i++) begin
                step_cycle(1'b1, 32'h1000_0000 + (round << 8) + i, 1'b0);
            end
            for (int i = 0; i < 11; i++) begin
                check($sformatf("T07_r%0d[%0d]: wraparound read match", round, i),
                      pop_data === (32'h1000_0000 + (round << 8) + i));
                step_cycle(1'b0, 32'h0, 1'b1);
            end
        end
        check("T07_end: empty after repeated wraparound", empty === 1'b1);

        // 8 & 9. Simultaneous operations at partial occupancy & repeated simultaneous R/W
        for (int i = 0; i < 6; i++) begin
            step_cycle(1'b1, 32'h2000_0000 + i, 1'b0);
        end
        check("T09_pre: partial occupancy == 6", count === 5'd6);
        for (int i = 0; i < 25; i++) begin
            step_cycle(1'b1, 32'h2000_0100 + i, 1'b1);
            check($sformatf("T08[%0d]: simultaneous R/W preserves count=6", i), count === 5'd6);
        end
        while (!empty) begin
            step_cycle(1'b0, 32'h0, 1'b1);
        end

        // 10. Full-buffer simultaneous read/write attempt
        for (int i = 0; i < DEPTH; i++) begin
            step_cycle(1'b1, 32'h3000_0000 + i, 1'b0);
        end
        // At count=16, push_ready=0, so only pop fires -> count becomes 15
        step_cycle(1'b1, 32'h3000_00FF, 1'b1);
        check("T10a: full buffer pop-only drops count 16->15", count === 5'd15 && !full);
        // At count=15, push_ready=1 & pop_valid=1 -> simultaneous fires, count stays 15
        step_cycle(1'b1, 32'h3000_01FF, 1'b1);
        check("T10b: count=15 simultaneous R/W preserves 15", count === 5'd15);
        while (!empty) begin
            step_cycle(1'b0, 32'h0, 1'b1);
        end

        // 11. Empty-buffer simultaneous read/write attempt
        // At count=0, pop_valid=0, so only push fires -> count becomes 1
        step_cycle(1'b1, 32'h4000_0001, 1'b1);
        check("T11: empty buffer push-only raises count 0->1", count === 5'd1 && pop_data === 32'h4000_0001);
        step_cycle(1'b0, 32'h0, 1'b1);

        // 12. Reset while partially occupied
        for (int i = 0; i < 5; i++) begin
            step_cycle(1'b1, 32'h5000_0000 + i, 1'b0);
        end
        apply_reset();
        check("T12: reset while partial clears count & pop_data", count === 5'd0 && empty && pop_data === 32'h0);

        // 13. Reset while full
        for (int i = 0; i < DEPTH; i++) begin
            step_cycle(1'b1, 32'h6000_0000 + i, 1'b0);
        end
        apply_reset();
        check("T13: reset while full clears count, full, & pop_data", count === 5'd0 && empty && !full && pop_data === 32'h0);

        // Synchronous flush check (TX_ABORT behavior)
        for (int i = 0; i < 7; i++) begin
            step_cycle(1'b1, 32'h7000_0000 + i, 1'b0);
        end
        step_cycle(1'b0, 32'h0, 1'b0, 1'b1);
        check("T_FLUSH: synchronous flush clears buffer in 1 cycle", count === 5'd0 && empty && pop_data === 32'h0);

        // 14. Long randomized write/read traffic with reference queue (2000 cycles)
        for (int cyc = 0; cyc < 2000; cyc++) begin
            logic                  rand_pv, rand_pr;
            logic [DATA_WIDTH-1:0] rand_d;
            rand_pv = (($urandom(rng_seed) % 100) < 55);
            rand_pr = (($urandom(rng_seed) % 100) < 50);
            rand_d  = $urandom(rng_seed);
            step_cycle(rand_pv, rand_d, rand_pr);
        end
        // Drain remainder
        while (!empty) begin
            step_cycle(1'b0, 32'h0, 1'b1);
        end
        check("T14: randomized traffic drained with zero scoreboard errors", ref_q.size() == 0);

        $display("==================================================");
        $display(" tb_tx_pkt_buffer Complete: Total=%0d, Pass=%0d, Fail=%0d",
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
