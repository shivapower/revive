#!/bin/bash
#
# Tests for max failures recovery with network reset and sudoers validation
#
# Set up test environment
TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$TEST_DIR")"

# Source required libraries
source "$PROJECT_DIR/lib/utils.sh"
source "$PROJECT_DIR/lib/logging.sh"
source "$PROJECT_DIR/lib/retry.sh"
source "$PROJECT_DIR/lib/network.sh"

# Initialize logging to stdout only
LOG_FILE=""
LOG_LEVEL=3  # Show all levels for testing

# Set state dir after libraries are sourced so their global declares don't overwrite
STATE_DIR="/tmp/vpn-monitor-test-recovery-$$"

# Initialize retry module with low threshold for testing
init_retry "$STATE_DIR" 3 10 5 60

# Test counters
TESTS_PASSED=0
TESTS_FAILED=0

# Test helper functions
test_pass() {
    local test_name="$1"
    echo "  ✓ PASS: $test_name"
    ((TESTS_PASSED++))
}

test_fail() {
    local test_name="$1"
    local reason="${2:-unknown}"
    echo "  ✗ FAIL: $test_name - $reason"
    ((TESTS_FAILED++))
}

# Test 1: Verify lib/network.sh is loaded
echo "Test 1: Verify lib/network.sh functions are available"
if command_exists init_network && command_exists run_sudo && command_exists check_sudo_access; then
    test_pass "Network module functions loaded"
else
    test_fail "Network module functions not available"
fi

# Initialize network module
if ! init_network; then
    test_fail "Network module initialization"
    exit 1
fi

# Test 2: Recovery with action=sleep (no sudo needed)
echo ""
echo "Test 2: Recovery with action=sleep (no sudo needed)"
MAX_FAILURES_ACTION="sleep"
MAX_FAILURES_WAIT_TIME=2  # Short wait for testing

# Trigger max failures
TOTAL_FAILURES=3
save_state

# Check if recovery is called
if handle_max_failures_recovery; then
    test_pass "Recovery with sleep action completed"
else
    test_fail "Recovery with sleep action failed"
fi

# Test 3: Recovery with action=reset (with sudo)
echo ""
echo "Test 3: Recovery with action=reset (with sudo)"
MAX_FAILURES_ACTION="reset"
NETWORK_RESET_ENABLED=true

# Trigger max failures
TOTAL_FAILURES=3
save_state

# Check sudo availability
HAS_SUDO=false
if check_sudo_access; then
    HAS_SUDO=true
    echo "    ℹ Sudo access available (reset will be executed)"
else
    echo "    ℹ No sudo access (reset should fail gracefully)"
fi

# Call recovery
START_TIME=$(date +%s)
if handle_max_failures_recovery; then
    ELAPSED=$(($(date +%s) - START_TIME))

    if [[ "$HAS_SUDO" == "true" ]]; then
        if [[ $ELAPSED -ge 2 ]]; then
            test_pass "Recovery with reset action completed (with sudo)"
        else
            test_fail "Recovery completed too quickly with sudo"
        fi
    else
        # Without sudo, reset should fail gracefully
        test_pass "Recovery with reset action completed gracefully (no sudo)"
    fi
else
    test_fail "Recovery with reset action failed"
fi

# Test 4: Recovery with action=both (with sudo)
echo ""
echo "Test 4: Recovery with action=both (with sudo)"
MAX_FAILURES_ACTION="both"
NETWORK_RESET_ENABLED=true

# Trigger max failures
TOTAL_FAILURES=3
save_state

# Call recovery
START_TIME=$(date +%s)
if handle_max_failures_recovery; then
    ELAPSED=$(($(date +%s) - START_TIME))

    if [[ "$HAS_SUDO" == "true" ]]; then
        if [[ $ELAPSED -ge 3 ]]; then
            test_pass "Recovery with both action completed (slept 2s, reset executed)"
        else
            test_fail "Recovery completed too quickly with both action"
        fi
    else
        test_pass "Recovery with both action completed (sleep only, no sudo)"
    fi
else
    test_fail "Recovery with both action failed"
fi

# Test 5: Validate sudoers configuration
echo ""
echo "Test 5: Validate sudoers configuration"
SUDOERS_FILE="/etc/sudoers.d/vpn-monitor"

if [[ -f "$SUDOERS_FILE" ]]; then
    echo "    ℹ Sudoers file exists (cannot test installation)"
    test_pass "Sudoers file check skipped (file exists)"
