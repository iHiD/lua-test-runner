#!/usr/bin/env bash

# Synopsis:
# Test bin/run-program.sh by running the program in program-tests/maze with a
# stand-in for the caller on the other end of the two named pipes.

# Output:
# One line per test, and the differences for each test that fails.

# Example:
# ./bin/run-program-tests.sh

set -uo pipefail

program_dir="$(realpath program-tests/maze)"
# bin/run-program.sh sends this line before the program starts.
launched=$'@launched\ttests.results_per_test\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\n'
# The first checks compare only the world's calls, and leave out the lines.
keep_lines=false
exit_code=0

# Runs the program, answers each call with the next argument (or "ok" once
# they run out), and compares the calls, the output and the exit code.
# If main is set, it replaces the program's main.lua.
function check {
  local name="${1}" expected_calls="${2}" expected_output="${3}" expected_exit_code="${4}"
  shift 4
  local work_dir line calls="" output actual_exit_code
  work_dir="$(mktemp -d)"
  mkfifo "${work_dir}/calls" "${work_dir}/replies"
  cp -R "${program_dir}" "${work_dir}/program"
  if [[ -n "${main:-}" ]]; then
    printf '%s' "${main}" > "${work_dir}/program/main.lua"
  fi

  INTEROP_CALLS="${work_dir}/calls" INTEROP_REPLIES="${work_dir}/replies" \
    bin/run-program.sh "${work_dir}/program" > "${work_dir}/output" 2>&1 &
  local pid=$!

  exec 4<> "${work_dir}/replies" 3< "${work_dir}/calls"
  while IFS= read -r line <&3; do
    if [[ "${keep_lines}" == true || ! "${line}" =~ ^@(line_started|variable_changed|lines_stopped)$'\t' ]]; then
      calls+="${line}"$'\n'
    fi
    [[ "${line}" == @* ]] && continue
    printf '%b\n' "${1:-ok}" >&4
    shift || true
  done
  exec 3<&- 4>&-

  wait "${pid}"
  actual_exit_code=$?
  output="$(sed "s|${work_dir}/program/||g" "${work_dir}/output")"

  if [[ "${calls}" == "${expected_calls}" && "${output}" == "${expected_output}" && "${actual_exit_code}" == "${expected_exit_code}" ]]; then
    echo "${name}: passed"
  else
    echo "${name}: failed"
    echo "calls: expected $(printf '%q' "${expected_calls}"), got $(printf '%q' "${calls}")"
    echo "output: expected $(printf '%q' "${expected_output}"), got $(printf '%q' "${output}")"
    echo "exit code: expected ${expected_exit_code}, got ${actual_exit_code}"
    exit_code=1
  fi
}

check "calls carry their lines and replies reach the program" \
  "${launched}"$'program_started\t1\nmove\t3\ncan_move\t4\nturn_left\t5\n@stdout_written\t10\tfinished\\n\n' "" 3 \
  'ok' 'ok' 'ok\ttrue' 'ok'

check "a false reply takes the other branch" \
  "${launched}"$'program_started\t1\nmove\t3\ncan_move\t4\nturn_right\t7\n@stdout_written\t10\tfinished\\n\n' "" 3 \
  'ok' 'ok' 'ok\tfalse' 'ok'

check "an error reply stops the program with exit code 1" \
  "${launched}"$'program_started\t1\nmove\t3\n' "" 1 \
  'ok' 'error\tYou walked into a wall'

check "a done reply stops the program with exit code 0" \
  "${launched}"$'program_started\t1\nmove\t3\n' "" 0 \
  'ok' 'done'

main=$'require("maze")\n\nmove()\nif can_move( then\n  move()\nend\n' check "a syntax error is sent as data" \
  "${launched}"$'@error_raised\tsyntax\t4\t\tunexpected symbol near \'then\'\tfile\tmain.lua\traw\tlua: main.lua:4: unexpected symbol near \'then\'\n' \
  "lua: main.lua:4: unexpected symbol near 'then'" 1

main=$'require("maze")\n\nlocal function steps_left(walls)\n  return 10 // walls\nend\n\nlocal function walk()\n  move()\n  local steps = steps_left(0)\n  return steps\nend\n\nwalk()\n' check "an error is sent with the places in main.lua that led to it" \
  "${launched}"$'program_started\t1\nmove\t8\n@error_raised\truntime\t4\t\tattempt to divide by zero\tfile\tmain.lua\traw\tlua: main.lua:4: attempt to divide by zero\\nstack traceback:\\n\\tmain.lua:4: in upvalue \'steps_left\'\\n\\tmain.lua:9: in local \'walk\'\\n\\tmain.lua:13: in main chunk\\n\\t[C]: in ?\n@error_frame_added\t4\tmain.lua\tsteps_left\n@error_frame_added\t9\tmain.lua\twalk\n@error_frame_added\t13\tmain.lua\t\n' \
  $'lua: main.lua:4: attempt to divide by zero\nstack traceback:\n\tmain.lua:4: in upvalue \'steps_left\'\n\tmain.lua:9: in local \'walk\'\n\tmain.lua:13: in main chunk\n\t[C]: in ?' 1

