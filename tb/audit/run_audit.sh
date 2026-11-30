#!/bin/bash
# Run the audit handshake test (Icarus).  From the repo root: bash tb/audit/run_audit.sh
cd "$(dirname "$0")/../.."
iverilog -g2012 -o /tmp/xb_audit.vvp rtl/axi_xbar_pkg.sv rtl/axi_addr_decoder.sv rtl/axi_arbiter.sv rtl/axi_err_slave.sv rtl/axi_r_path.sv rtl/axi_w_path.sv rtl/axi_xbar_top.sv tb/audit/axi_chan_mon.sv tb/audit/tb_audit_xbar_handshake.sv && vvp /tmp/xb_audit.vvp | grep -v "^AR"
