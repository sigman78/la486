// The PC's memory in the ULX3S's SDRAM.
//
// open486's cache (ddr3_bridge) asks for whole lines of 16 bytes, through the part of the Xilinx MIG's "app" interface
// that it uses, on the PC's clock. Here a line becomes eight accesses to the 16-bit SDRAM, on the SDRAM's own clock.
//
//   ddr3_bridge -> requests (FIFO) -> one 16-bit access a clock -> sdram_ctrl -> pads
//               <- answers (FIFO)  <- eight words are a line    <-
//
// Order: lines are read and written in the order they were asked for, so a read sees every write before it.
//
// Where things are. The bridge numbers its memory as on open486's own board: RAM from 0, the SVGA frame buffer from
// 128 MB and the VGA's memory from 144 MB. There are 32 MB here, so the last two move:
//
//   0          RAM           RAM_MB (30)
//   30 MB      frame buffer  1.75 MB
//   31.75 MB   VGA memory    256 KB
//
// The MIG takes a write's address and data separately. This port takes both in the same clock, which the bridge always
// offers (it holds each until it is taken).
module line_port #(
    parameter int unsigned CLK_HZ     = 100_000_000,  // of clk_mem
    parameter int unsigned READ_DELAY = 6,            // see sdram_ctrl; 6 with the ULX3S's pads at 100 MHz
    parameter int unsigned RAM_MB     = 30
) (
    // the PC's side
    input  logic         clk,
    input  logic         rst,
    output logic         ready,              // the SDRAM's start-up is over; nothing is taken before
    input  logic [27:0]  app_addr,           // in 16-bit words, the low 3 bits 0
    input  logic [2:0]   app_cmd,            // 0 write, 1 read
    input  logic         app_en,
    output logic         app_rdy,
    input  logic [127:0] app_wdf_data,
    input  logic [15:0]  app_wdf_mask,       // 1: this byte is not written
    input  logic         app_wdf_wren,
    output logic         app_wdf_rdy,
    output logic [127:0] app_rd_data,
    output logic         app_rd_data_valid,  // the bridge has room for every line it asked for

    // the SDRAM's side
    input  logic         clk_mem,
    input  logic         rst_mem,            // from the same event as rst
    output logic         sdram_csn,
    output logic         sdram_rasn,
    output logic         sdram_casn,
    output logic         sdram_wen,
    output logic [1:0]   sdram_ba,
    output logic [12:0]  sdram_a,
    output logic [1:0]   sdram_dqm,
    output logic [15:0]  sdram_dq_out,
    output logic         sdram_dq_oe,
    input  logic [15:0]  sdram_dq_in
);
    typedef struct packed {
        logic         write;
        logic [20:0]  line;                  // address / 16
        logic [15:0]  strobe;                // 1: this byte is written
        logic [127:0] data;
    } request_t;

    // ---- the PC's side -------------------------------------------------------------------------
    // Address / 16 on the bridge's side: bit 23 is 128 MB, bit 20 then tells the VGA's memory from the frame buffer.
    wire  [23:0] asked = app_addr[26:3];
    logic [20:0] line;
    assign line = !asked[23] ? asked[20:0] : asked[20] ? {7'b1111111, asked[13:0]} : {4'b1111, asked[16:0]};

    wire is_read = app_cmd == 3'b001;
    wire offered = app_en && (is_read || app_wdf_wren);
    logic room;
    assign app_rdy     = ready && room && offered;
    assign app_wdf_rdy = app_rdy && !is_read;

    promise lines_are_aligned  (.clk, .rst, .kept(!app_en || app_addr[2:0] == '0));
    promise read_or_write_only (.clk, .rst, .kept(!app_en || app_cmd[2:1] == '0));
    promise data_with_command  (.clk, .rst, .kept(!app_wdf_wren || (app_en && !is_read)));
    promise inside_the_memory  (.clk, .rst, .kept(!app_en ||
        (!asked[23] ? asked < 24'(RAM_MB) << 16 : asked[20] ? asked[19:14] == '0 : asked[19:0] < 20'h1C000)));

    request_t waiting, now;
    logic waiting_valid, waiting_ready;

    /* verilator lint_off PINCONNECTEMPTY */
    fifo_async #(.WIDTH($bits(request_t)), .DEPTH(8)) requests (
        .wr_clk(clk), .wr_rst(rst),
        .in_data({!is_read, line, ~app_wdf_mask, app_wdf_data}), .in_valid(ready && offered), .in_ready(room), .in_room(),
        .rd_clk(clk_mem), .rd_rst(rst_mem),
        .out_data(waiting), .out_valid(waiting_valid), .out_ready(waiting_ready)
    );
    /* verilator lint_on PINCONNECTEMPTY */

    // ---- one line at a time, one word a clock --------------------------------------------------
    logic       idle, high;                  // idle: nothing of a line left to do
    logic       final_word;                  // the access offered is the line's last one
    logic [3:0] todo;                        // dwords of the line still to do; a write leaves out those without a byte
    logic [1:0] dword;                       // the first of them
    logic       step_valid, step_ready;

    // `idle` and `final_word` are worked out a clock ahead: from here the way goes on through the FIFO's pointer to its
    // `out_valid`, and with `todo` at its start it was the slowest one of this clock.
    assign dword         = todo[0] ? 2'd0 : todo[1] ? 2'd1 : todo[2] ? 2'd2 : 2'd3;
    assign step_valid    = !idle;
    wire   step          = step_valid && step_ready;
    wire   last_dword    = (todo & (todo - 4'd1)) == '0;
    assign waiting_ready = idle || (final_word && step_ready);

    logic [3:0] wanted;                      // `todo` for the line that waits
    always_comb for (int i = 0; i < 4; i++) wanted[i] = !waiting.write || waiting.strobe[4*i +: 4] != '0;

    always_ff @(posedge clk_mem) begin
        if (step) begin
            high       <= !high;
            final_word <= !high && last_dword;
            if (high) todo[dword] <= 1'b0;
        end
        if (waiting_ready) begin
            idle       <= !waiting_valid || wanted == '0;
            high       <= 1'b0;
            final_word <= 1'b0;
            now        <= waiting;
            todo       <= wanted;
        end
        if (rst_mem) begin
            idle       <= 1'b1;
            final_word <= 1'b0;
        end
    end

    typedef struct packed {
        logic        same_row;
        logic        write;
        logic [23:0] address;
        logic [1:0]  mask;
        logic [15:0] data;
    } access_t;

    access_t chosen, access;
    logic same_row, access_valid, access_ready;
    wire [2:0] word = {dword, high};
    assign chosen = '{same_row, now.write, {now.line, word}, now.strobe[2*word +: 2], now.data[16*word +: 16]};

    mem_same_row row_check (.clk(clk_mem), .valid(step_valid), .ready(step_ready), .row(now.line[20:6]), .same(same_row));

    pipe_reg #(.WIDTH($bits(access_t)), .REGISTER_READY(1'b1)) stage (
        .clk(clk_mem), .rst(rst_mem),
        .in_data(chosen), .in_valid(step_valid), .in_ready(step_ready),
        .out_data(access), .out_valid(access_valid), .out_ready(access_ready)
    );

    logic        read_valid, init_done;
    logic [15:0] read_data;

    sdram_ctrl #(.CLK_HZ(CLK_HZ), .CAS_LATENCY(2), .READ_DELAY(READ_DELAY)) controller (
        .clk(clk_mem), .rst(rst_mem),
        .req_valid(access_valid), .req_ready(access_ready), .req_write(access.write), .req_addr(access.address),
        .req_same(access.same_row), .req_wdata(access.data), .req_mask(access.mask),
        .rsp_valid(read_valid), .rsp_rdata(read_data), .*
    );

    // ---- the answers ---------------------------------------------------------------------------
    logic [2:0]   count;
    logic [127:0] words;
    logic         whole, answer_room;
    always_ff @(posedge clk_mem) begin
        whole <= read_valid && count == 3'd7 && !rst_mem;
        if (read_valid) begin
            count <= count + 3'd1;
            words <= {read_data, words[127:16]};
        end
        if (rst_mem) count <= '0;
    end

    // A line takes at least 80 ns to come out of the SDRAM and one clock to leave this FIFO, so it does not fill up.
    /* verilator lint_off PINCONNECTEMPTY */
    fifo_async #(.WIDTH(128), .DEPTH(4)) answers (
        .wr_clk(clk_mem), .wr_rst(rst_mem),
        .in_data(words), .in_valid(whole), .in_ready(answer_room), .in_room(),
        .rd_clk(clk), .rd_rst(rst),
        .out_data(app_rd_data), .out_valid(app_rd_data_valid), .out_ready(1'b1)
    );
    /* verilator lint_on PINCONNECTEMPTY */
    promise answers_have_room (.clk(clk_mem), .rst(rst_mem), .kept(!whole || answer_room));

    logic [1:0] init_seen;
    always_ff @(posedge clk) init_seen <= rst ? '0 : {init_seen[0], init_done};
    assign ready = init_seen[1];
endmodule
