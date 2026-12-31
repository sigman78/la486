// The Bluetooth receiver's line (patches/, ble_port.v) as far as the bytes for the keyboard controller and the mouse: a model of the
// ESP32-C6 (firmware/ble) sends, usb_ports, usb_keyboard and usb_mouse take it. usage: +part=1 keys, 2 coming and going, mouse, lights, 3 beside USB, 4 text for a program (ble_text.v); +ppm=N the C6's clock is off by N
`timescale 1ns/1ps
module ble_tb;
    logic usbclk = 0, clk = 0, usbrst_n = 0, rst_n = 0;
    always #(1000.0 / 96.0) usbclk = !usbclk;
    always #(1000.0 / 75.0) clk = !clk;
    int ppm = 0, errors = 0;
    real BIT = 1000.0;
    task automatic check(logic ok, string what); if (!ok) begin errors++; $display("FAIL at %0.3f ms: %s", $realtime / 1.0e6, what); end endtask

    // ---- a USB keyboard or mouse on the other port
    logic attached = 0, d_oe, d_dp, d_dm; wire dp, dm, dp2, dm2; int kind = 0;
    wire h_oe = ports.h1.oe;
    assign dp = h_oe ? 1'bz : d_oe ? d_dp : attached;
    assign dm = h_oe ? 1'bz : d_oe ? d_dm : 1'b0;
    usb_device device (.dp, .dm, .oe(d_oe), .dp_o(d_dp), .dm_o(d_dm), .attached, .full(1'b1), .kind, .mps(8), .ppm(0), .turn(25));

    logic rx = 1, tx, k_rep, k_on, m_rep, m_on, kv, mv, enabled = 1;
    logic [2:0] leds = 0;                                       // { caps, num, scroll }
    logic [1:0] typ1, typ2;
    logic there, text_tgl, cmd_tgl, cmd_ack; logic [6:0] text, cmd;
    logic [7:0] k_mod, k_1, k_2, k_3, k_4, m_btn, m_dx, m_dy, kd, md;
    usb_ports #(.CLK_MS(48_000)) ports (
        .usbclk, .usbrst_n, .usb1_dp(dp), .usb1_dm(dm), .usb2_dp(dp2), .usb2_dm(dm2), .ble_rx(rx), .ble_tx(tx), .ble_there(there), .ble_text(text), .ble_text_tgl(text_tgl), .ble_cmd(cmd), .ble_cmd_tgl(cmd_tgl), .ble_cmd_ack(cmd_ack), .leds, .typ1, .typ2, .conerr1(), .conerr2(),
        .k_rep, .k_on, .k_mod, .k_1, .k_2, .k_3, .k_4, .m_rep, .m_on, .m_btn, .m_dx, .m_dy, .pad(), .dbg_wd(), .dbg_diag(), .dbg_conn(), .dbg_line());
    usb_keyboard #(.CLK_HZ(37_500_000), .REPEAT_DELAY_MS(450)) keyboard (.clk, .rst_n, .usbclk, .usbrst_n, .u_rep(k_rep), .u_on(k_on), .u_mod(k_mod), .u_k1(k_1), .u_k2(k_2), .u_k3(k_3), .u_k4(k_4),
        .out_valid(kv), .out_data(kd), .out_ready(1'b1), .pad(12'd0), .pad_kbmode());
    usb_mouse mouse (.clk, .rst_n, .usbclk, .usbrst_n, .u_rep(m_rep), .u_on(m_on), .u_btn(m_btn), .u_dx(m_dx), .u_dy(m_dy), .enabled, .abort(1'b0), .out_valid(mv), .out_data(md), .out_ready(1'b1));

    // ---- the program's two ports
    logic [15:0] io_address = 0; logic [3:0] io_be = 0; logic io_read = 0, io_write = 0, io_sel, io_valid; logic [31:0] io_wd = 0, io_rd;
    ble_text ports2 (.clk, .rst_n, .io_address, .io_byteenable(io_be), .io_read, .io_write, .io_writedata(io_wd), .sel(io_sel), .io_readdatavalid(io_valid), .io_readdata(io_rd),
        .there, .text, .text_tgl, .cmd, .cmd_tgl, .cmd_ack);
    task automatic in(logic [3:0] be, output logic [15:0] v); @(posedge clk); #1 io_address = 16'h020C; io_be = be; io_read = 1; @(posedge clk); #1 io_read = 0; check(io_valid, "a read without an answer"); v = io_rd[15:0]; endtask
    task automatic out(logic [3:0] be, logic [15:0] v); @(posedge clk); #1 io_address = 16'h020C; io_be = be; io_wd = 32'(v); io_write = 1; @(posedge clk); #1 io_write = 0; endtask
    task automatic state_is(logic [7:0] want, string what); logic [15:0] v; in(4'b0010, v); check(v[15:8] == want, $sformatf("%s: 20Dh is %02x, not %02x", what, v[15:8], want)); endtask
    task automatic all(output string s); logic [15:0] v; s = ""; in(4'b0011, v); while (v[8]) begin s = {s, string'(v[7:0])}; in(4'b0011, v); end endtask
    task automatic program_hears(string want, string what); string s; all(s); check(s == want, $sformatf("%s: '%s', not '%s'", what, s, want)); endtask
    task automatic program_says(string s); logic [15:0] v; foreach (s[i]) begin do in(4'b0010, v); while (v[11]); out(4'b0001, 16'(s[i])); end endtask

    string keys = "", moves = "";
    always @(posedge clk) begin if (kv) keys = {keys, $sformatf("%02x ", kd)}; if (mv) moves = {moves, $sformatf("%02x ", md)}; end
    task automatic said(string want, string what); check(keys == want, $sformatf("%s: '%s', not '%s'", what, keys, want)); keys = ""; endtask
    task automatic moved(string want, string what); check(moves == want, $sformatf("%s: '%s', not '%s'", what, moves, want)); moves = ""; endtask

    // ---- the C6
    semaphore line = new(1);
    logic [7:0] state [5] = '{default: 0};                      // what the keyboard holds, repeated with every sign of life
    logic alive = 0; logic [7:0] on = 0;
    task automatic put(logic [7:0] b); rx = 0; #(BIT); for (int i = 0; i < 8; i++) begin rx = b[i]; #(BIT); end rx = 1; #(BIT); endtask
    task automatic report(logic [7:0] k, logic [7:0] d [], int spoil = 0, int cut = 0);
        logic [7:0] s = k; line.get(); put(k);
        for (int i = 0; i < d.size() - cut; i++) begin put(d[i]); s += d[i]; end
        if (cut == 0) put(-s + 8'(spoil)); line.put();
    endtask
    task automatic press(logic [7:0] m, logic [7:0] a, logic [7:0] b = 0, logic [7:0] c = 0, logic [7:0] d = 0);
        state = '{m, a, b, c, d}; report(8'h81, '{m, a, b, c, d});
    endtask
    task automatic beat(); report(8'h80, '{on}); if (on[0]) report(8'h81, '{state[0], state[1], state[2], state[3], state[4]}); if (on[2]) report(8'h83, '{0, 0, 8'h80, 8'h80, 8'h80, 8'h80}); endtask
    initial forever begin #(100.0e6); if (alive) beat(); end
    task automatic say(string s); foreach (s[i]) begin line.get(); put(s[i]); line.put(); end endtask           // a report may come between two bytes
    logic [7:0] light = 0, b_in; int lights = 0; string heard = "";
    initial forever begin @(negedge tx); #(1500.0); for (int i = 0; i < 8; i++) begin b_in[i] = tx; #1000.0; end check(tx, "a stop bit"); if (b_in[7]) begin light = b_in; lights++; end else heard = {heard, string'(b_in)}; end

    int part = 1;
    initial begin
        void'($value$plusargs("part=%d", part)); void'($value$plusargs("ppm=%d", ppm)); BIT = 1000.0 * (1.0 + ppm / 1.0e6);
        #1000 usbrst_n = 1; rst_n = 1; #100_000;
        check(!k_on && !m_on && typ2 == 0, "something is there before the C6"); press(0, 8'h04); press(0, 0); #100_000 said("", "a report without a sign of life");
        on = 8'h01; alive = 1; beat(); #50_000 check(k_on && !m_on && typ2 == 1, "the keyboard"); said("", "no key yet");
        if (part == 1) begin
        // every single key, press and release without a pause between them
        press(0, 8'h15); press(0, 0); #60_000 said("2d f0 2d ", "r");
        press(8'h02, 8'h04); press(8'h02, 0); press(0, 0); #60_000 said("12 1c f0 1c f0 12 ", "shift + a");
        press(0, 8'h11, 8'h07); press(0, 8'h11, 8'h07, 8'h16); press(0, 8'h11, 8'h07, 8'h16, 8'h05); #60_000 said("31 23 1b 32 ", "four keys");
        press(0, 8'h07, 8'h05); press(0, 0); #60_000 said("f0 31 f0 1b f0 23 f0 32 ", "let go of them");
        press(0, 8'h52); press(0, 0); #60_000 said("e0 75 e0 f0 75 ", "an arrow");
        // what must not get through: a wrong sum, an unfinished report, text, a line held low
        report(8'h81, '{0, 8'h04, 0, 0, 0}, 1); #60_000 said("", "a wrong sum");
        report(8'h81, '{0, 8'h04, 0, 0, 0}, 0, 2); #1.2e6 press(0, 8'h05); press(0, 0); #60_000 said("32 f0 32 ", "after an unfinished report");
        line.get(); foreach (state[i]) put("A" + 8'(i)); put(8'h0D); put(8'h0A); put(8'hFF); put(8'h90); line.put(); press(0, 8'h06); press(0, 0); #60_000 said("21 f0 21 ", "after text");
        line.get(); rx = 0; #0.3e6 rx = 1; #0.1e6 line.put(); press(0, 8'h07); press(0, 0); #60_000 said("23 f0 23 ", "after a break");
        // a lost report is made good by the next sign of life
        state = '{0, 8'h08, 0, 0, 0}; #110.0e6 said("24 ", "a lost press"); state = '{default: 0}; #110.0e6 said("f0 24 ", "a lost release");
        // a held key repeats, also across the signs of life
        press(0, 8'h2C); #520.0e6 said("29 29 29 29 ", "a held key"); press(0, 0); #60_000 said("f0 29 ", "its release");
        end else if (part == 2) begin
        // the keyboard goes; the C6 stays
        press(8'h01, 8'h04); #60_000 said("14 1c ", "ctrl + a"); on = 0; state = '{default: 0}; #110.0e6 said("f0 14 f0 1c ", "the keyboard has gone"); check(!k_on, "still a keyboard");
        // the key that wakes it is there before the sign of life
        press(0, 8'h1D); press(0, 0); on = 8'h01; #60_000 said("1a f0 1a ", "the first key"); #110.0e6 said("", "nothing twice");
        // the C6 loses its power with a key down
        press(0, 8'h16); alive = 0; #0.3e9 check(k_on, "given up too early"); #0.1e9 check(!k_on && typ2 == 0, "not given up"); said("1b f0 1b ", "the C6 has gone");
        state = '{default: 0}; alive = 1;
        // keyboard and mouse together
        on = 8'h07; #110.0e6 check(k_on && m_on, "keyboard and mouse"); moved("", "no movement yet");
        report(8'h82, '{0, 8'd5, 8'hFD}); #60_000 moved("08 05 03 ", "a movement");
        report(8'h82, '{1, 0, 0}); press(0, 8'h04); report(8'h82, '{0, 0, 0}); press(0, 0); #60_000 moved("09 00 00 08 00 00 ", "a click"); said("1c f0 1c ", "a key between them");
        report(8'h82, '{2, 0, 0}); #60_000 on = 8'h01; #110.0e6 moved("0a 00 00 08 00 00 ", "the mouse has gone, button down"); on = 8'h03;
        // the lights
        leds = 3'b100; #100_000 check(light == 8'h82, $sformatf("caps lock: %02x", light)); leds = 3'b011; #100_000 check(light == 8'h85, $sformatf("num and scroll: %02x", light));
        lights = 0; #300.0e6 check(lights == 3, $sformatf("the lights came %0d times in 0.3 s", lights));
        end else if (part == 4) begin
        logic [15:0] v; string s, long_one; int n;
        #50_000 state_is(8'h62, "nothing yet"); io_address = 16'h0208; #100 check(!io_sel, "another port"); 
        // an answer, with keys, movements and signs of life between its bytes
        on = 8'h03; beat();
        fork say("1  mouse  Example\r\n.\r\n"); begin #35_000 press(0, 8'h15); report(8'h82, '{0, 8'd5, 8'hFD}); press(0, 0); beat(); end join
        #60_000 state_is(8'h63, "an answer is there"); program_hears("1  mouse  Example\r\n.\r\n", "an answer between reports"); said("2d f0 2d ", "a key inside of an answer"); moved("08 05 03 ", "a movement inside of it");
        state_is(8'h62, "all read"); in(4'b0011, v); check(!v[8], "a read of nothing"); say("x"); #5_000 program_hears("x", "after a read of nothing");
        // one byte at a time, also through 20Ch alone
        say("ab"); #5_000 in(4'b0001, v); check(v[7:0] == "a", "20Ch alone"); in(4'b0010, v); check(v[8], "20Dh takes nothing"); program_hears("b", "the rest");
        // a wrong report and an unknown first byte are no text; a 00h is
        report(8'h81, '{0, 8'h04, 0, 0, 0}, 1); line.get(); put(8'hFF); put(8'h90); put(8'h00); line.put(); #5_000 in(4'b0011, v); check(v[8] && v[7:0] == 0, "00h"); program_hears("", "only that");
        // a command, while the lights change: every byte arrives once, bit 7 never
        heard = ""; lights = 0; fork program_says("PAIR KEYBOARD\r"); repeat (8) begin #13_000 leds = leds + 3'd3; end join
        #50_000 check(heard == "PAIR KEYBOARD\r", $sformatf("a command: '%s'", heard)); check(lights >= 8 && light == { 5'b10000, leds[0], leds[2], leds[1] }, $sformatf("the lights beside it: %0d, %02x", lights, light));
        heard = ""; out(4'b0001, 16'h00C1); #50_000 check(heard == "A", "a byte with bit 7"); state_is(8'h62, "sent");
        // the second byte comes too early and is lost; the third waits until the first is out
        heard = ""; out(4'b0001, "1"); out(4'b0001, "2"); #1_000 out(4'b0001, "3"); #1_000 state_is(8'h6A, "still sending"); #50_000 state_is(8'h62, "sent"); check(heard == "13", $sformatf("bytes in a row: '%s'", heard));
        // more than fits: the first 2048 stay, and it is known
        for (int i = 0; i < 2100; i++) long_one = {long_one, string'(8'(32 + i % 95))};
        say(long_one.substr(0, 2047)); #5_000 state_is(8'h63, "just full"); say(long_one.substr(2048, 2099)); #5_000 state_is(8'h67, "too much"); program_hears(long_one.substr(0, 2047), "what fitted");
        state_is(8'h66, "the overflow stays"); say("old"); #5_000 out(4'b0010, 0); state_is(8'h62, "emptied"); say("new"); #5_000 program_hears("new", "after that");
        // the PC restarts: an odd and an even number of bytes before; nothing is sent and nothing old is left
        for (int i = 0; i < 2; i++) begin
            say("z"); program_says("y"); #50_000 heard = ""; @(posedge clk) rst_n = 0; #10_000 @(posedge clk) rst_n = 1; #50_000 check(heard == "", "a restart sent a byte"); program_hears("", "after a restart");
            say("ok"); program_says("up"); #50_000 program_hears("ok", "an answer after a restart"); check(heard == "up", "a command after a restart");
        end
        // the C6 goes and comes back
        alive = 0; #0.36e9 state_is(8'h60, "the C6 has gone"); alive = 1; beat(); #5_000 state_is(8'h62, "it is back");
        end else begin
        // USB goes first, and gives back
        on = 8'h03; #110.0e6 check(m_on, "the mouse");
        press(0, 8'h04); #60_000 said("1c ", "a, held"); kind = 1; attached = 1; for (int i = 0; i < 1500 && typ1 != 1; i++) #1.0e6; check(typ1 == 1, "no USB keyboard");
        #1.0e6 check(k_on, "no keyboard"); keys = ""; press(0, 0); press(0, 8'h05); press(0, 0); #110.0e6 said("", "Bluetooth beside a USB keyboard");
        device.reports.push_back(64'h0000_0000_0004_0000); #40.0e6 device.reports.push_back(64'd0); #40.0e6 said("1c f0 1c ", "the USB keyboard"); check(m_on, "the mouse stays");
        report(8'h82, '{0, 8'd1, 8'd0}); #60_000 moved("08 01 00 ", "its movement");
        attached = 0; #10.0e6 check(k_on && typ1 == 0, "back to Bluetooth"); press(0, 8'h06); press(0, 0); #60_000 said("21 f0 21 ", "Bluetooth again");
        end
        $display("RESULT: %s", errors == 0 ? "PASS" : "FAIL"); $finish;
    end
endmodule
