#!/bin/bash
#
# Monitoring behavior during suspension tests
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
    echo "=== Monitoring During Suspension Tests ==="
    echo ""

    setup_test_env

    # Test 1: is_suspended returns true when state file exists
    echo "Test 1: is_suspended returns true when state file exists"
    write_suspension_state "manual"
    if is_suspended; then
        test_result "is_suspended returns true with state file" "PASS"
    else
        test_result "is_suspended returns true with state file" "FAIL"
    fi

    # Test 2: is_suspended returns false when state file doesn't exist
    echo ""
    echo "Test 2: is_suspended returns false when no state file"
    clear_suspension_state
    if ! is_suspended; then
        test_result "is_suspended returns false without state file" "PASS"
    else
        test_result "is_suspended returns false without state file" "FAIL"
    fi

    # Test 3: get_suspension_info includes reason
    echo ""
    echo "Test 3: get_suspension_info includes reason"
    write_suspension_state "scheduled_maintenance"
    local info=$(get_suspension_info)
    if [[ "$info" =~ Suspended.*scheduled_maintenance ]]; then
        test_result "get_suspension_info includes reason" "PASS"
    else
        test_result "get_suspension_info includes reason (got: $info)" "FAIL"
    fi

    # Test 4: clear_suspension_state removes file
    echo ""
    echo "Test 4: clear_suspension_state removes file"
    write_suspension_state "test"
    clear_suspension_state
    if [[ ! -f "$STATE_DIR/suspension_state" ]]; then
        test_result "clear_suspension_state removes file" "PASS"
    else
        test_result "clear_suspension_state removes file" "FAIL"
    fi

    cleanup_test_env

    echo ""
    echo "=== Test Summary ==="
    echo "Total:  $TESTS_TOTAL"
    echo "Passed: $TESTS_PASSED"
    echo "Failed: $TESTS_FAILED"

    if [[ $TESTS_FAILED -eq 0 ]]; then
        echo "All monitoring tests passed!"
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