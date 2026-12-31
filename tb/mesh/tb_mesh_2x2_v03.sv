// ==============================================================================
// File: tb_mesh_2x2_v03.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: Comprehensive verification testbench for 2x2 multi-flit mesh_top.
//              Verifies wormhole routing, all 12 directed node-pair traversals,
//              mesh_ready reset handshake, destination backpressure, cascaded stalls,
//              sender bubbles, 3-way contention, and framing/interleaving guards.
// ==============================================================================

`timescale 1ns/1ps

module tb_mesh_2x2_v03;

    import flexnoc_pkg::*;

    localparam int unsigned DATA_WIDTH          = 32;
    localparam int unsigned X_WIDTH             = 2;
    localparam int unsigned Y_WIDTH             = 2;
    localparam int unsigned FIFO_DEPTH          = 4;
    localparam int unsigned MESH_WIDTH          = 2;
    localparam int unsigned MESH_HEIGHT         = 2;
    localparam int unsigned NUM_NODES           = MESH_WIDTH * MESH_HEIGHT; // 4 nodes
    localparam int unsigned TB_HANG_TIMEOUT     = 50;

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
    int         node_flits_rx_total     [0:NUM_NODES-1];
    int         node_packets_rx_total   [0:NUM_NODES-1];
    int         node_interleaving_total [0:NUM_NODES-1];

    // Autonomous Monitor State per Node (cleared on reset)
    bit         node_in_packet   [0:NUM_NODES-1];
    logic [7:0] node_active_id   [0:NUM_NODES-1];
    int         node_flits_rx    [0:NUM_NODES-1];
    int         node_packets_rx  [0:NUM_NODES-1];

    // Single-writer initialization for cumulative per-node counters
    initial begin
        for (int n = 0; n < int'(NUM_NODES); n++) begin
            node_flits_rx_total[n]     = 0;
            node_packets_rx_total[n]   = 0;
            node_interleaving_total[n] = 0;
        end
    end

    // Single aggregate reduction (prevents simultaneous-update NBA collapse)
    always_comb begin
        flits_delivered         = 0;
        packets_delivered       = 0;
        interleaving_violations = 0;
        for (int n = 0; n < int'(NUM_NODES); n++) begin
            flits_delivered         += node_flits_rx_total[n];
            packets_delivered       += node_packets_rx_total[n];
            interleaving_violations += node_interleaving_total[n];
        end
    end

    // Clock generator (100 MHz)
    initial clk = 0;
    always #5 clk = ~clk;

    // Simulation Watchdog
    initial begin
        #50000; // 50 us watchdog
        $display("[FATAL WATCHDOG] Simulation timeout exceeded at time %0t!", $time);
        $finish(2);
    end

    // DUT: mesh_top in multi-flit mode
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
        end else begin
            for (int n = 0; n < int'(NUM_NODES); n++) begin
                if (out_local_valid[n] && out_local_ready[n]) begin
                    logic [DATA_WIDTH-1:0] flit;
                    flit_type_e            ftype;
                    flit = out_local_data[(n*DATA_WIDTH) +: DATA_WIDTH];
                    ftype = flit_type_e'(flit[31:30]);

                    node_flits_rx[n]       <= node_flits_rx[n] + 1;
                    node_flits_rx_total[n] <= node_flits_rx_total[n] + 1;

                    case (ftype)
                        FLIT_SINGLE: begin
                            if (node_in_packet[n]) begin
                                $display("[INTERLEAVING FATAL] Node %0d: FLIT_SINGLE mid-packet 0x%0h!", n, node_active_id[n]);
                                node_interleaving_total[n] <= node_interleaving_total[n] + 1;
                            end
                            node_packets_rx[n]       <= node_packets_rx[n] + 1;
                            node_packets_rx_total[n] <= node_packets_rx_total[n] + 1;
                        end

                        FLIT_HEAD: begin
                            if (node_in_packet[n]) begin
                                $display("[INTERLEAVING FATAL] Node %0d: FLIT_HEAD arrived while locked to 0x%0h!", n, node_active_id[n]);
                                node_interleaving_total[n] <= node_interleaving_total[n] + 1;
                            end
                            node_in_packet[n] <= 1'b1;
                            node_active_id[n] <= flit[21:14];
                        end

                        FLIT_BODY: begin
                            if (!node_in_packet[n] || flit[29:22] != node_active_id[n]) begin
                                $display("[INTERLEAVING FATAL] Node %0d: BODY interleaving! Exp 0x%0h, Got 0x%0h",
                                         n, node_active_id[n], flit[29:22]);
                                node_interleaving_total[n] <= node_interleaving_total[n] + 1;
                            end
                        end

                        FLIT_TAIL: begin
                            if (!node_in_packet[n] || flit[29:22] != node_active_id[n]) begin
                                $display("[INTERLEAVING FATAL] Node %0d: TAIL interleaving! Exp 0x%0h, Got 0x%0h",
                                         n, node_active_id[n], flit[29:22]);
                                node_interleaving_total[n] <= node_interleaving_total[n] + 1;
                            end
                            node_in_packet[n]        <= 1'b0;
                            node_packets_rx[n]       <= node_packets_rx[n] + 1;
                            node_packets_rx_total[n] <= node_packets_rx_total[n] + 1;
                        end
                    endcase
                end
            end
        end
    end

    // --------------------------------------------------------------------------
    // Helper Tasks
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

    // Injects a single flit into a specific node's injection FIFO
    task automatic inject_node_flit(input int node, input logic [DATA_WIDTH-1:0] flit);
        int inject_timeout = 0;
        bit accepted;
        in_local_data[(node*DATA_WIDTH) +: DATA_WIDTH] = flit;
        in_local_valid[node] = 1'b1;

        do begin
            @(posedge clk);
            accepted = in_local_ready[node];
            inject_timeout++;
            if (inject_timeout > 200) begin
                $display("[FATAL] inject_node_flit timed out waiting for in_local_ready[%0d] at time %0t! flit=0x%08x", node, $time, flit);
                $finish(1);
            end
        end while (!accepted);

        // Drive deassertion off the active clock edge to avoid sampling races
        #1;
        in_local_valid[node] = 1'b0;
        in_local_data[(node*DATA_WIDTH) +: DATA_WIDTH] = '0;
    endtask

    // Sends a complete packet of length len from src_node to (dst_x, dst_y)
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
        while (node_flits_rx[node] < expected_flits && timeout_cycles < 200) begin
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
        $display(" Starting FlexNoC v0.3.0 2x2 Multi-Flit Mesh Tests");
        $display("==================================================");

        // ----------------------------------------------------------------------
        // TC-01: Reset and Readiness Handshake
        // ----------------------------------------------------------------------
        $display("\n--- TC-01: Reset & Mesh Readiness ---");
        clear_inputs();
        rst_n = 0;
        repeat (2) @(posedge clk);
        @(negedge clk);
        check("TC-01a: mesh_ready is LOW during reset", mesh_ready === 1'b0);
        rst_n = 1;
        @(posedge clk); #1;
        check("TC-01b: mesh_ready is HIGH after reset release", mesh_ready === 1'b1);
        check("TC-01c: status_framing_err is 0", status_framing_err === 4'b0000);
        check("TC-01d: status_hang_alert is 0", status_hang_alert === 4'b0000);

        // ----------------------------------------------------------------------
        // TC-02: Single-Flit Packet Traversal (1 Hop & 2 Hops)
        // ----------------------------------------------------------------------
        $display("\n--- TC-02: Single-Flit Traversal ---");
        // 1 Hop Horizontal: Node 0 (0,0) -> Node 1 (1,0)
        send_packet(0, 1, 0, 8'h11, 1);
        wait_for_node_flits(1, 1);
        check("TC-02a: Single flit received at Node 1", node_packets_rx[1] == 1);

        // 1 Hop Vertical: Node 0 (0,0) -> Node 2 (0,1)
        send_packet(0, 0, 1, 8'h12, 1);
        wait_for_node_flits(2, 1);
        check("TC-02b: Single flit received at Node 2", node_packets_rx[2] == 1);

        // 2 Hops Diagonal: Node 0 (0,0) -> Node 3 (1,1) via Node 1
        send_packet(0, 1, 1, 8'h13, 1);
        wait_for_node_flits(3, 1);
        check("TC-02c: Diagonal single flit received at Node 3", node_packets_rx[3] == 1);

        // 2 Hops Reverse Diagonal: Node 3 (1,1) -> Node 0 (0,0) via Node 2
        send_packet(3, 0, 0, 8'h14, 1);
        wait_for_node_flits(0, 1);
        check("TC-02d: Reverse diagonal single flit received at Node 0", node_packets_rx[0] == 1);

        // ----------------------------------------------------------------------
        // TC-03: Multi-Flit Wormhole Traversal (L=4: HEAD, 2 BODY, TAIL)
        // ----------------------------------------------------------------------
        $display("\n--- TC-03: Multi-Flit Traversal (L=4) ---");
        begin
            int init_node3_flits;
            init_node3_flits = node_flits_rx[3];

            // Node 0 (0,0) sends 4-flit packet to Node 3 (1,1)
            send_packet(0, 1, 1, 8'h21, 4);
            wait_for_node_flits(3, init_node3_flits + 4);

            check("TC-03a: Exactly 4 flits received at Node 3", node_flits_rx[3] == init_node3_flits + 4);
            check("TC-03b: Node 3 received 1 complete packet", node_packets_rx[3] == 2); // 1 single + 1 multi
            check("TC-03c: Zero interleaving violations", interleaving_violations == 0);
        end

        // ----------------------------------------------------------------------
        // TC-04: Full 12 All-Pairs Permutation Sweep (L=3 Packets)
        // ----------------------------------------------------------------------
        $display("\n--- TC-04: Full 12 All-Pairs Directed Reachability Sweep ---");
        for (int src = 0; src < 4; src++) begin
            for (int dst = 0; dst < 4; dst++) begin
                if (src != dst) begin
                    int init_flits;
                    logic [7:0] pid;
                    init_flits = node_flits_rx[dst];
                    pid = 8'( (src << 4) | dst );

                    send_packet(src, get_node_x(dst), get_node_y(dst), pid, 3);
                    wait_for_node_flits(dst, init_flits + 3);

                    check($sformatf("Pair [%0d -> %0d]: 3 flits received cleanly", src, dst),
                          node_flits_rx[dst] == init_flits + 3);
                end
            end
        end

        // ----------------------------------------------------------------------
        // TC-05: Packet Length Sweep (L = 1 through 16)
        // ----------------------------------------------------------------------
        $display("\n--- TC-05: Packet Length Sweep (L = 1..16) ---");
        for (int len = 1; len <= 16; len++) begin
            int init_flits;
            init_flits = node_flits_rx[3];
            send_packet(0, 1, 1, 8'(8'h30 + len), len);
            wait_for_node_flits(3, init_flits + len);

            check($sformatf("Length L=%0d: delivered %0d flits", len, len),
                  node_flits_rx[3] == init_flits + len);
        end

        // ----------------------------------------------------------------------
        // TC-06: Downstream Destination Backpressure
        // ----------------------------------------------------------------------
        $display("\n--- TC-06: Downstream Destination Backpressure ---");
        begin
            int init_flits;
            init_flits = node_flits_rx[3];

            // Deassert ready at destination Node 3
            out_local_ready[3] = 1'b0;

            // Inject 4-flit packet from Node 0 to Node 3
            fork
                send_packet(0, 1, 1, 8'h61, 4);
            join_none

            // Allow wormhole to advance into intermediate router buffers and stall
            repeat (15) @(posedge clk);
            #1;
            check("TC-06a: Zero flits delivered while Node 3 is stalled", node_flits_rx[3] == init_flits);

            // Release backpressure at Node 3
            out_local_ready[3] = 1'b1;
            wait_for_node_flits(3, init_flits + 4);

            check("TC-06b: All 4 flits delivered cleanly once ready returned", node_flits_rx[3] == init_flits + 4);
            check("TC-06c: Zero interleaving after backpressure", interleaving_violations == 0);
        end

        // ----------------------------------------------------------------------
        // TC-07: Intra-Packet Sender Bubble
        // ----------------------------------------------------------------------
        $display("\n--- TC-07: Intra-Packet Sender Bubble ---");
        begin
            int init_flits;
            init_flits = node_flits_rx[3];

            // Send HEAD from Node 0
            inject_node_flit(0, create_head_flit(2'd1, 2'd1, 2'd0, 2'd0, 8'h77, 4'd2, 10'd0)); // L=3
            // Sender stops for 6 clock cycles (bubble)
            repeat (6) @(posedge clk);
            #1;

            // Sender resumes with BODY and TAIL
            inject_node_flit(0, create_body_flit(8'h77, 22'hAAA));
            inject_node_flit(0, create_tail_flit(8'h77, 22'hBBB));

            wait_for_node_flits(3, init_flits + 3);
            check("TC-07: All 3 flits received across sender bubble", node_flits_rx[3] == init_flits + 3);
        end

        // ----------------------------------------------------------------------
        // TC-08: 3-Way Concurrent Contention at Node 3
        // Nodes 0, 1, 2 concurrently send 3-flit packets to Node 3
        // ----------------------------------------------------------------------
        $display("\n--- TC-08: 3-Way Concurrent Contention Targeting Node 3 ---");
        begin
            int init_flits;
            init_flits = node_flits_rx[3];

            fork
                send_packet(0, 1, 1, 8'h80, 3);
                send_packet(1, 1, 1, 8'h81, 3);
                send_packet(2, 1, 1, 8'h82, 3);
            join

            wait_for_node_flits(3, init_flits + 9);
            check("TC-08a: Exactly 9 flits delivered to Node 3 under contention", node_flits_rx[3] == init_flits + 9);
            check("TC-08b: Zero interleaving across 3 concurrent flows", interleaving_violations == 0);
        end

        // ----------------------------------------------------------------------
        // TC-09: Synchronous Reset In-Flight During Active Transfer
        // ----------------------------------------------------------------------
        $display("\n--- TC-09: Synchronous Reset During Active Transfer ---");
        begin
            // Start streaming a long packet from Node 0 to Node 3
            fork
                send_packet(0, 1, 1, 8'h99, 16);
            join_none

            repeat (5) @(posedge clk);
            // Assert reset strictly off the active clock edge to avoid sampling races
            @(negedge clk);
            rst_n = 0;
            disable fork;
            repeat (2) @(posedge clk);
            @(negedge clk);
            check("TC-09a: mesh_ready deasserts during mid-flight reset", mesh_ready === 1'b0);

            reset_mesh();
            check("TC-09b: mesh_ready asserts cleanly after reset recovery", mesh_ready === 1'b1);

            // Verify clean network with a fresh packet
            begin
                int init_node1_flits;
                init_node1_flits = node_flits_rx[1];
                send_packet(0, 1, 0, 8'hA1, 3);
                wait_for_node_flits(1, init_node1_flits + 3);
                check("TC-09c: Post-reset packet routes cleanly without hang", node_flits_rx[1] == init_node1_flits + 3);
            end
        end

        // ----------------------------------------------------------------------
        // TC-10: Watchdog Alert on Node Hang
        // ----------------------------------------------------------------------
        $display("\n--- TC-10: Watchdog Alert Propagation ---");
        begin
            reset_mesh();
            out_local_ready[3] = 1'b0; // Block Node 3 permanently

            // Send HEAD + BODY from Node 0 (declared L=3, sender dies without TAIL)
            inject_node_flit(0, create_head_flit(2'd1, 2'd1, 2'd0, 2'd0, 8'hB1, 4'd2, 10'd0));
            inject_node_flit(0, create_body_flit(8'hB1, 22'd1));

            // Wait for TB_HANG_TIMEOUT cycles
            repeat (TB_HANG_TIMEOUT + 15) @(posedge clk);
            #1;

            check("TC-10a: Watchdog alert fired on hung node/egress", |status_hang_alert === 1'b1);

            // Clean reset clears hang alert
            reset_mesh();
            check("TC-10b: Reset clears hang alert", status_hang_alert === 4'b0000);
        end

        // ----------------------------------------------------------------------
        // Final Summary
        // ----------------------------------------------------------------------
        $display("\n==================================================");
        $display(" tb_mesh_2x2_v03 Complete: Total=%0d, Pass=%0d, Fail=%0d",
                 test_count, pass_count, fail_count);
        $display(" Delivered: %0d packets, %0d flits. Interleaving Violations=%0d",
                 packets_delivered, flits_delivered, interleaving_violations);
        $display("==================================================");

        if (fail_count == 0 && interleaving_violations == 0) begin
            $display("[ALL TESTS PASSED] 2x2 Mesh Multi-Flit Wormhole Verified.");
            $finish(0);
        end else begin
            $display("[TEST SUITE FAILED] fail_count=%0d", fail_count);
            $finish(1);
        end
    end

endmodule
