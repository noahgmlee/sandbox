`timescale 1ns/1ps

module ram_arbiter #(parameter CLIENTS=3)(
   input clk,
   input rst_n,
   input [CLIENTS-1:0][3:0] we,
   input [CLIENTS-1:0][31:0] datai,
   input [CLIENTS-1:0] req,
   input [CLIENTS-1:0][31:0] addr,
   output reg [CLIENTS-1:0] valid,
   output reg [CLIENTS-1:0][31:0] data_resp,
   output [31:0] addr_out,
   output [31:0] data_out,
   output [3:0] we_out,
   input [31:0] data_in,
   output reg ram_en
);

// Nets & Defs
//
typedef enum logic [1:0] {
    IDLE  = 2'b00,
    REQ_PENDING = 2'b01,
    RESP_READY = 2'b10
} arbit_state_t;

arbit_state_t arbiter_state, next_arbiter_state;

localparam int IDX_W = (CLIENTS > 1) ? $clog2(CLIENTS) : 1;
reg [IDX_W-1:0] client_id;
logic [IDX_W-1:0] next_client_id;

logic ram_en_int;

// SEQ
//
always_ff @(posedge clk or negedge rst_n) begin
   if (!rst_n) begin
      arbiter_state <= IDLE;
      client_id <= '0;
      data_resp <= {CLIENTS * 32 {1'b0}};
      valid <= 3'b000;
      ram_en <= 1'b0;
   end else begin
      arbiter_state <= next_arbiter_state;
      client_id <= next_client_id;
      
      // ram_en is the edge trigger for the REQ_PENDING state, which lasts one clock cycle
      // the next edge its flopped by the AXI BRAM block
      // and the next edge data is ready
      // we only supply a 1 cycle validity pulse.
      ram_en <= ram_en_int;
      valid <= (arbiter_state == RESP_READY) ? ({{(CLIENTS-1){1'b0}}, 1'b1} << client_id) : '0;
      data_resp[client_id] <= data_in;
   end
end

// COMBO
//
assign addr_out = addr[client_id];
assign data_out = datai[client_id];
assign we_out = we[client_id];

always_comb begin
   next_arbiter_state = arbiter_state;
   next_client_id = client_id;
   ram_en_int = 1'b0;
   case (arbiter_state)
      IDLE: begin
         if (req[client_id]) begin
            next_arbiter_state = REQ_PENDING;
            ram_en_int = 1'b1;
         end else begin
            if (next_client_id == (CLIENTS - 1)) begin
               next_client_id = 0;
            end else begin
               next_client_id = next_client_id + 1;
            end
         end
      end
      REQ_PENDING: begin
         next_arbiter_state = RESP_READY;
      end
      RESP_READY: begin
         next_arbiter_state = IDLE;
         if (next_client_id == CLIENTS) begin
            next_client_id = 0;
         end else begin
            next_client_id = next_client_id + 1;
         end
      end
   endcase
end


endmodule
