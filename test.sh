#!/bin/sh
#
# Runs the Tcl test suite in the directory where build.sh configured and
# built Tcl, and exits with an error if any test failed or no test result
# was found. (Tcl 8.4's 'make test' itself exits with 0 even on failures.)
#
# Usage: sh test.sh [test file pattern]
#   sh test.sh                      # all tests
#   sh test.sh 'sasfit-*.test'      # only the SASfit specific tests
#
# Tests that cannot pass in a given environment can be skipped explicitly
# by name (tcltest patterns), e.g.:
#   TCL_TEST_SKIP='http-4.15' sh test.sh
#
# On machines with unreliable timing (e.g. shared CI runners) failed tests
# can be run once more: with TCL_TEST_RETRY_FAILED=1, only the failed tests
# are run again; if they all pass then, the result is a success, and the
# tests are listed as unstable ("passed on retry"). A test that fails twice
# still fails the run.
#
# Output is also written to test-results.log (and test-results-retry.log).

pattern="$1"
log="test-results.log"
retrylog="test-results-retry.log"

# run_tests <log> <tcltest flags>: runs 'make test', streams the output (to
# see where a test hangs) and keeps a copy in <log>
run_tests() {
    make test TESTFLAGS="$2" 2>&1 | tee "$1"
}

# failed_count <log>: number of failed tests from the summary, empty if none
failed_count() {
    grep -E '^all\.tcl:' "$1" | tail -n 1 \
        | awk '{ for (i = 1; i < NF; i++) if ($i == "Failed") print $(i+1) }'
}

# failed_names <log>: names of the failed tests, one per line
failed_names() {
    grep -oE '==== [^ ]+ FAILED$' "$1" | awk '{print $2}' | sort -u
}

flags=""
[ -z "$pattern" ] || flags="-file '$pattern'"
[ -z "$TCL_TEST_SKIP" ] || flags="$flags -skip '$TCL_TEST_SKIP'"
[ -z "$TCL_TEST_SKIP" ] || echo "Skipping tests: $TCL_TEST_SKIP"

run_tests "$log" "$flags"

failed="$(failed_count "$log")"
if [ -z "$failed" ]; then
    echo "ERROR: no test summary found, see $log"
    exit 1
fi
echo "Summary: $(grep -E '^all\.tcl:' "$log" | tail -n 1)"
if [ "$failed" = "0" ]; then
    echo "All tests passed."
    exit 0
fi
names="$(failed_names "$log" | tr '\n' ' ' | sed 's/ $//')"
echo "ERROR: $failed test(s) failed: $names"

if [ -z "$TCL_TEST_RETRY_FAILED" ] || [ -z "$names" ]; then
    exit 1
fi

# Retry only the failed tests, restricted to their test files where the
# file name can be derived from the test name (e.g. timer-2.1 -> timer.test).
files=""
for n in $names; do
    f="${n%%-*}.test"
    if [ -f "tests/$f" ] || [ -f "$(dirname "$0")/tests/$f" ]; then
        case " $files " in *" $f "*) ;; *) files="$files $f";; esac
    else
        files=""   # unknown file: search all test files
        break
    fi
done
retryflags="-match '$names'"
[ -z "$files" ] || retryflags="$retryflags -file '${files# }'"
[ -z "$TCL_TEST_SKIP" ] || retryflags="$retryflags -skip '$TCL_TEST_SKIP'"
echo "Retrying the failed test(s) once: $names"
run_tests "$retrylog" "$retryflags"

refailed="$(failed_count "$retrylog")"
echo "Retry summary: $(grep -E '^all\.tcl:' "$retrylog" | tail -n 1)"
if [ "$refailed" = "0" ]; then
    echo "WARNING: unstable test(s), failed first but passed on retry: $names"
    echo "All tests passed (after retry)."
    exit 0
fi
echo "ERROR: test(s) failed again on retry: $(failed_names "$retrylog" | tr '\n' ' ')"
exit 1
