#!/bin/bash
#
# Utility functions for VPN Monitor
#
# Requirements: Bash 4.0+ (for associative arrays)
#
# NOTE: This library does NOT enable strict mode (errexit, nounset, pipefail)
# at the global level to avoid affecting the sourcing script.
# Callers should enable strict mode if desired:
#   set -o errexit -o nounset -o pipefail
#
# For functions that require strict mode internally, it can be enabled
# locally within those functions.

# Color codes for output (only define if not already defined)
if [[ -z "${COLOR_RED:-}" ]]; then
    readonly COLOR_RED='\033[0;31m'
    readonly COLOR_GREEN='\033[0;32m'
    readonly COLOR_YELLOW='\033[1;33m'
    readonly COLOR_BLUE='\033[0;34m'
    readonly COLOR_RESET='\033[0m'
fi

# Log levels (only define if not already defined)
if [[ -z "${LOG_DEBUG:-}" ]]; then
    readonly LOG_DEBUG=0
    readonly LOG_INFO=1
    readonly LOG_WARN=2
    readonly LOG_ERROR=3
fi


# Script name (not readonly since it changes per script)
SCRIPT_NAME=$(basename "$0")

# Get current timestamp
get_timestamp() {
    date '+%Y-%m-%d %H:%M:%S'
}

# Get current date for log rotation
get_date() {
    date '+%Y-%m-%d'
}

# Generate a random number between min and max (inclusive)
random_number() {
    local min=$1
    local max=$2
    echo $(( RANDOM % (max - min + 1) + min ))
}

