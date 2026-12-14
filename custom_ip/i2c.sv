`timescale 1ns/1ps

module i2c_device(
   input rst_n,
   input scl_i,
   output scl_o,
   input scl_t,
   input sda_i,
   output sda_o,
   input sda_t,
   input sys_clk,

   // ram_arbiter client port
   output reg ram_req,         // held high until ram_valid
   input ram_valid,            // 1-cycle completion pulse from arbiter
   input [31:0] ram_rd_data,   // arbiter data_resp for this client
   output [31:0] addr,
   output [31:0] wr_data,
   output [3:0] wr_en
);

// Nets & Defs scl
//
typedef enum logic [2:0] {
    IDLE  = 3'b000,
    RECV_OP = 3'b001,
    RECV_ADDRESS = 3'b010,
    RECV_DATA = 3'b011,
    PENDING_TX = 3'b100,
    READING = 3'b101,
    STOP = 3'b110
} i2c_state_t;

i2c_state_t i2c_state, next_i2c_state;

wire execute_op;
reg [63:0] data;
reg [14:0] address;
wire [7:0] wr_data_int = data[7:0];
reg [63:0] bit_count;
reg stretch_n; // perform register interaction in one transfer - stretch the clock until the arbiter is finished
reg stretch_due;
reg tx_n;
reg ack_due; // active low ack
reg ack_n;
reg latch_addr;
reg clr;
reg wr_op;
reg start;
reg stop;


// Nets & Defs SYS clk.
//
reg execute_op_cdc_int;
reg execute_op_cdc;

reg [7:0] int_data;
reg [2:0] rd_ptr;

wire sda_drv_n = ack_n & tx_n;
wire scl = (scl_t | scl_i) & stretch_n;
wire sda = (sda_t | sda_i) & sda_drv_n;
assign scl_o = scl;
assign sda_o = sda;

assign addr = {17'b0, address};

/////////// SPI CLK ////////////
// SEQUENTIAL
//
always_ff @(negedge sda or negedge rst_n) begin
  if (!rst_n) begin
    start <= 1'b0;
  end else if (scl) begin
    start <= !stop;
  end
end

always_ff @(posedge sda or negedge rst_n) begin
  if (!rst_n) begin
    stop <= 1'b0;
  end else if (scl) begin
    stop <= start;
  end
end

wire bus_free = start ~^ stop;

always_ff @(posedge scl or posedge bus_free or negedge rst_n) begin
  if (!rst_n || bus_free) begin
    i2c_state <= IDLE;
    bit_count <= '0;
    data <= '0;
    wr_op <= 1'b0;
  end else begin
    i2c_state <= next_i2c_state;
    bit_count <= {bit_count[62:0], 1'b1};
    if (ack_n) begin
      data <= {data[62:0], sda};
    end
    if (latch_addr) begin
      address <= data[14:0];
      wr_op <= data[15];
    end
    if (clr) begin
      bit_count <= '0;
    end
  end
end

always_ff @(negedge scl or negedge rst_n) begin
  if (!rst_n) begin
    ack_n <= 1'b1;
    tx_n <= 1'b1;
    rd_ptr <= 3'd7;
  end else begin       
    ack_n <= ack_due;
    if (i2c_state == READING && !bit_count[16]) begin
      tx_n <= int_data[rd_ptr];
      rd_ptr <= rd_ptr - 3'd1;
    end else begin
      tx_n <= 1'b1;
      rd_ptr <= 3'd7;
    end
  end
end

always_ff @(negedge scl or posedge ram_valid or negedge rst_n) begin
  if (!rst_n) begin
    stretch_n <= 1'b1;
  end else if (ram_valid) begin
    stretch_n <= 1'b1;
  end else if (stretch_due) begin
    stretch_n <= 1'b0;
  end
end

assign execute_op = !stretch_n;

// COMBO
//
always_comb begin
  ack_due = 1'b1;
  stretch_due = 1'b0;
  clr = 1'b0;
  latch_addr = 1'b0;
  next_i2c_state = i2c_state;
  case (i2c_state)
    IDLE: begin
      clr = 1'b1;
      if (!bus_free) begin // start condition
        clr = 1'b0;
        next_i2c_state = RECV_OP;
      end
    end
    RECV_OP: begin
      if (bit_count[7] & !bit_count[8]) begin
        ack_due = 1'b0;
        if (!data[0]) begin // check wr bit
          next_i2c_state = RECV_ADDRESS;
        end else begin
          next_i2c_state = READING;
        end
      end
    end
    RECV_ADDRESS: begin
      if (bit_count[16] & !bit_count[17]) begin
        ack_due = 1'b0; // one cycle ack pulse
      end else if (bit_count[25] & !bit_count[26]) begin
        ack_due = 1'b0;
        latch_addr = 1'b1;
        if (data[15]) begin
          next_i2c_state = RECV_DATA;
        end else begin
          next_i2c_state = PENDING_TX;
        end
      end
    end
    RECV_DATA: begin
      if (bit_count[34] & !bit_count[35]) begin
        ack_due = 1'b0; // one cycle ack pulse
        next_i2c_state = PENDING_TX;
      end
    end
    PENDING_TX: begin
      stretch_due = 1'b1;
      next_i2c_state = STOP;
    end
    READING: begin
      if (bit_count[16] & !bit_count[17]) begin
        next_i2c_state = STOP;
      end
    end
    STOP: begin
      if (stop) begin
        next_i2c_state = IDLE;
      end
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
      execute_op_cdc_int <= 1'b0;
      execute_op_cdc <= 1'b0;
      execute_op_prev <= 1'b0;
   end else begin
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
      int_data <= 'b0;
   end else begin
      if (execute_op_cdc & !execute_op_prev) begin
         ram_req <= 1'b1;
      end else if (ram_valid) begin
         ram_req <= 1'b0;
      end
      if (ram_valid) begin
         case (address[1:0])
            2'b00: int_data <= ram_rd_data[7:0];
            2'b01: int_data <= ram_rd_data[15:8];
            2'b10: int_data <= ram_rd_data[23:16];
            2'b11: int_data <= ram_rd_data[31:24];
         endcase
      end
   end
end

endmodule

