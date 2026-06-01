#!/bin/bash
#
# Region management system for VPN Monitor
#

# Source utility functions
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/utils.sh"
source "$SCRIPT_DIR/logging.sh"

# Global variables
# Preserve caller-set arrays, declare only if not already set
[[ -v REGIONS_LIST ]] || declare -a REGIONS_LIST
[[ -v PREFERRED_REGIONS ]] || declare -a PREFERRED_REGIONS
[[ -v BLACKLISTED_REGIONS ]] || declare -A BLACKLISTED_REGIONS  # key=region, value=timestamp
[[ -v REGION_FAILURES ]] || declare -A REGION_FAILURES      # key=region, value=failure count
declare STATE_DIR="${STATE_DIR:-}"
declare REGIONS_FILE="${REGIONS_FILE:-}"
declare PREFERRED_FILE="${PREFERRED_FILE:-}"
declare USE_PREFERRED_ONLY="${USE_PREFERRED_ONLY:-false}"
declare RANDOMIZE_REGIONS="${RANDOMIZE_REGIONS:-true}"
declare BLACKLIST_DURATION="${BLACKLIST_DURATION:-3600}"
declare MAX_FAILURES_PER_REGION="${MAX_FAILURES_PER_REGION:-3}"

# Initialize region management
init_regions() {
    local regions_file=$1
    local preferred_file=$2
    local use_preferred_only=${3:-false}
    local randomize_regions=${4:-true}
    local blacklist_duration=${5:-3600}
    local max_failures=${6:-3}

    REGIONS_FILE="$regions_file"
    PREFERRED_FILE="$preferred_file"
    USE_PREFERRED_ONLY="$use_preferred_only"
    RANDOMIZE_REGIONS="$randomize_regions"
    BLACKLIST_DURATION="$blacklist_duration"
    MAX_FAILURES_PER_REGION="$max_failures"

    # Load regions
    if ! load_regions; then
        log_error "Failed to load regions"
        return 1
    fi

    # Load preferred regions if file exists
    if [[ -f "$PREFERRED_FILE" ]]; then
        load_preferred_regions
    fi

    log_info "Region management initialized"
    log_info "Regions file: $REGIONS_FILE"
    log_info "Preferred file: $PREFERRED_FILE"
    log_info "Use preferred only: $USE_PREFERRED_ONLY"
    log_info "Randomize regions: $RANDOMIZE_REGIONS"
    log_info "Blacklist duration: ${BLACKLIST_DURATION}s"
    log_info "Max failures per region: $MAX_FAILURES_PER_REGION"
    log_info "Total regions loaded: ${#REGIONS_LIST[@]}"
    log_info "Preferred regions loaded: ${#PREFERRED_REGIONS[@]}"

    return 0
}

