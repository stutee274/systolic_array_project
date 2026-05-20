`timescale 1ns / 1ps
// ═══════════════════════════════════════════════════════════════════
// tb_cnn_accel.sv  –  Layer 5: System-Level Testbench
//
// Tests the top-level FSM controller.
// Pre-loads BRAMs, asserts start, waits for done, and
// checks the final MaxPool output against Python golden model.
// ═══════════════════════════════════════════════════════════════════

module tb_cnn_accel;

    // Parameters
    localparam int CHANNELS  = 4;
    localparam int IN_WIDTH  = 4;
    localparam int IN_HEIGHT = 4;
    localparam int OUT_PIXELS = (IN_WIDTH/2) * (IN_HEIGHT/2); // 4 pixels

    // Signals
    logic clk;
    logic rst_n;
    logic start;
    logic done;
    logic [7:0] out_bram_read [CHANNELS * OUT_PIXELS];

    // Instantiate Top Module
    cnn_accel_top u_top (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .done(done),
        .out_bram_read(out_bram_read)
    );

    // Clock generation
    initial begin
        clk = 0;
        forever #5 clk = ~clk; // 100MHz
    end

    // Test sequence
    initial begin
        // ── 1. Load Data into Top Module BRAMs ──────────────────────────
        $display("================================================================");
        $display("  LAYER 5: Top-Level FSM Verification");
        $display("================================================================");
        $display("[TB] Loading hex files into BRAMs...");
        $readmemh("gemm_A_matrix.hex", u_top.A_BRAM);
        $readmemh("gemm_B_matrix.hex", u_top.B_BRAM);
        $readmemh("bias.hex",          u_top.BIAS_BRAM);

        // ── 2. Reset ───────────────────────────────────────────────────
        start = 0;
        rst_n = 0;
        repeat(5) @(posedge clk);
        rst_n = 1;
        repeat(5) @(posedge clk);
        $display("[TB] Reset released.");

        // ── 3. Start Accelerator ───────────────────────────────────────
        $display("[TB] Asserting START...");
        start = 1;
        @(posedge clk);
        start = 0;

        // ── 4. Wait for Done ───────────────────────────────────────────
        $display("[TB] Waiting for accelerator to finish...");
        
        // Timeout watchdog
        fork
            begin
                wait (done == 1'b1);
                $display("[TB] DONE signal received at %0t!", $time);
            end
            begin
                repeat (10000) @(posedge clk);
                $display("\n[TB] ERROR: Timeout waiting for done signal!");
                $finish;
            end
        join_any
        disable fork; // kill watchdog if done

        // ── 5. Verify Results ──────────────────────────────────────────
        begin
            logic [7:0] pool_gold [CHANNELS * OUT_PIXELS];
            int mismatches = 0;
            
            $readmemh("layer3_pool_out.hex", pool_gold);
            
            $display("================================================================");
            $display("  VERIFICATION RESULTS");
            $display("================================================================");
            
            // pool_gold has layout: C then H then W. (4 channels, 4 pixels each)
            // out_bram_read has same layout because we captured it channel-interleaved in post_proc
            // Wait, post_proc_top outputs 4 channels SIMULTANEOUSLY for a given pixel.
            // My FSM wrote: OUT_BRAM[ch * 4 + pool_idx] <= pp_feat_out[ch];
            // This exactly matches C then H then W layout!
            
            for (int ch = 0; ch < CHANNELS; ch++) begin
                for (int p = 0; p < OUT_PIXELS; p++) begin
                    int idx = ch * OUT_PIXELS + p;
                    logic [7:0] hw = out_bram_read[idx];
                    logic [7:0] gold = pool_gold[idx];
                    
                    if (hw !== gold) begin
                        $display("[FAIL] ch=%0d pix=%0d | HW=0x%02h GOLD=0x%02h", ch, p, hw, gold);
                        mismatches++;
                    end else begin
                        $display("[PASS] ch=%0d pix=%0d | HW=0x%02h GOLD=0x%02h", ch, p, hw, gold);
                    end
                end
            end
            
            $display("----------------------------------------------------------------");
            if (mismatches == 0) begin
                $display("  >>> ALL LAYER 5 TESTS PASSED! <<<");
                $display("  FSM automation verified successfully.");
            end else begin
                $display("  >>> FAILED WITH %0d MISMATCHES <<<", mismatches);
            end
            $display("================================================================");
        end

        #100 $finish;
    end

endmodule
