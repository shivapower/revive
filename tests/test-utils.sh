#!/bin/bash
#
# Test utility functions - shared test framework
#

# Source the utils library
source lib/utils.sh

# === Test Framework Functions ===

TEST_COUNT=0
PASS_COUNT=0
FAIL_COUNT=0
SKIP_COUNT=0

test_start() {
    local test_name="${1:-Unnamed Test}"
    echo "=== $test_name ==="
    echo ""
}

test_case() {
    local name="$1"
    local code="$2"
    TEST_COUNT=$((TEST_COUNT + 1))
    echo "  Test $TEST_COUNT: $name"
    eval "$code"
}

test_pass() {
    PASS_COUNT=$((PASS_COUNT + 1))
    echo "    ✓ PASS"
}

test_fail() {
    local reason="${1:-unknown}"
    FAIL_COUNT=$((FAIL_COUNT + 1))
    echo "    ✗ FAIL: $reason"
}

test_skip() {
    local reason="${1:-not applicable}"
    SKIP_COUNT=$((SKIP_COUNT + 1))
    echo "    ⊘ SKIP: $reason"
}

test_summary() {
    local test_name="${1:-Test Suite}"
    echo ""
    echo "=== $test_name Summary ==="
    echo "Total:  $TEST_COUNT"
    echo "Passed: $PASS_COUNT"
    echo "Failed: $FAIL_COUNT"
    echo "Skipped: $SKIP_COUNT"
    echo ""

    if [[ $FAIL_COUNT -eq 0 ]]; then
        echo "All tests passed!"
        exit 0
    else
        echo "Some tests failed"
        exit 1
    fi
}

# If executed directly, run utils tests
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    echo "=== Testing utils.sh ==="
    echo ""

    echo "1. Testing get_timestamp:"
    get_timestamp
    echo ""

    echo "2. Testing random_number (1-10):"
    for i in {1..5}; do
        echo "  Attempt $i: $(random_number 1 10)"
    done
    echo ""

    echo "3. Testing print functions:"
    print_error "This is an error message"
    print_warning "This is a warning message"
    print_info "This is an info message"
    print_success "This is a success message"
    echo ""

    echo "4. Testing validation functions:"
    echo "  Validating directory 'lib': $(validate_directory 'lib' && echo 'OK' || echo 'FAILED')"
    echo "  Validating file 'utils.sh': $(validate_file 'lib/utils.sh' && echo 'OK' || echo 'FAILED')"
    echo ""

    echo "5. Testing command validation:"
    echo "  Checking for 'bash': $(validate_commands 'bash' 'ls' && echo 'OK' || echo 'MISSING')"
    echo ""

    echo "6. Testing string utilities:"
    test_str="   hello world   "
    echo "  Original: '$test_str'"
    echo "  Trimmed: '$(trim_string "$test_str")'"
    echo "  Is empty? $(is_empty_string "$test_str" && echo 'YES' || echo 'NO')"
    echo ""

    echo "7. Testing calculate_backoff:"
    for attempt in {1..5}; do
        delay=$(calculate_backoff $attempt 5 300)
        echo "  Attempt $attempt: ${delay}s"
    done
    echo ""

    echo "=== All tests completed ==="
fi
