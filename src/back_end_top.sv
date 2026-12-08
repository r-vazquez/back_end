//////////////////////////////////////////////////////////////////////////////////
// Company: ITESO
// Engineers: Roberto Vazquez
//
// Date: 28/11/2026
//
// Description:
// CPU back end. Holds the four issue queues, the issue unit and the execution
// units, and drives the common data bus
//
//////////////////////////////////////////////////////////////////////////////////
module back_end_top #(
	parameter			LAT_MUL   = 3,
	parameter			LAT_DIV   = 12,
	parameter string	DMEM_FILE = ""
	)(
	//inputs
	input  logic			clk,
	input  logic			rst_n,
	input  logic	[31:0]	dispatch_rs1_data,
	input  logic	[5:0]	dispatch_rs1_tag,
	input  logic			dispatch_rs1_data_val,
	input  logic	[31:0]	dispatch_rs2_data,
	input  logic	[5:0]	dispatch_rs2_tag,
	input  logic			dispatch_rs2_data_val,
	input  logic	[5:0]	dispatch_rd_tag,
	input  logic	[2:0]	dispatch_opcode,
	input  logic	[15:0]	dispatch_imm_ld_st,
	input  logic			dispatch_opcode_ld_st,
	input  logic			dispatch_en_integer,
	input  logic			dispatch_en_ld_st,
	input  logic			dispatch_en_mul,
	input  logic			dispatch_en_div,
	//outputs
	output logic			issueque_full_integer,
	output logic			issueque_full_ld_st,
	output logic			issueque_full_mul,
	output logic			issueque_full_div,
	output logic	[5:0]	cdb_tag,
	output logic	[31:0]	cdb_data,
	output logic			cdb_valid,
	output logic			cdb_branch,
	output logic			cdb_branch_taken
);

	//queue to issue unit
	logic			rdy_int,  rdy_mul,  rdy_div,  rdy_ls;
	logic			done_int, done_mul, done_div, done_ls;

	//queue to execution unit
	logic	[31:0]	int_rs1,  int_rs2;
	logic	[5:0]	int_rd;
	logic	[2:0]	int_op;
	logic	[31:0]	mul_rs1,  mul_rs2;
	logic	[5:0]	mul_rd;
	logic	[2:0]	mul_op;
	logic	[31:0]	div_rs1,  div_rs2;
	logic	[5:0]	div_rd;
	logic	[2:0]	div_op;
	logic	[31:0]	ls_addr, ls_wdata;
	logic	[5:0]	ls_rd;
	logic			ls_op;

	//execution unit to issue unit
	logic	[31:0]	alu_result;
	logic	[5:0]	alu_tag;
	logic			alu_branch, alu_branch_taken;
	logic	[31:0]	mul_result;
	logic	[5:0]	mul_tag;
	logic	[31:0]	div_result;
	logic	[5:0]	div_tag;
	logic			div_busy;
	logic	[31:0]	ls_rdata;
	logic	[5:0]	ls_tag;

