`timescale 1ns/1ps

// Testbench for i2c_device: i2c_device -> ram_arbiter (client 0) -> mock_bram.
//
// The master below models the PS I2C0 controller as seen over EMIO: it never
// drives the lines high. emio_i2c0_*_o is held at 0 and the master pulls a line
// low with *_t = 0 or releases it with *_t = 1. The DUT forms the bus and returns
// it on scl_o/sda_o (the PS's emio_i2c0_*_i), so the master sees the DUT's ACKs,
// read data and clock stretching there.
//
// Transactions (standard I2C framing, 7-bit slave address, MSB first):
//   write byte : S [SLA|W] {1'b1, addr[14:8]} addr[7:0] data            P
//   set + fetch: S [SLA|W] {1'b0, addr[14:8]} addr[7:0]                 P
//                (the DUT may stretch SCL while it reads RAM)
//   read byte  : S [SLA|R] <data from DUT> NACK                         P
// The mock RAM returns 0xA5C37E19 for every read.
module tb_i2c;
   localparam int CLIENTS      = 3;
   localparam int I2C_CLIENT   = 0;
   localparam logic [6:0] SLA  = 7'h50;
   localparam int HALF         = 5000;       // ns: 100 kHz SCL
   localparam int QUARTER      = HALF / 2;
   localparam int STRETCH_MAX  = 1_000_000;  // ns the master waits on a held SCL

   logic sys_clk;
   logic rst_n;

   // PS I2C0 EMIO signals (master side)
   logic ps_scl_t, ps_sda_t;
   wire  ps_scl_o = 1'b0;
   wire  ps_sda_o = 1'b0;
   wire  ps_scl_i, ps_sda_i;

   // RAM path
   wire         i2c_req;
   wire [31:0]  i2c_addr, i2c_wr_data;
   wire [3:0]   i2c_wr_en;
   wire [CLIENTS-1:0]       arb_valid;
   wire [CLIENTS-1:0][31:0] arb_data_resp;
   wire [31:0]  ram_addr, ram_din, bram_rd;
   wire [3:0]   ram_web;
   wire         ram_en;
   wire [31:0]  mock_read_count, mock_write_count;
   wire [31:0]  last_write_addr, last_write_data;
   wire [3:0]   last_write_web;

   i2c_device dut (
      .rst_n       (rst_n),
      .scl_i       (ps_scl_o),
      .scl_o       (ps_scl_i),
      .scl_t       (ps_scl_t),
      .sda_i       (ps_sda_o),
      .sda_o       (ps_sda_i),
      .sda_t       (ps_sda_t),
      .sys_clk     (sys_clk),
      .ram_req     (i2c_req),
      .ram_valid   (arb_valid[I2C_CLIENT]),
      .ram_rd_data (arb_data_resp[I2C_CLIENT]),
      .addr        (i2c_addr),
      .wr_data     (i2c_wr_data),
      .wr_en       (i2c_wr_en)
   );

   // I2C is client 0; the other clients are idle.
   ram_arbiter #(.CLIENTS(CLIENTS)) arb (
      .clk       (sys_clk),
      .rst_n     (rst_n),
      .we        ({ {(CLIENTS-1){4'b0}},  i2c_wr_en   }),
      .datai     ({ {(CLIENTS-1){32'b0}}, i2c_wr_data }),
      .req       ({ {(CLIENTS-1){1'b0}},  i2c_req     }),
      .addr      ({ {(CLIENTS-1){32'b0}}, i2c_addr    }),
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

   // ---------------- PS-style open-drain master ----------------

   // Release SCL and wait for it to actually go high (clock stretching).
   task automatic scl_release;
      integer waited;
      begin
         ps_scl_t = 1'b1;
         waited = 0;
         #1;
         while (ps_scl_i !== 1'b1) begin
            #100;
            waited += 100;
            if (waited > STRETCH_MAX)
               $fatal(1, "SCL held low for more than %0d ns", STRETCH_MAX);
         end
      end
   endtask

   task automatic i2c_start;
      begin
         ps_sda_t = 1'b1;
         scl_release();
         #HALF;
         if (ps_sda_i !== 1'b1)
            $fatal(1, "SDA not idle-high before START");
         ps_sda_t = 1'b0;      // SDA falls while SCL is high
         #HALF;
         ps_scl_t = 1'b0;
         #QUARTER;
      end
   endtask

   task automatic i2c_stop;
      begin
         ps_scl_t = 1'b0;
         ps_sda_t = 1'b0;
         #QUARTER;
         scl_release();
         #HALF;
         ps_sda_t = 1'b1;      // SDA rises while SCL is high
         #HALF;
      end
   endtask

   // Called with SCL low. Leaves SCL low.
   task automatic write_bit(input logic b);
      begin
         ps_sda_t = b;         // 1 = release, 0 = pull low
         #QUARTER;
         scl_release();
         #HALF;
         ps_scl_t = 1'b0;
         #QUARTER;
      end
   endtask

   task automatic read_bit(output logic b);
      begin
         ps_sda_t = 1'b1;
         #QUARTER;
         scl_release();
         #(HALF / 2);
         b = ps_sda_i;
         #(HALF / 2);
         ps_scl_t = 1'b0;
         #QUARTER;
      end
   endtask

   // Returns 0 on ACK, 1 on NACK.
   task automatic write_byte(input logic [7:0] tx, output logic nack);
      begin
         for (int i = 7; i >= 0; i--)
            write_bit(tx[i]);
         read_bit(nack);
      end
   endtask

   task automatic read_byte(input logic send_nack, output logic [7:0] rx);
      logic b;
      begin
         for (int i = 7; i >= 0; i--) begin
            read_bit(b);
            rx[i] = b;
         end
         write_bit(send_nack);
      end
   endtask

   task automatic expect_ack(input logic [7:0] tx, input string what);
      logic nack;
      begin
         write_byte(tx, nack);
         if (nack !== 1'b0)
            $fatal(1, "no ACK for %s (0x%02h)", what, tx);
      end
   endtask

   // ---------------- transactions ----------------

   task automatic i2c_write(input logic [14:0] a, input logic [7:0] d);
      begin
         i2c_start();
         expect_ack({SLA, 1'b0}, "slave address (write)");
         expect_ack({1'b1, a[14:8]}, "address high byte");
         expect_ack(a[7:0], "address low byte");
         expect_ack(d, "write data");
         i2c_stop();
      end
   endtask

   task automatic i2c_read(input logic [14:0] a, output logic [7:0] d);
      begin
         i2c_start();
         expect_ack({SLA, 1'b0}, "slave address (set read address)");
         expect_ack({1'b0, a[14:8]}, "address high byte");
         expect_ack(a[7:0], "address low byte");
         i2c_stop();

         i2c_start();
         expect_ack({SLA, 1'b1}, "slave address (read)");
         read_byte(1'b1, d);
         i2c_stop();
      end
   endtask

   // ---------------- test ----------------

   logic [7:0] rx;

   initial begin
      $dumpfile("obj_dir_i2c/tb_i2c.vcd");
      $dumpvars(0, tb_i2c);

      // Start high so reset has a falling edge: the SCL/SDA-clocked flops
      // in the DUT have no clock edges during reset.
      rst_n    = 1'b1;
      ps_scl_t = 1'b1;
      ps_sda_t = 1'b1;
      #1 rst_n = 1'b0;
      repeat (4) @(posedge sys_clk);
      rst_n = 1'b1;
      repeat (4) @(posedge sys_clk);
      #HALF;

      if (ps_scl_i !== 1'b1 || ps_sda_i !== 1'b1)
         $fatal(1, "bus not idle-high after reset: scl=%b sda=%b", ps_scl_i, ps_sda_i);

      // Write 0xD6 to byte address 0x0005 (byte lane 1).
      i2c_write(15'h0005, 8'hD6);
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

      // Read byte 0x0002 (lane 2 of 0xA5C37E19).
      i2c_read(15'h0002, rx);
      if (rx !== 8'hC3)
         $fatal(1, "read 0x0002 returned 0x%02h, expected 0xC3", rx);
      if (mock_read_count !== 1)
         $fatal(1, "expected one BRAM read, got %0d", mock_read_count);

      // Read byte 0x0007 (lane 3).
      i2c_read(15'h0007, rx);
      if (rx !== 8'hA5)
         $fatal(1, "read 0x0007 returned 0x%02h, expected 0xA5", rx);
      if (mock_read_count !== 2)
         $fatal(1, "expected two BRAM reads, got %0d", mock_read_count);
      if (mock_write_count !== 1)
         $fatal(1, "reads caused a BRAM write (write_count=%0d)", mock_write_count);

      #HALF;
      if (ps_scl_i !== 1'b1 || ps_sda_i !== 1'b1)
         $fatal(1, "bus not released after STOP: scl=%b sda=%b", ps_scl_i, ps_sda_i);

      $display("PASS: I2C write lane/address/data and byte reads through ram_arbiter");
      $finish;
   end
endmodule
