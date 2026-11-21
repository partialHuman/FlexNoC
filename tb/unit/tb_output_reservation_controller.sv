// ==============================================================================
// File: tb_output_reservation_controller.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: Exhaustive self-checking unit testbench for the dedicated Output
//              Reservation Controller (output_reservation_controller.sv).
//              Validates all 9 behavioral invariants, multi-port arbitration,
//              atomic locking, stalled tail stability, single-flit bypass,
//              watchdog default & per-instance override, and reset cleanup.
// ==============================================================================

`timescale 1ns/1ps

module tb_output_reservation_controller;

    import flexnoc_pkg::*;

    localparam int unsigned NUM_INPUTS = 5;
    localparam int unsigned CUSTOM_TIMEOUT = 40;

    logic                           clk;
    logic                           rst_n = 0;

    // DUT 1: Standard Instance (Default 10,000 Cycle Watchdog Timeout)
    logic [NUM_INPUTS-1:0]          req = '0;
    logic [(NUM_INPUTS*2)-1:0]      in_flit_type = '0;
    logic                           out_ready = 1;
    wire                            out_valid;
    wire  [NUM_INPUTS-1:0]          grant;
    wire                            grant_valid;
    wire  [$clog2(NUM_INPUTS)-1:0]  grant_idx;
    wire                            output_locked;
    wire  [$clog2(NUM_INPUTS)-1:0]  locked_owner;
    wire                            hang_alert;

    output_reservation_controller #(
        .NUM_INPUTS         (NUM_INPUTS),
        .HANG_TIMEOUT_CYCLES(flexnoc_pkg::DEFAULT_HANG_TIMEOUT_CYCLES)
    ) dut_default (
        .clk           (clk),
        .rst_n         (rst_n),
        .req           (req),
        .in_flit_type  (in_flit_type),
        .out_ready     (out_ready),
        .out_valid     (out_valid),
        .grant         (grant),
        .grant_valid   (grant_valid),
        .grant_idx     (grant_idx),
        .output_locked (output_locked),
        .locked_owner  (locked_owner),
        .hang_alert    (hang_alert)
    );

    // DUT 2: Customized Instance (Per-Instance Override: 40 Cycle Timeout)
    logic [NUM_INPUTS-1:0]          custom_req = '0;
    logic [(NUM_INPUTS*2)-1:0]      custom_in_flit_type = '0;
    logic                           custom_out_ready = 1;
    /* verilator lint_off UNUSEDSIGNAL */
    wire                            custom_out_valid;
    wire  [NUM_INPUTS-1:0]          custom_grant;
    wire                            custom_grant_valid;
    wire  [$clog2(NUM_INPUTS)-1:0]  custom_grant_idx;
    /* verilator lint_on UNUSEDSIGNAL */
    wire                            custom_output_locked;
    /* verilator lint_off UNUSEDSIGNAL */
    wire  [$clog2(NUM_INPUTS)-1:0]  custom_locked_owner;
    /* verilator lint_on UNUSEDSIGNAL */
    wire                            custom_hang_alert;

    output_reservation_controller #(
        .NUM_INPUTS         (NUM_INPUTS),
        .HANG_TIMEOUT_CYCLES(CUSTOM_TIMEOUT)
    ) dut_custom (
        .clk           (clk),
        .rst_n         (rst_n),
        .req           (custom_req),
        .in_flit_type  (custom_in_flit_type),
        .out_ready     (custom_out_ready),
        .out_valid     (custom_out_valid),
        .grant         (custom_grant),
        .grant_valid   (custom_grant_valid),
        .grant_idx     (custom_grant_idx),
        .output_locked (custom_output_locked),
        .locked_owner  (custom_locked_owner),
        .hang_alert    (custom_hang_alert)
    );

    // 100 MHz Clock Generator
    initial clk = 0;
    always #5 clk = ~clk;

    int test_count = 0;
    int pass_count = 0;
    int fail_count = 0;

    task check(input string test_name, input bit condition);
        test_count++;
        if (condition) begin
            pass_count++;
        end else begin
            fail_count++;
            $display("[FAIL] %s", test_name);
        end
    endtask

    // Helper task to set ingress flit type
    task set_flit_type(input int port_idx, input flit_type_e f_type);
        in_flit_type[(port_idx*2) +: 2] = f_type;
    endtask

    task set_custom_flit_type(input int port_idx, input flit_type_e f_type);
        custom_in_flit_type[(port_idx*2) +: 2] = f_type;
    endtask

    // --------------------------------------------------------------------------
    // Main Test Sequence
    // --------------------------------------------------------------------------
    initial begin
        $display("==================================================");
        $display(" Starting Unit Tests: tb_output_reservation_ctrl");
        $display("==================================================");

        rst_n               = 0;
        req                 = '0;
        in_flit_type        = '0;
        out_ready           = 1;
        custom_req          = '0;
        custom_in_flit_type = '0;
        custom_out_ready    = 1;

        // ----------------------------------------------------------------------
        // Test 1: Reset State and Deterministic Default Initialization (Inv 9)
        // ----------------------------------------------------------------------
        repeat (3) @(posedge clk);
        #1;
        check("1.1: output_locked is 0 during reset", output_locked === 1'b0);
        check("1.2: locked_owner is 0 during reset", locked_owner === '0);
        check("1.3: grant_valid is 0 with no req during reset", grant_valid === 1'b0);
        check("1.4: out_valid is 0 during reset", out_valid === 1'b0);
        check("1.5: hang_alert is 0 during reset", hang_alert === 1'b0);

        // Verify combinational outputs remain zero even if req is asserted during reset
        req = 5'b11111;
        #1;
        check("1.6: grant_valid is forced 0 during reset even with active req", grant_valid === 1'b0);
        check("1.7: out_valid is forced 0 during reset even with active req", out_valid === 1'b0);
        req = '0;

        @(posedge clk);
        rst_n = 1;
        @(posedge clk);
        #1;
        check("1.8: Post-reset output_locked remains 0", output_locked === 1'b0);

        // ----------------------------------------------------------------------
        // Test 2: Solo Requests Across All Five Ingress Contenders
        // ----------------------------------------------------------------------
        $display("--- 2. Solo Requests Across All 5 Ingress Ports ---");
        for (int p = 0; p < NUM_INPUTS; p++) begin
            // Present HEAD flit
            req = (1 << p);
            set_flit_type(p, FLIT_HEAD);
            out_ready = 1;
            #1;
            check($sformatf("2.1: Port %0d HEAD granted immediately when unlocked", p), grant === (1 << p));
            check($sformatf("2.2: out_valid is 1 for Port %0d", p), out_valid === 1'b1);
            check($sformatf("2.3: grant_idx equals %0d", p), grant_idx === 3'(p));

            // Handshake occurs at posedge clk -> Lock acquired
            @(posedge clk);
            #1;
            check($sformatf("2.4: Port %0d acquired output_locked on clock edge", p), output_locked === 1'b1);
            check($sformatf("2.5: locked_owner is %0d", p), locked_owner === 3'(p));

            // Stream BODY flit
            set_flit_type(p, FLIT_BODY);
            #1;
            check($sformatf("2.6: Port %0d BODY granted while locked", p), grant === (1 << p));
            @(posedge clk);
            #1;
            check($sformatf("2.7: output_locked holds during BODY", p), output_locked === 1'b1);

            // Stream TAIL flit
            set_flit_type(p, FLIT_TAIL);
            #1;
            check($sformatf("2.8: Port %0d TAIL granted while locked", p), grant === (1 << p));
            @(posedge clk);
            #1;
            check($sformatf("2.9: Port %0d TAIL released output_locked", p), output_locked === 1'b0);
            check($sformatf("2.10: locked_owner cleared to 0", p), locked_owner === '0);

            req = '0;
            @(posedge clk);
        end

        // ----------------------------------------------------------------------
        // Test 3: Persistent Multi-Round Contention & Scoreboard Verification (Inv 1, 2)
        // ----------------------------------------------------------------------
        $display("--- 3. Persistent Multi-Round Contention & Scoreboard Verification ---");
        // All 5 ingress ports continuously assert requests
        for (int p = 0; p < NUM_INPUTS; p++) begin
            set_flit_type(p, FLIT_HEAD);
        end
        req = 5'b11111;
        out_ready = 1;

        // Run 15 consecutive multi-flit packets across 3 full rotation rounds
        begin
            int exp_p;
            for (int pkt = 0; pkt < 15; pkt++) begin
                exp_p = pkt % NUM_INPUTS;
                #1;
                check($sformatf("3.1: Packet %0d (Round %0d) - Winner is Port %0d", pkt, pkt / 5, exp_p),
                      grant_idx === 3'(exp_p));
                check($sformatf("3.2: Packet %0d - Grant is strictly one-hot", pkt), $onehot(grant));
                check($sformatf("3.3: Packet %0d - Priority ptr matches winner at start", pkt),
                      dut_default.u_round_robin_arbiter.priority_ptr === 3'(exp_p));

                // Handshake HEAD flit -> lock acquired
                @(posedge clk);
                #1;
                check($sformatf("3.4: Packet %0d - Lock acquired by Port %0d", pkt, exp_p),
                      output_locked === 1'b1 && locked_owner === 3'(exp_p));
                check($sformatf("3.5: Packet %0d - Priority ptr held during HEAD", pkt),
                      dut_default.u_round_robin_arbiter.priority_ptr === 3'(exp_p));

                // Stream BODY flit
                set_flit_type(exp_p, FLIT_BODY);
                #1;
                check($sformatf("3.6: Packet %0d - BODY granted to owner", pkt), grant === (1 << exp_p));
                @(posedge clk);
                #1;
                check($sformatf("3.7: Packet %0d - Priority ptr held during BODY", pkt),
                      dut_default.u_round_robin_arbiter.priority_ptr === 3'(exp_p));

                // Stream TAIL flit -> releases lock and advances priority pointer
                set_flit_type(exp_p, FLIT_TAIL);
                #1;
                check($sformatf("3.8: Packet %0d - TAIL granted to owner", pkt), grant === (1 << exp_p));
                @(posedge clk);
                #1;
                check($sformatf("3.9: Packet %0d - TAIL released lock", pkt), output_locked === 1'b0);
                check($sformatf("3.10: Packet %0d - Priority ptr advanced to %0d", pkt, (exp_p + 1) % 5),
                      dut_default.u_round_robin_arbiter.priority_ptr === 3'((exp_p + 1) % 5));

                // Port immediately re-requests FLIT_HEAD for persistent contention
                set_flit_type(exp_p, FLIT_HEAD);
                req[exp_p] = 1;
            end
        end

        req = '0;
        @(posedge clk);

        // ----------------------------------------------------------------------
        // Test 3B: Anti-Starvation & Priority Retention Prevention
        // ----------------------------------------------------------------------
        $display("--- 3B. Anti-Starvation & Priority Retention Prevention ---");
        // Reset controller to align priority pointer deterministically to 0
        rst_n = 0;
        @(posedge clk);
        rst_n = 1;
        @(posedge clk);

        // Port 0 presents continuous packets while Ports 1 and 2 are waiting
        req = 5'b00111; // Ports 0, 1, 2 contending
        set_flit_type(0, FLIT_HEAD);
        set_flit_type(1, FLIT_HEAD);
        set_flit_type(2, FLIT_HEAD);
        out_ready = 1;
        #1;

        // Port 0 wins its turn
        check("3B.1: Port 0 wins initially", grant_idx === 3'd0);
        @(posedge clk); // Lock to 0
        set_flit_type(0, FLIT_TAIL);
        @(posedge clk); // Complete Port 0
        #1;
        check("3B.2: Port 0 released lock", output_locked === 1'b0);

        // Port 0 immediately re-asserts HEAD!
        set_flit_type(0, FLIT_HEAD);
        #1;
        // Port 1 MUST WIN, proving Port 0 CANNOT retain priority or starve Port 1!
        check("3B.3: Port 1 wins next (Port 0 cannot retain priority!)", grant_idx === 3'd1);
        @(posedge clk); // Lock to 1
        set_flit_type(1, FLIT_TAIL);
        @(posedge clk); // Complete Port 1
        #1;
        set_flit_type(1, FLIT_HEAD);
        #1;
        // Port 2 MUST WIN next!
        check("3B.4: Port 2 wins next (Port 0 cannot starve Port 2!)", grant_idx === 3'd2);
        @(posedge clk); // Lock to 2
        set_flit_type(2, FLIT_TAIL);
        @(posedge clk); // Complete Port 2
        #1;
        set_flit_type(2, FLIT_HEAD);
        #1;
        // Now Port 0 finally wins its second packet!
        check("3B.5: Port 0 only wins after round-robin cycle returns", grant_idx === 3'd0);
        @(posedge clk);
        set_flit_type(0, FLIT_TAIL);
        @(posedge clk);
        req = '0;
        @(posedge clk);

        // ----------------------------------------------------------------------
        // Test 4: Intra-Packet Sender Bubble (Owner FIFO Empty Mid-Packet)
        // ----------------------------------------------------------------------
        $display("--- 4. Intra-Packet Sender Bubble ---");
        // Port 2 acquires lock with HEAD
        req = 5'b00100;
        set_flit_type(2, FLIT_HEAD);
        out_ready = 1;
        #1;
        @(posedge clk);
        #1;
        check("4.1: Port 2 locked output", output_locked === 1'b1 && locked_owner === 3'd2);

        // Sender 2 has a bubble (FIFO temporarily empty: req[2] = 0)
        // Meanwhile, Port 0 requests output with FLIT_HEAD
        req = 5'b00001;
        set_flit_type(0, FLIT_HEAD);
        #1;
        check("4.2: out_valid deasserts to 0 during owner bubble", out_valid === 1'b0);
        check("4.3: grant is 0 during owner bubble", grant === 5'b00000);
        check("4.4: output_locked remains 1 during owner bubble (no usurpation!)", output_locked === 1'b1);
        check("4.5: Competing Port 0 cannot steal output during bubble", grant_valid === 1'b0);

        repeat (3) @(posedge clk);
        #1;
        check("4.6: Output remains securely locked after 3 bubble cycles", output_locked === 1'b1);
        check("4.6b: Priority pointer held during owner bubble",
              dut_default.u_round_robin_arbiter.priority_ptr === 3'd1);

        // Sender 2 resumes with TAIL
        req = 5'b00101; // Port 2 active with TAIL, Port 0 still waiting with HEAD
        set_flit_type(2, FLIT_TAIL);
        #1;
        check("4.7: Port 2 grant restores when bubble ends", grant === 5'b00100);
        @(posedge clk);
        #1;
        check("4.8: Port 2 TAIL completes and unlocks output", output_locked === 1'b0);

        // Next cycle, waiting Port 0 immediately granted!
        #1;
        check("4.9: Waiting Port 0 wins arbitration on the very next cycle", grant === 5'b00001);
        @(posedge clk);
        // Complete Port 0
        set_flit_type(0, FLIT_TAIL);
        @(posedge clk);
        req = '0;
        @(posedge clk);

        // ----------------------------------------------------------------------
        // Test 5: Stalled BODY and Stalled TAIL Stability (Inv 4, 5)
        // ----------------------------------------------------------------------
        $display("--- 5. Stalled BODY and TAIL Invariants ---");
        // Port 1 acquires lock
        req = 5'b00010;
        set_flit_type(1, FLIT_HEAD);
        out_ready = 1;
        @(posedge clk);
        #1;
        check("5.1: Port 1 locked", output_locked === 1'b1 && locked_owner === 3'd1);

        // Present BODY with downstream backpressure (out_ready = 0)
        set_flit_type(1, FLIT_BODY);
        out_ready = 0;
        #1;
        check("5.2: BODY selected while stalled", grant === 5'b00010 && out_valid === 1'b1);
        repeat (5) @(posedge clk);
        #1;
        check("5.3: BODY remains granted and locked after 5 stalled cycles",
              grant === 5'b00010 && output_locked === 1'b1);

        // Release stall for 1 cycle
        out_ready = 1;
        @(posedge clk);
        #1;

        // Present TAIL with downstream backpressure (out_ready = 0)
        set_flit_type(1, FLIT_TAIL);
        out_ready = 0;
        #1;
        check("5.4: TAIL selected while ready=0", grant === 5'b00010);
        repeat (5) @(posedge clk);
        #1;
        check("5.5: Stalled TAIL DOES NOT release lock (output_locked remains 1!)", output_locked === 1'b1);
        check("5.6: Owner remains 1", locked_owner === 3'd1);
        check("5.6b: Stalled TAIL does NOT advance priority pointer",
              dut_default.u_round_robin_arbiter.priority_ptr === 3'd1);

        // Release downstream stall -> TAIL handshakes and frees lock
        out_ready = 1;
        @(posedge clk);
        #1;
        check("5.7: Accepted TAIL releases lock exactly 1 cycle after ready assert", output_locked === 1'b0);
        check("5.7b: Accepted TAIL advances priority pointer to 2",
              dut_default.u_round_robin_arbiter.priority_ptr === 3'd2);
        req = '0;
        @(posedge clk);

        // ----------------------------------------------------------------------
        // Test 6: SINGLE Flit Autonomous Bypass (Inv 7)
        // ----------------------------------------------------------------------
        $display("--- 6. SINGLE Flit Autonomous Bypass ---");
        req = 5'b01000; // Port 3
        set_flit_type(3, FLIT_SINGLE);
        out_ready = 1;
        #1;
        check("6.1: SINGLE flit granted immediately", grant === 5'b01000 && out_valid === 1'b1);
        check("6.2: output_locked is 0 prior to SINGLE handshake", output_locked === 1'b0);

        @(posedge clk);
        #1;
        check("6.3: output_locked REMAINS 0 after SINGLE flit (no persistent lock!)", output_locked === 1'b0);
        check("6.4: locked_owner remains 0", locked_owner === '0);
        check("6.5: SINGLE advances priority pointer past Port 3 to 4",
              dut_default.u_round_robin_arbiter.priority_ptr === 3'd4);

        req = '0;
        @(posedge clk);

        // ----------------------------------------------------------------------
        // Test 7: Invalid BODY/TAIL Without Valid Ownership (Inv 3)
        // ----------------------------------------------------------------------
        $display("--- 7. Invalid Orphan Flits Without Ownership ---");
        // Ingress 4 presents orphan FLIT_BODY while output is unreserved
        req = 5'b10000;
        set_flit_type(4, FLIT_BODY);
        out_ready = 1;
        #1;
        check("7.1: Orphan BODY denied grant when unlocked", grant === 5'b00000 && grant_valid === 1'b0);
        check("7.2: out_valid remains 0 for orphan BODY", out_valid === 1'b0);
        @(posedge clk);
        #1;
        check("7.3: Orphan BODY did not acquire lock", output_locked === 1'b0);

        // Ingress 4 presents orphan FLIT_TAIL while output is unreserved
        set_flit_type(4, FLIT_TAIL);
        #1;
        check("7.4: Orphan TAIL denied grant when unlocked", grant === 5'b00000 && grant_valid === 1'b0);
        @(posedge clk);
        #1;
        check("7.5: Orphan TAIL did not acquire lock", output_locked === 1'b0);
        req = '0;
        @(posedge clk);

        // ----------------------------------------------------------------------
        // Test 8: Watchdog Default Timeout (10,000 Cycles) & Alert Non-Auto-Unlock (Inv 8)
        // ----------------------------------------------------------------------
        $display("--- 8. Watchdog Default Timeout (10,000 Cycles) ---");
        // Port 0 locks output
        req = 5'b00001;
        set_flit_type(0, FLIT_HEAD);
        out_ready = 1;
        @(posedge clk);
        #1;
        check("8.1: Port 0 acquired lock", output_locked === 1'b1);

        // Now downstream asserts permanent backpressure (out_ready = 0)
        // Meanwhile, Port 1 attempts to request with FLIT_HEAD
        req = 5'b00011;
        set_flit_type(0, FLIT_BODY);
        set_flit_type(1, FLIT_HEAD);
        out_ready = 0;
        #1;
        check("8.2: hang_alert is 0 initially", hang_alert === 1'b0);

        // Advance 10,000 stalled clock cycles
        repeat (10000) @(posedge clk);
        #1;
        check("8.3: hang_alert asserts after 10,000 stalled cycles", hang_alert === 1'b1);
        check("8.4: INVARIANT 8: output_locked REMAINS 1 despite hang_alert (no silent auto-unlock!)", output_locked === 1'b1);
        check("8.5: INVARIANT 8: locked_owner remains Port 0", locked_owner === 3'd0);
        check("8.6: INVARIANT 8: Competing Port 1 is STILL blocked (no interleaving!)", grant === 5'b00001);

        // Downstream unstalls -> transfer resumes, hang_alert clears
        out_ready = 1;
        @(posedge clk);
        #1;
        check("8.7: hang_alert clears when forward progress resumes", hang_alert === 1'b0);

        // Finish packet cleanly
        set_flit_type(0, FLIT_TAIL);
        @(posedge clk);
        req = '0;
        @(posedge clk);

        // ----------------------------------------------------------------------
        // Test 9: Configurable Watchdog Timeout (Per-Instance Override = 40 Cycles)
        // ----------------------------------------------------------------------
        $display("--- 9. Configurable Watchdog Timeout (Override = 40 Cycles) ---");
        custom_req = 5'b00001;
        set_custom_flit_type(0, FLIT_HEAD);
        custom_out_ready = 1;
        @(posedge clk);
        #1;
        check("9.1: Custom instance locked to Port 0", custom_output_locked === 1'b1);

        // Stall downstream
        set_custom_flit_type(0, FLIT_BODY);
        custom_out_ready = 0;
        #1;
        check("9.2: Custom hang_alert is 0 initially", custom_hang_alert === 1'b0);

        // Advance 39 cycles (should not alert yet)
        repeat (39) @(posedge clk);
        #1;
        check("9.3: Custom hang_alert is 0 at cycle 39", custom_hang_alert === 1'b0);

        // 40th stalled cycle -> alert fires
        @(posedge clk);
        #1;
        check("9.4: Custom hang_alert asserts at exactly cycle 40", custom_hang_alert === 1'b1);
        check("9.5: Custom instance remains locked (no auto-unlock)", custom_output_locked === 1'b1);

        // Unstall
        custom_out_ready = 1;
        set_custom_flit_type(0, FLIT_TAIL);
        @(posedge clk);
        #1;
        check("9.6: Custom alert clears upon tail transfer", custom_hang_alert === 1'b0);
        check("9.7: Custom lock released", custom_output_locked === 1'b0);
        custom_req = '0;
        @(posedge clk);

        // ----------------------------------------------------------------------
        // Test 10: Comprehensive Synchronous Reset Verification (Inv 9)
        // ----------------------------------------------------------------------
        $display("--- 10. Comprehensive Synchronous Reset Cleanup ---");
        // 10A: Reset mid-flight during active transfer (out_ready = 1)
        req = 5'b00100;
        set_flit_type(2, FLIT_HEAD);
        out_ready = 1;
        @(posedge clk);
        #1;
        check("10.1: Port 2 locked prior to reset", output_locked === 1'b1);

        rst_n = 0;
        req   = '0;
        @(posedge clk);
        #1;
        check("10.2: Reset synchronously clears output_locked", output_locked === 1'b0);
        check("10.3: Reset clears locked_owner", locked_owner === '0);
        check("10.4: Reset clears hang_alert", hang_alert === 1'b0);

        rst_n = 1;
        @(posedge clk);
        #1;
        check("10.5: Post-reset controller is clean and ready", output_locked === 1'b0 && grant_valid === 1'b0);

        // 10B: Reset during downstream backpressure / stall (out_ready = 0)
        req = 5'b01000; // Port 3
        set_flit_type(3, FLIT_HEAD);
        out_ready = 1;
        @(posedge clk);
        #1;
        check("10.6: Port 3 locked output before stall reset", output_locked === 1'b1 && locked_owner === 3'd3);

        // Apply downstream backpressure mid-packet
        set_flit_type(3, FLIT_BODY);
        out_ready = 0;
        repeat (3) @(posedge clk);
        #1;
        check("10.7: Locked while stalled before reset", output_locked === 1'b1 && out_ready === 1'b0);

        // Assert reset during stall
        rst_n = 0;
        @(posedge clk);
        #1;
        check("10.8: Reset clears lock even while out_ready is 0", output_locked === 1'b0);
        check("10.9: Reset forces grant_valid and out_valid to 0 while stalled", grant_valid === 1'b0 && out_valid === 1'b0);
        rst_n = 1;
        req = '0;
        out_ready = 1;
        @(posedge clk);

        // 10C: Reset under active watchdog alert (hang_alert == 1, out_ready == 0)
        req = 5'b00001;
        set_flit_type(0, FLIT_HEAD);
        @(posedge clk); // Lock Port 0
        set_flit_type(0, FLIT_BODY);
        out_ready = 0;  // Stall downstream permanently to trigger watchdog
        repeat (10000) @(posedge clk);
        #1;
        check("10.10: hang_alert active before reset", hang_alert === 1'b1 && output_locked === 1'b1);

        // Assert reset while watchdog alert is active and out_ready is 0
        rst_n = 0;
        @(posedge clk);
        #1;
        check("10.11: Reset synchronously clears hang_alert", hang_alert === 1'b0);
        check("10.12: Reset synchronously clears hang_timer to 0", dut_default.hang_timer === '0);
        check("10.13: Reset synchronously clears output_locked under watchdog alert", output_locked === 1'b0);
        rst_n = 1;
        req = '0;
        out_ready = 1;
        @(posedge clk);

        // 10D: Verify clean subsequent arbitration after reset
        // Contention between Port 2 and Port 4: Port 2 must win (priority_ptr reset to 0)
        req = 5'b10100; // Ports 2 and 4
        set_flit_type(2, FLIT_HEAD);
        set_flit_type(4, FLIT_HEAD);
        #1;
        check("10.14: Priority pointer reset to 0; Port 2 wins over Port 4", grant_idx === 3'd2);
        @(posedge clk);
        #1;
        check("10.15: Port 2 lock acquired cleanly after reset sequence", output_locked === 1'b1 && locked_owner === 3'd2);
        set_flit_type(2, FLIT_TAIL);
        @(posedge clk);
        req = '0;
        @(posedge clk);

        // ----------------------------------------------------------------------
        // Test 11: Exhaustive Packet Length Encoder Verification (1 to 16)
        // ----------------------------------------------------------------------
        $display("--- 11. Exhaustive Packet Length Encoder Verification ---");
        for (int l = 1; l <= 16; l++) begin
            logic [3:0] wire_enc;
            logic [4:0] dec_len;
            wire_enc = encode_pkt_len(5'(l));
            dec_len  = decode_pkt_len(wire_enc);
            check($sformatf("11.1: Length %0d wire encoding is %0d", l, wire_enc), wire_enc === 4'(l - 1));
            check($sformatf("11.2: Length %0d decode roundtrip matches", l), dec_len === 5'(l));
        end

        // Boundaries
        check("11.3: L=1 encoded as 4'd0", encode_pkt_len(5'd1) === 4'd0);
        check("11.4: L=16 encoded as 4'd15 without underflow", encode_pkt_len(5'd16) === 4'd15);
        check("11.5: L=0 clamps safely to 4'd0", encode_pkt_len(5'd0) === 4'd0);

        // ----------------------------------------------------------------------
        // Test Summary & Exit Code
        // ----------------------------------------------------------------------
        $display("==================================================");
        $display(" tb_output_reservation_ctrl: Total=%0d, Pass=%0d, Fail=%0d",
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
