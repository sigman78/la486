// Simulation: a monitor on the HDMI connector. It knows only the four wires: the bits are cut out of each lane by the
// clock lane, decoded as the DVI specification says (section 3.3), and put into a picture.
//
// Prints a line whenever the picture's format changes. save() writes the last whole picture as a PPM file.
`timescale 1ns/1ps
module dvi_monitor (
    input  logic [3:0] tmds,               // 0 blue, 1 green, 2 red, 3 clock
    input  logic       on
);
    function automatic logic is_control(input logic [9:0] s);
        return s == 10'b1101010100 || s == 10'b0010101011 || s == 10'b0101010100 || s == 10'b1010101011;
    endfunction
    function automatic logic [7:0] decoded(input logic [9:0] s);
        logic [7:0] m;
        m = s[9] ? ~s[7:0] : s[7:0];
        decoded[0] = m[0];
        for (int i = 1; i < 8; i++) decoded[i] = s[8] ? m[i] ^ m[i-1] : ~(m[i] ^ m[i-1]);
    endfunction

    localparam int W = 1024, H = 1024;
    logic [23:0] frame [W*H];              // being received
    logic [23:0] whole [W*H];              // the last one that ended

    real     t_was = 0.0, period = 0.0, t_now;
    logic [9:0] s [3];
    int      x = 0, y = 0, width = 0, total_x = 0, line_len = 0, lines = 0, frames = 0, unsteady = 0;
    int      whole_w = 0, whole_h = 0, bad_symbols = 0, odd_lines = 0;
    logic    de, hs = 0, vs = 0, hs_was = 0, vs_was = 0, vs_idle = 0;
    longint  hash = 0, whole_hash = 0;
    string   format = "", format_was = "";
    event    ended;

    always @(posedge tmds[3]) if (on) begin
        t_now = $realtime;
        // a steady clock, or no picture: a tenth of a nanosecond is what the model's rounding may make
        if (period > 0.0 && (t_now - t_was - period > 0.1 || period - t_now + t_was > 0.1)) unsteady++;
        period = t_now - t_was;
        t_was  = t_now;
        if (period > 20.0 && period < 60.0) begin
            #(period * 0.05);
            for (int i = 0; i < 10; i++) begin
                for (int l = 0; l < 3; l++) s[l][i] = tmds[l];
                if (i != 9) #(period * 0.1);
            end
            pixel();
        end
    end

    task pixel();
        de = !is_control(s[0]);
        if (de != !is_control(s[1]) || de != !is_control(s[2])) bad_symbols++;
        total_x++;
        if (de) begin
            if (x < W && y < H) frame[y*W + x] = {decoded(s[2]), decoded(s[1]), decoded(s[0])};
            hash = {hash[62:0], hash[63] ^ hash[61] ^ hash[17]} ^ 64'({decoded(s[2]), decoded(s[1]), decoded(s[0])});
            x++;
        end else begin
            // 00, 01, 10, 11 (vsync, hsync)
            case (s[0]) 10'b1101010100: {vs, hs} = 2'b00; 10'b0010101011: {vs, hs} = 2'b01; 10'b0101010100: {vs, hs} = 2'b10; default: {vs, hs} = 2'b11; endcase
            if (x != 0) begin
                if (y != 0 && x != width) odd_lines++;
                width = x; x = 0; y++;
                vs_idle = vs;              // the level outside of the pulse
            end
            if (hs != hs_was && hs_was) begin line_len = total_x; total_x = 0; lines++; end
            if (vs != vs_was && vs != vs_idle) end_of_frame();
            hs_was = hs; vs_was = vs;
        end
    endtask

    task end_of_frame();
        if (y > 0) begin
            format = $sformatf("%0dx%0d in %0dx%0d, vsync pulse %s, pixel clock %0.3f MHz", width, y, line_len, lines, vs ? "high" : "low", 1000.0 / period);
            if (format != format_was) $display("[dvi] %0.3f ms: %s", $realtime / 1.0e6, format);
            format_was = format;
            whole = frame; whole_w = width; whole_h = y; whole_hash = hash; frames++;
            -> ended;
        end
        y = 0; lines = 0; hash = 0;
    endtask

    task save(input string name);
        int f;
        f = $fopen(name, "wb");
        $fwrite(f, "P6\n%0d %0d\n255\n", whole_w, whole_h);
        for (int j = 0; j < whole_h; j++) for (int i = 0; i < whole_w; i++) $fwrite(f, "%c%c%c", whole[j*W+i][23:16], whole[j*W+i][15:8], whole[j*W+i][7:0]);
        $fclose(f);
        $display("[dvi] %0.3f ms: %s, picture %0d", $realtime / 1.0e6, name, frames);
    endtask
endmodule
