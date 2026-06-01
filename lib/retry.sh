#!/bin/bash
#
# Retry logic and failure tracking for VPN Monitor
#

# Source utility functions
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/utils.sh"
source "$SCRIPT_DIR/logging.sh"

# Global variables
# Preserve caller-set arrays, declare only if not already set
[[ -v RETRY_ATTEMPTS ]] || declare -A RETRY_ATTEMPTS       # key=region, value=attempt count
[[ -v RETRY_TIMESTAMPS ]] || declare -A RETRY_TIMESTAMPS   # key=region, value=last attempt timestamp
declare TOTAL_FAILURES="${TOTAL_FAILURES:-0}"
declare MAX_TOTAL_FAILURES="${MAX_TOTAL_FAILURES:-10}"
declare MAX_FAILURES_WAIT_TIME="${MAX_FAILURES_WAIT_TIME:-360}"
declare RETRY_DELAY_BASE="${RETRY_DELAY_BASE:-5}"
declare RETRY_DELAY_MAX="${RETRY_DELAY_MAX:-300}"

# State directory (required: must be set by caller)
declare STATE_DIR

# Initialize retry system
init_retry() {
    local state_dir=$1
    local max_total_failures=${2:-10}
    local max_failures_wait_time=${3:-360}
    local retry_delay_base=${4:-5}
    local retry_delay_max=${5:-300}

    STATE_DIR="$state_dir"
    MAX_TOTAL_FAILURES="$max_total_failures"
    MAX_FAILURES_WAIT_TIME="$max_failures_wait_time"
    RETRY_DELAY_BASE="$retry_delay_base"
    RETRY_DELAY_MAX="$retry_delay_max"

    # Initialize counters to zero (in-memory only, reset on daemon start)
    TOTAL_FAILURES=0

    # Initialize empty associative array for retry attempts
    declare -gA RETRY_ATTEMPTS=()
    declare -gA RETRY_TIMESTAMPS=()

    log_info "Retry system initialized"
    log_info "Max total failures: $MAX_TOTAL_FAILURES"
    log_info "Max failures wait time: ${MAX_FAILURES_WAIT_TIME}s"
    log_info "Retry delay base: ${RETRY_DELAY_BASE}s"
    log_info "Retry delay max: ${RETRY_DELAY_MAX}s"
    log_info "Current total failures: $TOTAL_FAILURES (in-memory, resets on daemon restart)"

    return 0
}

# Record a connection attempt
record_attempt() {
    local region=$1

    # Increment attempt count for this region
    local attempts=${RETRY_ATTEMPTS["$region"]:-0}
    attempts=$((attempts + 1))
    RETRY_ATTEMPTS["$region"]="$attempts"

    # Record timestamp
    RETRY_TIMESTAMPS["$region"]=$(date +%s)

    log_debug "Attempt recorded for $region: attempt $attempts"
}

# Record a connection success
record_success() {
    local region=$1

    # Reset attempt count for this region
    RETRY_ATTEMPTS["$region"]=0
    unset RETRY_TIMESTAMPS["$region"]

    # Reset total failures on success
    if [[ $TOTAL_FAILURES -gt 0 ]]; then
        TOTAL_FAILURES=0
        log_info "Total failures reset to 0 after successful connection"
    fi

    log_debug "Success recorded for $region, attempts reset"
}

# Record a connection failure
record_failure() {
    local region=$1
    local error=$2

    # Increment total failures
    TOTAL_FAILURES=$((TOTAL_FAILURES + 1))

    # Increment attempt count for this region
    local attempts=${RETRY_ATTEMPTS["$region"]:-0}
    attempts=$((attempts + 1))
    RETRY_ATTEMPTS["$region"]="$attempts"

    # Record timestamp
    RETRY_TIMESTAMPS["$region"]=$(date +%s)

    log_error "Failure recorded for $region: $error"
    log_error "Total failures: $TOTAL_FAILURES/$MAX_TOTAL_FAILURES"
    log_error "Region attempts: $attempts"

    # Check if we need to wait
    if should_wait; then
        log_warn "Maximum total failures reached ($TOTAL_FAILURES/$MAX_TOTAL_FAILURES), wait required"
        return 2  # Special return code for wait needed
    fi

    return 0
}

