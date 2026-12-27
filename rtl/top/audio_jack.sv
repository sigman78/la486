// The headphone jack of the ULX3S: 4 bits a channel into a resistor ladder. The 16-bit samples become 4 bits that change
// at a quarter of the clock, with the rounding error carried on to the next step (first-order noise shaping), so the ear's
// range keeps the full resolution. The range is scaled by 15/16, so that the carry has room at the top.
module audio_jack (
    input  logic        clk,
    input  logic        rst,
    input  logic [15:0] pcm_l,      // signed
    input  logic [15:0] pcm_r,
    output logic [3:0]  audio_l,
    output logic [3:0]  audio_r
);
    function automatic logic [15:0] scaled(input logic [15:0] pcm);
        logic [15:0] level;
        level = {!pcm[15], pcm[14:0]};
        return level - {4'd0, level[15:4]};
    endfunction
    logic [1:0]  phase;
    logic [15:0] left, right;
    logic [11:0] rest_l, rest_r;
    always_ff @(posedge clk) begin
        phase <= phase + 1'b1;
        if (phase == 0) begin
            left  <= scaled(pcm_l);
            right <= scaled(pcm_r);
            {audio_l, rest_l} <= left  + {4'd0, rest_l};
            {audio_r, rest_r} <= right + {4'd0, rest_r};
        end
        if (rst) begin
            phase <= '0; left <= '0; right <= '0; rest_l <= '0; rest_r <= '0; audio_l <= '0; audio_r <= '0;
        end
    end
endmodule
