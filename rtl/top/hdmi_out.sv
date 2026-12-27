// Picture and sound on the HDMI connector (HDMI 1.3, chapters 5.2 and 5.3), for a picture whose timing comes from elsewhere.
//
// DVI sends pixels, and between them only the syncs. HDMI adds three things in the gaps between the lines:
//   - before a line's first pixel a preamble (8 symbols) and a guard band (2). They have to come before the pixels are known
//     to start, so everything is delayed by 11 pixels;
//   - data islands: a preamble, a guard band, a packet of 32 symbols, a guard band. One a line here, from the start of hsync on;
//     it needs 48 of the 144 pixels that a VGA leaves there;
//   - in the packets: the sound, 48,000 samples a second, two a packet; the numbers N and CTS from which the monitor makes the
//     sound's clock, 1000 times a second; and what kind of picture and sound it is, once a frame.
//
// The sound's clock is the pixel clock * 48 / CTS, so CTS is exact and constant. A sample is the mean of 512 values
// of the PC's mixer, which holds back what lies above the range.
//
// With hdmi = 0 the output is DVI, as from dvi_out.
module hdmi_out (
    input  logic            clk_pix,
    input  logic            rst_pix,
    input  logic            clk_shift,  // 5x clk_pix from the same PLL
    input  logic            rst_shift,
    input  logic            hdmi,       // any clock
    input  logic            is_28,      // any clock: 28.33 MHz pixels, otherwise 25.0
    input  logic [7:0]      r,
    input  logic [7:0]      g,
    input  logic [7:0]      b,
    input  logic            de,
    input  logic            hsync,
    input  logic            vsync,
    input  logic            clk_pcm,    // more than 30 MHz: 512 values fit into a sample's time
    input  logic [15:0]     pcm_l,      // signed
    input  logic [15:0]     pcm_r,
    output logic [3:0][1:0] ddr         // lanes: 0 blue, 1 green, 2 red, 3 clock
);
    localparam logic [19:0] N = 20'd6144;                      // 128 * 48 kHz / 1000

    // ---- the sound: samples ------------------------------------------------------------------------
    // `ask` flips once a sample; the other side then adds up 512 values and holds the mean until long after the next flip
    logic [1:0]  hdmi_s, is_28_s;
    logic [14:0] cts, acc;
    logic        tick, ask;
    wire  [14:0] acc_next = acc + 15'd48;
    assign cts  = is_28_s[1] ? 15'd28333 : 15'd25000;
    assign tick = acc_next >= cts;

    logic [2:0]         ask_s;
    logic [9:0]         n;
    logic signed [24:0] sum_l, sum_r;
    logic [15:0]        mean_l, mean_r;
    always_ff @(posedge clk_pcm) begin
        ask_s <= {ask_s[1:0], ask};
        if (ask_s[2] != ask_s[1]) begin
            n <= '0; sum_l <= '0; sum_r <= '0;
        end else if (!n[9]) begin
            n     <= n + 1'b1;
            sum_l <= sum_l + 25'(signed'(pcm_l));
            sum_r <= sum_r + 25'(signed'(pcm_r));
        end else begin
            mean_l <= sum_l[24:9];
            mean_r <= sum_r[24:9];
        end
    end

    logic [31:0] queue [16];
    logic [3:0]  wp, rp;
    wire  [3:0]  waiting = wp - rp;
    logic [5:0]  ticks;                                        // 48 of them are N / 128: a new CTS
    logic        acr_due;
    logic [1:0]  info_due;
    always_ff @(posedge clk_pix) if (tick) queue[wp] <= {mean_r, mean_l};

    // ---- the picture, 11 pixels late ---------------------------------------------------------------
    typedef struct packed {logic de, hs, vs; logic [7:0] r, g, b;} pixel_t;
    pixel_t late [11];
    pixel_t o;
    assign o = late[10];
    always_ff @(posedge clk_pix) begin
        late[0] <= '{de: de && !rst_pix, hs: hsync, vs: vsync, r: r, g: g, b: b};
        for (int i = 1; i < 11; i++) late[i] <= late[i-1];
    end
    logic [3:0] lead;                                          // 10 to 3 preamble, 2 and 1 guard band, then the first pixel

    // ---- one packet a line -------------------------------------------------------------------------
    // step: 1, 2 fill the packet; 5 to 12 preamble; 13, 14 guard band; 15 to 46 the packet; 47, 48 guard band
    typedef enum logic [1:0] {CLOCK, SOUND_INFO, PICTURE_INFO, SOUND} kind_t;
    kind_t       kind;
    logic [5:0]  step;
    logic        hs_idle, hs_was, vs_was, two;
    logic [7:0]  frame;                                        // of the 192 that make a block of channel status
    logic [23:0] head;
    logic [55:0] sub0, sub1;
    logic [7:0]  head_ecc, sub0_ecc, sub1_ecc;
    wire         line_start = o.hs != hs_idle && hs_was == hs_idle && !o.de;
    wire         body       = step >= 6'd15 && step <= 6'd46;
    wire  [4:0]  k          = 5'(step - 6'd15);

    function automatic logic [7:0] ecc(input logic [7:0] e, input logic d);
        return {1'b0, e[7:1]} ^ (e[0] ^ d ? 8'h83 : 8'h00);
    endfunction
    // a sample pair as an IEC 60958 frame: 24 bits each, then for each: valid (0), user (0), channel status, parity
    function automatic logic [55:0] sound(input logic [31:0] s, input logic [7:0] f);
        logic cl, cr;
        cl = f == 8'd2 || f == 8'd25 || f == 8'd33;            // may be copied; 48 kHz; 16 bits
        cr = cl || f == 8'd21;                                 // channel 2
        cl = cl || f == 8'd20;                                 // channel 1
        return {^{cr, s[31:16]}, cr, 2'b00, ^{cl, s[15:0]}, cl, 2'b00, s[31:16], 8'd0, s[15:0], 8'd0};
    endfunction
    wire [31:0] sample = queue[rp];
    wire [7:0]  frame_next = frame == 8'd191 ? 8'd0 : frame + 1'b1;

    always_ff @(posedge clk_pix) begin
        hdmi_s  <= {hdmi_s[0], hdmi};
        is_28_s <= {is_28_s[0], is_28};
        acc     <= tick ? acc_next - cts : acc_next;
        if (tick) begin
            ask   <= !ask;
            if (waiting != 4'd15) wp <= wp + 1'b1;
            ticks <= ticks == 6'd47 ? '0 : ticks + 1'b1;
            if (ticks == 6'd47) acr_due <= 1'b1;
        end

        if (de && !late[0].de) lead <= 4'd10;
        else if (lead != 0) lead <= lead - 1'b1;

        hs_was <= o.hs;
        vs_was <= o.vs;
        if (o.de) hs_idle <= o.hs;
        if (o.vs && !vs_was) info_due <= 2'b11;

        if (step == 0) begin
            two <= waiting >= 4'd2;
            if (line_start && hdmi_s[1]) begin
                step <= 6'd1;
                if (acr_due)          begin kind <= CLOCK;        acr_due     <= 1'b0; end
                else if (info_due[0]) begin kind <= SOUND_INFO;   info_due[0] <= 1'b0; end
                else if (info_due[1]) begin kind <= PICTURE_INFO; info_due[1] <= 1'b0; end
                else if (waiting != 0)      kind <= SOUND;
                else                        step <= '0;
            end
        end else step <= step == 6'd48 ? '0 : step + 1'b1;

        if (step == 6'd1) begin
            sub1 <= '0;
            unique case (kind)
                CLOCK: begin
                    head <= 24'h000001;
                    sub0 <= {N[7:0], N[15:8], 4'd0, N[19:16], cts[7:0], 1'b0, cts[14:8], 16'd0};
                    sub1 <= {N[7:0], N[15:8], 4'd0, N[19:16], cts[7:0], 1'b0, cts[14:8], 16'd0};
                end
                SOUND_INFO:   begin head <= 24'h0A0184; sub0 <= 56'h0170; end   // two channels; its sum
                PICTURE_INFO: begin head <= 24'h0D0282; sub0 <= 56'h006F; end   // RGB, nothing else said; its sum
                SOUND: begin
                    head  <= {2'b00, 1'b0, frame == 0, 4'd0, 4'd0, 2'b00, two, 1'b1, 8'h02};
                    sub0  <= sound(sample, frame);
                    rp    <= rp + 1'b1;
                    frame <= frame_next;
                end
            endcase
        end
        if (step == 6'd2 && kind == SOUND && two) begin
            head[21] <= frame == 0;
            sub1     <= sound(sample, frame);
            rp       <= rp + 1'b1;
            frame    <= frame_next;
        end
        if (!body) begin
            head_ecc <= '0; sub0_ecc <= '0; sub1_ecc <= '0;
        end else begin
            head     <= head >> 1;
            head_ecc <= k < 5'd24 ? ecc(head_ecc, head[0]) : head_ecc >> 1;
            sub0     <= sub0 >> 2;
            sub1     <= sub1 >> 2;
            sub0_ecc <= k < 5'd28 ? ecc(ecc(sub0_ecc, sub0[0]), sub0[1]) : sub0_ecc >> 2;
            sub1_ecc <= k < 5'd28 ? ecc(ecc(sub1_ecc, sub1[0]), sub1[1]) : sub1_ecc >> 2;
        end

        if (rst_pix) begin
            acc <= '0; wp <= '0; rp <= '0; ticks <= '0; acr_due <= 1'b0; info_due <= '0; lead <= '0; step <= '0; frame <= '0;
        end
    end

    // ---- symbols -----------------------------------------------------------------------------------
    function automatic logic [9:0] terc4(input logic [3:0] d);
        unique case (d)
            4'h0: return 10'b1010011100;  4'h1: return 10'b1001100011;  4'h2: return 10'b1011100100;  4'h3: return 10'b1011100010;
            4'h4: return 10'b0101110001;  4'h5: return 10'b0100011110;  4'h6: return 10'b0110001110;  4'h7: return 10'b0100111100;
            4'h8: return 10'b1011001100;  4'h9: return 10'b0100111001;  4'hA: return 10'b0110011100;  4'hB: return 10'b1011000110;
            4'hC: return 10'b1010001110;  4'hD: return 10'b1001110001;  4'hE: return 10'b0101100011;  4'hF: return 10'b1011000011;
        endcase
    endfunction
    localparam logic [9:0] GUARD_A = 10'b1011001100, GUARD_B = 10'b0100110011;

    wire       head_bit = k < 5'd24 ? head[0] : head_ecc[0];
    wire [1:0] bits0    = k < 5'd28 ? sub0[1:0] : sub0_ecc[1:0];
    wire [1:0] bits1    = k < 5'd28 ? sub1[1:0] : sub1_ecc[1:0];
    wire [1:0] bits23   = kind == CLOCK ? bits0 : 2'b00;       // the clock numbers fill all four parts, else 2 and 3 are empty
    wire       video_preamble = lead >= 4'd3 && hdmi_s[1];
    wire       video_guard    = (lead == 4'd2 || lead == 4'd1) && hdmi_s[1];
    wire       data_preamble  = step >= 6'd5 && step <= 6'd12;
    wire       data_guard     = step == 6'd13 || step == 6'd14 || step >= 6'd47;

    logic [2:0][9:0] pixels, other, word;
    logic            use_other;
    always_ff @(posedge clk_pix) begin
        use_other <= video_guard || data_guard || body;
        if (video_guard) begin
            other <= {GUARD_A, GUARD_B, GUARD_A};
        end else begin
            other[0] <= terc4(body ? {step != 6'd15, head_bit, o.vs, o.hs} : {2'b11, o.vs, o.hs});
            other[1] <= body ? terc4({bits23[0], bits23[0], bits1[0], bits0[0]}) : GUARD_B;
            other[2] <= body ? terc4({bits23[1], bits23[1], bits1[1], bits0[1]}) : GUARD_B;
        end
        word <= use_other ? other : pixels;
    end
    tmds_encoder u_enc_b (.clk(clk_pix), .rst(rst_pix), .de(o.de), .d(o.b), .c({o.vs, o.hs}), .q(pixels[0]));
    tmds_encoder u_enc_g (.clk(clk_pix), .rst(rst_pix), .de(o.de), .d(o.g), .c({1'b0, video_preamble || data_preamble}), .q(pixels[1]));
    tmds_encoder u_enc_r (.clk(clk_pix), .rst(rst_pix), .de(o.de), .d(o.r), .c({1'b0, data_preamble}), .q(pixels[2]));

    tmds_serializer u_ser (.clk_pix, .clk_shift, .rst_shift, .word, .ddr);
endmodule
