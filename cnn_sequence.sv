// ------------------------------------------------------------------
// cnn_sequence.sv - stimulus generators
//   cnn_golden_seq : directed, one clean run (golden check)
//   cnn_random_seq : constrained-random start timing + mid-run resets,
//                    always ends with a clean run to prove recovery
// ------------------------------------------------------------------
class cnn_golden_seq extends uvm_sequence #(cnn_seq_item);
  `uvm_object_utils(cnn_golden_seq)

  function new(string name = "cnn_golden_seq");
    super.new(name);
  endfunction

  virtual task body();
    cnn_seq_item item;
    item = cnn_seq_item::type_id::create("item");
    start_item(item);
    if (!item.randomize() with { start_delay == 2; reset_mid_run == 0; })
      `uvm_fatal("RANDFAIL", "golden item randomization failed")
    finish_item(item);
  endtask
endclass


class cnn_random_seq extends uvm_sequence #(cnn_seq_item);
  `uvm_object_utils(cnn_random_seq)

  int unsigned num_items = 6;

  function new(string name = "cnn_random_seq");
    super.new(name);
  endfunction

  virtual task body();
    cnn_seq_item item;

    repeat (num_items) begin
      item = cnn_seq_item::type_id::create("item");
      start_item(item);
      if (!item.randomize())
        `uvm_fatal("RANDFAIL", "random item randomization failed")
      finish_item(item);
    end

    // Final clean run: DUT must still produce the golden output
    // after any aborted runs above.
    item = cnn_seq_item::type_id::create("item_final");
    start_item(item);
    if (!item.randomize() with { reset_mid_run == 0; })
      `uvm_fatal("RANDFAIL", "final item randomization failed")
    finish_item(item);
  endtask
endclass
