#!/bin/bash
#
# Logging system for VPN Monitor
#

# Source utility functions
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "$SCRIPT_DIR/utils.sh" ]]; then
    source "$SCRIPT_DIR/utils.sh"
else
    echo "ERROR: utils.sh not found in $SCRIPT_DIR" >&2
    exit 1
fi

# Base directory for VPN Monitor
# If set by the main script, use it; otherwise auto-detect from library location
if [[ -z "$VPN_MONITOR_HOME" ]]; then
    VPN_MONITOR_HOME="$(cd "$SCRIPT_DIR/.." && pwd)"
fi

# Global logging variables
declare LOG_FILE="${LOG_FILE:-}"
declare LOG_LEVEL_INT="${LOG_LEVEL_INT:-$LOG_INFO}"
declare LOG_COMPRESSION="${LOG_COMPRESSION:-true}"
declare LOG_RETENTION_DAYS="${LOG_RETENTION_DAYS:-30}"

# Log level strings (only define if not already defined)
if ! declare -p LOG_LEVEL_STRINGS &>/dev/null; then
    declare -A LOG_LEVEL_STRINGS=(
        ["0"]="DEBUG"
        ["1"]="INFO"
        ["2"]="WARN"
        ["3"]="ERROR"
    )
fi

# Convert log level string to integer
log_level_to_int() {
    local level=$1

    case "$level" in
        "DEBUG") echo 0 ;;
        "INFO") echo 1 ;;
        "WARN") echo 2 ;;
        "ERROR") echo 3 ;;
        *) echo 1 ;; # Default to INFO
    esac
}

# Initialize logging system
init_logging() {
    local log_dir=${1:-"$VPN_MONITOR_HOME/logs"}
    local log_level=${2:-"INFO"}
    local script_name=${3:-"vpn-monitor"}

    # Create log directory if it doesn't exist
    if ! validate_directory "$log_dir"; then
        print_error "Failed to create log directory: $log_dir"
        return 1
    fi

    # Set log level
    LOG_LEVEL_INT=$(log_level_to_int "$log_level")

    # Create log file name with date
    local date_stamp=$(get_date)
    LOG_FILE="${log_dir}/${script_name}-${date_stamp}.log"

    # Create current log symlink
    local current_log="${log_dir}/${script_name}.log"
    ln -sf "$LOG_FILE" "$current_log" 2>/dev/null || true

    # Write log header
    log_info "=== Logging initialized ==="
    log_info "Log file: $LOG_FILE"
    log_info "Log level: $log_level"
    log_info "Date: $(get_timestamp)"
    log_info "Script: $script_name"
    log_info "PID: $$"
    log_info "User: $(whoami)"
    log_info "Host: $(hostname)"
    log_info ""

    print_success "Logging initialized: $LOG_FILE"
    return 0
}

# Write log message
write_log() {
    local level=$1
    local message=$2
    local level_int=$(log_level_to_int "$level")

    # Check if we should log this message
    if [[ $level_int -lt $LOG_LEVEL_INT ]]; then
        return 0
    fi

    # Format log message
    local timestamp=$(get_timestamp)
    local log_entry="[$timestamp] [$level] $message"

    # Write to log file
    if [[ -n "$LOG_FILE" ]]; then
        echo "$log_entry" >> "$LOG_FILE"
    fi

    # Also print to console based on level
    case "$level" in
        "ERROR")
            print_error "$message"
            ;;
        "WARN")
            print_warning "$message"
            ;;
        "INFO")
            print_info "$message"
            ;;
        "DEBUG")
            # Only print debug if DEBUG mode is enabled
            if [[ "${DEBUG_MODE:-false}" == "true" ]] || [[ "${LOG_LEVEL:-INFO}" == "DEBUG" ]]; then
                echo "[DEBUG] $message"
            fi
            ;;
    esac
}

# Log debug message
log_debug() {
    write_log "DEBUG" "$*"
}

# Log info message
log_info() {
    write_log "INFO" "$*"
}

