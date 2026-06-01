#!/bin/bash
#
# Configuration loader for VPN Monitor
#

# Source utility functions
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/utils.sh"

# Base directory for VPN Monitor
# If set by the main script, use it; otherwise auto-detect from library location
# This allows standalone testing while ensuring consistency when called from daemon
if [[ -z "$VPN_MONITOR_HOME" ]]; then
    VPN_MONITOR_HOME="$(cd "$SCRIPT_DIR/.." && pwd)"
fi

# Default configuration values
declare -A CONFIG_DEFAULTS=(
    # General Settings
    ["MONITOR_INTERVAL"]="30"
    ["LOG_LEVEL"]="INFO"
    ["LOG_DIR"]="$VPN_MONITOR_HOME/logs"
    ["STATE_DIR"]="$VPN_MONITOR_HOME/var/state"

    # Connection Settings
    ["MAX_FAILURES_PER_REGION"]="3"
    ["MAX_TOTAL_FAILURES"]="10"
    ["MAX_FAILURES_WAIT_TIME"]="360"
    ["MAX_FAILURES_ACTION"]="sleep"
    ["NETWORK_RESET_ENABLED"]="true"
    ["RETRY_DELAY_BASE"]="5"
    ["RETRY_DELAY_MAX"]="300"
    ["BLACKLIST_DURATION"]="3600"

    # Region Management
    ["REGIONS_FILE"]="$VPN_MONITOR_HOME/etc/regions.list"
    ["PREFERRED_FILE"]="$VPN_MONITOR_HOME/etc/preferred.list"
    ["USE_PREFERRED_ONLY"]="false"
    ["RANDOMIZE_REGIONS"]="true"

    # ExpressVPN Settings
    ["EXPRESSVPN_CMD"]="expressvpnctl"
    ["BACKGROUND_MODE"]="true"
    ["CHECK_TIMEOUT"]="10"
    ["CONNECT_TIMEOUT"]="30"

    # Monitoring Settings
    ["AUTO_RECONNECT"]="true"

    # Logging Settings
    ["LOG_RETENTION_DAYS"]="30"
    ["LOG_COMPRESSION"]="true"

    # Advanced Settings
    ["LOCK_TIMEOUT"]="30"
    ["DEBUG_MODE"]="false"
)

# Global configuration array
declare -A CONFIG

