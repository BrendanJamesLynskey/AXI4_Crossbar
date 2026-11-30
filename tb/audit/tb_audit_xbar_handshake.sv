// tb_audit_xbar_handshake.sv -- class 4: AXI VALID/payload stability through axi_xbar_top.
// Two masters request the same slave while the slave withholds READY.
`timescale 1ns/1ps
module tb_audit_xbar_handshake;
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

    axi_chan_mon #(.W(SID_W+ADDR_W+8), .NAME("slave0 AW")) mon_aw (.clk, .rst(srst), .valid(s_awvalid[0]), .ready(s_awready[0]), .payload({s_awid_flat[0+:SID_W], s_awaddr_flat[0+:ADDR_W], s_awlen_flat[0+:8]}));
    axi_chan_mon #(.W(SID_W+ADDR_W+8), .NAME("slave0 AR")) mon_ar (.clk, .rst(srst), .valid(s_arvalid[0]), .ready(s_arready[0]), .payload({s_arid_flat[0+:SID_W], s_araddr_flat[0+:ADDR_W], s_arlen_flat[0+:8]}));
    axi_chan_mon #(.W(DATA_W+STRB_W+1), .NAME("slave0 W")) mon_w (.clk, .rst(srst), .valid(s_wvalid[0]), .ready(s_wready[0]), .payload({s_wdata_flat[0+:DATA_W], s_wstrb_flat[0+:STRB_W], s_wlast[0]}));

    int aw_hs = 0, ar_hs = 0, fails = 0;
    always @(posedge clk) begin
        if (s_awvalid[0] && s_awready[0]) aw_hs++;
        if (s_arvalid[0] && s_arready[0]) ar_hs++;
    end

    task automatic result(input string n, input bit ok, input string d);
        $display("%s %s %s", ok ? "[PASS]" : "[FAIL]", n, d); if (!ok) fails++;
    endtask

    initial begin
        repeat (3) @(posedge clk); srst = 0; @(posedge clk);
        // --- write address: both masters target slave 0, slave withholds AWREADY for 6 cycles
        s_awready[0] = 0;
        m_awvalid = 2'b11; m_awaddr_flat = {32'h0000_0200, 32'h0000_0100};
        m_awid_flat = {4'd2, 4'd1};
        repeat (6) @(posedge clk);
        s_awready[0] = 1; @(posedge clk); #1;
        // masters keep awvalid until their own awready
        wait (m_awready[0] || m_awready[1]); @(posedge clk); #1;
        m_awvalid[0] = m_awready[0] ? 1'b0 : 1'b1; m_awvalid[1] = m_awready[1] ? 1'b0 : 1'b1;
        repeat (4) @(posedge clk);
        result("xbar_aw_stable_under_contention", mon_aw.drops == 0 && mon_aw.changes == 0,
               $sformatf("drops=%0d payload_changes=%0d", mon_aw.drops, mon_aw.changes));
        // --- read address. axi_r_path drives ar_lock from an always @* with no inputs, which Icarus never
        // evaluates (lock stays X); force the constant the RTL assigns so the arbiter behaves as in other simulators.
        force dut.u_r_path.ar_lock = 2'b00 | {(N_SLAVES+1){1'b0}};
        s_arready[0] = 0;
        m_arvalid = 2'b11; m_araddr_flat = {32'h0000_0240, 32'h0000_0140}; m_arid_flat = {4'd4, 4'd3};
        repeat (6) begin @(posedge clk); #1 $display("AR v=%b addr=%h m_arready=%b", s_arvalid[0], s_araddr_flat[31:0], m_arready); end
        result("xbar_ar_stable_under_contention", mon_ar.drops == 0 && mon_ar.changes == 0,
               $sformatf("drops=%0d payload_changes=%0d", mon_ar.drops, mon_ar.changes));
        // --- WLAST vs AWLEN: AWLEN=3 (4 beats) but WLAST on beat 1; a checking fabric would flag or ignore it
        release dut.u_r_path.ar_lock;
        srst = 1; m_arvalid = '0; repeat (2) @(posedge clk); srst = 0; @(posedge clk);
        s_awready = '1; m_awvalid = 2'b01; m_awaddr_flat = {32'h0, 32'h0000_0300}; m_awlen_flat = {8'd0, 8'd3}; m_awid_flat = 8'h01;
        @(posedge clk); #1 m_awvalid = 0;
        m_wvalid = 2'b01; m_wlast = 2'b01; @(posedge clk); #1 m_wvalid = 0; m_wlast = 0; @(posedge clk); #1;
        result("xbar_wlast_checked_against_awlen", dut.u_w_path.w_state_flat[1:0] != 2'b11,
               $sformatf("master0 write FSM state=%0d after WLAST on beat 1 of 4 (3=RESP, i.e. burst accepted as complete)", dut.u_w_path.w_state_flat[1:0]));
        $display("fails=%0d", fails); $finish;
    end
endmodule
