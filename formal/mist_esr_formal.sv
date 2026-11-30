// formal/mist_esr_formal.sv — Formal SVA verification harness for MIST-ESR lockstep dual-core SoC
`timescale 1ns/1ps
`default_nettype none

module mist_esr_formal (
  input wire clk,
  input wire rst
);
  import three_sipp_esr_pkg::*;

  logic [31:0] tohost;
  logic        tohost_we;
  logic        lockstep_err;
  logic        fault;
  logic        retire_valid;
  logic [31:0] retire_pc, retire_instr, retire_rd_val;
  logic        retire_rd_we;
  logic [4:0]  retire_rd;

  mist_esr_soc dut (
    .clk          (clk),
    .rst          (rst),
    .tohost       (tohost),
    .tohost_we    (tohost_we),
    .lockstep_err (lockstep_err),
    .fault        (fault),
    .retire_valid (retire_valid),
    .retire_pc    (retire_pc),
    .retire_instr (retire_instr),
    .retire_rd_we (retire_rd_we),
    .retire_rd    (retire_rd),
    .retire_rd_val(retire_rd_val)
  );

  always @(posedge clk) begin
    if (!rst) begin
      // In identical lockstep without fault injection, lockstep_err should remain 0
      assert (!lockstep_err);
      if (retire_valid && retire_rd_we && (retire_rd == 5'd0)) begin
        assert (retire_rd_val == 32'd0);
      end
    end
  end

endmodule
`default_nettype wire
