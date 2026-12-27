// A USB keyboard or mouse for simulation, full or low speed, with its own clock. It answers what a HID device has to answer
// and checks the host: bit stuffing, CRCs, a frame packet (or keep-alive) every millisecond, the pauses between packets.
//
// kind 0  a plain keyboard: one interface
//      1  a keyboard with QMK firmware: interface 0 the boot keyboard, 1 mouse and media keys, 2 raw HID
//      2  the same with the raw interface first, so that a host has to look for the keyboard
//      3  a mouse
//      4  a memory stick: nothing for this host
//      5  as 0, with a configuration of exactly 64 bytes: its end shows only by an empty packet
// The caller resolves the wires: the device drives dp_o, dm_o while oe is 1, and pulls one line up while attached.
`timescale 1ns/1ps
module usb_device (
    input  logic       dp, dm,              // the wires
    output logic       oe, dp_o, dm_o,
    input  logic       attached,
    input  logic       full,                // full speed
    input  int         kind,
    input  int         mps,                 // endpoint 0's packet size
    input  int         ppm,                 // the clock's error
    input  int         turn                 // tenths of a bit from the host's packet to the answer
);
    int  errors = 0, frames = 0, polls = 0, sent = 0, setups = 0, resets = 0, naks = 0;
    int  nak_every = 0;                     // every so many control transactions a NAK
    int  spoil_every = 0;                   // every so many of our data packets a broken CRC
    int  lose_ack = 0;                      // so many of the host's next ACKs for reports are not heard
    logic boot = 0, configured = 0;
    logic [7:0] leds = 8'hFF;
    int  led_writes = 0;
    byte unsigned keyboard_if;
    logic [63:0] reports [$];               // to send, byte 0 in [7:0]

    logic [6:0] address = 0, next_address = 0;
    logic       toggle = 0, c_toggle = 0;   // of the reports, of the control transfer
    int         last_reset = 0;

    initial begin oe = 0; dp_o = 0; dm_o = 0; end
    real bit_ns; always_comb bit_ns = (full ? 1000.0 / 12.0 : 1000.0 / 1.5) * (1.0 + real'(ppm) * 1.0e-6);

    task automatic wrong(string what);
        errors++; if (errors < 20) $display("[usb] %0.4f ms: %s", $realtime / 1.0e6, what);
    endtask
    wire j   = full ? dp && !dm : !dp && dm;
    wire k   = full ? !dp && dm : dp && !dm;
    wire se0 = !dp && !dm;

    function automatic logic [15:0] crc16(byte unsigned b [$], int from);
        logic [15:0] c = 16'hFFFF;
        for (int i = from; i < b.size(); i++) for (int n = 0; n < 8; n++)
            c = {1'b0, c[15:1]} ^ ((c[0] ^ b[i][n]) ? 16'hA001 : 16'h0);
        return ~c;
    endfunction
    function automatic logic [4:0] crc5(logic [10:0] d);
        logic [4:0] c = 5'h1F;
        for (int i = 0; i < 11; i++) c = {c[3:0], 1'b0} ^ ((d[i] ^ c[4]) ? 5'h05 : 5'h00);
        return ~{c[0], c[1], c[2], c[3], c[4]};
    endfunction

    // ---- one packet from the host. size 0: something else happened (keep-alive, reset, unplugged)
    byte unsigned rx [$];
    realtime      quiet_since = 0, last_mark = 0;
    task automatic receive();
        logic was, now, b; int ones = 0, n = 0; byte unsigned cur = 0; realtime since;
        rx.delete();
        while (!k && !se0 && attached) @(dp or dm or attached);
        if (!attached) begin @(posedge attached); quiet_since = $realtime; last_mark = 0; configured = 0; return; end
        if (se0) begin
            since = $realtime;
            fork begin fork @(dp or dm); #(bit_ns * 30.0); join_any disable fork; end join
            if (se0) begin                                     // a reset
                while (se0) @(dp or dm);
                if ($realtime - since > 9.9e6) begin resets++; configured = 0; boot = 0; address = 0; next_address = 0; toggle = 0; leds = 8'hFF; end
                else if ($realtime - since > 2500.0) wrong($sformatf("a reset of only %0.1f us", ($realtime - since) / 1000.0));
                last_mark = 0;
            end else if (!full) mark();
            else wrong("a low-speed keep-alive on a full-speed device");
            quiet_since = $realtime; return;
        end
        if ($realtime - quiet_since < 1.9 * bit_ns) wrong("less than two bits between packets");
        #(bit_ns / 2.0); was = 0;                              // 0: J, 1: K
        forever begin
            if (se0) break;
            now = k; b = now == was; was = now;
            if (ones == 6) begin if (b) wrong("no stuff bit"); ones = 0; end
            else begin
                ones = b ? ones + 1 : 0; cur = {b, cur[7:1]}; n++;
                if (n % 8 == 0) begin if (n == 8) begin if (cur != 8'h80) wrong("SYNC"); end else rx.push_back(cur); end
            end
            // the next bit's middle: half a bit after an edge, or a bit from here
            fork begin fork begin @(dp or dm); #(bit_ns / 2.0); end #(bit_ns * 1.02); join_any disable fork; end join
        end
        if (n % 8 != 0) wrong($sformatf("a packet of %0d bits", n));
        while (!j && attached) @(dp or dm or attached);
        quiet_since = $realtime;
    endtask

    task automatic mark();                  // a frame starts
        if (last_mark != 0 && ($realtime - last_mark < 0.98e6 || $realtime - last_mark > 1.09e6))
            wrong($sformatf("%0.1f us from frame to frame", ($realtime - last_mark) / 1000.0));
        last_mark = $realtime; frames++;
    endtask

    task automatic transmit(byte unsigned b [$]);
        logic level = 0; int ones = 0; byte unsigned cur;
        #(real'(turn) / 10.0 * bit_ns);
        if (!j) wrong("the host drives the bus when the device answers");
        oe = 1;
        for (int i = -1; i < b.size(); i++) begin
            cur = i < 0 ? 8'h80 : b[i];
            for (int n = 0; n < 8; n++) begin
                if (!cur[n]) begin level = !level; ones = 0; end else ones++;
                {dp_o, dm_o} = (level ^ full) ? 2'b10 : 2'b01; #(bit_ns);
                if (ones == 6) begin level = !level; ones = 0; {dp_o, dm_o} = (level ^ full) ? 2'b10 : 2'b01; #(bit_ns); end
            end
        end
        {dp_o, dm_o} = 2'b00; #(bit_ns * 2.0);
        {dp_o, dm_o} = full ? 2'b10 : 2'b01; quiet_since = $realtime; #(bit_ns);
        oe = 0;
    endtask
    task automatic handshake(byte unsigned pid); byte unsigned b [$]; b.push_back(pid); transmit(b); endtask

    // data, and the host's ACK: it has to begin within 7.5 bits, or a device may give up at 16
    int n_data = 0;
    task automatic data(logic tog, byte unsigned d [$], output logic acked);
        byte unsigned b [$]; logic [15:0] c; realtime end_at; logic spoiled;
        b.push_back(tog ? 8'h4B : 8'hC3); foreach (d[i]) b.push_back(d[i]);
        c = crc16(b, 1); n_data++; spoiled = spoil_every != 0 && n_data % spoil_every == 0;
        b.push_back(c[7:0] ^ 8'(spoiled)); b.push_back(c[15:8]);
        transmit(b); end_at = quiet_since; acked = 0;
        if (spoiled) return;                                   // an ACK to that would show up as a packet out of place
        fork begin fork while (!k) @(dp or dm); #(bit_ns * 18.0); join_any disable fork; end join
        if (!k) begin wrong("no ACK"); return; end
        if ($realtime - end_at > 7.5 * bit_ns) wrong($sformatf("ACK after %0.1f bits", ($realtime - end_at) / bit_ns));
        receive(); acked = rx.size() == 1 && rx[0] == 8'hD2;
        if (!acked) wrong("not an ACK");
    endtask

    // ---- descriptors
    byte unsigned dev [18] = '{18, 1, 8'h00, 8'h02, 0, 0, 0, 8, 8'hED, 8'hFE, 1, 0, 1, 0, 1, 2, 3, 1};
    byte unsigned cfg [$];
    function automatic void interface_(byte unsigned number, sub, protocol, ep, report_len);
        byte unsigned b [$] = '{9, 4, number, 0, 1, 3, sub, protocol, 0,  9, 8'h21, 8'h11, 1, 0, 1, 8'h22, report_len, 0,
                                7, 5, ep | 8'h80, 3, 8, 0, full ? 8'd1 : 8'd10};
        foreach (b[i]) cfg.push_back(b[i]);
    endfunction
    function automatic void describe();
        cfg = '{9, 2, 0, 0, 1, 1, 0, 8'hA0, 250};
        case (kind)
            0: begin interface_(0, 1, 1, 1, 63); keyboard_if = 0; end
            1: begin interface_(0, 1, 1, 1, 63); interface_(1, 0, 0, 2, 150); interface_(2, 0, 0, 3, 34); keyboard_if = 0; end
            2: begin interface_(0, 0, 0, 3, 34); interface_(1, 1, 1, 1, 63); interface_(2, 0, 0, 2, 150); keyboard_if = 1; end
            5: begin interface_(0, 1, 1, 1, 63); cfg.push_back(30); for (int i = 0; i < 29; i++) cfg.push_back(8'hFF); keyboard_if = 0; end
            3: begin interface_(0, 1, 2, 1, 50); keyboard_if = 0; end
            default: begin cfg.push_back(9); cfg.push_back(4); cfg.push_back(0); cfg.push_back(0); cfg.push_back(2); cfg.push_back(8);
                           cfg.push_back(6); cfg.push_back(80); cfg.push_back(0); end
        endcase
        cfg[2] = 8'(cfg.size()); cfg[4] = kind == 1 || kind == 2 ? 3 : 1;
    endfunction

    // ---- the device
    byte unsigned rq [8], answer [$];
    logic       stall = 0, ended = 0;       // ended: the last packet was a short one, the host has to know
    int         n_control = 0, frame_number = -1;

    task automatic setup();
        int want;
        setups++; stall = 0; ended = 0; answer.delete(); c_toggle = 1; want = {24'd0, rq[6]} | {16'd0, rq[7], 8'd0};
        case ({rq[0], rq[1]})
            16'h8006: case (rq[3])
                1: foreach (dev[i]) if (i < want) answer.push_back(i == 7 ? 8'(mps) : dev[i]);
                2: begin describe(); foreach (cfg[i]) if (i < want) answer.push_back(cfg[i]); end
                default: stall = 1;
            endcase
            16'h0005: next_address = rq[2][6:0];
            16'h0009: begin configured = rq[2] == 1; toggle = 0; if (!configured) wrong("SET_CONFIGURATION of another value"); end
            16'h210B: begin boot = {rq[3], rq[2]} == 0; if (rq[4] != keyboard_if) wrong("SET_PROTOCOL for the wrong interface"); end
            16'h210A: if (rq[4] != keyboard_if) wrong("SET_IDLE for the wrong interface"); else stall = 1;    // many refuse it
            16'h2109: if (rq[4] != keyboard_if || rq[3] != 2 || want != 1) wrong("SET_REPORT");
            default: begin wrong($sformatf("request %02x %02x", rq[0], rq[1])); stall = 1; end
        endcase
    endtask

    task automatic in_token(int ep);
        byte unsigned d [$]; logic acked;
        if (ep == 0) begin
            n_control++;
            if (nak_every != 0 && n_control % nak_every == 0) begin naks++; handshake(8'h5A); return; end
            if (stall) begin handshake(8'h1E); return; end
            if (ended) begin wrong("asked for more after a short packet"); handshake(8'h5A); return; end
            for (int i = 0; i < mps && i < answer.size(); i++) d.push_back(answer[i]);
            data(c_toggle, d, acked);
            if (acked) begin
                foreach (d[i]) void'(answer.pop_front());
                c_toggle = !c_toggle; ended = rq[0][7] && d.size() < mps; if (rq[0][7] == 0) address = next_address;
            end
        end else begin
            polls++;
            if (!configured) wrong("a poll before the configuration");
            if (ep != 1) wrong("a poll of another endpoint");
            if (reports.size() == 0) begin handshake(8'h5A); return; end
            for (int i = 0; i < (kind == 3 ? 4 : 8); i++) d.push_back(reports[0][8 * i +: 8]);
            data(toggle, d, acked);
            if (acked && lose_ack > 0) lose_ack--;
            else if (acked) begin toggle = !toggle; void'(reports.pop_front()); sent++; end
        end
    endtask

    initial forever begin : life
        logic [10:0] t; byte unsigned pid;
        receive();
        if (rx.size() == 0 || !attached) continue;
        pid = rx[0];
        if (pid[3:0] != ~pid[7:4]) wrong("PID");
        if (rx.size() != 3) begin wrong($sformatf("PID %02x with %0d bytes where a token belongs", pid, rx.size())); continue; end
        t = {rx[2][2:0], rx[1]};
        if (rx[2][7:3] != crc5(t)) wrong("a token's CRC");
        if (pid == 8'hA5) begin
            if (!full) wrong("SOF at low speed");
            mark();
            if (frame_number >= 0 && t != 11'(frame_number + 1) && resets != 0 && last_reset == resets) wrong("the frame's number");
            frame_number = int'(t); last_reset = resets; continue;
        end
        if (t[6:0] != address) begin wrong($sformatf("address %0d, ours is %0d", t[6:0], address)); continue; end
        case (pid)
            8'h2D: begin
                receive();
                if (rx.size() != 11 || rx[0] != 8'hC3 || crc16(rx[0:8], 1) != {rx[10], rx[9]}) wrong("SETUP's data");
                else begin for (int i = 0; i < 8; i++) rq[i] = rx[1 + i]; setup(); handshake(8'hD2); end
            end
            8'hE1: begin
                receive();
                if (rx.size() < 3 || crc16(rx[0:rx.size() - 3], 1) != {rx[rx.size() - 1], rx[rx.size() - 2]}) wrong("OUT's data");
                else begin
                    if (rx.size() == 4 && rq[1] == 9 && rq[0] == 8'h21) begin leds = rx[1]; led_writes++; end
                    handshake(8'hD2);
                end
            end
            8'h69: in_token(int'(t[10:7]));
            default: wrong($sformatf("PID %02x", pid));
        endcase
    end
    // 3 ms without anything: a device goes to sleep
    always #0.5e6 if (attached && configured && last_mark != 0 && $realtime - last_mark > 3.0e6) begin wrong("asleep"); last_mark = 0; end
endmodule