# Select random item from array or file
random_select() {
    local source=$1
    local items=()

    if [[ -f "$source" ]]; then
        # Read from file
        mapfile -t items < "$source"
    else
        # Assume it's an array passed as string
        IFS=' ' read -r -a items <<< "$source"
    fi

    if [[ ${#items[@]} -eq 0 ]]; then
        echo ""
        return 1
    fi

    local index=$(( RANDOM % ${#items[@]} ))
    echo "${items[$index]}"
}

# Acquire a file lock with timeout
acquire_lock() {
    local lock_file=$1
    local timeout=${2:-${LOCK_TIMEOUT:-30}}
    local fd=200

    exec {fd}>"$lock_file"

    if ! flock -w "$timeout" "$fd"; then
        echo "ERROR: Could not acquire lock on $lock_file within ${timeout}s" >&2
        return 1
    fi

    echo "$fd"
}

# Release a file lock
release_lock() {
    local fd=$1
    flock -u "$fd"
    exec {fd}>&-
}

# Create PID file
create_pid_file() {
    local pid_file=$1
    local pid=$$

    if ! echo "$pid" > "$pid_file" 2>/dev/null; then
        echo "ERROR: Failed to create PID file: $pid_file" >&2
        return 1
    fi
    return 0
}

# Remove PID file
remove_pid_file() {
    local pid_file=$1

    if [[ -f "$pid_file" ]]; then
        rm -f "$pid_file"
        echo "Removed PID file: $pid_file"
    fi
}

# Check if process is running by PID file
is_process_running() {
    local pid_file=$1

    if [[ ! -f "$pid_file" ]]; then
        return 1
    fi

    local pid
    pid=$(cat "$pid_file" 2>/dev/null)

    if [[ -z "$pid" ]]; then
        return 1
    fi

    if kill -0 "$pid" 2>/dev/null; then
        return 0
    else
        # Clean up stale PID file
        rm -f "$pid_file"
        return 1
    fi
}

# Setup signal handlers
setup_signal_handlers() {
    local cleanup_func=$1

    trap "$cleanup_func EXIT" EXIT
    trap "$cleanup_func INT" INT
    trap "$cleanup_func TERM" TERM
    trap "$cleanup_func HUP" HUP

    echo "Signal handlers set up for EXIT, INT, TERM, HUP"
}

# Validate required commands are available
validate_commands() {
    local missing_commands=()

    for cmd in "$@"; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            missing_commands+=("$cmd")
        fi
    done

    if [[ ${#missing_commands[@]} -gt 0 ]]; then
        echo "ERROR: Missing required commands: ${missing_commands[*]}" >&2
        return 1
    fi

    return 0
}

# Validate directory exists and is writable
validate_directory() {
    local dir=$1

    if [[ ! -d "$dir" ]]; then
        mkdir -p "$dir" || {
            echo "ERROR: Cannot create directory: $dir" >&2
            return 1
        }
    fi

    if [[ ! -w "$dir" ]]; then
        echo "ERROR: Directory not writable: $dir" >&2
        return 1
    fi

    return 0
}

# Validate file exists and is readable
validate_file() {
    local file=$1

    if [[ ! -f "$file" ]]; then
        echo "ERROR: File not found: $file" >&2
        return 1
    fi

    if [[ ! -r "$file" ]]; then
        echo "ERROR: File not readable: $file" >&2
        return 1
    fi

    return 0
}

# Check if running as root
is_root() {
    [[ $EUID -eq 0 ]]
}

# Get script directory
get_script_dir() {
    dirname "$(realpath "$0")"
}

# Print colored message
print_color() {
    local color=$1
    local message=$2

    echo -e "${color}${message}${COLOR_RESET}"
}

# Print error message
print_error() {
    print_color "$COLOR_RED" "[ERROR] $*"
}

# Print warning message
print_warning() {
    print_color "$COLOR_YELLOW" "[WARN] $*"
}

# Print info message
print_info() {
    print_color "$COLOR_BLUE" "[INFO] $*"
}

# Print success message
print_success() {
    print_color "$COLOR_GREEN" "[SUCCESS] $*"
}

# Calculate exponential backoff delay
calculate_backoff() {
    local attempt=$1
    local base_delay=$2
    local max_delay=$3

    local delay=$(( base_delay * (2 ** (attempt - 1)) ))

    # Add random jitter (±20%)
    local jitter=$(( delay / 5 ))
    delay=$(( delay + (RANDOM % (2 * jitter + 1)) - jitter ))

    # Cap at max delay
    if [[ $delay -gt $max_delay ]]; then
        delay=$max_delay
    fi

    echo "$delay"
}

# Parse command line arguments
parse_args() {
    local args=("$@")
    local options=()
    local positional=()

    while [[ $# -gt 0 ]]; do
        case $1 in
            --*)
                options+=("$1")
                if [[ $# -gt 1 && $2 != --* ]]; then
                    options+=("$2")
                    shift
                fi
                ;;
            -*)
                options+=("$1")
                ;;
            *)
                positional+=("$1")
                ;;
        esac
        shift
    done

    # Return arrays (caller must use eval)
    echo "options=${options[*]@Q}"
    echo "positional=${positional[*]@Q}"
}

# Check if string is empty or whitespace only
is_empty_string() {
    local str=$1
    [[ -z "${str// }" ]]
}

# Trim whitespace from string
trim_string() {
    local str=$1
    echo "$str" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'
}

# Join array elements with delimiter
join_by() {
    local delimiter=$1
    shift
    local first=$1
    shift
    printf "%s" "$first" "${@/#/$delimiter}"
}

# Split string into array
split_string() {
    local str=$1
    local delimiter=$2
    IFS="$delimiter" read -r -a array <<< "$str"
    echo "${array[@]}"
}

# Test if a command exists (silent version)
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Get system memory info (in MB)
get_memory_info() {
    if command_exists free; then
        free -m | awk 'NR==2{printf "Total: %dMB, Used: %dMB, Free: %dMB", $2, $3, $4}'
    else
        echo "Memory info not available"
    fi
}

# Get disk usage for a path
get_disk_usage() {
    local path=$1
    if command_exists df; then
        df -h "$path" | awk 'NR==2{printf "Size: %s, Used: %s, Avail: %s, Use%%: %s", $2, $3, $4, $5}'
    else
        echo "Disk info not available"
    fi
}

# Load environment from file
load_env_file() {
    local env_file=$1

    if [[ -f "$env_file" ]]; then
        # Safe source: only simple VAR=value lines
        while IFS='=' read -r key value || [[ -n "$key" ]]; do
            # Skip comments and empty lines
            [[ $key =~ ^#.*$ ]] && continue
            [[ -z "$key" ]] && continue

            # Remove quotes if present
            value="${value%\"}"
            value="${value#\"}"
            value="${value%\'}"
            value="${value#\'}"

            export "$key"="$value"
        done < "$env_file"
    fi
}

# Create temporary directory
create_temp_dir() {
    local prefix=${1:-vpn_monitor}
    mktemp -d "/tmp/${prefix}.XXXXXX"
}

# Create temporary file
create_temp_file() {
    local prefix=${1:-vpn_monitor}
    mktemp "/tmp/${prefix}.XXXXXX"
}

# Clean up temporary files
cleanup_temp_files() {
    local pattern=${1:-/tmp/vpn_monitor.*}
    find /tmp -name "$pattern" -type f -mtime +1 -delete 2>/dev/null || true
}

# Wait for a condition with timeout
wait_for_condition() {
    local condition_cmd=$1
    local timeout=$2
    local interval=${3:-1}
    local start_time

    start_time=$(date +%s)

    while true; do
        if eval "$condition_cmd"; then
            return 0
        fi

        local current_time=$(date +%s)
        local elapsed=$((current_time - start_time))

        if [[ $elapsed -ge $timeout ]]; then
            return 1
        fi

        sleep "$interval"
    done
}

# Test if port is open
is_port_open() {
    local host=$1
    local port=$2
    local timeout=${3:-5}

    if command_exists nc; then
        nc -z -w "$timeout" "$host" "$port" >/dev/null 2>&1
    elif command_exists telnet; then
        timeout "$timeout" telnet "$host" "$port" >/dev/null 2>&1
    else
        echo "WARNING: Neither nc nor telnet available for port check" >&2
        return 0  # Assume open if we can't check
    fi
}


# Validate IP address format
is_valid_ip() {
    local ip=$1
    local octet_regex='^(0|[1-9][0-9]{0,2})$'

    IFS='.' read -r -a octets <<< "$ip"

    if [[ ${#octets[@]} -ne 4 ]]; then
        return 1
    fi

    for octet in "${octets[@]}"; do
        if [[ ! $octet =~ $octet_regex ]] || [[ $octet -gt 255 ]]; then
            return 1
        fi
    done

    return 0
}

# Get current Linux distribution
get_linux_distro() {
    if [[ -f /etc/os-release ]]; then
        . /etc/os-release
        echo "$ID"
    elif command_exists lsb_release; then
        lsb_release -si | tr '[:upper:]' '[:lower:]'
    else
        echo "unknown"
    fi
}

# Check if systemd is available
has_systemd() {
    systemctl --version >/dev/null 2>&1
}

# Check if running inside container
is_container() {
    [[ -f /.dockerenv ]] || grep -q docker /proc/1/cgroup 2>/dev/null
}

# Get CPU count
get_cpu_count() {
    nproc 2>/dev/null || grep -c ^processor /proc/cpuinfo 2>/dev/null || echo 1
}

# Generate UUID
generate_uuid() {
    if command_exists uuidgen; then
        uuidgen
    else
        cat /proc/sys/kernel/random/uuid 2>/dev/null || \
        echo "$(date +%s%N)-$RANDOM-$RANDOM-$RANDOM-$RANDOM"
    fi
}

# Rotate file with timestamp
rotate_file() {
    local file=$1
    local max_backups=${2:-10}

    if [[ ! -f "$file" ]]; then
        return 0
    fi

    local timestamp=$(date '+%Y%m%d_%H%M%S')
    local backup_file="${file}.${timestamp}"

    cp "$file" "$backup_file" 2>/dev/null || return 1

    # Clean up old backups
    local backup_dir=$(dirname "$file")
    local base_name=$(basename "$file")

    find "$backup_dir" -name "${base_name}.*" -type f | \
        sort -r | tail -n +$((max_backups + 1)) | xargs rm -f 2>/dev/null || true

    echo "$backup_file"
}

# Check if daemon process is running
# Requires: $STATE_DIR and $LOCK_FILE to be set (done by init_config)
# Returns: 0 if running, 1 if not
is_daemon_running() {
    # Primary check: if lock file exists and is contested, daemon is running.
    # Using < (read-only) avoids truncation or creation of a spurious inode
    # if the original was deleted out from under the daemon.
    if [[ -f "$LOCK_FILE" ]]; then
        local temp_fd
        exec {temp_fd}<"$LOCK_FILE" 2>/dev/null || return 1
        if ! flock -n -s "$temp_fd"; then
            exec {temp_fd}>&-
            return 0
        fi
        flock -u "$temp_fd" 2>/dev/null
        exec {temp_fd}>&-
        # Lock was uncontested — but the file might be a spurious replacement
        # inode. Fall through to PID check before concluding daemon is stopped.
    fi

    # Fallback: verify daemon process via PID file
    local pid_file="${STATE_DIR}/vpn-monitor.pid"
    if [[ -f "$pid_file" ]]; then
        local pid
        pid=$(cat "$pid_file" 2>/dev/null)
        if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
            return 0
        fi
    fi

    return 1
}

# Check if event monitor is running (external check via process tree)
# Requires: $STATE_DIR to be set (done by init_config)
# Returns: 0 if running, 1 if not
is_monitor_running_external() {
    local pid_file="${STATE_DIR}/vpn-monitor.pid"
    
    # Check if daemon PID file exists
    if [[ ! -f "$pid_file" ]]; then
        return 1
    fi
    
    # Read daemon PID
    local daemon_pid
    daemon_pid=$(cat "$pid_file" 2>/dev/null)
    if [[ -z "$daemon_pid" ]]; then
        return 1
    fi
    
    # Check if daemon process exists
    if ! kill -0 "$daemon_pid" 2>/dev/null; then
        return 1
    fi
    
    # Count child processes with same command (bin/vpn-monitor or bin/vpn-monitord)
    local child_count
    child_count=$(ps -eo ppid=,cmd= | grep "^[[:space:]]*${daemon_pid}[[:space:]]" | grep -c "vpn-monitor" || true)
    
    # If child exists, monitor is running
    if [[ "$child_count" -gt 0 ]]; then
        return 0
    fi
    
    return 1
}
