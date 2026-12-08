//////////////////////////////////////////////////////////////////////////////////
// Company: ITESO
// Engineers: Roberto Vazquez
//
// Date: 28/11/2026
//
// Description:
// The four execution units. The ALU and the data cache answer in one clock, the
// multiplier is pipelined and the divider works on one operation at a time
//
//////////////////////////////////////////////////////////////////////////////////
module alu (
	//inputs
	input  logic			clk,
	input  logic			rst_n,
	input  logic			start,
	input  logic	[31:0]	op1,
	input  logic	[31:0]	op2,
	input  logic	[2:0]	opcode,
	input  logic	[5:0]	tag_in,
	//outputs
	output logic	[31:0]	result,
	output logic	[5:0]	tag_out,
	output logic			branch,
	output logic			branch_taken
);

	localparam	OP_ADD = 3'd0,
				OP_SUB = 3'd1,
				OP_AND = 3'd2,
				OP_OR  = 3'd3,
				OP_XOR = 3'd4,
				OP_SLT = 3'd5,
				OP_BEQ = 3'd6,
				OP_BNE = 3'd7;

	logic	[31:0]	value;
	logic			is_branch;
	logic			taken;

	always_comb begin
		case (opcode)
			OP_SUB  : value = op1 - op2;
			OP_AND  : value = op1 & op2;
			OP_OR   : value = op1 | op2;
			OP_XOR  : value = op1 ^ op2;
			OP_SLT  : value = ($signed(op1) < $signed(op2)) ? 32'd1 : 32'd0;
			OP_BEQ  : value = op1 - op2;
			OP_BNE  : value = op1 - op2;
			default : value = op1 + op2;
		endcase

		is_branch = (opcode == OP_BEQ) | (opcode == OP_BNE);

		if (opcode == OP_BEQ)
			taken = (op1 == op2);
		else
			taken = (op1 != op2);
	end

	always_ff @(posedge clk or negedge rst_n) begin
		if (!rst_n) begin
			result       <= 32'd0;
			tag_out      <= 6'd0;
			branch       <= 1'b0;
			branch_taken <= 1'b0;
		end
		else begin
			result       <= value;
			tag_out      <= tag_in;
			branch       <= start & is_branch;
			branch_taken <= start & is_branch & taken;
		end
	end

endmodule


//////////////////////////////////////////////////////////////////////////////////
//
// MULTIPLIER
// pipelined, a new operation can start every clock
//
//////////////////////////////////////////////////////////////////////////////////
module multiplier #(
	parameter	LATENCY = 3
	)(
	//inputs
	input  logic			clk,
	input  logic			rst_n,
	input  logic			start,
	input  logic	[31:0]	op1,
	input  logic	[31:0]	op2,
	input  logic	[5:0]	tag_in,
	//outputs
	output logic	[31:0]	result,
	output logic	[5:0]	tag_out
);

	logic	[31:0]	data_pipe [0:LATENCY-1];
	logic	[5:0]	tag_pipe  [0:LATENCY-1];

	always_ff @(posedge clk or negedge rst_n) begin
		if (!rst_n) begin
			for (int i = 0; i < LATENCY; i++) begin
				data_pipe[i] <= 32'd0;
				tag_pipe[i]  <= 6'd0;
			end
		end
		else begin
			data_pipe[0] <= op1 * op2;
			tag_pipe[0]  <= tag_in;
			for (int i = 1; i < LATENCY; i++) begin
				data_pipe[i] <= data_pipe[i-1];
				tag_pipe[i]  <= tag_pipe[i-1];
			end
		end
	end

	always_comb begin
		result  = data_pipe[LATENCY-1];
		tag_out = tag_pipe[LATENCY-1];
	end

endmodule


//////////////////////////////////////////////////////////////////////////////////
//
// DIVIDER
// not pipelined, it takes one operation and stays busy until it finishes
//
//////////////////////////////////////////////////////////////////////////////////
module divider #(
	parameter	LATENCY = 12
	)(
	//inputs
	input  logic			clk,
	input  logic			rst_n,
	input  logic			start,
	input  logic	[31:0]	op1,
	input  logic	[31:0]	op2,
	input  logic	[5:0]	tag_in,
	//outputs
	output logic	[31:0]	result,
	output logic	[5:0]	tag_out,
	output logic			busy
);

	logic	[31:0]	num;
	logic	[31:0]	den;
	logic	[5:0]	tag_held;
	logic	[4:0]	count;

	always_comb begin
		busy = (count != 5'd0);
	end

	always_ff @(posedge clk or negedge rst_n) begin
		if (!rst_n) begin
			num      <= 32'd0;
			den      <= 32'd0;
			tag_held <= 6'd0;
			count    <= 5'd0;
			result   <= 32'd0;
			tag_out  <= 6'd0;
		end
		else if (start && !busy) begin
			num      <= op1;
			den      <= op2;
			tag_held <= tag_in;
			//one less than the latency, so the result is on its output the clock
			//the issue unit reserved for it
			count    <= LATENCY[4:0] - 5'd1;
		end
		else if (busy) begin
			count <= count - 5'd1;
			//the quotient is presented on the last clock of the operation
			if (count == 5'd1) begin
				result  <= (den == 32'd0) ? 32'hFFFF_FFFF : num / den;
				tag_out <= tag_held;
			end
		end
	end

endmodule


//////////////////////////////////////////////////////////////////////////////////
//
// DATA CACHE
// one clock access, a store writes and a load reads
//
//////////////////////////////////////////////////////////////////////////////////
module d_cache #(
	parameter			WORDS     = 256,
	parameter string	INIT_FILE = ""
	)(
	//inputs
	input  logic			clk,
	input  logic			rst_n,
	input  logic			start,
	input  logic	[31:0]	address,
	input  logic	[31:0]	wdata,
	input  logic			opcode,
	input  logic	[5:0]	tag_in,
	//outputs
	output logic	[31:0]	rdata,
	output logic	[5:0]	tag_out
);

	logic	[31:0]	mem      [0:WORDS-1];
	logic	[31:0]	mem_init [0:WORDS-1];
	logic	[7:0]	index;
	int				i_dc;
	int				i_dc_rst;

	//the data the program works on, held apart from the memory itself so the
	//memory has the clocked process as its only driver. Every word starts at
	//zero, so a read of an address the image does not cover is a known value
	//rather than x
	initial begin
		for (i_dc = 0; i_dc < WORDS; i_dc++)
			mem_init[i_dc] = 32'd0;
		if (INIT_FILE != "")
			$readmemh(INIT_FILE, mem_init);
	end

	always_comb begin
		index = address[9:2];
	end

	always_ff @(posedge clk or negedge rst_n) begin
		if (!rst_n) begin
			rdata   <= 32'd0;
			tag_out <= 6'd0;
			for (i_dc_rst = 0; i_dc_rst < WORDS; i_dc_rst++)
				mem[i_dc_rst] <= mem_init[i_dc_rst];
		end
		else begin
			rdata   <= mem[index];
			tag_out <= tag_in;
			if (start && !opcode)
				mem[index] <= wdata;
		end
	end

endmodule
