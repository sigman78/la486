// open486's USB host at 48 MHz (patches/, usb_ports.v) against sim/usb_device.sv. One scenario per run:
//   +kind=0..5 +low +mps=8|16|32|64 +ppm=N +turn=TENTHS +nak=N +spoil=N
`timescale 1ns/1ps
module usb_tb;
    logic clk = 0, rst_n = 0;
    always #(1000.0 / 96.0) clk = !clk;

    int   kind = 0, mps = 64, ppm = 0, turn = 25, nak = 0, spoil = 0;
    logic attached = 0, full = 1;
    logic d_oe, d_dp, d_dm;
    wire  dp, dm, dp2, dm2;
    wire  h_oe = ports.h1.oe;
    // a pull-up on one line, the host's pull-downs on both
    assign dp = h_oe ? 1'bz : d_oe ? d_dp : attached && full;
    assign dm = h_oe ? 1'bz : d_oe ? d_dm : attached && !full;
    usb_device device (.dp, .dm, .oe(d_oe), .dp_o(d_dp), .dm_o(d_dm), .attached, .full, .kind, .mps, .ppm, .turn);

    logic [2:0] leds = 3'b000;              // { caps, num, scroll }
    logic [1:0] typ1, typ2;
    logic       conerr, k_rep, k_on, m_rep, m_on;
    logic [7:0] k_mod, k_1, k_2, k_3, k_4, m_btn, m_dx, m_dy;
    usb_ports #(.CLK_MS(48_000)) ports (
        .usbclk(clk), .usbrst_n(rst_n), .usb1_dp(dp), .usb1_dm(dm), .usb2_dp(dp2), .usb2_dm(dm2), .leds,
        .typ1, .typ2, .conerr1(conerr), .conerr2(), .k_rep, .k_on, .k_mod, .k_1, .k_2, .k_3, .k_4,
        .m_rep, .m_on, .m_btn, .m_dx, .m_dy, .pad(), .dbg_wd(), .dbg_diag(), .dbg_conn()
    );

    int errors = 0, got = 0;
    task automatic check(logic ok, string what); if (!ok) begin errors++; $display("FAIL: %s", what); end endtask
    logic [63:0] expected [$], e;
    always @(posedge clk) if (k_rep || m_rep) begin
        got++;
        if (expected.size() == 0) check(0, "a report that nobody sent");
        else begin
            e = expected.pop_front();
            if (k_rep) check({k_4, k_3, k_2, k_1, k_mod} == {e[47:16], e[7:0]}, $sformatf("report %0d: %02x %02x %02x %02x %02x", got, k_mod, k_1, k_2, k_3, k_4));
            else check({m_dy, m_dx, m_btn} == e[23:0], $sformatf("report %0d: %02x %02x %02x", got, m_btn, m_dx, m_dy));
        end
    end
    task automatic send(logic [63:0] r); device.reports.push_back(r); expected.push_back(r); endtask
    task automatic ready(string when_, int limit);
        int ms = 0;
        while (typ1 == 0 && !conerr && ms < limit) begin #1.0e6; ms++; end
        $display("%s: type %0d after %0d ms, %0d requests, %0d frames", when_, typ1, ms, device.setups, device.frames);
    endtask

    initial begin
        void'($value$plusargs("kind=%d", kind)); void'($value$plusargs("mps=%d", mps)); void'($value$plusargs("ppm=%d", ppm));
        void'($value$plusargs("turn=%d", turn)); void'($value$plusargs("nak=%d", nak)); void'($value$plusargs("spoil=%d", spoil));
        full = !$test$plusargs("low"); device.nak_every = nak; device.spoil_every = spoil;
        #1000 rst_n = 1; #1.0e6 attached = 1;
        ready("plugged in", 1500);
        if (kind == 4) check(typ1 == 0 && conerr && device.polls == 0, "a memory stick is not refused");
        else begin
            check(typ1 == (kind == 3 ? 2 : 1), "the type"); check(!conerr, "conerr"); check(device.boot, "no boot protocol");
            for (int i = 0; i < 40; i++) begin
                send({$urandom, $urandom}); if (i == 5) device.lose_ack = 1;
                if (i % 4 == 0) #(real'($urandom_range(20, 1)) * 1.0e6);
            end
            // bits that need stuffing
            send(64'hFFFF_FFFF_FFFF_FFFF); send(64'h0000_0000_0000_0000); send(64'h7F7E_3FFC_FFFF_FE01);
            for (int i = 0; i < 700 && expected.size() != 0; i++) #1.0e6;
            check(expected.size() == 0 && got == 43, $sformatf("%0d reports, %0d missing", got, expected.size()));
            if (kind != 3) begin
                #30.0e6 check(device.leds == 8'h00, "LEDs at the start");
                leds = 3'b100; #60.0e6 check(device.leds == 8'h02, "caps lock's LED");
                leds = 3'b010; #60.0e6 check(device.leds == 8'h01, "num lock's LED");
            end
            // another device, plugged in later
            attached = 0; #5.0e6 check(typ1 == 0 && !k_on && !m_on, "unplugged");
            #50.0e6 attached = 1; ready("plugged in again", 1500);
            check(typ1 == (kind == 3 ? 2 : 1), "the type, second time");
            send(64'h0000_0000_0004_0002); #40.0e6 check(expected.size() == 0, "a report after that");
        end
        check(device.errors == 0, $sformatf("%0d complaints of the device", device.errors));
        $display("%0d reports, %0d polls, %0d NAKs, LEDs set %0d times", got, device.polls, device.naks, device.led_writes);
        $display("RESULT: %s", errors == 0 ? "PASS" : "FAIL"); $finish;
    end
endmodule
