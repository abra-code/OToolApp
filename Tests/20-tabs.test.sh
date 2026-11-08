#!/bin/sh
# Tests/20-tabs.test.sh - what each tab shows for the fixture binaries, read from the real otool,
# nm and lipo: libraries with their found/missing markers, the Mach header and fat slices, load
# commands with their fields, sections, symbols with demangling, and the disassembly by function.
#
# Not covered: Copy (OTool.copy.output writes with /usr/bin/pbcopy, the user's real clipboard,
# which the harness cannot redirect) and Reveal in Finder (/usr/bin/open).
. "${OMCTEST_LIB:?set OMCTEST_LIB, or run via: appletbuilder test}"
. "$OMCTEST_TESTS/lib.test.otool.sh"

section "preconditions"
check_preconditions

# --------------------------------------------------------------------------
section "Libraries: every linked library, marked found or missing"
# --------------------------------------------------------------------------
open_window libs "$FIX_APP"
omc_run OTool.libs.load
check_status "the loader ran" 0
check "the executable's libraries, in load order" \
    "$(printf '@rpath/libotfix.dylib\n@rpath/libotgone.dylib\n/usr/lib/libSystem.B.dylib')" \
    "$(ui_column "$LIBS_TABLE_ID" 2)"
check "the shipped library resolves through the executable's rpath" "$MARK_FOUND" \
    "$(ui_rows "$LIBS_TABLE_ID" | /usr/bin/awk -F '\t' '$2 == "@rpath/libotfix.dylib" { print $1 }')"
check "the one not shipped is marked missing" "$MARK_MISSING" \
    "$(ui_rows "$LIBS_TABLE_ID" | /usr/bin/awk -F '\t' '$2 == "@rpath/libotgone.dylib" { print $1 }')"
check "a system library gets no marker" "" \
    "$(ui_rows "$LIBS_TABLE_ID" | /usr/bin/awk -F '\t' '$2 == "/usr/lib/libSystem.B.dylib" { print $1 }')"
check "with its versions" "$(printf '0.0.0\t0.0.0')" \
    "$(ui_rows "$LIBS_TABLE_ID" | /usr/bin/awk -F '\t' '$2 == "@rpath/libotfix.dylib" { print $3 "\t" $4 }')"
check "an executable has no install name" "" "$(ui_value "$LIBS_INSTALL_NAME_ID")"
check_exists "the full listing is kept for Copy" "$(state_dir)/libs_raw.txt"
check "the tab is marked loaded for this binary and slice" "$FIX_EXE|$(host_arch)" "$(state_file loaded-libs.sig)"
/bin/rm -f "$(state_dir)/libs_raw.txt"
omc_run OTool.libs.load
check_absent "a fresh tab is not loaded again" "$(state_dir)/libs_raw.txt"

section "Libraries: a dylib shows its install name"
omc_table_cell "$SIDEBAR_TABLE_ID" 3 "$FIX_DYLIB"
omc_run OTool.binary.selected
omc_run OTool.libs.load
check "its install name" "Install name: @rpath/libotfix.dylib" "$(ui_value "$LIBS_INSTALL_NAME_ID")"
dylib_libs="$(ui_column "$LIBS_TABLE_ID" 2)"
check "it links the C++ library" "1" "$(printf '%s\n' "$dylib_libs" | /usr/bin/grep -c -x /usr/lib/libc++.1.dylib)"
check "and the system" "1" "$(printf '%s\n' "$dylib_libs" | /usr/bin/grep -c -x /usr/lib/libSystem.B.dylib)"

# --------------------------------------------------------------------------
section "Headers: the Mach header of the chosen slice, and the fat slices"
# --------------------------------------------------------------------------
open_window headers "$FIX_APP"
switch_tab 1
check "the switch loaded the tab" "$FIX_EXE|$(host_arch)" "$(state_file loaded-headers.sig)"
header="$(ui_rows "$HDR_TABLE_ID")"
check "a 64-bit header" "MH_MAGIC_64" "$(printf '%s\n' "$header" | /usr/bin/awk -F '\t' '$1 == "Magic" { print $2 }')"
check "of the host's slice" "$([ "$(host_arch)" = "x86_64" ] && printf X86_64 || printf ARM64)" \
    "$(printf '%s\n' "$header" | /usr/bin/awk -F '\t' '$1 == "CPU Type" { print $2 }')"
check "an executable" "EXECUTE" "$(printf '%s\n' "$header" | /usr/bin/awk -F '\t' '$1 == "File Type" { print $2 }')"
check "the fat slices show" "1" "$(ui_visible "$FAT_GROUP_ID")"
check "both of them, in file order" "$(printf 'x86_64\narm64')" "$(ui_column "$FAT_TABLE_ID" 1)"
other="$([ "$(host_arch)" = "x86_64" ] && printf arm64 || printf x86_64)"
omc_fire OTool.arch.changed "$ARCH_PICKER_ID" "$other"
omc_drain_chain
check "the other slice's header after the picker" "$([ "$other" = "x86_64" ] && printf X86_64 || printf ARM64)" \
    "$(ui_rows "$HDR_TABLE_ID" | /usr/bin/awk -F '\t' '$1 == "CPU Type" { print $2 }')"