main=$'require("maze")\n\nmove(\n  nil .. "x"\n)\n' check "an error in an argument is placed on its own line" \
  "${launched}"$'program_started\t1\n@error_raised\truntime\t4\t\tattempt to concatenate a nil value\tfile\tmain.lua\traw\tlua: main.lua:4: attempt to concatenate a nil value\\nstack traceback:\\n\\tmain.lua:4: in main chunk\\n\\t[C]: in ?\n@error_frame_added\t4\tmain.lua\t\n' \
  $'lua: main.lua:4: attempt to concatenate a nil value\nstack traceback:\n\tmain.lua:4: in main chunk\n\t[C]: in ?' 1

main=$'require("maze")\n\nerror("a\\tb\\nc\\\\d")\n' check "a field with a tab or a new line is escaped" \
  "${launched}"$'program_started\t1\n@error_raised\truntime\t3\t\ta\\tb\\nc\\\\d\tfile\tmain.lua\traw\tlua: main.lua:3: a\\tb\\nc\\\\d\\nstack traceback:\\n\\t[C]: in global \'error\'\\n\\tmain.lua:3: in main chunk\\n\\t[C]: in ?\n@error_frame_added\t3\tmain.lua\t\n' \
  $'lua: main.lua:3: a\tb\nc\\d\nstack traceback:\n\t[C]: in global \'error\'\n\tmain.lua:3: in main chunk\n\t[C]: in ?' 1

keep_lines=true
program_dir="$(realpath program-tests/trace)"

check "each line is sent before it runs, with the variables it changed" \
  "${launched}"$'@line_started\t1\nprogram_started\t1\n@line_started\t14\n@variable_changed\t10\tn\t2\n@line_started\t11\n@variable_changed\t14\ttotal\t3\n@line_started\t15\n@variable_changed\t3\tsteps\t3\n@line_started\t4\n@variable_changed\t4\tstep\t1\n@line_started\t5\nmove\t5\n@line_started\t4\n@variable_changed\t4\tstep\t2\n@line_started\t5\nmove\t5\n@line_started\t4\n@variable_changed\t4\tstep\t3\n@line_started\t5\nmove\t5\n@line_started\t4\n@line_started\t7\n@variable_changed\t7\twalked\t6\n@line_started\t16\nturn_left\t16\n@line_started\t17\n@variable_changed\t17\tname\t"a\\tb"\n' "" 0

# A program that runs more than 10,000 lines carries on untraced after them.
work_dir="$(mktemp -d)"
mkfifo "${work_dir}/calls" "${work_dir}/replies"
INTEROP_CALLS="${work_dir}/calls" INTEROP_REPLIES="${work_dir}/replies" \
  bin/run-program.sh "$(realpath program-tests/trace-limit)" > /dev/null 2>&1 &
exec 3< "${work_dir}/calls" 4> "${work_dir}/replies"
started=0 last="" before_last=""
while IFS= read -r line <&3; do
  [[ "${line}" == @line_started* ]] && started=$((started + 1))
  before_last="${last}" last="${line}"
  [[ "${line}" == @* ]] || printf 'ok\n' >&4
done
exec 3<&- 4>&-
wait
if [[ "${started}" == 10000 && "${before_last}" == $'@lines_stopped\t4' && "${last}" == $'turn_left\t6' ]]; then
  echo "lines stop being sent after 10,000: passed"
else
  echo "lines stop being sent after 10,000: failed (${started} lines, then $(printf '%q %q' "${before_last}" "${last}"))"
  exit_code=1
fi

keep_lines=false
program_dir="$(realpath program-tests/output)"

check "each print is sent with the line that printed it" \
  "${launched}"$'program_started\t1\n@stdout_written\t8\tstart\\n\n@stdout_written\t4\twalking\\n\nmove\t5\n@stdout_written\t10\ta\\t1\\n\nturn_left\t10\n@stdout_written\t10\tc\\\\1\\n\n@stdout_written\t11\td\\n\n' \
  $'to the error output\nfrom a subprocess' 0

exit ${exit_code}
