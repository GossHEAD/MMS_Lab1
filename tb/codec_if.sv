`timescale 1ns/1ps
// Timing convention for every TB component (clock period 10 ns):
//   negedge + 0 ns : stream drivers change valid/data/ready
//   negedge + 1 ns : memory slaves look at the request and drive ready/rdata
//   negedge + 4 ns : everybody samples (1 ns before posedge = what the DUT sees on the edge)

interface codec_ctrl_if (input logic clock);
  logic        reset;
  logic        encoding;
  logic [63:0] enc_base;
  logic [63:0] dec_base;
  logic [63:0] idx_base;
  logic        busy;
endinterface

interface codec_stream_if (input logic clock, input logic reset);
  logic        valid;
  logic        ready;
  logic [63:0] data;
  logic [6:0]  bcnt;
  logic [63:0] cnt;
  logic        last;
endinterface

interface codec_mem_if (input logic clock, input logic reset);
  logic        valid;
  logic        ready;
  logic        mode;
  logic [63:0] addr;
  logic [63:0] wdata;
  logic [63:0] rdata;
endinterface
