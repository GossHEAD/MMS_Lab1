`timescale 1ns/1ps
module uvm_tb;
  import uvm_pkg::*;
  import codec_pkg::*;

  logic clock = 1'b0;
  always #5 clock = ~clock;

  codec_ctrl_if   ctrl   (clock);
  codec_stream_if req_if (clock, ctrl.reset);
  codec_stream_if res_if (clock, ctrl.reset);
  codec_mem_if    enc_if (clock, ctrl.reset);
  codec_mem_if    dec_if (clock, ctrl.reset);

  Codec dut (
    .clock                     (clock),
    .reset                     (ctrl.reset),
    .io_req_ready              (req_if.ready),
    .io_req_valid              (req_if.valid),
    .io_req_bits_data          (req_if.data),
    .io_req_bits_bcnt          (req_if.bcnt),
    .io_req_bits_cnt           (req_if.cnt),
    .io_req_bits_last          (req_if.last),
    .io_res_ready              (res_if.ready),
    .io_res_valid              (res_if.valid),
    .io_res_bits_data          (res_if.data),
    .io_res_bits_bcnt          (res_if.bcnt),
    .io_res_bits_cnt           (res_if.cnt),
    .io_res_bits_last          (res_if.last),
    .io_encodeMem_addr         (enc_if.addr),
    .io_encodeMem_valid        (enc_if.valid),
    .io_encodeMem_ready        (enc_if.ready),
    .io_encodeMem_mode         (enc_if.mode),
    .io_encodeMem_wdata        (enc_if.wdata),
    .io_encodeMem_rdata        (enc_if.rdata),
    .io_decodeMem_addr         (dec_if.addr),
    .io_decodeMem_valid        (dec_if.valid),
    .io_decodeMem_ready        (dec_if.ready),
    .io_decodeMem_mode         (dec_if.mode),
    .io_decodeMem_wdata        (dec_if.wdata),
    .io_decodeMem_rdata        (dec_if.rdata),
    .io_config_encodeTableBase (ctrl.enc_base),
    .io_config_decodeTableBase (ctrl.dec_base),
    .io_config_tableIdxBase    (ctrl.idx_base),
    .io_config_encoding        (ctrl.encoding),
    .io_config_busy            (ctrl.busy)
  );

  initial begin
    ctrl.reset    = 1'b1;
    ctrl.encoding = 1'b1;
    ctrl.enc_base = '0;
    ctrl.dec_base = '0;
    ctrl.idx_base = '0;
    req_if.valid  = 1'b0;
    req_if.data   = '0;
    req_if.bcnt   = '0;
    req_if.cnt    = '0;
    req_if.last   = 1'b0;
    res_if.ready  = 1'b0;
    enc_if.ready  = 1'b0;
    enc_if.rdata  = '0;
    dec_if.ready  = 1'b0;
    dec_if.rdata  = '0;
    $dumpfile("build/uvm/wave.vcd");
    $dumpvars(0, uvm_tb);
    uvm_config_db#(virtual codec_ctrl_if)::set(null, "*", "ctrl_vif", ctrl);
    uvm_config_db#(virtual codec_stream_if)::set(null, "*", "req_vif", req_if);
    uvm_config_db#(virtual codec_stream_if)::set(null, "*", "res_vif", res_if);
    uvm_config_db#(virtual codec_mem_if)::set(null, "*", "enc_vif", enc_if);
    uvm_config_db#(virtual codec_mem_if)::set(null, "*", "dec_vif", dec_if);
    run_test();
  end
endmodule
