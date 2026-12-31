// The PC on the ULX3S.
//
//   Picture    the HDMI connector
//   Keyboard   a USB keyboard on US2, through an OTG adapter; and the serial port of the USB cable (US1), 115200 baud:
//              every byte is a scan code (set 2)
//              Or over Bluetooth, with an ESP32-C6 in the header J2 (docs/bluetooth.md)
//   Disk       the SD card, 4 bits wide. The ESP32 sits on the same pins, so it is held in reset
//   BIOS       in block RAM. Its settings are kept in the board's flash, in the blocks F90000h and FD0000h; it can reach
//              nothing else there (flash_nv.v)
//   Clock      the board's clock chip with its battery (MCP7940N), on the HDMI connector's I2C wires
//   Sound      Sound Blaster, OPL3 and speaker, mixed: over HDMI and on the headphone jack
//
// Switch 1 off: every mode at 60 Hz, for monitors that refuse a VGA's 70. On: as a VGA sends it, 70 Hz for text and most games.
// Switch 2 on: HDMI with sound. Off: DVI, for a monitor that shows nothing.
// Buttons: FIRE1 resets the PC, FIRE2 held down prints every I/O access on the serial port, UP prints the CPU's registers,
// DOWN held down gives a tone of 1 kHz.
module ulx3s_pc #(
    parameter              ROM_INIT      = "rom.hex",
    parameter              CFG_INIT      = "cfg.hex",
    parameter int unsigned PC_HZ         = 37_500_000, // or 45_000_000 or 50_000_000
    parameter int unsigned SOFT_RST_BITS = 22          // the PC's own reset lasts 2^this clocks: a monitor loses the picture
) (
    input  logic        clk_25mhz,
    input  logic [3:0]  sw,                            // sw[0] is switch 1
    input  logic [6:0]  btn,                           // btn[0] (PWR) is not used
    output logic [7:0]  led,
    output logic [3:0]  gpdi_dp,
    input  logic        ftdi_txd,                      // named by the other side: from the computer
    output logic        ftdi_rxd,
    output logic        sdram_clk,
    output logic        sdram_cke,
    output logic        sdram_csn,
    output logic        sdram_rasn,
    output logic        sdram_casn,
    output logic        sdram_wen,
    output logic [1:0]  sdram_ba,
    output logic [12:0] sdram_a,
    output logic [1:0]  sdram_dqm,
    inout  wire  [15:0] sdram_d,
    output logic        sd_clk,
    inout  wire         sd_cmd,
    inout  wire  [3:0]  sd_d,
    inout  wire         usb_fpga_bd_dp,                // US2
    inout  wire         usb_fpga_bd_dn,
    output logic        usb_fpga_pu_dp,                // through 15 k: a host pulls both lines down
    output logic        usb_fpga_pu_dn,
    output logic [3:0]  audio_l,                       // the headphone jack: 4-bit resistor ladders
    output logic [3:0]  audio_r,
    output logic        wifi_en,
    output logic        wifi_gpio0,
    output logic        flash_csn,                     // (its clock has no pin of its own: USRMCLK)
    output logic        flash_mosi,
    input  logic        flash_miso,
    output logic        flash_wpn,
    output logic        flash_holdn,
    inout  wire         gpdi_sda,
    inout  wire         gpdi_scl,
    input  logic        gp26,                          // J2, both rows alike: from a Bluetooth receiver. High without one
    input  logic        gn26,
    output logic        gp25,                          // to it
    output logic        gn25
);
    assign wifi_en        = 1'b0;                      // the ESP32 in reset: its pins let the SD card's go
    assign wifi_gpio0     = 1'b1;                      // or the ESP32 takes the board over
    assign usb_fpga_pu_dp = 1'b0;
    assign usb_fpga_pu_dn = 1'b0;
    assign flash_wpn      = 1'b1;
    assign flash_holdn    = 1'b1;
    assign gn25           = gp25;

    logic flash_clk, scl_low, sda_low;
    USRMCLK flash_clock (.USRMCLKI(flash_clk), .USRMCLKTS(1'b0));
    assign gpdi_scl = scl_low ? 1'b0 : 1'bz;
    assign gpdi_sda = sda_low ? 1'b0 : 1'bz;

    // ---- clocks --------------------------------------------------------------------------------
    logic clk, clk_mem, clk_sdram, clk_pix, clk_shift, clk_pix_25, clk_shift_25;
    logic mem_locked, pc_locked, pix_locked, restart, is_28;
    logic [1:0] clock_select;

    pll_sys memory_pll (
        .clk_25mhz, .clk_sys(clk_mem), .clk_shift(clk_shift_25), .clk_pix(clk_pix_25), .clk_sdram, .locked(mem_locked)
    );
    // the PC's: 25 MHz / REFERENCE * FEEDBACK * SECOND / OUTPUT, the oscillator (before OUTPUT) at 600 or 675 MHz
    localparam bit          PC_45         = PC_HZ == 45_000_000;
    localparam int unsigned PLL_REFERENCE = PC_45 ? 2 : 1, PLL_FEEDBACK = PC_45 ? 6 : 4, PLL_SECOND = PC_45 ? 9 : 6, PLL_OUTPUT = PC_45 ? 15 : PC_HZ == 50_000_000 ? 12 : 16;
    pll_core #(.REFERENCE(PLL_REFERENCE), .FEEDBACK(PLL_FEEDBACK), .SECOND(PLL_SECOND), .OUTPUT(PLL_OUTPUT)) pc_pll (
        .clk_25mhz, .clk, .locked(pc_locked)
    );
    if (PC_HZ != 25_000_000 / PLL_REFERENCE * PLL_FEEDBACK * PLL_SECOND / PLL_OUTPUT) begin : g_check_clock
        $error("ulx3s_pc: PC_HZ is not what the PLL makes");
    end
    video_clocks pixel_clocks (
        .clk_25mhz, .clk_pix_25, .clk_shift_25, .want_28(clock_select[0]),
        .clk_pix, .clk_shift, .restart, .is_28, .locked(pix_locked)
    );

    // 48 MHz for USB, exactly: 100 MHz / 5 * 24 = 480 MHz, / 10. Its own reset, so that a keyboard stays known when the PC restarts
    logic clk_usb, usb_locked, rst_usb;
    pll_core #(.REFERENCE(5), .FEEDBACK(2), .SECOND(12), .OUTPUT(10)) usb_pll (
        .clk_25mhz(clk_mem), .clk(clk_usb), .locked(usb_locked)
    );
    reset_sync usb_reset (.clk(clk_usb), .arst(!(mem_locked && usb_locked)), .rst(rst_usb));

    // ---- resets --------------------------------------------------------------------------------
    // The memory starts first and is not touched by the PC's resets. The PC's own reset (keyboard controller, port 92h, triple
    // fault) is stretched, as on open486's board: a counter outside of the reset it makes.
    logic no_clock, rst_app, rst_mem, memory_ready, hold, rst, rst_pix, rst_tmds_pix, rst_tmds_shift, sys_reset_req;
    assign no_clock = !(mem_locked && pc_locked && pix_locked);
    reset_sync app_reset (.clk, .arst(no_clock), .rst(rst_app));
    reset_sync mem_reset (.clk(clk_mem), .arst(no_clock), .rst(rst_mem));

    /* verilator lint_off PROCASSINIT */
    logic [SOFT_RST_BITS-1:0] soft_count = '0;
    logic [1:0] fire1 = 2'b00, fire2 = 2'b00, up = 2'b00, down = 2'b00;
    /* verilator lint_on PROCASSINIT */
    always_ff @(posedge clk) begin
        fire1 <= {fire1[0], btn[1]};
        fire2 <= {fire2[0], btn[2]};
        up    <= {up[0], btn[3]};
        down  <= {down[0], btn[4]};
        if (sys_reset_req)            soft_count <= '1;
        else if (soft_count != '0)    soft_count <= soft_count - 1'b1;
        hold <= rst_app || !memory_ready || fire1[1] || sys_reset_req || soft_count != '0;
    end
    reset_sync pc_reset  (.clk, .arst(hold), .rst);
    reset_sync pix_reset (.clk(clk_pix), .arst(hold), .rst(rst_pix));
    reset_sync tmds_pix_reset   (.clk(clk_pix),   .arst(no_clock || restart), .rst(rst_tmds_pix));
    reset_sync tmds_shift_reset (.clk(clk_shift), .arst(no_clock || restart), .rst(rst_tmds_shift));

    // ---- the PC --------------------------------------------------------------------------------
    logic         app_en, app_rdy, app_wdf_wren, app_wdf_rdy, app_rd_data_valid;
    logic [27:0]  app_addr;
    logic [2:0]   app_cmd;
    logic [127:0] app_wdf_data, app_rd_data;
    logic [15:0]  app_wdf_mask;
    logic         hsync, vsync, de, activity, text_mode, done;
    logic [7:0]   red, green, blue, exit_code;

    /* verilator lint_off PINCONNECTEMPTY */
    logic [15:0] card_l, card_r, pcm_l, pcm_r;          // the sound card alone, and with the speaker
    logic        speaker;
    pc_soc #(
        .ROM_INIT(ROM_INIT), .CFG_INIT(CFG_INIT), .BOOT_FLASH(0), .CLKS_PER_BIT((PC_HZ + 57_600) / 115_200),
        .CLK_HZ(PC_HZ), .HB_CYCLES(PC_HZ), .USB_CLK_MS(48_000), .RAM_MB(30), .VRAM_KB(1792), .L2_IDX_BITS(12)
    ) pc (
        .clk, .rst_n(!rst), .clk_cpu(clk), .clk_fpu(clk), .clk_vga(clk_pix), .rst_vga_n(!rst_pix),
        .uart_tx(ftdi_rxd), .uart_rx(ftdi_txd),
        .done, .exit_code, .cpu_activity(activity), .sys_reset_req, .rst_cause(32'd0), .wc_disable(1'b0),
        .io_trace(fire2[1]), .snap_trigger(up[1]),
        .spi_cs_n(flash_csn), .spi_sck(flash_clk), .spi_mosi(flash_mosi), .spi_miso(flash_miso),
        .i2c_scl_low(scl_low), .i2c_sda_low(sda_low), .i2c_scl(gpdi_scl), .i2c_sda(gpdi_sda),
        .vga_hs(hsync), .vga_vs(vsync), .vga_blank_n(de), .vga_r(red), .vga_g(green), .vga_b(blue),
        .vga_clock_select(clock_select), .vga_60hz(!sw[0]),
        .clk_svga(clk_pix), .rst_svga_n(!rst_pix), .svga_clock_select(),          // (SVGA_640: 640x480 only, 25 MHz)
        .usb_clk(clk_usb), .usb_rst_n(!rst_usb), .usb_dp(usb_fpga_bd_dp), .usb_dm(usb_fpga_bd_dn), .usb_dev_type(), .usb2_dp(), .usb2_dm(), .usb2_dev_type(),
        .ble_rx(gp26 & gn26), .ble_tx(gp25),
        .eth_tx_clk(clk), .eth_tx_en(), .eth_txd(), .eth_rx_clk(clk), .eth_rx_dv(1'b0), .eth_rx_er(1'b0), .eth_rxd(4'd0),
        .audio_l(), .audio_r(), .audio_pcm_l(card_l), .audio_pcm_r(card_r), .pc_speaker(speaker), .sb_test_tone(down[1]), .sb_led_active(), .sb_led_signal(),
        .disk_rd(), .disk_wr(), .text_mode, .sd_clk, .sd_cmd, .sd_dat(sd_d),
        .ui_clk(clk), .ui_rst(rst_app),
        .app_addr, .app_cmd, .app_en, .app_rdy, .app_wdf_data, .app_wdf_mask, .app_wdf_wren, .app_wdf_end(), .app_wdf_rdy,
        .app_rd_data, .app_rd_data_valid
    );
    /* verilator lint_on PINCONNECTEMPTY */

    // ---- memory --------------------------------------------------------------------------------
    logic        csn, rasn, casn, wen, dq_oe;
    logic [1:0]  ba, dqm;
    logic [12:0] a;
    logic [15:0] dq_out, dq_in;
    line_port #(.CLK_HZ(100_000_000), .READ_DELAY(6), .RAM_MB(30)) memory (
        .clk, .rst(rst_app), .ready(memory_ready),
        .app_addr, .app_cmd, .app_en, .app_rdy, .app_wdf_data, .app_wdf_mask, .app_wdf_wren, .app_wdf_rdy,
        .app_rd_data, .app_rd_data_valid,
        .clk_mem, .rst_mem, .sdram_csn(csn), .sdram_rasn(rasn), .sdram_casn(casn), .sdram_wen(wen), .sdram_ba(ba),
        .sdram_a(a), .sdram_dqm(dqm), .sdram_dq_out(dq_out), .sdram_dq_oe(dq_oe), .sdram_dq_in(dq_in)
    );
    sdram_pads pads (.clk(clk_mem), .*);

    // ---- picture -------------------------------------------------------------------------------
    logic [3:0][1:0] ddr;
    hdmi_out encoder (
        .clk_pix, .rst_pix(rst_tmds_pix), .clk_shift, .rst_shift(rst_tmds_shift), .hdmi(sw[1]), .is_28,
        .r(red), .g(green), .b(blue), .de, .hsync, .vsync, .clk_pcm(clk), .pcm_l, .pcm_r, .ddr
    );
    gpdi_out video (.clk_shift, .ddr, .gpdi_dp);

    // ---- sound -----------------------------------------------------------------------------------
    speaker_mix with_speaker (.clk, .rst(rst_app), .speaker, .in_l(card_l), .in_r(card_r), .out_l(pcm_l), .out_r(pcm_r));
    audio_jack jack (.clk, .rst(rst_app), .pcm_l, .pcm_r, .audio_l, .audio_r);

    // ---- lights: from D0 up ----------------------------------------------------------------------
    // heartbeat of the PC's clock, memory ready, the CPU is at work, text mode, 28 MHz pixels, a byte from the computer,
    // reset held, clocks missing
    logic [24:0] beat;
    logic [20:0] busy, heard;
    logic        activity_was;
    logic [1:0]  rx;
    always_ff @(posedge clk) begin
        beat         <= beat + 1'b1;
        activity_was <= activity;
        busy         <= activity != activity_was ? '1 : busy != '0 ? busy - 1'b1 : busy;
        rx           <= {rx[0], ftdi_txd};
        heard        <= !rx[1] ? '1 : heard != '0 ? heard - 1'b1 : heard;
    end
    assign led = {no_clock, hold, heard != '0, is_28, text_mode, busy != '0, memory_ready, beat[24]};
    wire unused = &{1'b0, sw[3:2], btn[0], btn[6:5], done, exit_code, clock_select[1]};
endmodule
