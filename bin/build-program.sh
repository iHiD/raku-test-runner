#!/usr/bin/env sh

# Synopsis:
# Precompile a program's modules, once, so that run-program.sh can run it many times.

# Arguments:
# $1: absolute path to the folder that holds main.raku

# Output:
# Writes the precompiled modules to a .precomp folder in the program's folder.
# Prints nothing if main.raku and the modules it uses compile.
# Prints the compiler's messages and exits with its exit code if they don't.

# Example:
# ./bin/build-program.sh /absolute/path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/build-program.sh /absolute/path/to/program/folder/"
    exit 1
fi

if [ -n "${INTEROP_CALLS:-}" ]; then
    printf '@launched\ttests.results_per_test\ttests.task_ids\tprograms.stdout\tprograms.executed_lines\n' > "${INTEROP_CALLS}"
fi

input_dir="${1%/}"
bin_dir="$(cd "$(dirname "$0")" && pwd)"

cd "${input_dir}" || exit 1

# HOME is set as in bin/run-program.sh, because Raku stores the module search
# path with each precompiled file and compiles the file again if the path differs.
export HOME='/tmp'

# Nothing is listening on the pipes during a build, so their paths are removed.
unset INTEROP_CALLS INTEROP_REPLIES

# WorldsLineTrace and WorldsTraceLines are in bin, and the Dockerfile
# precompiles them. The program's folder comes first on the module path, so
# Raku writes the precompiled copies of its own modules there. Raku files each
# precompiled module under the path given to -I, so every step names the
# folder the same way.
program_dir="$(pwd)"

# .trace/main.raku is main.raku with calls that send each line it runs, and
# bin/run-program.sh runs it. bin/trace-lines.raku writes it, and checks that it
# compiles, which runs any BEGIN block and precompiles each module it uses. If
# that works, main.raku compiles too, so the build stops there.
mkdir -p .trace
if raku -I"${program_dir}" -I"${bin_dir}" "${bin_dir}/trace-lines.raku" main.raku .trace/main.raku > /dev/null 2>&1; then
    exit 0
fi

# Otherwise main.raku is checked as it is, so any error names the student's own
# code. raku -c compiles main.raku without running it, and precompiles each
# module it uses.
output="$(raku -I"${program_dir}" -I"${bin_dir}" -c main.raku 2>&1)"
exit_code=$?

# run-program.sh compiles main.raku again, so a warning is printed there.
if [ "${exit_code}" -ne 0 ]; then
    printf '%s\n' "${output}" >&2
    exit "${exit_code}"
fi

# main.raku compiles but can't be traced, so it runs untraced.
cp main.raku .trace/main.raku
