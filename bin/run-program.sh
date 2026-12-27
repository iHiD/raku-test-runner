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

input_dir="${1%/}"

cd "${input_dir}" || exit 1

# HOME is set as in bin/build-program.sh, so the precompiled modules are used as they are.
export HOME='/tmp'

exec raku -I. main.raku
