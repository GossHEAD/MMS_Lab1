`timescale 1ns/1ps
// A launch skeleton, deliberately without agents, scoreboard or coverage.
// Add your virtual interface and environment; DUT path: uvm_tb.hw.dut.
import uvm_pkg::*;
`include "uvm_macros.svh"
class lab_test extends uvm_test;
  `uvm_component_utils(lab_test)
  function new(string name="lab_test", uvm_component parent=null);
    super.new(name, parent);
  endfunction
  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    `uvm_info("MVP", "UVM runs with the DUT smoke stimulus", UVM_LOW)
    #100000;
    phase.drop_objection(this);
  endtask
endclass
module uvm_tb;
  smoke hw();
  initial run_test();
endmodule
