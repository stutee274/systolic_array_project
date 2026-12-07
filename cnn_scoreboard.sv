// ------------------------------------------------------------------
// cnn_scoreboard.sv - compares DUT output with layer3_pool_out.hex
// (golden output from the Python model) + functional coverage.
// ------------------------------------------------------------------
class cnn_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(cnn_scoreboard)

  uvm_analysis_imp #(cnn_seq_item, cnn_scoreboard) item_export;

  logic [7:0] golden [N_OUT];
  string      golden_file = "layer3_pool_out.hex";

  int unsigned runs_checked;
  int unsigned runs_passed;
  int unsigned total_errors;

  // coverage helpers
  logic [7:0] cov_val;

  covergroup out_cg;
    cp_val: coverpoint cov_val {
      bins zero = {8'h00};
      bins low  = {[8'h01:8'h3F]};
      bins high = {[8'h40:8'h7E]};
      bins sat  = {8'h7F};
    }
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    out_cg = new();
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    item_export = new("item_export", this);
    void'(uvm_config_db#(string)::get(this, "", "golden_file", golden_file));
    $readmemh(golden_file, golden);
    for (int i = 0; i < N_OUT; i++)
      if (^golden[i] === 1'bx)
        `uvm_fatal("GOLDEN", $sformatf("golden[%0d] is X - could not read '%s' (run from the repo root)", i, golden_file))
  endfunction

  virtual function void write(cnn_seq_item t);
    int errs;
    errs = 0;
    runs_checked++;

    for (int i = 0; i < N_OUT; i++) begin
      if (t.actual_out[i] !== golden[i]) begin
        errs++;
        `uvm_error("MISMATCH", $sformatf("out[%0d]: DUT=0x%02h golden=0x%02h", i, t.actual_out[i], golden[i]))
      end
      cov_val = t.actual_out[i];
      out_cg.sample();
    end

    total_errors += errs;
    if (errs == 0) begin
      runs_passed++;
      `uvm_info("SCB", $sformatf("run %0d PASSED (all %0d outputs match golden)", runs_checked, N_OUT), UVM_LOW)
    end
  endfunction

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (runs_checked == 0)
      `uvm_error("NO_RUNS", "scoreboard checked zero runs - test is vacuous")
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("SCB_SUMMARY",
      $sformatf("runs checked=%0d passed=%0d mismatches=%0d output-value coverage=%0.1f%%",
                runs_checked, runs_passed, total_errors, out_cg.get_inst_coverage()), UVM_LOW)
  endfunction

endclass
