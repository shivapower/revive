#!/bin/bash

# Test logging system

echo "=== Testing Logging System ==="
echo ""

# Source the config library first to get config
source lib/config.sh

# Initialize config
init_config

# Source the logging library
source lib/logging.sh

echo "1. Testing logging initialization..."
if init_logging "$LOG_DIR" "$LOG_LEVEL" "test-logger"; then
    echo "  ✓ Logging initialized successfully"
else
    echo "  ✗ Logging initialization failed"
    exit 1
fi

echo ""
echo "2. Testing log levels..."
log_debug "This is a debug message (should only appear if DEBUG mode)"
log_info "This is an info message"
log_warn "This is a warning message"
log_error "This is an error message"

echo ""
echo "3. Testing special log functions..."
log_connection_state "Disconnected" "Connecting" "us-new-york-1"
log_connection_attempt "us-new-york-1" 1 3
log_connection_success "us-new-york-1" 5
log_connection_failure "uk-london-1" "Timeout" 2 3
log_region_blacklisted "de-frankfurt-1" 3 3600

echo ""
echo "4. Testing statistics logging..."
log_statistics 10 2 300 30

echo ""
echo "5. Testing log file operations..."
echo "  Log file: $LOG_FILE"
echo "  Log size: $(get_log_size)"
echo "  Line count: $(get_log_line_count)"

echo ""
echo "7. Testing log tail..."
echo "  Last 5 lines:"
tail_log 5

echo ""
echo "8. Testing log rotation..."
if rotate_log; then
    echo "  ✓ Log rotation completed"
else
    echo "  ✗ Log rotation failed"
fi

echo ""
echo "9. Testing log cleanup..."
cleanup_logging
echo "  ✓ Logging cleanup completed"

echo ""
echo "=== Logging Tests Complete ==="
echo ""
echo "Full log file location: $LOG_FILE"