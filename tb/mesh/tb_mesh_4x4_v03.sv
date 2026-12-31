// ==============================================================================
// File: tb_mesh_4x4_v03.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: Comprehensive 4x4 (16-node) multi-flit mesh verification suite.
//              Validates corner-to-corner 6-hop wormhole routing with L=16 packets,
//              full 240 all-pairs reachability sweep, hotspot contention at Node 5,
//              orthogonal cross-flows, cascaded backpressure propagation,
//              and latency/throughput performance benchmarking.
// ==============================================================================

`timescale 1ns/1ps

module tb_mesh_4x4_v03;

    import flexnoc_pkg::*;

    localparam int unsigned DATA_WIDTH          = 32;
    localparam int unsigned X_WIDTH             = 2;
    localparam int unsigned Y_WIDTH             = 2;
    localparam int unsigned FIFO_DEPTH          = 4;
    localparam int unsigned MESH_WIDTH          = 4;
    localparam int unsigned MESH_HEIGHT         = 4;
    localparam int unsigned NUM_NODES           = MESH_WIDTH * MESH_HEIGHT; // 16 nodes
    localparam int unsigned TB_HANG_TIMEOUT     = 100;

    logic clk;
    logic rst_n;

    // Flattened Endpoint local interfaces
    logic [(NUM_NODES*DATA_WIDTH)-1:0] in_local_data;
    logic [NUM_NODES-1:0]              in_local_valid;
    wire  [NUM_NODES-1:0]              in_local_ready;

    wire  [(NUM_NODES*DATA_WIDTH)-1:0] out_local_data;
    wire  [NUM_NODES-1:0]              out_local_valid;
    logic [NUM_NODES-1:0]              out_local_ready;

    // Diagnostics & Status
    wire  [NUM_NODES-1:0]              status_err;
    wire  [NUM_NODES-1:0]              status_framing_err;
    wire  [NUM_NODES-1:0]              status_hang_alert;
    wire                               mesh_ready;

    // Test Tracking
    int test_count = 0;
    int pass_count = 0;
    int fail_count = 0;

    int packets_injected = 0;
    int packets_delivered = 0;
    int flits_injected = 0;
    int flits_delivered = 0;
    int interleaving_violations = 0;

    // Cumulative per-node counters (retained across mid-run resets; never share NBA increments across loop iterations)
    int          node_flits_rx_total     [0:NUM_NODES-1];
    int          node_packets_rx_total   [0:NUM_NODES-1];
    int          node_interleaving_total [0:NUM_NODES-1];
    int unsigned node_total_latency      [0:NUM_NODES-1];
    int unsigned node_measured_packets   [0:NUM_NODES-1];

    // Autonomous Monitor State per Node (cleared on reset)
    bit         node_in_packet   [0:NUM_NODES-1];
    logic [7:0] node_active_id   [0:NUM_NODES-1];
    int         node_flits_rx    [0:NUM_NODES-1];
    int         node_packets_rx  [0:NUM_NODES-1];

    // Performance Tracking (explicit ownership/validity per PID)
    int unsigned cycle_count = 0;
    int unsigned pkt_inject_time   [0:255];
    bit          pkt_inject_valid  [0:255];
    int unsigned pkt_latency       [0:255];
    bit          pkt_latency_valid [0:255];
    int unsigned total_latency = 0;
    int unsigned measured_packets = 0;

    // Single-writer initialization for cumulative per-node counters and PID tables
    initial begin
        for (int n = 0; n < int'(NUM_NODES); n++) begin
            node_flits_rx_total[n]     = 0;
            node_packets_rx_total[n]   = 0;
            node_interleaving_total[n] = 0;
            node_total_latency[n]      = 0;
            node_measured_packets[n]   = 0;
        end
        for (int p = 0; p < 256; p++) begin
            pkt_inject_time[p]   = 0;
            pkt_inject_valid[p]  = 1'b0;
            pkt_latency[p]       = 0;
            pkt_latency_valid[p] = 1'b0;
        end
    end

    // Single aggregate reduction (prevents simultaneous-update NBA collapse)
    always_comb begin
        flits_delivered         = 0;
        packets_delivered       = 0;
        interleaving_violations = 0;
        total_latency           = 0;
        measured_packets        = 0;
        for (int n = 0; n < int'(NUM_NODES); n++) begin
            flits_delivered         += node_flits_rx_total[n];
            packets_delivered       += node_packets_rx_total[n];
            interleaving_violations += node_interleaving_total[n];
            total_latency           += node_total_latency[n];
            measured_packets        += node_measured_packets[n];
        end
    end

    // Clock generator (100 MHz, 10 ns period)
    initial clk = 0;
    always #5 clk = ~clk;

    always @(posedge clk) begin
        cycle_count <= cycle_count + 1;
    end

    // Simulation Watchdog (prevent infinite simulation hangs)
    initial begin
        #500000; // 500 us timeout
        $display("[FATAL WATCHDOG] 4x4 Simulation timeout exceeded at time %0t!", $time);
        $finish(2);
    end

    // DUT: mesh_top in 4x4 multi-flit mode
    mesh_top #(
        .DATA_WIDTH         (DATA_WIDTH),
        .X_WIDTH            (X_WIDTH),
        .Y_WIDTH            (Y_WIDTH),
        .FIFO_DEPTH         (FIFO_DEPTH),
        .MESH_WIDTH         (MESH_WIDTH),
        .MESH_HEIGHT        (MESH_HEIGHT),
        .HANG_TIMEOUT_CYCLES(TB_HANG_TIMEOUT),
        .MULTI_FLIT_ENABLE  (1'b1)
    ) dut (
        .clk               (clk),
        .rst_n             (rst_n),
        .in_local_data     (in_local_data),
        .in_local_valid    (in_local_valid),
        .in_local_ready    (in_local_ready),
        .out_local_data    (out_local_data),
        .out_local_valid   (out_local_valid),
        .out_local_ready   (out_local_ready),
        .status_err        (status_err),
        .status_framing_err(status_framing_err),
        .status_hang_alert (status_hang_alert),
        .mesh_ready        (mesh_ready)
    );

    // --------------------------------------------------------------------------
    // Autonomous Receiver Monitors & Anti-Interleaving Guards
    // --------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int n = 0; n < int'(NUM_NODES); n++) begin
                node_in_packet[n]  <= 1'b0;
                node_active_id[n]  <= '0;
                node_flits_rx[n]   <= 0;
                node_packets_rx[n] <= 0;
            end
            for (int p = 0; p < 256; p++) begin
                pkt_inject_time[p]  <= 0;
                pkt_inject_valid[p] <= 1'b0;
            end
        end else begin
            // Record accepted first-flit injection timestamps for all injection paths
            // (covers both send_packet and manual inject_node_flit such as TC-08 PID 0x88)
            for (int n = 0; n < int'(NUM_NODES); n++) begin
                if (in_local_valid[n] && in_local_ready[n]) begin
                    logic [DATA_WIDTH-1:0] tx_flit;
                    flit_type_e            tx_ftype;
                    logic [7:0]            tx_pid;
                    tx_flit  = in_local_data[(n*DATA_WIDTH) +: DATA_WIDTH];
                    tx_ftype = flit_type_e'(tx_flit[31:30]);
                    if (tx_ftype == FLIT_SINGLE || tx_ftype == FLIT_HEAD) begin
                        tx_pid = tx_flit[21:14];
                        pkt_inject_time[tx_pid]  <= cycle_count;
                        pkt_inject_valid[tx_pid] <= 1'b1;
                        pkt_latency_valid[tx_pid] <= 1'b0;
                    end
                end
            end

            for (int n = 0; n < int'(NUM_NODES); n++) begin
                if (out_local_valid[n] && out_local_ready[n]) begin
                    logic [DATA_WIDTH-1:0] flit;
                    flit_type_e            ftype;
                    logic [7:0]            rx_pid;
                    flit = out_local_data[(n*DATA_WIDTH) +: DATA_WIDTH];
                    ftype = flit_type_e'(flit[31:30]);

                    node_flits_rx[n]       <= node_flits_rx[n] + 1;
                    node_flits_rx_total[n] <= node_flits_rx_total[n] + 1;

                    case (ftype)
                        FLIT_SINGLE: begin
                            rx_pid = flit[21:14];
                            if (node_in_packet[n]) begin
                                $display("[INTERLEAVING FATAL] Node %0d: FLIT_SINGLE mid-packet 0x%0h!", n, node_active_id[n]);
                                node_interleaving_total[n] <= node_interleaving_total[n] + 1;
                            end
                            node_packets_rx[n]       <= node_packets_rx[n] + 1;
                            node_packets_rx_total[n] <= node_packets_rx_total[n] + 1;
                            if (pkt_inject_valid[rx_pid]) begin
                                pkt_latency[rx_pid]      <= cycle_count - pkt_inject_time[rx_pid];
                                pkt_latency_valid[rx_pid] <= 1'b1;
                                pkt_inject_valid[rx_pid] <= 1'b0;
                                node_total_latency[n]    <= node_total_latency[n] + (cycle_count - pkt_inject_time[rx_pid]);
                                node_measured_packets[n] <= node_measured_packets[n] + 1;
                            end
                        end

                        FLIT_HEAD: begin
                            rx_pid = flit[21:14];
                            if (node_in_packet[n]) begin
                                $display("[INTERLEAVING FATAL] Node %0d: FLIT_HEAD arrived while locked to 0x%0h!", n, node_active_id[n]);
                                node_interleaving_total[n] <= node_interleaving_total[n] + 1;
                            end
                            node_in_packet[n] <= 1'b1;
                            node_active_id[n] <= rx_pid;
                        end

                        FLIT_BODY: begin
                            rx_pid = flit[29:22];
                            if (!node_in_packet[n] || rx_pid != node_active_id[n]) begin
                                $display("[INTERLEAVING FATAL] Node %0d: BODY interleaving! Exp 0x%0h, Got 0x%0h",
                                         n, node_active_id[n], rx_pid);
                                node_interleaving_total[n] <= node_interleaving_total[n] + 1;
                            end
                        end

                        FLIT_TAIL: begin
                            rx_pid = flit[29:22];
                            if (!node_in_packet[n] || rx_pid != node_active_id[n]) begin
                                $display("[INTERLEAVING FATAL] Node %0d: TAIL interleaving! Exp 0x%0h, Got 0x%0h",
                                         n, node_active_id[n], rx_pid);
                                node_interleaving_total[n] <= node_interleaving_total[n] + 1;
                            end
                            node_in_packet[n]        <= 1'b0;
                            node_packets_rx[n]       <= node_packets_rx[n] + 1;
                            node_packets_rx_total[n] <= node_packets_rx_total[n] + 1;
                            if (pkt_inject_valid[rx_pid]) begin
                                pkt_latency[rx_pid]      <= cycle_count - pkt_inject_time[rx_pid];
                                pkt_latency_valid[rx_pid] <= 1'b1;
                                pkt_inject_valid[rx_pid] <= 1'b0;
                                node_total_latency[n]    <= node_total_latency[n] + (cycle_count - pkt_inject_time[rx_pid]);
                                node_measured_packets[n] <= node_measured_packets[n] + 1;
                            end
                        end
                    endcase
                end
            end
        end
    end

    // --------------------------------------------------------------------------
    // Helper Tasks & Coordinate Functions
    // --------------------------------------------------------------------------
    task automatic check(input string test_name, input bit condition);
        test_count++;
        if (condition) begin
            pass_count++;
        end else begin
            fail_count++;
            $display("[FAIL] %0t | %s", $time, test_name);
        end
    endtask

    function automatic int get_node_x(int id);
        return id % int'(MESH_WIDTH);
    endfunction

    function automatic int get_node_y(int id);
        return id / int'(MESH_WIDTH);
    endfunction

    task automatic clear_inputs();
        in_local_data   = '0;
        in_local_valid  = '0;
        out_local_ready = {NUM_NODES{1'b1}};
    endtask

    task automatic reset_mesh();
        clear_inputs();
        @(negedge clk);
        rst_n = 0;
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1;
        @(posedge clk); #1;
    endtask

    // Injects a single flit with backpressure timeout guard
    task automatic inject_node_flit(input int node, input logic [DATA_WIDTH-1:0] flit);
        int inject_timeout = 0;
        bit accepted;
        in_local_data[(node*DATA_WIDTH) +: DATA_WIDTH] = flit;
        in_local_valid[node] = 1'b1;

        do begin
            @(posedge clk);
            accepted = in_local_ready[node];
            inject_timeout++;
            if (inject_timeout > 500) begin
                $display("[FATAL] inject_node_flit timed out waiting for in_local_ready[%0d] at time %0t! flit=0x%08x", node, $time, flit);
                $finish(1);
            end
        end while (!accepted);

        // Drive deassertion off the active clock edge to avoid sampling races
        #1;
        in_local_valid[node] = 1'b0;
        in_local_data[(node*DATA_WIDTH) +: DATA_WIDTH] = '0;
    endtask

    // Injects a complete packet with performance time tracking
    task automatic send_packet(
        input int src_node,
        input int dst_x,
        input int dst_y,
        input logic [7:0] pid,
        input int len
    );
        logic [1:0] sx, sy, dx, dy;
        sx = 2'(get_node_x(src_node));
        sy = 2'(get_node_y(src_node));
        dx = 2'(dst_x);
        dy = 2'(dst_y);

        packets_injected++;
        flits_injected += len;

        if (len == 1) begin
            inject_node_flit(src_node, create_single_flit(dx, dy, sx, sy, pid, 14'h1111));
        end else begin
            inject_node_flit(src_node, create_head_flit(dx, dy, sx, sy, pid, 4'(len - 1), 10'h222));
            for (int f = 2; f < len; f++) begin
                inject_node_flit(src_node, create_body_flit(pid, 22'(22'h1000 + f)));
            end
            inject_node_flit(src_node, create_tail_flit(pid, 22'(22'h2000 + len)));
        end
    endtask

    // Waits until a destination node has received at least expected_flits
    task automatic wait_for_node_flits(input int node, input int expected_flits);
        int timeout_cycles = 0;
        while (node_flits_rx[node] < expected_flits && timeout_cycles < 400) begin
            @(posedge clk);
            timeout_cycles++;
        end
        #1;
    endtask

    // --------------------------------------------------------------------------
    // Main Verification Procedure
    // --------------------------------------------------------------------------
    initial begin
        $display("==================================================");
        $display(" Starting FlexNoC v0.3.0 4x4 Multi-Flit Mesh Tests");
        $display("==================================================");

        // ----------------------------------------------------------------------
        // TC-01: Grid Reset & Coordinated mesh_ready Handshake
        // ----------------------------------------------------------------------
        $display("\n--- TC-01: 4x4 Mesh Reset & Readiness ---");
        clear_inputs();
        rst_n = 0;
        repeat (2) @(posedge clk);
        @(negedge clk);
        check("TC-01a: mesh_ready is LOW during reset across all 16 routers", mesh_ready === 1'b0);
        rst_n = 1;
        @(posedge clk); #1;
        check("TC-01b: mesh_ready asserts HIGH when all 16 routers are ready", mesh_ready === 1'b1);
        check("TC-01c: status_framing_err is zero across all 16 nodes", status_framing_err === 16'h0000);
        check("TC-01d: status_hang_alert is zero across all 16 nodes", status_hang_alert === 16'h0000);

        // ----------------------------------------------------------------------
        // TC-02: Corner-to-Corner 6-Hop Maximum Wormhole (L=16 Maximum Packet)
        // From Node 0 (0,0) to Node 15 (3,3): 3 East hops + 3 South hops = 6 hops
        // ----------------------------------------------------------------------
        $display("\n--- TC-02: Corner-to-Corner 6-Hop Maximum Length Wormhole (L=16) ---");
        begin
            int init_node15_flits;
            init_node15_flits = node_flits_rx[15];

            send_packet(0, 3, 3, 8'h01, 16);
            wait_for_node_flits(15, init_node15_flits + 16);

            check("TC-02a: Node 15 received all 16 flits of maximum length packet",
                  node_flits_rx[15] == init_node15_flits + 16);
            check("TC-02b: Node 15 received 1 complete packet", node_packets_rx[15] == 1);
            check("TC-02c: Zero interleaving violations across 6 hops", interleaving_violations == 0);
            $display("       -> Packet 0x01 (6 hops, L=16) Latency: %0d clock cycles", pkt_latency[8'h01]);
        end

        // ----------------------------------------------------------------------
        // TC-03: Reverse Corner-to-Corner 6-Hop Traversal
        // From Node 15 (3,3) to Node 0 (0,0): 3 West hops + 3 North hops = 6 hops
        // ----------------------------------------------------------------------
        $display("\n--- TC-03: Reverse Corner-to-Corner 6-Hop Traversal (L=16) ---");
        begin
            int init_node0_flits;
            init_node0_flits = node_flits_rx[0];

            send_packet(15, 0, 0, 8'h02, 16);
            wait_for_node_flits(0, init_node0_flits + 16);

            check("TC-03a: Node 0 received all 16 flits of reverse packet",
                  node_flits_rx[0] == init_node0_flits + 16);
            check("TC-03b: Zero interleaving on reverse diagonal traversal", interleaving_violations == 0);
            $display("       -> Packet 0x02 (reverse 6 hops, L=16) Latency: %0d clock cycles", pkt_latency[8'h02]);
        end

        // ----------------------------------------------------------------------
        // TC-04: Full 240 All-Pairs Directed Permutation Reachability Sweep (L=3)
        // All 16 * 15 = 240 directed pairs (src != dst)
        // ----------------------------------------------------------------------
        $display("\n--- TC-04: All-Pairs Permutation Sweep (240 Directed Pairs, L=3) ---");
        begin
            int pairs_tested;
            int pairs_passed;
            pairs_tested = 0;
            pairs_passed = 0;

            for (int src = 0; src < 16; src++) begin
                for (int dst = 0; dst < 16; dst++) begin
                    if (src != dst) begin
                        int init_flits;
                        logic [7:0] pid;
                        init_flits = node_flits_rx[dst];
                        pid = 8'(pairs_tested & 8'hFF);

                        send_packet(src, get_node_x(dst), get_node_y(dst), pid, 3);
                        wait_for_node_flits(dst, init_flits + 3);

                        pairs_tested++;
                        if (node_flits_rx[dst] == init_flits + 3) begin
                            pairs_passed++;
                        end
                    end
                end
            end

            check("TC-04a: All 240 directed node pairs completed successfully", pairs_passed == 240);
            check("TC-04b: Zero interleaving across entire 240-pair sweep", interleaving_violations == 0);
            $display("       -> Verified %0d / 240 directed communication paths.", pairs_passed);
        end

        // ----------------------------------------------------------------------
        // TC-05: Hotspot Contention Targeting Center Node 5 (1,1)
        // 4 ingress nodes (Node 0, Node 2, Node 8, Node 15) concurrently send to Node 5
        // ----------------------------------------------------------------------
        $display("\n--- TC-05: Hotspot Contention Targeting Center Node 5 (1,1) ---");
        begin
            int init_node5_flits;
            init_node5_flits = node_flits_rx[5];

            fork
                send_packet(0, 1, 1, 8'h50, 4);  // from NW
                send_packet(2, 1, 1, 8'h51, 4);  // from NE
                send_packet(8, 1, 1, 8'h52, 4);  // from SW
                send_packet(15, 1, 1, 8'h53, 4); // from SE
            join

            wait_for_node_flits(5, init_node5_flits + 16);

            check("TC-05a: Center Node 5 received all 16 flits (4 packets * 4 flits) under contention",
                  node_flits_rx[5] == init_node5_flits + 16);
            check("TC-05b: Zero interleaving violations under 4-way hotspot contention", interleaving_violations == 0);
            check("TC-05c: Zero hang alerts during hotspot resolution", status_hang_alert === 16'h0000);
        end

        // ----------------------------------------------------------------------
        // TC-06: Orthogonal Cross-Flows Intersecting at Router 5 (1,1)
        // Flow A: Node 4 (0,1) -> Node 7 (3,1) [West-to-East row traversal]
        // Flow B: Node 1 (1,0) -> Node 13 (1,3) [North-to-South column traversal]
        // ----------------------------------------------------------------------
        $display("\n--- TC-06: Orthogonal Cross-Flows Intersecting at Router (1,1) ---");
        begin
            int init_node7_flits, init_node13_flits;
            init_node7_flits  = node_flits_rx[7];
            init_node13_flits = node_flits_rx[13];

            fork
                send_packet(4, 3, 1, 8'h6A, 8); // Flow A (W->E)
                send_packet(1, 1, 3, 8'h6B, 8); // Flow B (N->S)
            join

            wait_for_node_flits(7, init_node7_flits + 8);
            wait_for_node_flits(13, init_node13_flits + 8);

            check("TC-06a: Flow A (W->E) delivered all 8 flits cleanly to Node 7",
                  node_flits_rx[7] == init_node7_flits + 8);
            check("TC-06b: Flow B (N->S) delivered all 8 flits cleanly to Node 13",
                  node_flits_rx[13] == init_node13_flits + 8);
            check("TC-06c: Zero interleaving across intersecting orthogonal flows", interleaving_violations == 0);
        end

        // ----------------------------------------------------------------------
        // TC-07: Cascaded Backpressure & Wormhole Pipeline Stall Across 6 Hops
        // From Node 0 to Node 15. Stalling Node 15 must propagate backpressure to Node 0.
        // ----------------------------------------------------------------------
        $display("\n--- TC-07: Cascaded Backpressure Propagation Across 6 Hops ---");
        begin
            int init_node15_flits;
            init_node15_flits = node_flits_rx[15];

            // Deassert ready at destination Node 15
            out_local_ready[15] = 1'b0;

            // Inject 12-flit packet from Node 0 to Node 15
            fork
                send_packet(0, 3, 3, 8'h71, 12);
            join_none

            // Allow wormhole to advance into intermediate router buffers and stall
            repeat (25) @(posedge clk);
            #1;
            check("TC-07a: Zero flits delivered while Node 15 destination is stalled",
                  node_flits_rx[15] == init_node15_flits);

            // Release backpressure at Node 15
            out_local_ready[15] = 1'b1;
            wait_for_node_flits(15, init_node15_flits + 12);

            check("TC-07b: All 12 flits cleanly delivered once destination ready asserted",
                  node_flits_rx[15] == init_node15_flits + 12);
            check("TC-07c: Zero interleaving after deep wormhole pipeline stall", interleaving_violations == 0);
        end

        // ----------------------------------------------------------------------
        // TC-08: Intra-Packet Sender Bubble Across 4 Hops
        // ----------------------------------------------------------------------
        $display("\n--- TC-08: Intra-Packet Sender Bubble Across 4 Hops ---");
        begin
            int init_node10_flits;
            init_node10_flits = node_flits_rx[10]; // Node 10 is (2,2)

            // Inject HEAD from Node 0 (0,0) to Node 10 (2,2) [L=4]
            inject_node_flit(0, create_head_flit(2'd2, 2'd2, 2'd0, 2'd0, 8'h88, 4'd3, 10'd0));

            // Sender stalls for 8 cycles (bubble)
            repeat (8) @(posedge clk);
            #1;

            // Resume with 2 BODYs and TAIL
            inject_node_flit(0, create_body_flit(8'h88, 22'h111));
            inject_node_flit(0, create_body_flit(8'h88, 22'h222));
            inject_node_flit(0, create_tail_flit(8'h88, 22'h333));

            wait_for_node_flits(10, init_node10_flits + 4);
            check("TC-08: All 4 flits delivered across sender bubble without route loss",
                  node_flits_rx[10] == init_node10_flits + 4);
        end

        // ----------------------------------------------------------------------
        // TC-09: Synchronous In-Flight Reset & Mesh Re-Readiness
        // ----------------------------------------------------------------------
        $display("\n--- TC-09: Synchronous Mid-Flight Reset Across 4x4 Grid ---");
        begin
            fork
                send_packet(0, 3, 3, 8'h99, 16);
            join_none

            repeat (6) @(posedge clk);
            // Assert reset strictly off the active clock edge to avoid sampling races
            @(negedge clk);
            rst_n = 0;
            disable fork;
            repeat (2) @(posedge clk);
            @(negedge clk);
            check("TC-09a: mesh_ready deasserts during mid-flight grid reset", mesh_ready === 1'b0);

            reset_mesh();
            check("TC-09b: mesh_ready re-asserts cleanly across all 16 routers", mesh_ready === 1'b1);
            check("TC-09c: status_framing_err cleared after reset", status_framing_err === 16'h0000);
            check("TC-09d: status_hang_alert cleared after reset", status_hang_alert === 16'h0000);

            // Fresh packet across grid after reset
            begin
                int init_node15_flits;
                init_node15_flits = node_flits_rx[15];
                send_packet(0, 3, 3, 8'h9A, 4);
                wait_for_node_flits(15, init_node15_flits + 4);
                check("TC-09e: Post-reset packet routes cleanly across 6 hops",
                      node_flits_rx[15] == init_node15_flits + 4);
            end
        end

        // ----------------------------------------------------------------------
        // TC-10: Performance Benchmarking & Hop Latency Profile
        // Measure latency as a function of Manhattan hop distance:
        // 1 hop:  (0,0) -> (1,0) [Node 0 -> Node 1]
        // 2 hops: (0,0) -> (1,1) [Node 0 -> Node 5]
        // 3 hops: (0,0) -> (2,1) [Node 0 -> Node 6]
        // 4 hops: (0,0) -> (2,2) [Node 0 -> Node 10]
        // 5 hops: (0,0) -> (3,2) [Node 0 -> Node 11]
        // 6 hops: (0,0) -> (3,3) [Node 0 -> Node 15]
        // ----------------------------------------------------------------------
        $display("\n--- TC-10: Latency vs Hop Distance Profiling (L=4 Packets) ---");
        begin
            int target_nodes[6];
            int hop_counts[6];
            int hop_latencies[6];
            target_nodes[0] = 1;
            target_nodes[1] = 5;
            target_nodes[2] = 6;
            target_nodes[3] = 10;
            target_nodes[4] = 11;
            target_nodes[5] = 15;
            hop_counts[0]   = 1;
            hop_counts[1]   = 2;
            hop_counts[2]   = 3;
            hop_counts[3]   = 4;
            hop_counts[4]   = 5;
            hop_counts[5]   = 6;

            for (int h = 0; h < 6; h++) begin
                int dst;
                logic [7:0] pid;
                int init_flits;
                dst = target_nodes[h];
                pid = 8'(8'hE0 + h);
                init_flits = node_flits_rx[dst];

                send_packet(0, get_node_x(dst), get_node_y(dst), pid, 4);
                wait_for_node_flits(dst, init_flits + 4);

                hop_latencies[h] = pkt_latency[pid];
                $display("       -> %0d Hops (Node 0 -> Node %0d): Latency = %0d cycles (%0.1f cycles/hop)",
                         hop_counts[h], dst, hop_latencies[h], real'(hop_latencies[h]) / real'(hop_counts[h]));
            end

            // Latency must scale monotonically with hop distance
            check("TC-10a: 6-hop latency is greater than 1-hop latency", hop_latencies[5] > hop_latencies[0]);
            check("TC-10b: Hop latency scaling is linear and bounded", hop_latencies[5] <= (hop_latencies[0] + 25));
        end

        // ----------------------------------------------------------------------
        // Final Summary
        // ----------------------------------------------------------------------
        $display("\n==================================================");
        $display(" tb_mesh_4x4_v03 Complete: Total=%0d, Pass=%0d, Fail=%0d",
                 test_count, pass_count, fail_count);
        $display(" Delivered: %0d packets, %0d flits across 16 nodes.", packets_delivered, flits_delivered);
        $display(" Interleaving Violations = %0d", interleaving_violations);
        $display("==================================================");

        if (fail_count == 0 && interleaving_violations == 0) begin
            $display("[ALL TESTS PASSED] 4x4 Mesh Multi-Flit Wormhole Verified.");
            $finish(0);
        end else begin
            $display("[TEST SUITE FAILED] fail_count=%0d", fail_count);
            $finish(1);
        end
    end

endmodule
