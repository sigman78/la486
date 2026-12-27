// rtl/top/speaker_mix.sv: tones, speech by pulse width, a level that stays, the limiter.
//   run: verilator --binary --timing -Mdir build/sim/speaker sim/speaker_tb.sv rtl/top/speaker_mix.sv; build/sim/speaker/Vspeaker_tb
`timescale 1ns/1ps
module speaker_tb;
    logic clk = 0, rst = 1, speaker = 0; logic signed [15:0] in_l = 0, in_r = 0, out_l, out_r;
    always #13.333 clk = !clk;
    speaker_mix dut (.*);
    int errors = 0;
    task check(input logic ok, input string what); if (!ok) errors++; $display("%s %s", ok ? "ok   " : "WRONG", what); endtask
    real t = 0; int lo, hi; real s_sin, s_cos, f_look; int n; logic measure = 0;
    always @(posedge clk) begin
        t += 1.0 / 37.5e6;
        if (measure) begin
            if (out_l < lo) lo = out_l; if (out_l > hi) hi = out_l;
            s_sin += out_l * $sin(6.283185307 * f_look * t); s_cos += out_l * $cos(6.283185307 * f_look * t); n++;
        end
    end
    real amp;
    task look(input real f, input real ms); lo = 99999; hi = -99999; s_sin = 0; s_cos = 0; n = 0; f_look = f; measure = 1; #(ms * 1.0e6); measure = 0; amp = 2.0 * $sqrt(s_sin * s_sin + s_cos * s_cos) / n; endtask
    int mode = 0; real f_tone = 1000; real phase = 0, p2 = 0;
    always @(posedge clk) begin
        phase += f_tone / 37.5e6; if (phase >= 1) phase -= 1; p2 += 18000.0 / 37.5e6; if (p2 >= 1) p2 -= 1;
        speaker <= mode == 0 ? 1'b0 : mode == 1 ? phase < 0.5 : mode == 2 ? p2 < 0.5 + 0.4 * $sin(6.283185307 * 500.0 * t) : 1'b1;
    end
    initial begin
        #1000 rst = 0; mode = 1; #250.0e6;
        look(1000, 20); check(amp > 7500 && amp < 8100 && hi < 6500 && lo > -6500 && hi > 5900 && lo < -5900, $sformatf("1 kHz: %0.0f to %0.0f, the tone itself %0.0f (a square wave's: 7823)", real'(lo), real'(hi), amp));
        f_tone = 100; #20.0e6 look(100, 50); check(amp > 7400 && amp < 8100, $sformatf("100 Hz: %0.0f", amp));
        mode = 2; #100.0e6 look(500, 20); check(amp > 4400 && amp < 5200, $sformatf("a 500 Hz tone as 18 kHz pulses: %0.0f (4915)", amp));
        look(36000, 20); check(amp < 500, $sformatf("their 36 kHz part, which 48 kHz samples would fold to 12 kHz: %0.0f", amp));
        mode = 3; #400.0e6 look(1000, 5); check(hi < 60 && lo > -60, $sformatf("left on: %0d to %0d after 0.4 s", lo, hi));
        mode = 1; f_tone = 1000; in_l = 16'sd30000; in_r = -16'sd30000; #300.0e6 look(1000, 5); check(hi == 32767 && lo > 23000 && lo < 24500, $sformatf("with a loud sound card: %0d to %0d, no wrap", lo, hi));
        mode = 0; #400.0e6 look(1000, 2); check(hi < 30060 && lo > 29940 && out_r < -29940, "off: the sound card alone");
        $display("speaker: %s", errors == 0 ? "PASS" : "FAIL"); $finish;
    end
endmodule
