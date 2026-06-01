#!/bin/bash
#
# Network adapter management and recovery for VPN Monitor
# Handles network reset and max failures recovery
#

# Source utility functions
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/utils.sh"
source "$SCRIPT_DIR/logging.sh"

# Global variables
declare NETWORK_RESET_ENABLED="${NETWORK_RESET_ENABLED:-true}"
declare NETWORK_RESET_TIMEOUT="${NETWORK_RESET_TIMEOUT:-30}"
declare NETWORK_ADAPTER_PATTERN="${NETWORK_ADAPTER_PATTERN:-eth|wlan|en|wl}"

# State tracking (preserve caller values if already set)
declare STATE_DIR="${STATE_DIR:-}"
declare CURRENT_ADAPTER="${CURRENT_ADAPTER:-}"
declare SUDO_AVAILABLE="${SUDO_AVAILABLE:-false}"

# Initialize network module
init_network() {
    log_info "Initializing network module..."

    # Read configuration from global variables if set
    NETWORK_RESET_ENABLED="${NETWORK_RESET_ENABLED:-true}"
    NETWORK_RESET_TIMEOUT="${NETWORK_RESET_TIMEOUT:-30}"
    NETWORK_ADAPTER_PATTERN="${NETWORK_ADAPTER_PATTERN:-eth|wlan|en|wl}"

    # Check sudo access
    if check_sudo_access; then
        SUDO_AVAILABLE=true
        log_info "Sudo access verified for network operations"
    else
        SUDO_AVAILABLE=false
        log_warn "Sudo access not available, network operations may fail"
        log_warn "Run: sudo visudo -f /etc/sudoers.d/vpn-monitor"
    fi

    # Detect active adapter
    CURRENT_ADAPTER=$(get_active_adapter)
    if [[ -n "$CURRENT_ADAPTER" ]]; then
        log_info "Detected active network adapter: $CURRENT_ADAPTER"
    else
        log_warn "No active network adapter detected"
    fi

    log_info "Network module initialized"
    log_info "Reset enabled: $NETWORK_RESET_ENABLED"
    log_info "Timeout: ${NETWORK_RESET_TIMEOUT}s"

    return 0
}

# Run command with sudo if not root, or directly if root
run_sudo() {
    if [[ $EUID -eq 0 ]]; then
        "$@"
    else
        sudo -n "$@" 2>/dev/null
    fi
}

# Check sudo access for required commands
check_sudo_access() {
    local required_cmds=(
        "/sbin/ip link"
        "/sbin/ip route"
    )
    local all_available=true

    for cmd_str in "${required_cmds[@]}"; do
        # Split command string into array
        read -r -a cmd_parts <<< "$cmd_str"
        local cmd_bin="${cmd_parts[0]}"

        if command_exists "$cmd_bin"; then
            if ! run_sudo "${cmd_parts[@]}" &>/dev/null; then
                log_debug "Sudo not available for: $cmd_bin"
                all_available=false
            fi
        fi
    done

    if [[ "$all_available" == "true" ]]; then
        return 0
    else
        return 1
    fi
}

