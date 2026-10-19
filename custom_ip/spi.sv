module spi_device(
   input rst_n,
   input mosi,
   input clk,
   input cs_n, // active low chip select
   output miso
);

wire selected;
reg int_miso;

assign selected = !cs_n;
assign miso = int_miso;

always_ff @(negedge clk or negedge rst_n) begin
   if (!rst_n)
      int_miso <= 1'b0;
   else if (selected) begin 
      int_miso <= !int_miso;
   end
end

endmodule