# Load configuration from file
load_config() {
    local config_file=${1:-"$VPN_MONITOR_HOME/etc/vpn-monitor.conf"}

    print_info "Loading configuration from: $config_file"

    # Set all defaults first
    for key in "${!CONFIG_DEFAULTS[@]}"; do
        CONFIG["$key"]="${CONFIG_DEFAULTS[$key]}"
    done

    # Load from file if it exists
    if [[ -f "$config_file" ]]; then
        while IFS='=' read -r key value || [[ -n "$key" ]]; do
            # Skip comments and empty lines
            [[ $key =~ ^#.*$ ]] && continue
            [[ -z "$key" ]] && continue

            # Trim whitespace
            key=$(trim_string "$key")
            value=$(trim_string "$value")

            # Remove inline comments (everything after #)
            value="${value%%#*}"

            # Trim again after removing comment
            value=$(trim_string "$value")

            # Remove surrounding quotes if present
            value="${value%\"}"
            value="${value#\"}"
            value="${value%\'}"
            value="${value#\'}"

            # Resolve relative paths: if not starting with /, prepend VPN_MONITOR_HOME
            # Only apply to path-related keys, not commands or other values
            local path_keys=("LOG_DIR" "STATE_DIR" "REGIONS_FILE" "PREFERRED_FILE")
            local is_path_key=false
            for pk in "${path_keys[@]}"; do
                if [[ "$key" == "$pk" ]]; then
                    is_path_key=true
                    break
                fi
            done

            if [[ "$is_path_key" == true && ! "$value" =~ ^/ && -n "$VPN_MONITOR_HOME" ]]; then
                value="$VPN_MONITOR_HOME/$value"
            fi

            # Store in configuration array
            CONFIG["$key"]="$value"

            if [[ "${CONFIG["DEBUG_MODE"]}" == "true" ]]; then
                print_info "  Config: $key = $value"
            fi
        done < "$config_file"
    else
        print_warning "Configuration file not found: $config_file, using defaults"
    fi

    # Export all config variables
    for key in "${!CONFIG[@]}"; do
        export "$key"="${CONFIG[$key]}"
    done

    # Validate critical directories
    validate_directories

    print_success "Configuration loaded successfully"
}

# Validate required directories
validate_directories() {
    local dirs=("${LOG_DIR}" "${STATE_DIR}")

    for dir in "${dirs[@]}"; do
        if ! validate_directory "$dir"; then
            print_error "Failed to validate directory: $dir"
            return 1
        fi
    done

    return 0
}

# Get configuration value
get_config() {
    local key=$1
    local default_value=${2:-}

    if [[ -n "${CONFIG[$key]+x}" ]]; then
        echo "${CONFIG[$key]}"
    elif [[ -n "$default_value" ]]; then
        echo "$default_value"
    else
        print_error "Configuration key not found: $key"
        return 1
    fi
}

# Set configuration value (runtime)
set_config() {
    local key=$1
    local value=$2

    CONFIG["$key"]="$value"
    export "$key"="$value"

    if [[ -n "${CONFIG["DEBUG_MODE"]+x}" && "${CONFIG["DEBUG_MODE"]}" == "true" ]]; then
        print_info "Config updated: $key = $value"
    fi
}

# Validate configuration values
validate_config() {
    local errors=0

    print_info "Validating configuration..."

    # Validate numeric values
    local numeric_keys=("MONITOR_INTERVAL" "MAX_FAILURES_PER_REGION" "MAX_TOTAL_FAILURES"
                       "MAX_FAILURES_WAIT_TIME" "RETRY_DELAY_BASE" "RETRY_DELAY_MAX"
                       "BLACKLIST_DURATION" "CHECK_TIMEOUT" "CONNECT_TIMEOUT"
                       "LOG_RETENTION_DAYS" "LOCK_TIMEOUT")

    for key in "${numeric_keys[@]}"; do
        if [[ -n "${CONFIG[$key]+x}" ]]; then
            if ! [[ "${CONFIG[$key]}" =~ ^[0-9]+$ ]]; then
                print_error "Invalid numeric value for $key: ${CONFIG[$key]}"
                ((errors++))
            fi
        fi
    done

    # Validate boolean values
    local boolean_keys=("USE_PREFERRED_ONLY" "RANDOMIZE_REGIONS"
                       "BACKGROUND_MODE" "LOG_COMPRESSION"
                       "DEBUG_MODE" "AUTO_RECONNECT" "NETWORK_RESET_ENABLED")

    for key in "${boolean_keys[@]}"; do
        if [[ -n "${CONFIG[$key]+x}" ]]; then
            local value="${CONFIG[$key]}"
            if [[ "$value" != "true" && "$value" != "false" ]]; then
                print_error "Invalid boolean value for $key: $value (must be true or false)"
                ((errors++))
            fi
        fi
    done

    # Validate log level
    if [[ -n "${CONFIG[LOG_LEVEL]+x}" ]]; then
        local valid_levels=("DEBUG" "INFO" "WARN" "ERROR")
        local level="${CONFIG[LOG_LEVEL]}"
        if [[ ! " ${valid_levels[*]} " =~ " ${level} " ]]; then
            print_error "Invalid LOG_LEVEL: $level (must be one of: ${valid_levels[*]})"
            ((errors++))
        fi
    fi

    # Validate max failures action
    if [[ -n "${CONFIG[MAX_FAILURES_ACTION]+x}" ]]; then
        local valid_actions=("sleep" "reset" "both")
        local action="${CONFIG[MAX_FAILURES_ACTION]}"
        if [[ ! " ${valid_actions[*]} " =~ " ${action} " ]]; then
            print_error "Invalid MAX_FAILURES_ACTION: $action (must be one of: ${valid_actions[*]})"
            ((errors++))
        fi
    fi

    # Validate required commands
    if ! validate_commands "${EXPRESSVPN_CMD}" "grep" "awk" "sed" "date"; then
        ((errors++))
    fi

    if [[ $errors -eq 0 ]]; then
        print_success "Configuration validation passed"
        return 0
    else
        print_error "Configuration validation failed with $errors error(s)"
        return 1
    fi
}

# Print configuration summary
print_config_summary() {
    print_info "=== Configuration Summary ==="

    local categories=(
        "General Settings:MONITOR_INTERVAL,LOG_LEVEL,LOG_DIR,STATE_DIR"
        "Connection Settings:MAX_FAILURES_PER_REGION,MAX_TOTAL_FAILURES,MAX_FAILURES_WAIT_TIME,RETRY_DELAY_BASE,RETRY_DELAY_MAX,BLACKLIST_DURATION,MAX_FAILURES_ACTION,NETWORK_RESET_ENABLED"
        "Region Management:REGIONS_FILE,PREFERRED_FILE,USE_PREFERRED_ONLY,RANDOMIZE_REGIONS"
        "ExpressVPN Settings:EXPRESSVPN_CMD,BACKGROUND_MODE,CHECK_TIMEOUT,CONNECT_TIMEOUT"
        "Monitoring Settings:AUTO_RECONNECT"
        "Logging Settings:LOG_RETENTION_DAYS,LOG_COMPRESSION"
        "Advanced Settings:LOCK_TIMEOUT,DEBUG_MODE"
    )

    for category in "${categories[@]}"; do
        IFS=':' read -r category_name keys <<< "$category"
        IFS=',' read -r -a key_array <<< "$keys"

        echo ""
        echo "$category_name"
        echo "$(printf '=%.0s' {1..${#category_name}})"

        for key in "${key_array[@]}"; do
            if [[ -n "${CONFIG[$key]+x}" ]]; then
                printf "  %-30s: %s\n" "$key" "${CONFIG[$key]}"
            fi
        done
    done

    echo ""
}

# Save configuration to file
save_config() {
    local config_file=${1:-"$VPN_MONITOR_HOME/etc/vpn-monitor.conf"}

    print_info "Saving configuration to: $config_file"

    # Create backup of existing file
    if [[ -f "$config_file" ]]; then
        local backup_file="${config_file}.backup.$(date +%Y%m%d_%H%M%S)"
        cp "$config_file" "$backup_file"
        print_info "Backup created: $backup_file"
    fi

    # Write configuration to file
    {
        echo "# VPN Monitor Configuration File"
        echo "# Generated on: $(get_timestamp)"
        echo "# =============================="
        echo ""

        # Group settings by category
        declare -A categories
        categories["General Settings"]="MONITOR_INTERVAL LOG_LEVEL LOG_DIR STATE_DIR"
        categories["Connection Settings"]="MAX_FAILURES_PER_REGION MAX_TOTAL_FAILURES MAX_FAILURES_WAIT_TIME MAX_FAILURES_ACTION NETWORK_RESET_ENABLED RETRY_DELAY_BASE RETRY_DELAY_MAX BLACKLIST_DURATION"
        categories["Region Management"]="REGIONS_FILE PREFERRED_FILE USE_PREFERRED_ONLY RANDOMIZE_REGIONS"
        categories["ExpressVPN Settings"]="EXPRESSVPN_CMD BACKGROUND_MODE CHECK_TIMEOUT CONNECT_TIMEOUT"
        categories["Monitoring Settings"]="AUTO_RECONNECT"
        categories["Logging Settings"]="LOG_RETENTION_DAYS LOG_COMPRESSION"
        categories["Advanced Settings"]="LOCK_TIMEOUT DEBUG_MODE"

        for category in "${!categories[@]}"; do
            echo "# $category"
            echo "# $(printf -- '-%.0s' $(seq 1 ${#category}))"

            for key in ${categories[$category]}; do
                if [[ -n "${CONFIG[$key]+x}" ]]; then
                    # Quote string values
                    local value="${CONFIG[$key]}"
                    if [[ "$value" =~ ^[0-9]+$ ]]; then
                        echo "$key=$value"
                    else
                        echo "$key=\"$value\""
                    fi
                fi
            done

            echo ""
        done
    } > "$config_file"

    print_success "Configuration saved successfully"
}

# Reload configuration
reload_config() {
    local config_file=${1:-"$VPN_MONITOR_HOME/etc/vpn-monitor.conf"}

    print_info "Reloading configuration..."

    # Clear existing configuration
    unset CONFIG
    declare -gA CONFIG

    # Reload configuration
    load_config "$config_file"
    validate_config
}

# Initialize configuration
init_config() {
    local config_file=${1:-"$VPN_MONITOR_HOME/etc/vpn-monitor.conf"}

    load_config "$config_file"

    if ! validate_config; then
        print_error "Configuration initialization failed"
        return 1
    fi

    if [[ "${CONFIG["DEBUG_MODE"]}" == "true" ]]; then
        print_config_summary
    fi

    return 0
}

# Test function
test_config() {
    print_info "Testing configuration system..."

    # Test loading
    if init_config; then
        print_success "Configuration loaded successfully"

        # Test get_config
        local interval=$(get_config "MONITOR_INTERVAL")
        if [[ -n "$interval" ]]; then
            print_success "get_config test passed: MONITOR_INTERVAL = $interval"
        else
            print_error "get_config test failed"
        fi

        # Test set_config
        set_config "TEST_KEY" "test_value"
        local test_value=$(get_config "TEST_KEY")
        if [[ "$test_value" == "test_value" ]]; then
            print_success "set_config test passed"
        else
            print_error "set_config test failed"
        fi

        # Test save_config
        if save_config "/tmp/test_vpn_monitor.conf"; then
            print_success "save_config test passed"
            rm -f "/tmp/test_vpn_monitor.conf"
        else
            print_error "save_config test failed"
        fi

    else
        print_error "Configuration test failed"
        return 1
    fi

    print_success "All configuration tests passed"
    return 0
}