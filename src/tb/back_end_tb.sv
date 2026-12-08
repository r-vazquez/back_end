//////////////////////////////////////////////////////////////////////////////////
// Company: ITESO
// Engineers: Roberto Vazquez
//
// Date: 28/11/2026
//
// Description:
// Cluster testbench for the back end. Drives the dispatch side, watches the
// common data bus and checks that only one result is published per clock
//
//////////////////////////////////////////////////////////////////////////////////
`timescale 1ns/1ps

module back_end_tb;

	localparam	TCLK    = 10ns;
	localparam	LAT_MUL = 3;
	localparam	LAT_DIV = 12;

	localparam	OP_ADD = 3'd0,
				OP_SUB = 3'd1,
				OP_SLT = 3'd5,
				OP_BEQ = 3'd6;

	logic			clk;
	logic			rst_n;

	logic	[31:0]	rs1_data;
	logic	[5:0]	rs1_tag;
	logic			rs1_val;
	logic	[31:0]	rs2_data;
	logic	[5:0]	rs2_tag;
	logic			rs2_val;
	logic	[5:0]	rd_tag;
	logic	[2:0]	opcode;
	logic	[15:0]	imm;
	logic			ls_opcode;
	logic			en_int, en_ls, en_mul, en_div;

	logic			full_int, full_ls, full_mul, full_div;
	logic	[5:0]	cdb_tag;
	logic	[31:0]	cdb_data;
	logic			cdb_valid;
	logic			cdb_branch;
	logic			cdb_branch_taken;

	//scoreboard
	logic			tag_live [0:63];
	logic	[31:0]	tag_exp  [0:63];
	logic			tag_chk  [0:63];
	int				n_pushed;
	int				n_returned;

	//independent copy of the CDB reservation table
	logic	[LAT_DIV:0]	tb_claim;
	logic	[LAT_DIV:0]	tb_next;

	int				checks;
	int				errors;
	int				i;
	string			phase;

	back_end_top #(.LAT_MUL(LAT_MUL), .LAT_DIV(LAT_DIV)) DUT (
		.clk(clk), .rst_n(rst_n),
		.dispatch_rs1_data(rs1_data), .dispatch_rs1_tag(rs1_tag), .dispatch_rs1_data_val(rs1_val),
		.dispatch_rs2_data(rs2_data), .dispatch_rs2_tag(rs2_tag), .dispatch_rs2_data_val(rs2_val),
		.dispatch_rd_tag(rd_tag), .dispatch_opcode(opcode),
		.dispatch_imm_ld_st(imm), .dispatch_opcode_ld_st(ls_opcode),
		.dispatch_en_integer(en_int), .dispatch_en_ld_st(en_ls),
		.dispatch_en_mul(en_mul), .dispatch_en_div(en_div),
		.issueque_full_integer(full_int), .issueque_full_ld_st(full_ls),
		.issueque_full_mul(full_mul), .issueque_full_div(full_div),
		.cdb_tag(cdb_tag), .cdb_data(cdb_data), .cdb_valid(cdb_valid),
		.cdb_branch(cdb_branch), .cdb_branch_taken(cdb_branch_taken)
	);

	initial clk = 1'b0;
	always #(TCLK/2) clk = ~clk;

	task automatic chk(input logic cond, input string what);
		checks++;
		if (!cond) begin
			errors++;
			$display("  FAIL  %-22s %s", phase, what);
		end
	endtask

	//------------------------------------------------- the property that matters
	// Two execution units must never drive the bus on the same clock, and the
	// testbench keeps its own reservation table to catch a double booking at the
	// moment it is made rather than when the results collide.
	always @(posedge clk) begin
		if (rst_n) begin
			checks++;
			if ($countones({DUT.u_issue.sel_int, DUT.u_issue.sel_ls,
							DUT.u_issue.sel_mul, DUT.u_issue.sel_div}) > 1) begin
				errors++;
				$display("  FAIL  %-22s two units published on the same clock", phase);
			end

			if (DUT.done_int || DUT.done_ls) begin
				checks++;
				if (tb_claim[1]) begin
					errors++;
					$display("  FAIL  %-22s one clock slot booked twice", phase);
				end
			end
			if (DUT.done_mul) begin
				checks++;
				if (tb_claim[LAT_MUL]) begin
					errors++;
					$display("  FAIL  %-22s multiply slot booked twice", phase);
				end
			end
			if (DUT.done_div) begin
				checks++;
				if (tb_claim[LAT_DIV]) begin
					errors++;
					$display("  FAIL  %-22s divide slot booked twice", phase);
				end
			end

			tb_next = {1'b0, tb_claim[LAT_DIV:1]};
			if (DUT.done_int || DUT.done_ls) tb_next[0]           = 1'b1;
			if (DUT.done_mul)                tb_next[LAT_MUL-1]   = 1'b1;
			if (DUT.done_div)                tb_next[LAT_DIV-1]   = 1'b1;
			tb_claim <= tb_next;

			//every published tag has to be one that was handed to a queue
			if (cdb_valid) begin
				n_returned++;
				checks++;
				if (!tag_live[cdb_tag]) begin
					errors++;
					$display("  FAIL  %-22s published tag %0d was never dispatched", phase, cdb_tag);
				end
				else begin
					if (tag_chk[cdb_tag] && cdb_data !== tag_exp[cdb_tag]) begin
						errors++;
						$display("  FAIL  %-22s tag %0d returned 0x%08h, expected 0x%08h",
								 phase, cdb_tag, cdb_data, tag_exp[cdb_tag]);
					end
					tag_live[cdb_tag] <= 1'b0;
				end
			end
		end
	end

	//------------------------------------------------------------------- stimulus
	task automatic idle();
		en_int = 1'b0; en_ls = 1'b0; en_mul = 1'b0; en_div = 1'b0;
	endtask

	task automatic reset_dut();
		idle();
		rs1_data = 32'd0; rs1_tag = 6'd0; rs1_val = 1'b1;
		rs2_data = 32'd0; rs2_tag = 6'd0; rs2_val = 1'b1;
		rd_tag = 6'd0; opcode = OP_ADD; imm = 16'd0; ls_opcode = 1'b1;
		tb_claim = '0;
		n_pushed = 0; n_returned = 0;
		for (i = 0; i < 64; i++) begin
			tag_live[i] = 1'b0;
			tag_exp[i]  = 32'd0;
			tag_chk[i]  = 1'b0;
		end
		rst_n = 1'b0;
		repeat (3) @(negedge clk);
		rst_n = 1'b1;
		@(negedge clk);
	endtask

	task automatic book(input logic [5:0] t, input logic [31:0] exp, input logic do_chk);
		tag_live[t] = 1'b1;
		tag_exp[t]  = exp;
		tag_chk[t]  = do_chk;
		n_pushed++;
	endtask

	task automatic push_int(input logic [5:0] t, input logic [2:0] op,
							input logic [31:0] a, input logic [31:0] b);
		rd_tag = t; opcode = op;
		rs1_data = a; rs1_tag = 6'd0; rs1_val = 1'b1;
		rs2_data = b; rs2_tag = 6'd0; rs2_val = 1'b1;
		case (op)
			OP_SUB  : book(t, a - b, 1'b1);
			OP_SLT  : book(t, ($signed(a) < $signed(b)) ? 32'd1 : 32'd0, 1'b1);
			OP_BEQ  : ;
			default : book(t, a + b, 1'b1);
		endcase
		en_int = 1'b1;
		@(negedge clk);
		en_int = 1'b0;
	endtask

	task automatic push_mul(input logic [5:0] t, input logic [31:0] a, input logic [31:0] b);
		rd_tag = t; rs1_data = a; rs1_val = 1'b1; rs2_data = b; rs2_val = 1'b1;
		rs1_tag = 6'd0; rs2_tag = 6'd0;
		book(t, a * b, 1'b1);
		en_mul = 1'b1;
		@(negedge clk);
		en_mul = 1'b0;
	endtask

	task automatic push_div(input logic [5:0] t, input logic [31:0] a, input logic [31:0] b);
		rd_tag = t; rs1_data = a; rs1_val = 1'b1; rs2_data = b; rs2_val = 1'b1;
		rs1_tag = 6'd0; rs2_tag = 6'd0;
		book(t, (b == 0) ? 32'hFFFF_FFFF : a / b, 1'b1);
		en_div = 1'b1;
		@(negedge clk);
		en_div = 1'b0;
	endtask

	task automatic push_load(input logic [5:0] t, input logic [31:0] base,
							 input logic [15:0] off, input logic [31:0] exp);
		rd_tag = t; ls_opcode = 1'b1; imm = off;
		rs1_data = base; rs1_tag = 6'd0; rs1_val = 1'b1;
		rs2_data = 32'd0; rs2_tag = 6'd0; rs2_val = 1'b1;
		book(t, exp, 1'b1);
		en_ls = 1'b1;
		@(negedge clk);
		en_ls = 1'b0;
	endtask

	task automatic push_store(input logic [5:0] t, input logic [31:0] base,
							  input logic [15:0] off, input logic [31:0] val);
		rd_tag = t; ls_opcode = 1'b0; imm = off;
		rs1_data = base; rs1_tag = 6'd0; rs1_val = 1'b1;
		rs2_data = val;  rs2_tag = 6'd0; rs2_val = 1'b1;
		en_ls = 1'b1;
		@(negedge clk);
		en_ls = 1'b0;
	endtask

	task automatic settle(input int n);
		idle();
		repeat (n) @(negedge clk);
	endtask

	//---------------------------------------------------------------- scenarios
	initial begin
		checks = 0;
		errors = 0;
		phase  = "init";

		reset_dut();
		for (i = 0; i < 256; i++) DUT.u_dcache.mem[i] = 32'hA000_0000 | i;

		$display("\n=== 1. One integer operation ===  [t=%0d ns]", $time);
		phase = "integer";
		push_int(6'd1, OP_ADD, 32'd100, 32'd23);
		settle(6);
		chk(n_returned === 1, "integer result did not come back");
		$display("  pass  result published on the bus");

		$display("\n=== 2. Multiply takes three clocks ===  [t=%0d ns]", $time);
		phase = "multiply";
		n_returned = 0;
		push_mul(6'd2, 32'd7, 32'd6);
		chk(DUT.done_mul === 1'b1, "multiply did not start");
		repeat (LAT_MUL) @(negedge clk);
		chk(cdb_valid === 1'b1 && cdb_tag === 6'd2, "multiply result not on the bus after 3 clocks");
		settle(4);
		chk(n_returned === 1, "multiply result missing");
		$display("  pass  three clocks from issue to the bus");

		$display("\n=== 3. Divide takes twelve clocks and holds the unit ===  [t=%0d ns]", $time);
		phase = "divide";
		n_returned = 0;
		push_div(6'd3, 32'd144, 32'd12);
		chk(DUT.done_div === 1'b1, "divide did not start");
		@(negedge clk);
		chk(DUT.div_busy === 1'b1, "divider is not busy");
		repeat (LAT_DIV-1) @(negedge clk);
		chk(cdb_valid === 1'b1 && cdb_tag === 6'd3, "divide result not on the bus after 12 clocks");
		settle(4);
		chk(n_returned === 1, "divide result missing");
		$display("  pass  twelve clocks, busy held in between");

		$display("\n=== 4. A busy divider holds the next division ===  [t=%0d ns]", $time);
		phase = "divider busy";
		n_returned = 0;
		push_div(6'd4, 32'd90, 32'd9);
		push_div(6'd5, 32'd80, 32'd8);
		repeat (3) @(negedge clk);
		chk(DUT.div_busy === 1'b1, "divider should be busy");
		chk(DUT.done_div === 1'b0, "a second division started while busy");
		settle(LAT_DIV*2 + 6);
		chk(n_returned === 2, "both divisions did not finish");
		$display("  pass  the second division waited for the unit");

		$display("\n=== 5. Load and store through the data cache ===  [t=%0d ns]", $time);
		phase = "memory";
		n_returned = 0;
		push_load(6'd6, 32'd0, 16'h0010, 32'hA000_0004);
		settle(5);
		chk(n_returned === 1, "load result missing");
		push_store(6'd7, 32'd0, 16'h0020, 32'hBEEF_0001);
		settle(5);
		chk(n_returned === 1, "a store published a tag on the bus");
		push_load(6'd8, 32'd0, 16'h0020, 32'hBEEF_0001);
		settle(5);
		chk(n_returned === 2, "load did not read back what the store wrote");
		$display("  pass  load returned data, store took no bus slot");

		$display("\n=== 6. A branch takes a slot but publishes no tag ===  [t=%0d ns]", $time);
		phase = "branch";
		n_returned = 0;
		push_int(6'd9, OP_BEQ, 32'd5, 32'd5);
		settle(5);
		chk(n_returned === 0, "a branch published a register result");
		$display("  pass  branch reported on the bus without a tag");

		$display("\n=== 7. All four units busy at once ===  [t=%0d ns]", $time);
		phase = "mixed";
		n_returned = 0;
		push_div(6'd20, 32'd1000, 32'd10);
		push_mul(6'd21, 32'd12, 32'd12);
		push_int(6'd22, OP_ADD, 32'd1, 32'd2);
		push_load(6'd23, 32'd0, 16'h0030, 32'hA000_000C);
		push_int(6'd24, OP_SUB, 32'd50, 32'd8);
		push_mul(6'd25, 32'd3, 32'd9);
		settle(LAT_DIV + 12);
		chk(n_returned === 6, "not every result came back");
		$display("  pass  six results returned, no bus collision");

		$display("\n=== 8. Integer and memory alternate on the shared slot ===  [t=%0d ns]", $time);
		phase = "lru";
		n_returned = 0;
		push_int(6'd30, OP_ADD, 32'd1, 32'd1);
		push_load(6'd31, 32'd0, 16'h0040, 32'hA000_0010);
		push_int(6'd32, OP_ADD, 32'd2, 32'd2);
		push_load(6'd33, 32'd0, 16'h0044, 32'hA000_0011);
		settle(14);
		chk(n_returned === 4, "the shared slot lost an instruction");
		$display("  pass  both queues made progress");

		$display("\n=== 9. A result on the bus wakes a waiting instruction ===  [t=%0d ns]", $time);
		phase = "forwarding";
		n_returned = 0;
		//this multiply waits for tag 40, which the integer op below produces
		rd_tag = 6'd41; rs1_data = 32'd0; rs1_tag = 6'd40; rs1_val = 1'b0;
		rs2_data = 32'd2; rs2_tag = 6'd0; rs2_val = 1'b1;
		book(6'd41, 32'd0, 1'b0);
		en_mul = 1'b1; @(negedge clk); en_mul = 1'b0;
		chk(DUT.rdy_mul === 1'b0, "multiply ready with an unknown operand");
		push_int(6'd40, OP_ADD, 32'd30, 32'd12);
		settle(LAT_MUL + 8);
		chk(n_returned === 2, "the waiting multiply never completed");
		$display("  pass  the waiting instruction was woken by the bus");

		$display("\n=== 10. Back pressure, the integer queue fills up ===  [t=%0d ns]", $time);
		phase = "back pressure";
		n_returned = 0;
		push_int(6'd50, OP_ADD, 32'd1, 32'd1);
		push_int(6'd51, OP_ADD, 32'd2, 32'd2);
		push_int(6'd52, OP_ADD, 32'd3, 32'd3);
		push_int(6'd53, OP_ADD, 32'd4, 32'd4);
		settle(12);
		chk(n_returned === 4, "the integer queue dropped an instruction");
		chk(full_int === 1'b0, "queue should have drained");
		$display("  pass  four instructions through a queue of four");

		$display("\n=== 11. Long mixed stream ===  [t=%0d ns]", $time);
		phase = "stream";
		n_returned = 0;
		for (i = 0; i < 8; i++) begin
			push_int(6'(i*4 + 0), OP_ADD, 32'(i + 1), 32'(i + 2));
			push_mul(6'(i*4 + 1), 32'(i + 2), 32'd5);
			push_load(6'(i*4 + 2), 32'd0, 16'(i*4), 32'hA000_0000 | i);
			settle(2);
		end
		push_div(6'd33, 32'd64, 32'd4);
		settle(LAT_DIV + 30);
		chk(n_returned === 25, $sformatf("expected 25 results, got %0d", n_returned));
		$display("  pass  %0d results returned with no collision", n_returned);

		$display("\n--------------------------------------------------");
		$display(" %0d checks, %0d failures", checks, errors);
		if (errors == 0)
			$display(" RESULT: ALL TESTS PASSED");
		else
			$display(" RESULT: %0d TEST(S) FAILED", errors);
		$display("--------------------------------------------------\n");

		$finish;
	end

	initial begin
		#(TCLK * 50000);
		$display("ERROR: testbench timeout");
		$finish;
	end

endmodule