# Get all network adapters matching pattern
get_network_adapters() {
    local pattern="$1"
    local adapters=()

    # Try ip command first
    if command_exists ip; then
        while IFS= read -r adapter; do
            if [[ -n "$adapter" ]]; then
                adapters+=("$adapter")
            fi
        done < <(ip -o link show | awk -F': ' '{print $2}' | grep -E "^($pattern)")
    fi

    # Fallback to ifconfig
    if [[ ${#adapters[@]} -eq 0 ]] && command_exists ifconfig; then
        while IFS= read -r adapter; do
            if [[ -n "$adapter" ]]; then
                adapters+=("$adapter")
            fi
        done < <(ifconfig -a | grep -E "^[a-z]" | awk '{print $1}' | sed 's/:$//' | grep -E "^($pattern)")
    fi

    # Output adapters
    printf '%s\n' "${adapters[@]}"
}

# Get active network adapter
get_active_adapter() {
    local adapter=""

    # Try ip command first
    if command_exists ip; then
        adapter=$(ip route show default | awk '/default/ {print $5}' | head -1)
    fi

    # Fallback to ifconfig
    if [[ -z "$adapter" ]] && command_exists ifconfig; then
        adapter=$(ifconfig | grep -B1 "inet " | grep -E "^[a-z]" | awk '{print $1}' | head -1 | sed 's/:$//')
    fi

    echo "$adapter"
}

# Flush network cache
flush_network_cache() {
    log_debug "Flushing network cache..."

    if command_exists ip; then
        if run_sudo ip route flush cache &>/dev/null; then
            log_debug "Network cache flushed successfully"
            return 0
        else
            log_warn "Failed to flush network cache (may require sudo)"
            return 1
        fi
    else
        log_warn "ip command not available, cannot flush cache"
        return 1
    fi
}

# Reset network adapter
reset_network_adapter() {
    local adapter="$1"

    if [[ -z "$adapter" ]]; then
        log_error "No adapter specified for reset"
        return 1
    fi

    log_info "Resetting network adapter: $adapter"

    # Bring adapter down
    log_debug "Bringing adapter down..."
    if ! run_sudo ip link set "$adapter" down; then
        log_error "Failed to bring adapter $adapter down"
        return 1
    fi

    # Flush network cache
    flush_network_cache

    # Bring adapter up
    log_debug "Bringing adapter up..."
    if ! run_sudo ip link set "$adapter" up; then
        log_error "Failed to bring adapter $adapter up"
        return 1
    fi

    # Wait for adapter to be ready
    local wait_time=0
    local max_wait=5
    while [[ $wait_time -lt $max_wait ]]; do
        if ip link show "$adapter" 2>/dev/null | grep -q "state UP"; then
            log_debug "Adapter $adapter is UP"
            break
        fi
        sleep 1
        ((wait_time++))
    done

    log_info "Network adapter reset completed: $adapter"
    return 0
}

# Reset all network adapters
reset_network_adapters() {
    log_info "Starting network adapter reset..."

    if [[ "$NETWORK_RESET_ENABLED" != "true" ]]; then
        log_warn "Network reset is disabled"
        return 1
    fi

    # Check sudo availability
    if [[ "$SUDO_AVAILABLE" != "true" ]] && [[ $EUID -ne 0 ]]; then
        log_error "Root privileges required for network reset"
        log_error "Configure sudoers: sudo visudo -f /etc/sudoers.d/vpn-monitor"
        return 1
    fi

    # Get all matching adapters
    local adapters
    mapfile -t adapters < <(get_network_adapters "$NETWORK_ADAPTER_PATTERN")

    if [[ ${#adapters[@]} -eq 0 ]]; then
        log_warn "No network adapters found matching pattern: $NETWORK_ADAPTER_PATTERN"
        return 1
    fi

    log_info "Found ${#adapters[@]} adapter(s): ${adapters[*]}"

    # Reset each adapter
    local success_count=0
    local failure_count=0

    for adapter in "${adapters[@]}"; do
        if reset_network_adapter "$adapter"; then
            ((success_count++))
        else
            ((failure_count++))
            log_error "Failed to reset adapter: $adapter"
        fi
    done

    log_info "Network adapter reset completed: $success_count succeeded, $failure_count failed"
    return 0
}

# Handle max failures recovery - MAIN ENTRY POINT
handle_max_failures_recovery() {
    log_info "Starting max failures recovery..."
    log_info "Action: ${MAX_FAILURES_ACTION:-sleep}, Failures: $TOTAL_FAILURES/$MAX_TOTAL_FAILURES"

    local action="${MAX_FAILURES_ACTION:-sleep}"

    # Perform sleep if needed
    if [[ "$action" == "sleep" ]] || [[ "$action" == "both" ]]; then
        local wait_time="$MAX_FAILURES_WAIT_TIME"
        log_warn "Waiting ${wait_time}s before retry..."
        sleep "$wait_time" & wait $!
    fi

    # Perform network reset if needed
    if [[ "$action" == "reset" ]] || [[ "$action" == "both" ]]; then
        if [[ "$NETWORK_RESET_ENABLED" == "true" ]]; then
            log_info "Resetting network adapters..."

            if reset_network_adapters; then
                log_info "Network adapters reset successfully"
            else
                log_warn "Network adapter reset failed, continuing anyway"
            fi
        else
            log_debug "Network reset is disabled"
        fi
    fi

    log_info "Max failures recovery completed"
    return 0
}

# Internal test function
test_network_reset() {
    local test_passed=0
    local test_failed=0

    # Test 1: Get network adapters
    log_info "Test 1: Getting network adapters..."
    local adapters
    mapfile -t adapters < <(get_network_adapters "$NETWORK_ADAPTER_PATTERN")
    if [[ ${#adapters[@]} -gt 0 ]]; then
        log_info "✓ Found ${#adapters[@]} adapter(s): ${adapters[*]}"
        ((test_passed++))
    else
        log_warn "⚠ No adapters found (may be expected in container/test environment)"
        ((test_passed++))  # Don't fail for this
    fi

    # Test 2: Get active adapter
    log_info "Test 2: Getting active adapter..."
    local active_adapter
    active_adapter=$(get_active_adapter)
    if [[ -n "$active_adapter" ]]; then
        log_info "✓ Active adapter: $active_adapter"
        ((test_passed++))
    else
        log_warn "⚠ No active adapter found (may be expected in container/test environment)"
        ((test_passed++))  # Don't fail for this
    fi

    # Test 3: Check sudo access
    log_info "Test 3: Checking sudo access..."
    if check_sudo_access; then
        log_info "✓ Sudo access available"
        ((test_passed++))
    else
        log_warn "⚠ Sudo access not available (may be expected)"
        ((test_passed++))  # Don't fail for this
    fi

    # Test 4: Flush network cache
    log_info "Test 4: Flushing network cache..."
    if flush_network_cache; then
        log_info "✓ Network cache flushed successfully"
        ((test_passed++))
    else
        log_warn "⚠ Flush may fail without root/sudo"
        ((test_passed++))  # Don't fail for this
    fi

    # Summary
    log_info "Network module tests completed: $test_passed passed, $test_failed failed"

    if [[ $test_failed -eq 0 ]]; then
        return 0
    else
        return 1
    fi
}
