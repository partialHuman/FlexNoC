// ==============================================================================
// File: ingress_port_controller.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: Ingress Port Controller (IPC) for multi-flit wormhole switching.
//              Manages per-ingress packet context, extracts and latches routing
//              from Header/Single flits, maintains 5-bit received flit counter,
//              enforces FWFT FIFO pop synchronization, and detects framing
//              anomalies (ANOM-01 through ANOM-09).
// ==============================================================================

`timescale 1ns/1ps
`default_nettype none

module ingress_port_controller #(
    parameter int unsigned DATA_WIDTH  = 32,
    parameter int unsigned X_WIDTH     = 2,
    parameter int unsigned Y_WIDTH     = 2,
    parameter int unsigned ROUTER_X    = 0,
    parameter int unsigned ROUTER_Y    = 0,
    parameter int unsigned MESH_WIDTH  = 4,
    parameter int unsigned MESH_HEIGHT = 4
)(
    input  wire                         clk,
    input  wire                         rst_n,

    // Ingress FIFO interface (First-Word-Fall-Through)
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [DATA_WIDTH-1:0]        fifo_data,
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire                         fifo_valid,
    output logic                        fifo_rd_en,

    // Interface to Output Reservation Controllers (5 egress ports)
    output logic [4:0]                  orc_req,            // Request vector to ORCs [4:0]
    output flexnoc_pkg::flit_type_e     current_flit_type,  // Flit type at head of FIFO
    input  wire  [4:0]                  orc_grant,          // Grant bits from ORCs [4:0]
    input  wire  [4:0]                  egress_ready,       // Downstream out_ready from egress ports [4:0]

    // Context & Diagnostic Outputs
    output flexnoc_pkg::ipc_state_e     state,
    output logic [4:0]                  flit_count,
    output logic [4:0]                  decoded_len,
    output logic [7:0]                  latched_pkt_id,
    output logic [4:0]                  latched_route,
    output logic                        status_framing_err,
    output logic                        status_route_err
);

    // --------------------------------------------------------------------------
    // Current Flit Decomposition & Header Field Extraction
    // --------------------------------------------------------------------------
    assign current_flit_type = flexnoc_pkg::flit_type_e'(fifo_data[31:30]);

    // Destination coordinates in HEAD and SINGLE flits (bits [29:28] and [27:26])
    wire [X_WIDTH-1:0] curr_dest_x = fifo_data[29 -: X_WIDTH];
    wire [Y_WIDTH-1:0] curr_dest_y = fifo_data[27 -: Y_WIDTH];

    // Transaction ID in HEAD and SINGLE flits (bits [21:14]), BODY and TAIL (bits [29:22])
    wire [7:0] curr_header_pkt_id = fifo_data[21:14];
    wire [7:0] curr_stream_pkt_id = fifo_data[29:22];

    // 4-bit wire length in HEAD flit (bits [13:10]) decoded to 5-bit register
    wire [4:0] curr_decoded_len = flexnoc_pkg::decode_pkt_len(fifo_data[13:10]);

    // --------------------------------------------------------------------------
    // Dimension-Order XY Routing Logic Instance
    // --------------------------------------------------------------------------
    wire [4:0] computed_route;
    wire       computed_route_err;

    route_compute #(
        .X_WIDTH    (X_WIDTH),
        .Y_WIDTH    (Y_WIDTH),
        .MESH_WIDTH (MESH_WIDTH),
        .MESH_HEIGHT(MESH_HEIGHT)
    ) u_route_compute (
        .curr_x   (X_WIDTH'(ROUTER_X)),
        .curr_y   (Y_WIDTH'(ROUTER_Y)),
        .dest_x   (curr_dest_x),
        .dest_y   (curr_dest_y),
        .pkt_valid(fifo_valid),
        .route_req(computed_route),
        .route_err(computed_route_err)
    );

    // --------------------------------------------------------------------------
    // Active Handshake Detection
    // --------------------------------------------------------------------------
    wire [4:0] active_target_route = (state == flexnoc_pkg::IPC_IDLE) ? computed_route : latched_route;
    wire       active_grant        = |(orc_grant & active_target_route);
    wire       active_ready        = |(egress_ready & active_target_route);
    wire       egress_handshake    = fifo_valid && active_grant && active_ready;

    // --------------------------------------------------------------------------
    // Combinational Request & FIFO Pop Enable Generation
    // --------------------------------------------------------------------------
    always_comb begin
        if (!rst_n) begin
            orc_req    = 5'b00000;
            fifo_rd_en = 1'b0;
        end else begin
            case (state)
                flexnoc_pkg::IPC_IDLE: begin
                    if (fifo_valid) begin
                        case (current_flit_type)
                            flexnoc_pkg::FLIT_HEAD,
                            flexnoc_pkg::FLIT_SINGLE: begin
                                orc_req    = computed_route;
                                fifo_rd_en = egress_handshake;
                            end
                            default: begin
                                // Orphan BODY (ANOM-04) or Orphan TAIL (ANOM-05)
                                orc_req    = 5'b00000;
                                fifo_rd_en = 1'b0;
                            end
                        endcase
                    end else begin
                        orc_req    = 5'b00000;
                        fifo_rd_en = 1'b0;
                    end
                end

                flexnoc_pkg::IPC_HEADER: begin
                    if (fifo_valid) begin
                        orc_req    = latched_route;
                        fifo_rd_en = egress_handshake;
                    end else begin
                        orc_req    = 5'b00000;
                        fifo_rd_en = 1'b0;
                    end
                end

                flexnoc_pkg::IPC_BODY: begin
                    if (fifo_valid) begin
                        case (current_flit_type)
                            flexnoc_pkg::FLIT_BODY,
                            flexnoc_pkg::FLIT_TAIL: begin
                                orc_req    = latched_route;
                                fifo_rd_en = egress_handshake;
                            end
                            default: begin
                                // Unexpected HEAD (ANOM-06) or SINGLE mid-packet
                                orc_req    = 5'b00000;
                                fifo_rd_en = 1'b0;
                            end
                        endcase
                    end else begin
                        // Intra-packet bubble: suppress request so ORC suppresses out_valid
                        orc_req    = 5'b00000;
                        fifo_rd_en = 1'b0;
                    end
                end

                flexnoc_pkg::IPC_ERROR: begin
                    orc_req    = 5'b00000;
                    fifo_rd_en = 1'b0;
                end

                default: begin
                    orc_req    = 5'b00000;
                    fifo_rd_en = 1'b0;
                end
            endcase
        end
    end

    // --------------------------------------------------------------------------
    // Sequential State Machine & Context Registers
    // --------------------------------------------------------------------------
    wire [4:0] flit_count_plus1 = (flit_count == 5'd31) ? 5'd31 : (flit_count + 5'd1);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state              <= flexnoc_pkg::IPC_IDLE;
            flit_count         <= 5'd0;
            decoded_len        <= 5'd0;
            latched_pkt_id     <= 8'd0;
            latched_route      <= 5'b00000;
            status_framing_err <= 1'b0;
            status_route_err   <= 1'b0;
        end else begin
            case (state)
                // --------------------------------------------------------------
                // IPC_IDLE: Awaiting valid incoming flit
                // --------------------------------------------------------------
                flexnoc_pkg::IPC_IDLE: begin
                    flit_count <= 5'd0;
                    if (fifo_valid) begin
                        case (current_flit_type)
                            flexnoc_pkg::FLIT_HEAD: begin
                                decoded_len   <= curr_decoded_len;
                                latched_pkt_id <= curr_header_pkt_id;
                                latched_route  <= computed_route;
                                if (computed_route_err) begin
                                    status_route_err <= 1'b1;
                                end
                                if (egress_handshake) begin
                                    flit_count <= 5'd1;
                                    state      <= flexnoc_pkg::IPC_BODY;
                                end else begin
                                    state      <= flexnoc_pkg::IPC_HEADER;
                                end
                            end

                            flexnoc_pkg::FLIT_SINGLE: begin
                                latched_pkt_id <= curr_header_pkt_id;
                                latched_route  <= computed_route;
                                if (computed_route_err) begin
                                    status_route_err <= 1'b1;
                                end
                                if (egress_handshake) begin
                                    state         <= flexnoc_pkg::IPC_IDLE;
                                    latched_route <= 5'b00000;
                                end else begin
                                    state         <= flexnoc_pkg::IPC_HEADER;
                                end
                            end

                            default: begin
                                // ANOM-04 (Orphan BODY) or ANOM-05 (Orphan TAIL)
                                status_framing_err <= 1'b1;
                                state              <= flexnoc_pkg::IPC_ERROR;
                            end
                        endcase
                    end
                end

                // --------------------------------------------------------------
                // IPC_HEADER: Header/Single waiting for grant and egress readiness
                // --------------------------------------------------------------
                flexnoc_pkg::IPC_HEADER: begin
                    if (egress_handshake) begin
                        if (current_flit_type == flexnoc_pkg::FLIT_SINGLE) begin
                            state         <= flexnoc_pkg::IPC_IDLE;
                            latched_route <= 5'b00000;
                        end else begin
                            flit_count <= 5'd1;
                            state      <= flexnoc_pkg::IPC_BODY;
                        end
                    end
                end

                // --------------------------------------------------------------
                // IPC_BODY: Streaming body/tail flits under active lock
                // --------------------------------------------------------------
                flexnoc_pkg::IPC_BODY: begin
                    if (fifo_valid) begin
                        case (current_flit_type)
                            flexnoc_pkg::FLIT_BODY: begin
                                // Check Packet ID consistency (ANOM-07)
                                if (curr_stream_pkt_id != latched_pkt_id) begin
                                    status_framing_err <= 1'b1;
                                end
                                if (egress_handshake) begin
                                    // Check excess BODY flits (ANOM-03)
                                    if (flit_count >= decoded_len) begin
                                        status_framing_err <= 1'b1;
                                    end
                                    flit_count <= flit_count_plus1;
                                end
                            end

                            flexnoc_pkg::FLIT_TAIL: begin
                                // Check Packet ID consistency (ANOM-07)
                                if (curr_stream_pkt_id != latched_pkt_id) begin
                                    status_framing_err <= 1'b1;
                                end
                                if (egress_handshake) begin
                                    // Length verification on TAIL arrival
                                    if (flit_count_plus1 < decoded_len) begin
                                        // ANOM-01: Early TAIL
                                        status_framing_err <= 1'b1;
                                    end else if (flit_count_plus1 > decoded_len) begin
                                        // ANOM-03: Excess TAIL
                                        status_framing_err <= 1'b1;
                                    end
                                    // Lock in ORC releases simultaneously on this clock edge
                                    flit_count    <= 5'd0;
                                    latched_route <= 5'b00000;
                                    state         <= flexnoc_pkg::IPC_IDLE;
                                end
                            end

                            flexnoc_pkg::FLIT_HEAD: begin
                                // ANOM-06: Unexpected HEAD during packet streaming
                                status_framing_err <= 1'b1;
                                state              <= flexnoc_pkg::IPC_ERROR;
                            end

                            default: begin
                                // Unexpected SINGLE during packet streaming
                                status_framing_err <= 1'b1;
                                state              <= flexnoc_pkg::IPC_ERROR;
                            end
                        endcase
                    end
                end

                // --------------------------------------------------------------
                // IPC_ERROR: Framing error latched; holds until reset
                // --------------------------------------------------------------
                flexnoc_pkg::IPC_ERROR: begin
                    // Latches error status persistently until rst_n = 0
                    status_framing_err <= 1'b1;
                end

                default: begin
                    state <= flexnoc_pkg::IPC_IDLE;
                end
            endcase
        end
    end

    // --------------------------------------------------------------------------
    // Simulation Assertions & Invariant Checks
    // --------------------------------------------------------------------------
    `ifndef SYNTHESIS
    always_comb begin
        if (rst_n) begin
            // Invariant 1: At most one egress port requested
            assert ($onehot0(orc_req)) else
                $error("[IPC] Invariant violation: Multiple egress ports requested! orc_req=%b", orc_req);

            // Invariant 2: In IDLE, flit count must be 0
            if (state == flexnoc_pkg::IPC_IDLE) begin
                assert (flit_count == 5'd0) else
                    $error("[IPC] Invariant violation: flit_count != 0 in IPC_IDLE! flit_count=%0d", flit_count);
            end

            // Invariant 3: In BODY, latched route must be valid one-hot
            if (state == flexnoc_pkg::IPC_BODY) begin
                assert ($onehot(latched_route)) else
                    $error("[IPC] Invariant violation: latched_route is not onehot in IPC_BODY! route=%b", latched_route);
            end
        end
    end
    `endif

endmodule

`default_nettype wire
