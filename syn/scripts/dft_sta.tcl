# dft_sta.tcl: scan insertion, placement, repair and STA of one block's netlist (OpenROAD).
# Run by syn/run.sh (`openroad -no_init -exit`); environment as in synth.tcl, plus
# MODULE, SYN_DIR, SCAN_MAX_LEN (cells per scan chain) and CORE_UTIL (placement utilization, %).
# Constraints: syn/constraints/<MODULE>.sdc ($SDC overrides, for tests).
#
# Stages, each with its timing reports in $OUT/reports:
#   0. raw     the Yosys netlist as it is (unbuffered high-fanout nets: reset, rd_port,
#              txc_port into the 1024-entry table; for reference only).
#   1. netlist the netlist after repair_design -pre_placement (fanout, slew, cap buffering, no
#              wires): the logic's own timing, no scan, ideal clocks.
#   2. scan    netlist + scan: OpenROAD DFT (scan_replace: DFFHQN -> SDFH, the ASAP7 mux-D scan flop;
#              execute_dft_plan stitches the chains), and an explicit scan mux (AO22 + the
#              chain) in front of each async-reset flop, which has no ASAP7 scan twin.
#              Functional mode: scan_enable held at 0. Buffered again (scan_enable fanout).
#   3. placed  + floorplan, pins, global placement, wire parasitics from placement
#              (estimate_parasitics -placement, ORFS asap7 RC), repair_design, detailed
#              placement.
#   4. final   + repair_timing (setup, WNS first), detailed placement. Clocks stay ideal
#              (no CTS), no routing.
set top     $::env(MODULE)
set out     $::env(OUT)
set plat    $::env(PLAT)
set lib_dir $::env(LIB_DIR)
set corner  $::env(CORNER)
set vt      $::env(VT)
set vtag    [string index $vt 0]
if { $vt eq "SL" } { set vtag SL }
set ::VTAG  $vtag
# Reports go to $OUT/reports; a netlist-stage rerun (run.sh --stage netlist) writes its own
# directory (SYN_REP_DIR) so the full run's reports stay for comparison.
set rep     [expr {[info exists ::env(SYN_REP_DIR)] && $::env(SYN_REP_DIR) ne "" ? $::env(SYN_REP_DIR) : "$out/reports"}]
file mkdir $rep

set ::t0 [clock seconds]
proc stamp { msg } { puts "\[dft_sta +[expr {[clock seconds] - $::t0}] s\] $msg" }

foreach l [list \
  $lib_dir/asap7sc7p5t_AO_${vt}VT_${corner}_nldm_211120.lib.gz \
  $lib_dir/asap7sc7p5t_INVBUF_${vt}VT_${corner}_nldm_220122.lib.gz \
  $lib_dir/asap7sc7p5t_OA_${vt}VT_${corner}_nldm_211120.lib.gz \
  $lib_dir/asap7sc7p5t_SIMPLE_${vt}VT_${corner}_nldm_211120.lib.gz \
  $out/seq_scan.lib] {
  read_liberty $l
}
read_lef $plat/lef/asap7_tech_1x_201209.lef
read_lef $plat/lef/asap7sc7p5t_28_${vtag}_1x_220121a.lef
read_verilog $out/${top}_syn.v
link_design $top
set ::n_io [llength [[ord::get_db_block] getBTerms]]
set ::sta_io_limit [expr {[info exists ::env(SYN_STA_IO_LIMIT)] ? $::env(SYN_STA_IO_LIMIT) : 12000}]
read_sdc [expr {[info exists ::env(SDC)] ? $::env(SDC) : "$::env(SYN_DIR)/constraints/$top.sdc"}]
source $plat/setRC.tcl
# ORFS asap7 dont_use, except the scan flops DFT needs.
set_dont_use [get_lib_cells {*x1p*_ASAP7* *xp*_ASAP7* ICG*}]
set_max_fanout 24 [current_design]

# Path classes (reported with -from/-to at report time; group_path exceptions would go stale
# when scan_replace swaps the flops).
proc path_class { cls } {
  switch $cls {
    reg2reg { return [list -from [all_registers] -to [all_registers]] }
    in2reg  { return [list -from [all_inputs -no_clocks] -to [all_registers]] }
    reg2out { return [list -from [all_registers] -to [all_outputs]] }
    in2out  { return [list -from [all_inputs -no_clocks] -to [all_outputs]] }
  }
}

