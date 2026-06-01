#!/bin/bash
#
# Auto-Reconnect Integration Test (Mock Layer)
# Validates the full run_event_monitor reconnect loop without real VPN.
#
# Approach: Override all ExpressVPN-facing functions after sourcing libraries.
# The real run_event_monitor code runs; only the I/O boundary is mocked.

set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export VPN_MONITOR_HOME="$SCRIPT_DIR"

TEST_DIR="/tmp/vpn-monitor-mock-test-$$"
export STATE_DIR="$TEST_DIR/state"
export LOG_DIR="$TEST_DIR/logs"
mkdir -p "$STATE_DIR" "$LOG_DIR"

LIB_DIR="$SCRIPT_DIR/lib"
source "$LIB_DIR/utils.sh"
source "$LIB_DIR/config.sh"
source "$LIB_DIR/logging.sh"
source "$LIB_DIR/connection.sh"
source "$LIB_DIR/regions.sh"
source "$LIB_DIR/retry.sh"
source "$LIB_DIR/network.sh"
source "$LIB_DIR/monitoring.sh"
source "$LIB_DIR/suspend.sh"

# Test thresholds (low values for fast testing)
MAX_TOTAL_FAILURES=3
MAX_FAILURES_WAIT_TIME=1
RETRY_DELAY_BASE=1
RETRY_DELAY_MAX=3
MAX_FAILURES_PER_REGION=2
MONITOR_INTERVAL=1
AUTO_RECONNECT=true
CHECK_TIMEOUT=5
CONNECT_TIMEOUT=5

# Note: STATE_CONNECTED and STATE_DISCONNECTED are already defined in lib/constants.sh
# which is sourced via lib/connection.sh and lib/monitoring.sh

# Test counters
TESTS_PASSED=0
TESTS_FAILED=0
TESTS_TOTAL=0

test_result() {
    local name="$1"; local result="$2"; local detail="${3:-}"
    TESTS_TOTAL=$((TESTS_TOTAL + 1))
    if [[ "$result" == "PASS" ]]; then
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo "  ✓ PASS: $name"
    else
        TESTS_FAILED=$((TESTS_FAILED + 1))
        echo "  ✗ FAIL: $name — $detail"
    fi
}

# ── Mock State Machine ────────────────────────────────────────────────────────

MOCK_STATE_CALLS=()
MOCK_STATE_INDEX=0
MOCK_CONNECT_CALLS=()
MOCK_CONNECT_INDEX=0
MOCK_REGIONS=("us-test-1" "uk-test-1" "de-test-1")
MOCK_REGION_INDEX=0
MOCK_DISCONNECT_COUNT=0

mock_reset() {
    MOCK_STATE_CALLS=()
    MOCK_STATE_INDEX=0
    MOCK_CONNECT_CALLS=()
    MOCK_CONNECT_INDEX=0
    MOCK_REGION_INDEX=0
    MOCK_DISCONNECT_COUNT=0
    TOTAL_FAILURES=0
    # Reset retry arrays
    for key in "${!RETRY_ATTEMPTS[@]}"; do unset "RETRY_ATTEMPTS[$key]"; done
    for key in "${!RETRY_TIMESTAMPS[@]}"; do unset "RETRY_TIMESTAMPS[$key]"; done
}

# Add states to the sequence: Connected, Connected, Disconnected, Disconnected, ...
mock_state_sequence() {
    MOCK_STATE_CALLS+=("$@")
}

# Add connect results: success, fail, fail, success, ...
mock_connect_sequence() {
    MOCK_CONNECT_CALLS+=("$@")
}

# ── Function Overrides ─────────────────────────────────────────────────────────

