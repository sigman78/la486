// The PC speaker on top of the sound card's samples. The speaker is one wire, on or off (timer 2 and port 61h). Games also play speech
// through it, by pulses of varying width at 16 kHz and more, so it goes through a low-pass (two poles at 11 kHz) before anyone takes
// samples from it, and through a high-pass (3 Hz), because the wire may rest at either level.
module speaker_mix #(
    parameter int unsigned LEVEL = 12_288               // from off to on, of 65,536
) (
    input  logic               clk,                     // 37.5 MHz
    input  logic               rst,
    input  logic               speaker,
    input  logic signed [15:0] in_l, in_r,
    output logic signed [15:0] out_l, out_r
);
    // y += (x - y) / 2^K, with K bits behind the point. The low-pass runs at clk / 8, the high-pass's average at clk / 256
    logic [7:0]         count;
    logic signed [21:0] low1, low2;                     // 16.6
    logic signed [28:0] rest;                           // 16.13
    logic signed [15:0] beep;
    wire signed [21:0]  target = speaker ? 22'(LEVEL << 6) : 22'sd0;
    always_ff @(posedge clk) begin
        if (rst) begin
            count <= '0; low1 <= '0; low2 <= '0; rest <= '0; beep <= '0;
        end else begin
            count <= count + 8'd1;
            if (count[2:0] == '1) begin
                low1 <= low1 + ((target - low1) >>> 6);
                low2 <= low2 + ((low1 - low2) >>> 6);
            end
            if (count == '1) rest <= rest + 29'(low2[21:6]) - 29'(rest[28:13]);
            beep <= low2[21:6] - rest[28:13];
        end
    end

    function automatic logic signed [15:0] add(input logic signed [15:0] a, b);
        logic signed [16:0] s;
        s = 17'(a) + 17'(b);
        return s[16] == s[15] ? s[15:0] : s[16] ? 16'sh8000 : 16'sh7FFF;
    endfunction
    always_ff @(posedge clk) begin
        out_l <= add(in_l, beep);
        out_r <= add(in_r, beep);
    end
endmodule
