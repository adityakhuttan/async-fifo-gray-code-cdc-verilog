`timescale 1ns/1ps
//------------------------------------------------------------------------------
// Self-checking testbench for async_fifo
// Tests:
//   1. Reset state (empty=1, full=0)
//   2. Directed: fill to full (extra writes ignored), drain to empty
//   3. Random traffic, balanced clocks (10 ns / 27 ns)
//   4. Random traffic, fast write / slow read  (FIFO runs near full)
//   5. Random traffic, slow write / fast read  (FIFO runs near empty)
//   6. Mid-operation reset, then random traffic again
// Checks: data order/integrity, no overflow, no underflow, final count match
//------------------------------------------------------------------------------
module tb_async_fifo;

    parameter DATA_W = 8;
    parameter ADDR_W = 4;
    localparam DEPTH = 1 << ADDR_W;

    reg                wclk = 0, rclk = 0;
    reg                wrst_n = 0, rrst_n = 0;
    reg                winc = 0, rinc = 0;
    reg  [DATA_W-1:0]  wdata = 0;
    wire [DATA_W-1:0]  rdata;
    wire               wfull, rempty;

    async_fifo #(.DATA_W(DATA_W), .ADDR_W(ADDR_W)) dut (
        .wclk(wclk), .wrst_n(wrst_n), .winc(winc), .wdata(wdata), .wfull(wfull),
        .rclk(rclk), .rrst_n(rrst_n), .rinc(rinc), .rdata(rdata), .rempty(rempty)
    );

    //--------------------------------------------------------------------------
    // Clocks (periods can be changed between phases)
    //--------------------------------------------------------------------------
    real wper = 10.0;
    real rper = 27.0;
    always #(wper/2.0) wclk = ~wclk;
    always #(rper/2.0) rclk = ~rclk;

    //--------------------------------------------------------------------------
    // Scoreboard
    //--------------------------------------------------------------------------
    reg [DATA_W-1:0] ref_mem [0:65535];
    integer wr_cnt  = 0;
    integer rd_cnt  = 0;
    integer errors  = 0;
    integer checked = 0;      // words compared
    integer max_occ = 0;      // highest occupancy seen

    // traffic probabilities (percent chance of winc / rinc each cycle)
    integer w_prob = 0;
    integer r_prob = 0;

    function integer rnd;
        input integer n;
        begin
            rnd = ($random & 32'h7fffffff) % n;
        end
    endfunction

    // drivers: update with non-blocking assignments so monitors see pre-edge values
    always @(posedge wclk) begin
        if (!wrst_n) begin
            winc <= 1'b0;
        end else begin
            winc  <= (rnd(100) < w_prob);
            wdata <= $random;
        end
    end

    always @(posedge rclk) begin
        if (!rrst_n) rinc <= 1'b0;
        else         rinc <= (rnd(100) < r_prob);
    end

    // write monitor: records accepted words and checks for overflow
    always @(posedge wclk) begin
        if (wrst_n) begin
            if (winc && !wfull) begin
                ref_mem[wr_cnt[15:0]] = wdata;
                wr_cnt = wr_cnt + 1;
            end
            if ((wr_cnt - rd_cnt) > max_occ) max_occ = wr_cnt - rd_cnt;
            if ((wr_cnt - rd_cnt) > DEPTH) begin
                errors = errors + 1;
                $display("[%0t] ERROR: OVERFLOW occupancy=%0d", $time, wr_cnt - rd_cnt);
            end
        end
    end

    // read monitor: checks data and underflow
    always @(posedge rclk) begin
        if (rrst_n) begin
            if (rinc && !rempty) begin
                if (rd_cnt >= wr_cnt) begin
                    errors = errors + 1;
                    $display("[%0t] ERROR: UNDERFLOW read #%0d but only %0d written",
                             $time, rd_cnt, wr_cnt);
                end else if (rdata !== ref_mem[rd_cnt[15:0]]) begin
                    errors = errors + 1;
                    $display("[%0t] ERROR: MISMATCH #%0d exp=%h got=%h",
                             $time, rd_cnt, ref_mem[rd_cnt[15:0]], rdata);
                end
                rd_cnt  = rd_cnt + 1;
                checked = checked + 1;
            end
        end
    end

    //--------------------------------------------------------------------------
    // Helper tasks
    //--------------------------------------------------------------------------
    task check;
        input cond;
        input [255:0] msg;
        begin
            if (!cond) begin
                errors = errors + 1;
                $display("[%0t] ERROR: %0s", $time, msg);
            end
        end
    endtask

    task do_reset;
        begin
            w_prob = 0; r_prob = 0;
            wrst_n = 0; rrst_n = 0;
            repeat (4) @(posedge wclk);
            repeat (4) @(posedge rclk);
            wr_cnt = 0; rd_cnt = 0;           // monitors are gated while in reset
            @(posedge wclk); #1 wrst_n = 1;
            @(posedge rclk); #1 rrst_n = 1;
            repeat (4) @(posedge rclk);
            repeat (4) @(posedge wclk);
        end
    endtask

    task fill_to_full;
        begin
            w_prob = 100; r_prob = 0;
            wait (wfull);
            repeat (10) @(posedge wclk);      // keep trying to write while full
            check(wfull, "wfull should stay asserted");
            check((wr_cnt - rd_cnt) == DEPTH, "FIFO should hold exactly DEPTH words when full");
        end
    endtask

    task drain_to_empty;
        begin
            w_prob = 0; r_prob = 100;
            repeat (3) @(posedge wclk);       // let last write settle
            wait (rempty);
            repeat (10) @(posedge rclk);      // keep trying to read while empty
            check(rempty, "rempty should stay asserted");
            check(wr_cnt == rd_cnt, "all written words must be read back");
        end
    endtask

    task random_phase;
        input integer wp;
        input integer rp;
        input integer cycles;
        begin
            w_prob = wp; r_prob = rp;
            repeat (cycles) @(posedge wclk);
            drain_to_empty;
        end
    endtask

    //--------------------------------------------------------------------------
    // Main sequence
    //--------------------------------------------------------------------------
    initial begin
        $display("=== async_fifo testbench start (DATA_W=%0d, DEPTH=%0d) ===", DATA_W, DEPTH);

        // 1. reset state
        do_reset;
        check(rempty === 1'b1, "rempty should be 1 after reset");
        check(wfull  === 1'b0, "wfull should be 0 after reset");

        // 2. directed fill / drain
        $display("[%0t] Test 2: directed fill/drain", $time);
        fill_to_full;
        drain_to_empty;
        fill_to_full;
        drain_to_empty;

        // 3. random, balanced
        $display("[%0t] Test 3: random, wclk=10ns rclk=27ns", $time);
        wper = 10.0; rper = 27.0;
        random_phase(50, 50, 5000);

        // 4. fast write, slow read
        $display("[%0t] Test 4: fast write / slow read", $time);
        wper = 7.0; rper = 31.0;
        random_phase(80, 80, 5000);

        // 5. slow write, fast read
        $display("[%0t] Test 5: slow write / fast read", $time);
        wper = 31.0; rper = 7.0;
        random_phase(80, 80, 3000);

        // 6. mid-operation reset
        $display("[%0t] Test 6: reset in the middle of traffic", $time);
        wper = 10.0; rper = 13.0;
        w_prob = 70; r_prob = 30;
        repeat (200) @(posedge wclk);
        do_reset;
        check(rempty === 1'b1, "rempty should be 1 after mid-op reset");
        check(wfull  === 1'b0, "wfull should be 0 after mid-op reset");
        random_phase(60, 60, 4000);

        // summary
        $display("-------------------------------------------------");
        $display("Words written : %0d", wr_cnt);
        $display("Words checked : %0d", checked);
        $display("Max occupancy : %0d / %0d", max_occ, DEPTH);
        $display("Errors        : %0d", errors);
        if (errors == 0 && checked > 0 && max_occ == DEPTH)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");
        $display("-------------------------------------------------");
        $finish;
    end

    // watchdog
    initial begin
        #50_000_000;
        $display("ERROR: simulation timeout");
        $finish;
    end

endmodule
