#!/bin/sh
# Tests/10-window.test.sh - the window as it opens: discovery of the Mach-O files in what was
# opened, the sidebar, the header with its architecture picker, and the routing between binaries,
# architectures and tabs.
. "${OMCTEST_LIB:?set OMCTEST_LIB, or run via: appletbuilder test}"
. "$OMCTEST_TESTS/lib.test.otool.sh"

section "preconditions"
check_preconditions
check "the Tab element ids start where the suite expects" "yes" \
    "$(/usr/bin/grep -q -E "\"id\" *: *$FIRST_TAB_ID([^0-9]|$)" "$OMC_APP_BUNDLE_PATH/Contents/Resources/Base.lproj/Content.json" && printf yes || printf no)"

# --------------------------------------------------------------------------
section "an app bundle: every Mach-O inside, the main executable first"
# --------------------------------------------------------------------------
open_window bundle "$FIX_APP"
check_status "the window's handlers ran" 0
check "discovery is done" "yes" "$([ -f "$(state_dir)/binaries.tsv" ] && printf yes || printf no)"
check "two binaries, the executable first" \
    "$(printf 'Fixture\texecute\t%s\nlibotfix.dylib\tdylib\t%s' "$FIX_EXE" "$FIX_DYLIB")" \
    "$(state_file binaries.tsv)"
check "notes.txt is not one of them" "0" "$(/usr/bin/grep -c 'notes.txt' "$(state_dir)/binaries.tsv")"
check "the executable is the current binary" "$FIX_EXE" "$(state_file current.txt)"
check "on the first tab" "0" "$(state_file curtab.txt)"
check "the window is titled after what was opened" "Fixture.app" "$(ui_title)"
check "the sidebar lists both" "2" "$(ui_row_count "$SIDEBAR_TABLE_ID")"
check "with the executable highlighted" "0" "$(ui_selection "$SIDEBAR_TABLE_ID")"
check "Reveal is enabled" "1" "$(ui_enabled "$REVEAL_BTN_ID")"

section "the header names the binary, and a fat binary gets the architecture picker"
check "its name" "Fixture" "$(ui_value "$HEADER_NAME_ID")"
check "its folder" "$FIX_APP/Contents/MacOS" "$(ui_value "$HEADER_PATH_ID")"
check "an executable's icon" '"apple.terminal.fill"' "$(ui_prop "$HEADER_ICON_ID" systemName)"
check "the picker offers both slices" '["x86_64","arm64"]' "$(ui_prop "$ARCH_PICKER_ID" options)"
check "and shows" "1" "$(ui_visible "$ARCH_PICKER_ID")"
check "the host's slice is chosen" "$(host_arch)" "$(state_file arch.txt)"
check "by its 1-based index" "$([ "$(host_arch)" = "x86_64" ] && printf 1 || printf 2)" "$(ui_value "$ARCH_PICKER_ID")"

section "the slice is chosen before any view loads"
# Every tab loader captures binary|arch as it starts and discards its work if that changed by the
# time it is done. The Libraries tab loads beside the header, so the header must not be the one to
# pick the slice: OTool.init does, before the views' handlers can start.
omc_window_switch seeded
ui_reset
omc_object "$FIX_APP"
omc_run OTool.init
check "init alone chose the host's slice" "$(host_arch)" "$(state_file arch.txt)"
check "and the header keeps it" "$(host_arch)" "$(omc_run OTool.content.load; state_file arch.txt)"

# --------------------------------------------------------------------------
section "a thin binary opened by itself: no picker"
# --------------------------------------------------------------------------
open_window thin "$FIX_THIN"
check "the file itself is the one binary" "$(printf 'thin\texecute\t%s' "$FIX_THIN")" "$(state_file binaries.tsv)"
check "the picker is hidden" "0" "$(ui_visible "$ARCH_PICKER_ID")"
check "and no architecture is passed to the tools" "" "$(state_file arch.txt)"

# --------------------------------------------------------------------------
section "a folder with no Mach-O in it says so"
# --------------------------------------------------------------------------
open_window empty "$FIX_EMPTY"
check "discovery finished empty" "yes" \
    "$([ -f "$(state_dir)/binaries.tsv" ] && [ ! -s "$(state_dir)/binaries.tsv" ] && printf yes || printf no)"
check "the header says so" "No Mach-O binaries found" "$(ui_value "$HEADER_NAME_ID")"
check "the sidebar is empty" "0" "$(ui_row_count "$SIDEBAR_TABLE_ID")"
check "Reveal was never enabled" "" "$(ui_enabled "$REVEAL_BTN_ID")"

# --------------------------------------------------------------------------
section "the sidebar filter narrows the list, and an empty filter restores it"
# --------------------------------------------------------------------------
open_window filter "$FIX_APP"
omc_fire OTool.sidebar.filter "$SIDEBAR_FILTER_ID" "OTFIX"
check "case-insensitive" "libotfix.dylib" "$(ui_column "$SIDEBAR_TABLE_ID" 1)"
omc_fire OTool.sidebar.filter "$SIDEBAR_FILTER_ID" "no such binary"
check "nothing matches" "0" "$(ui_row_count "$SIDEBAR_TABLE_ID")"
omc_fire OTool.sidebar.filter "$SIDEBAR_FILTER_ID" ""
check "cleared" "2" "$(ui_row_count "$SIDEBAR_TABLE_ID")"
check "the filter left the state alone" "$FIX_EXE" "$(state_file current.txt)"

