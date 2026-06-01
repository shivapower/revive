#!/bin/bash

# Test retry logic system
VPN_MONITOR_HOME="${VPN_MONITOR_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

echo "=== Testing Retry Logic System ==="
echo ""

# Source libraries
source lib/config.sh
source lib/logging.sh
source lib/retry.sh

# Initialize config and logging
init_config
init_logging "$LOG_DIR" "$LOG_LEVEL" "test-retry"

echo "1. Initializing retry system..."
if init_retry "$STATE_DIR" "$MAX_TOTAL_FAILURES" "$MAX_FAILURES_WAIT_TIME" \
              "$RETRY_DELAY_BASE" "$RETRY_DELAY_MAX"; then
    echo "  ✓ Retry system initialized"
else
    echo "  ✗ Retry system initialization failed"
    exit 1
fi

echo ""
echo "2. Testing retry system functions..."
if test_retry_system; then
    echo "  ✓ Retry system tests passed"
else
    echo "  ✗ Retry system tests failed"
    exit 1
fi

echo ""
echo "3. Testing specific functions..."

echo "  3.1 Testing retry delay calculation..."
echo "      Calculating delays for different attempt counts:"
for attempts in {1..5}; do
    RETRY_ATTEMPTS["test-region"]=$attempts
    delay=$(calculate_retry_delay "test-region")
    echo "        Attempt $attempts: ${delay}s delay"
done

echo ""
echo "  3.2 Testing failure tracking..."
echo "      Recording multiple failures..."
for i in {1..3}; do
    record_failure "test-region-a" "Failure $i"
    failures=$TOTAL_FAILURES
    echo "        Failure $i recorded, total failures: $failures"
done

echo ""
echo "  3.3 Testing wait condition (before max failures)..."
if should_wait; then
    echo "      ✗ Wait condition met unexpectedly"
else
    echo "      ✓ Wait condition not met yet (expected)"
fi

echo ""
echo "  3.4 Testing wait condition (at max failures)..."
echo "      Setting failures to MAX_TOTAL_FAILURES ($MAX_TOTAL_FAILURES)..."
TOTAL_FAILURES=$MAX_TOTAL_FAILURES
if should_wait; then
    echo "      ✓ Wait condition met (as expected)"
else
    echo "      ✗ Wait condition not met (unexpected)"
fi

echo ""
echo "  3.5 Testing success recording..."
record_success "test-region-a"
failures=$TOTAL_FAILURES
attempts=${RETRY_ATTEMPTS["test-region-a"]:-0}
echo "      Success recorded:"
echo "        Total failures reset to: $failures"
echo "        Region attempts reset to: $attempts"
if [[ $failures -eq 0 && $attempts -eq 0 ]]; then
    echo "      ✓ Success reset state correctly"
else
    echo "      ✗ Success did not reset state"
fi

echo ""
echo "  3.6 Testing state reset..."
reset_retry_state
if [[ $TOTAL_FAILURES -eq 0 && ${#RETRY_ATTEMPTS[@]} -eq 0 ]]; then
    echo "      ✓ Retry state reset successfully"
else
    echo "      ✗ Failed to reset retry state"
fi

echo ""
echo "=== Retry System Tests Complete ==="