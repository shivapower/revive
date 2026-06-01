#!/bin/bash
#
# ExpressVPN CLI interface for VPN Monitor
#

# Source utility functions
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/utils.sh"
source "$SCRIPT_DIR/logging.sh"
source "$SCRIPT_DIR/constants.sh"

# Global variables
declare EXPRESSVPN_CMD="${EXPRESSVPN_CMD:-expressvpnctl}"
declare CONNECT_TIMEOUT="${CONNECT_TIMEOUT:-30}"
declare CHECK_TIMEOUT="${CHECK_TIMEOUT:-10}"
declare BACKGROUND_MODE="${BACKGROUND_MODE:-true}"

# Initialize ExpressVPN connection module
init_connection() {
    local expressvpn_cmd=${1:-"expressvpnctl"}
    local background_mode=${2:-true}
    local check_timeout=${3:-10}
    local connect_timeout=${4:-30}

    EXPRESSVPN_CMD="$expressvpn_cmd"
    BACKGROUND_MODE="$background_mode"
    CHECK_TIMEOUT="$check_timeout"
    CONNECT_TIMEOUT="$connect_timeout"

    # Validate ExpressVPN command exists
    if ! command_exists "$EXPRESSVPN_CMD"; then
        log_error "ExpressVPN command not found: $EXPRESSVPN_CMD"
        return 1
    fi

    # Enable background mode if requested
    if [[ "$BACKGROUND_MODE" == "true" ]]; then
        enable_background_mode
    fi

    log_info "ExpressVPN connection module initialized"
    log_info "Command: $EXPRESSVPN_CMD"
    log_info "Background mode: $BACKGROUND_MODE"
    log_info "Check timeout: ${CHECK_TIMEOUT}s"
    log_info "Connection timeout: ${CONNECT_TIMEOUT}s"

    return 0
}

# Enable background mode
enable_background_mode() {
    log_info "Enabling ExpressVPN background mode..."

    local output
    local exit_code

    output=$(timeout "$CHECK_TIMEOUT" "$EXPRESSVPN_CMD" background enable 2>&1)
    exit_code=$?

    if [[ $exit_code -eq 0 ]]; then
        log_info "Background mode enabled successfully"
        return 0
    else
        log_warn "Failed to enable background mode: $output"
        return 1
    fi
}

# Get current connection state
get_connection_state() {
    local output
    local exit_code

    output=$(timeout "$CHECK_TIMEOUT" "$EXPRESSVPN_CMD" get connectionstate 2>&1)
    exit_code=$?

    if [[ $exit_code -eq 0 ]]; then
        # Extract the state from output
        local state=$(echo "$output" | grep -E "$STATE_ALL_PATTERN" | head -1)

        if [[ -n "$state" ]]; then
            echo "$state"
            log_debug "Connection state: $state"
            return 0
        else
            log_error "Could not parse connection state from output: $output"
            echo "$STATE_DISCONNECTED"
            return 1
        fi
    else
        log_error "Failed to get connection state: $output"
        echo "$STATE_DISCONNECTED"
        return 1
    fi
}

# Check if connected
is_connected() {
    local state=$(get_connection_state)

    if [[ "$state" == "$STATE_CONNECTED" ]]; then
        return 0
    else
        return 1
    fi
}

# Check if disconnected
is_disconnected() {
    local state=$(get_connection_state)

    if [[ "$state" == "$STATE_DISCONNECTED" ]]; then
        return 0
    else
        return 1
    fi
}

# Check if connecting
is_connecting() {
    local state=$(get_connection_state)

    if [[ "$state" == "$STATE_CONNECTING" ]] || [[ "$state" == "$STATE_RECONNECTING" ]]; then
        return 0
    else
        return 1
    fi
}

