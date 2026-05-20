`timescale 1ns / 1ps
// ─────────────────────────────────────────────────────────────────
// maxpool_unit.sv  -  2×2 Max Pooling, stride 2
// Architecture: line buffer + 2x2 comparator tree per channel
// Line buffer stores one full row (WIDTH pixels) so we can
// compare current row with previous row simultaneously.
// Outputs one pixel for every 2×2 input window, stride 2.
// Matches Python: np.max(patch) over 2×2 windows
// ─────────────────────────────────────────────────────────────────
module maxpool_unit #(
    parameter CHANNELS   = 4,
    parameter IN_WIDTH   = 4,    // spatial width of input feature map
    parameter IN_HEIGHT  = 4     // spatial height of input feature map
)(
    input  logic            clk,
    input  logic            rst_n,
    input  logic            valid_in,

    // One column of pixels per cycle (all channels at once)
    input  logic [7:0]      pixel_in  [CHANNELS],
    input  logic [$clog2(IN_WIDTH)-1:0]  col_idx,   // current column position
    input  logic [$clog2(IN_HEIGHT)-1:0] row_idx,   // current row position

    output logic [7:0]      pixel_out [CHANNELS],   // pooled output pixel
    output logic            valid_out
);
    // ── Line buffer - stores one full row of pixels ──────────────
    // Depth = IN_WIDTH, one entry per channel
    logic [7:0] line_buf [CHANNELS][IN_WIDTH];

    // ── Internal: hold previous column for horizontal compare ────
    logic [7:0] prev_col  [CHANNELS];
    logic [7:0] prev_line [CHANNELS];

    // ── Comparator tree: max of 4 values ─────────────────────────
    // max(a,b,c,d) = max(max(a,b), max(c,d)) - 2 levels, pure comb
    function automatic logic [7:0] max2(input logic [7:0] a, b);
        return (a > b) ? a : b;
    endfunction

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_out <= 1'b0;
            for (int ch = 0; ch < CHANNELS; ch++) begin
            pixel_out[ch] <= 8'h00;
                            prev_col[ch]  <= 8'h00;
                            prev_line[ch] <= 8'h00;
                            for (int w = 0; w < IN_WIDTH; w++)
                                line_buf[ch][w] <= 8'h00;
                        end
                    end else begin
                        valid_out <= 1'b0;  // default: no output this cycle
            
                        if (valid_in) begin
                            for (int ch = 0; ch < CHANNELS; ch++) begin
                                // Always store current pixel into line buffer at col_idx
                                line_buf[ch][col_idx] <= pixel_in[ch];
            
                                // On even columns: hold pixel for next cycle compare
                                if (col_idx[0] == 1'b0) begin
                                    prev_col[ch]  <= pixel_in[ch];
                                    prev_line[ch] <= line_buf[ch][col_idx];
                                end
            
                                // On odd columns + even rows: output one pooled pixel
                                // 2×2 window: [prev_line, line_buf] × [prev_col, pixel_in]
                                if (col_idx[0] == 1'b1 && row_idx[0] == 1'b1) begin
                                    automatic logic [7:0] top_max, bot_max;
                                    top_max    = max2(prev_line[ch], line_buf[ch][col_idx]);
                                    bot_max    = max2(prev_col[ch],  pixel_in[ch]);
                                    pixel_out[ch] <= max2(top_max, bot_max);
                                    valid_out     <= 1'b1;
                                end
                            end
                        end
                    end
                end
            endmodule