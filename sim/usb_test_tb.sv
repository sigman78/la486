// Simulation of rtl/test/usb_test.sv with a model keyboard. What it writes on the serial port goes to usb_test.txt.
`timescale 1ns/1ps
module usb_test_tb;
    logic clk_25mhz = 1'b0;
    always #20 clk_25mhz = !clk_25mhz;
    logic ftdi_txd = 1'b1, ftdi_rxd, usb_fpga_pu_dp, usb_fpga_pu_dn, wifi_gpio0, d_oe, d_dp, d_dm, attached = 1'b0;
    logic [7:0] led; wire usb_fpga_bd_dp, usb_fpga_bd_dn;
    usb_test dut (.*);
    assign usb_fpga_bd_dp = dut.oe ? 1'bz : d_oe ? d_dp : attached;
    assign usb_fpga_bd_dn = dut.oe ? 1'bz : d_oe ? d_dm : 1'b0;
    usb_device device (.dp(usb_fpga_bd_dp), .dm(usb_fpga_bd_dn), .oe(d_oe), .dp_o(d_dp), .dm_o(d_dm), .attached, .full(1'b1), .kind(1), .mps(64), .ppm(1500), .turn(35));
    localparam real BIT = 1.0e9 / 921_600.0;
    int f; byte unsigned c;
    initial f = $fopen("usb_test.txt", "wb");
    always @(negedge ftdi_rxd) begin #(BIT * 1.5); for (int i = 0; i < 8; i++) begin c[i] = ftdi_rxd; #(BIT); end $fwrite(f, "%c", c); end
    initial begin
        #1.0e6 attached = 1'b1; #170.0e6 device.reports.push_back(64'h0000_0000_0004_0002); #20.0e6 attached = 1'b0; #5.0e6;
        $display("complaints of the device: %0d", device.errors); $fflush(f); $finish;
    end
endmodule
