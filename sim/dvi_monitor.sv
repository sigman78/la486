// Simulation: a monitor on the HDMI connector. It knows only the four wires: the bits are cut out of each lane by the
// clock lane, decoded as the DVI specification says (section 3.3), and put into a picture.
//
// HDMI: guard bands and data islands are recognised by the preamble before them, as chapter 5.2 of the HDMI specification says, and
// unpacked. Every packet's check bits, every sample's parity and the blocks of 192 are checked; `sound_errors` counts what is wrong.
// The samples go to the file named by sound_to(), 16 bits, left and right.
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

    // ---- HDMI
    localparam logic [9:0] TERC4 [16] = '{10'b1010011100, 10'b1001100011, 10'b1011100100, 10'b1011100010, 10'b0101110001, 10'b0100011110,
        10'b0110001110, 10'b0100111100, 10'b1011001100, 10'b0100111001, 10'b0110011100, 10'b1011000110, 10'b1010001110, 10'b1001110001,
        10'b0101100011, 10'b1011000011};
    int     pre_video = 0, pre_data = 0, guard = 0, at = 0, sound_file = 0, block = -1;
    int     packets [256], samples = 0, sound_errors = 0, islands = 0, hdmi_lines = 0, bare_lines = 0, n_value = 0, cts_value = 0;
    int     controls = 99;                 // before the first line anything goes
    logic   in_island = 0, in_video = 0;
    logic [31:0] ph;
    logic [63:0] ps [4];
    logic [3:0]  t0, t1, t2;
    logic [191:0] status_l, status_r, status_seen;

    function automatic int terc4_of(input logic [9:0] w);
        for (int i = 0; i < 16; i++) if (TERC4[i] == w) return i;
        return -1;
    endfunction
    // the remainder of the bits, first one first, divided by x^8 + x^7 + x^6 + 1: 0 if they are right
    function automatic logic [7:0] remainder(input logic [63:0] d, input int n);
        logic [7:0] m;
        m = 0;
        for (int i = 0; i < n; i++) m = {m[6:0], 1'b0} ^ (m[7] ^ d[i] ? 8'b11000001 : 8'd0);
        return m;
    endfunction
    function automatic void wrong(input string what);
        sound_errors++;
        if (sound_errors < 12) $display("[hdmi] %0.3f ms: %s", $realtime / 1.0e6, what);
    endfunction
    task sound_to(input string name);
        sound_file = $fopen(name, "wb");
    endtask

    function automatic void packet();
        logic [23:0] l, r;
        logic [7:0]  sum;
        if (remainder(64'(ph), 32) != 0) wrong($sformatf("a header's check bits, %08x", ph));
        for (int i = 0; i < 4; i++) if (remainder(ps[i], 64) != 0) wrong($sformatf("part %0d's check bits in a packet of type %02x", i, ph[7:0]));
        packets[ph[7:0]]++;
        case (ph[7:0])
            8'h01: begin
                for (int i = 1; i < 4; i++) if (ps[i] != ps[0]) wrong("four different clock numbers");
                n_value   = {ps[0][35:32], ps[0][47:40], ps[0][55:48]};
                cts_value = {ps[0][11:8], ps[0][23:16], ps[0][31:24]};
            end
            8'h02: for (int i = 0; i < 4; i++) if (ph[8+i]) begin
                l = ps[i][23:0]; r = ps[i][47:24];
                if (^{l, ps[i][51:48]}) wrong("the parity of a left sample");
                if (^{r, ps[i][55:52]}) wrong("the parity of a right sample");
                if (ph[20+i]) begin
                    if (block >= 0 && block != 192) wrong($sformatf("a block of %0d samples", block));
                    if (block == 192) status_seen = '1;
                    block = 0;
                end
                if (block >= 0 && block < 192) begin status_l[block] = ps[i][50]; status_r[block] = ps[i][54]; end
                if (block >= 0) block++;
                samples++;
                if (sound_file != 0) $fwrite(sound_file, "%c%c%c%c", l[15:8], l[23:16], r[15:8], r[23:16]);
            end
            8'h82, 8'h84: begin
                sum = ph[7:0] + ph[15:8] + ph[23:16];
                for (int i = 0; i < 4; i++) for (int j = 0; j < 7; j++) sum += ps[i][8*j +: 8];
                if (sum != 0) wrong($sformatf("the sum of an info frame %02x", ph[7:0]));
            end
            default: wrong($sformatf("a packet of type %02x", ph[7:0]));
        endcase
    endfunction
    function automatic void guard_symbol();
        guard--;
        if (in_video && !(s[0] == 10'b1011001100 && s[1] == 10'b0100110011 && s[2] == 10'b1011001100)) wrong("the guard band before a line");
        if (!in_video && !(s[1] == 10'b0100110011 && s[2] == 10'b0100110011 && terc4_of(s[0]) >= 12)) wrong("the guard band of an island");
        if (!in_video) {vs, hs} = 2'(terc4_of(s[0]));
    endfunction

    // the symbols that are neither pixels nor control symbols: 1
    function automatic logic special();
        logic control;
        control = is_control(s[0]) && is_control(s[1]) && is_control(s[2]);
        if (guard > 0) begin guard_symbol(); return 1; end      // the second symbol of a guard band
        if (in_island) begin
            if (s[1] == 10'b0100110011 && s[2] == 10'b0100110011 && at == 0) begin in_island = 0; guard = 2; guard_symbol(); return 1; end
            if (terc4_of(s[0]) < 0 || terc4_of(s[1]) < 0 || terc4_of(s[2]) < 0) begin wrong("a symbol of an island"); in_island = 0; return 1; end
            t0 = 4'(terc4_of(s[0])); t1 = 4'(terc4_of(s[1])); t2 = 4'(terc4_of(s[2]));
            {vs, hs} = t0[1:0];
            if (t0[3] != (at != 0)) wrong("the mark of an island's first symbol");
            ph[at] = t0[2];
            for (int i = 0; i < 4; i++) begin ps[i][2*at] = t1[i]; ps[i][2*at+1] = t2[i]; end
            at++;
            if (at == 32) begin at = 0; packet(); end
            return 1;
        end
        if (control) begin
            in_video = 0;
            controls++;
            pre_video = s[1] == 10'b0010101011 && s[2] == 10'b1101010100 ? pre_video + 1 : 0;
            pre_data  = s[1] == 10'b0010101011 && s[2] == 10'b0010101011 ? pre_data + 1 : 0;
            return 0;
        end
        if (in_video) return 0;
        // the first symbol after the control symbols
        if ((pre_video != 0 || pre_data != 0) && controls < 12) wrong($sformatf("only %0d control symbols", controls));
        controls = 0;
        if (pre_data != 0) begin
            if (pre_data != 8) wrong($sformatf("an island's preamble of %0d", pre_data));
            in_island = 1; at = 0; islands++; guard = 2; pre_data = 0; guard_symbol(); return 1;
        end
        in_video = 1;
        if (pre_video != 0) begin
            if (pre_video != 8) wrong($sformatf("a line's preamble of %0d", pre_video));
            hdmi_lines++; guard = 2; pre_video = 0; guard_symbol(); return 1;
        end
        bare_lines++;
        return 0;
    endfunction

    task syncs();
        if (hs != hs_was && hs_was) begin line_len = total_x; total_x = 0; lines++; end
        if (vs != vs_was && vs != vs_idle) end_of_frame();
        hs_was = hs; vs_was = vs;
    endtask

    task pixel();
        if (special()) begin total_x++; if (!in_video) syncs(); return; end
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
            syncs();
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
