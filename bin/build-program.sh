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
    printf '@launched\ttests.results_per_test\ttests.task_ids\tprograms.stdout\tprograms.structured_errors\n' > "${INTEROP_CALLS}"
fi

input_dir="${1%/}"
bin_dir="$(cd "$(dirname "$0")" && pwd)"

cd "${input_dir}" || exit 1

# HOME is set as in bin/run-program.sh, because Raku stores the module search
# path with each precompiled file and compiles the file again if the path differs.
export HOME='/tmp'

# Checking main.raku loads the modules it uses, and runs any BEGIN block.
# Nothing is listening on the pipes during a build, so their paths are removed.
# Exceptions::Worlds sends a compile error to the calls pipe as data. It is in
# bin, and the Dockerfile precompiles it.
export WORLDS_ERRORS_TO="${INTEROP_CALLS:-}" RAKU_EXCEPTIONS_HANDLER=Worlds
unset INTEROP_CALLS INTEROP_REPLIES

# raku -c compiles main.raku without running it, and precompiles each module it uses.
# The program's folder comes first on the module path, so Raku writes the
# precompiled modules there.
output="$(raku -I. -I"${bin_dir}" -MExceptions::Worlds -c main.raku 2>&1)"
exit_code=$?

# run-program.sh compiles main.raku again, so a warning is printed there.
if [ "${exit_code}" -ne 0 ]; then
    printf '%s\n' "${output}" >&2
fi

exit "${exit_code}"
