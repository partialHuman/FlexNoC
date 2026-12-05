// ==============================================================================
// File: mesh_ni_top.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: FlexNoC v0.3.0 System-Level Network Interface Wrapper.
//              Instantiates the unmodified M4 mesh_top (MULTI_FLIT_ENABLE=1)
//              and one flexnoc_ni per mesh node, connecting each NI solely to
//              its corresponding router's PORT_LOCAL. Implements the tri-tier
//              readiness hierarchy (mesh_ready, latched system_init_done, and
//              diagnostic-only system_quiescent).
// ==============================================================================

`timescale 1ns/1ps
`default_nettype none

module mesh_ni_top #(
    parameter int unsigned DATA_WIDTH            = flexnoc_pkg::DEFAULT_FLIT_WIDTH,
    parameter int unsigned X_WIDTH               = flexnoc_pkg::DEFAULT_X_WIDTH,
    parameter int unsigned Y_WIDTH               = flexnoc_pkg::DEFAULT_Y_WIDTH,
    parameter int unsigned FIFO_DEPTH            = flexnoc_pkg::DEFAULT_FIFO_DEPTH,
    parameter int unsigned PKT_BUF_DEPTH         = flexnoc_pkg::MAX_PKT_LEN,
    parameter int unsigned MESH_WIDTH            = 2,
    parameter int unsigned MESH_HEIGHT           = 2,
    parameter int unsigned HANG_TIMEOUT_CYCLES   = flexnoc_pkg::DEFAULT_HANG_TIMEOUT_CYCLES,
    parameter int unsigned ENDPOINT_HANG_TIMEOUT = 500
)(
    input  wire clk,
    input  wire rst_n,

    // --------------------------------------------------------------------------
    // Endpoint Transmit (TX) Interfaces (Node index = (y * MESH_WIDTH) + x)
    // --------------------------------------------------------------------------
    input  wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  tx_req_valid,
    output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  tx_req_ready,
    input  wire [(MESH_WIDTH*MESH_HEIGHT*X_WIDTH)-1:0]                          tx_dest_x,
    input  wire [(MESH_WIDTH*MESH_HEIGHT*Y_WIDTH)-1:0]                          tx_dest_y,
    input  wire [(MESH_WIDTH*MESH_HEIGHT*flexnoc_pkg::DEFAULT_PKT_ID_WIDTH)-1:0] tx_pkt_id,
    input  wire [(MESH_WIDTH*MESH_HEIGHT*flexnoc_pkg::DECODED_LEN_WIDTH)-1:0]   tx_len,
    input  wire [(MESH_WIDTH*MESH_HEIGHT*flexnoc_pkg::SINGLE_PAYLOAD_WIDTH)-1:0] tx_head_payload,

    input  wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  tx_data_valid,
    output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  tx_data_ready,
    input  wire [(MESH_WIDTH*MESH_HEIGHT*flexnoc_pkg::STREAM_PAYLOAD_WIDTH)-1:0] tx_data,

    output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  tx_done,
    output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  tx_error,

    // --------------------------------------------------------------------------
    // Endpoint Receive (RX) Interfaces (Cut-Through)
    // --------------------------------------------------------------------------
    output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  rx_rsp_valid,
    input  wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  rx_rsp_ready,
    output wire [(MESH_WIDTH*MESH_HEIGHT*X_WIDTH)-1:0]                          rx_src_x,
    output wire [(MESH_WIDTH*MESH_HEIGHT*Y_WIDTH)-1:0]                          rx_src_y,
    output wire [(MESH_WIDTH*MESH_HEIGHT*flexnoc_pkg::DEFAULT_PKT_ID_WIDTH)-1:0] rx_pkt_id,
    output wire [(MESH_WIDTH*MESH_HEIGHT*flexnoc_pkg::DECODED_LEN_WIDTH)-1:0]   rx_len,
    output wire [(MESH_WIDTH*MESH_HEIGHT*flexnoc_pkg::SINGLE_PAYLOAD_WIDTH)-1:0] rx_head_payload,

    output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  rx_data_valid,
    input  wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  rx_data_ready,
    output wire [(MESH_WIDTH*MESH_HEIGHT*flexnoc_pkg::STREAM_PAYLOAD_WIDTH)-1:0] rx_data,
    output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  rx_last,
    output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  rx_error,

    // --------------------------------------------------------------------------
    // System Readiness & Per-Node Diagnostics
    // --------------------------------------------------------------------------
    output wire                                                                 mesh_ready,
    output logic                                                                system_init_done,
    output wire                                                                 system_quiescent,
    output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  ni_ready,
    output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  status_err,
    output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  status_framing_err,
    output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  status_hang_alert,
    output wire [(MESH_WIDTH*MESH_HEIGHT*4)-1:0]                                ni_status_framing_err,
    output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  status_tx_busy,
    output wire [(MESH_WIDTH*MESH_HEIGHT)-1:0]                                  status_rx_busy
);

    // --------------------------------------------------------------------------
    // Local Width Constants
    // --------------------------------------------------------------------------
    localparam int unsigned NUM_NODES  = MESH_WIDTH * MESH_HEIGHT;
    localparam int unsigned PKT_ID_W   = flexnoc_pkg::DEFAULT_PKT_ID_WIDTH;
    localparam int unsigned LEN_W      = flexnoc_pkg::DECODED_LEN_WIDTH;
    localparam int unsigned HEAD_PLD_W = flexnoc_pkg::SINGLE_PAYLOAD_WIDTH;
    localparam int unsigned DATA_PLD_W = flexnoc_pkg::STREAM_PAYLOAD_WIDTH;
    localparam int unsigned FRAMING_W  = 4;

    // --------------------------------------------------------------------------
    // Compile-Time / Elaboration Parameter Validation (including F-C5P-01)
    // --------------------------------------------------------------------------
    initial begin
        if (DATA_WIDTH != flexnoc_pkg::DEFAULT_FLIT_WIDTH) begin
            $fatal(1, "[mesh_ni_top] DATA_WIDTH must be 32. Provided = %0d", DATA_WIDTH);
        end
        if ((MESH_WIDTH < 2) || (MESH_HEIGHT < 2)) begin
            $fatal(1, "[mesh_ni_top] MESH_WIDTH and MESH_HEIGHT must be >= 2 (F-C5P-01). Provided = %0dx%0d",
                   MESH_WIDTH, MESH_HEIGHT);
        end
        if ((X_WIDTH < 1) || (X_WIDTH > 16) || (Y_WIDTH < 1) || (Y_WIDTH > 16)) begin
            $fatal(1, "[mesh_ni_top] X_WIDTH and Y_WIDTH must be in [1, 16]. Provided = %0d, %0d",
                   X_WIDTH, Y_WIDTH);
        end
        if ((MESH_WIDTH > (32'd1 << X_WIDTH)) || (MESH_HEIGHT > (32'd1 << Y_WIDTH))) begin
            $fatal(1, "[mesh_ni_top] Mesh dimensions %0dx%0d exceed coordinate widths X=%0d, Y=%0d",
                   MESH_WIDTH, MESH_HEIGHT, X_WIDTH, Y_WIDTH);
        end
        if (FIFO_DEPTH < 2) begin
            $fatal(1, "[mesh_ni_top] FIFO_DEPTH must be >= 2. Provided = %0d", FIFO_DEPTH);
        end
        if (PKT_BUF_DEPTH < flexnoc_pkg::MAX_PKT_LEN) begin
            $fatal(1, "[mesh_ni_top] PKT_BUF_DEPTH must be >= MAX_PKT_LEN (16). Provided = %0d", PKT_BUF_DEPTH);
        end
        if (HANG_TIMEOUT_CYCLES < 1) begin
            $fatal(1, "[mesh_ni_top] HANG_TIMEOUT_CYCLES must be >= 1. Provided = %0d", HANG_TIMEOUT_CYCLES);
        end
        if (ENDPOINT_HANG_TIMEOUT < 1) begin
            $fatal(1, "[mesh_ni_top] ENDPOINT_HANG_TIMEOUT must be >= 1. Provided = %0d", ENDPOINT_HANG_TIMEOUT);
        end
    end

    // --------------------------------------------------------------------------
    // Internal Local Port Buses (NI <-> mesh_top PORT_LOCAL)
    // --------------------------------------------------------------------------
    wire [(NUM_NODES*DATA_WIDTH)-1:0] local_in_data;
    wire [NUM_NODES-1:0]              local_in_valid;
    wire [NUM_NODES-1:0]              local_in_ready;

    wire [(NUM_NODES*DATA_WIDTH)-1:0] local_out_data;
    wire [NUM_NODES-1:0]              local_out_valid;
    wire [NUM_NODES-1:0]              local_out_ready;

    // --------------------------------------------------------------------------
    // Tri-Tier Readiness Hierarchy
    // --------------------------------------------------------------------------
    wire ni_init_all = &ni_ready;

    // Diagnostic quiescence only; never gates per-NI tx_req_ready or data handshakes
    assign system_quiescent = mesh_ready && ni_init_all;

    // Latched post-reset initialization complete (remains HIGH during active traffic)
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            system_init_done <= 1'b0;
        end else if (mesh_ready && ni_init_all) begin
            system_init_done <= 1'b1;
        end
    end

    // --------------------------------------------------------------------------
    // Unmodified M4 Multi-Flit Mesh Instance
    // --------------------------------------------------------------------------
    mesh_top #(
        .DATA_WIDTH          (DATA_WIDTH),
        .X_WIDTH             (X_WIDTH),
        .Y_WIDTH             (Y_WIDTH),
        .FIFO_DEPTH          (FIFO_DEPTH),
        .MESH_WIDTH          (MESH_WIDTH),
        .MESH_HEIGHT         (MESH_HEIGHT),
        .HANG_TIMEOUT_CYCLES (HANG_TIMEOUT_CYCLES),
        .MULTI_FLIT_ENABLE   (1'b1)
    ) u_mesh (
        .clk                (clk),
        .rst_n              (rst_n),
        .in_local_data      (local_in_data),
        .in_local_valid     (local_in_valid),
        .in_local_ready     (local_in_ready),
        .out_local_data     (local_out_data),
        .out_local_valid    (local_out_valid),
        .out_local_ready    (local_out_ready),
        .status_err         (status_err),
        .status_framing_err (status_framing_err),
        .status_hang_alert  (status_hang_alert),
        .mesh_ready         (mesh_ready)
    );

    // --------------------------------------------------------------------------
    // 2D Network Interface Array (1 NI per Mesh Node, Connected to PORT_LOCAL)
    // --------------------------------------------------------------------------
    generate
        for (genvar y = 0; y < int'(MESH_HEIGHT); y++) begin : gen_ni_row
            for (genvar x = 0; x < int'(MESH_WIDTH); x++) begin : gen_ni_col
                localparam int unsigned NODE_ID = (y * MESH_WIDTH) + x;

                flexnoc_ni #(
                    .DATA_WIDTH            (DATA_WIDTH),
                    .X_WIDTH               (X_WIDTH),
                    .Y_WIDTH               (Y_WIDTH),
                    .FIFO_DEPTH            (FIFO_DEPTH),
                    .PKT_BUF_DEPTH         (PKT_BUF_DEPTH),
                    .NI_NODE_X             (x),
                    .NI_NODE_Y             (y),
                    .MESH_WIDTH            (MESH_WIDTH),
                    .MESH_HEIGHT           (MESH_HEIGHT),
                    .ENDPOINT_HANG_TIMEOUT (ENDPOINT_HANG_TIMEOUT)
                ) u_ni (
                    .clk                (clk),
                    .rst_n              (rst_n),

                    // Endpoint TX
                    .tx_req_valid       (tx_req_valid[NODE_ID]),
                    .tx_req_ready       (tx_req_ready[NODE_ID]),
                    .tx_dest_x          (tx_dest_x[(NODE_ID*X_WIDTH) +: X_WIDTH]),
                    .tx_dest_y          (tx_dest_y[(NODE_ID*Y_WIDTH) +: Y_WIDTH]),
                    .tx_pkt_id          (tx_pkt_id[(NODE_ID*PKT_ID_W) +: PKT_ID_W]),
                    .tx_len             (tx_len[(NODE_ID*LEN_W) +: LEN_W]),
                    .tx_head_payload    (tx_head_payload[(NODE_ID*HEAD_PLD_W) +: HEAD_PLD_W]),
                    .tx_data_valid      (tx_data_valid[NODE_ID]),
                    .tx_data_ready      (tx_data_ready[NODE_ID]),
                    .tx_data            (tx_data[(NODE_ID*DATA_PLD_W) +: DATA_PLD_W]),
                    .tx_done            (tx_done[NODE_ID]),
                    .tx_error           (tx_error[NODE_ID]),

                    // Endpoint RX
                    .rx_rsp_valid       (rx_rsp_valid[NODE_ID]),
                    .rx_rsp_ready       (rx_rsp_ready[NODE_ID]),
                    .rx_src_x           (rx_src_x[(NODE_ID*X_WIDTH) +: X_WIDTH]),
                    .rx_src_y           (rx_src_y[(NODE_ID*Y_WIDTH) +: Y_WIDTH]),
                    .rx_pkt_id          (rx_pkt_id[(NODE_ID*PKT_ID_W) +: PKT_ID_W]),
                    .rx_len             (rx_len[(NODE_ID*LEN_W) +: LEN_W]),
                    .rx_head_payload    (rx_head_payload[(NODE_ID*HEAD_PLD_W) +: HEAD_PLD_W]),
                    .rx_data_valid      (rx_data_valid[NODE_ID]),
                    .rx_data_ready      (rx_data_ready[NODE_ID]),
                    .rx_data            (rx_data[(NODE_ID*DATA_PLD_W) +: DATA_PLD_W]),
                    .rx_last            (rx_last[NODE_ID]),
                    .rx_error           (rx_error[NODE_ID]),

                    // Router PORT_LOCAL
                    .in_local_data      (local_in_data[(NODE_ID*DATA_WIDTH) +: DATA_WIDTH]),
                    .in_local_valid     (local_in_valid[NODE_ID]),
                    .in_local_ready     (local_in_ready[NODE_ID]),
                    .out_local_data     (local_out_data[(NODE_ID*DATA_WIDTH) +: DATA_WIDTH]),
                    .out_local_valid    (local_out_valid[NODE_ID]),
                    .out_local_ready    (local_out_ready[NODE_ID]),

                    // Readiness & Diagnostics
                    .system_init_done   (system_init_done),
                    .ni_ready           (ni_ready[NODE_ID]),
                    .status_framing_err (ni_status_framing_err[(NODE_ID*FRAMING_W) +: FRAMING_W]),
                    .status_tx_busy     (status_tx_busy[NODE_ID]),
                    .status_rx_busy     (status_rx_busy[NODE_ID])
                );
            end
        end
    endgenerate

endmodule : mesh_ni_top

`default_nettype wire