# Connect to a region
connect_to_region() {
    local region=$1
    local timeout=${2:-$CONNECT_TIMEOUT}

    # Log VPN monitor initiation with timestamp for tracking
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    log_info "[VPN-MONITOR-INIT] Initiating connection to $region at $timestamp"

    log_info "Connecting to region: $region"

    local output
    local exit_code

    # Build command
    local connect_cmd="$EXPRESSVPN_CMD connect"
    if [[ -n "$region" && "$region" != "smart" ]]; then
        connect_cmd="$connect_cmd \"$region\""
    else
        connect_cmd="$connect_cmd smart"
    fi

    # Execute connection command with timeout
    output=$(timeout "$timeout" bash -c "$connect_cmd" 2>&1)
    exit_code=$?

    log_command "$connect_cmd" "$output" "$exit_code"

    if [[ $exit_code -eq 0 ]]; then
        log_info "Connection command executed successfully"

        # Wait for connection to establish
        local wait_start=$(date +%s)
        local connected=false

        while [[ $(($(date +%s) - wait_start)) -lt $timeout ]]; do
            if is_connected; then
                connected=true
                break
            elif is_disconnected; then
                # Connection failed
                break
            fi
            sleep 1
        done

        if [[ "$connected" == "true" ]]; then
            local connect_time=$(($(date +%s) - wait_start))
            log_connection_success "$region" "$connect_time"
            return 0
        else
            log_error "Connection to $region did not establish within ${timeout}s"
            return 1
        fi
    else
        log_error "Connection to $region failed with exit code: $exit_code"
        log_error "Output: $output"
        return 1
    fi
}

# Disconnect from VPN
disconnect_vpn() {
    log_info "Disconnecting from VPN..."

    local output
    local exit_code

    output=$(timeout "$CHECK_TIMEOUT" "$EXPRESSVPN_CMD" disconnect 2>&1)
    exit_code=$?

    log_command "$EXPRESSVPN_CMD disconnect" "$output" "$exit_code"

    if [[ $exit_code -eq 0 ]]; then
        log_info "Disconnect command executed successfully"

        # Wait for disconnection
        local wait_start=$(date +%s)
        local disconnected=false

        while [[ $(($(date +%s) - wait_start)) -lt $CHECK_TIMEOUT ]]; do
            if is_disconnected; then
                disconnected=true
                break
            fi
            sleep 1
        done

        if [[ "$disconnected" == "true" ]]; then
            log_info "Disconnected successfully"
            return 0
        else
            log_warn "Disconnect command executed but connection still active"
            return 1
        fi
    else
        log_error "Disconnect failed with exit code: $exit_code"
        log_error "Output: $output"
        return 1
    fi
}

# Get current region
get_current_region() {
    local output
    local exit_code

    output=$(timeout "$CHECK_TIMEOUT" "$EXPRESSVPN_CMD" get region 2>&1)
    exit_code=$?

    if [[ $exit_code -eq 0 ]]; then
        # Extract region from output
        local region=$(echo "$output" | grep -v -- "^$" | tail -1 | tr -d '\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')

        if [[ -n "$region" ]]; then
            echo "$region"
            log_debug "Current region: $region"
            return 0
        else
            log_error "Could not parse region from output: $output"
            echo ""
            return 1
        fi
    else
        log_error "Failed to get current region: $output"
        echo ""
        return 1
    fi
}

# Get available regions from live CLI query
get_live_regions() {
    local output
    local exit_code

    output=$(timeout "$CHECK_TIMEOUT" "$EXPRESSVPN_CMD" get regions 2>&1)
    exit_code=$?

    if [[ $exit_code -eq 0 ]]; then
        # Parse regions list (skip header lines, get one region per line)
        local regions=$(echo "$output" | grep -E "^[a-z]{2}-[a-zA-Z]+-[0-9]+$" | sort)

        if [[ -n "$regions" ]]; then
            echo "$regions"
            log_debug "Found $(echo "$regions" | wc -l) available regions"
            return 0
        else
            log_warn "No regions found in output, trying alternative parsing..."
            # Try alternative parsing
            regions=$(echo "$output" | grep -v "^$" | grep -v "Regions:" | grep -v -- "---" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | sort)
            echo "$regions"
            return 0
        fi
    else
        log_error "Failed to get available regions: $output"
        echo ""
        return 1
    fi
}

