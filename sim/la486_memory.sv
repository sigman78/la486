// Simulation: the PC's memory as on the ULX3S. line_port, the registers of pccfpga's synth/sdram_pads.sv and the strict
// SDRAM model. The SDRAM's clock is its own, 100 MHz, at any phase to the PC's.
`timescale 1ns/1ps
module la486_memory #(
    parameter real PERIOD = 10.0,
    parameter real START  = 3.1                // when its clock begins: its phase
) (
    input  logic         clk,
    input  logic         rst,
    output logic         ready,
    input  logic [27:0]  app_addr,
    input  logic [2:0]   app_cmd,
    input  logic         app_en,
    output logic         app_rdy,
    input  logic [127:0] app_wdf_data,
    input  logic [15:0]  app_wdf_mask,
    input  logic         app_wdf_wren,
    output logic         app_wdf_rdy,
    output logic [127:0] app_rd_data,
    output logic         app_rd_data_valid
);
    logic clk_mem = 1'b0;
    initial begin
        #(START);
        forever #(PERIOD / 2.0) clk_mem = !clk_mem;
    end

    logic rst_mem;
    reset_sync memory_reset (.clk(clk_mem), .arst(rst), .rst(rst_mem));

    logic        sdram_csn, sdram_rasn, sdram_casn, sdram_wen, sdram_dq_oe;
    logic [1:0]  sdram_ba, sdram_dqm;
    logic [12:0] sdram_a;
    logic [15:0] sdram_dq_out, sdram_dq_in;

    line_port port (.*);

    // Two registers on the way out. On the way in one, and one more for the clock that the pins and the chip's 5.4 ns
    // take on the board: READ_DELAY = 6 there and here.
    typedef struct packed {
        logic [3:0]  command;
        logic [1:0]  ba;
        logic [12:0] a;
        logic [1:0]  dqm;
        logic [15:0] dq;
    } pins_t;
    pins_t inner = '{command: 4'b0111, default: '0}, outer = '{command: 4'b0111, default: '0};
    logic oe_inner = 1'b0, oe_outer = 1'b0, chip_drives;
    logic [15:0] dq_pin, dq_late;
    always_ff @(posedge clk_mem) begin
        inner       <= '{{sdram_csn, sdram_rasn, sdram_casn, sdram_wen}, sdram_ba, sdram_a, sdram_dqm, sdram_dq_out};
        outer       <= inner;
        oe_inner    <= sdram_dq_oe;
        oe_outer    <= sdram_dq_oe || oe_inner;
        dq_late     <= dq_pin;
        sdram_dq_in <= dq_late;
    end

    int unsigned errors;
    sdram_model #(.REF_WINDOW(32), .T_REF_NS(250_000.0)) sdram (
        .clk(~clk_mem), .power_off(rst), .cke(1'b1),
        .csn(outer.command[3]), .rasn(outer.command[2]), .casn(outer.command[1]), .wen(outer.command[0]),
        .ba(outer.ba), .a(outer.a), .dqm(outer.dqm), .dq_i(outer.dq), .dq_i_oe(oe_outer),
        .dq_o(dq_pin), .dq_o_oe(chip_drives), .errors(errors)
    );

    initial for (int i = 0; i < 1 << 24; i++) sdram.mem[i] = '0;

    // A line as the PC numbers it (address / 16), for testbenches
    function automatic logic [127:0] peek_line(input logic [27:0] n);
        logic [20:0] at;
        at = !n[23] ? n[20:0] : n[20] ? {7'b1111111, n[13:0]} : {4'b1111, n[16:0]};
        for (int w = 0; w < 8; w++) peek_line[16*w +: 16] = sdram.mem[{at, 3'(w)}];
    endfunction
endmodule
