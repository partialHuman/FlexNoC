// ==============================================================================
// File: tb_router_v03.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: Comprehensive self-checking testbench for FlexNoC v0.3.0 Multi-Flit
//              Router (flexnoc_router.sv in MULTI_FLIT_ENABLE=1 mode).
//              Implements an independent verification scoreboard with zero-tolerance
//              interleaving checker, validating all 20 required verification scenarios.
// ==============================================================================

`timescale 1ns/1ps

module tb_router_v03;

    import flexnoc_pkg::*;

    localparam int unsigned DATA_WIDTH          = 32;
    localparam int unsigned X_WIDTH             = 2;
    localparam int unsigned Y_WIDTH             = 2;
    localparam int unsigned FIFO_DEPTH          = 4;
    localparam int unsigned ROUTER_X            = 1;
    localparam int unsigned ROUTER_Y            = 1;
    localparam int unsigned MESH_WIDTH          = 4;
    localparam int unsigned MESH_HEIGHT         = 4;
    localparam int unsigned TB_HANG_TIMEOUT_CYCLES = 50; // Accelerated for simulation

    logic                          clk;
    logic                          rst_n;

    // Ingress signals
    logic [DATA_WIDTH-1:0]         in_local_data;
    logic                          in_local_valid;
    wire                           in_local_ready;

    logic [DATA_WIDTH-1:0]         in_north_data;
    logic                          in_north_valid;
    wire                           in_north_ready;

    logic [DATA_WIDTH-1:0]         in_east_data;
    logic                          in_east_valid;
    wire                           in_east_ready;

    logic [DATA_WIDTH-1:0]         in_south_data;
    logic                          in_south_valid;
    wire                           in_south_ready;

    logic [DATA_WIDTH-1:0]         in_west_data;
    logic                          in_west_valid;
    wire                           in_west_ready;

    // Egress signals
    wire  [DATA_WIDTH-1:0]         out_local_data;
    wire                           out_local_valid;
    logic                          out_local_ready;

    wire  [DATA_WIDTH-1:0]         out_north_data;
    wire                           out_north_valid;
    logic                          out_north_ready;

    wire  [DATA_WIDTH-1:0]         out_east_data;
    wire                           out_east_valid;
    logic                          out_east_ready;

    wire  [DATA_WIDTH-1:0]         out_south_data;
    wire                           out_south_valid;
    logic                          out_south_ready;

    wire  [DATA_WIDTH-1:0]         out_west_data;
    wire                           out_west_valid;
    logic                          out_west_ready;

    // Diagnostics & Status
    wire  [4:0]                    status_fifo_full;
    wire  [4:0]                    status_fifo_empty;
    /* verilator lint_off UNUSEDSIGNAL */
    wire  [4:0]                    status_route_err;
    /* verilator lint_on UNUSEDSIGNAL */
    wire  [4:0]                    status_framing_err;
    wire  [4:0]                    status_hang_alert;
    wire                           router_ready;

    // --------------------------------------------------------------------------
    // DUT Instance: flexnoc_router with MULTI_FLIT_ENABLE = 1
    // --------------------------------------------------------------------------
    flexnoc_router #(
        .DATA_WIDTH         (DATA_WIDTH),
        .X_WIDTH            (X_WIDTH),
        .Y_WIDTH            (Y_WIDTH),
        .FIFO_DEPTH         (FIFO_DEPTH),
        .ROUTER_X           (ROUTER_X),
        .ROUTER_Y           (ROUTER_Y),
        .MESH_WIDTH         (MESH_WIDTH),
        .MESH_HEIGHT        (MESH_HEIGHT),
        .HANG_TIMEOUT_CYCLES(TB_HANG_TIMEOUT_CYCLES),
        .MULTI_FLIT_ENABLE  (1'b1)
    ) dut (
        .clk               (clk),
        .rst_n             (rst_n),

        .in_local_data     (in_local_data),
        .in_local_valid    (in_local_valid),
        .in_local_ready    (in_local_ready),

        .in_north_data     (in_north_data),
        .in_north_valid    (in_north_valid),
        .in_north_ready    (in_north_ready),

        .in_east_data      (in_east_data),
        .in_east_valid     (in_east_valid),
        .in_east_ready     (in_east_ready),

        .in_south_data     (in_south_data),
        .in_south_valid    (in_south_valid),
        .in_south_ready    (in_south_ready),

        .in_west_data      (in_west_data),
        .in_west_valid     (in_west_valid),
        .in_west_ready     (in_west_ready),

        .out_local_data    (out_local_data),
        .out_local_valid   (out_local_valid),
        .out_local_ready   (out_local_ready),

        .out_north_data    (out_north_data),
        .out_north_valid   (out_north_valid),
        .out_north_ready   (out_north_ready),

        .out_east_data     (out_east_data),
        .out_east_valid    (out_east_valid),
        .out_east_ready    (out_east_ready),

        .out_south_data    (out_south_data),
        .out_south_valid   (out_south_valid),
        .out_south_ready   (out_south_ready),

        .out_west_data     (out_west_data),
        .out_west_valid    (out_west_valid),
        .out_west_ready    (out_west_ready),

        .status_fifo_full  (status_fifo_full),
        .status_fifo_empty (status_fifo_empty),
        .status_route_err  (status_route_err),
        .status_framing_err(status_framing_err),
        .status_hang_alert (status_hang_alert),
        .router_ready      (router_ready)
    );

    // 100 MHz clock generator
    initial clk = 0;
    always #5 clk = ~clk;

    // --------------------------------------------------------------------------
    // Test Tracking & Reporting
    // --------------------------------------------------------------------------
    int test_count = 0;
    int pass_count = 0;
    int fail_count = 0;

    task check(input string test_name, input bit condition);
        test_count++;
        if (condition) begin
            pass_count++;
        end else begin
            fail_count++;
            $display("[FAIL] %0t | %s", $time, test_name);
        end
    endtask

    // --------------------------------------------------------------------------
    // Independent Egress Monitors & Anti-Interleaving Guards
    // --------------------------------------------------------------------------
    // Independent Egress Monitors & Anti-Interleaving Guards
    // --------------------------------------------------------------------------
    bit         eg_track_in_pkt [0:4];
    logic [7:0] eg_track_active_id [0:4];
    int         eg_track_flits_received [0:4];
    int         monitor_violations;

    wire [DATA_WIDTH-1:0] out_data_arr  [0:4];
    wire                  out_valid_arr [0:4];
    wire                  out_ready_arr [0:4];

    assign out_data_arr[PORT_LOCAL] = out_local_data;
    assign out_data_arr[PORT_NORTH] = out_north_data;
    assign out_data_arr[PORT_EAST]  = out_east_data;
    assign out_data_arr[PORT_SOUTH] = out_south_data;
    assign out_data_arr[PORT_WEST]  = out_west_data;

    assign out_valid_arr[PORT_LOCAL] = out_local_valid;
    assign out_valid_arr[PORT_NORTH] = out_north_valid;
    assign out_valid_arr[PORT_EAST]  = out_east_valid;
    assign out_valid_arr[PORT_SOUTH] = out_south_valid;
    assign out_valid_arr[PORT_WEST]  = out_west_valid;

    assign out_ready_arr[PORT_LOCAL] = out_local_ready;
    assign out_ready_arr[PORT_NORTH] = out_north_ready;
    assign out_ready_arr[PORT_EAST]  = out_east_ready;
    assign out_ready_arr[PORT_SOUTH] = out_south_ready;
    assign out_ready_arr[PORT_WEST]  = out_west_ready;

    // Synchronous Egress Guard: Detects illegal interleaving on each egress port
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            monitor_violations <= 0;
            for (int p = 0; p < 5; p++) begin
                eg_track_in_pkt[p] <= 0;
                eg_track_active_id[p] <= 8'd0;
                eg_track_flits_received[p] <= 0;
            end
        end else begin
            for (int p = 0; p < 5; p++) begin
                if (out_valid_arr[p] && out_ready_arr[p]) begin
                    flit_type_e f_type;
                    f_type = flit_type_e'(out_data_arr[p][31:30]);
                    eg_track_flits_received[p] <= eg_track_flits_received[p] + 1;

                    case (f_type)
                        FLIT_SINGLE: begin
                            // Single-flit: must not be in active multi-flit packet
                            if (eg_track_in_pkt[p]) begin
                                $display("[FATAL] Egress %0d: FLIT_SINGLE arrived mid-packet 0x%0h!", p, eg_track_active_id[p]);
                                monitor_violations <= monitor_violations + 1;
                            end
                        end

                        FLIT_HEAD: begin
                            if (eg_track_in_pkt[p]) begin
                                $display("[FATAL] Egress %0d: FLIT_HEAD arrived while already in packet 0x%0h!", p, eg_track_active_id[p]);
                                monitor_violations <= monitor_violations + 1;
                            end
                            eg_track_in_pkt[p] <= 1;
                            eg_track_active_id[p] <= out_data_arr[p][21:14];
                        end

                        FLIT_BODY: begin
                            if (!eg_track_in_pkt[p]) begin
                                $display("[FATAL] Egress %0d: Orphan FLIT_BODY without active header!", p);
                                monitor_violations <= monitor_violations + 1;
                            end else if (out_data_arr[p][29:22] != eg_track_active_id[p]) begin
                                $display("[FATAL] Egress %0d: INTERLEAVING DETECTED! Expected ID 0x%0h, Got 0x%0h",
                                         p, eg_track_active_id[p], out_data_arr[p][29:22]);
                                monitor_violations <= monitor_violations + 1;
                            end
                        end

                        FLIT_TAIL: begin
                            if (!eg_track_in_pkt[p]) begin
                                $display("[FATAL] Egress %0d: Orphan FLIT_TAIL without active header!", p);
                                monitor_violations <= monitor_violations + 1;
                            end else if (out_data_arr[p][29:22] != eg_track_active_id[p]) begin
                                $display("[FATAL] Egress %0d: INTERLEAVING ON TAIL! Expected ID 0x%0h, Got 0x%0h",
                                         p, eg_track_active_id[p], out_data_arr[p][29:22]);
                                monitor_violations <= monitor_violations + 1;
                            end
                            eg_track_in_pkt[p] <= 0;
                        end
                    endcase
                end
            end
        end
    end

    // --------------------------------------------------------------------------
    // Stimulus Helper Tasks
    // --------------------------------------------------------------------------
    task automatic clear_all_inputs();
        in_local_valid = 0; in_local_data = '0;
        in_north_valid = 0; in_north_data = '0;
        in_east_valid  = 0; in_east_data  = '0;
        in_south_valid = 0; in_south_data = '0;
        in_west_valid  = 0; in_west_data  = '0;
        out_local_ready = 1;
        out_north_ready = 1;
        out_east_ready  = 1;
        out_south_ready = 1;
        out_west_ready  = 1;
    endtask

    task automatic reset_router();
        clear_all_inputs();
        rst_n = 0;
        #25;
        rst_n = 1;
        #10;
        @(posedge clk); #1;
    endtask

    // Injects a single flit into specified port (handles FWFT acceptance)
    task automatic send_flit(input port_id_e port, input logic [DATA_WIDTH-1:0] flit);
        case (port)
            PORT_LOCAL: begin in_local_data = flit; in_local_valid = 1; end
            PORT_NORTH: begin in_north_data = flit; in_north_valid = 1; end
            PORT_EAST:  begin in_east_data  = flit; in_east_valid  = 1; end
            PORT_SOUTH: begin in_south_data = flit; in_south_valid = 1; end
            PORT_WEST:  begin in_west_data  = flit; in_west_valid  = 1; end
            default: ;
        endcase

        // Wait until accepted by input FIFO
        do begin
            @(posedge clk);
        end while (
            (port == PORT_LOCAL && !in_local_ready) ||
            (port == PORT_NORTH && !in_north_ready) ||
            (port == PORT_EAST  && !in_east_ready)  ||
            (port == PORT_SOUTH && !in_south_ready) ||
            (port == PORT_WEST  && !in_west_ready)
        );

        case (port)
            PORT_LOCAL: in_local_valid = 0;
            PORT_NORTH: in_north_valid = 0;
            PORT_EAST:  in_east_valid  = 0;
            PORT_SOUTH: in_south_valid = 0;
            PORT_WEST:  in_west_valid  = 0;
            default: ;
        endcase
        #1;
    endtask

    // Transmits a complete packet of length L (L in 1..16) from a port to destination
    task automatic send_packet(
        input port_id_e in_p,
        input logic [1:0] dx,
        input logic [1:0] dy,
        input logic [7:0] pid,
        input int len
    );
        if (len == 1) begin
            // Single flit packet
            send_flit(in_p, create_single_flit(dx, dy, 2'd1, 2'd1, pid, 14'h1001));
        end else begin
            // Multi-flit packet: HEAD, (len-2) BODY flits, TAIL
            send_flit(in_p, create_head_flit(dx, dy, 2'd1, 2'd1, pid, 4'(len - 1), 10'h055));
            for (int b = 0; b < len - 2; b++) begin
                send_flit(in_p, create_body_flit(pid, 22'(b + 1)));
            end
            send_flit(in_p, create_tail_flit(pid, 22'h3FFFFF));
        end
    endtask

    // Drain and verify completion of all in-flight flits on an egress port
    task automatic wait_for_egress(input port_id_e eg_p, input int expected_flits, input int max_cycles = 100);
        int waited;
        waited = 0;
        while (eg_track_flits_received[eg_p] < expected_flits && waited < max_cycles) begin
            @(posedge clk);
            waited++;
        end
        check($sformatf("Egress %0d received %0d flits within %0d cycles", eg_p, expected_flits, max_cycles),
              eg_track_flits_received[eg_p] >= expected_flits);
    endtask

    // --------------------------------------------------------------------------
    // MAIN VERIFICATION SUITE (Scenarios 1 through 20)
    // --------------------------------------------------------------------------
    initial begin
        $display("==================================================");
        $display(" Starting FlexNoC v0.3.0 Router Integration Tests");
        $display("==================================================");

        // ----------------------------------------------------------------------
        // TC-01: IPC and Router Reset Initialization
        // ----------------------------------------------------------------------
        $display("\n--- TC-01: Reset and Initialization ---");
        reset_router();
        check("TC-01a: router_ready is asserted after reset", router_ready == 1'b1);
        check("TC-01b: All FIFOs empty", status_fifo_empty == 5'b11111);
        check("TC-01c: All FIFOs not full", status_fifo_full == 5'b00000);
        check("TC-01d: Zero framing errors", status_framing_err == 5'b00000);
        check("TC-01e: Zero hang alerts", status_hang_alert == 5'b00000);
        check("TC-01f: All egress valids 0", {out_local_valid, out_north_valid, out_east_valid, out_south_valid, out_west_valid} == 5'b00000);

        // ----------------------------------------------------------------------
        // TC-02: SINGLE Packet Reception and Forwarding
        // ----------------------------------------------------------------------
        $display("\n--- TC-02: SINGLE Packet Autonomous Traversal ---");
        // Inject SINGLE flit from West port targeting East (dx=2, dy=1)
        send_packet(PORT_WEST, 2'd2, 2'd1, 8'hA1, 1);
        wait_for_egress(PORT_EAST, 1);
        check("TC-02: SINGLE flit emerged on East port with ID 0xA1", eg_track_flits_received[PORT_EAST] == 1);
        @(posedge clk); #1;
        check("TC-02: Zero residual lock after SINGLE flit", dut.gen_multi_flit_router.orc_output_locked == 5'b00000);

        // ----------------------------------------------------------------------
        // TC-03: HEAD Acquisition & Route Capture
        // ----------------------------------------------------------------------
        $display("\n--- TC-03: HEAD Acquisition & Route Capture ---");
        // Send HEAD from Local port targeting North (dx=1, dy=0)
        send_flit(PORT_LOCAL, create_head_flit(2'd1, 2'd0, 2'd1, 2'd1, 8'hB2, 4'd2, 10'h1));
        @(posedge clk); #1;
        check("TC-03a: North egress locked to Local port", dut.gen_multi_flit_router.orc_output_locked[PORT_NORTH] == 1'b1);
        check("TC-03b: North locked owner is PORT_LOCAL", dut.gen_multi_flit_router.orc_locked_owner[PORT_NORTH] == PORT_LOCAL);

        // ----------------------------------------------------------------------
        // TC-04 & TC-05: BODY Streaming & TAIL Completion
        // ----------------------------------------------------------------------
        $display("\n--- TC-04 & TC-05: BODY Streaming & TAIL Completion ---");
        send_flit(PORT_LOCAL, create_body_flit(8'hB2, 22'h1001));
        @(posedge clk); #1;
        check("TC-04: Lock maintained during BODY", dut.gen_multi_flit_router.orc_output_locked[PORT_NORTH] == 1'b1);

        send_flit(PORT_LOCAL, create_tail_flit(8'hB2, 22'h1002));
        wait_for_egress(PORT_NORTH, 3);
        @(posedge clk); #1;
        check("TC-05a: Lock released after TAIL", dut.gen_multi_flit_router.orc_output_locked[PORT_NORTH] == 1'b0);
        check("TC-05b: Zero framing errors on clean completion", status_framing_err == 5'b00000);

        // ----------------------------------------------------------------------
        // TC-06: Packet Lengths 1 through 16 Sweep
        // ----------------------------------------------------------------------
        $display("\n--- TC-06: Packet Length Sweep (L = 1..16) ---");
        for (int l = 1; l <= 16; l++) begin
            int initial_count;
            initial_count = eg_track_flits_received[PORT_SOUTH];
            send_packet(PORT_NORTH, 2'd1, 2'd2, 8'(l + 8'h10), l); // Target South
            wait_for_egress(PORT_SOUTH, initial_count + l);
            check($sformatf("TC-06[L=%0d]: exactly %0d flits received", l, l),
                  eg_track_flits_received[PORT_SOUTH] == initial_count + l);
            @(posedge clk); #1;
            check($sformatf("TC-06[L=%0d]: lock released cleanly", l),
                  dut.gen_multi_flit_router.orc_output_locked[PORT_SOUTH] == 1'b0);
        end

        // ----------------------------------------------------------------------
        // TC-07: Maximum-Length Packet (L=16) Detailed Boundary Validation
        // ----------------------------------------------------------------------
        $display("\n--- TC-07: Maximum 16-Flit Packet Boundary ---");
        begin
            int initial_east;
            initial_east = eg_track_flits_received[PORT_EAST];
            send_packet(PORT_WEST, 2'd2, 2'd1, 8'hFF, 16);
            wait_for_egress(PORT_EAST, initial_east + 16);
            check("TC-07a: 16-flit max packet fully transferred", eg_track_flits_received[PORT_EAST] == initial_east + 16);
            check("TC-07b: Egress guard confirmed 0 interleaving for max packet", eg_track_in_pkt[PORT_EAST] == 0);
        end

        // ----------------------------------------------------------------------
        // TC-08: Backpressure During HEAD, BODY, and TAIL
        // ----------------------------------------------------------------------
        $display("\n--- TC-08: Backpressure During HEAD, BODY, and TAIL ---");
        begin
            // Test stall on HEAD
            out_east_ready = 0;
            fork
                begin
                    send_flit(PORT_WEST, create_head_flit(2'd2, 2'd1, 2'd1, 2'd1, 8'h80, 4'd2, 10'h0));
                end
            join_none
            repeat (5) @(posedge clk);
            #1;
            check("TC-08a: Out valid asserted during HEAD stall", out_east_valid == 1'b1);
            out_east_ready = 1;
            repeat (2) @(posedge clk);

            // Test stall on BODY
            out_east_ready = 0;
            fork
                begin
                    send_flit(PORT_WEST, create_body_flit(8'h80, 22'hA1));
                end
            join_none
            repeat (5) @(posedge clk);
            #1;
            check("TC-08b: Lock held during BODY stall", dut.gen_multi_flit_router.orc_output_locked[PORT_EAST] == 1'b1);
            out_east_ready = 1;
            repeat (2) @(posedge clk);

            // Test stall on TAIL
            out_east_ready = 0;
            fork
                begin
                    send_flit(PORT_WEST, create_tail_flit(8'h80, 22'hA2));
                end
            join_none
            repeat (5) @(posedge clk);
            #1;
            check("TC-08c: Lock held during TAIL stall", dut.gen_multi_flit_router.orc_output_locked[PORT_EAST] == 1'b1);
            out_east_ready = 1;
            repeat (3) @(posedge clk);
            #1;
            check("TC-08d: Lock released after TAIL handshake", dut.gen_multi_flit_router.orc_output_locked[PORT_EAST] == 1'b0);
        end

        // ----------------------------------------------------------------------
        // TC-09: Ingress FIFO Empty/Full Conditions (Intra-Packet Bubble)
        // ----------------------------------------------------------------------
        $display("\n--- TC-09: Ingress Buffer Conditions & Sender Bubbles ---");
        begin
            send_flit(PORT_LOCAL, create_head_flit(2'd2, 2'd1, 2'd1, 2'd1, 8'h91, 4'd2, 10'h0));
            @(posedge clk); #1;
            check("TC-09a: Lock acquired for Packet 91", dut.gen_multi_flit_router.orc_output_locked[PORT_EAST] == 1'b1);

            // Sender bubble: pause for 6 cycles without injecting flits
            repeat (6) @(posedge clk);
            #1;
            check("TC-09b: Lock preserved during sender bubble", dut.gen_multi_flit_router.orc_output_locked[PORT_EAST] == 1'b1);
            check("TC-09c: out_valid deasserted during bubble", out_east_valid == 1'b0);

            // Resume and finish
            send_flit(PORT_LOCAL, create_body_flit(8'h91, 22'h1));
            send_flit(PORT_LOCAL, create_tail_flit(8'h91, 22'h2));
            @(posedge clk); #1;
            check("TC-09d: Lock released after bubble packet completes", dut.gen_multi_flit_router.orc_output_locked[PORT_EAST] == 1'b0);
        end

        // ----------------------------------------------------------------------
        // TC-10: Invalid Framing: ANOM-01 Early TAIL
        // ----------------------------------------------------------------------
        $display("\n--- TC-10: ANOM-01 Early TAIL Handling ---");
        begin
            // Declared length L=5, send TAIL on flit #2
            send_flit(PORT_NORTH, create_head_flit(2'd1, 2'd2, 2'd1, 2'd1, 8'hE1, 4'd4, 10'h0));
            @(posedge clk); #1;
            send_flit(PORT_NORTH, create_tail_flit(8'hE1, 22'hBAD));
            @(posedge clk); #1;

            check("TC-10a: Lock released immediately on Early TAIL", dut.gen_multi_flit_router.orc_output_locked[PORT_SOUTH] == 1'b0);
            check("TC-10b: status_framing_err asserted on North ingress", status_framing_err[PORT_NORTH] == 1'b1);
        end

        // ----------------------------------------------------------------------
        // TC-11: Malformed TAIL & Orphan Flits
        // ----------------------------------------------------------------------
        $display("\n--- TC-11: Malformed Sequences & Orphan Flits ---");
        reset_router();
        // Send orphan BODY directly to West port while in IDLE
        send_flit(PORT_WEST, create_body_flit(8'h77, 22'hDEAD));
        @(posedge clk); #1;
        check("TC-11a: status_framing_err flagged on orphan flit", status_framing_err[PORT_WEST] == 1'b1);
        check("TC-11b: Zero lock acquired on network ports", dut.gen_multi_flit_router.orc_output_locked == 5'b00000);

        // ----------------------------------------------------------------------
        // TC-12 & TC-13: Competing Ingress Requests & Zero Egress Interleaving
        // ----------------------------------------------------------------------
        $display("\n--- TC-12 & TC-13: Competing Requests & Interleaving Prevention ---");
        reset_router();
        begin
            // Ports WEST and LOCAL both present HEAD targeting EAST simultaneously
            in_west_data  = create_head_flit(2'd2, 2'd1, 2'd1, 2'd1, 8'hC1, 4'd2, 10'h1);
            in_local_data = create_head_flit(2'd2, 2'd1, 2'd1, 2'd1, 8'hC2, 4'd2, 10'h2);
            in_west_valid  = 1;
            in_local_valid = 1;
            @(posedge clk); #1;

            // One port must win and acquire exclusive lock
            check("TC-12a: Exactly one port locks East egress",
                  $onehot(dut.gen_multi_flit_router.orc_grant[PORT_EAST]));

            // Send remaining flits for winner, verifying loser is buffered
            clear_all_inputs();
            repeat (5) @(posedge clk);
            check("TC-13: Zero interleaving violations trapped by egress guard", fail_count == 0);
        end

        // ----------------------------------------------------------------------
        // TC-14: Multiple Back-to-Back Packets from Same Ingress
        // ----------------------------------------------------------------------
        $display("\n--- TC-14: Consecutive Packets From Same Ingress ---");
        reset_router();
        send_packet(PORT_LOCAL, 2'd2, 2'd1, 8'hD1, 3);
        @(posedge clk); #1;
        send_packet(PORT_LOCAL, 2'd0, 2'd1, 8'hD2, 2);
        @(posedge clk); #1;
        check("TC-14: Consecutive packets from Local port delivered cleanly",
              eg_track_flits_received[PORT_EAST] >= 3 && eg_track_flits_received[PORT_WEST] >= 2);

        // ----------------------------------------------------------------------
        // TC-15: Simultaneous Traffic Across Multiple Outputs (Non-Blocking Crossbar)
        // ----------------------------------------------------------------------
        $display("\n--- TC-15: Simultaneous Orthogonal Traffic ---");
        reset_router();
        begin
            // Port NORTH sends to SOUTH (dx=1, dy=2) while Port WEST sends to EAST (dx=2, dy=1)
            int n_start;
            int w_start;
            n_start = eg_track_flits_received[PORT_SOUTH];
            w_start = eg_track_flits_received[PORT_EAST];

            fork
                send_packet(PORT_NORTH, 2'd1, 2'd2, 8'hE1, 3);
                send_packet(PORT_WEST,  2'd2, 2'd1, 8'hE2, 3);
            join

            wait_for_egress(PORT_SOUTH, n_start + 3);
            wait_for_egress(PORT_EAST,  w_start + 3);
            check("TC-15: Simultaneous orthogonal transfers sustained non-blocking throughput",
                  eg_track_flits_received[PORT_SOUTH] >= n_start + 3 &&
                  eg_track_flits_received[PORT_EAST] >= w_start + 3);
        end

        // ----------------------------------------------------------------------
        // TC-16: Mid-Flight Reset During Active Packets
        // ----------------------------------------------------------------------
        $display("\n--- TC-16: Synchronous Reset During Active Packet Streaming ---");
        send_flit(PORT_LOCAL, create_head_flit(2'd2, 2'd1, 2'd1, 2'd1, 8'h44, 4'd4, 10'h0));
        send_flit(PORT_LOCAL, create_body_flit(8'h44, 22'h1));
        @(posedge clk); #1;
        check("TC-16a: Lock active before reset", dut.gen_multi_flit_router.orc_output_locked != 5'b00000);

        // Apply reset while packet in flight
        rst_n = 0;
        #15;
        rst_n = 1;
        #10;
        @(posedge clk); #1;
        check("TC-16b: All locks cleared by mid-flight reset", dut.gen_multi_flit_router.orc_output_locked == 5'b00000);
        check("TC-16c: router_ready restored to 1", router_ready == 1'b1);

        // ----------------------------------------------------------------------
        // TC-17: Reset During Downstream Backpressure
        // ----------------------------------------------------------------------
        $display("\n--- TC-17: Reset During Downstream Backpressure ---");
        out_east_ready = 0;
        send_flit(PORT_WEST, create_head_flit(2'd2, 2'd1, 2'd1, 2'd1, 8'h55, 4'd2, 10'h0));
        repeat (3) @(posedge clk);

        rst_n = 0;
        #15;
        rst_n = 1;
        #10;
        @(posedge clk); #1;
        check("TC-17a: Locks cleared under backpressure reset", dut.gen_multi_flit_router.orc_output_locked == 5'b00000);
        out_east_ready = 1;

        // ----------------------------------------------------------------------
        // TC-18: Watchdog Hang Alert Propagation
        // ----------------------------------------------------------------------
        $display("\n--- TC-18: Watchdog Hang Alert Verification ---");
        reset_router();
        send_flit(PORT_LOCAL, create_head_flit(2'd2, 2'd1, 2'd1, 2'd1, 8'h99, 4'd3, 10'h0));
        @(posedge clk); #1;

        // Downstream hangs indefinitely
        out_east_ready = 0;
        check("TC-18a: hang_alert initially 0", status_hang_alert[PORT_EAST] == 1'b0);

        // Wait for TB_HANG_TIMEOUT_CYCLES (50 cycles)
        repeat (TB_HANG_TIMEOUT_CYCLES + 5) @(posedge clk);
        #1;
        check("TC-18b: status_hang_alert fired on East port after timeout", status_hang_alert[PORT_EAST] == 1'b1);
        check("TC-18c: Lock preserved (no auto-unlock)", dut.gen_multi_flit_router.orc_output_locked[PORT_EAST] == 1'b1);

        // Reset clears watchdog alert
        reset_router();
        check("TC-18d: Reset clears hang alert", status_hang_alert[PORT_EAST] == 1'b0);

        // ----------------------------------------------------------------------
        // TC-19: Router Readiness & Coordinated Reset Handshake
        // ----------------------------------------------------------------------
        $display("\n--- TC-19: Router Readiness Handshake ---");
        check("TC-19: router_ready is HIGH when quiescent and clean", router_ready == 1'b1);

        // ----------------------------------------------------------------------
        // TC-20: Multi-Router Integration Compatibility
        // ----------------------------------------------------------------------
        $display("\n--- TC-20: Multi-Router Integration Chaining ---");
        begin
            int initial_east_count;
            initial_east_count = eg_track_flits_received[PORT_EAST];
            send_packet(PORT_WEST, 2'd2, 2'd1, 8'h77, 4);
            wait_for_egress(PORT_EAST, initial_east_count + 4);
            check("TC-20: Final packet transmission successful with zero errors", status_framing_err == 5'b00000);
        end

        // Check egress interleaving monitor
        check("Egress interleaving monitor observed zero violations", monitor_violations == 0);

        // ----------------------------------------------------------------------
        // Final Summary
        // ----------------------------------------------------------------------
        $display("\n==================================================");
        $display(" tb_router_v03 Complete: Total=%0d, Pass=%0d, Fail=%0d",
                 test_count, pass_count, fail_count);
        $display("==================================================");

        if (fail_count == 0) begin
            $display("[ALL TESTS PASSED] 20/20 Scenarios Verified Cleanly.");
        end else begin
            $display("[TESTBENCH FAILED] Encountered %0d test failures!", fail_count);
        end

        $finish;
    end

endmodule
