`timescale 1ns/1ps
//------------------------------------------------------------------------------
// Asynchronous FIFO with Gray-code pointer clock-domain crossing
//  - Independent write (wclk) and read (rclk) clocks
//  - Only Gray-coded pointers cross domains, through 2-FF synchronizers
//  - Pointers are ADDR_W+1 bits wide: the extra MSB distinguishes full from empty
//  - Depth = 2**ADDR_W
//------------------------------------------------------------------------------
module async_fifo #(
    parameter DATA_W = 8,
    parameter ADDR_W = 4
)(
    // write domain
    input                   wclk,
    input                   wrst_n,
    input                   winc,
    input      [DATA_W-1:0] wdata,
    output                  wfull,
    // read domain
    input                   rclk,
    input                   rrst_n,
    input                   rinc,
    output     [DATA_W-1:0] rdata,
    output                  rempty
);

    localparam DEPTH = 1 << ADDR_W;

    // storage (asynchronous read -> infers distributed RAM)
    reg [DATA_W-1:0] mem [0:DEPTH-1];

    // pointers
    reg [ADDR_W:0] wbin, wgray;      // write domain
    reg [ADDR_W:0] rbin, rgray;      // read domain

    // synchronizers (ASYNC_REG makes Vivado place the flops together)
    (* ASYNC_REG = "TRUE" *) reg [ADDR_W:0] wq1_rgray, wq2_rgray;  // rgray -> wclk
    (* ASYNC_REG = "TRUE" *) reg [ADDR_W:0] rq1_wgray, rq2_wgray;  // wgray -> rclk

    //--------------------------------------------------------------------------
    // Write side
    //--------------------------------------------------------------------------
    wire             wen      = winc & ~wfull;
    wire [ADDR_W:0]  wbin_nxt = wbin + {{ADDR_W{1'b0}}, wen};
    wire [ADDR_W:0]  wgray_nxt = (wbin_nxt >> 1) ^ wbin_nxt;

    // full: next write Gray pointer equals read pointer with top 2 bits inverted
    wire wfull_nxt = (wgray_nxt == {~wq2_rgray[ADDR_W:ADDR_W-1],
                                     wq2_rgray[ADDR_W-2:0]});
    reg  wfull_r;
    assign wfull = wfull_r;

    always @(posedge wclk or negedge wrst_n) begin
        if (!wrst_n) begin
            wbin    <= 0;
            wgray   <= 0;
            wfull_r <= 1'b0;
        end else begin
            wbin    <= wbin_nxt;
            wgray   <= wgray_nxt;
            wfull_r <= wfull_nxt;
        end
    end

    always @(posedge wclk) begin
        if (wen) mem[wbin[ADDR_W-1:0]] <= wdata;
    end

    // read Gray pointer synchronized into write domain
    always @(posedge wclk or negedge wrst_n) begin
        if (!wrst_n) {wq2_rgray, wq1_rgray} <= 0;
        else         {wq2_rgray, wq1_rgray} <= {wq1_rgray, rgray};
    end

    //--------------------------------------------------------------------------
    // Read side
    //--------------------------------------------------------------------------
    wire             ren      = rinc & ~rempty;
    wire [ADDR_W:0]  rbin_nxt = rbin + {{ADDR_W{1'b0}}, ren};
    wire [ADDR_W:0]  rgray_nxt = (rbin_nxt >> 1) ^ rbin_nxt;

    // empty: next read Gray pointer equals synchronized write Gray pointer
    wire rempty_nxt = (rgray_nxt == rq2_wgray);
    reg  rempty_r;
    assign rempty = rempty_r;

    always @(posedge rclk or negedge rrst_n) begin
        if (!rrst_n) begin
            rbin     <= 0;
            rgray    <= 0;
            rempty_r <= 1'b1;
        end else begin
            rbin     <= rbin_nxt;
            rgray    <= rgray_nxt;
            rempty_r <= rempty_nxt;
        end
    end

    assign rdata = mem[rbin[ADDR_W-1:0]];

    // write Gray pointer synchronized into read domain
    always @(posedge rclk or negedge rrst_n) begin
        if (!rrst_n) {rq2_wgray, rq1_wgray} <= 0;
        else         {rq2_wgray, rq1_wgray} <= {rq1_wgray, wgray};
    end

endmodule
