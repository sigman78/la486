// Random lines through rtl/mem/line_port.sv into the SDRAM model, on clocks of unrelated speed: every read must return
// what the writes before it left, in order, and the SDRAM's timing rules must hold. It also says how long reads take.
//   +seed=N, +lines=N;  -GPC_PERIOD (ns)
`timescale 1ns/1ps
module line_port_tb;
    parameter real PC_PERIOD = 25.0;
    logic clk = 0, rst = 1, ready;
    always #(PC_PERIOD / 2.0) clk = !clk;

    logic [27:0] app_addr = '0;
    logic [2:0] app_cmd = '0;
    logic app_en = 0, app_rdy, app_wdf_wren = 0, app_wdf_rdy, app_rd_data_valid;
    logic [127:0] app_wdf_data = '0, app_rd_data;
    logic [15:0] app_wdf_mask = '0;
    la486_memory memory (.*);

    // Lines that share rows and banks, at both ends of each of the three regions
    localparam int PLACES = 96;
    logic [23:0] place[PLACES];
    logic [127:0] model[PLACES];
    typedef struct { int at; logic [127:0] data; realtime asked; } read_t;
    read_t expected[$];
    int left = 16_000, reads = 0, writes = 0, errors = 0, at, seed, quiet = 0;
    int by_wait[4] = '{default: 0};
    realtime sum = 0, longest = 0, shortest = 1e9, waited;
    logic lone;  // one read at a time, to measure
    logic running = 0;

    initial begin
        void'($value$plusargs("lines=%d", left));
        if ($value$plusargs("seed=%d", seed)) void'($urandom(seed));
        for (int i = 0; i < PLACES; i++) begin
            automatic bit again = 1;
            while (again) begin
                automatic int row = $urandom_range(0, 3) * 64 + $urandom_range(0, 15);
                place[i] = i % 4 == 0 ? 24'(row) : i % 4 == 1 ? 24'(30 << 16) - 24'(1 + row) :
                           i % 4 == 2 ? 24'h800000 + (i % 8 < 4 ? 24'(row) : 24'h1BFFF - 24'(row)) :
                                        24'h900000 + (i % 8 < 4 ? 24'(row) : 24'h3FFF - 24'(row));
                again = 0;
                for (int j = 0; j < i; j++) again |= place[j] == place[i];
            end
            model[i] = '0;
        end
        repeat (8) @(posedge clk);
        rst <= 0;
        wait (ready);
        running = 1;
        wait (left == 0 && expected.size() == 0 && !app_en);
        repeat (300) @(posedge clk);
        for (int i = 0; i < PLACES; i++) if (memory.peek_line(28'(place[i])) != model[i]) begin
            errors++;
            $display("line %h holds %h, not %h", place[i], memory.peek_line(28'(place[i])), model[i]);
        end
        $display("%0d writes, %0d reads, a read alone takes %0.0f to %0.0f ns, %0.0f on average", writes, reads, shortest, longest,
                 sum / by_wait[0]);
        $display("%s: %0d wrong lines, %0d errors of the SDRAM model", errors + int'(memory.errors) == 0 ? "PASS" : "FAIL", errors,
                 memory.errors);
        $finish;
    end

    always @(posedge clk) if (running) begin
        if (app_en && app_rdy) begin
            if (app_cmd == 3'b001) begin
                expected.push_back('{at, model[at], $realtime});
                lone = expected.size() == 1 && quiet > 40;
            end else begin
                for (int b = 0; b < 16; b++) if (!app_wdf_mask[b]) model[at][8*b +: 8] = app_wdf_data[8*b +: 8];
                writes++;
                lone = 0;
            end
        end
        quiet = app_en || expected.size() != 0 ? 0 : quiet + 1;
        if (app_rd_data_valid) begin
            automatic read_t want;
            reads++;
            if (expected.size() == 0) errors++;
            else begin
                want = expected.pop_front();
                if (want.data != app_rd_data) begin
                    errors++;
                    if (errors < 10) $display("%0t: line %h reads %h, not %h", $time, place[want.at], app_rd_data, want.data);
                end
                waited = $realtime - want.asked;
                if (lone && expected.size() == 0) begin
                    by_wait[0]++;
                    sum += waited;
                    if (waited > longest) longest = waited;
                    if (waited < shortest) shortest = waited;
                end
            end
        end
        // The next request: crowded and quiet stretches take turns
        if (!app_en || app_rdy) begin
            automatic logic write = $urandom_range(0, 2) == 0;
            automatic logic go = left != 0 && expected.size() < 60 &&
                                 (left[8] ? $urandom_range(0, 5) != 0 : quiet > 41 && $urandom_range(0, 20) == 0);
            app_en       <= go;
            app_wdf_wren <= go && write;
            app_cmd      <= write ? 3'b000 : 3'b001;
            app_wdf_data <= {$urandom, $urandom, $urandom, $urandom};
            case ($urandom_range(0, 3))
                0: app_wdf_mask <= '0;
                1: app_wdf_mask <= 16'($urandom);
                2: app_wdf_mask <= ~(16'hF << 4 * $urandom_range(0, 3));
                3: app_wdf_mask <= ~(16'h1 << $urandom_range(0, 15)) | 16'($urandom_range(0, 9) == 0 ? 16'hFFFF : 0);
            endcase
            if (go) begin
                automatic int n = $urandom_range(0, 2) == 0 ? $urandom_range(0, PLACES - 1) : (at + 4) % PLACES;
                at = n;
                app_addr <= {1'b0, place[n], 3'b000};
                left--;
            end
        end
    end
    initial begin #400ms; $display("FAIL: timeout"); $finish; end
endmodule
