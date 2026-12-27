// What happens on US2, written down: open486's USB host (usbh_line, usbh_xact, usbh_enum at 48 MHz, wired as in usbh_host.v)
// with a recorder. Every event is a line of 24 hex digits on the serial port, 923 kbaud (tools/usb_test.py reads them):
//
//   time in us (6 digits), kind (1), 0, data (16)
//   kind 1  the host's state: { state[4:0], full speed, typ }
//        2  a transaction ended: { kind, address, endpoint, tog, result, length, received PID }
//        3  the data of an IN, the first 8 bytes, byte 0 on the right
//        4  the wires changed and stayed so for 1 us, while nobody sent a packet: { we drive, D+, D- }
//        6  with nothing attached, twice a second, what hangs on the wires: a wire is driven high for 10 us, let go, and the
//           clocks until it reads low are counted: { D+, D- with the pins' weak pull-downs, D+, D- with the board's resistors low }
//        7  the same upwards: driven low, let go, the board's resistors high: { D+, D- }
//        5  twice a second: { changes of D+, changes of D- since the last one (16 bits each), what the wires show, the state }
//
// Repeated NAKs of the keyboard's report endpoint are not told. A byte from the computer starts the host anew:
// 'r' at once, 'w' after 3 seconds, 'd' with the board's pull resistors driven low, 'z' without them.
module usb_test #(
    parameter int unsigned CLK_MS = 48_000
) (
    input  logic       clk_25mhz,
    input  logic       ftdi_txd,
    output logic       ftdi_rxd,
    output logic [7:0] led,
    inout  wire        usb_fpga_bd_dp,
    inout  wire        usb_fpga_bd_dn,
    inout  wire        usb_fpga_pu_dp,
    inout  wire        usb_fpga_pu_dn,
    output logic       wifi_gpio0
);
    assign wifi_gpio0 = 1'b1;
    // the board's pull resistors: driven low after the command 'd', else left alone (the pins' own weak pull-downs do it)
    logic pull;
    logic        m_on, m_drive;                     // measuring; the wire is still driven
    logic [2:0]  m_step;
    logic [15:0] m_count;
    logic [15:0] m_time [6];
    wire         m_up = m_step >= 3'd4;
    wire         pull_low = m_on ? m_step == 3'd2 || m_step == 3'd3 : pull;
    wire         pull_on  = pull_low || (m_on && m_up);
    assign usb_fpga_pu_dp = pull_on ? !pull_low : 1'bz;
    assign usb_fpga_pu_dn = pull_on ? !pull_low : 1'bz;

    logic clk_mem, clk, mem_locked, usb_locked, rst;
    /* verilator lint_off PINCONNECTEMPTY */
    pll_sys memory_pll (.clk_25mhz, .clk_sys(clk_mem), .clk_shift(), .clk_pix(), .clk_sdram(), .locked(mem_locked));
    /* verilator lint_on PINCONNECTEMPTY */
    pll_core #(.REFERENCE(5), .FEEDBACK(2), .SECOND(12), .OUTPUT(10)) usb_pll (.clk_25mhz(clk_mem), .clk, .locked(usb_locked));
    reset_sync usb_reset (.clk, .arst(!(mem_locked && usb_locked)), .rst);

    // ---- commands
    logic [9:0]  rx_shift;
    logic [5:0]  rx_count;
    logic [3:0]  rx_bit;
    logic [1:0]  rx_pin;
    logic [27:0] hold;                              // the host is held in reset that long
    always_ff @(posedge clk) begin
        rx_pin <= {rx_pin[0], ftdi_txd};
        if (hold != 0) hold <= hold - 1'b1;
        if (rx_bit == 0) begin
            rx_count <= 6'd26;
            if (!rx_pin[1]) rx_bit <= 4'd10;
        end else if (rx_count == 0) begin
            rx_count <= 6'd51;
            rx_bit   <= rx_bit - 1'b1;
            rx_shift <= {rx_pin[1], rx_shift[9:1]};
            if (rx_bit == 1) hold <= rx_shift[8:1] == "w" ? 28'(3000 * CLK_MS) : 28'(CLK_MS);
            if (rx_bit == 1 && (rx_shift[8:1] == "d" || rx_shift[8:1] == "z")) pull <= rx_shift[8:1] == "d";
        end else rx_count <= rx_count - 1'b1;
        if (rst) begin rx_bit <= '0; hold <= '0; rx_pin <= '1; pull <= 1'b0; end
    end
    wire hrst = rst || hold != 0;

    // ---- the host, as in usbh_host.v
    logic        dp_o, dm_o, oe, tx_go, tx_end, tx_take, tx_busy, eop_go, reset_drv, fs;
    logic        rx_active, rx_byte, rx_eop, rx_err, rx_crc_ok, tx_crc;
    logic [7:0]  tx_data, rx_data, x_obyte, x_rbyte;
    logic [1:0]  line, x_kind, typ;
    logic        x_go, x_tog, x_done, x_rtog, x_busy, rep, attached, err;
    logic [6:0]  x_addr, x_rlen;
    logic [5:0]  x_ridx;
    logic [3:0]  x_endp, x_olen;
    logic [2:0]  x_oidx, x_res;
    logic [63:0] x_rbuf;
    logic [13:0] diag;
    wire dp_on  = m_on ? m_drive && !m_step[0] : oe;
    wire dm_on  = m_on ? m_drive &&  m_step[0] : oe;
    wire dp_out = m_on ? !m_up : dp_o;
    wire dm_out = m_on ? !m_up : dm_o;
    assign usb_fpga_bd_dp = dp_on ? dp_out : 1'bz;
    assign usb_fpga_bd_dn = dm_on ? dm_out : 1'bz;
    wire [5:0] cpb = fs ? 6'd4 : 6'd32;
    usbh_line uline (.clk, .rst(hrst), .fs, .cpb, .dp_i(usb_fpga_bd_dp), .dm_i(usb_fpga_bd_dn), .dp_o, .dm_o, .oe, .tx_go, .tx_data,
        .tx_end, .tx_crc, .tx_take, .tx_busy, .eop_go, .reset_drv, .rx_active, .rx_byte, .rx_data, .rx_eop, .rx_err, .rx_crc_ok, .line);
    usbh_xact uxact (.clk, .rst(hrst), .fs, .cpb, .ridx(x_ridx), .rbyte(x_rbyte), .go(x_go), .kind(x_kind), .addr(x_addr), .endp(x_endp),
        .tog(x_tog), .olen(x_olen), .oidx(x_oidx), .obyte(x_obyte), .done(x_done), .res(x_res), .rbuf(x_rbuf), .rlen(x_rlen), .rtog(x_rtog),
        .busy(x_busy), .tx_go, .tx_data, .tx_end, .tx_crc, .tx_take, .tx_busy, .rx_active, .rx_byte, .rx_data, .rx_eop, .rx_err, .rx_crc_ok);
    usbh_enum #(.CLK_MS(CLK_MS)) uenum (.clk, .rst(hrst), .fs, .x_ridx, .x_rbyte, .line, .oe, .line_busy(tx_busy), .eop_go, .reset_drv,
        .leds(3'd0), .x_go, .x_kind, .x_addr, .x_endp, .x_tog, .x_olen, .x_oidx, .x_obyte, .x_done, .x_res, .x_rbuf, .x_rlen, .x_rtog,
        .x_busy, .typ, .rep, .attached, .err, .diag);

    // ---- what hangs on the wires
    logic m_go, m_done;
    wire  m_line = m_step[0] ? line[0] : line[1];
    always_ff @(posedge clk) begin
        m_done <= 1'b0;
        if (!m_on) begin
            m_step <= '0; m_drive <= 1'b1; m_count <= '0;
            m_on <= m_go;
        end else begin
            m_count <= m_count + 1'b1;
            if (m_drive) begin
                if (m_count == 16'd480) begin m_drive <= 1'b0; m_count <= '0; end
            end else if (m_line == m_up || m_count == '1) begin
                m_time[m_step] <= m_count; m_count <= '0; m_drive <= 1'b1; m_step <= m_step + 1'b1;
                if (m_step == 3'd5) begin m_on <= 1'b0; m_done <= 1'b1; end
            end
        end
        if (rst) m_on <= 1'b0;
    end

    // ---- events
    logic [5:0]  us_div;
    logic [23:0] us;
    logic [7:0]  told_state, told_nak, pid;
    logic [2:0]  wires, told_wires;
    logic [6:0]  still;
    logic        data_next, first_byte;
    logic [1:0]  kind;
    logic [6:0]  addr;
    logic [3:0]  endp;
    logic        tog, event_v;
    logic [3:0]  event_kind;
    logic [63:0] event_data;
    logic [18:0] half;                              // us since the last heartbeat
    logic [15:0] n_dp, n_dm;
    logic [1:0]  line_was;
    logic        beat, m_told;
    wire [7:0] state = {diag[13:9], fs, typ};
    always_ff @(posedge clk) begin
        us_div <= us_div == 6'd47 ? '0 : us_div + 1'b1;
        if (us_div == 6'd47) us <= us + 1'b1;
        if (x_go) begin kind <= x_kind; addr <= x_addr; endp <= x_endp; tog <= x_tog; first_byte <= 1'b1; pid <= '0; end
        if (rx_byte && first_byte) begin pid <= rx_data; first_byte <= 1'b0; end
        line_was <= line;
        if (!m_on && line[1] != line_was[1] && n_dp != '1) n_dp <= n_dp + 1'b1;
        if (!m_on && line[0] != line_was[0] && n_dm != '1) n_dm <= n_dm + 1'b1;
        if (us_div == 6'd47) begin half <= half == 19'd499_999 ? '0 : half + 1'b1; if (half == 19'd499_999) beat <= 1'b1; end
        // the wires: not while a packet is on them
        wires <= {oe, line};
        m_go <= beat && !x_done && !data_next && state == told_state && !m_on && diag[13:9] == 0 && line == 2'b00;
        still <= m_on || {oe, line} != wires || tx_busy || rx_active ? '0 : still[6] ? still : still + 1'b1;
        event_v <= 1'b0;
        data_next <= 1'b0;
        if (x_done && kind != 2'd3) begin
            told_nak <= {3'd0, x_res == 3'd1 && endp != 0, endp};
            if (!(x_res == 3'd1 && endp != 0 && told_nak[4])) begin
                event_v <= 1'b1; event_kind <= 4'd2;
                event_data <= {24'd0, 2'd0, kind, 1'b0, addr, endp, 3'd0, tog, 1'b0, x_res, 1'b0, x_rlen, pid};
            end
            data_next <= x_res == 3'd3;
        end else if (data_next) begin
            event_v <= 1'b1; event_kind <= 4'd3; event_data <= x_rbuf;
        end else if (state != told_state) begin
            event_v <= 1'b1; event_kind <= 4'd1; event_data <= 64'(state); told_state <= state;
        end else if (still == 7'd48 && wires != told_wires) begin
            event_v <= 1'b1; event_kind <= 4'd4; event_data <= 64'(wires); told_wires <= wires;
        end else if (m_done) begin
            event_v <= 1'b1; event_kind <= 4'd6; event_data <= {m_time[0], m_time[1], m_time[2], m_time[3]}; m_told <= 1'b1;
        end else if (m_told) begin
            event_v <= 1'b1; event_kind <= 4'd7; event_data <= {32'd0, m_time[4], m_time[5]}; m_told <= 1'b0;
        end else if (beat) begin
            event_v <= 1'b1; event_kind <= 4'd5; event_data <= {16'd0, n_dp, n_dm, 6'd0, line, state}; beat <= 1'b0; n_dp <= '0; n_dm <= '0;
        end
        if (rst) begin us <= '0; told_state <= '1; told_wires <= '1; told_nak <= '0; event_v <= 1'b0; beat <= 1'b0; m_told <= 1'b0; m_go <= 1'b0; half <= '0; n_dp <= '0; n_dm <= '0; end
    end

    // ---- to the computer
    logic [95:0] fifo [512];
    logic [95:0] out;
    logic [8:0]  wp, rp;
    logic [4:0]  digit;                             // 0 idle, 1-24 digits, 25 end of line
    logic [3:0]  bit_n;
    logic [5:0]  baud;
    logic [9:0]  tx_shift;
    logic        load;
    wire  [3:0]  nibble = out[95:92];
    wire         full = wp + 9'd1 == rp;
    always_ff @(posedge clk) begin
        if (event_v && !full) fifo[wp] <= {us, event_kind, 4'd0, event_data};
        if (event_v && !full) wp <= wp + 1'b1;
        load <= 1'b0;
        if (digit == 0) begin
            if (wp != rp && !load) load <= 1'b1;
            if (load) begin digit <= 5'd1; rp <= rp + 1'b1; bit_n <= '0; end
        end else if (bit_n == 0) begin
            tx_shift <= {1'b1, digit == 5'd25 ? 8'h0A : nibble < 4'd10 ? 8'h30 + nibble : 8'h57 + nibble, 1'b0};
            bit_n <= 4'd10; baud <= '0;
        end else if (baud == 6'd51) begin
            baud <= '0; tx_shift <= {1'b1, tx_shift[9:1]}; bit_n <= bit_n - 1'b1;
            if (bit_n == 1) begin digit <= digit == 5'd25 ? '0 : digit + 1'b1; out <= {out[91:0], 4'd0}; end
        end else baud <= baud + 1'b1;
        if (digit == 0) out <= fifo[rp];
        if (rst) begin wp <= '0; rp <= '0; digit <= '0; bit_n <= '0; end
    end
    assign ftdi_rxd = digit == 0 || bit_n == 0 || tx_shift[0];
    assign led = {err, attached, fs, diag[13:9]};
    wire unused = &{1'b0, rep, rx_shift[0], rx_shift[9], diag[8:0]};
endmodule
