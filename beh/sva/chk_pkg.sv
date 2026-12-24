// chk_pkg: one place where every behavioral check reports a failure.
// Channels (plan section 7, three channels): n_asm counts the assumes on
// mac_core's outputs (asm_TXRD_*, asm_RXDATA_*, asm_RXDESC_*) and mon_internal;
// n_core counts mac_core / behavioral-block self-checks (e.g. an underrun this
// deliverable does not build); n_tb counts testbench checks (drain, stimulus);
// n_ast counts the assertions bound to the RTL blocks (ast_PCK_*, ast_RAM_*,
// beh/sva/tx_pack_sva.sv; tx_pack RTL message item 7.2), including
// ast_PCK_unbuilt_* when the stimulus reaches a case the RTL does not build.
package chk_pkg;
  int unsigned n_asm  = 0;
  int unsigned n_core = 0;
  int unsigned n_tb   = 0;
  int unsigned n_ast  = 0;
  int unsigned n_ast_by [string];   // ast failures per assertion name (negative tests read it)
  longint unsigned cycle = 0;   // advanced by tb_top on every clock edge

  function automatic void fail_asm(input string name, input string msg);
    n_asm++;
    if (n_asm <= 50) $display("CHECK-FAIL asm %s @%0d: %s", name, cycle, msg);
  endfunction

  function automatic void fail_core(input string name, input string msg);
    n_core++;
    if (n_core <= 50) $display("CHECK-FAIL core %s @%0d: %s", name, cycle, msg);
  endfunction

  function automatic void fail_tb(input string name, input string msg);
    n_tb++;
    if (n_tb <= 50) $display("CHECK-FAIL tb %s @%0d: %s", name, cycle, msg);
  endfunction

  function automatic void fail_ast(input string name, input string msg);
    n_ast++;
    if (n_ast_by.exists(name)) n_ast_by[name]++;
    else n_ast_by[name] = 1;
    // The first 50 failures, and the first of each assertion.
    if (n_ast <= 50 || n_ast_by[name] == 1) $display("CHECK-FAIL ast %s @%0d: %s", name, cycle, msg);
  endfunction
endpackage