# Log warning message
log_warn() {
    write_log "WARN" "$*"
}

# Log error message
log_error() {
    write_log "ERROR" "$*"
}

# Log command execution
log_command() {
    local command=$1
    local output=$2
    local exit_code=$3

    log_debug "Command: $command"
    if [[ -n "$output" ]]; then
        log_debug "Output: $output"
    fi
    if [[ -n "$exit_code" ]]; then
        log_debug "Exit code: $exit_code"
    fi
}

# Log connection state change
log_connection_state() {
    local old_state=$1
    local new_state=$2
    local region=${3:-""}

    local message="Connection state changed: $old_state -> $new_state"
    if [[ -n "$region" ]]; then
        message="$message (Region: $region)"
    fi

    log_info "$message"
}

# Log connection attempt
log_connection_attempt() {
    local region=$1
    local attempt_number=$2
    local max_attempts=$3

    log_info "Connection attempt $attempt_number/$max_attempts to region: $region"
}

# Log connection success
log_connection_success() {
    local region=$1
    local duration=$2

    log_info "Connected successfully to region: $region (took ${duration}s)"
}

# Log connection failure
log_connection_failure() {
    local region=$1
    local error=$2
    local attempt=$3
    local max_attempts=$4

    log_error "Connection failed to region: $region (attempt $attempt/$max_attempts)"
    log_error "Error: $error"
}

# Log region blacklisted
log_region_blacklisted() {
    local region=$1
    local failures=$2
    local duration=$3

    log_warn "Region blacklisted: $region (failures: $failures, duration: ${duration}s)"
}

# Log region whitelisted
log_region_whitelisted() {
    local region=$1

    log_info "Region whitelisted: $region"
}

# Log monitor start/stop
log_monitor_start() {
    local mode=$1

    log_info "VPN monitor started (mode: $mode)"
}

log_monitor_stop() {
    local reason=$1

    log_info "VPN monitor stopped: $reason"
}

# Log statistics
log_statistics() {
    local connections=$1
    local failures=$2
    local total_time=$3
    local avg_connect_time=$4

    log_info "Statistics - Connections: $connections, Failures: $failures"
    log_info "Statistics - Total time: ${total_time}s, Avg connect time: ${avg_connect_time}s"
}

# Log an event with standardized format
log_event() {
    local event_type=$1
    local description=$2
    log_info "[EVENT-$event_type] $description"
}

