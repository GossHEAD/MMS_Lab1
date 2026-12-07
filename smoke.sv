`timescale 1ns/1ps
module smoke;
  reg clock = 0;
  always #5 clock = ~clock;
  reg reset = 1;
  reg valid = 0;
  wire ready, out_valid, out_last, busy;
  wire [63:0] out_data;
  wire [6:0] out_bcnt;
  // Model one encode-table entry: every requested symbol has code 0, length 1.
  // Replace this with a real memory agent for verification.
  Codec dut(
    .clock(clock), .reset(reset),
    .io_req_valid(valid), .io_req_ready(ready),
    .io_req_bits_data(64'h6100000000000000), .io_req_bits_bcnt(7'd7),
    .io_req_bits_cnt(64'd1), .io_req_bits_last(1'b1),
    .io_res_valid(out_valid), .io_res_ready(1'b1), .io_res_bits_data(out_data),
    .io_res_bits_bcnt(out_bcnt), .io_res_bits_cnt(), .io_res_bits_last(out_last),
    .io_encodeMem_valid(), .io_encodeMem_addr(), .io_encodeMem_mode(), .io_encodeMem_wdata(),
    .io_encodeMem_ready(1'b1), .io_encodeMem_rdata(64'h0400000000000000),
    .io_decodeMem_valid(), .io_decodeMem_addr(), .io_decodeMem_mode(), .io_decodeMem_wdata(),
    .io_decodeMem_ready(1'b1), .io_decodeMem_rdata(64'd0),
    .io_config_encoding(1'b1), .io_config_encodeTableBase(64'd0),
    .io_config_decodeTableBase(64'd0), .io_config_tableIdxBase(64'd0), .io_config_busy(busy)
  );
  initial begin
    $dumpfile("smoke.vcd"); $dumpvars(0, smoke);
    repeat (4) @(negedge clock); reset = 0; valid = 1;
    do @(posedge clock); while (!ready);
    @(negedge clock); valid = 0;
    wait(out_valid); @(negedge clock);
    $display("MVP: output=%h bcnt=%0d last=%0d", out_data, out_bcnt, out_last);
    if (!$test$plusargs("UVM")) $finish;
  end
  initial begin #1000000; $fatal(1, "MVP timeout"); end
endmodule
