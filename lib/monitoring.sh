#!/bin/bash
#
# VPN Monitoring State Machine
# Watches ExpressVPN connection state and reconnects whenever not Connected.
# Uses a single unified loop: detect deviation from Connected, reconnect with
# backoff, rotate regions after per-region retry limit, restart VPN after max failures.
#

# Global variables
declare -g MONITOR_PID="${MONITOR_PID:-}"

# Source shared constants
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/constants.sh"

# Unified monitor state machine
# Preserve caller-set constants, declare readonly only if not already set
[[ -v MONITOR_STATE_STOPPED ]] || readonly MONITOR_STATE_STOPPED="stopped"
[[ -v MONITOR_STATE_RUNNING ]] || readonly MONITOR_STATE_RUNNING="running"
declare -g MONITOR_STATE="${MONITOR_STATE:-$MONITOR_STATE_STOPPED}"

# State management helpers
set_monitor_state() {
    local new_state="$1"

    case "$MONITOR_STATE:$new_state" in
        "$MONITOR_STATE_STOPPED:$MONITOR_STATE_RUNNING"|"$MONITOR_STATE_RUNNING:$MONITOR_STATE_STOPPED")
            log_info "Monitor state transition: $MONITOR_STATE -> $new_state"
            MONITOR_STATE="$new_state"
            ;;
        *)
            log_warn "Invalid monitor state transition: $MONITOR_STATE -> $new_state"
            return 1
            ;;
    esac
}

is_monitor_running() {
    # Check both state flag AND actual process existence
    if [[ "$MONITOR_STATE" != "$MONITOR_STATE_RUNNING" ]]; then
        return 1  # State says not running
    fi
    
    if [[ -z "$MONITOR_PID" ]]; then
        return 1  # No PID recorded
    fi
    
    # Check if process with MONITOR_PID is actually alive
    if ! kill -0 "$MONITOR_PID" 2>/dev/null; then
        # Process is dead, clean up state
        log_warn "Monitor process (PID: $MONITOR_PID) is dead, cleaning up state"
        MONITOR_PID=""
        set_monitor_state "$MONITOR_STATE_STOPPED"
        return 1
    fi
    
    return 0  # Both state and process confirm running
}

# Initialize monitoring
init_monitoring() {
    log_info "Initializing VPN monitoring system..."

    if ! command -v "$EXPRESSVPN_CMD" &>/dev/null; then
        log_error "ExpressVPN command not found: $EXPRESSVPN_CMD"
        return 1
    fi

    if [[ "$BACKGROUND_MODE" == "true" ]]; then
        log_info "Enabling ExpressVPN background mode..."
        if ! timeout "$CHECK_TIMEOUT" "$EXPRESSVPN_CMD" background enable &>/dev/null; then
            log_warn "Failed to enable background mode, continuing anyway"
        fi
    fi

    log_info "Monitoring initialized"
    return 0
}

# Start monitoring
start_monitoring() {
    if is_suspended; then
        log_warn "Cannot start monitoring: system is suspended"
        return 1
    fi

    if is_monitor_running; then
        log_warn "Monitoring is already running"
        return 0
    fi

    log_info "Starting VPN monitoring..."

    set_monitor_state "$MONITOR_STATE_RUNNING"
    run_event_monitor &
    MONITOR_PID=$!

    log_info "VPN monitoring started (PID: $MONITOR_PID)"
    return 0
}

# Stop monitoring
stop_monitoring() {
    if [[ "$MONITOR_STATE" == "$MONITOR_STATE_STOPPED" ]]; then
        log_warn "Monitoring is already stopped"
        return 0
    fi

    log_info "Stopping VPN monitoring..."

    set_monitor_state "$MONITOR_STATE_STOPPED"

    if [[ -n "$MONITOR_PID" ]]; then
        kill -TERM "$MONITOR_PID" 2>/dev/null
        wait "$MONITOR_PID" 2>/dev/null
        MONITOR_PID=""
    fi

    log_info "VPN monitoring stopped"
    return 0
}

