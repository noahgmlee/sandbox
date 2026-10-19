module tb_spi;

   reg rst_n;
   reg mosi;
   reg clk;
   reg cs_n;
   wire miso;

   // instantiate the device under test
   spi_device dut (
      .rst_n (rst_n),
      .mosi  (mosi),
      .clk   (clk),
      .cs_n  (cs_n),
      .miso  (miso)
   );

   // free-running clock, 10 time-unit period
   initial clk = 1'b0;
   always #5 clk = ~clk;

   initial begin
      // optional waveform dump (requires verilating with --trace)
      $dumpfile("tb_spi.vcd");
      $dumpvars(0, tb_spi);

      // start in reset, deselected
      rst_n = 1'b0;
      cs_n  = 1'b1;
      mosi  = 1'b0;
      #12;

      // release reset
      rst_n = 1'b1;
      #10;

      // select the slave
      cs_n = 1'b0;
      #50;

      // deselect
      cs_n = 1'b1;
      #20;

      $finish;
   end

   // print signal state on every clock edge so you can watch it change
   always @(posedge clk) begin
      $display("t=%0t rst_n=%b cs_n=%b mosi=%b miso=%b", $time, rst_n, cs_n, mosi, miso);
   end

endmodule
