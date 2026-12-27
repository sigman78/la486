// In place of open486's c3_fpu.v, for a core 3 built with NO_FPU: there the decoder makes no x87 micro-op (C_FPU), so
// nothing ever asks this module for anything and it only has to stay out of the way.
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
    output              fp_hold,                // W waits
    output              fp_mf,                  // W faults with #MF
    output              fp_ld,                  // FNSTSW AX takes fp_d
    output      [31:0]  fp_d,
    output              fp_skip, fp_fill, fp_fskip,
    output      [31:0]  fp_fdat,
    input               sq_pend,                // the store queue waits for x87 data
    output              fp_axp,
    output              w_sdok,                 // W's store data is valid
    output              irq13
);
assign { fp_hold, fp_mf, fp_ld, fp_skip, fp_fill, fp_fskip, fp_axp, irq13 } = 8'd0;
assign fp_d = 32'd0;
assign fp_fdat = 32'd0;
assign w_sdok = 1'b1;

`ifndef SYNTHESIS
always @(posedge clk) if (rst_n && ((w_v && w_u[`U_CLS] == `C_FPU) || sq_pend)) begin
    $display("[nofpu] ERROR: an x87 micro-op reached W at %0t", $time);
    $finish;
end
`endif
endmodule