# --------------------------------------------------------------------------
section "choosing another binary in the sidebar switches the header and reloads the tab"
# --------------------------------------------------------------------------
open_window select "$FIX_APP"
: > "$(state_dir)/loaded-libs.sig"
chains_reset
omc_table_cell "$SIDEBAR_TABLE_ID" 1 "libotfix.dylib"
omc_table_cell "$SIDEBAR_TABLE_ID" 3 "$FIX_DYLIB"
omc_run OTool.binary.selected
check "the dylib is current" "$FIX_DYLIB" "$(state_file current.txt)"
check "the header follows" "libotfix.dylib" "$(ui_value "$HEADER_NAME_ID")"
check "with a dylib's icon" '"shippingbox.fill"' "$(ui_prop "$HEADER_ICON_ID" systemName)"
check "every tab is stale again" "no" "$([ -f "$(state_dir)/loaded-libs.sig" ] && printf yes || printf no)"
check "and the visible tab reloads" "1" "$(chain_asked OTool.libs.load)"
chains_reset
omc_run OTool.binary.selected
check "choosing it again does nothing" "0" "$(chain_asked OTool.libs.load)"
omc_table_cell "$SIDEBAR_TABLE_ID" 3 ""
omc_run OTool.binary.selected
check "an empty selection disables Reveal" "0" "$(ui_enabled "$REVEAL_BTN_ID")"
check "and keeps the binary" "$FIX_DYLIB" "$(state_file current.txt)"

# --------------------------------------------------------------------------
section "the architecture picker switches the slice every tab reads"
# --------------------------------------------------------------------------
open_window arch "$FIX_APP"
other="$([ "$(host_arch)" = "x86_64" ] && printf arm64 || printf x86_64)"
other_index="$([ "$other" = "x86_64" ] && printf 1 || printf 2)"
: > "$(state_dir)/loaded-libs.sig"
chains_reset
omc_fire OTool.arch.changed "$ARCH_PICKER_ID" "$other_index"
check "the other slice is current" "$other" "$(state_file arch.txt)"
check "the tabs are stale" "no" "$([ -f "$(state_dir)/loaded-libs.sig" ] && printf yes || printf no)"
check "the visible tab reloads" "1" "$(chain_asked OTool.libs.load)"
chains_reset
omc_fire OTool.arch.changed "$ARCH_PICKER_ID" "$other"
check "the same slice again reloads nothing" "0" "$(chain_asked OTool.libs.load)"
omc_fire OTool.arch.changed "$ARCH_PICKER_ID" "9"
check "an index past the options is ignored" "$other" "$(state_file arch.txt)"
omc_fire OTool.arch.changed "$ARCH_PICKER_ID" "ppc"
check "and so is a name that is not one" "$other" "$(state_file arch.txt)"
omc_fire OTool.arch.changed "$ARCH_PICKER_ID" "$(host_arch)"
check "a name works as well as an index" "$(host_arch)" "$(state_file arch.txt)"

# --------------------------------------------------------------------------
section "switching tabs remembers the tab and chains its loader"
# --------------------------------------------------------------------------
open_window tabs "$FIX_APP"
chains_reset
omc_trigger "$((FIRST_TAB_ID + 4))"
omc_run OTool.tab.changed
check "the Symbols tab's own event" "4" "$(state_file curtab.txt)"
check "chains the symbols loader" "1" "$(chain_asked OTool.symbols.load)"
chains_reset
omc_trigger "$TAB_VIEW_ID" "" "4"
omc_run OTool.tab.changed
check "the TabView's event for the same switch does nothing more" "0" "$(chain_asked OTool.symbols.load)"
omc_trigger "$TAB_VIEW_ID" "" "1"
omc_run OTool.tab.changed
check "the TabView's event alone switches too" "1" "$(state_file curtab.txt)"
check "and chains the headers loader" "1" "$(chain_asked OTool.headers.load)"
chains_reset
omc_trigger "$TAB_VIEW_ID" "" "x"
omc_run OTool.tab.changed
check "a context that is not an index is ignored" "1" "$(state_file curtab.txt)"
check "with nothing chained" "0" "$(chain_asked OTool.headers.load)"

# --------------------------------------------------------------------------
section "closing the window removes its state, quitting removes every window's"
# --------------------------------------------------------------------------
open_window closing "$FIX_APP"
closing_state="$(state_dir)"
check_exists "the window has state" "$closing_state"
omc_run OTool.cancel
check_absent "closing removed it" "$closing_state"
open_window quitting "$FIX_APP"
quitting_state="$(state_dir)"
check_exists "another window has state" "$quitting_state"
/usr/bin/touch "${TMPDIR:-/tmp}/otool-help-target"
omc_run app.will.terminate
check_absent "quitting removed it" "$quitting_state"
check_absent "and the help window's handoff" "${TMPDIR:-/tmp}/otool-help-target"

section "cumulative: no handler misused the window"
check "no undeclared ids" "" "$(ui_unknown_writes)"
check "no table clobbered" "" "$(ui_suspect_writes)"
check "no harness misuse" "" "$(ui_errors)"

omctest_end
