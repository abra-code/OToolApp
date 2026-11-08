# Tests/lib.test.otool.sh - OTool's own test vocabulary, for omctest.
#
# Sourced after omctest.sh by every Tests/*.test.sh file. Holds what the harness has no business
# knowing: where this applet keeps a window's state, how its tables are shaped, and how a window
# is opened the way the engine opens it (the INIT_SUBCOMMAND_ID, then the two LoadableViews'
# viewDidLoad handlers).
#
# OTool drives the real otool, nm and lipo, which only read, so nothing here stubs them. The
# binaries they read are the suite's own, built by make-fixtures.sh into each file's work folder.

# API 4: named pasteboards and the diagnostic logs carried across ui_reset.
if [ "${OMCTEST_API_VERSION:-0}" -lt 4 ]; then
    printf 'lib.test.otool: needs omctest API 4 or newer, found %s\n' "${OMCTEST_API_VERSION:-none}" >&2
    exit 1
fi

APP_SCRIPTS="$OMC_APP_BUNDLE_PATH/Contents/Resources/Scripts"
APP_LIB="$APP_SCRIPTS/lib.otool.sh"

# ---------------------------------------------------------------------------
# View ids, imported from the applet rather than restated
# ---------------------------------------------------------------------------

eval "$(/usr/bin/sed -n 's/^\([A-Z][A-Z0-9_]*_ID\)=\([0-9][0-9]*\)$/\1=\2/p' "$APP_LIB")"

# A renamed constant would otherwise expand to nothing and fail check by check with no hint why.
for _required in SIDEBAR_FILTER_ID SIDEBAR_TABLE_ID REVEAL_BTN_ID HEADER_ICON_ID HEADER_NAME_ID \
                 HEADER_PATH_ID ARCH_PICKER_ID LIBS_TABLE_ID LIBS_INSTALL_NAME_ID HDR_TABLE_ID \
                 FAT_GROUP_ID FAT_TABLE_ID LC_FILTER_ID LC_TABLE_ID LC_FIELDS_TABLE_ID \
                 LC_SECTIONS_GROUP_ID LC_SECTIONS_TABLE_ID LC_DESC_TITLE_ID LC_DESC_TEXT_ID \
                 SEC_SEG_PICKER_ID SEC_SECT_PICKER_ID SEC_EDITOR_ID DIS_EDITOR_ID DIS_FILTER_ID \
                 DIS_FUNCS_TABLE_ID DIS_STATUS_ID SYM_TABLE_ID SYM_FILTER_ID SYM_KIND_ID \
                 SYM_STATUS_ID SYM_DEMANGLE_ID SYM_LANG_ID; do
    eval "_value=\${$_required}"
    if [ -z "$_value" ]; then
        printf 'lib.test.otool: %s did not import from lib.otool.sh\n' "$_required" >&2
        exit 1
    fi
done
unset _required _value

# The per-Tab element ids: Libraries is 401, and each tab after it adds one (OTool.tab.changed
# derives the tab index as the id minus 401). Not named in lib.otool.sh, so pinned here and checked
# against the window's JSON by 10-window.
FIRST_TAB_ID=401

# ---------------------------------------------------------------------------
# The window's state, computed the way the applet computes it
# ---------------------------------------------------------------------------

state_dir() { # -> the current window's state folder (lib.otool.sh state_dir; may not exist)
    printf '%s' "${TMPDIR:-/tmp}/otool-state-${OMC_ACTIONUI_WINDOW_UUID}"
}

state_file() { # <name> -> its contents, empty when absent
    /bin/cat "$(state_dir)/$1" 2>/dev/null
}

# The Libraries tab's markers (lib.otool.sh lib_status_marker), spelled as their UTF-8 bytes so
# the suite stays ASCII: U+2713 CHECK MARK (found), U+2717 BALLOT X (missing).
MARK_FOUND="$(printf '\342\234\223')"
MARK_MISSING="$(printf '\342\234\227')"

# Column <n> (1-based) of every row the table last received, one per line.
ui_column() { # <view-id> <n>
    ui_rows "$1" | /usr/bin/cut -f "$2"
}

# ---------------------------------------------------------------------------
# Fixtures (make-fixtures.sh), built once per test file into its work folder
# ---------------------------------------------------------------------------

FIXTURES="$OMCTEST_WORK/fixtures"
FIX_APP="$FIXTURES/Fixture.app"
FIX_EXE="$FIX_APP/Contents/MacOS/Fixture"
FIX_DYLIB="$FIX_APP/Contents/Frameworks/libotfix.dylib"
FIX_THIN="$FIXTURES/thin"
FIX_EMPTY="$FIXTURES/Empty"

build_fixtures() { # -> status 0 when the fixtures are there
    [ -f "$FIX_EXE" ] && [ -f "$FIX_THIN" ] && return 0
    /bin/sh "$OMCTEST_TESTS/make-fixtures.sh" "$FIXTURES"
}

# The architecture the window starts on for a fat binary: the host's slice
# (lib.otool.sh choose_arch). The fixtures have both of a Mac's.
host_arch() {
    /usr/bin/uname -m
}

# ---------------------------------------------------------------------------
# Opening a window, as the engine does
# ---------------------------------------------------------------------------

# A fresh window on <path>: a new window id, then OTool.init (INIT_SUBCOMMAND_ID), then the
# sidebar's and the content's viewDidLoad handlers, in the order the window loads them.
open_window() { # <name> <path>
    omc_window_switch "$1"
    ui_reset
    chains_reset
    omc_reset_controls
    omc_object "$2"
    omc_run OTool.init
    omc_run OTool.sidebar.load
    omc_run OTool.content.load
}

# Switch to tab <index> (0 = Libraries) as its Tab element does, then run the loader it chains.
switch_tab() { # <index>
    chains_reset
    omc_trigger "$((FIRST_TAB_ID + $1))"
    omc_run OTool.tab.changed
    omc_drain_chain
}

check_preconditions() {
    check "the fixtures were built (make-fixtures.sh, needs clang)" "yes" \
        "$(build_fixtures && printf yes || printf no)"
    check "the fixture executable has both slices" "x86_64 arm64" "$(/usr/bin/lipo -archs "$FIX_EXE" 2>/dev/null)"
}

# <haystack> contains <needle>, as a plain substring.
check_has() { # <description> <needle> <haystack>
    case "$3" in
        *"$2"*) check "$1" "yes" "yes" ;;
        *) check "$1" "contains [$2]" "$3" ;;
    esac
}
