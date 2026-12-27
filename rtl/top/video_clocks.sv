// The VGA's two pixel clocks for a DVI output, and the switch between them.
//
//   want_28 = 0   25.0 MHz    (a VGA's 25.175): the graphics modes, 640 dots a line
//   want_28 = 1   28.33 MHz   (a VGA's 28.322): text with 9-dot characters, 720 dots a line
//
// Each comes with a clock five times as fast for the serialiser. The 25 MHz pair is made elsewhere (pll_sys); the other
// one here, from an oscillator of 25 * 17 = 425 MHz. The two switches (DCSC) let no short pulse through, but they
// need not switch at the same moment, so `restart` is high from before the change until well after it: the serialiser has
// to look for the pixel's middle again.
module video_clocks (
    input  logic clk_25mhz,     // the board's oscillator: always there
    input  logic clk_pix_25,
    input  logic clk_shift_25,
    input  logic want_28,       // any clock
    output logic clk_pix,
    output logic clk_shift,     // 5x clk_pix
    output logic restart,       // synchronous to clk_25mhz
    output logic is_28,
    output logic locked
);
    logic clk_pix_28, clk_shift_28, feedback;

    /* verilator lint_off PINCONNECTEMPTY */
    (* ICP_CURRENT="12" *) (* LPF_RESISTOR="8" *) (* MFG_ENABLE_FILTEROPAMP="1" *) (* MFG_GMCREF_SEL="2" *)
    EHXPLLL #(
        .PLLRST_ENA("DISABLED"), .INTFB_WAKE("DISABLED"), .STDBY_ENABLE("DISABLED"), .DPHASE_SOURCE("DISABLED"),
        .OUTDIVIDER_MUXA("DIVA"), .OUTDIVIDER_MUXB("DIVB"), .OUTDIVIDER_MUXC("DIVC"), .OUTDIVIDER_MUXD("DIVD"),
        .CLKI_DIV(1), .CLKFB_DIV(1), .FEEDBK_PATH("CLKOS"),
        .CLKOP_ENABLE("ENABLED"), .CLKOP_DIV(3), .CLKOP_CPHASE(2), .CLKOP_FPHASE(0),       // 141.67 MHz
        .CLKOS_ENABLE("ENABLED"), .CLKOS_DIV(17), .CLKOS_CPHASE(2), .CLKOS_FPHASE(0),      // 25 MHz, to lock on
        .CLKOS2_ENABLE("ENABLED"), .CLKOS2_DIV(15), .CLKOS2_CPHASE(2), .CLKOS2_FPHASE(0)   // 28.33 MHz
    ) pll (
        .RST(1'b0), .STDBY(1'b0), .CLKI(clk_25mhz), .CLKFB(feedback), .CLKINTFB(),
        .CLKOP(clk_shift_28), .CLKOS(feedback), .CLKOS2(clk_pix_28), .CLKOS3(),
        .PHASESEL0(1'b0), .PHASESEL1(1'b0), .PHASEDIR(1'b1), .PHASESTEP(1'b1), .PHASELOADREG(1'b1),
        .PLLWAKESYNC(1'b0), .ENCLKOP(1'b0), .ENCLKOS(), .ENCLKOS2(), .ENCLKOS3(),
        .LOCK(locked), .INTLOCK(), .REFCLK()
    );
    /* verilator lint_on PINCONNECTEMPTY */

    // `count` runs from a change of want_28: 0 to 127 the serialiser is stopped, at 64 the clocks are switched.
    // Without a reset: the clocks have to run before anything else does.
    /* verilator lint_off PROCASSINIT */
    logic [1:0] want  = 2'b00;
    logic       next  = 1'b0;
    logic [7:0] count = 8'd0;
    logic [1:0] sel   = 2'b01;
    /* verilator lint_on PROCASSINIT */
    always_ff @(posedge clk_25mhz) begin
        want <= {want[0], want_28};
        if (count[7]) begin
            if (want[1] != next) begin
                next  <= want[1];
                count <= '0;
            end
        end else begin
            count <= count + 8'd1;
            if (count == 8'd64) sel <= {next, !next};
        end
        restart <= !count[7];
    end
    assign is_28 = sel[1];

    DCSC #(.DCSMODE("POS")) pix_switch (
        .CLK0(clk_pix_25), .CLK1(clk_pix_28), .SEL0(sel[0]), .SEL1(sel[1]), .MODESEL(1'b0), .DCSOUT(clk_pix)
    );
    DCSC #(.DCSMODE("POS")) shift_switch (
        .CLK0(clk_shift_25), .CLK1(clk_shift_28), .SEL0(sel[0]), .SEL1(sel[1]), .MODESEL(1'b0), .DCSOUT(clk_shift)
    );
endmodule
