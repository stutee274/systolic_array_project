`timescale 1ns / 1ps
// ─────────────────────────────────────────────────────────────────
// bias_add.sv  -  Per-channel bias addition
// Adds a stored bias value to the 32-bit partial sum from the
// systolic array. One instance per output channel (column).
// Registered output for pipeline alignment.
// ─────────────────────────────────────────────────────────────────
module bias_add1 #(
    parameter CHANNELS = 4
)(
    input  logic                    clk,
    input  logic                    rst_n,
    input  logic                    valid_in,

    // From systolic array bottom row
    input  logic signed [31:0]      sum_in    [CHANNELS],

    // Bias ROM - loaded from bias.hex at init
    input  logic signed [31:0]      bias      [CHANNELS],

    output logic signed [31:0]      sum_out   [CHANNELS],
    output logic                    valid_out
);
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_out <= 1'b0;
            for (int i = 0; i < CHANNELS; i++)
                sum_out[i] <= '0;
        end else begin
            valid_out <= valid_in;
            for (int i = 0; i < CHANNELS; i++) begin
                // Saturating add: clamp to 32-bit signed range
                automatic logic signed [32:0] tmp;
                tmp = {sum_in[i][31], sum_in[i]} +
                      {bias[i][31],   bias[i]};
                // Saturation logic - prevents wrap-around
                if (tmp > 33'sh7FFFFFFF)
                    sum_out[i] <= 32'sh7FFFFFFF;
                else if (tmp < -33'sh80000000)
                    sum_out[i] <= 32'sh80000000;
                else
                    sum_out[i] <= tmp[31:0];
            end
        end
    end
endmodule