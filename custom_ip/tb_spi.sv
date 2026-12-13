`timescale 1ns/1ps

module tb_spi;
   localparam integer SPI_HALF = 50;

   logic        rst_n;
   logic        mosi;
   logic        spi_clk;
   logic        sys_clk;
   logic        cs_n;
   localparam int CLIENTS = 3;
   localparam int SPI_CLIENT = 0;

   wire [31:0]  bram_rd;
   wire [31:0]  addr;
   wire [31:0]  wr_data;
   wire [3:0]   wr_en;
   wire         ram_en;
   wire [31:0]  ram_addr;
   wire [31:0]  ram_din;
   wire [3:0]   ram_web;
   wire         spi_req;
   wire [CLIENTS-1:0]        arb_valid;
   wire [CLIENTS-1:0][31:0]  arb_data_resp;
   wire         miso;
   wire [31:0]  mock_read_count;
   wire [31:0]  mock_write_count;
   wire [31:0]  last_write_addr;
   wire [31:0]  last_write_data;
   wire [3:0]   last_write_web;

   logic [7:0] rx;
   logic [15:0] header;

   spi_device dut (
      .rst_n   (rst_n),
      .mosi    (mosi),
      .spi_clk (spi_clk),
      .cs_n    (cs_n),
      .sys_clk (sys_clk),
      .ram_req     (spi_req),
      .ram_valid   (arb_valid[SPI_CLIENT]),
      .ram_rd_data (arb_data_resp[SPI_CLIENT]),
      .addr    (addr),
      .wr_data (wr_data),
      .wr_en   (wr_en),
      .miso    (miso)
   );

   // SPI is client 0; the other clients are idle.
   ram_arbiter #(.CLIENTS(CLIENTS)) arb (
      .clk       (sys_clk),
      .rst_n     (rst_n),
      .we        ({ {(CLIENTS-1){4'b0}},  wr_en   }),
      .datai     ({ {(CLIENTS-1){32'b0}}, wr_data }),
      .req       ({ {(CLIENTS-1){1'b0}},  spi_req }),
      .addr      ({ {(CLIENTS-1){32'b0}}, addr    }),
      .valid     (arb_valid),
      .data_resp (arb_data_resp),
      .addr_out  (ram_addr),
      .data_out  (ram_din),
      .we_out    (ram_web),
      .data_in   (bram_rd),
      .ram_en    (ram_en)
   );

   mock_bram ram (
      .clk             (sys_clk),
      .rst_n           (rst_n),
      .en              (ram_en),
      .addr            (ram_addr),
      .din             (ram_din),
      .web             (ram_web),
      .dout            (bram_rd),
      .read_count      (mock_read_count),
      .write_count     (mock_write_count),
      .last_write_addr (last_write_addr),
      .last_write_data (last_write_data),
      .last_write_web  (last_write_web)
   );

   initial sys_clk = 1'b0;
   always #5 sys_clk = ~sys_clk;

   task automatic spi_xfer_byte(input logic [7:0] tx, output logic [7:0] rx_byte);
      integer bit_index;
      begin
         rx_byte = 8'h00;
         for (bit_index = 7; bit_index >= 0; bit_index = bit_index - 1) begin
            mosi = tx[bit_index];
            #SPI_HALF;
            rx_byte[bit_index] = miso;
            spi_clk = 1'b1;
            #SPI_HALF;
            spi_clk = 1'b0;
         end
      end
   endtask

   task automatic start_frame;
      begin
         cs_n = 1'b0;
         #1;
      end
   endtask

   task automatic end_frame;
      begin
         #1;
         cs_n = 1'b1;
         #1;
      end
   endtask

   initial begin
      $dumpfile("obj_dir/tb_spi.vcd");
      $dumpvars(0, tb_spi);

      rst_n = 1'b0;
      mosi = 1'b0;
      spi_clk = 1'b0;
      cs_n = 1'b1;
      repeat (4) @(posedge sys_clk);
      rst_n = 1'b1;
      repeat (4) @(posedge sys_clk);

      // Write 0xD6 to byte address 0x0005 (byte lane 1).
      header = {1'b1, 15'h0005};
      start_frame();
      spi_xfer_byte(header[15:8], rx);
      spi_xfer_byte(header[7:0], rx);
      spi_xfer_byte(8'hD6, rx);
      end_frame();
      repeat (16) @(posedge sys_clk);
      #1;

      if (mock_write_count !== 1)
         $fatal(1, "expected one BRAM write, got %0d", mock_write_count);
      if (last_write_addr !== 32'h0000_0005)
         $fatal(1, "wrong write address: 0x%08h", last_write_addr);
      if (last_write_web !== 4'b0010)
         $fatal(1, "wrong write byte-enable: %b", last_write_web);
      if (last_write_data !== 32'h0000_D600)
         $fatal(1, "wrong write data lanes: 0x%08h", last_write_data);

      // A read command is followed by a separate 8-clock response frame.
      // The mock returns the same word for every address.
      header = {1'b0, 15'h0002};
      start_frame();
      spi_xfer_byte(header[15:8], rx);
      spi_xfer_byte(header[7:0], rx);
      end_frame();
      repeat (16) @(posedge sys_clk);
      #1;

      if (mock_read_count !== 1)
         $fatal(1, "expected one BRAM read, got %0d", mock_read_count);

      start_frame();
      spi_xfer_byte(8'h00, rx);
      end_frame();

      if (rx !== 8'hC3)
         $fatal(1, "read address 0x0002 returned 0x%02h, expected 0xC3", rx);
      if (mock_read_count !== 1)
         $fatal(1, "response frame retriggered BRAM read");

      $display("PASS: SPI write lane/address/data and fixed-word read response");
      $finish;
   end
endmodule
