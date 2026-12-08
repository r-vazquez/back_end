//////////////////////////////////////////////////////////////////////////////////
// Company: ITESO
// Engineers: Roberto Vazquez
//
// Date: 28/11/2026
//
// Description:
// Issue unit. Decides which queue starts execution and owns the common data bus.
// A reservation table keeps a record of the clock each result will come back, so
// two units never try to publish on the same clock
//
//////////////////////////////////////////////////////////////////////////////////
module issue_unit #(
	parameter	LAT_INT = 1,
	parameter	LAT_MEM = 1,
	parameter	LAT_MUL = 3,
	parameter	LAT_DIV = 12
	)(
	//inputs
	input  logic			clk,
	input  logic			rst_n,
	input  logic			ready_int,
	input  logic			ready_mul,
	input  logic			ready_div,
	input  logic			ready_ls,
	input  logic			ls_opcode,
	input  logic	[31:0]	int_result,
	input  logic	[5:0]	int_tag,
	input  logic			int_branch,
	input  logic			int_branch_taken,
	input  logic	[31:0]	mul_result,
	input  logic	[5:0]	mul_tag,
	input  logic	[31:0]	div_result,
	input  logic	[5:0]	div_tag,
	input  logic			div_busy,
	input  logic	[31:0]	ls_rdata,
	input  logic	[5:0]	ls_tag,
	//outputs
	output logic			issue_int,
	output logic			issue_mul,
	output logic			issue_div,
	output logic			issue_ls,
	output logic	[5:0]	cdb_tag,
	output logic	[31:0]	cdb_data,
	output logic			cdb_valid,
	output logic			cdb_branch,
	output logic			cdb_branch_taken
);

	logic	[LAT_DIV:0]		rsv;
	logic	[LAT_DIV:0]		rsv_next;
	logic					can_int;
	logic					can_mul;
	logic					can_div;
	logic					can_ls;
	logic					lru;

	logic					sel_int;
	logic					sel_ls;
	logic					sel_mul;
	logic					sel_div;
	logic					ls_load_d;
	logic	[LAT_MUL-1:0]	mul_pipe;
	logic	[LAT_DIV-1:0]	div_pipe;

	//a queue may start only if the bus is free on the clock its result lands
	always_comb begin
		can_int = ready_int & ~rsv[LAT_INT];
		can_ls  = ready_ls  & ~rsv[LAT_MEM];
		can_mul = ready_mul & ~rsv[LAT_MUL];
		can_div = ready_div & ~rsv[LAT_DIV] & ~div_busy;
	end

	//integer and memory want the same slot, the LRU bit breaks the tie
	always_comb begin
		issue_int = can_int & (lru | ~can_ls);
		issue_ls  = can_ls  & (~lru | ~can_int);
		issue_mul = can_mul;
		issue_div = can_div;
	end

	always_ff @(posedge clk or negedge rst_n) begin
		if (!rst_n)
			lru <= 1'b1;
		else if (issue_int)
			lru <= 1'b0;
		else if (issue_ls)
			lru <= 1'b1;
	end

	//the table shifts one place every clock, a new reservation is written at
	//the distance that matches the latency of the unit
	always_comb begin
		rsv_next = {1'b0, rsv[LAT_DIV:1]};
		if (issue_int | issue_ls) rsv_next[LAT_INT-1] = 1'b1;
		if (issue_mul)            rsv_next[LAT_MUL-1] = 1'b1;
		if (issue_div)            rsv_next[LAT_DIV-1] = 1'b1;
	end

	always_ff @(posedge clk or negedge rst_n) begin
		if (!rst_n)
			rsv <= '0;
		else
			rsv <= rsv_next;
	end

	//the same decision delayed by the latency of each unit picks the result
	always_ff @(posedge clk or negedge rst_n) begin
		if (!rst_n) begin
			sel_int   <= 1'b0;
			sel_ls    <= 1'b0;
			ls_load_d <= 1'b0;
			mul_pipe  <= '0;
			div_pipe  <= '0;
		end
		else begin
			sel_int   <= issue_int;
			sel_ls    <= issue_ls;
			ls_load_d <= issue_ls & ls_opcode;
			mul_pipe  <= {mul_pipe[LAT_MUL-2:0], issue_mul};
			div_pipe  <= {div_pipe[LAT_DIV-2:0], issue_div};
		end
	end

	always_comb begin
		sel_mul = mul_pipe[LAT_MUL-1];
		sel_div = div_pipe[LAT_DIV-1];
	end

	//one hot select onto the bus. Branches and stores take a slot but do not
	//carry a register result, so the tag is not published for them
	always_comb begin
		if (sel_mul) begin
			cdb_tag  = mul_tag;
			cdb_data = mul_result;
		end
		else if (sel_div) begin
			cdb_tag  = div_tag;
			cdb_data = div_result;
		end
		else if (sel_ls) begin
			cdb_tag  = ls_tag;
			cdb_data = ls_rdata;
		end
		else begin
			cdb_tag  = int_tag;
			cdb_data = int_result;
		end

		cdb_valid        = (sel_int & ~int_branch) | (sel_ls & ls_load_d) | sel_mul | sel_div;
		cdb_branch       = sel_int & int_branch;
		cdb_branch_taken = sel_int & int_branch & int_branch_taken;
	end

endmodule
