# synth.tcl: Yosys synthesis of one Pilot B RTL block onto ASAP7 (run by syn/run.sh, `yosys -c`).
#
# Environment (set by run.sh):
#   REPO      repository root
#   MODULE    top module: tx_pack or rx_unpack
#   RTL, PKG  snapshots (OUT/src/) of rtl/<MODULE>.sv (SYN_RTL overrides) and
#             beh/mac_top_pkg.sv, taken by run.sh
#   SEG_W     build: 16, 8 or 4 (`define MAC_SEG_W)
#   OUT       output directory of this run, e.g. syn/out/tx_pack_16x2
#   LIB_DIR   ASAP7 NLDM liberty directory, CORNER (TT, SS, FF), VT (R, L, SL)
#   PLAT      ORFS asap7 platform directory, SCRIPTS ORFS flow/scripts directory
#   PERIOD_PS clock period (640)
#
# Flow (modelled on ORFS scripts/synth.tcl): SystemVerilog by the built-in slang front end
# (read_slang), flatten, coarse and fine synthesis, every memory to flops (memory_map: there is
# no RAM inside the MAC), flops by dfflibmap, logic by ABC (ORFS speed script), ties and
# buffers, netlist out.
yosys -import

set top     $::env(MODULE)
set repo    $::env(REPO)
set out     $::env(OUT)
set lib_dir $::env(LIB_DIR)
set corner  $::env(CORNER)
set vt      $::env(VT)
set vtag    [string index $vt 0]
if { $vt eq "SL" } { set vtag SL }

set libs [list \
  $lib_dir/asap7sc7p5t_AO_${vt}VT_${corner}_nldm_211120.lib.gz \
  $lib_dir/asap7sc7p5t_INVBUF_${vt}VT_${corner}_nldm_220122.lib.gz \
  $lib_dir/asap7sc7p5t_OA_${vt}VT_${corner}_nldm_211120.lib.gz \
  $lib_dir/asap7sc7p5t_SIMPLE_${vt}VT_${corner}_nldm_211120.lib.gz \
  $lib_dir/asap7sc7p5t_SEQ_${vt}VT_${corner}_nldm_220123.lib]
set dff_lib [lindex $libs end]
set lib_args {}
foreach l $libs { lappend lib_args -liberty $l }
# ORFS asap7 DONT_USE_CELLS; the scan flops (SDF*) are kept out of synthesis and put in by
# OpenROAD's scan_replace (dft_sta.tcl).
set dont_use {}
foreach c {*x1p*_ASAP7* *xp*_ASAP7* SDF* ICG*} { lappend dont_use -dont_use $c }

# ---- Front end -------------------------------------------------------------------------
# Library cells as blackboxes, so the mapped netlist's pin directions are known.
foreach l $libs { read_liberty -lib -overwrite -setattr liberty_cell $l }
# Extra defines (run.sh --define NAME=VALUE, --depth N: SYN_DEFINES, space-separated NAME=VALUE).
set defs {}
if { [info exists ::env(SYN_DEFINES)] } {
  foreach d $::env(SYN_DEFINES) { lappend defs -D $d }
}
read_slang --std 1800-2017 -D MAC_SEG_W=$::env(SEG_W) {*}$defs --top $top \
  $::env(PKG) $::env(RTL)
hierarchy -check -top $top
tee -o $out/reports/synth_elab_stat.txt stat
# The elaborated wires and their widths (for the width check of syn/layouts/<module>.py).
select w:* m:*
write_rtlil -selected $out/elab_wires.il
select -clear

# ---- Generic synthesis -------------------------------------------------------------------
synth -flatten -top $top -run :fine -extra-map $::env(PLAT)/../common/lcu_kogge_stone.v
tribuf -logic
opt_clean
synth -top $top -run fine: -noabc -extra-map $::env(PLAT)/../common/lcu_kogge_stone.v
chformal -remove
delete t:\$print
renames -wire
opt -purge
tee -o $out/reports/synth_generic_stat.txt stat

# Full adders to ASAP7 FA/HA cells (ORFS ADDER_MAP_FILE): only with SYN_ADDER_MAP=1
# (syn/run.sh --adder-map 1, the "orfsfa" comparison runs). The FA/HA cells are opaque to ABC,
# so the carry chains they form stay ripple (17 to 26 more levels on tx_pack); by default ABC
# maps the Kogge-Stone carry network itself.
if { [info exists ::env(SYN_ADDER_MAP)] && $::env(SYN_ADDER_MAP) } {
  extract_fa
  techmap -map $::env(PLAT)/yoSys/cells_adders_${vtag}.v
}
techmap
opt -fast -purge

# ---- Flops and logic ----------------------------------------------------------------------
dfflibmap -liberty $dff_lib {*}$dont_use
opt
setundef -zero
set constr [open $out/abc.constr w]
puts $constr "set_driving_cell BUFx2_ASAP7_75t_${vtag}"
puts $constr "set_load 3.898"
close $constr
# ABC script: the ORFS speed script (the default recipe, the gated count), or a single-pass
# script for quick iteration (run.sh --quick; SYN_ABC_SCRIPT), whose levels are indicative.
set abc_script $::env(SCRIPTS)/abc_speed.script
if { [info exists ::env(SYN_ABC_SCRIPT)] && $::env(SYN_ABC_SCRIPT) ne "" } {
  set abc_script $::env(SYN_ABC_SCRIPT)
}
abc -script $abc_script {*}$lib_args {*}$dont_use -constr $out/abc.constr
splitnets
opt_clean -purge
hilomap -singleton -hicell TIEHIx1_ASAP7_75t_${vtag} H -locell TIELOx1_ASAP7_75t_${vtag} L
insbuf -buf BUFx2_ASAP7_75t_${vtag} A Y

# ---- Reports and netlist ------------------------------------------------------------------
tee -o $out/reports/synth_check.txt check
tee -o $out/reports/synth_stat.txt stat {*}$lib_args
check -assert -mapped
write_verilog -noattr -noexpr -nohex -nodec $out/${top}_syn.v
# No JSON here: Yosys's in-memory cell names ($abc$...) are not the names write_verilog gives
# (_123_), which OpenROAD's netlists keep; scripts/levels.py reads this .v back so that its
# instance names match the netlist and final netlists.
