// Picture and sound alone, without the PC: which modes does the monitor take, and do the clocks run as they should?
//
// Switch 2 on: HDMI, off: DVI. Two tones go out over HDMI and on the headphone jack at once: a second of 440 Hz on the left,
// a second of 880 Hz on the right, and so on.
//
// Serial port, 115200 baud. Once a second: the mode, 1/16 of the pixel clock and 1/32 of the shift clock as counted against
// the board's 25 MHz (hex), whether the 28 MHz pair is chosen, the PLLs' locks, and the four switches. Commands:
//   0 .. 5   a mode (see below)
//   e        read the monitor's EDID, 256 bytes: what it says it can show
module video_test (
    input  logic       clk_25mhz,
    input  logic [3:0] sw,
    output logic [7:0] led,
    output logic [3:0] gpdi_dp,
    output logic [3:0] audio_l,
    output logic [3:0] audio_r,
    inout  wire        gpdi_sda,
    inout  wire        gpdi_scl,
    input  logic       ftdi_txd,
    output logic       ftdi_rxd,
    output logic       wifi_gpio0
);
    assign wifi_gpio0 = 1'b1;
    logic clk_mem, clk_pix, clk_shift, clk_pix_25, clk_shift_25, mem_locked, pix_locked, restart, is_28;
    logic [2:0] mode = 3'd0;

    /* verilator lint_off PINCONNECTEMPTY */
    pll_sys pll (.clk_25mhz, .clk_sys(clk_mem), .clk_shift(clk_shift_25), .clk_pix(clk_pix_25), .clk_sdram(), .locked(mem_locked));
    /* verilator lint_on PINCONNECTEMPTY */
    video_clocks clocks (.clk_25mhz, .clk_pix_25, .clk_shift_25, .want_28(mode >= 3'd2), .clk_pix, .clk_shift, .restart, .is_28, .locked(pix_locked));

    // ---- the modes: active, front porch, sync, whole; polarity 1 = the pulse is high -------------------------
    typedef struct packed { logic [10:0] w, hs, he, ht, h, first, last, vs, ve, vt; logic hpol, vpol; } timing_t;
    function automatic timing_t timing(input logic [2:0] m);
        case (m)
            //                        width sync  end   total  lines  shown      sync end  total
            3'd0:    return '{11'd640, 11'd656, 11'd752, 11'd800, 11'd480, 11'd0,  11'd479, 11'd490, 11'd492, 11'd525, 1'b0, 1'b0};  // 640x480, 60 Hz
            3'd1:    return '{11'd640, 11'd656, 11'd752, 11'd800, 11'd400, 11'd0,  11'd399, 11'd412, 11'd414, 11'd449, 1'b0, 1'b1};  // 640x400, 70 Hz: VGA graphics (mode 13h)
            3'd2:    return '{11'd720, 11'd738, 11'd846, 11'd900, 11'd400, 11'd0,  11'd399, 11'd412, 11'd414, 11'd449, 1'b0, 1'b1};  // 720x400, 70 Hz: VGA text
            3'd3:    return '{11'd640, 11'd656, 11'd752, 11'd800, 11'd480, 11'd0,  11'd479, 11'd490, 11'd492, 11'd525, 1'b0, 1'b0};  // 640x480 with the 28 MHz pair: 67 Hz
            3'd4:    return '{11'd720, 11'd738, 11'd846, 11'd900, 11'd480, 11'd40, 11'd439, 11'd490, 11'd492, 11'd525, 1'b0, 1'b0};  // 720x480, 60 Hz, 400 lines of it used
            default: return '{11'd720, 11'd738, 11'd846, 11'd900, 11'd480, 11'd40, 11'd439, 11'd483, 11'd485, 11'd500, 1'b0, 1'b0};  // 720x480, 63 Hz
        endcase
    endfunction

    logic rst_pix, rst_shift;
    reset_sync pix_reset   (.clk(clk_pix),   .arst(!mem_locked || !pix_locked || restart), .rst(rst_pix));
    reset_sync shift_reset (.clk(clk_shift), .arst(!mem_locked || !pix_locked || restart), .rst(rst_shift));

    timing_t t;
    logic [2:0]  mode_1, mode_2;
    logic [10:0] x = '0, y = '0;
    logic        de, hsync, vsync;
    logic [7:0]  r, g, b;
    logic [7:0]  frames = '0;
    wire edge_ = x == '0 || x == t.w - 1 || y == t.first || y == t.last;
    wire shown = y >= t.first && y <= t.last;
    wire box   = y >= t.first + 11'd32 && y < t.first + 11'd64 && x[5] && x[10:6] <= 5'(mode_2);    // mode + 1 boxes
    wire bar   = y[10:4] == 7'd12 && x[7:2] == frames[5:0];                                         // runs from left to right
    always_ff @(posedge clk_pix) begin
        mode_1 <= mode; mode_2 <= mode_1;
        t      <= timing(mode_2);
        if (rst_pix)            begin x <= '0; y <= '0; end
        else if (x < t.ht - 1)  x <= x + 11'd1;
        else begin
            x <= '0;
            y <= y < t.vt - 1 ? y + 11'd1 : '0;
            if (y == '0) frames <= frames + 8'd1;
        end
        de    <= x < t.w && y < t.h;
        hsync <= (x >= t.hs && x < t.he) == t.hpol;
        vsync <= (y >= t.vs && y < t.ve) == t.vpol;
        {r, g, b} <= !shown ? 24'd0 : edge_ || box || bar ? 24'hFFFFFF : {{8{x[7]}}, {8{x[8]}}, {8{x[6]}}} & {3{y[7:0] | 8'h40}};
    end

    logic [3:0][1:0] ddr;
    logic [15:0] pcm_l, pcm_r;
    hdmi_out encoder (.clk_pix, .rst_pix, .clk_shift, .rst_shift, .hdmi(sw[1]), .is_28, .r, .g, .b, .de, .hsync, .vsync,
                      .clk_pcm(clk_mem), .pcm_l, .pcm_r, .ddr);
    gpdi_out video (.clk_shift, .ddr, .gpdi_dp);

    // ---- the tones: triangles, a quarter of the range ---------------------------------------------------------------
    logic rst_mem;
    reset_sync mem_reset (.clk(clk_mem), .arst(!mem_locked), .rst(rst_mem));
    logic [26:0] turn;                              // of 100 MHz: 1.34 s
    logic        right;
    logic [31:0] angle;
    wire  [15:0] triangle = (angle[31] ? ~angle[30:15] : angle[30:15]) ^ 16'h8000;
    wire  [15:0] tone     = {{2{triangle[15]}}, triangle[15:2]};
    always_ff @(posedge clk_mem) begin
        turn  <= turn == 27'd99_999_999 ? '0 : turn + 1'b1;
        if (turn == 27'd99_999_999) right <= !right;
        angle <= angle + (right ? 32'd37796 : 32'd18898);      // f * 2^32 / 100 MHz
        pcm_l <= right ? '0 : tone;
        pcm_r <= right ? tone : '0;
        if (rst_mem) begin turn <= '0; right <= 1'b0; angle <= '0; end
    end
    audio_jack jack (.clk(clk_mem), .rst(rst_mem), .pcm_l, .pcm_r, .audio_l, .audio_r);

    // ---- the clocks, counted for a second ----------------------------------------------------------------------
    logic [3:0] pix_div = '0;
    logic [4:0] shift_div = '0;
    always_ff @(posedge clk_pix)   pix_div   <= pix_div + 4'd1;
    always_ff @(posedge clk_shift) shift_div <= shift_div + 5'd1;
    logic [2:0]  pix_s, shift_s;
    logic [24:0] second = '0;
    logic [23:0] n_pix, n_shift, pix_hz16, shift_hz32;
    logic        report;
    always_ff @(posedge clk_25mhz) begin
        pix_s   <= {pix_s[1:0], pix_div[3]};
        shift_s <= {shift_s[1:0], shift_div[4]};
        report  <= second == 25'd24_999_999;
        if (second == 25'd24_999_999) begin
            second <= '0; pix_hz16 <= n_pix; shift_hz32 <= n_shift; n_pix <= '0; n_shift <= '0;
        end else begin
            second <= second + 25'd1;
            if (pix_s[2:1]   == 2'b01) n_pix   <= n_pix + 24'd1;
            if (shift_s[2:1] == 2'b01) n_shift <= n_shift + 24'd1;
        end
    end

    // ---- serial port -----------------------------------------------------------------------------------------
    logic [7:0] rst_count = '0;
    wire rst_n = rst_count[7];
    always_ff @(posedge clk_25mhz) if (!rst_n) rst_count <= rst_count + 8'd1;
    logic       got, tx_valid, tx_ready;
    logic [7:0] command, tx_data;
    uart_rx #(.CLKS_PER_BIT(217)) rx (.clk(clk_25mhz), .rst_n, .rx(ftdi_txd), .valid(got), .data(command));
    uart_tx #(.CLKS_PER_BIT(217)) tx (.clk(clk_25mhz), .rst_n, .valid(tx_valid), .data(tx_data), .ready(tx_ready), .tx(ftdi_rxd));
    function automatic logic [7:0] hex(input logic [3:0] n);
        return n < 4'd10 ? 8'h30 + 8'(n) : 8'h37 + 8'(n);
    endfunction

    // ---- I2C, about 50 kHz: START A0 00 START A1 and 256 bytes -----------------------------------------------------
    logic scl_low = 1'b0, sda_low = 1'b0;
    logic [1:0] sda_s, scl_s;
    assign gpdi_scl = scl_low ? 1'b0 : 1'bz;
    assign gpdi_sda = sda_low ? 1'b0 : 1'bz;
    logic [6:0] tick;
    logic [1:0] phase;
    logic [3:0] bit_n;
    logic [8:0] step;                  // 0 START, 1 A0, 2 00, 3 START, 4 A1, 5 .. 260 the bytes, 261 STOP
    logic       reading = 1'b0, byte_ready = 1'b0, refused = 1'b0;
    logic [7:0] byte_in;
    wire is_start = step == 9'd0 || step == 9'd3;
    wire is_stop  = step == 9'd261;
    wire is_write = step == 9'd1 || step == 9'd2 || step == 9'd4;
    wire [7:0] byte_out = step == 9'd1 ? 8'hA0 : step == 9'd2 ? 8'h00 : 8'hA1;

    // ---- what goes out: a report, or two digits a byte of the EDID ---------------------------------------------------
    logic [4:0] left = '0;
    logic [23:0][7:0] text;
    assign tx_valid = left != '0;
    assign tx_data  = text[23];
    always_ff @(posedge clk_25mhz) begin
        sda_s <= {sda_s[0], gpdi_sda}; scl_s <= {scl_s[0], gpdi_scl};
        if (got && command >= "0" && command <= "5") mode <= command[2:0];
        if (got && command == "e" && !reading) begin
            reading <= 1'b1; step <= '0; phase <= '0; tick <= '0; bit_n <= '0; refused <= 1'b0;
        end
        if (tx_valid && tx_ready) begin text <= {text[22:0], 8'h00}; left <= left - 5'd1; end
        if (reading && !byte_ready) begin
            tick <= tick == 7'd124 ? '0 : tick + 7'd1;
            if (tick == 7'd124) begin
                phase <= phase + 2'd1;
                if (is_start || is_stop) begin
                    unique case (phase)
                        2'd0: begin sda_low <= is_stop; end
                        2'd1: scl_low <= 1'b0;
                        2'd2: sda_low <= is_start;
                        2'd3: begin scl_low <= is_start; step <= step + 9'd1; bit_n <= '0; if (is_stop) reading <= 1'b0; end
                    endcase
                end else unique case (phase)
                    2'd0: sda_low <= is_write ? (bit_n != 4'd8 && !byte_out[3'd7 - bit_n[2:0]]) : (bit_n == 4'd8 && step != 9'd260);
                    2'd1: scl_low <= 1'b0;
                    2'd2: if (bit_n != 4'd8) byte_in <= {byte_in[6:0], sda_s[1]}; else if (is_write && sda_s[1]) refused <= 1'b1;
                    2'd3: begin
                        scl_low <= 1'b1;
                        bit_n   <= bit_n == 4'd8 ? '0 : bit_n + 4'd1;
                        if (bit_n == 4'd8) begin step <= step + 9'd1; byte_ready <= !is_write; end
                    end
                endcase
            end
        end else if (byte_ready && !tx_valid) begin
            byte_ready <= 1'b0;                      // (step counts one ahead by now)
            text[23:20] <= {hex(byte_in[7:4]), hex(byte_in[3:0]), step[3:0] == 4'd5 ? 16'h0D0A : 16'h2000};
            left        <= step[3:0] == 4'd5 ? 5'd4 : 5'd3;
        end
        if (report && !reading && !tx_valid) begin
            text <= {"M", hex({1'b0, mode}), " ", "P", hex(pix_hz16[23:20]), hex(pix_hz16[19:16]), hex(pix_hz16[15:12]), hex(pix_hz16[11:8]), hex(pix_hz16[7:4]), hex(pix_hz16[3:0]),
                     " ", "S", hex(shift_hz32[23:20]), hex(shift_hz32[19:16]), hex(shift_hz32[15:12]), hex(shift_hz32[11:8]), hex(shift_hz32[7:4]), hex(shift_hz32[3:0]),
                     " ", hex({refused, is_28, mem_locked, pix_locked}), " ", hex(sw), 16'h0D0A};
            left <= 5'd24;
        end
        if (!rst_n) begin left <= '0; reading <= 1'b0; byte_ready <= 1'b0; end
    end
    assign led = {is_28, mem_locked, pix_locked, 2'b00, mode};
    wire unused = &{1'b0, scl_s};
endmodule
