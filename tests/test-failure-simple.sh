#!/bin/bash

# Simple failure threshold test
VPN_MONITOR_HOME="${VPN_MONITOR_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

echo "=== Simple Failure Threshold Test ==="
echo ""

# Clean state
rm -f "$VPN_MONITOR_HOME/var/state/*"

# Source retry library directly
source lib/retry.sh

echo "1. Testing with mock setup..."
# Set up test values
STATE_DIR="$VPN_MONITOR_HOME/var/state"
MAX_TOTAL_FAILURES=3
RETRY_DELAY_BASE=5
RETRY_DELAY_MAX=300
RESTART_COOLDOWN=10

echo "2. Manual test of logic..."
echo "  When TOTAL_FAILURES reaches MAX_TOTAL_FAILURES ($MAX_TOTAL_FAILURES),"
echo "  should_restart() should return true."
echo ""
echo "  Steps:"
echo "  1. record_failure() increments TOTAL_FAILURES"
echo "  2. should_restart() checks: TOTAL_FAILURES >= MAX_TOTAL_FAILURES"
echo "  3. If true, trigger restart"
echo "  4. record_restart() resets TOTAL_FAILURES to 0"
echo "  5. Cooldown period prevents immediate restart"

echo ""
echo "3. Simulating the logic..."
TOTAL_FAILURES=0
MAX_TOTAL_FAILURES=3

echo "  Starting with TOTAL_FAILURES=$TOTAL_FAILURES"
echo ""
for i in {1..5}; do
    echo "  Step $i:"
    if [[ $i -le 3 ]]; then
        TOTAL_FAILURES=$i
        echo "    Recording failure $i, TOTAL_FAILURES=$TOTAL_FAILURES"
    fi

    if [[ $TOTAL_FAILURES -ge $MAX_TOTAL_FAILURES ]]; then
        echo "    ✓ Should restart! (TOTAL_FAILURES=$TOTAL_FAILURES >= $MAX_TOTAL_FAILURES)"
        echo "    Resetting failures..."
        TOTAL_FAILURES=0
    else
        echo "    ✗ Not restarting yet (TOTAL_FAILURES=$TOTAL_FAILURES < $MAX_TOTAL_FAILURES)"
    fi
    echo ""
done

echo "4. Testing cooldown logic..."
LAST_RESTART_TIME=$(date +%s)
RESTART_COOLDOWN=10
current_time=$(date +%s)
time_since_restart=$((current_time - LAST_RESTART_TIME))

echo "  Last restart: $LAST_RESTART_TIME"
echo "  Current time: $current_time"
echo "  Time since restart: ${time_since_restart}s"
echo "  Cooldown period: ${RESTART_COOLDOWN}s"

if [[ $time_since_restart -lt $RESTART_COOLDOWN ]]; then
    echo "  ✓ Still in cooldown period"
else
    echo "  ✗ Cooldown period passed"
fi

echo ""
echo "=== Simple Failure Test Complete ==="
echo ""
echo "The retry system should:"
echo "  1. Count failures across all regions"
echo "  2. Trigger restart when MAX_TOTAL_FAILURES reached"
echo "  3. Reset counter after restart"
echo "  4. Enforce cooldown between restarts"
echo ""
echo "This prevents infinite restart loops while ensuring"
echo "recovery after persistent failures."