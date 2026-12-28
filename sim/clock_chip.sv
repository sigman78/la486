// The MCP7940N clock chip as far as the BIOS uses it: address DEh, the registers 0-6 and a pointer that counts. It answers on the
// real wires (open drain, with the board's pull-ups). The time stands still, only OSCRUN follows the run bit.
//   +chip=HEX   registers 0-6, two digits each, seconds first. Without it nobody answers.
`timescale 1ns/1ps
module clock_chip (inout wire scl, inout wire sda);
    logic [55:0] start;
    logic [7:0]  r [0:31];
    logic        there = 1'b0, low = 1'b0;
    assign sda = low ? 1'b0 : 1'bz;
    initial begin
        for (int i = 0; i < 32; i++) r[i] = 8'h00;
        if ($value$plusargs("chip=%h", start)) begin there = 1'b1; for (int i = 0; i < 7; i++) r[i] = start[8 * (6 - i) +: 8]; end
    end
    wire logic c = scl !== 1'b0, d = sda !== 1'b0;
    int          n = 0;                                 // bits since START
    logic        active = 1'b0, reading = 1'b0, first = 1'b0, pointer = 1'b0;
    logic [7:0]  s = 8'h00, at = 8'h00;
    realtime     c_up = 0;
    int          too_fast = 0;
    function automatic logic [7:0] value(input logic [7:0] a);
        value = r[a[4:0]];
        if (a == 8'h03) value[5] = r[0][7];
    endfunction
    always @(negedge d) if (c && c_up > 0 && $realtime - c_up > 100) begin active = there; n = 0; first = 1'b1; reading = 1'b0; low = 1'b0; end
    always @(posedge d) if (c && c_up > 0 && $realtime - c_up > 100) begin active = 1'b0; low = 1'b0; end
    always @(posedge c) begin
        c_up = $realtime;
        if (active) begin
            n++;
            if (n <= 8) s = {s[6:0], d};
            else if (reading && !first && d) active = 1'b0;             // enough
        end
    end
    always @(negedge c) begin
        if (c_up > 0 && $realtime - c_up < 600) too_fast++;             // 400 kHz: high for 600 ns
        low = 1'b0;
        if (active && n == 8) begin
            if (first) begin if (s[7:1] == 7'h6F) begin low = 1'b1; reading = s[0]; end else active = 1'b0; end
            else if (!reading) begin
                low = 1'b1;
                if (pointer) begin at = s; pointer = 1'b0; end else begin r[at[4:0]] = s; at = at + 8'd1; end
            end
        end else if (active && n == 9) begin
            n = 0;
            if (first) begin first = 1'b0; pointer = !reading; end else if (reading) at = at + 8'd1;
        end
        if (active && reading && !first && n < 8) low = !value(at)[7 - n];
    end
    final if (there) $display("[clock] registers %02x %02x %02x %02x %02x %02x %02x, %0d clocks too fast", r[0], r[1], r[2], value(8'd3), r[4], r[5], r[6], too_fast);
endmodule