# Load regions from file
load_regions() {
    if [[ ! -f "$REGIONS_FILE" ]]; then
        log_error "Regions file not found: $REGIONS_FILE"
        return 1
    fi

    # Clear existing regions
    REGIONS_LIST=()

    # Read regions from file
    while IFS= read -r line || [[ -n "$line" ]]; do
        # Skip comments and empty lines
        [[ "$line" =~ ^#.*$ ]] && continue
        [[ -z "$line" ]] && continue

        # Trim whitespace
        line=$(trim_string "$line")

        # Add to regions list
        REGIONS_LIST+=("$line")
    done < "$REGIONS_FILE"

    if [[ ${#REGIONS_LIST[@]} -eq 0 ]]; then
        log_warn "No regions loaded from file: $REGIONS_FILE"
        return 1
    fi

    log_info "Loaded ${#REGIONS_LIST[@]} regions from $REGIONS_FILE"
    return 0
}

# Load preferred regions from file
load_preferred_regions() {
    if [[ ! -f "$PREFERRED_FILE" ]]; then
        log_warn "Preferred regions file not found: $PREFERRED_FILE"
        return 1
    fi

    # Clear existing preferred regions
    PREFERRED_REGIONS=()

    # Read preferred regions from file
    while IFS= read -r line || [[ -n "$line" ]]; do
        # Skip comments and empty lines
        [[ "$line" =~ ^#.*$ ]] && continue
        [[ -z "$line" ]] && continue

        # Trim whitespace
        line=$(trim_string "$line")

        # Check if region exists in main list
        if [[ " ${REGIONS_LIST[@]} " =~ " ${line} " ]]; then
            PREFERRED_REGIONS+=("$line")
        else
            log_warn "Preferred region not in main list: $line"
        fi
    done < "$PREFERRED_FILE"

    log_info "Loaded ${#PREFERRED_REGIONS[@]} preferred regions"
    return 0
}

# Get all available regions (excluding blacklisted)
get_available_regions() {
    local available_regions=()

    for region in "${REGIONS_LIST[@]}"; do
        if ! is_region_blacklisted "$region"; then
            available_regions+=("$region")
        fi
    done

    echo "${available_regions[@]}"
}

# Get preferred regions (excluding blacklisted)
get_available_preferred_regions() {
    local available_preferred=()

    for region in "${PREFERRED_REGIONS[@]}"; do
        if ! is_region_blacklisted "$region"; then
            available_preferred+=("$region")
        fi
    done

    echo "${available_preferred[@]}"
}

# Select a region to connect to
select_region() {
    local available_regions=()
    local selected_region=""

    # Get available regions based on preference setting
    if [[ "$USE_PREFERRED_ONLY" == "true" && ${#PREFERRED_REGIONS[@]} -gt 0 ]]; then
        available_regions=($(get_available_preferred_regions))
        log_debug "Selecting from preferred regions only"
    else
        available_regions=($(get_available_regions))
    fi

    # Check if we have any available regions
    if [[ ${#available_regions[@]} -eq 0 ]]; then
        log_error "No available regions (all may be blacklisted)"
        echo ""
        return 1
    fi

    # Select region
    if [[ "$RANDOMIZE_REGIONS" == "true" ]]; then
        # Random selection
        local index=$(( RANDOM % ${#available_regions[@]} ))
        selected_region="${available_regions[$index]}"
        log_debug "Randomly selected region: $selected_region (index: $index)"
    else
        # Sequential selection (round-robin)
        selected_region="${available_regions[0]}"
        log_debug "Sequentially selected region: $selected_region"
    fi

    echo "$selected_region"
    return 0
}

# Blacklist a region
blacklist_region() {
    local region=$1
    local reason=${2:-"Too many failures"}

    local current_time=$(date +%s)
    BLACKLISTED_REGIONS["$region"]="$current_time"

    # Get failure count
    local failures=${REGION_FAILURES["$region"]:-0}

    log_region_blacklisted "$region" "$failures" "$BLACKLIST_DURATION"
    log_warn "Region blacklisted: $region (reason: $reason, failures: $failures)"

    return 0
}

# Whitelist a region (remove from blacklist)
whitelist_region() {
    local region=$1

    if [[ -n "${BLACKLISTED_REGIONS[$region]+x}" ]]; then
        unset BLACKLISTED_REGIONS["$region"]
        log_region_whitelisted "$region"
        log_info "Region whitelisted: $region"
        return 0
    fi

    log_debug "Region not in blacklist: $region"
    return 1
}

# Check if region is blacklisted
is_region_blacklisted() {
    local region=$1

    if [[ -n "${BLACKLISTED_REGIONS[$region]+x}" ]]; then
        local blacklist_time="${BLACKLISTED_REGIONS[$region]}"
        local current_time=$(date +%s)
        local time_elapsed=$((current_time - blacklist_time))

        # Check if blacklist has expired
        if [[ $time_elapsed -ge $BLACKLIST_DURATION ]]; then
            log_debug "Blacklist expired for region: $region (${time_elapsed}s > ${BLACKLIST_DURATION}s)"
            whitelist_region "$region"
            return 1
        else
            log_debug "Region is blacklisted: $region (${time_elapsed}s/${BLACKLIST_DURATION}s)"
            return 0
        fi
    fi

    return 1
}

# Record a region failure
record_region_failure() {
    local region=$1

    # Increment failure count
    local current_failures=${REGION_FAILURES["$region"]:-0}
    current_failures=$((current_failures + 1))
    REGION_FAILURES["$region"]="$current_failures"

    log_debug "Region failure recorded: $region (failures: $current_failures/$MAX_FAILURES_PER_REGION)"

    # Check if we should blacklist the region
    if [[ $current_failures -ge $MAX_FAILURES_PER_REGION ]]; then
        blacklist_region "$region" "Maximum failures reached"
        # Reset failure count after blacklisting
        REGION_FAILURES["$region"]=0
        return 1
    fi

    return 0
}

# Record a region success
record_region_success() {
    local region=$1

    # Reset failure count on success
    REGION_FAILURES["$region"]=0

    # Whitelist if previously blacklisted
    whitelist_region "$region"

    log_debug "Region success recorded: $region (failures reset to 0)"
    return 0
}

# Get region failure count
get_region_failures() {
    local region=$1
    echo "${REGION_FAILURES["$region"]:-0}"
}

# Get blacklisted regions
get_blacklisted_regions() {
    for region in "${!BLACKLISTED_REGIONS[@]}"; do
        local blacklist_time="${BLACKLISTED_REGIONS[$region]}"
        local current_time=$(date +%s)
        local time_elapsed=$((current_time - blacklist_time))
        local time_remaining=$((BLACKLIST_DURATION - time_elapsed))

        if [[ $time_remaining -gt 0 ]]; then
            echo "$region: ${time_remaining}s remaining"
        fi
    done
}

# Clean up expired blacklists
cleanup_blacklists() {
    local cleaned_count=0

    for region in "${!BLACKLISTED_REGIONS[@]}"; do
        if ! is_region_blacklisted "$region"; then
            ((cleaned_count++))
        fi
    done

    if [[ $cleaned_count -gt 0 ]]; then
        log_debug "Cleaned up $cleaned_count expired blacklists"
    fi
}

# Refresh regions from ExpressVPN
refresh_regions_from_vpn() {
    log_info "Refreshing regions list from ExpressVPN..."

    # This function would call the connection module to get fresh regions
    # For now, we'll just reload from file
    if load_regions; then
        log_info "Regions list refreshed successfully"
        return 0
    else
        log_error "Failed to refresh regions list"
        return 1
    fi
}

# Save regions to file
save_regions_to_file() {
    local output_file=$1

    if [[ -z "$output_file" ]]; then
        output_file="$REGIONS_FILE"
    fi

    # Create backup of existing file
    if [[ -f "$output_file" ]]; then
        local backup_file="${output_file}.backup.$(date +%Y%m%d_%H%M%S)"
        cp "$output_file" "$backup_file"
        log_debug "Backup created: $backup_file"
    fi

    # Write regions to file
    {
        echo "# ExpressVPN Regions List"
        echo "# Generated on: $(get_timestamp)"
        echo "# Total regions: ${#REGIONS_LIST[@]}"
        echo ""

        for region in "${REGIONS_LIST[@]}"; do
            echo "$region"
        done
    } > "$output_file"

    log_info "Regions saved to: $output_file (${#REGIONS_LIST[@]} regions)"
    return 0
}

# Save preferred regions to file
save_preferred_to_file() {
    local output_file=$1

    if [[ -z "$output_file" ]]; then
        output_file="$PREFERRED_FILE"
    fi

    # Create backup of existing file
    if [[ -f "$output_file" ]]; then
        local backup_file="${output_file}.backup.$(date +%Y%m%d_%H%M%S)"
        cp "$output_file" "$backup_file"
        log_debug "Backup created: $backup_file"
    fi

    # Write preferred regions to file
    {
        echo "# Preferred VPN Regions"
        echo "# Generated on: $(get_timestamp)"
        echo "# Total preferred regions: ${#PREFERRED_REGIONS[@]}"
        echo ""

        for region in "${PREFERRED_REGIONS[@]}"; do
            echo "$region"
        done
    } > "$output_file"

    log_info "Preferred regions saved to: $output_file (${#PREFERRED_REGIONS[@]} regions)"
    return 0
}

# Add a region to the list
add_region() {
    local region=$1
    local is_preferred=${2:-false}

    # Check if region already exists
    if [[ " ${REGIONS_LIST[@]} " =~ " ${region} " ]]; then
        log_debug "Region already exists: $region"
    else
        REGIONS_LIST+=("$region")
        log_info "Region added: $region"
    fi

    # Add to preferred if requested
    if [[ "$is_preferred" == "true" ]]; then
        if [[ ! " ${PREFERRED_REGIONS[@]} " =~ " ${region} " ]]; then
            PREFERRED_REGIONS+=("$region")
            log_info "Region added to preferred: $region"
        fi
    fi

    return 0
}

# Remove a region from the list
remove_region() {
    local region=$1

    # Remove from main list
    local new_regions=()
    for r in "${REGIONS_LIST[@]}"; do
        if [[ "$r" != "$region" ]]; then
            new_regions+=("$r")
        fi
    done
    REGIONS_LIST=("${new_regions[@]}")

    # Remove from preferred list
    local new_preferred=()
    for r in "${PREFERRED_REGIONS[@]}"; do
        if [[ "$r" != "$region" ]]; then
            new_preferred+=("$r")
        fi
    done
    PREFERRED_REGIONS=("${new_preferred[@]}")

    # Remove from blacklist and failure tracking
    unset BLACKLISTED_REGIONS["$region"]
    unset REGION_FAILURES["$region"]

    log_info "Region removed: $region"
    return 0
}

# Get region statistics
get_region_stats() {
    local total_regions=${#REGIONS_LIST[@]}
    local total_preferred=${#PREFERRED_REGIONS[@]}
    local total_blacklisted=${#BLACKLISTED_REGIONS[@]}
    local available_regions=($(get_available_regions))
    local total_available=${#available_regions[@]}

    echo "Total regions: $total_regions"
    echo "Preferred regions: $total_preferred"
    echo "Blacklisted regions: $total_blacklisted"
    echo "Available regions: $total_available"

    if [[ $total_blacklisted -gt 0 ]]; then
        echo ""
        echo "Blacklisted regions:"
        get_blacklisted_regions
    fi

    if [[ ${#REGION_FAILURES[@]} -gt 0 ]]; then
        echo ""
        echo "Region failure counts:"
        for region in "${!REGION_FAILURES[@]}"; do
            local failures=${REGION_FAILURES["$region"]}
            if [[ $failures -gt 0 ]]; then
                echo "  $region: $failures failures"
            fi
        done
    fi
}

# Test region management system
test_region_management() {
    log_info "Testing region management system..."

    # Test 1: Load regions
    if [[ ${#REGIONS_LIST[@]} -gt 0 ]]; then
        log_info "✓ Regions loaded: ${#REGIONS_LIST[@]} regions"
    else
        log_error "✗ No regions loaded"
        return 1
    fi

    # Test 2: Select region
    local selected_region=$(select_region)
    if [[ -n "$selected_region" ]]; then
        log_info "✓ Region selected: $selected_region"
    else
        log_error "✗ Failed to select region"
        return 1
    fi

    # Test 3: Record failure
    record_region_failure "$selected_region"
    local failures=$(get_region_failures "$selected_region")
    if [[ $failures -eq 1 ]]; then
        log_info "✓ Failure recorded: $selected_region (failures: $failures)"
    else
        log_error "✗ Failed to record failure"
        return 1
    fi

    # Test 4: Record success
    record_region_success "$selected_region"
    failures=$(get_region_failures "$selected_region")
    if [[ $failures -eq 0 ]]; then
        log_info "✓ Success recorded: $selected_region (failures: $failures)"
    else
        log_error "✗ Failed to record success"
        return 1
    fi

    # Test 5: Blacklist region
    blacklist_region "$selected_region" "Test blacklisting"
    if is_region_blacklisted "$selected_region"; then
        log_info "✓ Region blacklisted: $selected_region"
    else
        log_error "✗ Failed to blacklist region"
        return 1
    fi

    # Test 6: Select another region (should not be blacklisted one)
    local new_selected_region=$(select_region)
    if [[ -n "$new_selected_region" && "$new_selected_region" != "$selected_region" ]]; then
        log_info "✓ Selected different region: $new_selected_region"
    else
        log_warn "⚠ Selected same region or failed to select"
    fi

    # Test 7: Whitelist region
    whitelist_region "$selected_region"
    if ! is_region_blacklisted "$selected_region"; then
        log_info "✓ Region whitelisted: $selected_region"
    else
        log_error "✗ Failed to whitelist region"
        return 1
    fi

    log_info "Region management tests completed successfully"
    return 0
}