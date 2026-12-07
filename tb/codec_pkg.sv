`timescale 1ns/1ps
package codec_pkg;
  timeunit 1ns;
  timeprecision 1ps;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  `include "tb/codec_defines.svh"
  `include "tb/codec_model.svh"
  `include "tb/codec_items.svh"
  `include "tb/codec_mem.svh"
  `include "tb/codec_stream.svh"
  `include "tb/codec_coverage.svh"
  `include "tb/codec_scoreboard.svh"
  `include "tb/codec_env.svh"
  `include "tb/codec_tests.svh"
endpackage
