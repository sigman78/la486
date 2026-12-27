// Test of rtl/top/hdmi_out.sv with the monitor model: a picture with both pixel clocks, a tone in each ear, and DVI.
// +is28, +dvi, +ms=N. The sound goes to sound.raw; sim/hdmi.sh looks at it.
`timescale 1ps/1ps
module hdmi_tb;
    logic is_28, hdmi, clk_shift = 0, clk_pix = 0, clk_pcm = 0, rst = 1;
    int   half, ms;
    initial begin
        is_28 = $test$plusargs("is28") != 0;
        hdmi  = $test$plusargs("dvi") == 0;
        if (!$value$plusargs("ms=%d", ms)) ms = 60;
        half = is_28 ? 3530 : 4000;                             // 28.33 MHz * 5 = 141.6 MHz, 25 MHz * 5
        #1000000 rst = 0;
    end
    int phase = 0;
    always begin #(half) clk_shift = 1; phase = (phase + 1) % 5; if (phase == 0) clk_pix = 1; if (phase == 2) clk_pix = 0; #(half) clk_shift = 0; end
    always #13333 clk_pcm = !clk_pcm;

    // 640x480 in 800x525; 720x480 in 900x525
    int  hx = 0, vy = 0;
    wire [31:0] w = is_28 ? 720 : 640, total = is_28 ? 900 : 800, fp = is_28 ? 18 : 16, pulse = is_28 ? 108 : 96;
    logic de = 0, hs = 1, vs = 1;
    logic [7:0] r = 0, g = 0, b = 0;
    longint sent [3] = '{0, 0, 0};
    longint hash = 0;
    always @(posedge clk_pix) begin
        hx <= hx == total - 1 ? 0 : hx + 1;
        if (hx == total - 1) vy <= vy == 524 ? 0 : vy + 1;
        de <= hx < w && vy < 480;
        hs <= !(hx >= w + fp && hx < w + fp + pulse);
        vs <= !(vy >= 490 && vy < 492);
        {r, g, b} <= 24'(hx * 7919 + vy * 104729 + 1);
        if (de) hash = {hash[62:0], hash[63] ^ hash[61] ^ hash[17]} ^ 64'({r, g, b});
        if (vy == 489 && hx == 0) begin sent = '{hash, sent[0], sent[1]}; hash = 0; end
    end
    real t;
    logic [15:0] pcm_l, pcm_r;
    always @(posedge clk_pcm) begin
        t = $realtime / 1.0e12;
        pcm_l <= 16'(int'(20000.0 * $sin(6.283185307 * 1000.0 * t)));
        pcm_r <= 16'(int'(-9000.0 * $sin(6.283185307 * 450.0 * t)));
    end
    logic [3:0][1:0] ddr;
    logic [3:0] tmds;
    hdmi_out dut (.clk_pix, .rst_pix(rst), .clk_shift, .rst_shift(rst), .hdmi, .is_28, .r, .g, .b, .de, .hsync(hs), .vsync(vs), .clk_pcm, .pcm_l, .pcm_r, .ddr);
    logic [3:0][1:0] held;
    always @(posedge clk_shift) begin held = ddr; for (int i = 0; i < 4; i++) tmds[i] <= #1 held[i][0]; end
    always @(negedge clk_shift) for (int i = 0; i < 4; i++) tmds[i] <= #1 held[i][1];
    dvi_monitor monitor (.tmds, .on(!rst));
    int same = 0, differ = 0, first_samples = 0;
    real first_t;
    always @(monitor.ended) if (monitor.frames > 1) begin
        if (monitor.whole_hash == sent[0] || monitor.whole_hash == sent[1]) same++; else differ++;
    end
    initial begin
        monitor.sound_to("sound.raw");
        #(64'd5_000_000_000) first_samples = monitor.samples; first_t = $realtime;
        #(64'd1_000_000_000 * (ms - 5));
        $display("[tb] %s; pictures same %0d, different %0d; bad symbols %0d, sound errors %0d", monitor.format, same, differ, monitor.bad_symbols, monitor.sound_errors);
        $display("[tb] islands %0d, lines after a guard band %0d, bare %0d; packets: clock %0d, sound %0d, sound info %0d, picture info %0d", monitor.islands, monitor.hdmi_lines, monitor.bare_lines,
                 monitor.packets[1], monitor.packets[2], monitor.packets['h84], monitor.packets['h82]);
        $display("[tb] samples a second %0.1f; from N %0d and CTS %0d: %0.1f", (monitor.samples - first_samples) / ($realtime - first_t) * 1.0e12, monitor.n_value, monitor.cts_value,
                 monitor.cts_value == 0 ? 0.0 : 1.0e12 / (half * 10.0) * monitor.n_value / 128.0 / monitor.cts_value);
        $display("[tb] channel status %010x %010x", monitor.status_l[39:0], monitor.status_r[39:0]);
        $fflush(monitor.sound_file);
        $finish;
    end
endmodule
