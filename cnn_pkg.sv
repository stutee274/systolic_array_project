// ------------------------------------------------------------------
// cnn_pkg.sv - package: imports UVM and includes all class files
// ------------------------------------------------------------------
package cnn_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  // 4 channels x (4/2)*(4/2) pooled pixels = 16 output bytes
  localparam int N_OUT = 16;

  `include "cnn_seq_item.sv"
  typedef uvm_sequencer #(cnn_seq_item) cnn_sequencer;
  `include "cnn_sequence.sv"
  `include "cnn_driver.sv"
  `include "cnn_monitor.sv"
  `include "cnn_agent.sv"
  `include "cnn_scoreboard.sv"
  `include "cnn_env.sv"
  `include "cnn_test.sv"
endpackage
