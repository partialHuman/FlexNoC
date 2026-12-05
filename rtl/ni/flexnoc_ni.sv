// ==============================================================================
// File: flexnoc_ni.sv
// Project: FlexNoC - Configurable Network-on-Chip
// Description: FlexNoC v0.3.0 Network Interface (NI).
//              C3 Scope: TX path (TX_IDLE, TX_COLLECT, TX_ABORT, TX_INJECT),
//              F-R3-01 timeout-boundary priority, C1 tx_pkt_buffer integration,
//              and C2 tx_skid_buffer integration.
//              C4 Scope: Cut-through RX path (RX_IDLE, RX_STREAM_BODY,
//              RX_STREAM_TAIL, RX_ERROR), input_fifo elastic buffer, and
//              canonical framing anomaly detection/containment.
// ==============================================================================

`timescale 1ns/1ps
`default_nettype none

module flexnoc_ni #(
    parameter int unsigned DATA_WIDTH            = flexnoc_pkg::DEFAULT_FLIT_WIDTH,
    parameter int unsigned X_WIDTH               = flexnoc_pkg::DEFAULT_X_WIDTH,
    parameter int unsigned Y_WIDTH               = flexnoc_pkg::DEFAULT_Y_WIDTH,
    parameter int unsigned FIFO_DEPTH            = flexnoc_pkg::DEFAULT_FIFO_DEPTH,
    parameter int unsigned PKT_BUF_DEPTH         = flexnoc_pkg::MAX_PKT_LEN,
    parameter int unsigned NI_NODE_X             = 0,
    parameter int unsigned NI_NODE_Y             = 0,
    parameter int unsigned MESH_WIDTH            = 2,
    parameter int unsigned MESH_HEIGHT           = 2,
    parameter int unsigned ENDPOINT_HANG_TIMEOUT = 500
)(
    input  wire                                           clk,
    input  wire                                           rst_n,

    // --------------------------------------------------------------------------
    // Endpoint Transmit (TX) Interface
    // --------------------------------------------------------------------------
    input  wire                                           tx_req_valid,
    output wire                                           tx_req_ready,
    input  wire [X_WIDTH-1:0]                             tx_dest_x,
    input  wire [Y_WIDTH-1:0]                             tx_dest_y,
    input  wire [flexnoc_pkg::DEFAULT_PKT_ID_WIDTH-1:0]   tx_pkt_id,
    input  wire [flexnoc_pkg::DECODED_LEN_WIDTH-1:0]      tx_len,
    input  wire [flexnoc_pkg::SINGLE_PAYLOAD_WIDTH-1:0]   tx_head_payload,

    input  wire                                           tx_data_valid,
    output wire                                           tx_data_ready,
    input  wire [flexnoc_pkg::STREAM_PAYLOAD_WIDTH-1:0]   tx_data,

    output logic                                          tx_done,
    output logic                                          tx_error,

    // --------------------------------------------------------------------------
    // Endpoint Receive (RX) Interface (C4 Cut-Through)
    // --------------------------------------------------------------------------
    output wire                                           rx_rsp_valid,
    input  wire                                           rx_rsp_ready,
    output wire [X_WIDTH-1:0]                             rx_src_x,
    output wire [Y_WIDTH-1:0]                             rx_src_y,
    output wire [flexnoc_pkg::DEFAULT_PKT_ID_WIDTH-1:0]   rx_pkt_id,
    output wire [flexnoc_pkg::DECODED_LEN_WIDTH-1:0]      rx_len,
    output wire [flexnoc_pkg::SINGLE_PAYLOAD_WIDTH-1:0]   rx_head_payload,

    output wire                                           rx_data_valid,
    input  wire                                           rx_data_ready,
    output wire [flexnoc_pkg::STREAM_PAYLOAD_WIDTH-1:0]   rx_data,
    output wire                                           rx_last,
    output logic                                          rx_error,

    // --------------------------------------------------------------------------
    // Router Local Port Interface
    // --------------------------------------------------------------------------
    output wire [DATA_WIDTH-1:0]                          in_local_data,
    output wire                                           in_local_valid,
    input  wire                                           in_local_ready,

    input  wire [DATA_WIDTH-1:0]                          out_local_data,
    input  wire                                           out_local_valid,
    output wire                                           out_local_ready,

    // --------------------------------------------------------------------------
    // Readiness & Diagnostics
    // --------------------------------------------------------------------------
    input  wire                                           system_init_done,
    output wire                                           ni_ready,
    output logic [3:0]                                    status_framing_err,
    output wire                                           status_tx_busy,
    output wire                                           status_rx_busy
);

    // --------------------------------------------------------------------------
    // Compile-time Parameter Validation
    // --------------------------------------------------------------------------
    initial begin
        if (DATA_WIDTH != flexnoc_pkg::DEFAULT_FLIT_WIDTH) begin
            $fatal(1, "[flexnoc_ni] DATA_WIDTH must be 32. Provided = %0d", DATA_WIDTH);
        end
        if (FIFO_DEPTH < 2) begin
            $fatal(1, "[flexnoc_ni] FIFO_DEPTH must be >= 2. Provided = %0d", FIFO_DEPTH);
        end
        if (PKT_BUF_DEPTH < flexnoc_pkg::MAX_PKT_LEN) begin
            $fatal(1, "[flexnoc_ni] PKT_BUF_DEPTH must be >= MAX_PKT_LEN (16). Provided = %0d", PKT_BUF_DEPTH);
        end
        if (ENDPOINT_HANG_TIMEOUT < 1) begin
            $fatal(1, "[flexnoc_ni] ENDPOINT_HANG_TIMEOUT must be >= 1. Provided = %0d", ENDPOINT_HANG_TIMEOUT);
        end
    end

    // --------------------------------------------------------------------------
    // TX State Machine & Internal Signals
    // --------------------------------------------------------------------------
    typedef enum logic [1:0] {
        TX_IDLE    = 2'd0,
        TX_COLLECT = 2'd1,
        TX_ABORT   = 2'd2,
        TX_INJECT  = 2'd3
    } tx_state_e;

    localparam int unsigned WD_WIDTH = $clog2(ENDPOINT_HANG_TIMEOUT + 1);

    tx_state_e                                           tx_state;
    logic [flexnoc_pkg::DEFAULT_PKT_ID_WIDTH-1:0]        tx_latched_pid;
    logic [flexnoc_pkg::DECODED_LEN_WIDTH-1:0]           tx_latched_len;
    logic [flexnoc_pkg::FLIT_COUNT_WIDTH-1:0]            collect_idx;
    logic [WD_WIDTH-1:0]                                 watchdog_cnt;

    // C1 TX Packet Buffer Signals
    logic [DATA_WIDTH-1:0]                               pkt_buf_push_data;
    logic                                                pkt_buf_push_valid;
    wire                                                 pkt_buf_push_ready;
    wire  [DATA_WIDTH-1:0]                               pkt_buf_pop_data;
    wire                                                 pkt_buf_pop_valid;
    wire                                                 pkt_buf_pop_ready;
    wire                                                 pkt_buf_empty;
    /* verilator lint_off UNUSEDSIGNAL */
    wire                                                 pkt_buf_full;
    wire  [$clog2(PKT_BUF_DEPTH+1)-1:0]                  pkt_buf_count;
    /* verilator lint_on UNUSEDSIGNAL */
    wire                                                 pkt_buf_flush;

    // C2 TX Skid Buffer Signals
    wire                                                 skid_in_valid;
    wire                                                 skid_in_ready;
    wire                                                 skid_empty;
    /* verilator lint_off UNUSEDSIGNAL */
    wire                                                 skid_full;
    /* verilator lint_on UNUSEDSIGNAL */
    wire  [1:0]                                          skid_count;
    wire                                                 skid_valid;

    assign skid_valid = !skid_empty;

    // --------------------------------------------------------------------------
    // Request & Handshake Validation Equations
    // --------------------------------------------------------------------------
    wire tx_req_valid_len  = (tx_len >= flexnoc_pkg::DECODED_LEN_WIDTH'(flexnoc_pkg::MIN_PKT_LEN)) &&
                             (tx_len <= flexnoc_pkg::DECODED_LEN_WIDTH'(flexnoc_pkg::MAX_PKT_LEN));
    wire tx_req_valid_dest = (32'(tx_dest_x) < MESH_WIDTH) &&
                             (32'(tx_dest_y) < MESH_HEIGHT);
    wire tx_req_legal      = tx_req_valid_len && tx_req_valid_dest;

    assign tx_req_ready  = system_init_done && (tx_state == TX_IDLE) && pkt_buf_empty && !skid_valid;
    assign tx_data_ready = (tx_state == TX_COLLECT) && pkt_buf_push_ready;

    wire tx_req_fire     = tx_req_valid  && tx_req_ready;
    wire tx_data_fire    = tx_data_valid && tx_data_ready;
    wire watchdog_hit    = (tx_state == TX_COLLECT) && (watchdog_cnt == WD_WIDTH'(ENDPOINT_HANG_TIMEOUT));
    wire local_tail_fire = (tx_state == TX_INJECT) && pkt_buf_empty && (skid_count == 2'd1) &&
                           in_local_valid && in_local_ready;

    // --------------------------------------------------------------------------
    // Combinational Packet Buffer Push & Skid Injection Routing
    // --------------------------------------------------------------------------
    assign pkt_buf_flush = (tx_state == TX_ABORT);

    always_comb begin
        pkt_buf_push_valid = 1'b0;
        pkt_buf_push_data  = {DATA_WIDTH{1'b0}};

        if ((tx_state == TX_IDLE) && tx_req_fire && tx_req_legal) begin
            pkt_buf_push_valid = 1'b1;
            if (tx_len == flexnoc_pkg::DECODED_LEN_WIDTH'(1)) begin
                pkt_buf_push_data = {
                    flexnoc_pkg::FLIT_SINGLE,
                    tx_dest_x,
                    tx_dest_y,
                    X_WIDTH'(NI_NODE_X),
                    Y_WIDTH'(NI_NODE_Y),
                    tx_pkt_id,
                    tx_head_payload
                };
            end else begin
                pkt_buf_push_data = {
                    flexnoc_pkg::FLIT_HEAD,
                    tx_dest_x,
                    tx_dest_y,
                    X_WIDTH'(NI_NODE_X),
                    Y_WIDTH'(NI_NODE_Y),
                    tx_pkt_id,
                    flexnoc_pkg::encode_pkt_len(tx_len),
                    tx_head_payload[flexnoc_pkg::HEAD_PAYLOAD_WIDTH-1:0]
                };
            end
        end else if ((tx_state == TX_COLLECT) && tx_data_fire) begin
            pkt_buf_push_valid = 1'b1;
            if (collect_idx == tx_latched_len) begin
                pkt_buf_push_data = {flexnoc_pkg::FLIT_TAIL, tx_latched_pid, tx_data};
            end else begin
                pkt_buf_push_data = {flexnoc_pkg::FLIT_BODY, tx_latched_pid, tx_data};
            end
        end
    end

    // Autonomous TX_INJECT -> Skid -> Router Local Port
    assign skid_in_valid     = (tx_state == TX_INJECT) && pkt_buf_pop_valid;
    assign pkt_buf_pop_ready = (tx_state == TX_INJECT) && skid_in_ready;

    // --------------------------------------------------------------------------
    // C1 TX Packet Buffer Instance
    // --------------------------------------------------------------------------
    tx_pkt_buffer #(
        .DATA_WIDTH(DATA_WIDTH),
        .DEPTH     (PKT_BUF_DEPTH)
    ) u_tx_pkt_buf (
        .clk       (clk),
        .rst_n     (rst_n),
        .flush     (pkt_buf_flush),
        .push_data (pkt_buf_push_data),
        .push_valid(pkt_buf_push_valid),
        .push_ready(pkt_buf_push_ready),
        .pop_data  (pkt_buf_pop_data),
        .pop_valid (pkt_buf_pop_valid),
        .pop_ready (pkt_buf_pop_ready),
        .empty     (pkt_buf_empty),
        .full      (pkt_buf_full),
        .count     (pkt_buf_count)
    );

    // --------------------------------------------------------------------------
    // C2 Two-Entry TX Skid Buffer Instance
    // --------------------------------------------------------------------------
    tx_skid_buffer #(
        .DATA_WIDTH(DATA_WIDTH)
    ) u_tx_skid (
        .clk      (clk),
        .rst_n    (rst_n),
        .in_data  (pkt_buf_pop_data),
        .in_valid (skid_in_valid),
        .in_ready (skid_in_ready),
        .out_data (in_local_data),
        .out_valid(in_local_valid),
        .out_ready(in_local_ready),
        .empty    (skid_empty),
        .full     (skid_full),
        .count    (skid_count)
    );

    // --------------------------------------------------------------------------
    // TX Sequential FSM & F-R3-01 Watchdog Priority
    // --------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_state       <= TX_IDLE;
            tx_latched_pid <= '0;
            tx_latched_len <= '0;
            collect_idx    <= '0;
            watchdog_cnt   <= '0;
            tx_done        <= 1'b0;
            tx_error       <= 1'b0;
        end else begin
            // Default 1-cycle completion/error pulses
            tx_done  <= 1'b0;
            tx_error <= 1'b0;

            case (tx_state)
                TX_IDLE: begin
                    watchdog_cnt <= '0;
                    if (tx_req_fire) begin
                        if (!tx_req_legal) begin
                            tx_error <= 1'b1;
                            tx_state <= TX_IDLE;
                        end else begin
                            tx_latched_pid <= tx_pkt_id;
                            tx_latched_len <= tx_len;
                            if (tx_len == flexnoc_pkg::DECODED_LEN_WIDTH'(1)) begin
                                tx_state <= TX_INJECT;
                            end else begin
                                collect_idx <= flexnoc_pkg::FLIT_COUNT_WIDTH'(2);
                                tx_state    <= TX_COLLECT;
                            end
                        end
                    end
                end

                TX_COLLECT: begin
                    // F-R3-01 Priority:
                    //   1. !rst_n (above)
                    //   2. tx_data_fire (strictly beats watchdog_hit)
                    //   3. !tx_data_fire && watchdog_hit
                    //   4. Increment watchdog_cnt
                    if (tx_data_fire) begin
                        watchdog_cnt <= '0;
                        if (collect_idx == tx_latched_len) begin
                            tx_state <= TX_INJECT;
                        end else begin
                            collect_idx <= collect_idx + 1'b1;
                        end
                    end else if (watchdog_hit) begin
                        watchdog_cnt <= '0;
                        tx_error     <= 1'b1;
                        tx_state     <= TX_ABORT;
                    end else begin
                        watchdog_cnt <= watchdog_cnt + 1'b1;
                    end
                end

                TX_ABORT: begin
                    // pkt_buf_flush=1 synchronously clears u_tx_pkt_buf on this posedge
                    watchdog_cnt <= '0;
                    tx_state     <= TX_IDLE;
                end

                TX_INJECT: begin
                    if (local_tail_fire) begin
                        tx_done  <= 1'b1;
                        tx_state <= TX_IDLE;
                    end
                end

                default: begin
                    tx_state <= TX_IDLE;
                end
            endcase
        end
    end

    // --------------------------------------------------------------------------
    // C4 Cut-Through RX Elastic Buffer & FSM
    // --------------------------------------------------------------------------
    typedef enum logic [1:0] {
        RX_IDLE        = 2'd0,
        RX_STREAM_BODY = 2'd1,
        RX_STREAM_TAIL = 2'd2,
        RX_ERROR       = 2'd3
    } rx_state_e;

    rx_state_e                                           rx_state;
    logic [flexnoc_pkg::DEFAULT_PKT_ID_WIDTH-1:0]        rx_latched_pid;
    logic [flexnoc_pkg::DECODED_LEN_WIDTH-1:0]           rx_decoded_len;
    logic [flexnoc_pkg::FLIT_COUNT_WIDTH-1:0]            rx_flit_idx;

    wire [DATA_WIDTH-1:0]                                rx_fifo_pop_data;
    wire                                                 rx_fifo_pop_valid;
    logic                                                rx_fifo_pop_ready;
    wire                                                 rx_fifo_push_ready;
    wire                                                 rx_fifo_empty;
    /* verilator lint_off UNUSEDSIGNAL */
    wire                                                 rx_fifo_full;
    wire [$clog2(FIFO_DEPTH+1)-1:0]                      rx_fifo_count;
    /* verilator lint_on UNUSEDSIGNAL */

    input_fifo #(
        .DATA_WIDTH (DATA_WIDTH),
        .DEPTH      (FIFO_DEPTH)
    ) u_rx_fifo (
        .clk        (clk),
        .rst_n      (rst_n),
        .push_data  (out_local_data),
        .push_valid (out_local_valid),
        .push_ready (rx_fifo_push_ready),
        .pop_data   (rx_fifo_pop_data),
        .pop_valid  (rx_fifo_pop_valid),
        .pop_ready  (rx_fifo_pop_ready),
        .empty      (rx_fifo_empty),
        .full       (rx_fifo_full),
        .count      (rx_fifo_count)
    );

    // Strictly registered router backpressure (zero path from rx_*_ready)
    assign out_local_ready = rx_fifo_push_ready;

    // Head-of-FIFO flit field decoding (FWFT)
    wire flexnoc_pkg::flit_type_e rx_ftype = flexnoc_pkg::flit_type_e'(rx_fifo_pop_data[31:30]);
    wire [flexnoc_pkg::DEFAULT_PKT_ID_WIDTH-1:0] rx_flit_pid =
        ((rx_ftype == flexnoc_pkg::FLIT_BODY) || (rx_ftype == flexnoc_pkg::FLIT_TAIL))
        ? rx_fifo_pop_data[29:22]
        : rx_fifo_pop_data[21:14];
    wire [flexnoc_pkg::DECODED_LEN_WIDTH-1:0] rx_head_len =
        {1'b0, rx_fifo_pop_data[13:10]} + flexnoc_pkg::DECODED_LEN_WIDTH'(1);

    wire rx_is_head_or_single = (rx_ftype == flexnoc_pkg::FLIT_HEAD) ||
                                (rx_ftype == flexnoc_pkg::FLIT_SINGLE);
    wire rx_valid_body_flit   = (rx_ftype == flexnoc_pkg::FLIT_BODY) &&
                                (rx_flit_pid == rx_latched_pid);
    wire rx_valid_tail_flit   = (rx_ftype == flexnoc_pkg::FLIT_TAIL) &&
                                (rx_flit_pid == rx_latched_pid);

    // Cut-through endpoint presentation
    assign rx_rsp_valid = (rx_state == RX_IDLE) && rx_fifo_pop_valid && rx_is_head_or_single;
    assign rx_src_x     = rx_rsp_valid ? X_WIDTH'(rx_fifo_pop_data[25:24]) : {X_WIDTH{1'b0}};
    assign rx_src_y     = rx_rsp_valid ? Y_WIDTH'(rx_fifo_pop_data[23:22]) : {Y_WIDTH{1'b0}};
    assign rx_pkt_id    = rx_rsp_valid ? rx_fifo_pop_data[21:14] : {flexnoc_pkg::DEFAULT_PKT_ID_WIDTH{1'b0}};
    assign rx_len       = rx_rsp_valid
                        ? ((rx_ftype == flexnoc_pkg::FLIT_SINGLE) ? flexnoc_pkg::DECODED_LEN_WIDTH'(1) : rx_head_len)
                        : {flexnoc_pkg::DECODED_LEN_WIDTH{1'b0}};
    assign rx_head_payload = rx_rsp_valid
                           ? ((rx_ftype == flexnoc_pkg::FLIT_SINGLE)
                              ? rx_fifo_pop_data[13:0]
                              : {4'b0000, rx_fifo_pop_data[9:0]})
                           : {flexnoc_pkg::SINGLE_PAYLOAD_WIDTH{1'b0}};

    assign rx_data_valid = rx_fifo_pop_valid &&
                           (((rx_state == RX_STREAM_BODY) && rx_valid_body_flit) ||
                            ((rx_state == RX_STREAM_TAIL) && rx_valid_tail_flit));
    assign rx_data       = rx_data_valid ? rx_fifo_pop_data[21:0] : {flexnoc_pkg::STREAM_PAYLOAD_WIDTH{1'b0}};
    assign rx_last       = (rx_rsp_valid && (rx_ftype == flexnoc_pkg::FLIT_SINGLE)) ||
                           (rx_data_valid && (rx_state == RX_STREAM_TAIL));

    wire rx_rsp_fire  = rx_rsp_valid  && rx_rsp_ready;
    wire rx_data_fire = rx_data_valid && rx_data_ready;

    // Anomaly classification for RX_IDLE / RX_STREAM_BODY / RX_STREAM_TAIL
    logic                              rx_anom_hit;
    flexnoc_pkg::framing_anomaly_e     rx_anom_code;

    always_comb begin
        rx_anom_hit       = 1'b0;
        rx_anom_code      = flexnoc_pkg::ANOM_NONE;
        rx_fifo_pop_ready = 1'b0;

        case (rx_state)
            RX_IDLE: begin
                if (rx_fifo_pop_valid) begin
                    case (rx_ftype)
                        flexnoc_pkg::FLIT_SINGLE,
                        flexnoc_pkg::FLIT_HEAD: begin
                            rx_fifo_pop_ready = rx_rsp_ready;
                        end
                        flexnoc_pkg::FLIT_BODY: begin
                            rx_anom_hit  = 1'b1;
                            rx_anom_code = flexnoc_pkg::ANOM_04_ORPHAN_BODY;
                        end
                        flexnoc_pkg::FLIT_TAIL: begin
                            rx_anom_hit  = 1'b1;
                            rx_anom_code = flexnoc_pkg::ANOM_05_ORPHAN_TAIL;
                        end
                        default: begin
                            rx_anom_hit  = 1'b1;
                            rx_anom_code = flexnoc_pkg::ANOM_09_UNKNOWN_FLIT_TYPE;
                        end
                    endcase
                end
            end

            RX_STREAM_BODY: begin
                if (rx_fifo_pop_valid) begin
                    if (rx_valid_body_flit) begin
                        rx_fifo_pop_ready = rx_data_ready;
                    end else begin
                        rx_anom_hit = 1'b1;
                        if (rx_ftype == flexnoc_pkg::FLIT_TAIL) begin
                            rx_anom_code = flexnoc_pkg::ANOM_01_EARLY_TAIL;
                        end else if (rx_is_head_or_single) begin
                            rx_anom_code = flexnoc_pkg::ANOM_06_UNEXPECTED_HEAD;
                        end else if (rx_ftype == flexnoc_pkg::FLIT_BODY) begin
                            rx_anom_code = flexnoc_pkg::ANOM_07_PKT_ID_MISMATCH;
                        end else begin
                            rx_anom_code = flexnoc_pkg::ANOM_09_UNKNOWN_FLIT_TYPE;
                        end
                    end
                end
            end

            RX_STREAM_TAIL: begin
                if (rx_fifo_pop_valid) begin
                    if (rx_valid_tail_flit) begin
                        rx_fifo_pop_ready = rx_data_ready;
                    end else begin
                        rx_anom_hit = 1'b1;
                        if (rx_ftype == flexnoc_pkg::FLIT_BODY) begin
                            rx_anom_code = flexnoc_pkg::ANOM_03_EXCESS_BODY;
                        end else if (rx_is_head_or_single) begin
                            rx_anom_code = flexnoc_pkg::ANOM_06_UNEXPECTED_HEAD;
                        end else if (rx_ftype == flexnoc_pkg::FLIT_TAIL) begin
                            rx_anom_code = flexnoc_pkg::ANOM_07_PKT_ID_MISMATCH;
                        end else begin
                            rx_anom_code = flexnoc_pkg::ANOM_09_UNKNOWN_FLIT_TYPE;
                        end
                    end
                end
            end

            RX_ERROR: begin
                // Drain corrupted non-header flits until clean packet boundary or empty
                if (rx_fifo_pop_valid && (rx_is_head_or_single !== 1'b1)) begin
                    rx_fifo_pop_ready = 1'b1;
                end
            end

            default: begin
                rx_fifo_pop_ready = 1'b0;
            end
        endcase
    end

    // RX Sequential FSM
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_state           <= RX_IDLE;
            rx_latched_pid     <= {flexnoc_pkg::DEFAULT_PKT_ID_WIDTH{1'b0}};
            rx_decoded_len     <= {flexnoc_pkg::DECODED_LEN_WIDTH{1'b0}};
            rx_flit_idx        <= {flexnoc_pkg::FLIT_COUNT_WIDTH{1'b0}};
            rx_error           <= 1'b0;
            status_framing_err <= flexnoc_pkg::ANOM_NONE;
        end else begin
            rx_error <= 1'b0;

            case (rx_state)
                RX_IDLE: begin
                    if (rx_anom_hit) begin
                        rx_error           <= 1'b1;
                        status_framing_err <= rx_anom_code;
                        rx_state           <= RX_ERROR;
                    end else if (rx_rsp_fire) begin
                        status_framing_err <= flexnoc_pkg::ANOM_NONE;
                        if (rx_ftype == flexnoc_pkg::FLIT_HEAD) begin
                            rx_latched_pid <= rx_flit_pid;
                            rx_decoded_len <= rx_head_len;
                            rx_flit_idx    <= flexnoc_pkg::FLIT_COUNT_WIDTH'(2);
                            if (rx_head_len == flexnoc_pkg::DECODED_LEN_WIDTH'(2)) begin
                                rx_state <= RX_STREAM_TAIL;
                            end else begin
                                rx_state <= RX_STREAM_BODY;
                            end
                        end
                    end
                end

                RX_STREAM_BODY: begin
                    if (rx_anom_hit) begin
                        rx_error           <= 1'b1;
                        status_framing_err <= rx_anom_code;
                        rx_state           <= RX_ERROR;
                    end else if (rx_data_fire) begin
                        if (rx_flit_idx == (rx_decoded_len - flexnoc_pkg::DECODED_LEN_WIDTH'(1))) begin
                            rx_state    <= RX_STREAM_TAIL;
                            rx_flit_idx <= rx_flit_idx + flexnoc_pkg::FLIT_COUNT_WIDTH'(1);
                        end else begin
                            rx_flit_idx <= rx_flit_idx + flexnoc_pkg::FLIT_COUNT_WIDTH'(1);
                        end
                    end
                end

                RX_STREAM_TAIL: begin
                    if (rx_anom_hit) begin
                        rx_error           <= 1'b1;
                        status_framing_err <= rx_anom_code;
                        rx_state           <= RX_ERROR;
                    end else if (rx_data_fire) begin
                        rx_state <= RX_IDLE;
                    end
                end

                RX_ERROR: begin
                    if (!rx_fifo_pop_valid || (rx_is_head_or_single === 1'b1) || (rx_ftype === flexnoc_pkg::FLIT_TAIL)) begin
                        rx_state <= RX_IDLE;
                    end
                end

                default: begin
                    rx_state <= RX_IDLE;
                end
            endcase
        end
    end

    // --------------------------------------------------------------------------
    // Readiness & Diagnostics
    // --------------------------------------------------------------------------
    assign ni_ready       = rst_n && (tx_state == TX_IDLE) && (rx_state == RX_IDLE) &&
                            pkt_buf_empty && !skid_valid && rx_fifo_empty;
    assign status_tx_busy = (tx_state != TX_IDLE) || !pkt_buf_empty || skid_valid;
    assign status_rx_busy = (rx_state != RX_IDLE) || !rx_fifo_empty;

    // --------------------------------------------------------------------------
    // Simulation Invariants
    // --------------------------------------------------------------------------
    `ifndef SYNTHESIS
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // No checks during reset
        end else begin
            if (tx_done && tx_error) begin
                $error("[flexnoc_ni] Protocol violation: tx_done and tx_error asserted simultaneously.");
            end
            if ((tx_state == TX_COLLECT || tx_state == TX_ABORT) && in_local_valid) begin
                $error("[flexnoc_ni] Admission violation: in_local_valid active during TX_COLLECT/TX_ABORT.");
            end
            if (rx_rsp_valid && rx_data_valid) begin
                $error("[flexnoc_ni] RX violation: rx_rsp_valid and rx_data_valid asserted simultaneously.");
            end
            if ((rx_state == RX_ERROR) && (rx_rsp_valid || rx_data_valid)) begin
                $error("[flexnoc_ni] RX violation: endpoint valid active during RX_ERROR.");
            end
        end
    end
    `endif

endmodule : flexnoc_ni

`default_nettype wire
