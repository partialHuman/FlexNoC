// ==============================================================================
// File: flexnoc_pkg.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: Global package defining parameters, enumerations, structures,
//              and helper utility functions for FlexNoC routers and mesh.
//              Supports v0.1.0/v0.2.0 baseline and v0.3.0 multi-flit framing.
// ==============================================================================

`timescale 1ns/1ps

`ifndef FLEXNOC_PKG_SV
`define FLEXNOC_PKG_SV

/* verilator lint_off UNUSEDPARAM */
/* verilator lint_off UNUSEDSIGNAL */
package flexnoc_pkg;

    // --------------------------------------------------------------------------
    // Default Global Parameters (v0.1.0 / v0.2.0 Baseline Preserved)
    // --------------------------------------------------------------------------
    localparam int unsigned DEFAULT_FLIT_WIDTH    = 32;
    localparam int unsigned DEFAULT_X_WIDTH       = 2;
    localparam int unsigned DEFAULT_Y_WIDTH       = 2;
    localparam int unsigned DEFAULT_PKT_ID_WIDTH  = 8;
    localparam int unsigned DEFAULT_PAYLOAD_WIDTH = DEFAULT_FLIT_WIDTH 
                                                  - (2 * DEFAULT_X_WIDTH) 
                                                  - (2 * DEFAULT_Y_WIDTH) 
                                                  - DEFAULT_PKT_ID_WIDTH; // 16 bits
    localparam int unsigned DEFAULT_FIFO_DEPTH    = 4;

    // --------------------------------------------------------------------------
    // Router Port Identifiers
    // --------------------------------------------------------------------------
    localparam int unsigned NUM_PORTS = 5;

    typedef enum logic [2:0] {
        PORT_LOCAL = 3'd0,
        PORT_NORTH = 3'd1,
        PORT_EAST  = 3'd2,
        PORT_SOUTH = 3'd3,
        PORT_WEST  = 3'd4
    } port_id_e;

    // --------------------------------------------------------------------------
    // v0.3.0 Multi-Flit Framing Types and Encodings
    // --------------------------------------------------------------------------
    localparam int unsigned FLIT_TYPE_WIDTH       = 2;
    localparam int unsigned WIRE_LEN_WIDTH        = 4; // 4-bit link encoding: (L - 1)
    localparam int unsigned DECODED_LEN_WIDTH     = 5; // 5-bit register: 1..16 flits
    localparam int unsigned FLIT_COUNT_WIDTH      = 5; // 5-bit counter: 1..31, saturates at 31
    localparam int unsigned MIN_PKT_LEN           = 1;
    localparam int unsigned MAX_PKT_LEN           = 16;
    localparam logic [FLIT_COUNT_WIDTH-1:0] FLIT_COUNT_MAX = 5'd31;

    // Specialized Payload Bit-Widths
    localparam int unsigned HEAD_PAYLOAD_WIDTH   = 10; // Bits [9:0] in FLIT_HEAD
    localparam int unsigned STREAM_PAYLOAD_WIDTH = 22; // Bits [21:0] in FLIT_BODY and FLIT_TAIL
    localparam int unsigned SINGLE_PAYLOAD_WIDTH = 14; // Bits [13:0] in FLIT_SINGLE

    // Watchdog Hang Alert Timeout Parameters
    localparam int unsigned DEFAULT_HANG_TIMEOUT_CYCLES = 10000;
    localparam int unsigned HANG_TIMEOUT_CYCLES         = DEFAULT_HANG_TIMEOUT_CYCLES;
    localparam int unsigned HANG_COUNTER_WIDTH          = 14; // 2^14 = 16384 >= 10000

    // Canonical 2-bit Flit Framing Enumeration
    typedef enum logic [1:0] {
        FLIT_HEAD   = 2'b00, // Initiates multi-flit packet, locks output reservation
        FLIT_BODY   = 2'b01, // Intermediate sequential data flit along locked path
        FLIT_TAIL   = 2'b10, // Concludes multi-flit packet, releases output reservation
        FLIT_SINGLE = 2'b11  // Autonomous 1-flit transaction, zero persistent lock
    } flit_type_e;

    // Ingress Port Controller (IPC) FSM State Enumeration
    typedef enum logic [2:0] {
        IPC_IDLE   = 3'b000, // Ingress buffer empty or awaiting new packet header
        IPC_HEADER = 3'b001, // Header flit at FIFO head, computing route and requesting ORC
        IPC_BODY   = 3'b010, // Multi-flit packet locked; streaming body flits
        IPC_TAIL   = 3'b011, // Final flit at head of FIFO; awaiting release handshake
        IPC_ERROR  = 3'b100  // Framing anomaly detected; holding diagnostic error
    } ipc_state_e;

    // Canonical Framing Anomaly Identifiers (ANOM-01 through ANOM-09)
    typedef enum logic [3:0] {
        ANOM_NONE                  = 4'd0,
        ANOM_01_EARLY_TAIL         = 4'd1, // ANOM-01: flit_count_next < decoded_len on FLIT_TAIL
        ANOM_02_MISSING_TAIL       = 4'd2, // ANOM-02: flit_count >= decoded_len and sender pauses without TAIL
        ANOM_03_EXCESS_BODY        = 4'd3, // ANOM-03: FLIT_BODY arrives when flit_count >= decoded_len
        ANOM_04_ORPHAN_BODY        = 4'd4, // ANOM-04: FLIT_BODY presented in IPC_IDLE
        ANOM_05_ORPHAN_TAIL        = 4'd5, // ANOM-05: FLIT_TAIL presented in IPC_IDLE
        ANOM_06_UNEXPECTED_HEAD    = 4'd6, // ANOM-06: FLIT_HEAD arrives during IPC_BODY or IPC_TAIL
        ANOM_07_PKT_ID_MISMATCH    = 4'd7, // ANOM-07: flit.pkt_id != latched_pkt_id during streaming
        ANOM_08_DEST_OUT_OF_BOUNDS = 4'd8, // ANOM-08: dest_x >= MESH_WIDTH or dest_y >= MESH_HEIGHT
        ANOM_09_UNKNOWN_FLIT_TYPE  = 4'd9  // ANOM-09: unmapped / metavalue flit_type in simulation
    } framing_anomaly_e;

    // --------------------------------------------------------------------------
    // Length Decoding and Counter Helper Functions
    // --------------------------------------------------------------------------

    // Decodes 4-bit wire length 4'(L - 1) into 5-bit register 5'd1..5'd16
    function automatic logic [DECODED_LEN_WIDTH-1:0] decode_pkt_len(
        input logic [WIRE_LEN_WIDTH-1:0] wire_len
    );
        decode_pkt_len = {1'b0, wire_len} + 5'd1;
    endfunction

    // Encodes 5-bit register length (1..16) into 4-bit wire representation 4'(L - 1)
    function automatic logic [WIRE_LEN_WIDTH-1:0] encode_pkt_len(
        input logic [DECODED_LEN_WIDTH-1:0] pkt_len
    );
        encode_pkt_len = (pkt_len > 5'd0) ? (pkt_len[WIRE_LEN_WIDTH-1:0] - 4'd1) : 4'd0;
    endfunction

    // Combinational next-state flit counter logic with saturation at 31
    function automatic logic [FLIT_COUNT_WIDTH-1:0] compute_flit_count_next(
        input logic [FLIT_COUNT_WIDTH-1:0] current_count,
        input flit_type_e                  f_type,
        input logic                        handshake_fire
    );
        if (!handshake_fire) begin
            compute_flit_count_next = current_count;
        end else begin
            case (f_type)
                FLIT_HEAD:   compute_flit_count_next = 5'd1;
                FLIT_BODY:   compute_flit_count_next = (current_count == FLIT_COUNT_MAX) ? FLIT_COUNT_MAX : (current_count + 5'd1);
                FLIT_TAIL:   compute_flit_count_next = (current_count == FLIT_COUNT_MAX) ? FLIT_COUNT_MAX : (current_count + 5'd1);
                FLIT_SINGLE: compute_flit_count_next = 5'd1;
                default:     compute_flit_count_next = current_count;
            endcase
        end
    endfunction

    // --------------------------------------------------------------------------
    // Flit Construction Helpers (v0.3.0 Multi-Flit Formats)
    // --------------------------------------------------------------------------

    // Constructs a 32-bit HEADER FLIT (flit_type = 2'b00)
    function automatic logic [DEFAULT_FLIT_WIDTH-1:0] create_head_flit(
        input logic [DEFAULT_X_WIDTH-1:0]      dx,
        input logic [DEFAULT_Y_WIDTH-1:0]      dy,
        input logic [DEFAULT_X_WIDTH-1:0]      sx,
        input logic [DEFAULT_Y_WIDTH-1:0]      sy,
        input logic [DEFAULT_PKT_ID_WIDTH-1:0] id,
        input logic [WIRE_LEN_WIDTH-1:0]       len_enc, // 4-bit wire encoding: L - 1
        input logic [HEAD_PAYLOAD_WIDTH-1:0]   pld      // 10-bit payload
    );
        create_head_flit = {FLIT_HEAD, dx, dy, sx, sy, id, len_enc, pld};
    endfunction

    // Constructs a 32-bit BODY FLIT (flit_type = 2'b01)
    function automatic logic [DEFAULT_FLIT_WIDTH-1:0] create_body_flit(
        input logic [DEFAULT_PKT_ID_WIDTH-1:0]  id,
        input logic [STREAM_PAYLOAD_WIDTH-1:0]  pld      // 22-bit payload
    );
        create_body_flit = {FLIT_BODY, id, pld};
    endfunction

    // Constructs a 32-bit TAIL FLIT (flit_type = 2'b10)
    function automatic logic [DEFAULT_FLIT_WIDTH-1:0] create_tail_flit(
        input logic [DEFAULT_PKT_ID_WIDTH-1:0]  id,
        input logic [STREAM_PAYLOAD_WIDTH-1:0]  pld      // 22-bit payload
    );
        create_tail_flit = {FLIT_TAIL, id, pld};
    endfunction

    // Constructs a 32-bit SINGLE FLIT (flit_type = 2'b11)
    function automatic logic [DEFAULT_FLIT_WIDTH-1:0] create_single_flit(
        input logic [DEFAULT_X_WIDTH-1:0]      dx,
        input logic [DEFAULT_Y_WIDTH-1:0]      dy,
        input logic [DEFAULT_X_WIDTH-1:0]      sx,
        input logic [DEFAULT_Y_WIDTH-1:0]      sy,
        input logic [DEFAULT_PKT_ID_WIDTH-1:0] id,
        input logic [SINGLE_PAYLOAD_WIDTH-1:0] pld      // 14-bit payload
    );
        create_single_flit = {FLIT_SINGLE, dx, dy, sx, sy, id, pld};
    endfunction

    // --------------------------------------------------------------------------
    // Flit Field Extraction Helpers (v0.3.0)
    // --------------------------------------------------------------------------

    function automatic flit_type_e get_flit_type(
        input logic [DEFAULT_FLIT_WIDTH-1:0] flit
    );
        get_flit_type = flit_type_e'(flit[31:30]);
    endfunction

    function automatic logic [DEFAULT_PKT_ID_WIDTH-1:0] get_flit_pkt_id(
        input logic [DEFAULT_FLIT_WIDTH-1:0] flit
    );
        case (flit[31:30])
            FLIT_HEAD,
            FLIT_SINGLE: get_flit_pkt_id = flit[21:14];
            FLIT_BODY,
            FLIT_TAIL:   get_flit_pkt_id = flit[29:22];
            default:     get_flit_pkt_id = flit[21:14];
        endcase
    endfunction

    function automatic logic [WIRE_LEN_WIDTH-1:0] get_head_wire_len(
        input logic [DEFAULT_FLIT_WIDTH-1:0] flit
    );
        get_head_wire_len = flit[13:10];
    endfunction

    function automatic logic [DECODED_LEN_WIDTH-1:0] get_head_decoded_len(
        input logic [DEFAULT_FLIT_WIDTH-1:0] flit
    );
        get_head_decoded_len = decode_pkt_len(flit[13:10]);
    endfunction

    // --------------------------------------------------------------------------
    // Legacy Helper Functions (v0.1.0 / v0.2.0 Backward Compatibility Preserved)
    // --------------------------------------------------------------------------
    function automatic logic [DEFAULT_FLIT_WIDTH-1:0] create_flit(
        input logic [DEFAULT_X_WIDTH-1:0]       dx,
        input logic [DEFAULT_Y_WIDTH-1:0]       dy,
        input logic [DEFAULT_X_WIDTH-1:0]       sx,
        input logic [DEFAULT_Y_WIDTH-1:0]       sy,
        input logic [DEFAULT_PKT_ID_WIDTH-1:0]  id,
        input logic [DEFAULT_PAYLOAD_WIDTH-1:0] pld
    );
        create_flit = {dx, dy, sx, sy, id, pld};
    endfunction

    function automatic logic [DEFAULT_PAYLOAD_WIDTH-1:0] get_payload(
        input logic [DEFAULT_FLIT_WIDTH-1:0] flit
    );
        get_payload = flit[DEFAULT_PAYLOAD_WIDTH-1:0];
    endfunction

endpackage : flexnoc_pkg
/* verilator lint_on UNUSEDPARAM */
/* verilator lint_on UNUSEDSIGNAL */

`endif // FLEXNOC_PKG_SV