proc flop_counts { file } {
  set f [open $file w]
  set total 0
  set by {}
  set reg {}
  foreach inst [get_cells *] {
    set lc [get_property $inst ref_name]
    if { [regexp {^(DFF|SDF)} $lc] } {
      incr total
      dict incr by $lc
      # RTL register: the instance name up to its first index or Yosys suffix.
      set nm [get_full_name $inst]
      regsub {^\\} $nm {} nm
      regexp {^([^\[\$\\]+)} $nm -> base
      dict incr reg $base
    }
  }
  puts $f "flops $total"
  dict for {k v} $by { puts $f "  cell $k $v" }
  dict for {k v} $reg { puts $f "  reg $k $v" }
  close $f
}

# Run a report command into a file (OpenSTA redirection works for every command).
proc to_file { file cmd } {
  sta::redirect_file_begin $file
  set rc [catch { uplevel 1 $cmd } msg]
  sta::redirect_file_end
  if { $rc } { puts "to_file $file: $msg" }
}

proc reports { stage } {
  global rep
  stamp "reports $stage"
  set f $rep/${stage}_
  to_file ${f}tns.txt { report_tns -digits 1 }
  to_file ${f}wns.txt { report_wns -digits 1 }
  to_file ${f}worst_slack.txt { report_worst_slack -max -digits 1 }
  # The worst path overall (unfiltered: fast at any IO count), classified by report.py.
  to_file ${f}worst_any.txt { report_checks -path_delay max \
    -fields {fanout cap slew} -format full_clock_expanded -digits 1 }
  # Per class: report_checks filtered by -from/-to port lists. With tens of thousands of IO
  # pins (rx_unpack: about 36,000 inputs) each takes 10 to 15 minutes in OpenSTA, so above
  # STA_IO_LIMIT pins only reg2reg (register lists only) is reported per class.
  foreach g {reg2reg in2reg reg2out in2out} {
    if { $g ne "reg2reg" && $::n_io > $::sta_io_limit } {
      set fh [open ${f}worst_$g.txt w]
      puts $fh "skipped: $::n_io IO pins > STA_IO_LIMIT $::sta_io_limit (see worst_any.txt)"
      close $fh
      continue
    }
    set sel [path_class $g]
    to_file ${f}worst_$g.txt { report_checks -path_delay max {*}$sel \
      -fields {fanout cap slew} -format full_clock_expanded -digits 1 }
  }
  # The worst path of each of 300 endpoints per clock group (indicative spread; same limit).
  if { $::n_io <= $::sta_io_limit } {
    to_file ${f}top_paths.txt { report_checks -path_delay max -group_path_count 300 \
      -endpoint_path_count 1 -format full -digits 1 }
  }
  # Storage inputs launched by the virtual clock clk_mem (rx_unpack: rx_wf_mem, mac_core's RX data
  # FIFO flops): their worst path to a flop and to an output, filtered by clock (cheap).
  if { [llength [get_clocks -quiet clk_mem]] > 0 } {
    to_file ${f}worst_mem2reg.txt { report_checks -path_delay max -from [get_clocks clk_mem] \
      -to [all_registers] -fields {fanout cap slew} -format full_clock_expanded -digits 1 }
    to_file ${f}worst_mem2out.txt { report_checks -path_delay max -from [get_clocks clk_mem] \
      -to [all_outputs] -fields {fanout cap slew} -format full_clock_expanded -digits 1 }
  }
  to_file ${f}hold.txt { report_checks -path_delay min -group_path_count 1 -digits 1 }
  if { $stage eq "raw" || $stage eq "netlist" } {
    # The design-rule limits repair_design works to and the worst pin against each (limit,
    # value, slack): max slew, max capacitance, max fanout.
    to_file ${f}check_types.txt { report_check_types -max_slew -max_capacitance -max_fanout }
  }
  to_file ${f}area.txt { report_design_area }
  to_file ${f}cell_usage.txt { report_cell_usage -verbose }
  flop_counts ${f}flops.txt
}

# ======================================================================== 0. raw, 1. netlist
reports raw
stamp "repair_design (no wires)"
repair_design -pre_placement
reports netlist
# The stage-1 netlist (buffered, no scan, no placement): the netlist of the "netlist_all" level
# count (scripts/levels.py).
write_verilog $out/${top}_netlist.v
if { [info exists ::env(SYN_STOP_AFTER)] && $::env(SYN_STOP_AFTER) eq "netlist" } {
  stamp "stop after the netlist stage (SYN_STOP_AFTER=netlist)"
  exit
}

# ======================================================================== 2. scan
stamp "scan_replace"
set_dft_config -max_length $::env(SCAN_MAX_LEN) -clock_mixing no_mix
to_file $rep/scan_config.txt { report_dft_config }
scan_replace
to_file $rep/scan_plan.txt { report_dft_plan -verbose }
execute_dft_plan

# Async-reset flops: ASAP7 has no scan flop with an asynchronous reset (DFFASRHQNx1 has no
# SDF twin), so scan_replace leaves them. Each gets the mux a scan flop holds inside:
# D' = SE ? SI : D, as an AO22 (A1 = D, A2 = !SE, B1 = SI, B2 = SE), and they are stitched
# into chains of at most SCAN_MAX_LEN, in netlist name order (registers stay together),
# scan_in_a<k> -> ... -> scan_out_a<k>. A separate AO22 is slower than a scan flop's
# internal mux, so this side of the count is pessimistic.
proc scan_async { } {
  set db    [ord::get_db]
  set block [ord::get_db_block]
  set ao22  [$db findMaster AO22x1_ASAP7_75t_$::VTAG]
  set invm  [$db findMaster INVx2_ASAP7_75t_$::VTAG]
  set se_bt ""
  foreach bt [$block getBTerms] {
    if { [string match scan_enable* [$bt getName]] } { set se_bt $bt; break }
  }
  if { $se_bt eq "" } {
    set se [odb::dbNet_create $block scan_enable_a]
    set se_bt [odb::dbBTerm_create $se scan_enable_a]
    $se_bt setIoType INPUT
  }
  set se [$se_bt getNet]
  set sen [odb::dbNet_create $block scan_enable_n_a]
  set iv  [odb::dbInst_create $block $invm scan_se_inv_a]
  [$iv findITerm A] connect $se
  [$iv findITerm Y] connect $sen
  set flops {}
  foreach inst [$block getInsts] {
    if { [string match DFFASRHQN* [[$inst getMaster] getName]] } {
      lappend flops [list [$inst getName] $inst]
    }
  }
  set flops [lsort -index 0 $flops]
  set max $::env(SCAN_MAX_LEN)
  set n 0
  set chain -1
  set si ""
  set prev ""
  foreach e $flops {
    set inst [lindex $e 1]
    if { $n % $max == 0 } {
      if { $prev ne "" } { scan_out_port $block $prev $chain }
      incr chain
      set si [odb::dbNet_create $block scan_in_a$chain]
      set bt [odb::dbBTerm_create $si scan_in_a$chain]
      $bt setIoType INPUT
    }
    set d  [$inst findITerm D]
    set dn [$d getNet]
    $d disconnect
    set nd [odb::dbNet_create $block scan_d_a$n]
    set m  [odb::dbInst_create $block $ao22 scan_mux_a$n]
    [$m findITerm A1] connect $dn
    [$m findITerm A2] connect $sen
    [$m findITerm B1] connect $si
    [$m findITerm B2] connect $se
    [$m findITerm Y]  connect $nd
    $d connect $nd
    set qn [$inst findITerm QN]
    set q  [$qn getNet]
    if { $q eq "NULL" } {
      set q [odb::dbNet_create $block scan_q_a$n]
      $qn connect $q
    }
    set si $q
    set prev $inst
    incr n
  }
  if { $prev ne "" } { scan_out_port $block $prev $chain }
  return [list $n [expr {$chain + 1}]]
}
proc scan_out_port { block inst chain } {
  set q [[$inst findITerm QN] getNet]
  set bt [odb::dbBTerm_create $q scan_out_a$chain]
  $bt setIoType OUTPUT
}
stamp "scan mux on async-reset flops"
lassign [scan_async] n_async n_async_chains
set f [open $rep/scan_async.txt w]
puts $f "async-reset flops with an explicit scan mux (AO22): $n_async in $n_async_chains chains (max $::env(SCAN_MAX_LEN))"
close $f
# Functional mode; the scan ports are not part of the functional timing.
set_case_analysis 0 [get_ports scan_enable*]
set_false_path -from [get_ports scan_in*]
set_false_path -to [get_ports scan_out*]
repair_design -pre_placement
reports scan

# ======================================================================== 3. final
stamp "floorplan"
# Square die at CORE_UTIL, grown when the IO pins need more edge: two layers each way, one track
# apart, give about 36 pin slots per um of die edge on ASAP7 (39,000 slots on a 1,075 um edge,
# the tx_pack runs); 15 % margin. rx_unpack has about 36,000 input pins (rxdata, rxdesc).
set n_io [llength [[ord::get_db_block] getBTerms]]   ;# with the scan ports now
initialize_floorplan -utilization $::env(CORE_UTIL) -aspect_ratio 1 -core_space 2 \
  -site asap7sc7p5t
set die [ord::get_die_area]
set side [expr {[lindex $die 2] - [lindex $die 0]}]
set side_pins [expr {1.15 * $n_io / 36.0 / 4.0}]
set f [open $rep/floorplan.txt w]
puts $f "io_pins $n_io"
puts $f "die_side_util_um [format %.1f $side]"
puts $f "die_side_pins_um [format %.1f $side_pins]"
if { $side_pins > $side } {
  set s [format %.3f $side_pins]
  initialize_floorplan -die_area "0 0 $s $s" -core_area "2 2 [expr {$s - 2}] [expr {$s - 2}]" \
    -site asap7sc7p5t
  puts $f "pin_limited 1 (die sized by the IO pins)"
} else {
  puts $f "pin_limited 0"
}
close $f
source $plat/openRoad/make_tracks.tcl
# About 10k IO pins (txc_data, ram_wdata, ram_rdata: 64 x IN_W bits each, rt_data 64 x 16): the
# block is pin-limited at this size, so the pins use two layers each way, one track apart.
place_pins -hor_layers {M4 M6} -ver_layers {M5 M7} -min_distance 1 -min_distance_in_tracks
stamp "global placement"
global_placement -density 0.60 -pad_left 0 -pad_right 0
estimate_parasitics -placement
stamp "repair_design (placed)"
repair_design
detailed_placement
estimate_parasitics -placement
reports placed
stamp "repair_timing"
# WNS-first (-repair_tns 0) to bound the run time on a design this far from closure.
repair_timing -setup -setup_margin 0 -repair_tns 0 -max_passes 500
detailed_placement
estimate_parasitics -placement
reports final
write_verilog $out/${top}_scan.v
stamp "done"
