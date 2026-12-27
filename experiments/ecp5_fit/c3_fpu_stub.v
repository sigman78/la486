// Size-estimate stub for open486 core 3's c3_fpu (the x87 FPU and its clock crossing).
// NOT a functional "no FPU" CPU: it only removes the logic so that the integer core can be measured.
`include "c3_defs.vh"
module c3_fpu(
    input               clk, rst_n, clk_fpu,
    input               e_go,
    input       [`UW-1:0] e_u,
    input       [31:0]  e_lin,
    input               w_v,
    input       [`UW-1:0] w_u,
    input       [63:0]  w_ld,
    input               cmt, undo, w_flt,
    input       [31:0]  cr0,
    input               vm,
    input       [15:0]  cs_sel,
    input       [31:0]  cs_base,
    output              fp_hold, fp_mf, fp_ld,
    output      [31:0]  fp_d,
    output              fp_skip, fp_fill, fp_fskip,
    output      [31:0]  fp_fdat,
    input               sq_pend,
    output              fp_axp, w_sdok, irq13
);
assign { fp_hold, fp_mf, fp_ld, fp_skip, fp_fill, fp_fskip, fp_axp, irq13 } = 8'd0;
assign fp_d = 32'd0;
assign fp_fdat = 32'd0;
assign w_sdok = 1'b1;
endmodule
