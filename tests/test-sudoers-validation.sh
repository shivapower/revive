#!/bin/bash
#
# Test script for sudoers validation
# Tests sudo access for network commands and sudoers configuration
#
# Set up test environment
TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$TEST_DIR")"
cd "$PROJECT_DIR"

# Source libraries
source "lib/utils.sh"
source "lib/logging.sh"
source "lib/network.sh"

# Colors
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo "==============================================="
echo "  Sudoers Validation Test"
echo "==============================================="
echo ""

# Test counters
TESTS_PASSED=0
TESTS_FAILED=0

test_pass() {
    local test_name="$1"
    echo -e "${GREEN}  ✓ PASS: $test_name${NC}"
    ((TESTS_PASSED++))
}

test_fail() {
    local test_name="$1"
    local reason="${2:-unknown}"
    echo -e "${RED}  ✗ FAIL: $test_name${NC} - $reason"
    ((TESTS_FAILED++))
}

test_info() {
    local test_name="$1"
    echo -e "${YELLOW}  ℹ INFO: $test_name${NC}"
}

# Test 1: Check if running as root
echo "Test 1: Check if running as root"
if [[ $EUID -eq 0 ]]; then
    test_pass "Running as root (sudo not needed)"
    RUNNING_AS_ROOT=true
else
    test_info "Running as user (sudoers needed for network reset)"
    RUNNING_AS_ROOT=false
fi

# Test 2: Initialize network module
echo ""
echo "Test 2: Initialize network module"
if init_network; then
    test_pass "Network module initialized"
else
    test_fail "Network module initialization failed"
    exit 1
fi

# Test 3: Check sudo access
echo ""
echo "Test 3: Check sudo access for network commands"
if check_sudo_access; then
    test_pass "Sudo access available for network commands"
    SUDO_AVAILABLE=true
else
    test_info "Sudo access not available (expected if not configured)"
    SUDO_AVAILABLE=false
fi

# Test 4: Test network adapter detection
echo ""
echo "Test 4: Test network adapter detection"
ACTIVE_ADAPTER=$(get_active_adapter)
if [[ -n "$ACTIVE_ADAPTER" ]]; then
    test_pass "Active adapter detected: $ACTIVE_ADAPTER"
else
    test_info "No active adapter (may be expected in some environments)"
fi

# Test 5: Test get_network_adapters
echo ""
echo "Test 5: Test get_network_adapters function"
ADAPTERS=$(get_network_adapters "eth*|wlan*|en*|wl*")
if [[ -n "$ADAPTERS" ]]; then
    ADAPTER_COUNT=$(echo "$ADAPTERS" | wc -l)
    test_pass "Found $ADAPTER_COUNT adapter(s)"
else
    test_info "No adapters found (may be expected in container)"
fi

# Test 6: Test flush_network_cache
echo ""
echo "Test 6: Test flush_network_cache function"
if flush_network_cache; then
    test_pass "Network cache flushed successfully"
else
    if [[ "$SUDO_AVAILABLE" == "true" || "$RUNNING_AS_ROOT" == "true" ]]; then
        test_fail "Network cache flush failed"
    else
        test_info "Flush failed (expected without sudo/root)"
    fi
fi

# Test 7: Test handle_max_failures_recovery with action=sleep
echo ""
echo "Test 7: Test handle_max_failures_recovery with action=sleep"
TOTAL_FAILURES=10
MAX_FAILURES_ACTION="sleep"
MAX_FAILURES_WAIT_TIME=2  # Short for testing

echo "  Setting up for sleep recovery..."
echo "  TOTAL_FAILURES = 10 (threshold reached)"
echo "  MAX_FAILURES_ACTION = sleep"

# Call recovery
START_TIME=$(date +%s)
if handle_max_failures_recovery; then
    test_pass "Sleep recovery completed"
else
    test_fail "Sleep recovery failed"
fi

# Test 8: Test handle_max_failures_recovery with action=reset
echo ""
echo "Test 8: Test handle_max_failures_recovery with action=reset"
TOTAL_FAILURES=10
MAX_FAILURES_ACTION="reset"
NETWORK_RESET_ENABLED=true

if [[ "$SUDO_AVAILABLE" == "true" || "$RUNNING_AS_ROOT" == "true" ]]; then
    echo "  Running reset recovery test..."

    START_TIME=$(date +%s)
    if handle_max_failures_recovery; then
        ELAPSED=$(($(date +%s) - START_TIME))

        if [[ $ELAPSED -ge 2 ]]; then
            test_pass "Reset recovery completed in ${ELAPSED}s"
        else
            test_fail "Reset recovery completed too quickly"
        fi
    else
        test_fail "Reset recovery failed"
    fi
else
    test_info "Skipping reset test (no sudo/root available)"
fi

# Test 9: Test sudoers file existence
echo ""
echo "Test 9: Check sudoers file existence"
SUDOERS_FILE="/etc/sudoers.d/vpn-monitor"

if [[ -f "$SUDOERS_FILE" ]]; then
    echo "  ✓ Sudoers file exists"
    echo ""
    echo "Contents:"
    cat "$SUDOERS_FILE"
else
    test_info "Sudoers file not installed"
fi

# Test 10: Validate sudoers template syntax
echo ""
echo "Test 10: Validate sudoers template syntax"
SUDOERS_TEMPLATE="etc/sudoers.d/vpn-monitor.template"

if [[ -f "$SUDOERS_TEMPLATE" ]]; then
    if visudo -c "$SUDOERS_TEMPLATE" &>/dev/null; then
        test_pass "Sudoers template syntax is valid"
    else
        test_fail "Sudoers template validation failed"
    fi
else
    test_info "Sudoers template not found"
fi

# Summary
echo ""
echo "==============================================="
echo "  Test Summary"
echo "==============================================="
echo ""
echo "Passed: $TESTS_PASSED"
echo "Failed: $TESTS_FAILED"
echo ""

if [[ $TESTS_FAILED -eq 0 ]]; then
    echo -e "${GREEN}✓ All tests passed!${NC}"
    exit 0
else
    echo -e "${RED}✗ Some tests failed${NC}"
    exit 1
fi