# Get VPN IP address
get_vpn_ip() {
    local output
    local exit_code

    output=$(timeout "$CHECK_TIMEOUT" "$EXPRESSVPN_CMD" get vpnip 2>&1)
    exit_code=$?

    if [[ $exit_code -eq 0 ]]; then
        # Extract IP address
        local ip=$(echo "$output" | grep -oE "([0-9]{1,3}\.){3}[0-9]{1,3}" | head -1)

        if [[ -n "$ip" ]]; then
            echo "$ip"
            log_debug "VPN IP address: $ip"
            return 0
        else
            log_debug "No VPN IP address (may be disconnected)"
            echo ""
            return 1
        fi
    else
        log_error "Failed to get VPN IP: $output"
        echo ""
        return 1
    fi
}

# Get public IP address (without VPN)
get_public_ip() {
    local output
    local exit_code

    output=$(timeout "$CHECK_TIMEOUT" "$EXPRESSVPN_CMD" get pubip 2>&1)
    exit_code=$?

    if [[ $exit_code -eq 0 ]]; then
        # Extract IP address
        local ip=$(echo "$output" | grep -oE "([0-9]{1,3}\.){3}[0-9]{1,3}" | head -1)

        if [[ -n "$ip" ]]; then
            echo "$ip"
            log_debug "Public IP address: $ip"
            return 0
        else
            log_error "Could not parse public IP from output: $output"
            echo ""
            return 1
        fi
    else
        log_error "Failed to get public IP: $output"
        echo ""
        return 1
    fi
}

# Get connection status summary
get_status_summary() {
    local output
    local exit_code

    output=$(timeout "$CHECK_TIMEOUT" "$EXPRESSVPN_CMD" status 2>&1)
    exit_code=$?

    if [[ $exit_code -eq 0 ]]; then
        echo "$output"
        log_debug "Status summary retrieved"
        return 0
    else
        log_error "Failed to get status summary: $output"
        echo ""
        return 1
    fi
}

# Monitor connection state changes
monitor_connection_state() {
    log_info "Starting connection state monitoring..."

    local output
    local exit_code

    # Start monitoring in background
    coproc MONITOR_PROC {
        "$EXPRESSVPN_CMD" monitor connectionstate 2>&1
    }

    local monitor_pid=$MONITOR_PROC_PID

    # Read from monitor process
    while read -r -u "${MONITOR_PROC[0]}" line; do
        if [[ -n "$line" ]]; then
            # Check if line contains a valid state
            local state=$(echo "$line" | grep -E "$STATE_ALL_PATTERN")

            if [[ -n "$state" ]]; then
                log_debug "Monitor detected state change: $state"
                echo "$state"
            fi
        fi
    done

    # Clean up monitor process
    kill "$monitor_pid" 2>/dev/null || true
    wait "$monitor_pid" 2>/dev/null || true

    log_info "Connection state monitoring stopped"
}

# Test connectivity
test_connectivity() {
    local test_host=${1:-"8.8.8.8"}
    local timeout=${2:-5}

    log_debug "Testing connectivity to $test_host with timeout ${timeout}s"

    if ping -c 1 -W "$timeout" "$test_host" >/dev/null 2>&1; then
        log_debug "Connectivity test passed: $test_host"
        return 0
    else
        log_debug "Connectivity test failed: $test_host"
        return 1
    fi
}

# Get connection statistics
get_connection_stats() {
    local stats=""

    # Get current state
    local state=$(get_connection_state)
    stats+="State: $state\n"

    # Get region if connected
    if [[ "$state" == "$STATE_CONNECTED" ]]; then
        local region=$(get_current_region)
        stats+="Region: $region\n"

        local vpn_ip=$(get_vpn_ip)
        if [[ -n "$vpn_ip" ]]; then
            stats+="VPN IP: $vpn_ip\n"
        fi
    else
        local pub_ip=$(get_public_ip)
        if [[ -n "$pub_ip" ]]; then
            stats+="Public IP: $pub_ip\n"
        fi
    fi

    # Test connectivity
    if test_connectivity "8.8.8.8" 2; then
        stats+="Connectivity: OK\n"
    else
        stats+="Connectivity: FAILED\n"
    fi

    echo -e "$stats"
}

