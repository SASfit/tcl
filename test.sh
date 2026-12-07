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
# Output is also written to test-results.log.

pattern="$1"
log="test-results.log"

flags=""
[ -z "$pattern" ] || flags="-file '$pattern'"
[ -z "$TCL_TEST_SKIP" ] || flags="$flags -skip '$TCL_TEST_SKIP'"
[ -z "$TCL_TEST_SKIP" ] || echo "Skipping tests: $TCL_TEST_SKIP"

# stream the output (to see where a test hangs) and keep a copy
make test TESTFLAGS="$flags" 2>&1 | tee "$log"

summary="$(grep -E '^all\.tcl:' "$log" | tail -n 1)"
if [ -z "$summary" ]; then
    echo "ERROR: no test summary found, see $log"
    exit 1
fi
failed="$(echo "$summary" | awk '{ for (i = 1; i < NF; i++) if ($i == "Failed") print $(i+1) }')"
echo "Summary: $summary"
if [ "$failed" != "0" ]; then
    echo "ERROR: $failed test(s) failed:"
    grep -E '^==== .* FAILED$' "$log" || true
    exit 1
fi
echo "All tests passed."
