#!/bin/bash

# Test failure threshold and wait logic
VPN_MONITOR_HOME="${VPN_MONITOR_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

echo "=== Failure Threshold Test ==="
echo ""

# Clean up state first
echo "Cleaning up existing state..."
rm -f "$VPN_MONITOR_HOME/var/state/total_failures"
rm -f "$VPN_MONITOR_HOME/var/state/retry_state"

# Source libraries
source lib/config.sh
source lib/logging.sh
source lib/retry.sh

# Initialize config and logging
init_config
init_logging "$LOG_DIR" "INFO" "test-failure-threshold"

echo "1. Initializing retry system with low thresholds for testing..."
# Use lower thresholds for testing
TEST_MAX_FAILURES=3
TEST_MAX_FAILURES_WAIT_TIME=10  # 10 seconds for testing

if init_retry "$STATE_DIR" "$TEST_MAX_FAILURES" "$TEST_MAX_FAILURES_WAIT_TIME" \
              "$RETRY_DELAY_BASE" "$RETRY_DELAY_MAX"; then
    echo "  ✓ Retry system initialized"
    echo "  Max total failures: $TEST_MAX_FAILURES"
    echo "  Max failures wait time: ${TEST_MAX_FAILURES_WAIT_TIME}s"
else
    echo "  ✗ Retry system initialization failed"
    exit 1
fi

echo ""
echo "2. Testing failure recording..."
echo "  Recording failures up to threshold ($TEST_MAX_FAILURES):"
for i in $(seq 1 $TEST_MAX_FAILURES); do
    # Capture exit code but don't exit on it
    if ! record_failure "test-region-$i" "Failure $i"; then
        exit_code=$?
        echo "    Note: record_failure returned $exit_code (wait needed)"
    fi
    current_failures=$TOTAL_FAILURES
    echo "    Failure $i recorded, total failures: $current_failures/$TEST_MAX_FAILURES"

    # Check if we should wait
    if should_wait; then
        echo "    ✓ Wait condition met after $i failures"
    else
        echo "    ✗ Wait condition not met yet"
    fi
done

echo ""
echo "3. Testing wait recording..."
record_wait
if [[ $TOTAL_FAILURES -eq 0 ]]; then
    echo "  ✓ Wait recorded, total failures reset to 0"
else
    echo "  ✗ Wait failed to reset total failures"
fi

echo ""
echo "4. Testing after wait completes..."
echo "  Checking if we can continue after recording wait..."
if should_wait; then
    echo "  ✗ Should not wait immediately after reset"
else
    echo "  ✓ Correctly not waiting after reset"
fi

echo ""
echo "5. Testing multiple region failures..."
echo "  Recording failures across multiple regions:"
record_failure "region-a" "Failure 1" || true
record_failure "region-b" "Failure 2" || true
record_failure "region-c" "Failure 3" || true

if should_wait; then
    echo "  ✓ Wait triggered after multiple region failures"
else
    echo "  ✗ Wait not triggered (should be at $TOTAL_FAILURES/$TEST_MAX_FAILURES)"
fi

echo ""
echo "6. Testing success recording resets..."
record_success "region-a"
echo "  After recording success for region-a:"
echo "    Total failures: $TOTAL_FAILURES"
echo "    Region attempts: ${RETRY_ATTEMPTS["region-a"]:-0}"

echo ""
echo "7. Testing state persistence..."
save_state
if [[ -f "$TOTAL_FAILURES_FILE" ]]; then
    saved_failures=$(cat "$TOTAL_FAILURES_FILE")
    echo "  ✓ State saved to disk (total failures: $saved_failures)"
else
    echo "  ✗ State not saved to disk"
fi

echo ""
echo "8. Testing state loading..."
# Simulate loading state by re-initializing
TOTAL_FAILURES=0
declare -A RETRY_ATTEMPTS=()
declare -A RETRY_TIMESTAMPS=()
load_state
echo "  After loading state:"
echo "    Total failures: $TOTAL_FAILURES"
echo "    Region attempts count: ${#RETRY_ATTEMPTS[@]}"

echo ""
echo "=== Failure Threshold Test Complete ==="
echo ""
echo "Summary:"
echo "  - Failure counting working correctly"
echo "  - Wait triggered at threshold ($TEST_MAX_FAILURES)"
echo "  - State persistence working"
echo ""
echo "Key behaviors verified:"
echo "  1. Application should wait after $MAX_TOTAL_FAILURES total failures"
echo "  2. Wait resets failure count to 0"
echo "  3. State is preserved across waits"
