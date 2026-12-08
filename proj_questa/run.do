# Build and run the back end cluster simulation.
# Launch from this directory:   do run.do

if {[file exists work]} { vdel -all }
vlib work

vlog -sv -quiet \
    ../src/issue_queue.sv \
    ../src/ld_st_queue.sv \
    ../src/exec_units.sv \
    ../src/issue_unit.sv \
    ../src/back_end_top.sv \
    ../src/tb/back_end_tb.sv

vsim -voptargs=+acc work.back_end_tb

do wave.do

run -all