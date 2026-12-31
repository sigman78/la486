// Simulation of the whole board: rtl/top/ulx3s_pc.sv with the SDRAM chip on its pins, a monitor on the HDMI connector and
// a computer on the serial port. Only the ECP5's PLLs, clock switches and DDR outputs are models (ecp5_cells.sv).
//
//   +ms=N         stop after N ms (default 1500)
//   +see_from=N   the monitor is switched on at N ms (default 0; it costs speed)
//   +keys=FILE    lines "<ms to wait> <byte, hex>": sent over the serial port
//   +usb_keys=FILE  a keyboard on US2 (sim/usb_device.sv). Lines "<ms to wait> <modifiers> <HID key>", hex: pressed for 12 ms
//   +ble_keys=FILE  the same over Bluetooth: an ESP32-C6 in J2 (only its line, docs/bluetooth.md)
//   +ble_pad      it has a gamepad, too (sim/tests/pad.S)
//   +ble_text     the C6 answers commands: LIST with two devices, WATCH with lines until STOP; after three of them it presses Esc (sim/tests/ble.S)
//   +sd_bin=FILE  a card with that content in the SD slot; without it the slot is empty
//   +want=TEXT    the serial port has to say that
//   +reset_at=N   FIRE1 is pressed at N ms, for half a millisecond
//   +port         sim/tests/hostport.S runs: send it three blocks at 3 Mbit/s when it says "go"
//   +chip=HEX     a clock chip with these registers (sim/clock_chip.sv)
//   +nv_in=FILE, +nv_out=FILE   the flash's last 512 KB before and after, for $readmemh
//   +shot=FILE    a program answers dos/shotcore.inc: call it (F7h), ask what FILE says, keep what it answers in answers.bin. The serial
//                 port takes no time then, or a picture would take a quarter of a second
//   +hz70         switch 1 is on: 70 Hz modes as a VGA sends them
//   +every=N      a picture every N ms; one more at the end, and one when the format changes
`timescale 1ns/1ps
module ulx3s_tb #(parameter int SOFT_RST_BITS = 12, parameter int unsigned PC_HZ = 37_500_000) ();
    logic clk_25mhz = 1'b0;
    always #20 clk_25mhz = !clk_25mhz;

    logic [3:0]  sw  = 4'b0000;
    initial if ($test$plusargs("hz70")) sw[0] = 1'b1;
    initial if ($test$plusargs("hdmi")) begin sw[1] = 1'b1; monitor.sound_to("sound.raw"); end
    logic [6:0]  btn = 7'b0000001;                         // PWR's pin has a pull-up
    initial if ($test$plusargs("tone")) btn[4] = 1'b1;       // DOWN: 1 kHz
    logic [7:0]  led;
    logic [3:0]  gpdi_dp;
    logic        ftdi_txd = 1'b1, ftdi_rxd;
    logic        sdram_clk, sdram_cke, sdram_csn, sdram_rasn, sdram_casn, sdram_wen, wifi_gpio0, wifi_en;
    logic [1:0]  sdram_ba, sdram_dqm;
    logic [12:0] sdram_a;
    wire  [15:0] sdram_d;

    logic        sd_clk, usb_fpga_pu_dp, usb_fpga_pu_dn;
    wire         sd_cmd, usb_fpga_bd_dp, usb_fpga_bd_dn;
    wire  [3:0]  sd_d;
    logic [3:0]  audio_l, audio_r;

    logic        flash_csn, flash_mosi, flash_miso, flash_wpn, flash_holdn;
    tri1         gpdi_sda, gpdi_scl;

    ulx3s_pc #(.SOFT_RST_BITS(SOFT_RST_BITS), .PC_HZ(PC_HZ)) board (.*);
    clock_chip clock_chip (.scl(gpdi_scl), .sda(gpdi_sda));
    // a chip in quad mode: bit 6 of its status is always set
    spi_flash_model #(.STATUS(8'h40)) flash (.cs_n(flash_csn), .sck(board.flash_clock.USRMCLKI), .mosi(flash_mosi), .miso(flash_miso));

    // ---- the SDRAM ------------------------------------------------------------------------------
    // The chip answers 5.4 ns after its clock and holds that for 2.7 ns after the next edge. The way out of the FPGA and back
    // in takes about 2 ns each; both are added on the way back here. Between two answers the pins show rubbish.
    localparam real PADS = 4.0, T_OH = 2.7, T_AC = 5.4;
    logic [15:0] chip_dq, pins_dq;
    logic        chip_oe, pins_oe = 1'b0;
    int unsigned errors;
    logic        off = 1'b1;
    initial #100 off = 1'b0;
    sdram_model #(.REF_WINDOW(32), .T_REF_NS(250_000.0)) sdram (
        .clk(sdram_clk), .power_off(off), .cke(sdram_cke), .csn(sdram_csn), .rasn(sdram_rasn), .casn(sdram_casn), .wen(sdram_wen),
        .ba(sdram_ba), .a(sdram_a), .dqm(sdram_dqm), .dq_i(sdram_d), .dq_i_oe(board.pads.oe_pad),
        .dq_o(chip_dq), .dq_o_oe(chip_oe), .errors
    );
    always @(posedge sdram_clk) begin
        #(PADS + T_OH) pins_dq = 16'($urandom);
        #(T_AC - T_OH) pins_dq = chip_dq; pins_oe = chip_oe;
    end
    assign sdram_d = pins_oe ? pins_dq : 16'bz;
    // what a chip holds after power-on: anything
    initial for (int i = 0; i < 1 << 24; i++) sdram.mem[i] = 16'((i * 40503) >> 7) ^ 16'hA5C3;

    // ---- the SD card ----------------------------------------------------------------------------------
    string sd_name;
    logic  card_in = 1'b0;
    initial card_in = $value$plusargs("sd_bin=%s", sd_name) != 0;
    pullup (sd_cmd); pullup (sd_d[0]); pullup (sd_d[1]); pullup (sd_d[2]); pullup (sd_d[3]);
    // a card that gets no clock says nothing: an empty slot
    sd_card_model #(.MEM_BYTES(64 << 20)) card (.sd_clk(sd_clk && card_in), .sd_cmd, .sd_dat(sd_d));

    // ---- the keyboard on US2 ----------------------------------------------------------------------------
    logic  kb_oe, kb_dp, kb_dm, kb_in = 1'b0;
    string kb_name;
    int    kb_file, kb_wait, kb_mods, kb_key;
    wire   host_drives = board.pc.uports.h1.oe;
    assign usb_fpga_bd_dp = host_drives ? 1'bz : kb_oe ? kb_dp : kb_in;
    assign usb_fpga_bd_dn = host_drives ? 1'bz : kb_oe ? kb_dm : 1'b0;
    usb_device keyboard (.dp(usb_fpga_bd_dp), .dm(usb_fpga_bd_dn), .oe(kb_oe), .dp_o(kb_dp), .dm_o(kb_dm), .attached(kb_in),
                         .full(1'b1), .kind(1), .mps(64), .ppm(1500), .turn(35));
    initial if ($value$plusargs("usb_keys=%s", kb_name)) begin
        kb_file = $fopen(kb_name, "r");
        if (kb_file == 0) $fatal(1, "no %s", kb_name);
        #1.0e6 kb_in = 1'b1;
        while ($fscanf(kb_file, "%d %h %h", kb_wait, kb_mods, kb_key) == 3) begin
            #(kb_wait * 1.0e6) keyboard.reports.push_back({40'd0, 8'(kb_key), 8'd0, 8'(kb_mods)});
            #12.0e6            keyboard.reports.push_back(64'd0);
        end
    end
    always @(board.pc.usb_dev_type) $display("[usb] %0.3f ms: device type %0d", $realtime / 1.0e6, board.pc.usb_dev_type);

    // ---- an ESP32-C6 in J2 -------------------------------------------------------------------------------
    logic  gp26 = 1'b1, gn26 = 1'b1, gp25, gn25, ble_there = 1'b0;
    logic  [7:0] ble_mods = 0, ble_key = 0, ble_on = 8'h01;
    int    ble_file, ble_wait, ble_sent = 0;
    string ble_name; byte unsigned ble_in;
    semaphore ble_line = new(1);
    task automatic ble_put(logic [7:0] b); gp26 = 1'b0; #1000; for (int i = 0; i < 8; i++) begin gp26 = b[i]; #1000; end gp26 = 1'b1; #1000; endtask
    task automatic ble_keyboard();
        ble_line.get(); ble_put(8'h81); ble_put(ble_mods); ble_put(ble_key); ble_put(0); ble_put(0); ble_put(0); ble_put(-(8'h81 + ble_mods + ble_key)); ble_line.put();
    endtask
    initial forever begin
        #100.0e6; if (ble_there) begin ble_line.get(); ble_put(8'h80); ble_put(ble_on); ble_put(-(8'h80 + ble_on)); ble_line.put(); ble_keyboard(); end
    end
    initial if ($value$plusargs("ble_keys=%s", ble_name)) begin
        ble_file = $fopen(ble_name, "r");
        if (ble_file == 0) $fatal(1, "no %s", ble_name);
        ble_there = 1'b1;
        while ($fscanf(ble_file, "%d %h %h", ble_wait, ble_mods, ble_key) == 3) begin
            #(ble_wait * 1.0e6) ble_keyboard(); ble_sent++;
            #12.0e6 ble_mods = 0; ble_key = 0; ble_keyboard();
        end
        $display("[tb] Bluetooth: %0d keys sent", ble_sent);
    end

    // its gamepad, once the program has sent a byte: two states, 20 ms each (sim/tests/pad.S)
    task automatic ble_pad(logic [7:0] a, logic [7:0] x, logic [7:0] y); ble_line.get(); ble_put(8'h83); ble_put(a); ble_put(0); ble_put(x); ble_put(y); ble_put(8'h80); ble_put(8'h80); ble_put(-(8'h83 + a + x + y)); ble_line.put(); endtask
    initial if ($test$plusargs("ble_pad")) begin
        ble_there = 1'b1; do begin @(negedge gp25); #1500; for (int i = 0; i < 8; i++) begin ble_in[i] = gp25; #1000; end end while (ble_in != "g");
        $display("[ble] %0.3f ms: a gamepad", $realtime / 1.0e6); ble_on = 8'h05;
        forever begin ble_pad(8'h0A, 8'h40, 8'hC0); #20.0e6; ble_pad(8'h64, 8'h80, 8'h80); #20.0e6; end
    end

    // its answers
    string ble_said = "", ble_got = ""; logic ble_watch = 1'b0;
    task automatic ble_say(string s); foreach (s[i]) begin ble_line.get(); ble_put(s[i]); ble_line.put(); end endtask
    initial if ($test$plusargs("ble_text")) begin
        ble_there = 1'b1;
        forever begin
            @(negedge gp25); #1500; for (int i = 0; i < 8; i++) begin ble_in[i] = gp25; #1000; end
            if (ble_in[7]) continue;                               // the keyboard's lights
            if (ble_in >= 32) begin ble_said = {ble_said, string'(ble_in)}; continue; end
            $display("[ble] %0.3f ms: '%s'", $realtime / 1.0e6, ble_said); ble_got = ble_said; ble_said = "";
            fork case (ble_got)
                "":      ble_say("la486 Bluetooth receiver, version 1\r\n.\r\n");
                "LIST":  ble_say("1  mouse     away\r\n3  keyboard  connected\r\n.\r\n");
                "watch": begin ble_watch = 1'b1; for (int i = 0; ble_watch; i++) begin ble_say("3 keyboard\r\n"); if (i == 2) begin ble_key = 8'h29; ble_keyboard(); #12.0e6 ble_key = 0; ble_keyboard(); end #2.0e6; end ble_say(".\r\n"); end
                "STOP":  ble_watch = 1'b0;
                default: ble_say("!What?\r\n");
            endcase join_none
        end
    end

    // ---- the computer on the serial port ----------------------------------------------------------
    localparam real BIT = 1.0e9 / 115_200.0;
    real bit_now = BIT;
    int  console, heard = 0;
    string said = "", want = "";
    logic  found = 1'b0;
    initial void'($value$plusargs("want=%s", want));
    byte unsigned c;
    initial console = $fopen("console.txt", "wb");
    always @(negedge ftdi_rxd) begin
        #(bit_now * 1.5);
        for (int i = 0; i < 8; i++) begin c[i] = ftdi_rxd; #(bit_now); end
        if (!ftdi_rxd) $display("[serial] %0.3f ms: no stop bit", $realtime / 1.0e6);
        $fwrite(console, "%c", c); $fflush(console); heard++;
        said = {said, string'(c)}; if (said.len() > 400) said = said.substr(200, said.len() - 1);
        if (want != "") for (int i = 0; i + want.len() <= said.len(); i++) if (said.substr(i, i + want.len() - 1) == want) begin
            if (!found) $display("[tb] %0.3f ms: '%s' on the serial port", $realtime / 1.0e6, want); found = 1'b1;
        end
    end

    string name;
    int    keys, wait_ms, key;
    initial if ($value$plusargs("keys=%s", name)) begin
        keys = $fopen(name, "r");
        if (keys == 0) $fatal(1, "no %s", name);
        while ($fscanf(keys, "%d %h", wait_ms, key) == 2) begin
            #(wait_ms * 1.0e6);
            ftdi_txd = 1'b0; #(BIT);
            for (int i = 0; i < 8; i++) begin ftdi_txd = key[i]; #(BIT); end
            ftdi_txd = 1'b1; #(BIT * 2);
        end
    end

    // ---- questions for a screenshot
    string shot_name;
    int    shot_file, answers, asked;
    logic  shot_on = 1'b0;
    initial if ($value$plusargs("shot=%s", shot_name)) begin
        shot_file = $fopen(shot_name, "rb"); answers = $fopen("answers.bin", "wb");
        if (shot_file == 0) $fatal(1, "no %s", shot_name);
        wait (found); #40.0e6 port_send(8'hF7);                       // two pictures later
        wait (board.pc.host.fast); #0.2e6 bit_now = 1.0e9 / 3.0e6; shot_on = 1'b1;
        force board.pc.uart_ready = 1'b1;
        for (asked = $fgetc(shot_file); asked >= 0; asked = $fgetc(shot_file)) port_send(8'(asked));
        wait (!board.pc.host.take); $fclose(answers); $display("[tb] %0.3f ms: the questions are answered", $realtime / 1.0e6);
        #0.1e6 $finish;
    end
    always @(posedge board.clk) begin
        if (shot_on && board.pc.io_write && board.pc.sel_console && !board.pc.io_waitrequest) $fwrite(answers, "%c", board.pc.io_byte);
    end

    // ---- the fast port
    logic port_ok = 1'b1;
    int   fill = 0, most = 0, port_heard;
    real  port_t;
    logic [31:0] port_crc;
    always @(posedge board.clk) begin fill = int'(12'(board.pc.host.wp - board.pc.host.rp)); if (fill > most) most = fill; end
    task port_send(input logic [7:0] b);
        ftdi_txd = 1'b0; #(bit_now); for (int i = 0; i < 8; i++) begin ftdi_txd = b[i]; #(bit_now); end ftdi_txd = 1'b1; #(bit_now);
    endtask
    initial if ($test$plusargs("port")) begin
        port_ok = 1'b0; want = "hostport: go\n"; wait (found); #0.5e6 bit_now = 1.0e9 / 3.0e6; port_ok = 1'b1;
        for (int n = 0; n < 3; n++) begin
            port_crc = '1; port_heard = heard; port_t = $realtime;
            for (int i = 0; i < 8192; i++) begin
                c2 = n == 0 ? 8'(i) : 8'($urandom); port_crc ^= 32'(c2);
                for (int j = 0; j < 8; j++) port_crc = port_crc[0] ? port_crc >> 1 ^ 32'hEDB88320 : port_crc >> 1;
                port_send(c2);
            end
            port_crc = ~port_crc; for (int i = 0; i < 4; i++) port_send(port_crc[8 * i +: 8]);
            $display("[tb] port: block %0d sent in %0.2f ms, the FIFO had up to %0d of 2048 bytes", n, ($realtime - port_t) / 1.0e6, most); port_t = $realtime;
            fork : reply wait (heard > port_heard); #50.0e6; join_any disable reply;
            $display("[tb] port: the answer %s after %0.2f ms", heard > port_heard ? string'(c) : "is missing", ($realtime - port_t) / 1.0e6);
            if (heard == port_heard || c != "k" || most > 1024) port_ok = 1'b0;
        end
        bit_now = BIT; found = 1'b0; said = ""; want = "hostport: PASS";
    end
    byte unsigned c2;

    // ---- the monitor --------------------------------------------------------------------------------
    logic watching = 1'b0;
    dvi_monitor monitor (.tmds(gpdi_dp), .on(watching));

    // What the PC sent, to compare: the same sum over the pixels, a frame at a time
    longint sent = 0, sent_was [4] = '{default: 0};
    logic   vs_was = 0;
    int     n_same = 0, n_differ = 0, differ_after_first = 0, n_switch = 0, last_switch = 0;
    always @(posedge board.clk_pix) begin
        if (board.de) sent = {sent[62:0], sent[63] ^ sent[61] ^ sent[17]} ^ 64'({board.red, board.green, board.blue});
        else if (board.vsync != vs_was) begin
            if (sent != 0) begin for (int i = 3; i > 0; i--) sent_was[i] = sent_was[i-1]; sent_was[0] = sent; end
            sent = 0;
        end
        vs_was = board.vsync;
    end
    always @(posedge board.restart) begin n_switch++; last_switch = monitor.frames; end
    string format_seen = "";
    always @(monitor.ended) begin
        if (monitor.whole_hash != 0) begin
            if (monitor.whole_hash == sent_was[0] || monitor.whole_hash == sent_was[1]) n_same++;
            else begin n_differ++; if (monitor.frames > last_switch + 2) differ_after_first++; end
        end
        if (monitor.format != format_seen) begin format_seen = monitor.format; monitor.save($sformatf("new_%0d.ppm", monitor.frames)); end
    end

    int reset_at;
    initial if ($value$plusargs("reset_at=%d", reset_at)) begin
        #(reset_at * 1.0e6) btn[1] = 1'b1;
        #0.5e6 btn[1] = 1'b0;
    end

    // ---- the sound: the largest sample on HDMI, and the jack's level through a low-pass of about 5 kHz
    // Errors in the first two pictures after a change of the pixel clock are not held against it: the monitor starts anew as well.
    int  excused = 0;
    always @(monitor.ended) if (monitor.frames <= last_switch + 2) excused = monitor.sound_errors;
    real jack = 0.0, jack_low = 99.0, jack_high = -99.0;
    always @(posedge board.clk) begin
        jack += (real'(audio_l) - jack) * 0.0008;
        if (watching && jack < jack_low) jack_low = jack;
        if (watching && jack > jack_high) jack_high = jack;
    end

    // ---- the run --------------------------------------------------------------------------------------
    int ms = 1500, see_from = 0, every = 0;
    logic [7:0] led_was = 0;
    always @(led) if ((led ^ led_was) & 8'b11011010) begin
        $display("[led] %0.3f ms: %b", $realtime / 1.0e6, led); led_was = led;
    end
    always @(posedge board.clk) if (board.pc.io_write && !board.pc.io_waitrequest && board.pc.io_address == 16'h0080)
        $display("[post] %0.3f ms: %02x", $realtime / 1.0e6, board.pc.io_writedata[7:0]);
    initial begin
        void'($value$plusargs("ms=%d", ms)); void'($value$plusargs("see_from=%d", see_from)); void'($value$plusargs("every=%d", every));
        if (every == 0) every = ms;
        for (int t = 1; t <= ms; t++) begin
            if (t > see_from) watching = 1'b1;
            #1.0e6;
            if (t % every == 0 && watching && monitor.frames > 0) monitor.save($sformatf("at_%0d.ppm", t));
        end
        $display("[tb] serial: %0d bytes. Clock switches: %0d", heard, n_switch);
        $display("[tb] SDRAM model: %0d errors", errors);
        $display("[tb] monitor: %0d pictures, %0d as sent, %0d not (%0d of them later than two pictures after a switch), %0d broken symbols, %0d odd lines, %0d unsteady clocks",
                 monitor.frames, n_same, n_differ, differ_after_first, monitor.bad_symbols, monitor.odd_lines, monitor.unsteady);
        $display("[tb] USB: %0d keyboard reports sent, %0d complaints of the keyboard. Wanted text: %s", keyboard.sent, keyboard.errors, want == "" ? "none" : found ? "found" : "MISSING");
        $display("[tb] sound: %0d samples over HDMI, %0d errors and %0d right after a switch, N %0d, CTS %0d; the jack between %0.2f and %0.2f of 15", monitor.samples, monitor.sound_errors - excused, excused, monitor.n_value,
                 monitor.cts_value, jack_low, jack_high);
        if (monitor.sound_file != 0) $fflush(monitor.sound_file);
        if (port_ok && monitor.sound_errors == excused && errors == 0 && keyboard.errors == 0 && (want == "" || found) && n_same > 0 && differ_after_first == 0) $display("[tb] RESULT: PASS"); else $display("[tb] RESULT: FAIL");
        $finish;
    end
endmodule
