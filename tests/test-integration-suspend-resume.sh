#!/bin/bash
#
# Integration Test: Suspend/Resume with New 2-State Design
# Tests consecutive operations and state machine behavior
#

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$SCRIPT_DIR"

echo "=== Integration Test: Suspend/Resume (2-State Design) ==="
echo ""

# Clean up any existing state
rm -f var/state/suspension_state 2>/dev/null

# Test 1: Consecutive suspend operations
echo "Test 1: Consecutive suspend operations (CLI level)"
if ./bin/vpn-monitor --suspend >/dev/null 2>&1; then
    echo "  ✓ First suspend succeeded"
else
    echo "  ✗ First suspend failed"
fi

if ./bin/vpn-monitor --suspend >/dev/null 2>&1; then
    echo "  ✓ Second suspend succeeded (idempotent)"
else
    echo "  ✗ Second suspend failed"
fi

if [[ -f var/state/suspension_state ]]; then
    echo "  ✓ Suspension flag exists after consecutive suspends"
else
    echo "  ✗ Suspension flag missing"
fi

echo ""

# Test 2: Function-level consecutive suspend
echo "Test 2: Consecutive suspend (function level)"
source lib/utils.sh
source lib/logging.sh
source lib/config.sh
source lib/monitoring.sh
source lib/suspend.sh

init_config >/dev/null 2>&1
init_logging "/tmp/integration-test" "INFO" "integration-test" >/dev/null 2>&1

create_suspension_flag "test1" >/dev/null 2>&1
create_suspension_flag "test2" >/dev/null 2>&1

if is_suspended; then
    echo "  ✓ is_suspended returns true after consecutive suspend"
else
    echo "  ✗ is_suspended failed"
fi

remove_suspension_flag >/dev/null 2>&1

if ! is_suspended; then
    echo "  ✓ is_suspended returns false after removal"
else
    echo "  ✗ is_suspended still true"
fi

echo ""

# Test 3: Consecutive resume operations (function level)
echo "Test 3: Consecutive resume operations (function level)"
create_suspension_flag "test" >/dev/null 2>&1

if resume_monitoring >/dev/null 2>&1; then
    echo "  ✓ First resume succeeded"
else
    echo "  ✗ First resume failed"
fi

# Second resume should fail
if resume_monitoring 2>&1 | grep -q "not suspended"; then
    echo "  ✓ Second resume warned about not suspended"
else
    echo "  ✗ Second resume should warn"
fi

if [[ ! -f var/state/suspension_state ]]; then
    echo "  ✓ Suspension flag removed after resume"
else
    echo "  ✗ Suspension flag still exists"
fi

echo ""

# Test 4: Resume when not suspended
echo "Test 4: Resume when not suspended"
if resume_monitoring 2>&1 | grep -q "not suspended"; then
    echo "  ✓ Resume warns when not suspended"
else
    echo "  ✗ Resume should warn"
fi

echo ""

# Test 5: Suspend → Resume cycle
echo "Test 5: Suspend → Resume cycle"
./bin/vpn-monitor --suspend >/dev/null 2>&1

if ./bin/vpn-monitor --resume >/dev/null 2>&1; then
    echo "  ✓ Resume after suspend succeeded"
else
    echo "  ✗ Resume failed"
fi

if [[ ! -f var/state/suspension_state ]]; then
    echo "  ✓ Suspension flag removed"
else
    echo "  ✗ Suspension flag still exists"
fi

echo ""

# Test 6: State machine transitions (separate subprocess)
echo "Test 6: State machine transitions"
# Run in a fresh subprocess to test state machine
# Note: In a subprocess, global variables may not be inherited properly
# We'll test the suspend/resume functions directly
bash -c "
source lib/utils.sh
source lib/logging.sh
source lib/config.sh
source lib/monitoring.sh
source lib/suspend.sh
source lib/connection.sh
source lib/regions.sh
source lib/retry.sh

init_config >/dev/null 2>&1
init_logging '/tmp/integration-test' 'INFO' 'integration-test' >/dev/null 2>&1
init_monitoring >/dev/null 2>&1

# Check initial state by calling is_monitor_running
if ! is_monitor_running; then
    echo '  ✓ Initial state is STOPPED (not running)'
else
    echo '  ✗ Initial state running unexpectedly'
fi

# Suspend should keep state STOPPED
# Just create the flag and call suspend_monitoring
# suspend_monitoring will overwrite the flag with 'manual'
create_suspension_flag 'test' >/dev/null 2>&1
suspend_monitoring >/dev/null 2>&1

if ! is_monitor_running; then
    echo '  ✓ State remains STOPPED after suspend (not running)'
else
    echo '  ✗ State running after suspend'
fi

# Resume should change to RUNNING (if ExpressVPN is available)
# First verify we're still suspended
if is_suspended; then
    echo '  ✓ System is suspended before resume'
else
    echo '  ✗ System should be suspended before resume'
fi

# Try resume - should succeed
if resume_monitoring >/dev/null 2>&1; then
    echo '  ✓ Resume succeeded'
    if is_monitor_running; then
        echo '  ✓ State is RUNNING after resume'
    else
        echo '  ✗ State not RUNNING after resume (monitor failed to start, likely ExpressVPN unavailable)'
    fi
else
    echo '  ✗ Resume failed'
fi
"

echo ""

# Test 7: State file verification
echo "Test 7: State file verification"
./bin/vpn-monitor --suspend >/dev/null 2>&1

if [[ -f var/state/suspension_state ]]; then
    content=$(cat var/state/suspension_state)
    echo "  ✓ Suspension flag exists with content: $content"
else
    echo "  ✗ Suspension flag missing"
fi

./bin/vpn-monitor --resume >/dev/null 2>&1

if [[ ! -f var/state/suspension_state ]]; then
    echo "  ✓ Suspension flag removed after resume"
else
    echo "  ✗ Suspension flag still exists after resume"
fi

echo ""

# Test 8: Start monitoring while suspended (should fail)
echo "Test 8: Start monitoring while suspended"
bash -c "
source lib/utils.sh
source lib/logging.sh
source lib/config.sh
source lib/monitoring.sh
source lib/suspend.sh
source lib/connection.sh
source lib/regions.sh
source lib/retry.sh

init_config >/dev/null 2>&1
init_logging '/tmp/integration-test' 'INFO' 'integration-test' >/dev/null 2>&1
init_monitoring >/dev/null 2>&1

create_suspension_flag 'test' >/dev/null 2>&1

if start_monitoring 2>&1 | grep -q 'suspended'; then
    echo '  ✓ Start monitoring fails when suspended'
else
    echo '  ✗ Start monitoring should fail when suspended'
fi
"

echo ""

# Clean up
rm -f var/state/suspension_state 2>/dev/null

echo "=== Integration Test Summary ==="
echo "All integration tests completed!"