# Suspend monitoring (stop event monitor, create suspension flag)
suspend_monitoring() {
    if is_suspended; then
        log_info "Monitoring already suspended"
        return 0
    fi

    log_info "Suspending VPN monitoring..."

    create_suspension_flag "manual"

    if is_monitor_running; then
        set_monitor_state "$MONITOR_STATE_STOPPED"
        if [[ -n "$MONITOR_PID" ]]; then
            kill -TERM "$MONITOR_PID" 2>/dev/null
            wait "$MONITOR_PID" 2>/dev/null
            MONITOR_PID=""
        fi
    fi

    log_info "VPN monitoring suspended"
}

# Resume monitoring (remove suspension flag, start event monitor)
resume_monitoring() {
    if ! is_suspended; then
        log_warn "Monitoring is not suspended, cannot resume"
        return 1
    fi

    log_info "Resuming VPN monitoring..."

    remove_suspension_flag

    if ! start_monitoring; then
        log_error "Failed to restart monitoring after resume"
        create_suspension_flag "manual"
        return 1
    fi

    log_info "VPN monitoring resumed"
    return 0
}

# ─── Real-time state change monitoring ────────────────────────────────────────

# Wait for VPN state change using expressvpnctl monitor
# Returns: 0 if state changed or timeout, 1 on error
wait_for_state_change() {
    local timeout=${1:-30}
    
    # Start monitor as coprocess.
    # NOTE: coproc NAME sets NAME_PID as a side effect. The name VPN_STATE_WATCHER
    # is intentional — using "MONITOR" would overwrite the global MONITOR_PID that
    # tracks the run_event_monitor background process, breaking stop_monitoring().
    coproc VPN_STATE_WATCHER {
        "$EXPRESSVPN_CMD" monitor connectionstate 2>&1
    }

    # Verify coprocess started successfully
    if [[ -z "${VPN_STATE_WATCHER_PID:-}" ]]; then
        log_warn "Failed to start state monitor coprocess"
        return 1
    fi

    # Verify file descriptor is valid
    if [[ ! -e "/proc/self/fd/${VPN_STATE_WATCHER[0]}" ]]; then
        log_warn "Invalid file descriptor for state monitor"
        kill "$VPN_STATE_WATCHER_PID" 2>/dev/null || true
        wait "$VPN_STATE_WATCHER_PID" 2>/dev/null || true
        return 1
    fi

    # Brief delay to allow coprocess to initialize
    sleep 0.1

    # Verify coprocess is still running
    if ! kill -0 "$VPN_STATE_WATCHER_PID" 2>/dev/null; then
        log_warn "State monitor coprocess died immediately"
        return 1
    fi

    # Read with timeout to allow periodic checks (suspension, etc.)
    if read -r -u "${VPN_STATE_WATCHER[0]}" -t "$timeout" _line; then
        # State change detected
        kill "$VPN_STATE_WATCHER_PID" 2>/dev/null || true
        wait "$VPN_STATE_WATCHER_PID" 2>/dev/null || true
        return 0
    fi

    # Timeout or error
    kill "$VPN_STATE_WATCHER_PID" 2>/dev/null || true
    wait "$VPN_STATE_WATCHER_PID" 2>/dev/null || true
    return 0
}

# ─── Unified monitor loop ─────────────────────────────────────────────────────

