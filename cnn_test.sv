// ------------------------------------------------------------------
// cnn_test.sv - base test (directed golden) and corner-case test
// ------------------------------------------------------------------
class cnn_base_test extends uvm_test;
  `uvm_component_utils(cnn_base_test)

  cnn_env env;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    env = cnn_env::type_id::create("env", this);
  endfunction

  virtual task run_phase(uvm_phase phase);
    cnn_golden_seq seq;
    phase.raise_objection(this);
    seq = cnn_golden_seq::type_id::create("seq");
    seq.start(env.agent.sqr);
    #200ns;
    phase.drop_objection(this);
  endtask
endclass


class cnn_corner_test extends cnn_base_test;
  `uvm_component_utils(cnn_corner_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task run_phase(uvm_phase phase);
    cnn_random_seq seq;
    phase.raise_objection(this);
    seq = cnn_random_seq::type_id::create("seq");
    seq.num_items = 6;
    seq.start(env.agent.sqr);
    #200ns;
    phase.drop_objection(this);
  endtask
endclass
