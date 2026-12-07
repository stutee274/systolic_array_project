`timescale 1ns/1ps
// ------------------------------------------------------------------
// tb_uvm_top.sv - clock, DUT, BRAM image loading, run_test()
//
// IMPORTANT: the three $readmemh lines below must match how your
// existing tb_cnn_accel.sv loads A_BRAM / B_BRAM / BIAS_BRAM.
// ------------------------------------------------------------------
module tb_uvm_top;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import cnn_pkg::*;

  logic clk = 1'b0;
  always #5 clk = ~clk;   // 100 MHz

  cnn_if #(.N_OUT(16)) vif (clk);

  cnn_accel_top dut (
    .clk           (clk),
    .rst_n         (vif.rst_n),
    .start         (vif.start),
    .done          (vif.done),
    .out_bram_read (vif.out_bram)
  );

  initial begin
    $readmemh("gemm_A_matrix.hex", dut.A_BRAM);
    $readmemh("gemm_B_matrix.hex", dut.B_BRAM);
    $readmemh("bias.hex",          dut.BIAS_BRAM);

    uvm_config_db#(virtual cnn_if)::set(null, "*", "vif", vif);
    run_test();
  end
endmodule