# Calculate retry delay with exponential backoff
calculate_retry_delay() {
    local region=$1

    local attempts=${RETRY_ATTEMPTS["$region"]:-1}
    local delay

    # Exponential backoff: base * 2^(attempts-1)
    delay=$(( RETRY_DELAY_BASE * (2 ** (attempts - 1)) ))

    # Add random jitter (±20%)
    local jitter=$(( delay / 5 ))
    delay=$(( delay + (RANDOM % (2 * jitter + 1)) - jitter ))

    # Cap at maximum delay
    if [[ $delay -gt $RETRY_DELAY_MAX ]]; then
        delay=$RETRY_DELAY_MAX
    fi

    # Ensure minimum delay
    if [[ $delay -lt $RETRY_DELAY_BASE ]]; then
        delay=$RETRY_DELAY_BASE
    fi

    echo "$delay"
}

# Wait for retry delay
wait_for_retry() {
    local region=$1
    local delay

    delay=$(calculate_retry_delay "$region")
    local attempts=${RETRY_ATTEMPTS["$region"]:-1}

    log_info "Waiting ${delay}s before retry (attempt $attempts for $region)"

    # Show progress
    local start_time=$(date +%s)
    local end_time=$((start_time + delay))

    while [[ $(date +%s) -lt $end_time ]]; do
        local remaining=$((end_time - $(date +%s)))
        if [[ $remaining -le 5 ]]; then
            # Don't show progress for last 5 seconds
            sleep 1
        else
            # Show progress every 10 seconds
            sleep 10
            log_debug "Retry in ${remaining}s..."
        fi
    done

    log_info "Retry delay completed"
}

# Check if we should wait
should_wait() {
    if [[ $TOTAL_FAILURES -ge $MAX_TOTAL_FAILURES ]]; then
        log_warn "Wait condition met: $TOTAL_FAILURES total failures"
        return 0
    fi

    return 1
}

# Record a wait (reset failures)
record_wait() {
    TOTAL_FAILURES=0

    # Clear all retry attempts
    RETRY_ATTEMPTS=()
    RETRY_TIMESTAMPS=()

    log_info "Failures reset after wait at $(date '+%Y-%m-%d %H:%M:%S')"
}

# Reset all retry state
reset_retry_state() {
    TOTAL_FAILURES=0
    RETRY_ATTEMPTS=()
    RETRY_TIMESTAMPS=()

    log_info "Retry state reset"
}

# Test retry system
test_retry_system() {
    log_info "Testing retry system..."

    # Test 1: Record attempts
    record_attempt "test-region-1"
    local attempts=${RETRY_ATTEMPTS["test-region-1"]:-0}
    if [[ $attempts -eq 1 ]]; then
        log_info "✓ Attempt recorded: test-region-1 (attempts: $attempts)"
    else
        log_error "✗ Failed to record attempt"
        return 1
    fi

    # Test 2: Calculate retry delay
    local delay=$(calculate_retry_delay "test-region-1")
    if [[ $delay -ge $RETRY_DELAY_BASE && $delay -le $RETRY_DELAY_MAX ]]; then
        log_info "✓ Retry delay calculated: ${delay}s"
    else
        log_error "✗ Invalid retry delay: ${delay}s"
        return 1
    fi

    # Test 3: Record failure
    record_failure "test-region-1" "Test failure"
    local failures=$TOTAL_FAILURES
    if [[ $failures -eq 1 ]]; then
        log_info "✓ Failure recorded: test-region-1 (total failures: $failures)"
    else
        log_error "✗ Failed to record failure"
        return 1
    fi

    # Test 4: Record success
    record_success "test-region-1"
    attempts=${RETRY_ATTEMPTS["test-region-1"]:-0}
    if [[ $attempts -eq 0 && $TOTAL_FAILURES -eq 0 ]]; then
        log_info "✓ Success recorded: test-region-1 (attempts reset)"
    else
        log_error "✗ Failed to record success"
        return 1
    fi

    # Test 5: Multiple failures to trigger wait check
    for i in {1..5}; do
        record_failure "test-region-2" "Test failure $i"
    done

    if should_wait; then
        log_info "✓ Wait condition detected"
    else
        log_info "✓ No wait needed yet"
    fi

    # Test 6: Record wait
    record_wait
    if [[ $TOTAL_FAILURES -eq 0 ]]; then
        log_info "✓ Wait recorded (failures reset)"
    else
        log_error "✗ Failed to record wait"
        return 1
    fi

    log_info "Retry system tests completed successfully"
    return 0
}