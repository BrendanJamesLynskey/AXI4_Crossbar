// Brendan Lynskey 2025
// WLAST vs AWLEN handling in axi_xbar_top.  A well-behaved slave on slave 0 (always ready,
// OKAY after the last beat).  Three bursts of AWLEN=3 (4 beats):
//   1. correct WLAST      -> OKAY, slave sees 4 beats, WLAST on beat 4
//   2. WLAST on beat 2    -> master burst ends; fabric pads the slave to 4 beats; B = SLVERR
//   3. WLAST missing on 4 -> fabric ends the slave burst at beat 4, swallows beats until WLAST; B = SLVERR
// The protocol checker on the slave port must report nothing: the slave always sees a legal burst.
`timescale 1ns/1ps
module tb_axi_wlast_check;
    import axi_xbar_pkg::*;
    logic clk = 0, srst = 1; always #5 clk = ~clk;
    logic [N_MASTERS-1:0] m_awvalid='0, m_awready, m_wvalid='0, m_wready, m_bvalid, m_bready='1, m_arvalid='0, m_arready, m_rvalid, m_rready='1, m_wlast='0, m_rlast;
    logic [N_MASTERS*ID_W-1:0] m_awid_flat='0, m_bid_flat, m_arid_flat='0, m_rid_flat;
    logic [N_MASTERS*ADDR_W-1:0] m_awaddr_flat='0, m_araddr_flat='0;
    logic [N_MASTERS*8-1:0] m_awlen_flat='0, m_arlen_flat='0;
    logic [N_MASTERS*3-1:0] m_awsize_flat={3'd2,3'd2}, m_arsize_flat={3'd2,3'd2};
    logic [N_MASTERS*2-1:0] m_awburst_flat={2'd1,2'd1}, m_arburst_flat={2'd1,2'd1}, m_bresp_flat, m_rresp_flat;
    logic [N_MASTERS*DATA_W-1:0] m_wdata_flat='0, m_rdata_flat;
    logic [N_MASTERS*STRB_W-1:0] m_wstrb_flat='1;
    logic [N_SLAVES-1:0] s_awvalid, s_awready='1, s_wvalid, s_wready='1, s_bvalid='0, s_bready, s_arvalid, s_arready='1, s_rvalid='0, s_rready, s_wlast, s_rlast='0;
    logic [N_SLAVES*SID_W-1:0] s_awid_flat, s_arid_flat, s_bid_flat='0, s_rid_flat='0;
    logic [N_SLAVES*ADDR_W-1:0] s_awaddr_flat, s_araddr_flat;
    logic [N_SLAVES*8-1:0] s_awlen_flat, s_arlen_flat;
    logic [N_SLAVES*3-1:0] s_awsize_flat, s_arsize_flat;
    logic [N_SLAVES*2-1:0] s_awburst_flat, s_arburst_flat, s_bresp_flat='0, s_rresp_flat='0;
    logic [N_SLAVES*DATA_W-1:0] s_wdata_flat, s_rdata_flat='0;
    logic [N_SLAVES*STRB_W-1:0] s_wstrb_flat;

    axi_xbar_top dut (.*);

    // slave 0: counts beats, answers each burst after WLAST
    int sbeats = 0, sbursts = 0, last_beat = 0, nonzero_strb_pad = 0;
    logic [SID_W-1:0] bid_q;
    always @(posedge clk) begin
        if (srst) begin s_bvalid[0] <= 0; sbeats = 0; end
        else begin
            if (s_awvalid[0] && s_awready[0]) bid_q <= s_awid_flat[0+:SID_W];
            if (s_wvalid[0] && s_wready[0]) begin
                sbeats++;
                if (s_wlast[0]) begin last_beat = sbeats; sbeats = 0; sbursts++; s_bvalid[0] <= 1; s_bid_flat[0+:SID_W] <= bid_q; end
            end
            if (s_bvalid[0] && s_bready[0]) s_bvalid[0] <= 0;
        end
    end

    axi_protocol_checker #(.AW_PW(SID_W+ADDR_W+8), .W_PW(DATA_W+STRB_W+1), .B_PW(SID_W+2), .AR_PW(1), .R_PW(1), .NAME("slave"), .IDX(0)) chk (
        .clk, .rst(srst),
        .awvalid(s_awvalid[0]), .awready(s_awready[0]), .awpayload({s_awid_flat[0+:SID_W], s_awaddr_flat[0+:ADDR_W], s_awlen_flat[0+:8]}), .awlen(s_awlen_flat[0+:8]),
        .wvalid(s_wvalid[0]), .wready(s_wready[0]), .wpayload({s_wdata_flat[0+:DATA_W], s_wstrb_flat[0+:STRB_W], s_wlast[0]}), .wlast(s_wlast[0]),
        .bvalid(s_bvalid[0]), .bready(s_bready[0]), .bpayload({s_bid_flat[0+:SID_W], s_bresp_flat[0+:2]}),
        .arvalid(1'b0), .arready(1'b0), .arpayload(1'b0), .arlen(8'd0), .rvalid(1'b0), .rready(1'b0), .rpayload(1'b0), .rlast(1'b0));

    int fails = 0, checks = 0;
    task automatic result(input string n, input bit ok, input string d);
        $display("%s %s %s", ok ? "[PASS]" : "[FAIL]", n, d); if (!ok) fails++; checks++;
    endtask

    // one burst from master 0: nbeats beats, WLAST on beat `lastat` (0 = never)
    task automatic burst(input int nbeats, input int lastat, output logic [1:0] resp);
        int i;
        @(posedge clk); #1;
        m_awvalid[0] = 1; m_awaddr_flat[31:0] = 32'h100; m_awlen_flat[7:0] = 8'd3; m_awid_flat[3:0] = 4'd1;
        do @(posedge clk); while (!m_awready[0]);
        #1 m_awvalid[0] = 0;
        for (i = 1; i <= nbeats; i++) begin
            m_wvalid[0] = 1; m_wdata_flat[31:0] = i; m_wlast[0] = (i == lastat);
            do @(posedge clk); while (!m_wready[0]);
            #1;
        end
        m_wvalid[0] = 0; m_wlast[0] = 0;
        do @(posedge clk); while (!m_bvalid[0]);
        resp = m_bresp_flat[1:0];
        #1;
    endtask

    logic [1:0] r;
    initial begin
        repeat (3) @(posedge clk); srst = 0; repeat (2) @(posedge clk);
        burst(4, 4, r);
        result("wlast_correct_okay", r == RESP_OKAY && last_beat == 4, $sformatf("bresp=%0d slave beats=%0d", r, last_beat));
        burst(2, 2, r);
        result("wlast_early_slverr_and_slave_padded", r == RESP_SLVERR && last_beat == 4, $sformatf("bresp=%0d slave beats=%0d", r, last_beat));
        burst(6, 6, r);
        result("wlast_late_slverr_and_slave_ended", r == RESP_SLVERR && last_beat == 4, $sformatf("bresp=%0d slave beats=%0d", r, last_beat));
        burst(4, 4, r);
        result("recovers_after_error", r == RESP_OKAY && last_beat == 4, $sformatf("bresp=%0d", r));
        result("slave_port_protocol_clean", chk.errors == 0, $sformatf("errors=%0d", chk.errors));
        $display("=== WLAST check: %0d/%0d passed ===", checks - fails, checks);
        $finish;
    end
    initial begin #200000; $display("[FAIL] TIMEOUT"); $finish; end
endmodule
