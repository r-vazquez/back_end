//////////////////////////////////////////////////////////////////////////////////
// Company: ITESO
// Engineers: Roberto Vazquez
//
// Date: 21/11/2026
//
// Description:
// Issue queue for integer, multiply and divide, the same module is used for the
// three of them. Instructions wait here for their operands and leave out of order
//
//////////////////////////////////////////////////////////////////////////////////
module issue_queue #(
	parameter	DEPTH    = 4,
	parameter	OPCODE_W = 3
	)(
	//inputs
	input  logic					clk,
	input  logic					rst_n,
	input  logic	[31:0]			dispatch_rs1_data,
	input  logic	[5:0]			dispatch_rs1_tag,
	input  logic					dispatch_rs1_data_val,
	input  logic	[31:0]			dispatch_rs2_data,
	input  logic	[5:0]			dispatch_rs2_tag,
	input  logic					dispatch_rs2_data_val,
	input  logic	[OPCODE_W-1:0]	dispatch_opcode,
	input  logic	[5:0]			dispatch_rd_tag,
	input  logic					dispatch_enable,
	input  logic	[5:0]			cdb_tag,
	input  logic	[31:0]			cdb_data,
	input  logic					cdb_valid,
	input  logic					issueblk_done,
	//outputs
	output logic					issueque_full,
	output logic					issueque_ready,
	output logic	[31:0]			issueque_rs1_data,
	output logic	[31:0]			issueque_rs2_data,
	output logic	[5:0]			issueque_rd_tag,
	output logic	[OPCODE_W-1:0]	issueque_opcode
);

	typedef struct packed {
		logic	[OPCODE_W-1:0]	opcode;
		logic	[5:0]			rd_tag;
		logic	[5:0]			rs1_tag;
		logic	[31:0]			rs1_data;
		logic					rs1_val;
		logic	[5:0]			rs2_tag;
		logic	[31:0]			rs2_data;
		logic					rs2_val;
		logic					valid;
	} entry_t;

	entry_t				q  [0:DEPTH-1];
	entry_t				nq [0:DEPTH-1];

	logic	[DEPTH-1:0]	rs1_match;
	logic	[DEPTH-1:0]	rs2_match;
	logic	[DEPTH-1:0]	ready;
	logic	[DEPTH-1:0]	all_valid;
	logic	[$clog2(DEPTH)-1:0]	sel_idx;
	logic	[$clog2(DEPTH)-1:0]	ins_idx;
	logic				do_issue;
	logic				do_write;
	//a published tag that an entry is waiting for
	always_comb begin
		for (int i = 0; i < DEPTH; i++) begin
			rs1_match[i] = cdb_valid & q[i].valid & ~q[i].rs1_val & (q[i].rs1_tag == cdb_tag);
			rs2_match[i] = cdb_valid & q[i].valid & ~q[i].rs2_val & (q[i].rs2_tag == cdb_tag);
		end
	end

	//an entry is a candidate once both operands are known
	always_comb begin
		for (int i = 0; i < DEPTH; i++) begin
			ready[i]     = q[i].valid & q[i].rs1_val & q[i].rs2_val;
			all_valid[i] = q[i].valid;
		end
		issueque_ready = |ready;
		issueque_full  = (&all_valid) & ~issueblk_done;
	end

	//the oldest candidate wins, entry 0 is the oldest
	always_comb begin
		sel_idx = '0;
		for (int j = DEPTH-1; j >= 0; j--)
			if (ready[j]) sel_idx = j[$clog2(DEPTH)-1:0];
	end

	//a new instruction lands on the lowest free slot
	always_comb begin
		ins_idx = '0;
		for (int j = DEPTH-1; j >= 0; j--)
			if (!q[j].valid) ins_idx = j[$clog2(DEPTH)-1:0];
	end

	always_comb begin
		do_issue = issueque_ready & issueblk_done;
		do_write = dispatch_enable & ~issueque_full;
	end

	always_comb begin
		issueque_rs1_data = q[sel_idx].rs1_data;
		issueque_rs2_data = q[sel_idx].rs2_data;
		issueque_rd_tag  = q[sel_idx].rd_tag;
		issueque_opcode  = q[sel_idx].opcode;
	end

	//next state, the CDB update comes first, then the entry that leaves and
	//last the one that arrives
	always_comb begin
		for (int i = 0; i < DEPTH; i++) begin
			nq[i] = q[i];
			if (rs1_match[i]) begin
				nq[i].rs1_data = cdb_data;
				nq[i].rs1_val  = 1'b1;
			end
			if (rs2_match[i]) begin
				nq[i].rs2_data = cdb_data;
				nq[i].rs2_val  = 1'b1;
			end
		end

		if (do_issue) begin
			for (int i = 0; i < DEPTH-1; i++)
				if (i >= sel_idx) nq[i] = nq[i+1];
			nq[DEPTH-1].valid = 1'b0;
		end

		if (do_write) begin
			if (do_issue && ins_idx > 0) begin
				nq[ins_idx-1].opcode  = dispatch_opcode;
				nq[ins_idx-1].rd_tag  = dispatch_rd_tag;
				nq[ins_idx-1].rs1_tag  = dispatch_rs1_tag;
				nq[ins_idx-1].rs1_data = dispatch_rs1_data;
				nq[ins_idx-1].rs1_val  = dispatch_rs1_data_val;
				nq[ins_idx-1].rs2_tag  = dispatch_rs2_tag;
				nq[ins_idx-1].rs2_data = dispatch_rs2_data;
				nq[ins_idx-1].rs2_val  = dispatch_rs2_data_val;
				nq[ins_idx-1].valid   = 1'b1;
			end
			else begin
				nq[ins_idx].opcode  = dispatch_opcode;
				nq[ins_idx].rd_tag  = dispatch_rd_tag;
				nq[ins_idx].rs1_tag  = dispatch_rs1_tag;
				nq[ins_idx].rs1_data = dispatch_rs1_data;
				nq[ins_idx].rs1_val  = dispatch_rs1_data_val;
				nq[ins_idx].rs2_tag  = dispatch_rs2_tag;
				nq[ins_idx].rs2_data = dispatch_rs2_data;
				nq[ins_idx].rs2_val  = dispatch_rs2_data_val;
				nq[ins_idx].valid   = 1'b1;
			end
		end
	end

	always_ff @(posedge clk or negedge rst_n) begin
		if (!rst_n) begin
			for (int i = 0; i < DEPTH; i++)
				q[i] <= '0;
		end
		else begin
			for (int i = 0; i < DEPTH; i++)
				q[i] <= nq[i];
		end
	end

endmodule