# Rotate log file
rotate_log() {
    local log_dir=$(dirname "$LOG_FILE")
    local script_name=$(basename "$LOG_FILE" | cut -d'-' -f1)

    if [[ ! -d "$log_dir" ]]; then
        log_error "Log directory not found: $log_dir"
        return 1
    fi

    # Create archive directory
    local archive_dir="${log_dir}/archive"
    mkdir -p "$archive_dir"

    # Find all log files for this script
    local log_files=("$log_dir/${script_name}"-*.log)
    local current_date=$(get_date)

    for file in "${log_files[@]}"; do
        if [[ ! -f "$file" ]]; then
            continue
        fi

        local file_date=$(basename "$file" | grep -o '[0-9]\{4\}-[0-9]\{2\}-[0-9]\{2\}')

        # Skip current day's log
        if [[ "$file_date" == "$current_date" ]]; then
            continue
        fi

        # Move to archive if not already there
        if [[ "$file" != "$archive_dir"/* ]]; then
            local archive_file="${archive_dir}/$(basename "$file")"

            # Compress if enabled
            if [[ "$LOG_COMPRESSION" == "true" ]] && command_exists gzip; then
                gzip -c "$file" > "${archive_file}.gz"
                rm -f "$file"
                log_debug "Compressed and archived: $file -> ${archive_file}.gz"
            else
                mv "$file" "$archive_file"
                log_debug "Archived: $file -> $archive_file"
            fi
        fi
    done

    # Clean up old archives
    if [[ $LOG_RETENTION_DAYS -gt 0 ]]; then
        find "$archive_dir" -name "*.log" -o -name "*.log.gz" -mtime +$LOG_RETENTION_DAYS -delete 2>/dev/null || true
        log_debug "Cleaned up archives older than $LOG_RETENTION_DAYS days"
    fi

    log_info "Log rotation completed"
    return 0
}

# Setup log rotation
setup_log_rotation() {
    local log_dir=$1
    local script_name=$2

    # Create logrotate config
    local logrotate_conf="/etc/logrotate.d/${script_name}"

    if [[ ! -d "/etc/logrotate.d" ]]; then
        log_warn "logrotate directory not found, skipping logrotate setup"
        return 1
    fi

    if [[ ! -w "/etc/logrotate.d" ]]; then
        log_warn "Cannot write to /etc/logrotate.d, skipping logrotate setup"
        return 1
    fi

    cat > "$logrotate_conf" << EOF
${log_dir}/${script_name}.log {
    daily
    rotate ${LOG_RETENTION_DAYS}
    compress
    delaycompress
    missingok
    notifempty
    create 644 gong gong
    postrotate
        # Recreate symlink to current log
        ln -sf ${log_dir}/${script_name}-\$(date +%Y-%m-%d).log ${log_dir}/${script_name}.log
    endscript
}
EOF

    log_info "Logrotate configuration created: $logrotate_conf"
    return 0
}

# Get log file size
get_log_size() {
    if [[ -f "$LOG_FILE" ]]; then
        du -h "$LOG_FILE" | cut -f1
    else
        echo "0"
    fi
}

# Get log line count
get_log_line_count() {
    if [[ -f "$LOG_FILE" ]]; then
        wc -l < "$LOG_FILE"
    else
        echo "0"
    fi
}

# Tail log file
tail_log() {
    local lines=${1:-50}

    if [[ -f "$LOG_FILE" ]]; then
        tail -n "$lines" "$LOG_FILE"
    else
        log_error "Log file not found: $LOG_FILE"
    fi
}

# Search log file
search_log() {
    local pattern=$1

    if [[ -f "$LOG_FILE" ]]; then
        grep -i "$pattern" "$LOG_FILE"
    else
        log_error "Log file not found: $LOG_FILE"
    fi
}

# Export log entries to file
export_log() {
    local output_file=$1
    local start_date=$2
    local end_date=$3

    if [[ ! -f "$LOG_FILE" ]]; then
        log_error "Log file not found: $LOG_FILE"
        return 1
    fi

    if [[ -n "$start_date" && -n "$end_date" ]]; then
        # Filter by date range
        awk -v start="$start_date" -v end="$end_date" '
            /^\[/ {
                timestamp = substr($0, 2, 19)
                if (timestamp >= start && timestamp <= end) {
                    print $0
                }
            }
        ' "$LOG_FILE" > "$output_file"
    else
        # Export entire log
        cp "$LOG_FILE" "$output_file"
    fi

    log_info "Log exported to: $output_file"
}

# Test logging system
test_logging() {
    log_info "Starting logging system test..."

    # Test all log levels
    log_debug "This is a debug message"
    log_info "This is an info message"
    log_warn "This is a warning message"
    log_error "This is an error message"

    # Test special log functions
    log_connection_state "Disconnected" "Connecting" "us-new-york-1"
    log_connection_attempt "us-new-york-1" 1 3
    log_connection_success "us-new-york-1" 5
    log_connection_failure "uk-london-1" "Timeout" 2 3
    log_region_blacklisted "de-frankfurt-1" 3 3600

    # Test statistics
    log_statistics 10 2 300 30

    log_info "Logging system test completed"

    # Show log file info
    echo ""
    echo "Log file: $LOG_FILE"
    echo "Log size: $(get_log_size)"
    echo "Line count: $(get_log_line_count)"

    return 0
}

# Clean up logging
cleanup_logging() {
    log_info "Cleaning up logging system..."

    # Flush any buffered output
    sync

    log_info "Logging cleanup completed"
}