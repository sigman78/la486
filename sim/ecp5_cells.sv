// Simulation: the ECP5 cells that rtl/top uses, as far as it uses them.
`timescale 1ns/1ps

// One output of the PLL: the oscillator divided by DIV, later by CPHASE + FPHASE / 8 periods of it. Every edge is computed
// from the start, so that outputs of one PLL never drift apart.
module pll_tap #(
    parameter bit  ENABLED = 0,
    parameter int  DIV     = 1,
    parameter real PHASE   = 0.0                        // in periods of the oscillator
) (
    input  real  vco, zero,                             // the oscillator's period, and the moment its phase is 0. 0: not yet
    output logic clk
);
    real rise;
    initial begin
        clk = 1'b0;
        if (ENABLED) begin
            wait (zero != 0.0);
            rise = zero + vco * PHASE;
            forever begin
                #(rise - $realtime) clk = 1'b1;
                #(rise + vco * DIV / 2.0 - $realtime) clk = 1'b0;
                rise = rise + vco * DIV;
            end
        end
    end
endmodule

// The input's period is measured once. CLKFB is not looked at: the feedback output is the
// one that FEEDBK_PATH names.
/* verilator lint_off UNUSEDPARAM */
module EHXPLLL #(
    parameter PLLRST_ENA = "", parameter INTFB_WAKE = "", parameter STDBY_ENABLE = "", parameter DPHASE_SOURCE = "",
    parameter OUTDIVIDER_MUXA = "", parameter OUTDIVIDER_MUXB = "", parameter OUTDIVIDER_MUXC = "", parameter OUTDIVIDER_MUXD = "",
    parameter FEEDBK_PATH = "CLKOP",
    parameter int CLKI_DIV = 1, parameter int CLKFB_DIV = 1,
    parameter CLKOP_ENABLE = "DISABLED",  parameter int CLKOP_DIV = 8,  parameter int CLKOP_CPHASE = 0,  parameter int CLKOP_FPHASE = 0,
    parameter CLKOS_ENABLE = "DISABLED",  parameter int CLKOS_DIV = 8,  parameter int CLKOS_CPHASE = 0,  parameter int CLKOS_FPHASE = 0,
    parameter CLKOS2_ENABLE = "DISABLED", parameter int CLKOS2_DIV = 8, parameter int CLKOS2_CPHASE = 0, parameter int CLKOS2_FPHASE = 0,
    parameter CLKOS3_ENABLE = "DISABLED", parameter int CLKOS3_DIV = 8, parameter int CLKOS3_CPHASE = 0, parameter int CLKOS3_FPHASE = 0
) (
    input  logic RST, STDBY, CLKI, CLKFB, PHASESEL0, PHASESEL1, PHASEDIR, PHASESTEP, PHASELOADREG, PLLWAKESYNC,
    input  logic ENCLKOP, ENCLKOS, ENCLKOS2, ENCLKOS3,
    output logic CLKOP, CLKOS, CLKOS2, CLKOS3, LOCK, CLKINTFB, INTLOCK, REFCLK
);
    localparam bit  BY_OP  = FEEDBK_PATH == "CLKOP";
    localparam int  FB_DIV = BY_OP ? CLKOP_DIV : CLKOS_DIV;
    localparam real FB_AT  = BY_OP ? CLKOP_CPHASE + CLKOP_FPHASE / 8.0 : CLKOS_CPHASE + CLKOS_FPHASE / 8.0;
    real VCO = 0.0, ZERO = 0.0, first, period;

    pll_tap #(.ENABLED(CLKOP_ENABLE  == "ENABLED"), .DIV(CLKOP_DIV), .PHASE(CLKOP_CPHASE  + CLKOP_FPHASE  / 8.0)) op (.vco(VCO), .zero(ZERO), .clk(CLKOP));
    pll_tap #(.ENABLED(CLKOS_ENABLE  == "ENABLED"), .DIV(CLKOS_DIV), .PHASE(CLKOS_CPHASE  + CLKOS_FPHASE  / 8.0)) os (.vco(VCO), .zero(ZERO), .clk(CLKOS));
    pll_tap #(.ENABLED(CLKOS2_ENABLE == "ENABLED"), .DIV(CLKOS2_DIV), .PHASE(CLKOS2_CPHASE + CLKOS2_FPHASE / 8.0)) os2 (.vco(VCO), .zero(ZERO), .clk(CLKOS2));
    pll_tap #(.ENABLED(CLKOS3_ENABLE == "ENABLED"), .DIV(CLKOS3_DIV), .PHASE(CLKOS3_CPHASE + CLKOS3_FPHASE / 8.0)) os3 (.vco(VCO), .zero(ZERO), .clk(CLKOS3));

    initial begin
        LOCK = 1'b0;
        if (FEEDBK_PATH != "CLKOP" && FEEDBK_PATH != "CLKOS") $fatal(1, "EHXPLLL model: feedback path %s", FEEDBK_PATH);
        @(posedge CLKI) first = $realtime;
        @(posedge CLKI) period = $realtime - first;
        VCO  = period * CLKI_DIV / (CLKFB_DIV * FB_DIV);
        ZERO = first + 50.0 * period - VCO * FB_AT;      // the feedback output rises with the input
        if (VCO < 1.25 || VCO > 2.5)      $fatal(1, "%m: oscillator at %0.1f MHz", 1000.0 / VCO);
        if (1000.0 / period / CLKI_DIV < 10.0)       $fatal(1, "%m: phase detector below 10 MHz");
        if (RST || STDBY)                 $fatal(1, "%m: held in reset");
        $display("[pll] %m: oscillator %0.3f MHz, outputs %0.3f %0.3f %0.3f %0.3f", 1000.0 / VCO, 1000.0 / VCO / CLKOP_DIV,
                 1000.0 / VCO / CLKOS_DIV, 1000.0 / VCO / CLKOS2_DIV, 1000.0 / VCO / CLKOS3_DIV);
        #20000 LOCK = 1'b1;                              // until then the outputs run already, as a real PLL's do
    end
    assign {CLKINTFB, INTLOCK, REFCLK} = '0;
endmodule

// The clock switch, glitch-free (MODESEL 0) and DCSMODE "POS": after a change the output stays high from the old
// clock's next rising edge to the new clock's. Lattice FPGA-TN-02200 table 10.2: SEL = 01 is CLK0, 10 is CLK1, others 1.
module DCSC #(parameter DCSMODE = "POS") (input logic CLK0, CLK1, SEL0, SEL1, MODESEL, output logic DCSOUT);
    initial if (DCSMODE != "POS" || MODESEL) $fatal(1, "DCSC model: only POS, glitch-free");
    logic on0 = 1'b0, on1 = 1'b0;
    always @(posedge CLK0) on0 <= {SEL1, SEL0} == 2'b01 && !on1;
    always @(posedge CLK1) on1 <= {SEL1, SEL0} == 2'b10 && !on0;
    assign DCSOUT = (CLK0 || !on0) && (CLK1 || !on1);
endmodule

// D0 goes out with the clock high, D1 with it low
module ODDRX1F (input logic SCLK, RST, D0, D1, output logic Q);
    logic d1 = 1'b0;
    initial Q = 1'b0;
    // one assignment an edge: a glitch on the clock lane would start a pixel in the monitor
    always @(SCLK) if (SCLK) begin Q <= D0; d1 <= D1; end else Q <= d1;
endmodule

// The configuration clock's pin, after the configuration: the flash's clock.
module USRMCLK (input logic USRMCLKI, input logic USRMCLKTS);
endmodule