open_window headers-thin "$FIX_THIN"
switch_tab 1
check "a thin binary has no fat slices to show" "0" "$(ui_visible "$FAT_GROUP_ID")"

# --------------------------------------------------------------------------
section "Load Commands: the list, its filter, and one command's fields"
# --------------------------------------------------------------------------
open_window loadcmds "$FIX_APP"
switch_tab 2
commands="$(ui_column "$LC_TABLE_ID" 2)"
check "LC_RPATH is listed" "1" "$(printf '%s\n' "$commands" | /usr/bin/grep -c -x LC_RPATH)"
check "and the three library loads" "3" "$(printf '%s\n' "$commands" | /usr/bin/grep -c -x LC_LOAD_DYLIB)"
check "nothing is selected yet" "Select a load command to see what it does." "$(ui_value "$LC_DESC_TEXT_ID")"
omc_fire OTool.loadcmds.filter "$LC_FILTER_ID" "lc_rpath"
check "the filter, case-insensitive, keeps the rpath" "LC_RPATH" "$(ui_column "$LC_TABLE_ID" 2)"
omc_fire OTool.loadcmds.filter "$LC_FILTER_ID" ""
check "and an empty one restores the list" "$commands" "$(ui_column "$LC_TABLE_ID" 2)"

rpath_row="$(/usr/bin/awk -F '\t' '$2 == "LC_RPATH" { print; exit }' "$(state_dir)/cmds.tsv")"
omc_table_cell "$LC_TABLE_ID" 1 "$(printf '%s' "$rpath_row" | /usr/bin/cut -f1)"
omc_table_cell "$LC_TABLE_ID" 2 LC_RPATH
omc_table_cell "$LC_TABLE_ID" 4 ""
omc_run OTool.loadcmds.selected
check "the rpath's title" "LC_RPATH" "$(ui_value "$LC_DESC_TITLE_ID")"
check_has "its fields name the path" "@executable_path/../Frameworks" "$(ui_rows "$LC_FIELDS_TABLE_ID")"
check "a command without sections hides the sections" "0" "$(ui_visible "$LC_SECTIONS_GROUP_ID")"

text_row="$(/usr/bin/awk -F '\t' '$4 == "__TEXT" { print; exit }' "$(state_dir)/cmds.tsv")"
omc_table_cell "$LC_TABLE_ID" 1 "$(printf '%s' "$text_row" | /usr/bin/cut -f1)"
omc_table_cell "$LC_TABLE_ID" 2 "$(printf '%s' "$text_row" | /usr/bin/cut -f2)"
omc_table_cell "$LC_TABLE_ID" 4 __TEXT
omc_run OTool.loadcmds.selected
check "the __TEXT segment shows its sections" "1" "$(ui_visible "$LC_SECTIONS_GROUP_ID")"
check "__text among them" "1" "$(ui_column "$LC_SECTIONS_TABLE_ID" 1 | /usr/bin/grep -c -x __text)"
omc_table_cell "$LC_TABLE_ID" 1 ""
omc_run OTool.loadcmds.selected
check "an empty selection clears the description" "Select a load command to see what it does." "$(ui_value "$LC_DESC_TEXT_ID")"

# --------------------------------------------------------------------------
section "Sections: the segment picker starts on __TEXT"
# --------------------------------------------------------------------------
open_window sections "$FIX_APP"
switch_tab 3
check_has "__TEXT is offered" '"__TEXT"' "$(ui_prop "$SEC_SEG_PICKER_ID" options)"
check "and chosen" "__TEXT" "$(state_file sections_seg.txt)"
check "something is shown for its first section" "yes" "$([ -n "$(ui_value "$SEC_EDITOR_ID")" ] && printf yes || printf no)"
check_exists "the full output is kept for Copy" "$(state_dir)/sections_full.txt"

# --------------------------------------------------------------------------
section "Symbols: the table, its filters, and demangling"
# --------------------------------------------------------------------------
open_window symbols "$FIX_APP"
omc_table_cell "$SIDEBAR_TABLE_ID" 3 "$FIX_DYLIB"
omc_run OTool.binary.selected
omc_run OTool.symbols.load
check "the loader waits for its own tab" "" "$(state_file loaded-symbols.sig)"
switch_tab 4
check "the switch loaded it" "$FIX_DYLIB|$(host_arch)" "$(state_file loaded-symbols.sig)"
names="$(ui_column "$SYM_TABLE_ID" 3)"
check "the C function is listed" "1" "$(printf '%s\n' "$names" | /usr/bin/grep -c -x _otfix_add)"
check "and the C++ one, mangled" "1" "$(printf '%s\n' "$names" | /usr/bin/grep -c -x __ZN5otfix5twiceEi)"
total="$(ui_row_count "$SYM_TABLE_ID")"
check "the status counts them" "$total of $total symbols" "$(ui_value "$SYM_STATUS_ID")"
check "nothing selected yet" "Select a symbol to see it demangled" "$(ui_value "$SYM_DEMANGLE_ID")"

