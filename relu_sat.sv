`timescale 1ns / 1ps
// ─────────────────────────────────────────────────────────────────
// relu_sat.sv  -  ReLU activation + INT8 saturation
// ReLU: max(0, x)
// Saturate: clip to [0, 127] for unsigned INT8 output
// Matches Python: np.clip(np.maximum(0, x), 0, 127).astype(np.int8)
// Pure combinational logic - just a comparator + mux tree
// ─────────────────────────────────────────────────────────────────
module relu_sat #(
    parameter CHANNELS = 4
)(
    input  logic                    clk,
    input  logic                    rst_n,
    input  logic                    valid_in,

    input  logic signed [31:0]      data_in  [CHANNELS],

    output logic        [7:0]       data_out [CHANNELS],  // unsigned INT8 output
    output logic                    valid_out
);
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_out <= 1'b0;
            for (int i = 0; i < CHANNELS; i++)
                data_out[i] <= 8'h00;
        end else begin
            valid_out <= valid_in;
            for (int i = 0; i < CHANNELS; i++) begin
                // Step 1: ReLU - check sign bit
                if (data_in[i][31]) begin
                    // Negative → output 0
                    data_out[i] <= 8'h00;
                end
                // Step 2: Saturate positive values to INT8 max (127)
                else if (data_in[i] > 32'sd127) begin
                    data_out[i] <= 8'd127;
                end
                else begin
                    // In range [0,127] - pass lower 8 bits directly
                    data_out[i] <= data_in[i][7:0];
                end
            end
        end
    end
endmodule