# Wait for connection state
wait_for_state() {
    local target_state=$1
    local timeout=${2:-60}
    local interval=${3:-1}

    log_debug "Waiting for connection state: $target_state (timeout: ${timeout}s)"

    local start_time=$(date +%s)

    while [[ $(($(date +%s) - start_time)) -lt $timeout ]]; do
        local current_state=$(get_connection_state)

        if [[ "$current_state" == "$target_state" ]]; then
            log_debug "Reached target state: $target_state"
            return 0
        fi

        sleep "$interval"
    done

    log_error "Timeout waiting for state: $target_state"
    return 1
}

# Test connection module
test_connection_module() {
    log_info "Testing ExpressVPN connection module..."

    # Test 1: Command exists
    if command_exists "$EXPRESSVPN_CMD"; then
        log_info "✓ ExpressVPN command found: $EXPRESSVPN_CMD"
    else
        log_error "✗ ExpressVPN command not found: $EXPRESSVPN_CMD"
        return 1
    fi

    # Test 2: Get connection state
    local state=$(get_connection_state)
    if [[ -n "$state" ]]; then
        log_info "✓ Connection state retrieved: $state"
    else
        log_error "✗ Failed to get connection state"
        return 1
    fi

    # Test 3: Get available regions
    local regions=$(get_live_regions)
    if [[ -n "$regions" ]]; then
        local region_count=$(echo "$regions" | wc -l)
        log_info "✓ Available regions retrieved: $region_count regions"
        log_debug "First 5 regions: $(echo "$regions" | head -5 | tr '\n' ', ')"
    else
        log_warn "⚠ Could not retrieve regions list"
    fi

    # Test 4: Get status summary
    local summary=$(get_status_summary)
    if [[ -n "$summary" ]]; then
        log_info "✓ Status summary retrieved"
        log_debug "Status summary:\n$summary"
    else
        log_warn "⚠ Could not retrieve status summary"
    fi

    # Test 5: Test connectivity
    if test_connectivity "8.8.8.8" 3; then
        log_info "✓ Connectivity test passed"
    else
        log_warn "⚠ Connectivity test failed"
    fi

    log_info "ExpressVPN connection module tests completed"
    return 0
}

# Log current ExpressVPN state information
log_vpn_state_info() {
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')

    # Get full status
    local status_output=$(timeout "$CHECK_TIMEOUT" "$EXPRESSVPN_CMD" status 2>&1)

    # Parse status details
    # Note: status output shows "Connected to region", not just "Connected"
    local connection_state=""
    if echo "$status_output" | grep -q "^Connected to"; then
        connection_state="$STATE_CONNECTED"
    else
        connection_state=$(echo "$status_output" | grep -E "$STATE_ALL_PATTERN" | head -1)
    fi
    
    local region=$(echo "$status_output" | grep "^Connected to" | sed 's/^Connected to //' | head -1)
    [[ -z "$region" ]] && region=$(echo "$status_output" | grep "Location:" | sed 's/.*Location: //' | head -1)
    local protocol=$(echo "$status_output" | grep "Protocol in use:" | sed 's/.*Protocol in use: //' | head -1)
    local network_lock=$(echo "$status_output" | grep "Network Lock:" | sed 's/.*Network Lock: //' | head -1)
    local split_tunnel=$(echo "$status_output" | grep "Split Tunnel:" | sed 's/.*Split Tunnel: //' | head -1)

    # Get IP info if connected
    local vpn_ip=""
    local public_ip=""
    if [[ "$connection_state" == "$STATE_CONNECTED" ]]; then
        vpn_ip=$(get_vpn_ip 2>/dev/null || echo "")
        public_ip=$(get_public_ip 2>/dev/null || echo "")
    fi

    # Build structured log entry
    local state_json="{"
    state_json+='"state":"'"${connection_state:-$STATE_UNKNOWN}"'",'
    state_json+='"region":"'"${region:-N/A}"'",'
    state_json+='"protocol":"'"${protocol:-N/A}"'",'
    state_json+='"network_lock":"'"${network_lock:-N/A}"'",'
    state_json+='"split_tunnel":"'"${split_tunnel:-N/A}"'",'
    state_json+='"vpn_ip":"'"${vpn_ip:-N/A}"'",'
    state_json+='"public_ip":"'"${public_ip:-N/A}"'"'
    state_json+="}"

    # Log as event
    log_event "VPN-STATE" "$state_json"
}