omc_control "$SYM_KIND_ID" 4
omc_fire OTool.symbols.filter "$SYM_KIND_ID"
check "Undefined lists the dylib's import" "1" "$(ui_column "$SYM_TABLE_ID" 3 | /usr/bin/grep -c -x _getpid)"
check "and only imports" "yes" \
    "$(ui_column "$SYM_TABLE_ID" 2 | /usr/bin/grep -v -x -E '[Uu]' | /usr/bin/grep -q . && printf no || printf yes)"
check "and none of the dylib's own functions" "0" "$(ui_column "$SYM_TABLE_ID" 3 | /usr/bin/grep -c -x _otfix_add)"
omc_control "$SYM_KIND_ID" 3
omc_fire OTool.symbols.filter "$SYM_FILTER_ID" "TWICE"
check "Exported, filtered case-insensitively" "__ZN5otfix5twiceEi" "$(ui_column "$SYM_TABLE_ID" 3)"
check "and counted" "1 of 1 symbols" "$(ui_value "$SYM_STATUS_ID")"

omc_table_cell "$SYM_TABLE_ID" 3 "__ZN5otfix5twiceEi"
omc_run OTool.symbols.selected
check "a C++ symbol" "C++" "$(ui_value "$SYM_LANG_ID")"
check "demangled by c++filt" "otfix::twice(int)" "$(ui_value "$SYM_DEMANGLE_ID")"
omc_table_cell "$SYM_TABLE_ID" 3 "_otfix_add"
omc_run OTool.symbols.selected
check "a C symbol" "C" "$(ui_value "$SYM_LANG_ID")"
check "shown without its underscore" "otfix_add" "$(ui_value "$SYM_DEMANGLE_ID")"
omc_table_cell "$SYM_TABLE_ID" 3 ""
omc_run OTool.symbols.selected
check "an empty selection says what to do" "Select a symbol to see it demangled" "$(ui_value "$SYM_DEMANGLE_ID")"

# --------------------------------------------------------------------------
section "Disassemble: the functions, their filter, and one function's code"
# --------------------------------------------------------------------------
open_window disasm "$FIX_APP"
omc_table_cell "$SIDEBAR_TABLE_ID" 3 "$FIX_DYLIB"
omc_run OTool.binary.selected
switch_tab 5
check "the switch loaded it" "$FIX_DYLIB|$(host_arch)" "$(state_file loaded-disasm.sig)"
check "both functions" "$(printf '__ZN5otfix5twiceEi\n_otfix_add')" "$(ui_column "$DIS_FUNCS_TABLE_ID" 1 | LC_ALL=C /usr/bin/sort)"
check "counted" "2 of 2 functions" "$(ui_value "$DIS_STATUS_ID")"
check "nothing selected yet" "Select a function to see its disassembly." "$(ui_value "$DIS_EDITOR_ID")"
omc_fire OTool.disasm.filter "$DIS_FILTER_ID" "ADD"
check "the filter narrows the list" "_otfix_add" "$(ui_column "$DIS_FUNCS_TABLE_ID" 1)"
check "and the count" "1 of 1 functions" "$(ui_value "$DIS_STATUS_ID")"
add_row="$(ui_rows "$DIS_FUNCS_TABLE_ID")"
omc_table_cell "$DIS_FUNCS_TABLE_ID" 1 "$(printf '%s' "$add_row" | /usr/bin/cut -f1)"
omc_table_cell "$DIS_FUNCS_TABLE_ID" 2 "$(printf '%s' "$add_row" | /usr/bin/cut -f2)"
omc_run OTool.disasm.selected
code="$(ui_value "$DIS_EDITOR_ID")"
check "the function's code starts with its label" "_otfix_add:" "$(printf '%s\n' "$code" | /usr/bin/head -n 1)"
check "and stops before the next function's label" "0" "$(printf '%s\n' "$code" | /usr/bin/grep -c '^__ZN5otfix5twiceEi:')"
omc_table_cell "$DIS_FUNCS_TABLE_ID" 2 ""
omc_run OTool.disasm.selected
check "an empty selection says what to do" "Select a function to see its disassembly." "$(ui_value "$DIS_EDITOR_ID")"

section "cumulative: no handler misused the window"
check "no undeclared ids" "" "$(ui_unknown_writes)"
check "no table clobbered" "" "$(ui_suspect_writes)"
check "no harness misuse" "" "$(ui_errors)"

omctest_end
