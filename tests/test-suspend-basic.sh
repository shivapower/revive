#!/bin/bash
#
# Basic suspension functionality tests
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
    echo "=== Basic Suspension Functionality Tests ==="
    echo ""

    setup_test_env

    # Test 1: Write suspension state
    echo "Test 1: Write suspension state"
    write_suspension_state "manual"
    if [[ -f "$STATE_DIR/suspension_state" ]]; then
        local reason=$(cat "$STATE_DIR/suspension_state")
        if [[ "$reason" == "manual" ]]; then
            test_result "Write suspension state" "PASS"
        else
            test_result "Write suspension state" "FAIL"
        fi
    else
        test_result "Write suspension state" "FAIL"
    fi

    # Test 2: Clear suspension state
    echo ""
    echo "Test 2: Clear suspension state"
    clear_suspension_state
    if [[ ! -f "$STATE_DIR/suspension_state" ]]; then
        test_result "Clear suspension state" "PASS"
    else
        test_result "Clear suspension state" "FAIL"
    fi

    # Test 3: Check if suspended
    echo ""
    echo "Test 3: Check if suspended"
    write_suspension_state "manual"
    if is_suspended; then
        test_result "Check if suspended (true)" "PASS"
    else
        test_result "Check if suspended (true)" "FAIL"
    fi

    # Test 4: Check if not suspended
    echo ""
    echo "Test 4: Check if not suspended"
    clear_suspension_state
    if ! is_suspended; then
        test_result "Check if suspended (false)" "PASS"
    else
        test_result "Check if suspended (false)" "FAIL"
    fi


    # Test 6: Get suspension info
    echo ""
    echo "Test 6: Get suspension info"
    write_suspension_state "manual"
    local info=$(get_suspension_info)
    if [[ "$info" =~ Suspended.*manual ]]; then
        test_result "Get suspension info" "PASS"
    else
        test_result "Get suspension info" "FAIL"
    fi


    cleanup_test_env

    echo ""
    echo "=== Test Summary ==="
    echo "Total:  $TESTS_TOTAL"
    echo "Passed: $TESTS_PASSED"
    echo "Failed: $TESTS_FAILED"

    if [[ $TESTS_FAILED -eq 0 ]]; then
        echo "All basic tests passed!"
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
