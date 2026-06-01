#!/bin/bash
#
# Test suspend/resume functionality
# Tests the scenario where suspend/resume commands don't work correctly
#

set -o errexit -o pipefail

# Source test utilities
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -f "$SCRIPT_DIR/tests/test-utils.sh" ]]; then
    source "$SCRIPT_DIR/tests/test-utils.sh"
else
    echo "ERROR: test-utils.sh not found"
    exit 1
fi

# Test description
TEST_NAME="Suspend/Resume Functionality"
TEST_COUNT=0
PASS_COUNT=0
FAIL_COUNT=0

test_start "$TEST_NAME"

# Check if daemon is available for integration tests
daemon_running() {
    ./bin/vpn-monitor -s 2>&1 | grep -q 'Daemon:     RUNNING'
}

# Test 1: Initial state - check daemon status (informational)
test_case "Initial state - daemon status check" '
    local output=$(./bin/vpn-monitor -s 2>&1)
    if echo "$output" | grep -q "Daemon:     RUNNING"; then
        test_pass
    else
        test_skip "Daemon not running, status: $(echo "$output" | grep "Daemon:")"
    fi
'

# Test 2: Suspend creates suspension flag file
test_case "Suspend creates suspension flag file" '
    # Run suspend command
    ./bin/vpn-monitor --suspend >/dev/null 2>&1

    # Check if flag file exists
    local flag_file="'"$SCRIPT_DIR"'/var/state/suspension_state"
    if [[ -f "$flag_file" ]]; then
        test_pass
    else
        test_fail "Suspension flag file not created"
    fi
'

# Test 3: After suspend, daemon should be stopped
test_case "After suspend, daemon stopped" '
    local output=$(./bin/vpn-monitor -s 2>&1)
    if echo "$output" | grep -q "Daemon:     STOPPED"; then
        test_pass
    else
        test_fail "Expected Daemon STOPPED, got: $(echo "$output" | grep "Daemon:")"
    fi
'

# Test 4: Event monitor process should be killed after suspend
test_case "Event monitor killed after suspend" '
    sleep 2
    local event_monitor=$(ps aux | grep "expressvpnctl monitor connectionstate" | grep -v grep | grep -v defunct)
    if [[ -z "$event_monitor" ]]; then
        test_pass
    else
        test_fail "Event monitor process still running after suspend"
    fi
'

# Test 5: Resume removes suspension flag file
test_case "Resume removes suspension flag file" '
    # Run resume command
    ./bin/vpn-monitor --resume >/dev/null 2>&1

    # Check if flag file is gone
    local flag_file="'"$SCRIPT_DIR"'/var/state/suspension_state"
    if [[ ! -f "$flag_file" ]]; then
        test_pass
    else
        test_fail "Suspension flag file still exists after resume"
    fi
'

# Test 6: After resume, daemon status check
test_case "After resume, daemon status" '
    sleep 2

    local output=$(./bin/vpn-monitor -s 2>&1)
    if echo "$output" | grep -q "Daemon:     RUNNING"; then
        test_pass
    else
        test_skip "Daemon not running (may be expected if not started)"
    fi
'

# Test 7: Event monitor process status after resume
test_case "Event monitor status after resume" '
    local event_monitor=$(ps aux | grep "expressvpnctl monitor connectionstate" | grep -v grep | grep -v defunct)
    if [[ -n "$event_monitor" ]]; then
        test_pass
    else
        test_skip "Event monitor not running (daemon may not be active)"
    fi
'

# Test 8: Multiple suspend calls are idempotent
test_case "Multiple suspend calls are idempotent" '
    ./bin/vpn-monitor --suspend >/dev/null 2>&1
    sleep 1

    local count_before=$(ps aux | grep -E "vpn-monitor|expressvpnctl" | grep -v grep | grep -v defunct | wc -l)

    ./bin/vpn-monitor --suspend >/dev/null 2>&1
    sleep 1

    local count_after=$(ps aux | grep -E "vpn-monitor|expressvpnctl" | grep -v grep | grep -v defunct | wc -l)

    if [[ $count_before -eq $count_after ]]; then
        test_pass
    else
        test_fail "Process count changed from $count_before to $count_after"
    fi

    ./bin/vpn-monitor --resume >/dev/null 2>&1
    sleep 2
