#!/bin/bash
#
# Simplified suspension management for VPN Monitor
# Uses simple flag file - no duration tracking
#
# Source utility functions
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "$SCRIPT_DIR/utils.sh" ]]; then
    source "$SCRIPT_DIR/utils.sh"
else
    echo "ERROR: utils.sh not found in $SCRIPT_DIR" >&2
    exit 1
fi

# Source logging for event logging
if [[ -f "$SCRIPT_DIR/logging.sh" ]]; then
    source "$SCRIPT_DIR/logging.sh"
fi

# Suspension state file path
get_suspension_state_file() {
    mkdir -p "$STATE_DIR"
    echo "${STATE_DIR}/suspension_state"
}

# Create suspension flag file
create_suspension_flag() {
    local reason=${1:-"manual"}
    mkdir -p "$STATE_DIR"
    echo "$reason" > "$(get_suspension_state_file)"
    log_info "Monitoring suspended (reason: $reason)"
    log_event "SUSPEND" "Monitoring suspended (reason: $reason)"
}

# Remove suspension flag file
remove_suspension_flag() {
    if [[ -f "$(get_suspension_state_file)" ]]; then
        rm -f "$(get_suspension_state_file)"
        log_info "Suspension flag removed, monitoring can be resumed"
        log_event "RESUME" "Monitoring resumed"
    fi
}

# Check if suspended (flag file exists)
is_suspended() {
    [[ -f "$(get_suspension_state_file)" ]]
}

# Get suspension info for status display
get_suspension_info() {
    if [[ ! -f "$(get_suspension_state_file)" ]]; then
        echo ""
        return
    fi

    local reason
    reason=$(cat "$(get_suspension_state_file)" 2>/dev/null || echo "manual")
    echo "Suspended (reason: $reason)"
}


# Write suspension state (create indefinite suspension flag)
write_suspension_state() {
    local reason="${1:-manual}"
    create_suspension_flag "$reason"
}


# Clear suspension state (alias for remove_suspension_flag)
clear_suspension_state() {
    remove_suspension_flag
}
