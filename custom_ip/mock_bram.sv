module mock_bram (
   input logic clk,
   input logic rst_n,
   input logic en,
   input logic [31:0] addr,
   input logic [31:0] din,
   input logic [3:0] web,
   output logic [31:0] dout,
   output logic [31:0] read_count,
   output logic [31:0] write_count,
   output logic [31:0] last_write_addr,
   output logic [31:0] last_write_data,
   output logic [3:0] last_write_web
);

localparam logic [31:0] MOCK_WORD = 32'hA5C3_7E19;

always_ff @(posedge clk or negedge rst_n) begin
   if (!rst_n) begin
      dout <= MOCK_WORD;
      read_count <= 0;
      write_count <= 0;
      last_write_addr <= 0;
      last_write_data <= 0;
      last_write_web <= 0;
   end else if (en) begin
      if (web == 4'b0000) begin
         dout <= MOCK_WORD;
         read_count <= read_count + 1;
      end else begin
         write_count <= write_count + 1;
         last_write_addr <= addr;
         last_write_data <= din;
         last_write_web <= web;
      end
   end
end

endmodule
