#!/usr/bin/env bash

# Synopsis:
# Run a student's program once.
# The caller sets INTEROP_CALLS and INTEROP_REPLIES to the paths of two named
# pipes, and the program's library uses them.

# Arguments:
# $1: path to the directory that holds main.lua

# Output:
# The program's own output, error output and exit code.

# Example:
# ./bin/run-program.sh path/to/program/directory/

set -euo pipefail

if [[ -z "${1:-}" ]]; then
  >&2 echo "usage: ./bin/run-program.sh path/to/program/directory/"
  exit 1
fi

# The program inherits this open end of the calls pipe, so a caller that reads
# the pipe until it closes also reads the program's calls.
if [ -n "${INTEROP_CALLS:-}" ]; then
    exec 9> "${INTEROP_CALLS}"
    printf '@launched\ttests.results_per_test\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\n' >&9
fi

bin_dir="$(cd "$(dirname "${0}")" && pwd)"
# Lua loads program/stdout_per_line.lua and program/trace_lines.lua before
# main.lua. They send each print, and each line of main.lua that runs, to the
# caller.
program_dir="$(cd "$(dirname "${0}")/../program" && pwd)"

cd "${1}"
LUA_PATH="${program_dir}/?.lua;;" exec lua -l stdout_per_line -l trace_lines "${bin_dir}/run-program.lua"
