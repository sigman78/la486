// Simulation of rtl/test/video_test.sv: each mode for a few frames, seen by the monitor model.
`timescale 1ns/1ps
module video_test_tb;
    logic clk_25mhz = 1'b0;
    always #20 clk_25mhz = !clk_25mhz;
    logic [3:0] sw = 4'b0000; logic [7:0] led; logic [3:0] gpdi_dp; wire gpdi_sda, gpdi_scl; logic ftdi_txd = 1'b1, ftdi_rxd, wifi_gpio0; logic [3:0] audio_l, audio_r;
    initial if ($test$plusargs("hdmi")) begin sw[1] = 1'b1; monitor.sound_to("sound.raw"); end
    video_test dut (.*);
    dvi_monitor monitor (.tmds(gpdi_dp), .on(1'b1));
    localparam real BIT = 1.0e9 / 115_200.0;
    initial begin
        #1.0e5;
        for (int m = 0; m < 6; m++) begin
            ftdi_txd = 1'b0; #(BIT);
            for (int i = 0; i < 8; i++) begin ftdi_txd = 1'((8'h30 + m) >> i); #(BIT); end
            ftdi_txd = 1'b1;
            #55.0e6 $display("[tb] mode %0d (%0d): %s, %0d broken symbols; %0d samples, %0d sound errors", m, dut.mode, monitor.format, monitor.bad_symbols, monitor.samples, monitor.sound_errors);
            monitor.save($sformatf("mode_%0d.ppm", m));
        end
        $finish;
    end
endmodule