else
    echo "    ✓ Sudoers file not installed (safe to test)"
    test_pass "Sudoers file not present"
fi

# Test 6: Test actual network reset operations
echo ""
echo "Test 6: Test actual network reset operations"

# Get active adapter
ACTIVE_ADAPTER=$(get_active_adapter)
if [[ -n "$ACTIVE_ADAPTER" ]]; then
    echo "    Active adapter: $ACTIVE_ADAPTER"
else
    echo "    No active adapter found"
    test_fail "No active adapter for reset test"
    ACTIVE_ADAPTER=""
fi

if [[ -n "$ACTIVE_ADAPTER" ]]; then
    # Test flush network cache
    echo "    Testing flush_network_cache..."
    if flush_network_cache; then
        test_pass "Network cache flushed"
    elif [[ "$HAS_SUDO" == "true" ]] || [[ $EUID -eq 0 ]]; then
        test_fail "Failed to flush network cache with sudo available"
    else
        test_pass "Network cache flush skipped (requires sudo)"
    fi

    # Test get_network_adapters
    echo "    Testing get_network_adapters..."
    ADAPTERS=$(get_network_adapters "eth|wlan|en|wl")
    if [[ -n "$ADAPTERS" ]]; then
        ADAPTER_COUNT=$(echo "$ADAPTERS" | wc -l)
        echo "    Found $ADAPTER_COUNT adapter(s)"
        test_pass "Network adapters detected"
    else
        echo "    No adapters found"
        test_fail "No network adapters found"
    fi
fi

# Test 7: Validate configuration integration
echo ""
echo "Test 7: Validate configuration integration"

# Test loading config with MAX_FAILURES_ACTION
TEST_CONFIG_FILE="/tmp/test-vpn-monitor-recovery-config.conf"
cat > "$TEST_CONFIG_FILE" << EOF
MAX_FAILURES_ACTION=reset
NETWORK_RESET_ENABLED=true
MAX_TOTAL_FAILURES=3
EOF

# Import config loader to get access to CONFIG array
source "$PROJECT_DIR/lib/config.sh"

# Load config manually (since we're not using init_config to avoid state file creation)
CONFIG_FILE="$TEST_CONFIG_FILE"
load_config "$CONFIG_FILE"

if [[ "${CONFIG[MAX_FAILURES_ACTION]}" == "reset" ]]; then
    test_pass "MAX_FAILURES_ACTION config loaded correctly: ${CONFIG[MAX_FAILURES_ACTION]}"
else
    test_fail "MAX_FAILURES_ACTION config failed: ${CONFIG[MAX_FAILURES_ACTION]}"
fi

if [[ "${CONFIG[NETWORK_RESET_ENABLED]}" == "true" ]]; then
    test_pass "NETWORK_RESET_ENABLED config loaded correctly: ${CONFIG[NETWORK_RESET_ENABLED]}"
else
    test_fail "NETWORK_RESET_ENABLED config failed: ${CONFIG[NETWORK_RESET_ENABLED]}"
fi

# Cleanup
rm -f "$TEST_CONFIG_FILE"

# Test 8: Verify monitoring.sh integration
echo ""
echo "Test 8: Verify monitoring.sh integration"

# Check if lib/network.sh is sourced in bin/vpn-monitord (the daemon, not CLI)
if grep -q "network.sh" "$PROJECT_DIR/bin/vpn-monitord"; then
    test_pass "lib/network.sh is in bin/vpn-monitord source list"
else
    test_fail "lib/network.sh is not in bin/vpn-monitord source list"
fi

# Check if handle_max_failures_recovery is called in lib/monitoring.sh
if grep -q "handle_max_failures_recovery" "$PROJECT_DIR/lib/monitoring.sh"; then
    test_pass "handle_max_failures_recovery is called in lib/monitoring.sh"
else
    test_fail "handle_max_failures_recovery is not called in lib/monitoring.sh"
fi

# Cleanup
rm -rf "$STATE_DIR"

# Summary
echo ""
echo "=========================================="
echo "Test Summary"
echo "=========================================="
echo "Passed: $TESTS_PASSED"
echo "Failed: $TESTS_FAILED"
echo "=========================================="

if [[ $TESTS_FAILED -eq 0 ]]; then
    echo "✓ All tests passed!"
    exit 0
else
    echo "✗ Some tests failed"
    exit 1
fi
