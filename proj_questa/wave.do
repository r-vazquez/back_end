# Wave setup for the back end cluster.
# Grouped along the path of one instruction: queue, issue decision, execution
# unit, then the common data bus.

onerror {resume}
quietly WaveActivateNextPane {} 0

set TB /back_end_tb
set B  $TB/DUT
set IU $TB/DUT/u_issue

add wave -noupdate -divider {Clock / Reset}
add wave -noupdate $TB/clk
add wave -noupdate $TB/rst_n

add wave -noupdate -divider {Dispatch side}
add wave -noupdate -radix hexadecimal $TB/rs1_data
add wave -noupdate -radix hexadecimal $TB/rs2_data
add wave -noupdate -radix unsigned $TB/rd_tag
add wave -noupdate -radix unsigned $TB/opcode
add wave -noupdate $TB/en_int
add wave -noupdate $TB/en_ls
add wave -noupdate $TB/en_mul
add wave -noupdate $TB/en_div
add wave -noupdate $TB/full_int
add wave -noupdate $TB/full_ls
add wave -noupdate $TB/full_mul
add wave -noupdate $TB/full_div

add wave -noupdate -divider {Queue ready}
add wave -noupdate $B/rdy_int
add wave -noupdate $B/rdy_ls
add wave -noupdate $B/rdy_mul
add wave -noupdate $B/rdy_div

add wave -noupdate -divider {Issue decision}
add wave -noupdate $B/done_int
add wave -noupdate $B/done_ls
add wave -noupdate $B/done_mul
add wave -noupdate $B/done_div
add wave -noupdate $IU/lru
add wave -noupdate $IU/can_int
add wave -noupdate $IU/can_ls
add wave -noupdate $IU/can_mul
add wave -noupdate $IU/can_div

add wave -noupdate -divider {CDB reservation table}
add wave -noupdate -radix binary $IU/rsv
add wave -noupdate -radix binary $TB/tb_claim
add wave -noupdate $IU/sel_int
add wave -noupdate $IU/sel_ls
add wave -noupdate $IU/sel_mul
add wave -noupdate $IU/sel_div

add wave -noupdate -divider {Execution units}
add wave -noupdate -radix hexadecimal $B/alu_result
add wave -noupdate -radix unsigned $B/alu_tag
add wave -noupdate $B/alu_branch
add wave -noupdate $B/alu_branch_taken
add wave -noupdate -radix hexadecimal $B/mul_result
add wave -noupdate -radix unsigned $B/mul_tag
add wave -noupdate -radix hexadecimal $B/div_result
add wave -noupdate -radix unsigned $B/div_tag
add wave -noupdate $B/div_busy
add wave -noupdate -radix unsigned $B/u_div/count
add wave -noupdate -radix hexadecimal $B/ls_rdata
add wave -noupdate -radix unsigned $B/ls_tag

add wave -noupdate -divider {Common data bus}
add wave -noupdate $TB/cdb_valid
add wave -noupdate -radix unsigned $TB/cdb_tag
add wave -noupdate -radix hexadecimal $TB/cdb_data
add wave -noupdate $TB/cdb_branch
add wave -noupdate $TB/cdb_branch_taken

add wave -noupdate -divider {Scoreboard}
add wave -noupdate -radix unsigned $TB/n_pushed
add wave -noupdate -radix unsigned $TB/n_returned
add wave -noupdate -radix unsigned $TB/checks
add wave -noupdate -radix unsigned $TB/errors

configure wave -namecolwidth 220
configure wave -valuecolwidth 130
configure wave -timelineunits ns
update
WaveRestoreZoom {0 ns} {1500 ns}