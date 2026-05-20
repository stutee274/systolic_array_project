`timescale 1ns / 1ps
// ─────────────────────────────────────────────────────────────────
// post_proc_top.sv  -  Post-processing pipeline wrapper
// Chains: bias_add → relu_sat → maxpool_unit
// Receives bottom_sums from systolic_array_mesh.
// Outputs final INT8 feature map pixels.
// ─────────────────────────────────────────────────────────────────
module post_proc_top #(
    parameter CHANNELS  = 4,
    parameter IN_WIDTH  = 4,
    parameter IN_HEIGHT = 4
)(
    input  logic             clk,
    input  logic             rst_n,
    input  logic             valid_in,

    // From systolic array
    input  logic signed [31:0] sum_in   [CHANNELS],

    // Bias ROM (preloaded from bias.hex in top-level testbench)
    input  logic signed [31:0] bias_rom [CHANNELS],

    // Column and row position from control FSM
    input  logic [$clog2(IN_WIDTH)-1:0]  col_idx,
    input  logic [$clog2(IN_HEIGHT)-1:0] row_idx,

    // Final pooled INT8 output
    output logic [7:0]         feat_out [CHANNELS],
    output logic               valid_out
);
    // ── Stage 1: Bias add (1 cycle) ──────────────────────────────
    logic signed [31:0] biased    [CHANNELS];
    logic                valid_s1;

    bias_add1 #(.CHANNELS(CHANNELS)) u_bias (
        .clk(clk), .rst_n(rst_n),
        .valid_in (valid_in),
        .sum_in   (sum_in),
        .bias     (bias_rom),
        .sum_out  (biased),
        .valid_out(valid_s1)
    );

    // ── Stage 2: ReLU + saturate to INT8 (1 cycle) ───────────────
    logic [7:0] relu_out  [CHANNELS];
    logic        valid_s2;
    relu_sat #(.CHANNELS(CHANNELS)) u_relu (
            .clk(clk), .rst_n(rst_n),
            .valid_in (valid_s1),
            .data_in  (biased),
            .data_out (relu_out),
            .valid_out(valid_s2)
        );
    
        // ── Stage 3: 2×2 MaxPool (1 cycle, output every 2nd pixel) ───
        // col_idx/row_idx must be delayed 2 cycles to align with relu_out
        logic [$clog2(IN_WIDTH)-1:0]  col_d2;
        logic [$clog2(IN_HEIGHT)-1:0] row_d2;
    
        always_ff @(posedge clk) begin
            // 2-cycle delay pipeline for position signals
            logic [$clog2(IN_WIDTH)-1:0]  col_d1;
            logic [$clog2(IN_HEIGHT)-1:0] row_d1;
            col_d1 <= col_idx; row_d1 <= row_idx;
            col_d2 <= col_d1;  row_d2 <= row_d1;
        end
    
        maxpool_unit #(
            .CHANNELS(CHANNELS),
            .IN_WIDTH(IN_WIDTH),
            .IN_HEIGHT(IN_HEIGHT)
        ) u_pool (
            .clk(clk), .rst_n(rst_n),
            .valid_in (valid_s2),
            .pixel_in (relu_out),
            .col_idx  (col_d2),
            .row_idx  (row_d2),
            .pixel_out(feat_out),
            .valid_out(valid_out)
        );
    
    endmodule