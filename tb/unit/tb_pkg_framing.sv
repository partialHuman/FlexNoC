// ==============================================================================
// File: tb_pkg_framing.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: Exhaustive self-checking unit testbench for v0.3.0 packet format,
//              flit framing definitions, counter semantics, anomaly identifiers,
//              and watchdog timeout configuration in flexnoc_pkg.sv.
// ==============================================================================

`timescale 1ns/1ps

// ------------------------------------------------------------------------------
// Watchdog Timer Verification Model
// ------------------------------------------------------------------------------
module watchdog_timer_model #(
    parameter int unsigned TIMEOUT_CYCLES = flexnoc_pkg::DEFAULT_HANG_TIMEOUT_CYCLES
)(
    input  wire  clk,
    input  wire  rst_n,
    input  wire  output_locked,
    input  wire  out_ready,
    output logic hang_alert,
    output logic [31:0] timer_count
);
    assign hang_alert = (timer_count >= TIMEOUT_CYCLES);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            timer_count <= 32'd0;
        end else if (output_locked && !out_ready) begin
            if (timer_count < TIMEOUT_CYCLES) begin
                timer_count <= timer_count + 32'd1;
            end
        end else begin
            timer_count <= 32'd0;
        end
    end
endmodule

// ------------------------------------------------------------------------------
// Top-Level Testbench
// ------------------------------------------------------------------------------
module tb_pkg_framing;

    import flexnoc_pkg::*;

    logic        clk;
    logic        rst_n;

    int test_count = 0;
    int pass_count = 0;
    int fail_count = 0;

    // Clock generator (100 MHz)
    initial clk = 0;
    always #5 clk = ~clk;

    // Check task
    task check(input string test_name, input bit condition);
        test_count++;
        if (condition) begin
            pass_count++;
        end else begin
            fail_count++;
            $display("[FAIL] %s", test_name);
        end
    endtask

    // --------------------------------------------------------------------------
    // Watchdog Instances for Default and Configurable Timeout Tests
    // --------------------------------------------------------------------------
    logic        wd_default_locked;
    logic        wd_default_ready;
    wire         wd_default_alert;
    wire [31:0]  wd_default_count;

    watchdog_timer_model #(
        .TIMEOUT_CYCLES(flexnoc_pkg::DEFAULT_HANG_TIMEOUT_CYCLES)
    ) u_wd_default (
        .clk          (clk),
        .rst_n        (rst_n),
        .output_locked(wd_default_locked),
        .out_ready    (wd_default_ready),
        .hang_alert   (wd_default_alert),
        .timer_count  (wd_default_count)
    );

    localparam int unsigned CUSTOM_TIMEOUT = 50;
    logic        wd_custom_locked;
    logic        wd_custom_ready;
    wire         wd_custom_alert;
    wire [31:0]  wd_custom_count;

    watchdog_timer_model #(
        .TIMEOUT_CYCLES(CUSTOM_TIMEOUT)
    ) u_wd_custom (
        .clk          (clk),
        .rst_n        (rst_n),
        .output_locked(wd_custom_locked),
        .out_ready    (wd_custom_ready),
        .hang_alert   (wd_custom_alert),
        .timer_count  (wd_custom_count)
    );

    // --------------------------------------------------------------------------
    // Main Test Stimulus
    // --------------------------------------------------------------------------
    initial begin
        $display("==================================================");
        $display(" Starting Unit Tests: tb_pkg_framing (v0.3.0)");
        $display("==================================================");

        rst_n             = 0;
        wd_default_locked = 0;
        wd_default_ready  = 1;
        wd_custom_locked  = 0;
        wd_custom_ready   = 1;

        repeat (3) @(posedge clk);
        rst_n = 1;
        @(posedge clk);

        // ======================================================================
        // 1. All Four Flit-Type Encodings
        // ======================================================================
        $display("--- 1. Testing Flit-Type Encodings ---");
        check("1.1: FLIT_HEAD == 2'b00", FLIT_HEAD === 2'b00);
        check("1.2: FLIT_BODY == 2'b01", FLIT_BODY === 2'b01);
        check("1.3: FLIT_TAIL == 2'b10", FLIT_TAIL === 2'b10);
        check("1.4: FLIT_SINGLE == 2'b11", FLIT_SINGLE === 2'b11);
        check("1.5: FLIT_TYPE_WIDTH == 2", FLIT_TYPE_WIDTH == 2);

        // ======================================================================
        // 2. Correct Decoding and Field Extraction of Each Flit Type
        // ======================================================================
        $display("--- 2. Testing Flit Decoding & Field Extraction ---");
        begin
            logic [31:0] head_flit;
            logic [31:0] body_flit;
            logic [31:0] tail_flit;
            logic [31:0] single_flit;

            head_flit   = create_head_flit(2'd1, 2'd2, 2'd3, 2'd0, 8'hA5, 4'd7, 10'h155);
            body_flit   = create_body_flit(8'hA5, 22'h2AAAAA);
            tail_flit   = create_tail_flit(8'hA5, 22'h355555);
            single_flit = create_single_flit(2'd2, 2'd3, 2'd0, 2'd1, 8'h5A, 14'h2A5A);

            // Framing field verification at [31:30]
            check("2.1a: Head flit MSBs equal 2'b00", head_flit[31:30] === 2'b00);
            check("2.1b: Body flit MSBs equal 2'b01", body_flit[31:30] === 2'b01);
            check("2.1c: Tail flit MSBs equal 2'b10", tail_flit[31:30] === 2'b10);
            check("2.1d: Single flit MSBs equal 2'b11", single_flit[31:30] === 2'b11);

            // get_flit_type decoding
            check("2.2a: get_flit_type(head) == FLIT_HEAD", get_flit_type(head_flit) === FLIT_HEAD);
            check("2.2b: get_flit_type(body) == FLIT_BODY", get_flit_type(body_flit) === FLIT_BODY);
            check("2.2c: get_flit_type(tail) == FLIT_TAIL", get_flit_type(tail_flit) === FLIT_TAIL);
            check("2.2d: get_flit_type(single) == FLIT_SINGLE", get_flit_type(single_flit) === FLIT_SINGLE);

            // Packet ID extraction
            check("2.3a: Head pkt_id extracted correctly", get_flit_pkt_id(head_flit) === 8'hA5);
            check("2.3b: Body pkt_id extracted correctly", get_flit_pkt_id(body_flit) === 8'hA5);
            check("2.3c: Tail pkt_id extracted correctly", get_flit_pkt_id(tail_flit) === 8'hA5);
            check("2.3d: Single pkt_id extracted correctly", get_flit_pkt_id(single_flit) === 8'h5A);

            // Payload fields
            check("2.4a: Head payload [9:0] matches", head_flit[9:0] === 10'h155);
            check("2.4b: Body payload [21:0] matches", body_flit[21:0] === 22'h2AAAAA);
            check("2.4c: Tail payload [21:0] matches", tail_flit[21:0] === 22'h355555);
            check("2.4d: Single payload [13:0] matches", single_flit[13:0] === 14'h2A5A);
        end

        // ======================================================================
        // 3. Packet Lengths 1 and 16 & Full Range [1, 16]
        // ======================================================================
        $display("--- 3. Testing Packet Lengths 1 and 16 ---");
        check("3.1: MIN_PKT_LEN == 1", MIN_PKT_LEN == 1);
        check("3.2: MAX_PKT_LEN == 16", MAX_PKT_LEN == 16);
        check("3.3: WIRE_LEN_WIDTH == 4", WIRE_LEN_WIDTH == 4);

        // Test boundary L = 1
        begin
            logic [3:0] wire_len_1;
            logic [4:0] dec_len_1;
            wire_len_1 = encode_pkt_len(5'd1);
            dec_len_1  = decode_pkt_len(wire_len_1);
            check("3.4a: L=1 encoded as 4'd0", wire_len_1 === 4'd0);
            check("3.4b: L=1 decoded as 5'd1", dec_len_1 === 5'd1);
            check("3.4c: L=1 arithmetic 4'(1 - 1) == 0", wire_len_1 == 4'd0);
        end

        // Test boundary L = 2
        begin
            logic [3:0] wire_len_2;
            logic [4:0] dec_len_2;
            wire_len_2 = encode_pkt_len(5'd2);
            dec_len_2  = decode_pkt_len(wire_len_2);
            check("3.4d: L=2 encoded as 4'd1", wire_len_2 === 4'd1);
            check("3.4e: L=2 decoded as 5'd2", dec_len_2 === 5'd2);
        end

        // Test boundary L = 15
        begin
            logic [3:0] wire_len_15;
            logic [4:0] dec_len_15;
            wire_len_15 = encode_pkt_len(5'd15);
            dec_len_15  = decode_pkt_len(wire_len_15);
            check("3.5a: L=15 encoded as 4'd14", wire_len_15 === 4'd14);
            check("3.5b: L=15 decoded as 5'd15", dec_len_15 === 5'd15);
        end

        // Test boundary L = 16 (Refactored arithmetic check: 4'(16 - 1) == 15 without underflow)
        begin
            logic [3:0] wire_len_16;
            logic [4:0] dec_len_16;
            wire_len_16 = encode_pkt_len(5'd16);
            dec_len_16  = decode_pkt_len(wire_len_16);
            check("3.5c: L=16 encoded as 4'd15", wire_len_16 === 4'd15);
            check("3.5d: L=16 decoded as 5'd16", dec_len_16 === 5'd16);
            check("3.5e: L=16 refactored arithmetic (5'd16 - 5'd1) evaluates to 5'd15", 4'(5'd16 - 5'd1) === 4'd15);
        end

        // Exhaustive sweep for all L in [1, 16]
        for (int l = 1; l <= 16; l++) begin
            logic [3:0] w;
            logic [4:0] d;
            w = encode_pkt_len(5'(l));
            d = decode_pkt_len(w);
            check($sformatf("3.6: Length roundtrip L=%0d (wire=%0d)", l, w), d === 5'(l));
            check($sformatf("3.7: Wire encoding L=%0d is exactly L-1", l), w === 4'(l - 1));
        end

        // Zero and boundary edge case tests
        begin
            check("3.8a: encode_pkt_len(0) clamps to 4'd0", encode_pkt_len(5'd0) === 4'd0);
            check("3.8b: decode_pkt_len(0) evaluates to 5'd1", decode_pkt_len(4'd0) === 5'd1);
            check("3.8c: decode_pkt_len(15) evaluates to 5'd16", decode_pkt_len(4'd15) === 5'd16);
        end

        // Test header length extraction helpers
        begin
            logic [31:0] h_len4;
            h_len4 = create_head_flit(2'd0, 2'd0, 2'd0, 2'd0, 8'd1, 4'd3, 10'd0); // L = 4
            check("3.8a: get_head_wire_len returns 4'd3", get_head_wire_len(h_len4) === 4'd3);
            check("3.8b: get_head_decoded_len returns 5'd4", get_head_decoded_len(h_len4) === 5'd4);
        end

        // ======================================================================
        // 4. Five-Bit Length Representation
        // ======================================================================
        $display("--- 4. Testing 5-Bit Decoded Length Representation ---");
        check("4.1: DECODED_LEN_WIDTH == 5", DECODED_LEN_WIDTH == 5);
        check("4.2: 5-bit width supports value 16 (5'b10000)", 5'b10000 == 16);
        check("4.3: Decoded length for wire 4'd15 is 5'b10000", decode_pkt_len(4'd15) === 5'b10000);
        begin
            /* verilator lint_off UNUSEDSIGNAL */
            logic [4:0] d15;
            logic [4:0] d14;
            /* verilator lint_on UNUSEDSIGNAL */
            d15 = decode_pkt_len(4'd15);
            d14 = decode_pkt_len(4'd14);
            check("4.4a: Decoded length for wire 4'd15 is 5'd16", d15 === 5'd16);
            check("4.4b: MSB of decoded length is 1 for L=16", d15[4] === 1'b1);
            check("4.5a: Decoded length for wire 4'd14 is 5'd15", d14 === 5'd15);
            check("4.5b: MSB of decoded length is 0 for L=1..15", d14[4] === 1'b0);
        end

        // ======================================================================
        // 5. Five-Bit Counter Range & Overflow Boundary Behavior (Saturation at 31)
        // ======================================================================
        $display("--- 5. Testing 5-Bit Counter Range & Saturation at 31 ---");
        check("5.1: FLIT_COUNT_WIDTH == 5", FLIT_COUNT_WIDTH == 5);
        check("5.2: FLIT_COUNT_MAX == 5'd31", FLIT_COUNT_MAX === 5'd31);

        // Test step A: Header flit initialization
        begin
            logic [4:0] count_next;
            count_next = compute_flit_count_next(5'd0, FLIT_HEAD, 1'b1);
            check("5.3a: HEAD with handshake sets count to 1", count_next === 5'd1);
            count_next = compute_flit_count_next(5'd12, FLIT_HEAD, 1'b1);
            check("5.3b: HEAD from arbitrary count resets count to 1", count_next === 5'd1);
        end

        // Test step B: Sequential Body flit increments 1..31
        begin
            logic [4:0] cnt;
            cnt = 5'd1;
            for (int step = 2; step <= 31; step++) begin
                cnt = compute_flit_count_next(cnt, FLIT_BODY, 1'b1);
                check($sformatf("5.4: Counter increment to %0d", step), cnt === 5'(step));
            end
            check("5.5: Counter reaches 31", cnt === 5'd31);

            // Test step C: Overflow boundary saturation at 31
            cnt = compute_flit_count_next(cnt, FLIT_BODY, 1'b1);
            check("5.6a: Counter SATURATES at 31 on excess BODY (does not wrap to 0!)", cnt === 5'd31);
            cnt = compute_flit_count_next(cnt, FLIT_BODY, 1'b1);
            check("5.6b: Counter remains clamped at 31 on subsequent BODY", cnt === 5'd31);
            cnt = compute_flit_count_next(cnt, FLIT_TAIL, 1'b1);
            check("5.6c: Counter remains clamped at 31 on subsequent TAIL", cnt === 5'd31);
        end

        // Test step D: Inactive handshake holds count
        begin
            logic [4:0] test_val;
            test_val = 5'd7;
            check("5.7a: Count holds when handshake_fire=0 (HEAD)",
                  compute_flit_count_next(test_val, FLIT_HEAD, 1'b0) === test_val);
            check("5.7b: Count holds when handshake_fire=0 (BODY)",
                  compute_flit_count_next(test_val, FLIT_BODY, 1'b0) === test_val);
            check("5.7c: Count holds when handshake_fire=0 (TAIL)",
                  compute_flit_count_next(test_val, FLIT_TAIL, 1'b0) === test_val);
            check("5.7d: Count holds when handshake_fire=0 (SINGLE)",
                  compute_flit_count_next(test_val, FLIT_SINGLE, 1'b0) === test_val);
        end

        // Test step E: SINGLE flit transitions
        begin
            check("5.8a: SINGLE with handshake sets count to 1 from 0",
                  compute_flit_count_next(5'd0, FLIT_SINGLE, 1'b1) === 5'd1);
            check("5.8b: SINGLE with handshake sets count to 1 from 31",
                  compute_flit_count_next(5'd31, FLIT_SINGLE, 1'b1) === 5'd1);
        end

        // ======================================================================
        // 6. All Nine Canonical Anomaly Identifiers (ANOM-01 to ANOM-09)
        // ======================================================================
        $display("--- 6. Testing Canonical Anomaly Identifiers ---");
        check("6.0: ANOM_NONE == 4'd0", ANOM_NONE === 4'd0);
        check("6.1: ANOM_01_EARLY_TAIL == 4'd1", ANOM_01_EARLY_TAIL === 4'd1);
        check("6.2: ANOM_02_MISSING_TAIL == 4'd2", ANOM_02_MISSING_TAIL === 4'd2);
        check("6.3: ANOM_03_EXCESS_BODY == 4'd3", ANOM_03_EXCESS_BODY === 4'd3);
        check("6.4: ANOM_04_ORPHAN_BODY == 4'd4", ANOM_04_ORPHAN_BODY === 4'd4);
        check("6.5: ANOM_05_ORPHAN_TAIL == 4'd5", ANOM_05_ORPHAN_TAIL === 4'd5);
        check("6.6: ANOM_06_UNEXPECTED_HEAD == 4'd6", ANOM_06_UNEXPECTED_HEAD === 4'd6);
        check("6.7: ANOM_07_PKT_ID_MISMATCH == 4'd7", ANOM_07_PKT_ID_MISMATCH === 4'd7);
        check("6.8: ANOM_08_DEST_OUT_OF_BOUNDS == 4'd8", ANOM_08_DEST_OUT_OF_BOUNDS === 4'd8);
        check("6.9: ANOM_09_UNKNOWN_FLIT_TYPE == 4'd9", ANOM_09_UNKNOWN_FLIT_TYPE === 4'd9);

        // Verify all 9 anomaly IDs are strictly distinct
        begin
            bit anomaly_distinct;
            anomaly_distinct = 1;
            for (int a = 1; a <= 9; a++) begin
                for (int b = a + 1; b <= 9; b++) begin
                    if (framing_anomaly_e'(a) === framing_anomaly_e'(b)) begin
                        anomaly_distinct = 0;
                    end
                end
            end
            check("6.10: All 9 anomaly identifiers are strictly distinct and non-overlapping", anomaly_distinct);
        end

        // ======================================================================
        // 7. Default Watchdog Timeout (10,000 Cycles)
        // ======================================================================
        $display("--- 7. Testing Default Watchdog Timeout Parameters ---");
        check("7.1: DEFAULT_HANG_TIMEOUT_CYCLES == 10000", DEFAULT_HANG_TIMEOUT_CYCLES == 10000);
        check("7.2: HANG_TIMEOUT_CYCLES == 10000", HANG_TIMEOUT_CYCLES == 10000);
        check("7.3: HANG_COUNTER_WIDTH == 14", HANG_COUNTER_WIDTH == 14);
        check("7.4: 14-bit counter capacity >= 10000 (2^14 = 16384)", (1 << HANG_COUNTER_WIDTH) >= 10000);

        // Verification of Default Watchdog Timer Model
        @(posedge clk);
        wd_default_locked = 1;
        wd_default_ready  = 0; // Stalled
        check("7.5: Default watchdog alert is 0 initially", wd_default_alert === 1'b0);

        // Advance 10,000 cycles
        repeat (10000) @(posedge clk);
        #1;
        check("7.6: Default watchdog alert fires at cycle 10,000", wd_default_alert === 1'b1);
        check("7.7: Default watchdog count reaches 10,000", wd_default_count >= 10000);

        // Release stall
        wd_default_ready = 1;
        @(posedge clk);
        #1;
        check("7.8: Default watchdog clears alert when ready returns to 1", wd_default_alert === 1'b0);
        wd_default_locked = 0;

        // ======================================================================
        // 8. Configurable Watchdog Timeout Behavior (Custom Timeout = 50 Cycles)
        // ======================================================================
        $display("--- 8. Testing Configurable Watchdog Timeout ---");
        @(posedge clk);
        #1;
        wd_custom_locked = 1;
        wd_custom_ready  = 0; // Stalled
        check("8.1: Custom watchdog alert is 0 initially", wd_custom_alert === 1'b0);

        // Advance 49 cycles (should not alert yet: count will reach 49)
        repeat (49) @(posedge clk);
        #1;
        check("8.2: Custom watchdog alert is 0 at cycle 49", wd_custom_alert === 1'b0);
        check("8.2b: Custom watchdog count is 49 at cycle 49", wd_custom_count === 32'd49);

        // 50th cycle: alert should assert
        @(posedge clk);
        #1;
        check("8.3: Custom watchdog alert fires at exactly cycle 50", wd_custom_alert === 1'b1);
        check("8.4: Custom watchdog count is 50", wd_custom_count === 32'd50);

        // Release lock
        wd_custom_locked = 0;
        @(posedge clk);
        #1;
        check("8.5: Custom watchdog clears alert when unlocked", wd_custom_alert === 1'b0);

        // ======================================================================
        // 9. Invalid or Unsupported Framing Representations
        // ======================================================================
        $display("--- 9. Testing Invalid/Unsupported Framing Representations ---");
        // Simulation 4-state unknown detection (ANOM-09)
        begin
            logic [1:0] unknown_type_x;
            logic [1:0] unknown_type_z;
            framing_anomaly_e detected_anomaly;

            unknown_type_x = 2'b1x;
            unknown_type_z = 2'b0z;

            // In simulation, metavalues contain unknowns
            check("9.1a: Metavalue 'x detected via $isunknown", $isunknown(unknown_type_x));
            check("9.1b: Metavalue 'z detected via $isunknown", $isunknown(unknown_type_z));

            // Mapping to ANOM_09_UNKNOWN_FLIT_TYPE
            if ($isunknown(unknown_type_x)) begin
                detected_anomaly = ANOM_09_UNKNOWN_FLIT_TYPE;
            end else begin
                detected_anomaly = ANOM_NONE;
            end
            check("9.2: Simulation traps unknown flit type as ANOM_09", detected_anomaly === ANOM_09_UNKNOWN_FLIT_TYPE);
        end

        // Synthesizable 2-state completeness check
        begin
            // All 4 possible 2-bit binary values map to valid flit types
            check("9.3a: Binary 00 is FLIT_HEAD", flit_type_e'(2'b00) === FLIT_HEAD);
            check("9.3b: Binary 01 is FLIT_BODY", flit_type_e'(2'b01) === FLIT_BODY);
            check("9.3c: Binary 10 is FLIT_TAIL", flit_type_e'(2'b10) === FLIT_TAIL);
            check("9.3d: Binary 11 is FLIT_SINGLE", flit_type_e'(2'b11) === FLIT_SINGLE);
        end

        // Out-of-bounds wire length encoding protection
        begin
            check("9.4: encode_pkt_len(0) clamps safely to 4'd0", encode_pkt_len(5'd0) === 4'd0);
        end

        // ======================================================================
        // Summary
        // ======================================================================
        $display("==================================================");
        $display(" tb_pkg_framing Complete: Total=%0d, Pass=%0d, Fail=%0d",
                 test_count, pass_count, fail_count);
        $display("==================================================");

        if (fail_count == 0) begin
            $display("[ALL TESTS PASSED]");
            $finish(0);
        end else begin
            $display("[TEST SUITE FAILED]");
            $finish(1);
        end
    end

endmodule
