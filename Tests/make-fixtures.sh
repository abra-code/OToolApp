#!/bin/sh
# Tests/make-fixtures.sh - builds the Mach-O files the OTool suites inspect.
#
# Generated rather than committed: a binary checked into the repository says nothing about what is
# in it, while this script states exactly what each fixture contains, which is what the assertions
# read back. Needs the Command Line Tools (clang), as OTool itself does.
#
# Usage: make-fixtures.sh <dest-dir>
#
# Builds, in <dest-dir>:
#   Fixture.app/Contents/Info.plist                 CFBundleExecutable = Fixture
#   Fixture.app/Contents/MacOS/Fixture              executable, arm64 + x86_64, LC_RPATH
#                                                   @executable_path/../Frameworks; links
#                                                   @rpath/libotfix.dylib (shipped) and
#                                                   @rpath/libotgone.dylib (not shipped: missing)
#   Fixture.app/Contents/Frameworks/libotfix.dylib  dylib, arm64 + x86_64, install name
#                                                   @rpath/libotfix.dylib; exports otfix_add (C)
#                                                   and otfix::twice(int) (C++); imports getpid
#   Fixture.app/Contents/Resources/notes.txt        not Mach-O: discovery must leave it out
#   thin                                            a standalone executable, arm64 only
#   Empty/notes.txt                                 a folder with no Mach-O in it
#
# Exit status: 0 built, 1 a step failed (the step is named on stderr).

dest="$1"
if [ -z "$dest" ]; then
    printf 'usage: make-fixtures.sh <dest-dir>\n' >&2
    exit 1
fi

fail() {
    printf 'make-fixtures: %s\n' "$1" >&2
    exit 1
}

archs="-arch arm64 -arch x86_64"
src="$dest/src"
app="$dest/Fixture.app"
/bin/mkdir -p "$src" "$app/Contents/MacOS" "$app/Contents/Frameworks" "$app/Contents/Resources" "$dest/Empty"
status=$?
[ "$status" -eq 0 ] || fail "could not create the folders in $dest"

/bin/cat > "$src/otfix.cpp" <<'CPP'
// The shipped library: one C function and one C++ function, so the Symbols tab has a symbol of
// each language to demangle, and one import (getpid), so its Undefined filter has a row to show.
#include <unistd.h>
namespace otfix { int twice(int value) { return value * 2; } }
extern "C" int otfix_add(int a, int b) { return otfix::twice(a) / 2 + b + (getpid() < 0); }
CPP
/bin/cat > "$src/otgone.c" <<'C'
/* Linked against, then not shipped: the Libraries tab must mark it missing. */
int otgone_value(void) { return 42; }
C
/bin/cat > "$src/main.c" <<'C'
int otfix_add(int a, int b);
int otgone_value(void);
int otfix_main_helper(int value) { return otfix_add(value, 1); }
int main(void) { return otfix_main_helper(otgone_value()) == 0; }
C
/bin/cat > "$src/thin.c" <<'C'
int main(void) { return 0; }
C

# shellcheck disable=SC2086
/usr/bin/clang++ $archs -dynamiclib -install_name @rpath/libotfix.dylib \
    -o "$app/Contents/Frameworks/libotfix.dylib" "$src/otfix.cpp"
status=$?
[ "$status" -eq 0 ] || fail "clang++ could not build libotfix.dylib"

# shellcheck disable=SC2086
/usr/bin/clang $archs -dynamiclib -install_name @rpath/libotgone.dylib \
    -o "$src/libotgone.dylib" "$src/otgone.c"
status=$?
[ "$status" -eq 0 ] || fail "clang could not build libotgone.dylib"

# shellcheck disable=SC2086
/usr/bin/clang $archs -o "$app/Contents/MacOS/Fixture" "$src/main.c" \
    -L"$app/Contents/Frameworks" -lotfix -L"$src" -lotgone \
    -Wl,-rpath,@executable_path/../Frameworks
status=$?
[ "$status" -eq 0 ] || fail "clang could not build the Fixture executable"

/usr/bin/clang -arch arm64 -o "$dest/thin" "$src/thin.c"
status=$?
[ "$status" -eq 0 ] || fail "clang could not build the thin executable"

/usr/bin/plutil -create xml1 "$app/Contents/Info.plist"
status=$?
[ "$status" -eq 0 ] || fail "plutil could not create Info.plist"
/usr/bin/plutil -insert CFBundleExecutable -string Fixture "$app/Contents/Info.plist"
status=$?
[ "$status" -eq 0 ] || fail "plutil could not write CFBundleExecutable"

printf 'not a binary\n' > "$app/Contents/Resources/notes.txt"
printf 'not a binary either\n' > "$dest/Empty/notes.txt"
exit 0
