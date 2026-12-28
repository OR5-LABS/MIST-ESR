// arty_soc.sv - benchmark SoC for the TMR core of MIST-ESR on the Digilent Arty A7-100T.
// Block RAMs with synchronous read: address in one cycle, data in the next, no wait states.
//   0x0000_0000 IMEM 64 KB (code, rodata, .data image; data port read-only)
//   0x8000_0000 DRAM 32 KB
//   0x1000_0000 W: UART TX byte        0x1000_0004 R: bit0 = TX busy
//   0x2000_0000 W: done/result (LEDs)  0x2000_0008 R: free-running cycle counter
module arty_soc #(
  parameter int    CLK_HZ     = 100_000_000,
  parameter int    BAUD       = 115_200,
  parameter int    IMEM_WORDS = 16384,
  parameter int    DRAM_WORDS = 8192,
  parameter        MEMFILE    = "firmware.mem"
)(
  input  wire         clk,
  input  wire         rst,
  output wire         serial_tx,
  output logic [31:0] result,
  output logic        done
);
  localparam int IAW = $clog2(IMEM_WORDS), DAW = $clog2(DRAM_WORDS);

  // Reads: one port and one copy of both memories for each core. Writes: voted, one cycle later (an instruction
  // that reads what a store wrote presents its address two cycles after the store at the earliest).
  wire [2:0][31:0] imem_addr, rd_addr;
  wire [2:0]  imem_en, rd_en;
  logic [2:0][31:0] imem_rdata, dmem_rdata;
  wire [31:0] v_addr, v_wdata;
  wire        v_we;
  wire [3:0]  v_be;
  logic [31:0] dmem_addr, dmem_wdata;
  logic        dmem_we;
  logic [3:0]  dmem_be;
  always_ff @(posedge clk) begin
    dmem_addr <= v_addr; dmem_wdata <= v_wdata; dmem_be <= v_be; dmem_we <= v_we && !rst;
  end

  mist_esr_tmr u_core (
    .clk, .rst, .imem_addr(), .imem_en(), .dmem_addr(v_addr), .dmem_re(), .dmem_we(v_we), .dmem_be(v_be), .dmem_wdata(v_wdata),
    .core_imem_addr(imem_addr), .core_imem_en(imem_en), .core_dmem_addr(rd_addr), .core_dmem_re(rd_en), .imem_rdata, .dmem_rdata,
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0), .mem_stall(1'b0),
    .fault_corrected(), .fault_core(), .uncorrectable(), .fault_unc(), .repairing(), .core_failed(),
    .retire_valid(), .retire_pc(), .retire_instr(), .retire_rd_we(), .retire_rd(), .retire_rd_val());

  // ---- memories ----------------------------------------------------------
  wire tx_busy;
  logic [31:0] cycles;
  for (genvar k = 0; k < 3; k++) begin : g_mem
    logic [31:0] imem_q, dram_q;
    logic [3:0]  sel_q;                     // region of the read in progress
    arty_mem #(.IAW(IAW), .DAW(DAW), .MEMFILE(MEMFILE)) u_mem (
      .clk, .fetch_en(imem_en[k]), .fetch_idx(imem_addr[k][IAW+1:2]), .fetch_data(imem_rdata[k]),
      .rd_en(rd_en[k]), .rd_iidx(rd_addr[k][IAW+1:2]), .rd_didx(rd_addr[k][DAW+1:2]), .imem_q, .dram_q,
      .we(dmem_be & {4{dmem_we && dmem_addr[31]}}), .w_didx(dmem_addr[DAW+1:2]), .wdata(dmem_wdata));
    always_ff @(posedge clk) if (rd_en[k])   sel_q <= rd_addr[k][31:28];
    assign dmem_rdata[k] = sel_q[3] ? dram_q :
                           sel_q[0] ? {31'd0, tx_busy} :
                           sel_q[1] ? cycles : imem_q;
  end

  // ---- peripherals --------------------------------------------------------
  always_ff @(posedge clk) cycles <= rst ? 32'd0 : cycles + 32'd1;
  wire tx_write   = dmem_we && dmem_addr[31:28] == 4'h1 && !dmem_addr[2];
  wire done_write = dmem_we && dmem_addr[31:28] == 4'h2 && !dmem_addr[3];

  localparam int DIV = CLK_HZ / BAUD;
  logic [9:0] tx_shift;
  logic [3:0] tx_bits;
  logic [15:0] tx_cnt;
  assign tx_busy   = (tx_bits != 0);
  assign serial_tx = tx_busy ? tx_shift[0] : 1'b1;
  always_ff @(posedge clk) begin
    if (rst) begin
      tx_bits <= 0; tx_cnt <= 0; tx_shift <= '1;
    end else if (tx_write && !tx_busy) begin
      tx_shift <= {1'b1, dmem_wdata[7:0], 1'b0}; tx_bits <= 4'd10; tx_cnt <= 16'(DIV-1);
    end else if (tx_busy) begin
      if (tx_cnt == 0) begin
        tx_shift <= {1'b1, tx_shift[9:1]}; tx_bits <= tx_bits - 4'd1; tx_cnt <= 16'(DIV-1);
      end else tx_cnt <= tx_cnt - 16'd1;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) begin done <= 1'b0; result <= '0; end
    else if (done_write) begin done <= 1'b1; result <= dmem_wdata; end
  end

`ifdef VERILATOR
  always @(posedge clk) if (!rst && tx_write && !tx_busy) $write("%c", dmem_wdata[7:0]);
`endif
endmodule

// The memories of one core: program (fetch port and data port) and data. The hierarchy is kept: the program copies
// have the same contents, and Vivado would exchange their ports between the cores.
(* keep_hierarchy = "yes" *)
module arty_mem #(parameter int IAW = 14, DAW = 13, parameter MEMFILE = "firmware.mem") (
  input  wire            clk,
  input  wire            fetch_en, input wire [IAW-1:0] fetch_idx, output logic [31:0] fetch_data,
  input  wire            rd_en, input wire [IAW-1:0] rd_iidx, input wire [DAW-1:0] rd_didx, output logic [31:0] imem_q, dram_q,
  input  wire [3:0]      we, input wire [DAW-1:0] w_didx, input wire [31:0] wdata
);
  (* ram_style = "block" *) logic [31:0] imem [0:2**IAW-1];
  (* ram_style = "block" *) logic [31:0] dram [0:2**DAW-1];
  initial $readmemh(MEMFILE, imem);
  always_ff @(posedge clk) if (fetch_en) fetch_data <= imem[fetch_idx];
  always_ff @(posedge clk) if (rd_en)    imem_q     <= imem[rd_iidx];
  always_ff @(posedge clk) if (rd_en)    dram_q     <= dram[rd_didx];
  always_ff @(posedge clk) for (int i = 0; i < 4; i++) if (we[i]) dram[w_didx][8*i +: 8] <= wdata[8*i +: 8];
endmodule
