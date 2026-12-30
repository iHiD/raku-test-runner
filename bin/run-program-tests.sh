#!/usr/bin/env bash

# Synopsis:
# Test bin/build-program.sh and bin/run-program.sh with the programs in
# program-tests, and a stand-in for the caller on the other end of the two
# named pipes.

# Output:
# One line per test, and the differences for each test that fails.

# Example:
# ./bin/run-program-tests.sh

set -uo pipefail

# bin/run-program.sh sends this line before the program starts.
launched=$'@launched\ttests.results_per_test\ttests.task_ids\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\n'
exit_code=0

function fail {
  echo "${1}: failed"
  shift
  printf '%s\n' "$@"
  exit_code=1
}

# Each program is built in a copy of its folder, so the tests write nothing
# outside the temporary directory.
maze_dir="$(mktemp -d)"
cp program-tests/maze/* "${maze_dir}"
broken_dir="$(mktemp -d)"
cp program-tests/does-not-compile/* "${broken_dir}"

# Runs the built program, answers each call with the next argument (or "ok"
# once they run out), and compares the calls, the output and the exit code.
function check {
  local name="${1}" expected_calls="${2}" expected_output="${3}" expected_exit_code="${4}"
  shift 4
  local work_dir line calls="" output actual_exit_code
  work_dir="$(mktemp -d)"
  mkfifo "${work_dir}/calls" "${work_dir}/replies"

  INTEROP_CALLS="${work_dir}/calls" INTEROP_REPLIES="${work_dir}/replies" \
    bin/run-program.sh "${program_dir:-${maze_dir}}" > "${work_dir}/output" 2>&1 &
  local pid=$!

  exec 3< "${work_dir}/calls" 4> "${work_dir}/replies"
  while IFS= read -r line <&3; do
    calls+="${line}"$'\n'
    [[ "${line}" == @* ]] && continue
    printf '%b\n' "${1:-ok}" >&4
    shift || true
  done
  exec 3<&- 4>&-

  wait "${pid}"
  actual_exit_code=$?
  output="$(cat "${work_dir}/output")"

  if [[ "${calls}" == "${expected_calls}" && "${output}" == "${expected_output}" && "${actual_exit_code}" == "${expected_exit_code}" ]]; then
    echo "${name}: passed"
  else
    fail "${name}" \
      "calls: expected $(printf '%q' "${expected_calls}"), got $(printf '%q' "${calls}")" \
      "output: expected $(printf '%q' "${expected_output}"), got $(printf '%q' "${output}")" \
      "exit code: expected ${expected_exit_code}, got ${actual_exit_code}"
  fi
}

name="a program builds with no output and its modules are precompiled"
build_output="$(bin/build-program.sh "${maze_dir}" 2>&1)"
build_exit_code=$?
if [[ "${build_exit_code}" == 0 && -z "${build_output}" && -d "${maze_dir}/.precomp" ]]; then
  echo "${name}: passed"
else
  fail "${name}" "exit code: ${build_exit_code}" "output: ${build_output}"
fi

check "calls carry their lines and replies reach the program" \
  "${launched}"$'@line_started\t3\nprogram_started\t0\nmove\t3\n@line_started\t4\ncan_move\t4\n@line_started\t5\nturn_left\t5\n@line_started\t10\n@stdout_written\t10\tfinished\\n\n@line_started\t11\n' "" 3 \
  'ok' 'ok' 'ok\ttrue' 'ok'

check "a false reply takes the other branch" \
  "${launched}"$'@line_started\t3\nprogram_started\t0\nmove\t3\n@line_started\t4\ncan_move\t4\n@line_started\t8\nturn_right\t8\n@line_started\t10\n@stdout_written\t10\tfinished\\n\n@line_started\t11\n' "" 3 \
  'ok' 'ok' 'ok\tfalse' 'ok'

check "an error reply stops the program with exit code 1" \
  "${launched}"$'@line_started\t3\nprogram_started\t0\nmove\t3\n' "" 1 \
  'ok' 'error\tYou walked into a wall'

check "a done reply stops the program with exit code 0" \
  "${launched}"$'@line_started\t3\nprogram_started\t0\nmove\t3\n' "" 0 \
  'ok' 'done'

lines_dir="$(mktemp -d)"
cp program-tests/lines/* "${lines_dir}"
bin/build-program.sh "${lines_dir}" > /dev/null 2>&1
program_dir="${lines_dir}" check "each line that runs, and each variable that a line sets" \
  "$(cat program-tests/lines/expected_calls.txt)"$'\n' "" 0 'ok' 'ok' 'ok' 'ok\ttrue'

# The trace leaves the statements inside brackets alone, because a call put in
# front of them would become part of the list or the index.
brackets_dir="$(mktemp -d)"
cp program-tests/maze/Interop.rakumod program-tests/maze/Maze.rakumod "${brackets_dir}"
printf 'use Maze;\n\nmy @steps = [1, 2];\nsay @steps[1];\nmove;\n' > "${brackets_dir}/main.raku"
bin/build-program.sh "${brackets_dir}" > /dev/null 2>&1
program_dir="${brackets_dir}" check "a list and an index keep their values" \
  "${launched}"$'@line_started\t3\n@variable_changed\t3\t@steps\t[1, 2]\n@line_started\t4\n@stdout_written\t4\t2\\n\n@line_started\t5\nprogram_started\t0\nmove\t5\n' "" 0

# A `use v6` line must stay first, and a pod block must start its own line,
# so the trace puts no call in front of either.
version_dir="$(mktemp -d)"
cp program-tests/maze/Interop.rakumod program-tests/maze/Maze.rakumod "${version_dir}"
printf 'use v6.d;\nuse Maze;\n\n=begin pod\nWalks one step.\n=end pod\n\nmy $steps = 1;\nmove;\n' > "${version_dir}/main.raku"
bin/build-program.sh "${version_dir}" > /dev/null 2>&1
program_dir="${version_dir}" check "a program with use v6 and a pod block is traced" \
  "${launched}"$'@line_started\t8\n@variable_changed\t8\t$steps\t1\n@line_started\t9\nprogram_started\t0\nmove\t9\n' "" 0

# After `unit module`, the rest of the file is the module's body, and it runs
# as the program, so its lines are traced too.
module_dir="$(mktemp -d)"
cp program-tests/maze/Interop.rakumod program-tests/maze/Maze.rakumod "${module_dir}"
printf 'unit module Walker;\nuse Maze;\n\nsub walk { move }\n\nwalk;\n' > "${module_dir}/main.raku"
bin/build-program.sh "${module_dir}" > /dev/null 2>&1
program_dir="${module_dir}" check "a program that starts with unit module is traced" \
  "${launched}"$'@line_started\t1\n@line_started\t4\n@line_started\t6\n@line_started\t4\nprogram_started\t0\nmove\t4\n' "" 0

# The build traces the program first, and checks main.raku itself only when
# that fails, so an error still names the student's own line.
syntax_dir="$(mktemp -d)"
cp program-tests/maze/Interop.rakumod program-tests/maze/Maze.rakumod "${syntax_dir}"
printf 'use Maze;\n\nmy $steps = ;\nmove;\n' > "${syntax_dir}/main.raku"
name="a syntax error names its line and fails the build"
build_output="$(bin/build-program.sh "${syntax_dir}" 2>&1)"
build_exit_code=$?
if [[ "${build_exit_code}" != 0 && "${build_output}" == *"main.raku:3"* && "${build_output}" == *"Malformed initializer"* ]]; then
  echo "${name}: passed"
else
  fail "${name}" "exit code: ${build_exit_code}" "output: ${build_output}"
fi

# A BEGIN block runs while the build traces the program, and what it prints
# stays out of the traced copy.
begin_dir="$(mktemp -d)"
cp program-tests/maze/Interop.rakumod program-tests/maze/Maze.rakumod "${begin_dir}"
printf 'use Maze;\n\nBEGIN say "compiling";\nmove;\n' > "${begin_dir}/main.raku"
name="a program with a BEGIN block that prints is traced"
build_output="$(bin/build-program.sh "${begin_dir}" 2>&1)"
build_exit_code=$?
if [[ "${build_exit_code}" == 0 && -z "${build_output}" ]] \
    && grep -q '^WorldsLineTrace::line(4);move;$' "${begin_dir}/.trace/main.raku" \
    && ! grep -qx compiling "${begin_dir}/.trace/main.raku"; then
  echo "${name}: passed"
else
  fail "${name}" "exit code: ${build_exit_code}" "output: ${build_output}" "trace: $(cat "${begin_dir}/.trace/main.raku")"
fi

error_dir="$(mktemp -d)"
cp program-tests/runtime-error/* "${error_dir}"
bin/build-program.sh "${error_dir}" > /dev/null 2>&1
program_dir="${error_dir}" check "an error that nothing catches comes back as data" \
  "$(cat program-tests/runtime-error/expected_calls.txt)"$'\n' \
  $'Attempt to divide 1 by zero using div\n  in sub first-step at main.raku line 4\n  in block <unit> at main.raku line 8' 1

name="a compile error is also sent as data"
: > "${broken_dir}/build-calls"
INTEROP_CALLS="${broken_dir}/build-calls" bin/build-program.sh "${broken_dir}" > /dev/null 2>&1
event="$(sed -n 2p "${broken_dir}/build-calls" | cut -f 1-4)"
if [[ "${event}" == $'@error_raised\tcompile\t3\tX::Undeclared' ]]; then
  echo "${name}: passed"
else
  fail "${name}" "event: ${event}"
fi

output_dir="$(mktemp -d)"
cp program-tests/output/* "${output_dir}"
bin/build-program.sh "${output_dir}" > /dev/null 2>&1
program_dir="${output_dir}" check "each print comes with the line that printed it" \
  "$(cat program-tests/output/expected_calls.txt)"$'\n' "" 0

name="a compile error names its line and fails the build"
build_output="$(bin/build-program.sh "${broken_dir}" 2>&1)"
build_exit_code=$?
if [[ "${build_exit_code}" != 0 && "${build_output}" == *"main.raku:3"* ]]; then
  echo "${name}: passed"
else
  fail "${name}" "exit code: ${build_exit_code}" "output: ${build_output}"
fi

exit ${exit_code}
