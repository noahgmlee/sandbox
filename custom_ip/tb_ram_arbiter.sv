`timescale 1ns/1ps

module tb_ram_arbiter;
   localparam int CLIENTS = 3;

   logic clk;
   logic rst_n;
   logic [CLIENTS-1:0][3:0] we;
   logic [CLIENTS-1:0][31:0] datai;
   logic [CLIENTS-1:0] req;
   logic [CLIENTS-1:0][31:0] addr;
   logic [CLIENTS-1:0] valid;
   logic [CLIENTS-1:0][31:0] data_resp;
   logic [31:0] addr_out;
   logic [31:0] data_out;
   logic [3:0] we_out;
   logic [31:0] data_in;
   logic ram_en;

   logic [31:0] memory [0:7];

   ram_arbiter #(.CLIENTS(CLIENTS)) dut (
      .clk       (clk),
      .rst_n     (rst_n),
      .we        (we),
      .datai     (datai),
      .req       (req),
      .addr      (addr),
      .valid     (valid),
      .data_resp (data_resp),
      .addr_out  (addr_out),
      .data_out  (data_out),
      .we_out    (we_out),
      .data_in   (data_in),
      .ram_en    (ram_en)
   );

   initial clk = 1'b0;
   always #5 clk = ~clk;

   always_ff @(posedge clk or negedge rst_n) begin
      if (!rst_n) begin
         data_in <= '0;
      end else if (ram_en) begin
         if (we_out == 4'b0000) begin
            data_in <= memory[addr_out[4:2]];
         end else begin
            for (int lane = 0; lane < 4; lane++) begin
               if (we_out[lane])
                  memory[addr_out[4:2]][lane*8 +: 8] <= data_out[lane*8 +: 8];
            end
         end
      end
   end

   task automatic issue_request(
      input integer client,
      input logic [31:0] request_addr,
      input logic [3:0] request_we,
      input logic [31:0] request_data,
      input logic check_read_data,
      input logic [31:0] expected_read_data
   );
      integer timeout;
      begin
         @(negedge clk);
         addr[client] = request_addr;
         we[client] = request_we;
         datai[client] = request_data;
         req[client] = 1'b1;

         timeout = 0;
         while (ram_en !== 1'b1) begin
            @(negedge clk);
            timeout = timeout + 1;
            if (timeout > 30)
               $fatal(1, "timed out waiting for RAM enable for client %0d", client);
         end

         if (addr_out !== request_addr)
            $fatal(1, "client %0d address mismatch: got %08h expected %08h",
                   client, addr_out, request_addr);
         if (we_out !== request_we)
            $fatal(1, "client %0d write-enable mismatch: got %b expected %b",
                   client, we_out, request_we);
         if (request_we != 4'b0000 && data_out !== request_data)
            $fatal(1, "client %0d write-data mismatch: got %08h expected %08h",
                   client, data_out, request_data);

         req[client] = 1'b0;
         timeout = 0;
         while (valid[client] !== 1'b1) begin
            @(negedge clk);
            timeout = timeout + 1;
            if (timeout > 10)
               $fatal(1, "timed out waiting for completion for client %0d", client);
         end

         if (valid !== ({{(CLIENTS-1){1'b0}}, 1'b1} << client))
            $fatal(1, "completion routed to wrong client(s): valid=%b", valid);
         if (check_read_data && data_resp[client] !== expected_read_data)
            $fatal(1, "client %0d read-data mismatch: got %08h expected %08h",
                   client, data_resp[client], expected_read_data);

         @(negedge clk);
         if (valid !== '0)
            $fatal(1, "completion should be a one-cycle pulse, valid=%b", valid);
      end
   endtask

   initial begin
      rst_n = 1'b0;
      req = '0;
      we = '0;
      datai = '0;
      addr = '0;

      memory[0] = 32'hA5C3_7E19;
      memory[1] = 32'h1122_3344;
      memory[2] = 32'h5A69_C3D2;
      memory[3] = '0;
      memory[4] = '0;
      memory[5] = '0;
      memory[6] = '0;
      memory[7] = '0;

      repeat (2) @(negedge clk);
      rst_n = 1'b1;
      repeat (2) @(negedge clk);

      issue_request(0, 32'h0000_0004, 4'b0010, 32'h0000_D600, 1'b0, '0);
      if (memory[1] !== 32'h1122_D644)
         $fatal(1, "byte-lane write failed: got %08h", memory[1]);

      issue_request(2, 32'h0000_0008, 4'b0000, '0, 1'b1, 32'h5A69_C3D2);
      issue_request(1, 32'h0000_0000, 4'b0000, '0, 1'b1, 32'hA5C3_7E19);

      $display("PASS: RAM arbiter address/data selection, byte writes, and read responses");
      $finish;
   end
endmodule