//////////////////////////////////////////////////////////////////////////////////
//
// ISSUE QUEUES
//
//////////////////////////////////////////////////////////////////////////////////

	issue_queue #(.DEPTH(4), .OPCODE_W(3)) u_q_integer (
		.clk(clk), .rst_n(rst_n),
		.dispatch_rs1_data(dispatch_rs1_data), .dispatch_rs1_tag(dispatch_rs1_tag),
		.dispatch_rs1_data_val(dispatch_rs1_data_val),
		.dispatch_rs2_data(dispatch_rs2_data), .dispatch_rs2_tag(dispatch_rs2_tag),
		.dispatch_rs2_data_val(dispatch_rs2_data_val),
		.dispatch_opcode(dispatch_opcode), .dispatch_rd_tag(dispatch_rd_tag),
		.dispatch_enable(dispatch_en_integer),
		.cdb_tag(cdb_tag), .cdb_data(cdb_data), .cdb_valid(cdb_valid),
		.issueblk_done(done_int),
		.issueque_full(issueque_full_integer), .issueque_ready(rdy_int),
		.issueque_rs1_data(int_rs1), .issueque_rs2_data(int_rs2),
		.issueque_rd_tag(int_rd), .issueque_opcode(int_op)
	);

	issue_queue #(.DEPTH(4), .OPCODE_W(3)) u_q_multiply (
		.clk(clk), .rst_n(rst_n),
		.dispatch_rs1_data(dispatch_rs1_data), .dispatch_rs1_tag(dispatch_rs1_tag),
		.dispatch_rs1_data_val(dispatch_rs1_data_val),
		.dispatch_rs2_data(dispatch_rs2_data), .dispatch_rs2_tag(dispatch_rs2_tag),
		.dispatch_rs2_data_val(dispatch_rs2_data_val),
		.dispatch_opcode(3'b000), .dispatch_rd_tag(dispatch_rd_tag),
		.dispatch_enable(dispatch_en_mul),
		.cdb_tag(cdb_tag), .cdb_data(cdb_data), .cdb_valid(cdb_valid),
		.issueblk_done(done_mul),
		.issueque_full(issueque_full_mul), .issueque_ready(rdy_mul),
		.issueque_rs1_data(mul_rs1), .issueque_rs2_data(mul_rs2),
		.issueque_rd_tag(mul_rd), .issueque_opcode(mul_op)
	);

	issue_queue #(.DEPTH(4), .OPCODE_W(3)) u_q_divide (
		.clk(clk), .rst_n(rst_n),
		.dispatch_rs1_data(dispatch_rs1_data), .dispatch_rs1_tag(dispatch_rs1_tag),
		.dispatch_rs1_data_val(dispatch_rs1_data_val),
		.dispatch_rs2_data(dispatch_rs2_data), .dispatch_rs2_tag(dispatch_rs2_tag),
		.dispatch_rs2_data_val(dispatch_rs2_data_val),
		.dispatch_opcode(3'b000), .dispatch_rd_tag(dispatch_rd_tag),
		.dispatch_enable(dispatch_en_div),
		.cdb_tag(cdb_tag), .cdb_data(cdb_data), .cdb_valid(cdb_valid),
		.issueblk_done(done_div),
		.issueque_full(issueque_full_div), .issueque_ready(rdy_div),
		.issueque_rs1_data(div_rs1), .issueque_rs2_data(div_rs2),
		.issueque_rd_tag(div_rd), .issueque_opcode(div_op)
	);

	ld_st_queue #(.DEPTH(4)) u_q_ld_st (
		.clk(clk), .rst_n(rst_n),
		.dispatch_rs1_data(dispatch_rs1_data), .dispatch_rs1_tag(dispatch_rs1_tag),
		.dispatch_rs1_data_val(dispatch_rs1_data_val),
		.dispatch_rs2_data(dispatch_rs2_data), .dispatch_rs2_tag(dispatch_rs2_tag),
		.dispatch_rs2_data_val(dispatch_rs2_data_val),
		.dispatch_address(dispatch_imm_ld_st), .dispatch_opcode(dispatch_opcode_ld_st),
		.dispatch_rd_tag(dispatch_rd_tag), .dispatch_enable(dispatch_en_ld_st),
		.cdb_tag(cdb_tag), .cdb_data(cdb_data), .cdb_valid(cdb_valid),
		.issueblk_done(done_ls),
		.issueque_full(issueque_full_ld_st), .issueque_ready(rdy_ls),
		.issueque_address(ls_addr), .issueque_data(ls_wdata),
		.issueque_rd_tag(ls_rd), .issueque_opcode(ls_op)
	);

//////////////////////////////////////////////////////////////////////////////////
//
// EXECUTION UNITS
//
//////////////////////////////////////////////////////////////////////////////////

	alu u_alu (
		.clk(clk), .rst_n(rst_n), .start(done_int),
		.op1(int_rs1), .op2(int_rs2), .opcode(int_op), .tag_in(int_rd),
		.result(alu_result), .tag_out(alu_tag),
		.branch(alu_branch), .branch_taken(alu_branch_taken)
	);

	multiplier #(.LATENCY(LAT_MUL)) u_mul (
		.clk(clk), .rst_n(rst_n), .start(done_mul),
		.op1(mul_rs1), .op2(mul_rs2), .tag_in(mul_rd),
		.result(mul_result), .tag_out(mul_tag)
	);

	divider #(.LATENCY(LAT_DIV)) u_div (
		.clk(clk), .rst_n(rst_n), .start(done_div),
		.op1(div_rs1), .op2(div_rs2), .tag_in(div_rd),
		.result(div_result), .tag_out(div_tag), .busy(div_busy)
	);

	d_cache #(.WORDS(256), .INIT_FILE(DMEM_FILE)) u_dcache (
		.clk(clk), .rst_n(rst_n), .start(done_ls),
		.address(ls_addr), .wdata(ls_wdata), .opcode(ls_op), .tag_in(ls_rd),
		.rdata(ls_rdata), .tag_out(ls_tag)
	);

//////////////////////////////////////////////////////////////////////////////////
//
// ISSUE UNIT
//
//////////////////////////////////////////////////////////////////////////////////

	issue_unit #(
		.LAT_INT(1), .LAT_MEM(1), .LAT_MUL(LAT_MUL), .LAT_DIV(LAT_DIV)
	) u_issue (
		.clk(clk), .rst_n(rst_n),
		.ready_int(rdy_int), .ready_mul(rdy_mul),
		.ready_div(rdy_div), .ready_ls(rdy_ls),
		.ls_opcode(ls_op),
		.int_result(alu_result), .int_tag(alu_tag),
		.int_branch(alu_branch), .int_branch_taken(alu_branch_taken),
		.mul_result(mul_result), .mul_tag(mul_tag),
		.div_result(div_result), .div_tag(div_tag), .div_busy(div_busy),
		.ls_rdata(ls_rdata), .ls_tag(ls_tag),
		.issue_int(done_int), .issue_mul(done_mul),
		.issue_div(done_div), .issue_ls(done_ls),
		.cdb_tag(cdb_tag), .cdb_data(cdb_data), .cdb_valid(cdb_valid),
		.cdb_branch(cdb_branch), .cdb_branch_taken(cdb_branch_taken)
	);

endmodule
