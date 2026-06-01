#!/bin/bash
#
# CLI interface tests for suspension feature
#

# Set strict mode
set -o errexit
set -o pipefail

# Source test framework
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIB_DIR="$SCRIPT_DIR/lib"
source "$LIB_DIR/utils.sh"
source "$LIB_DIR/config.sh"
source "$LIB_DIR/logging.sh"
source "$LIB_DIR/suspend.sh"

# Test counters
TESTS_PASSED=0
TESTS_FAILED=0
TESTS_TOTAL=0

# Test result function
test_result() {
    local test_name="$1"
    local result="$2"
    TESTS_TOTAL=$((TESTS_TOTAL + 1))
    if [[ "$result" == "PASS" ]]; then
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "PASS: $test_name"
    else
        TESTS_FAILED=$((TESTS_FAILED + 1))
        echo "FAIL: $test_name"
    fi
}

# Setup test environment
setup_test_env() {
    export STATE_DIR="/tmp/vpn-monitor-test-state-$$"
    mkdir -p "$STATE_DIR"
}

# Cleanup test environment
cleanup_test_env() {
    rm -rf "$STATE_DIR"
}

# Main test function
run_tests() {
    echo "=== CLI Interface Tests ==="
    echo ""

    # Test 1: Help text includes --suspend option
    echo "Test 1: Help text includes --suspend option"
    if ./bin/vpn-monitor --help 2>/dev/null | grep -q "suspend"; then
        test_result "Help includes --suspend option" "PASS"
    else
        test_result "Help includes --suspend option" "FAIL"
    fi

    # Test 2: Help text includes --resume option
    echo ""
    echo "Test 2: Help text includes --resume option"
    if ./bin/vpn-monitor --help 2>/dev/null | grep -q "resume"; then
        test_result "Help includes --resume option" "PASS"
    else
        test_result "Help includes --resume option" "FAIL"
    fi


    echo ""
    echo "=== Test Summary ==="
    echo "Total:  $TESTS_TOTAL"
    echo "Passed: $TESTS_PASSED"
    echo "Failed: $TESTS_FAILED"

    if [[ $TESTS_FAILED -eq 0 ]]; then
        echo "All CLI tests passed!"
        exit 0
    else
        echo "Some tests failed"
        exit 1
    fi
}

# Run main function if script is executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    run_tests
fi
