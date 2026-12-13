`timescale 1ns/1ps

module spi_device(
   input rst_n,
   input mosi,
   input spi_clk,
   input cs_n, // active low chip select
   input sys_clk,
   // ram_arbiter client port
   output reg ram_req,         // held high until ram_valid
   input ram_valid,            // 1-cycle completion pulse from arbiter
   input [31:0] ram_rd_data,   // arbiter data_resp for this client
   output [31:0] addr,
   output [31:0] wr_data,
   output [3:0] wr_en,
   output miso
);

// Nets & Defs SPI clk
//
typedef enum logic [2:0] {
    IDLE  = 3'b000,
    RECV_ADDRESS = 3'b001,
    RECV_DATA = 3'b010,
    PENDING_READ = 3'b011,
    ERROR = 3'b100
} spi_state_t;

spi_state_t spi_state, next_spi_state;

wire selected;
reg wr_op;
reg execute_op;
reg [14:0] address;
reg [7:0] wr_data_int; 
reg [31:0] bit_count;

// Nets & Defs SYS clk.
//
reg wr_op_cdc_int;
reg wr_op_cdc;
reg execute_op_cdc_int;
reg execute_op_cdc;

reg [7:0] int_miso;
reg [2:0] rd_ptr;

assign addr = {17'b0, address};

assign selected = !cs_n;
assign miso = int_miso[rd_ptr];

/////////// SPI CLK ////////////
// SEQUENTIAL
//
always_ff @(posedge spi_clk or negedge rst_n or negedge selected) begin
   if (!rst_n) begin
      spi_state <= IDLE;
      bit_count <= 0;
      wr_op <= 1'b0;
      execute_op <= 1'b0;
      rd_ptr <= 7;
   end else begin
      spi_state <= next_spi_state;
      if (!selected) begin
         bit_count <= 0;
         rd_ptr <= 7;
         execute_op <= 1'b0;
      end else begin
         bit_count <= {bit_count[30:0], 1'b1};
         // Data out shift
         rd_ptr <= rd_ptr - 1;
         case (spi_state)
            IDLE: begin
               wr_op <= mosi; // Capture the write operation bit
               execute_op <= 1'b0;
            end
            RECV_ADDRESS: begin
               address <= {address[13:0], mosi};
               if (bit_count[14] & !bit_count[15] && !wr_op) begin
                  // Address reception complete
                  execute_op <= 1'b1;
               end
            end
            RECV_DATA: begin
               wr_data_int <= {wr_data_int[6:0], mosi};
               if (bit_count[22] & !bit_count[23] && wr_op) begin
                  // Address reception complete
                  execute_op <= 1'b1;
               end
            end
         endcase
      end
   end
end

// COMBO
//
always_comb begin
   next_spi_state = spi_state;
   case (spi_state)
      IDLE: begin
         if (selected) begin
            next_spi_state = RECV_ADDRESS;
         end
      end
      RECV_ADDRESS: begin
         if ((bit_count[14] & !bit_count[15]) && selected) begin
            if (wr_op)
               next_spi_state = RECV_DATA;
            else begin
               next_spi_state = PENDING_READ;
            end
         end
      end
      RECV_DATA: begin
         if ((bit_count[22] & !bit_count[23]) && selected) begin
            next_spi_state = IDLE;
         end
      end
      PENDING_READ: begin
         if ((bit_count[6] & !bit_count[7])) begin
            next_spi_state = IDLE;
         end
      end
      ERROR: begin
         next_spi_state = IDLE;
      end
   endcase
end

//////////// SYS CLK ////////////////
assign wr_data[7:0] = address[1:0] == 2'b00 ? wr_data_int : 8'b0;
assign wr_data[15:8] = address[1:0] == 2'b01 ? wr_data_int : 8'b0;
assign wr_data[23:16] = address[1:0] == 2'b10 ? wr_data_int : 8'b0;
assign wr_data[31:24] = address[1:0] == 2'b11 ? wr_data_int : 8'b0;
assign wr_en = !wr_op ? 4'b0000 :
               address[1:0] == 2'b00 ? 4'b0001 :
               address[1:0] == 2'b01 ? 4'b0010 :
               address[1:0] == 2'b10 ? 4'b0100 : 4'b1000;

// Sequential logic
// CDC flops
reg execute_op_prev;
always_ff @(posedge sys_clk or negedge rst_n) begin
   if (!rst_n) begin
      wr_op_cdc_int <= 1'b0;
      wr_op_cdc <= 1'b0;
      execute_op_cdc_int <= 1'b0;
      execute_op_cdc <= 1'b0;
      execute_op_prev <= 1'b0;
   end else begin
      wr_op_cdc_int <= wr_op;
      wr_op_cdc <= wr_op_cdc_int;
      execute_op_cdc_int <= execute_op;
      execute_op_cdc <= execute_op_cdc_int;
      execute_op_prev <= execute_op_cdc;
   end
end

// Arbiter request/response
// Raise ram_req on the synchronized execute edge, hold it until the
// arbiter returns valid, then latch the selected byte for MISO.
always_ff @(posedge sys_clk or negedge rst_n) begin
   if (!rst_n) begin
      ram_req <= 1'b0;
      int_miso <= 8'h00;
   end else begin
      if (execute_op_cdc & !execute_op_prev) begin
         ram_req <= 1'b1;
      end else if (ram_valid) begin
         ram_req <= 1'b0;
      end
      if (ram_valid) begin
         case (address[1:0])
            2'b00: int_miso <= ram_rd_data[7:0];
            2'b01: int_miso <= ram_rd_data[15:8];
            2'b10: int_miso <= ram_rd_data[23:16];
            2'b11: int_miso <= ram_rd_data[31:24];
         endcase
      end
   end
end

endmodule