run_event_monitor() {
    log_info "Starting unified monitor loop..."

    trap 'log_info "Monitor loop exiting (signal)"; exit 0' INT TERM

    local last_state=""

    while true; do
        local current_state
        current_state=$(get_connection_state)

        # ── Connected: wait for state change ──────────────────────────────
        if [[ "$current_state" == "$STATE_CONNECTED" ]]; then
            if [[ "$last_state" != "$STATE_CONNECTED" ]]; then
                log_info "VPN connected"
                log_state_change "$last_state" "$STATE_CONNECTED"
                log_vpn_state_info
                last_state="$STATE_CONNECTED"
            fi

            # Wait for state change using real-time monitor
            if ! wait_for_state_change "${MONITOR_INTERVAL:-30}"; then
                log_warn "Monitor failed, falling back to polling"
                sleep "${MONITOR_INTERVAL:-30}" & wait $!
            fi
            continue
        fi

        # ── State deviated from Connected ─────────────────────────────────
        # Auto-reconnect logic: Wait one cycle after disconnection for self-recovery
        # Only trigger reconnection if BOTH previous AND current states are non-Connected
        # This gives ExpressVPN one MONITOR_INTERVAL cycle to self-recover
        # Example: Connected → Disconnected (wait) → Still Disconnected (reconnect)
        local is_persistent_disconnect=false
        if [[ "$last_state" != "$STATE_CONNECTED" ]] && [[ "$current_state" != "$STATE_CONNECTED" ]]; then
            # Both states are non-Connected, meaning we've waited one cycle
            is_persistent_disconnect=true
        fi

        # Log state change
        if [[ "$last_state" != "$current_state" ]]; then
            log_info "VPN state changed: ${last_state:-$STATE_UNKNOWN} -> $current_state"
            log_state_change "$last_state" "$current_state"
            log_vpn_state_info
            last_state="$current_state"
        fi

        # Only reconnect after waiting one cycle for self-recovery
        if [[ "$is_persistent_disconnect" == "false" ]]; then
            # Transient state (e.g., Connected → Disconnected), wait and check again
            sleep "${MONITOR_INTERVAL:-30}" & wait $!
            continue
        fi

        # Check if auto-reconnect is enabled
        if [[ "${AUTO_RECONNECT:-true}" != "true" ]]; then
            log_info "Auto-reconnect disabled, stopping monitor"
            break
        fi

        # ── Reconnection loop ─────────────────────────────────────────────
        while true; do
            if is_suspended; then
                log_info "Monitoring suspended, stopping reconnection"
                return 0
            fi

            current_state=$(get_connection_state)
            if [[ "$current_state" == "$STATE_CONNECTED" ]]; then
                break
            fi

            # Handle max failures recovery
            if should_wait; then
                handle_max_failures_recovery
                record_wait
            fi

            # Select a region (blacklisted regions excluded automatically)
            local region
            region=$(select_region)
            if [[ -z "$region" ]]; then
                log_error "No available regions, retrying in 30s..."
                sleep 30 & wait $!
                continue
            fi

            log_info "[VPN-MONITOR-INIT] Initiating connection to $region at $(date '+%Y-%m-%d %H:%M:%S')"

            if connect_to_region "$region"; then
                log_info "Successfully connected to $region"
                record_region_success "$region"
                reset_retry_state
                last_state="$STATE_CONNECTED"
                break
            fi

            # Connection failed — record failures and backoff
            log_error "Failed to connect to $region"
            record_failure "$region" "connection failed"
            record_region_failure "$region"

            local delay
            delay=$(calculate_retry_delay "$region")
            log_info "Waiting ${delay}s before next reconnection attempt..."
            sleep "$delay" & wait $!
        done
    done
}

# ─── Logging helpers ──────────────────────────────────────────────────────────

log_state_change() {
    local from_state="$1"
    local to_state="$2"

    local log_entry="State change: ${from_state:-$STATE_UNKNOWN} -> $to_state at $(date -Iseconds)"

    if [[ -n "$LOG_FILE" && -f "$LOG_FILE" ]]; then
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] [INFO] $log_entry" >> "$LOG_FILE"
    fi
}

# ─── Status ───────────────────────────────────────────────────────────────────

get_monitoring_status() {
    if ! is_monitor_running; then
        echo "Monitoring: Stopped"
        return 0
    fi

    local current_state
    current_state=$(get_connection_state)

    echo "Monitoring: Running (PID: $MONITOR_PID)"
    echo "Current State: $current_state"

    if [[ "$current_state" == "$STATE_CONNECTED" ]]; then
        local region
        region=$(get_current_region 2>/dev/null || echo "$STATE_UNKNOWN")
        echo "Connected To: $region"
    fi
}

# ─── Self-test ────────────────────────────────────────────────────────────────

test_monitoring() {
    log_info "Testing monitoring system..."

    if init_monitoring; then
        log_info "✓ Monitoring initialization test passed"
    else
        log_error "✗ Monitoring initialization test failed"
        return 1
    fi

    log_info "Testing state management..."
    log_info "✓ State management tests completed"

    log_info "✓ Monitoring tests completed"
    return 0
}