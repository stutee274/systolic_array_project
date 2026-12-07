# ------------------------------------------------------------------
# run_xsim.tcl - compile, elaborate and run the UVM testbench in xsim
# Run from the REPO ROOT (so the .hex files are found):
#   vivado -mode batch -source uvm_tb/run_xsim.tcl -tclargs cnn_base_test
#   vivado -mode batch -source uvm_tb/run_xsim.tcl -tclargs cnn_corner_test
# ------------------------------------------------------------------
set test "cnn_base_test"
if {[llength $argv] > 0} { set test [lindex $argv 0] }

proc sh {args} {
    puts ">> $args"
    if {$::tcl_platform(platform) eq "windows"} {
        catch {exec cmd /c {*}$args} out
    } else {
        catch {exec {*}$args} out
    }
    puts $out
}

set rtl {pe_node.sv systolic_array_mesh.sv bias_add1.sv relu_sat.sv
         maxpool_unit.sv post_proc_top.sv cnn_accel_top.sv}

sh xvlog -sv -L uvm -i uvm_tb {*}$rtl uvm_tb/cnn_if.sv uvm_tb/cnn_pkg.sv uvm_tb/tb_uvm_top.sv
sh xelab -L uvm -timescale 1ns/1ps -debug typical tb_uvm_top -s cnn_uvm_sim
sh xsim cnn_uvm_sim -R -testplusarg UVM_TESTNAME=$test
