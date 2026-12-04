// ==============================================================================
// File: tb_tx_skid_buffer.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: Self-checking unit testbench for rtl/ni/tx_skid_buffer.sv.
//              Covers all 16 directed and randomized scenarios, cycle-by-cycle
//              occupancy/flag assertions, stall stability, no-fallthrough check,
//              and independent reference-queue scoreboard verification.
// ==============================================================================

`timescale 1ns/1ps

module tb_tx_skid_buffer;

    localparam int unsigned DATA_WIDTH = 32;

    logic                  clk;
    logic                  rst_n;
    logic [DATA_WIDTH-1:0] in_data;
    logic                  in_valid;
    wire                   in_ready;
    wire  [DATA_WIDTH-1:0] out_data;
    wire                   out_valid;
    logic                  out_ready;
    wire                   empty;
    wire                   full;
    wire  [1:0]            count;

    // Scoreboard & Test Tracking
    logic [DATA_WIDTH-1:0] ref_q [$];
    int test_count = 0;
    int pass_count = 0;
    int fail_count = 0;
    int rng_seed   = 32'hC2_5EED_01;
    bit sb_active  = 1'b0;

    // Clock (100 MHz)
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Watchdog
    initial begin
        #500000;
        $display("[FATAL WATCHDOG] tb_tx_skid_buffer timeout at %0t", $time);
        $finish(2);
    end

    // DUT
    tx_skid_buffer #(
        .DATA_WIDTH(DATA_WIDTH)
    ) dut (
        .clk      (clk),
        .rst_n    (rst_n),
        .in_data  (in_data),
        .in_valid (in_valid),
        .in_ready (in_ready),
        .out_data (out_data),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .empty    (empty),
        .full     (full),
        .count    (count)
    );

    task automatic check(input string name, input bit cond);
        test_count++;
        if (cond) begin
            pass_count++;
        end else begin
            fail_count++;
            $display("[FAIL] %0t | %s (count=%0d ref=%0d empty=%b full=%b out_v=%b in_r=%b out_d=0x%08x)",
                     $time, name, count, ref_q.size(), empty, full, out_valid, in_ready, out_data);
        end
    endtask

    // Continuous cycle-by-cycle scoreboard and stability checker
    logic [DATA_WIDTH-1:0] prev_out_data;
    bit                    prev_stalled;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            prev_stalled  <= 1'b0;
            prev_out_data <= '0;
        end else if (sb_active) begin
            check("Cycle check: empty == (ref_q.size() == 0)", empty === (ref_q.size() == 0));
            check("Cycle check: full == (ref_q.size() == 2)", full === (ref_q.size() == 2));
            check("Cycle check: count == ref_q.size()", count === 2'(ref_q.size()));
            check("Cycle check: in_ready == !full", in_ready === !full);
            check("Cycle check: out_valid == !empty", out_valid === !empty);

            if (ref_q.size() > 0) begin
                check("Cycle check: out_data matches queue head", out_data === ref_q[0]);
            end else begin
                check("Cycle check: empty out_data is zero", out_data === {DATA_WIDTH{1'b0}});
            end

            if (prev_stalled) begin
                check("Cycle check: out_data stable during backpressure", out_data === prev_out_data);
            end

            begin
                bit do_push, do_pop;
                do_push = in_valid  && in_ready;
                do_pop  = out_valid && out_ready;

                prev_stalled  <= out_valid && !out_ready;
                prev_out_data <= out_data;

                if (do_pop) begin
                    void'(ref_q.pop_front());
                end
                if (do_push) begin
                    ref_q.push_back(in_data);
                end
            end
        end else begin
            prev_stalled <= 1'b0;
        end
    end

    task automatic apply_reset();
        sb_active = 1'b0;
        rst_n     = 1'b0;
        in_valid  = 1'b0;
        in_data   = '0;
        out_ready = 1'b0;
        ref_q.delete();
        repeat (2) @(posedge clk);
        #1;
        rst_n     = 1'b1;
        sb_active = 1'b1;
    endtask

    task automatic step_cycle(
        input logic                  iv,
        input logic [DATA_WIDTH-1:0] id,
        input logic                  or_r
    );
        @(negedge clk);
        in_valid  = iv;
        in_data   = id;
        out_ready = or_r;
        @(posedge clk);
        #1;
    endtask

    initial begin
        $display("==================================================");
        $display(" Starting tb_tx_skid_buffer Verification");
        $display("==================================================");

        // 1. Reset and initial empty state + no-fallthrough check
        apply_reset();
        check("T01a: empty high after reset", empty === 1'b1);
        check("T01b: full low after reset", full === 1'b0);
        check("T01c: count == 0 after reset", count === 2'd0);
        check("T01d: out_valid low after reset", out_valid === 1'b0);
        check("T01e: in_ready high after reset", in_ready === 1'b1);
        check("T01f: out_data zero after reset", out_data === 32'h0);

        // No accidental combinational fall-through when driving in_valid=1 before posedge
        @(negedge clk);
        in_valid = 1'b1;
        in_data  = 32'hCAFE_BABE;
        #1;
        check("T01g: no combinational fall-through to out_valid/out_data", out_valid === 1'b0 && out_data === 32'h0);

        // 2 & 3. Single push and single pop
        @(posedge clk); #1;
        check("T02: count == 1 and out_data == 0xCAFEBABE after push", count === 2'd1 && out_data === 32'hCAFE_BABE);
        step_cycle(1'b0, 32'h0, 1'b1);
        check("T03: count == 0 after single pop", count === 2'd0 && empty === 1'b1);

        // 4. Empty pop rejection
        step_cycle(1'b0, 32'h0, 1'b1);
        check("T04: empty pop rejected cleanly", count === 2'd0 && empty === 1'b1);

        // 5. Fill both entries
        step_cycle(1'b1, 32'h1111_0001, 1'b0);
        step_cycle(1'b1, 32'h1111_0002, 1'b0);
        check("T05: full == 1 and count == 2 after 2 pushes", full === 1'b1 && count === 2'd2 && in_ready === 1'b0);

        // 6. Full push rejection
        step_cycle(1'b1, 32'hBAD0_0001, 1'b0);
        check("T06: full push rejected without corruption", full === 1'b1 && count === 2'd2 && out_data === 32'h1111_0001);

        // 7. Drain both entries in order
        step_cycle(1'b0, 32'h0, 1'b1);
        check("T07a: first pop leaves second entry", count === 2'd1 && out_data === 32'h1111_0002);
        step_cycle(1'b0, 32'h0, 1'b1);
        check("T07b: second pop leaves empty", count === 2'd0 && empty === 1'b1);

        // 8 & 15. Simultaneous push/pop at occupancy 1 + sustained 1 flit/cycle throughput
        step_cycle(1'b1, 32'h2000_0000, 1'b0); // Initial fill to count=1
        for (int i = 1; i <= 20; i++) begin
            step_cycle(1'b1, 32'h2000_0000 + i, 1'b1);
            check($sformatf("T08_T15[%0d]: sustained 1 flit/cyc at count=1", i),
                  count === 2'd1 && out_data === (32'h2000_0000 + i));
        end
        step_cycle(1'b0, 32'h0, 1'b1); // Drain final

        // 9. Simultaneous push/pop attempt at occupancy 2 (full)
        step_cycle(1'b1, 32'h3000_0001, 1'b0);
        step_cycle(1'b1, 32'h3000_0002, 1'b0);
        // Under registered-ready (in_ready=0 when full), pop fires and push is rejected -> 2 -> 1
        step_cycle(1'b1, 32'h3000_0003, 1'b1);
        check("T09: full occupancy simultaneous attempt pops 2->1 without loss", count === 2'd1 && out_data === 32'h3000_0002);
        step_cycle(1'b0, 32'h0, 1'b1);

        // 10. Repeated pointer wraparound
        for (int r = 0; r < 10; r++) begin
            step_cycle(1'b1, 32'h4000_0000 + r, 1'b0);
            check($sformatf("T10[%0d]: wraparound push/pop match", r), out_data === (32'h4000_0000 + r));
            step_cycle(1'b0, 32'h0, 1'b1);
        end

        // 11. Output stalled while one entry is valid
        step_cycle(1'b1, 32'h5000_0001, 1'b0);
        for (int s = 0; s < 5; s++) begin
            step_cycle(1'b0, 32'h0, 1'b0);
            check($sformatf("T11[%0d]: out_data stable while stalled at count=1", s),
                  out_valid === 1'b1 && out_data === 32'h5000_0001);
        end
        step_cycle(1'b0, 32'h0, 1'b1);

        // 12. Output stalled while both entries are occupied
        step_cycle(1'b1, 32'h6000_0001, 1'b0);
        step_cycle(1'b1, 32'h6000_0002, 1'b0);
        for (int s = 0; s < 5; s++) begin
            step_cycle(1'b1, 32'hBAD0_BAD0, 1'b0);
            check($sformatf("T12[%0d]: out_data stable while stalled at count=2", s),
                  full === 1'b1 && out_data === 32'h6000_0001);
        end
        step_cycle(1'b0, 32'h0, 1'b1);
        step_cycle(1'b0, 32'h0, 1'b1);

        // 13. Reset while partially occupied
        step_cycle(1'b1, 32'h7000_0001, 1'b0);
        apply_reset();
        check("T13: reset while count=1 clears state", empty === 1'b1 && count === 2'd0 && out_data === 32'h0);

        // 14. Reset while full
        step_cycle(1'b1, 32'h8000_0001, 1'b0);
        step_cycle(1'b1, 32'h8000_0002, 1'b0);
        apply_reset();
        check("T14: reset while full clears state", empty === 1'b1 && !full && count === 2'd0 && out_data === 32'h0);

        // 16. Long deterministic randomized traffic with reference queue (2000 cycles)
        for (int cyc = 0; cyc < 2000; cyc++) begin
            logic                  rv, rr;
            logic [DATA_WIDTH-1:0] rd;
            rv = (($urandom(rng_seed) % 100) < 55);
            rr = (($urandom(rng_seed) % 100) < 50);
            rd = $urandom(rng_seed);
            step_cycle(rv, rd, rr);
        end
        while (!empty) begin
            step_cycle(1'b0, 32'h0, 1'b1);
        end
        check("T16: randomized traffic drained with zero errors", ref_q.size() == 0);

        $display("==================================================");
        $display(" tb_tx_skid_buffer Complete: Total=%0d, Pass=%0d, Fail=%0d",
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
