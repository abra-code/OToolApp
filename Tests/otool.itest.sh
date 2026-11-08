# Tests/otool.itest.sh - OTool through the real engine (appletbuilder itest, OMC 5.5).
#
# The omctest suites (*.test.sh) run OTool's handlers one at a time against a virtual window; this
# file launches the applet itself and drives its real window over the bridge: the launch's open
# panel, a window opened on a bundle with its sidebar and header filled by the LoadableViews'
# handlers, a tab switch, and the window's state removed when it closes. The binaries are the
# suite's own, built by make-fixtures.sh beside this file (it needs clang, as OTool needs the
# Command Line Tools); otool, nm and lipo only read them.

tests_dir="$(/usr/bin/dirname "${BASH_SOURCE[0]}")"
eval "$(/usr/bin/sed -n 's/^\([A-Z][A-Z0-9_]*_ID\)=\([0-9][0-9]*\)$/\1=\2/p' \
    "$ITEST_APP/Contents/Resources/Scripts/lib.otool.sh")"
check "the view ids imported from lib.otool.sh" "10 17 20 202 210 30 70 73" \
    "$SIDEBAR_TABLE_ID $REVEAL_BTN_ID $TAB_VIEW_ID $HEADER_NAME_ID $ARCH_PICKER_ID $LIBS_TABLE_ID $SYM_TABLE_ID $SYM_STATUS_ID"
SYMBOLS_TAB_ID=405 # Content.json: the Libraries tab is 401, Symbols the fifth

FIXTURES="$ITEST_WORK/fixtures"
FIX_APP="$FIXTURES/Fixture.app"
/bin/sh "$tests_dir/make-fixtures.sh" "$FIXTURES"
check "the fixtures were built (make-fixtures.sh, needs clang)" "0" "$?"

property() { # <window> <view-id> <name> -> the view's property as the bridge gives it (JSON)
    itest_call actionui.getProperty "{\"window\": \"$1\", \"viewID\": $2, \"name\": \"$3\"}"
}
rows() { # <window> <view-id> -> the table's rows (JSON)
    itest_call actionui.getRows "{\"window\": \"$1\", \"viewID\": $2}"
}
state_of() { # <window> -> its state folder (lib.otool.sh state_dir)
    printf '%s' "$ITEST_TMPDIR/otool-state-$1"
}
# Waits up to <seconds> for <predicate command> to succeed. The tab loaders run as the views load,
# after the launch command itself has ended.
wait_until() { # <seconds> <command...>
    local _deadline=$(( SECONDS + $1 ))
    shift
    while [ "$SECONDS" -lt "$_deadline" ]; do
        "$@" && return 0
        /bin/sleep 0.25
    done
    "$@"
}
has_rows() { # <window> <view-id>
    case "$(rows "$1" "$2" 2>/dev/null)" in
        ''|'[]') return 1 ;;
    esac
    return 0
}

section "A bare launch asks for something to inspect"
# The main command takes a file or folder; with none the engine asks, and with no answer queued
# the harness cancels the panel, so no window opens.
itest_wait_idle 60
check "an open panel" "open" "$(itest_panel last kind)"
check "canceled" "true" "$(itest_panel last canceled)"
check "so no window opened" "" "$(itest_windows)"

section "A bundle opened with the app gets a window on its Mach-O files"
itest_run OTool --file "$FIX_APP" > /dev/null
itest_wait_idle 60
window="$(itest_windows)"
check "one window" "1" "$(printf '%s\n' "$window" | /usr/bin/grep -c .)"
wait_until 30 has_rows "$window" "$SIDEBAR_TABLE_ID"
check "the sidebar was filled" "0" "$?"
sidebar="$(rows "$window" "$SIDEBAR_TABLE_ID")"
check_contains "with the executable" '"Fixture"' "$sidebar"
check_contains "and the library inside the bundle" '"libotfix.dylib"' "$sidebar"
check "discovery left out what is not Mach-O" "" "$(printf '%s' "$sidebar" | /usr/bin/grep -F 'notes.txt')"
check "the header names the executable" "Fixture" "$(itest_value "$window" "$HEADER_NAME_ID")"
check "the fat binary gets the architecture picker" '["x86_64","arm64"]' \
    "$(property "$window" "$ARCH_PICKER_ID" options | /usr/bin/tr -d ' ')"
check "Reveal is enabled" "false" "$(property "$window" "$REVEAL_BTN_ID" disabled)"
# The Libraries tab loads beside the header; it used to discard its work when the header chose the
# slice after the tab had started (lib.otool.sh seed_window_state).
wait_until 30 has_rows "$window" "$LIBS_TABLE_ID"
check "the Libraries tab loaded" "0" "$?"
libraries="$(rows "$window" "$LIBS_TABLE_ID")"
check_contains "with the library shipped in the bundle" "@rpath/libotfix.dylib" "$libraries"
check_contains "the one that is not" "@rpath/libotgone.dylib" "$libraries"
check_contains "and the system" "/usr/lib/libSystem.B.dylib" "$libraries"

section "The Symbols tab loads when it is chosen"
# As a click on the tab does: the TabView shows the tab, whose LoadableView then loads, and the
# tab's actionID fires. A click alone (itest_click) fires the action but leaves the tab unshown, so
# the TabView's value (0-based) comes first. Its loader then runs before the tab is current, and
# skips; the tab switch chains it again.
itest_set_value "$window" "$TAB_VIEW_ID" 4 > /dev/null
itest_wait_idle 60
check "the tab runs the tab switch" "OTool.tab.changed" "$(itest_click "$window" "$SYMBOLS_TAB_ID")"
itest_wait_idle 60
wait_until 30 has_rows "$window" "$SYM_TABLE_ID"
check "its table was filled" "0" "$?"
check_contains "with the executable's own function" "_otfix_main_helper" "$(rows "$window" "$SYM_TABLE_ID")"
check_contains "and its status counts them" " symbols" "$(itest_value "$window" "$SYM_STATUS_ID")"
check "the window remembers the tab" "4" "$(/bin/cat "$(state_of "$window")/curtab.txt" 2>/dev/null)"

section "Closing the window removes its state"
check "the window has state" "yes" "$([ -d "$(state_of "$window")" ] && printf yes || printf no)"
itest_close "$window" > /dev/null
itest_wait_idle 60
check "its state is gone" "no" "$([ -d "$(state_of "$window")" ] && printf yes || printf no)"
check "and so is the window" "" "$(itest_windows)"