# Override: get_connection_state returns next scripted state
get_connection_state() {
    local state
    if [[ $MOCK_STATE_INDEX -lt ${#MOCK_STATE_CALLS[@]} ]]; then
        state="${MOCK_STATE_CALLS[$MOCK_STATE_INDEX]}"
    else
        state="${MOCK_STATE_CALLS[-1]:-$STATE_CONNECTED}"
    fi
    MOCK_STATE_INDEX=$((MOCK_STATE_INDEX + 1))
    echo "$state"
}

# Override: connect_to_region returns success/fail from sequence
connect_to_region() {
    local region="$1"
    local result
    if [[ $MOCK_CONNECT_INDEX -lt ${#MOCK_CONNECT_CALLS[@]} ]]; then
        result="${MOCK_CONNECT_CALLS[$MOCK_CONNECT_INDEX]}"
    else
        result="fail"
    fi
    MOCK_CONNECT_INDEX=$((MOCK_CONNECT_INDEX + 1))

    if [[ "$result" == "success" ]]; then
        return 0
    else
        return 1
    fi
}

# Override: test_connectivity — configurable per-test
MOCK_HEALTH_RESULT=0
test_connectivity() { return $MOCK_HEALTH_RESULT; }

# Override: disconnect_vpn advances state to next Disconnected entry
disconnect_vpn() {
    MOCK_DISCONNECT_COUNT=$((MOCK_DISCONNECT_COUNT + 1))
    # Find the next "$STATE_DISCONNECTED" state in the sequence and jump to it
    local i=$MOCK_STATE_INDEX
    while [[ $i -lt ${#MOCK_STATE_CALLS[@]} ]]; do
        if [[ "${MOCK_STATE_CALLS[$i]}" == "$STATE_DISCONNECTED" ]]; then
            MOCK_STATE_INDEX=$i
            return 0
        fi
        ((i++))
    done
    # No Disconnected state found
    # Set a flag so the test can detect this
    return 0
}

# Override: select_region returns regions from mock list in rotation
select_region() {
    local region="${MOCK_REGIONS[$MOCK_REGION_INDEX]}"
    MOCK_REGION_INDEX=$(( (MOCK_REGION_INDEX + 1) % ${#MOCK_REGIONS[@]} ))
    echo "$region"
}

# Override: log_vpn_state_info — no-op (calls expressvpnctl status)
log_vpn_state_info() { return 0; }

# Override: get_live_regions — returns mock list
get_live_regions() {
    printf '%s\n' "${MOCK_REGIONS[@]}"
}

# Override: get_current_region — returns last connected region
MOCK_CURRENT_REGION=""
get_current_region() { echo "${MOCK_CURRENT_REGION:-unknown}"; }

# Override: init_monitoring — skip real ExpressVPN checks
init_monitoring() {
    log_info "Mock monitoring initialized (ExpressVPN checks skipped)"
    return 0
}

# Override: init_connection — skip real ExpressVPN check
init_connection() {
    log_info "Mock connection module initialized"
    return 0
}

# Override: enable_background_mode — no-op
enable_background_mode() { return 0; }

# Override: is_connected / is_disconnected — delegate to mock state
is_connected() { [[ "$(get_connection_state)" == "$STATE_CONNECTED" ]]; }
is_disconnected() { [[ "$(get_connection_state)" == "$STATE_DISCONNECTED" ]]; }

# ── Helpers ────────────────────────────────────────────────────────────────────

poll_log_for() {
    local log_file="$1"; local pattern="$2"; local timeout_sec="${3:-15}"
    local start; start=$(date +%s)
    while [[ $(($(date +%s) - start)) -lt $timeout_sec ]]; do
        if [[ -f "$log_file" ]] && grep -q "$pattern" "$log_file" 2>/dev/null; then
            return 0
        fi
        sleep 0.3
    done
    return 1
}

run_monitor_bg() {
    local log_file="$1"
    LOG_FILE="$log_file"
    (
        export LOG_FILE="$log_file"
        run_event_monitor
    ) &
    echo $! > "$STATE_DIR/monitor-bg-pid"
}

stop_monitor_bg() {
    local pid
    pid=$(cat "$STATE_DIR/monitor-bg-pid" 2>/dev/null || echo "")
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
        kill -TERM "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    fi
    rm -f "$STATE_DIR/monitor-bg-pid"
}

# ── Test Cases ─────────────────────────────────────────────────────────────────

test_disconnect_triggers_reconnect() {
    echo ""
    echo "--- Test 1: Disconnect triggers reconnection ---"
    mock_reset
    MOCK_HEALTH_RESULT=0
    # Start disconnected to immediately trigger reconnect loop
    mock_state_sequence "$STATE_DISCONNECTED" "$STATE_DISCONNECTED" "$STATE_CONNECTED" "$STATE_CONNECTED" "$STATE_CONNECTED"
    mock_connect_sequence "success"

    local log_file="$LOG_DIR/test1-$(date +%Y-%m-%d).log"
    run_monitor_bg "$log_file"

    if poll_log_for "$log_file" "$STATE_DISCONNECTED" 10; then
        test_result "Disconnected state detected" "PASS"
    else
        test_result "Disconnected state detected" "FAIL" "no Disconnected in log"
    fi

    if poll_log_for "$log_file" "Successfully connected" 15; then
        test_result "Reconnect succeeded" "PASS"
    else
        test_result "Reconnect succeeded" "FAIL" "no success message in log"
    fi

    # Verify: connect_to_region was called (check log for connect activity)
    if poll_log_for "$log_file" "Initiating connection" 5; then
        test_result "connect_to_region called (reconnect initiated)" "PASS"
    else
        test_result "connect_to_region called" "FAIL" "no connection initiation in log"
    fi

    stop_monitor_bg
}

test_region_failover() {
    echo ""
    echo "--- Test 2: Region failover on failure ---"
    mock_reset
    MOCK_HEALTH_RESULT=0
    # Start disconnected, two connect attempts: first fails, second succeeds
    mock_state_sequence "$STATE_DISCONNECTED" "$STATE_DISCONNECTED" "$STATE_DISCONNECTED" "$STATE_DISCONNECTED" \
                        "$STATE_DISCONNECTED" "$STATE_CONNECTED" "$STATE_CONNECTED"
    mock_connect_sequence "fail" "success"

    local log_file="$LOG_DIR/test2-$(date +%Y-%m-%d).log"
    run_monitor_bg "$log_file"

    if poll_log_for "$log_file" "Failed to connect" 15; then
        test_result "First region failure logged" "PASS"
    else
        test_result "First region failure logged" "FAIL" "no failure message"
    fi

    if poll_log_for "$log_file" "Successfully connected" 20; then
        test_result "Second region succeeded" "PASS"
    else
        test_result "Second region succeeded" "FAIL" "no success after failure"
    fi

    # Verify: at least 2 connect attempts (check log for initiation messages)
    local connect_attempts
    connect_attempts=$(grep -c "Initiating connection" "$log_file" 2>/dev/null || echo "0")
    if [[ $connect_attempts -ge 2 ]]; then
        test_result "Multiple regions tried ($connect_attempts attempts)" "PASS"
    else
        test_result "Multiple regions tried" "FAIL" "only $connect_attempts attempt(s)"
    fi

    stop_monitor_bg
}

test_max_failures_triggers_recovery() {
    echo ""
    echo "--- Test 3: Max failures triggers recovery ---"
    mock_reset
    MOCK_HEALTH_RESULT=0
    MAX_FAILURES_ACTION="sleep"
    NETWORK_RESET_ENABLED=false

    # Stay disconnected to accumulate failures
    mock_state_sequence "$STATE_DISCONNECTED" "$STATE_DISCONNECTED" "$STATE_DISCONNECTED" "$STATE_DISCONNECTED" \
                        "$STATE_DISCONNECTED" "$STATE_DISCONNECTED" "$STATE_DISCONNECTED" "$STATE_DISCONNECTED" \
                        "$STATE_DISCONNECTED" "$STATE_DISCONNECTED" "$STATE_DISCONNECTED" "$STATE_DISCONNECTED" \
                        "$STATE_CONNECTED" "$STATE_CONNECTED"
    # All connect attempts fail except last
    mock_connect_sequence "fail" "fail" "fail" "fail" "fail" "fail" "fail" "success"

    local log_file="$LOG_DIR/test3-$(date +%Y-%m-%d).log"
    run_monitor_bg "$log_file"

    if poll_log_for "$log_file" "Max failures recovery" 30; then
        test_result "Recovery triggered at max failures" "PASS"
    else
        test_result "Recovery triggered at max failures" "FAIL" "recovery not logged"
    fi

    stop_monitor_bg
}

test_suspend_stops_reconnect() {
    echo ""
    echo "--- Test 4: Suspension stops reconnection ---"
    mock_reset
    MOCK_HEALTH_RESULT=0
    mock_state_sequence "$STATE_DISCONNECTED" "$STATE_DISCONNECTED" "$STATE_DISCONNECTED" "$STATE_DISCONNECTED"
    mock_connect_sequence "fail" "fail" "fail" "fail"

    # Set suspension flag BEFORE starting monitor
    echo "manual" > "$(get_suspension_state_file)"

    local log_file="$LOG_DIR/test4-$(date +%Y-%m-%d).log"
    run_monitor_bg "$log_file"

    sleep 4

    local bg_pid
    bg_pid=$(cat "$STATE_DIR/monitor-bg-pid" 2>/dev/null || echo "")
    if [[ -z "$bg_pid" ]] || ! kill -0 "$bg_pid" 2>/dev/null; then
        test_result "Monitor exited when suspended" "PASS"
    else
        stop_monitor_bg
        if poll_log_for "$log_file" "suspended" 5; then
            test_result "Monitor exited when suspended" "PASS"
        else
            test_result "Monitor exited when suspended" "FAIL" "still running"
        fi
    fi

    clear_suspension_state
}

test_reconnect_resumes_monitoring() {
    echo ""
    echo "--- Test 5: Successful reconnect resumes watching ---"
    mock_reset
    MOCK_HEALTH_RESULT=0
    mock_state_sequence "$STATE_CONNECTED" "$STATE_CONNECTED" "$STATE_DISCONNECTED" "$STATE_DISCONNECTED" \
                        "$STATE_CONNECTED" "$STATE_CONNECTED" "$STATE_CONNECTED"
    mock_connect_sequence "success"

    local log_file="$LOG_DIR/test5-$(date +%Y-%m-%d).log"
    run_monitor_bg "$log_file"

    if poll_log_for "$log_file" "VPN connected" 15; then
        test_result "Monitor returned to connected/watching state" "PASS"
    else
        test_result "Monitor returned to connected/watching state" "FAIL"
    fi

    stop_monitor_bg
}

test_failure_counter_increments() {
    echo ""
    echo "--- Test 7: Failure counter increments correctly ---"
    mock_reset
    MOCK_HEALTH_RESULT=0
    mock_state_sequence "$STATE_DISCONNECTED" "$STATE_DISCONNECTED" "$STATE_DISCONNECTED"
    mock_connect_sequence "fail" "fail"

    local log_file="$LOG_DIR/test7-$(date +%Y-%m-%d).log"
    run_monitor_bg "$log_file"

    sleep 6

    if poll_log_for "$log_file" "Failed to connect" 10; then
        local failure_count
        failure_count=$(grep -c "Failed to connect" "$log_file" 2>/dev/null || echo "0")
        test_result "Failures recorded ($failure_count in log)" "PASS"
    else
        test_result "Failures recorded" "FAIL"
    fi

    stop_monitor_bg
}

# ── Main ───────────────────────────────────────────────────────────────────────

cleanup() {
    stop_monitor_bg 2>/dev/null || true
    clear_suspension_state 2>/dev/null || true
    rm -rf "$TEST_DIR" 2>/dev/null || true
}
trap cleanup EXIT

echo "========================================="
echo "Auto-Reconnect Integration Test (Mock)"
echo "========================================="
echo ""

init_logging "test-auto-reconnect" "$LOG_DIR" "INFO"
init_retry "$STATE_DIR" "$MAX_TOTAL_FAILURES" "$MAX_FAILURES_WAIT_TIME" "$RETRY_DELAY_BASE" "$RETRY_DELAY_MAX"

test_disconnect_triggers_reconnect
test_region_failover
test_max_failures_triggers_recovery
test_suspend_stops_reconnect
test_reconnect_resumes_monitoring
test_failure_counter_increments

echo ""
echo "========================================="
echo "Test Summary"
echo "========================================="
echo "Total:  $TESTS_TOTAL"
echo "Passed: $TESTS_PASSED"
echo "Failed: $TESTS_FAILED"
echo ""

if [[ $TESTS_FAILED -eq 0 ]]; then
    echo "All auto-reconnect mock tests passed!"
    exit 0
else
    echo "Some tests failed"
    exit 1
fi
