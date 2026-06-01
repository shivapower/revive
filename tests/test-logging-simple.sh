#!/bin/bash

# Simple test for logging system
VPN_MONITOR_HOME="${VPN_MONITOR_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

echo "=== Simple Logging Test ==="
echo ""

# Source logging library directly
source lib/logging.sh

echo "1. Testing logging initialization..."
if init_logging "$VPN_MONITOR_HOME/logs" "DEBUG" "test-logger"; then
    echo "  ✓ Logging initialized successfully"
else
    echo "  ✗ Logging initialization failed"
    exit 1
fi

echo ""
echo "2. Testing basic log functions..."
log_debug "Debug message test"
log_info "Info message test"
log_warn "Warning message test"
log_error "Error message test"

echo ""
echo "3. Testing log file..."
echo "  Log file: $LOG_FILE"
if [[ -f "$LOG_FILE" ]]; then
    echo "  ✓ Log file created"
    echo "  Last 3 lines:"
    tail_log 3
else
    echo "  ✗ Log file not created"
fi

echo ""
echo "=== Simple Logging Test Complete ==="