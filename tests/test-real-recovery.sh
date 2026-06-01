#!/bin/bash
#
# Real Recovery Test Script
# Tests the actual recovery flow with ExpressVPN integration
#
# Set up test environment
TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$TEST_DIR")"
cd "$PROJECT_DIR"

# Connection state constants
readonly STATE_UNKNOWN="unknown"

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# Source libraries
source "lib/utils.sh"
source "lib/logging.sh"
source "lib/config.sh"
source "lib/retry.sh"
source "lib/monitoring.sh"
source "lib/connection.sh"
source "lib/network.sh"
source "lib/regions.sh"

echo "==============================================="
echo "  Real Recovery Test"
echo "==============================================="
echo ""
echo "This test simulates real recovery scenarios with the VPN monitor."
echo "It will:"
echo "  1. Check current VPN status"
echo "  2. Simulate reaching max failures threshold"
echo "  3. Trigger recovery based on configuration"
echo "  4. Verify recovery in logs"
echo ""

# Check VPN status
echo "Step 1: Checking VPN status..."
VPN_STATUS=$("$EXPRESSVPN_CMD" status 2>/dev/null || echo "$STATE_UNKNOWN")
echo "  Status: $VPN_STATUS"
echo ""

# Ask user for action
echo "Select recovery action to test:"
echo "  1) sleep (wait $MAX_FAILURES_WAIT_TIME seconds)"
echo "  2) reset (network adapter reset)"
echo "  3) both (wait and reset)"
echo ""
read -p "Enter action [1-3]: " RECOVERY_ACTION

case "$RECOVERY_ACTION" in
    1|2|3)
        ;;
    *)
        echo -e "${YELLOW}Invalid choice${NC}"
        exit 1
        ;;
esac

echo ""
echo "Step 2: Setting up for recovery test..."
echo "  Setting MAX_TOTAL_FAILURES to 3..."
TOTAL_FAILURES=3
echo "  Setting MAX_FAILURES_ACTION to $RECOVERY_ACTION..."
MAX_FAILURES_ACTION="$RECOVERY_ACTION"
echo "  Setting MAX_FAILURES_WAIT_TIME to 5 (for testing)..."
MAX_FAILURES_WAIT_TIME=5
echo ""

# Save state
save_state

echo "Step 3: Simulating recovery..."
echo ""

# Simulate reaching max failures
if should_wait; then
    echo "  ✓ Max failures threshold reached (TOTAL_FAILURES >= MAX_TOTAL_FAILURES)"
    echo ""
    echo "Step 4: Triggering recovery..."
    START_TIME=$(date +%s)

    if handle_max_failures_recovery; then
        ELAPSED=$(($(date +%s) - START_TIME))
        echo "  ✓ Recovery completed in ${ELAPSED}s"
        echo ""
        echo "Step 5: Verifying recovery in logs..."
        RECOVERY_LOG=$(journalctl -u vpn-monitor --since "$(date -d '%Y-%m-%d %H:%M:%S')" --no-pager 2>/dev/null | grep -i "recovery\|max failures" | tail -n 5)

        if [[ -n "$RECOVERY_LOG" ]]; then
            echo "  ✓ Found recovery events in logs:"
            echo "$RECOVERY_LOG"
        else
            echo "  ! No recovery events found in logs (vpn-monitor may not be running)"
        fi

        echo ""
        echo "Step 6: Resetting failure counter..."
        record_wait
        echo "  ✓ TOTAL_FAILURES reset to 0"
    else
        echo "  ✗ Recovery failed"
        echo ""
        echo "  ! Max failures threshold not reached"
fi

echo ""
echo "==============================================="
echo "  Test Summary"
echo "==============================================="
echo ""
echo "This test demonstrates:"
echo "  1. How recovery is triggered when MAX_TOTAL_FAILURES is reached"
echo "  2. How handle_max_failures_recovery() handles different actions"
echo "  3. How the recovery integrates with monitoring and retry modules"
echo ""
echo "To see the recovery in action:"
echo "  - Run: sudo systemctl status vpn-monitor"
echo "  - Check logs: sudo journalctl -u vpn-monitor -f"
echo "  - Use: sudo ./bin/vpn-monitor --events --type RECOVERY"
echo ""
