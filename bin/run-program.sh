#!/usr/bin/env sh

# Synopsis:
# Run a program once, with the modules that build-program.sh has precompiled.

# Arguments:
# $1: absolute path to the folder that holds main.raku

# Environment:
# INTEROP_CALLS and INTEROP_REPLIES are passed through to the program, if they are set.

# Output:
# The program's own stdout and stderr.
# Exits with the program's exit code.

# Example:
# ./bin/run-program.sh /absolute/path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/run-program.sh /absolute/path/to/program/folder/"
    exit 1
fi

# The program inherits this open end of the calls pipe, so a caller that reads
# the pipe until it closes also reads the program's calls.
if [ -n "${INTEROP_CALLS:-}" ]; then
    exec 9> "${INTEROP_CALLS}"
    printf '@launched\ttests.results_per_test\ttests.task_ids\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\n' >&9
fi

input_dir="${1%/}"
bin_dir="$(cd "$(dirname "$0")" && pwd)"

cd "${input_dir}" || exit 1

# HOME is set as in bin/build-program.sh, so the precompiled modules are used as they are.
export HOME='/tmp'

# The build puts the traced copy of main.raku in .trace. Running it from there
# keeps the file's name, main.raku, in errors and backtraces.
# Exceptions::Worlds sends an error that nothing catches to the calls pipe as data.
# WorldsStdout puts a handle in place of the output that sends each print with its line.
cd .trace || exit 1
export RAKU_EXCEPTIONS_HANDLER=Worlds
exec raku -I.. -I"${bin_dir}" -MExceptions::Worlds -MWorldsStdout main.raku