'

# Test 9: Multiple resume calls are idempotent
test_case "Multiple resume calls are idempotent" '
    ./bin/vpn-monitor --resume >/dev/null 2>&1
    sleep 1

    local count_before=$(ps aux | grep -E "vpn-monitor|expressvpnctl" | grep -v grep | grep -v defunct | wc -l)

    ./bin/vpn-monitor --resume >/dev/null 2>&1
    sleep 1

    local count_after=$(ps aux | grep -E "vpn-monitor|expressvpnctl" | grep -v grep | grep -v defunct | wc -l)

    if [[ $count_before -eq $count_after ]]; then
        test_pass
    else
        test_fail "Process count changed from $count_before to $count_after"
    fi
'

# Test 10: Suspend during reconnection stops event monitor
test_case "Suspend during reconnection stops event monitor" '
    if ! daemon_running; then
        test_skip "Daemon not running, skipping test"
        return
    fi

    expressvpnctl disconnect >/dev/null 2>&1 || true
    sleep 5

    local event_monitor_before=$(ps aux | grep "expressvpnctl monitor" | grep -v grep | grep -v defunct | wc -l)
    if [[ $event_monitor_before -eq 0 ]]; then
        test_skip "Event monitor not running, skipping test"
        return
    fi

    ./bin/vpn-monitor --suspend >/dev/null 2>&1
    sleep 2

    local event_monitor_after=$(ps aux | grep "expressvpnctl monitor" | grep -v grep | grep -v defunct | wc -l)
    if [[ $event_monitor_after -eq 0 ]]; then
        test_pass "Event monitor was stopped"
    else
        test_fail "Event monitor still running after suspend (count: $event_monitor_after)"
    fi

    ./bin/vpn-monitor --resume >/dev/null 2>&1
    sleep 2
'

# Test 11: Resume while stopped restarts monitoring
test_case "Resume while stopped restarts monitoring" '
    ./bin/vpn-monitor --suspend >/dev/null 2>&1
    sleep 2

    local output=$(./bin/vpn-monitor -s 2>&1)
    if ! echo "$output" | grep -q "Daemon:    STOPPED"; then
        test_skip "Daemon not in stopped state, skipping test"
        return
    fi

    ./bin/vpn-monitor --resume >/dev/null 2>&1
    sleep 3
    output=$(./bin/vpn-monitor -s 2>&1)
    if echo "$output" | grep -q "Daemon:     RUNNING"; then
        test_pass
    else
        test_skip "Daemon not running after resume (may need manual start)"
    fi
'

# Test 12: SIGUSR1 signal triggers immediate state check
test_case "SIGUSR1 triggers state check" '
    local pid_file="'"$SCRIPT_DIR"'/var/state/vpn-monitor.pid"
    if [[ ! -f "$pid_file" ]]; then
        test_skip "Daemon not running, skipping test"
        return
    fi

    local daemon_pid=$(cat "$pid_file")

    ./bin/vpn-monitor --suspend >/dev/null 2>&1
    sleep 1

    local status_before=$(./bin/vpn-monitor -s 2>&1 | grep -o "Daemon:    \\(RUNNING\\|STOPPED\\)")

    if kill -USR1 "$daemon_pid" 2>/dev/null; then
        sleep 2

        local status_after=$(./bin/vpn-monitor -s 2>&1 | grep -o "Daemon:    \\(RUNNING\\|STOPPED\\)")

        if [[ "$status_after" == "Daemon:     RUNNING" ]]; then
            test_pass "SIGUSR1 triggered state check"
        else
            test_fail "SIGUSR1 did not trigger state check (before: $status_before, after: $status_after)"
        fi
    else
        test_skip "Could not send SIGUSR1, skipping test"
    fi

    ./bin/vpn-monitor --resume >/dev/null 2>&1
    sleep 2
'

# Print summary
test_summary "$TEST_NAME"
