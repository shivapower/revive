#!/bin/bash

# Test configuration system
echo "=== Testing Configuration System ==="
echo ""

# Source the config library
source lib/config.sh

echo "1. Testing configuration loading..."
if init_config "/tmp/test-vpn-monitor-$$.conf"; then
    echo "  ✓ Configuration loaded successfully"
else
    echo "  ✗ Configuration loading failed"
    exit 1
fi

echo ""
echo "2. Testing get_config function..."
interval=$(get_config "MONITOR_INTERVAL")
log_level=$(get_config "LOG_LEVEL")
echo "  MONITOR_INTERVAL: $interval"
echo "  LOG_LEVEL: $log_level"

echo ""
echo "3. Testing set_config function..."
set_config "TEST_KEY" "test_value"
test_value=$(get_config "TEST_KEY")
echo "  TEST_KEY set to: $test_value"

echo ""
echo "4. Testing configuration validation..."
if validate_config; then
    echo "  ✓ Configuration validation passed"
else
    echo "  ✗ Configuration validation failed"
fi

echo ""
echo "5. Testing save_config function..."
if save_config "/tmp/test_vpn_config.conf"; then
    echo "  ✓ Configuration saved successfully"
    echo "  Sample of saved config:"
    head -20 /tmp/test_vpn_config.conf
    rm -f /tmp/test_vpn_config.conf
else
    echo "  ✗ Configuration save failed"
fi

echo ""
echo "6. Testing reload_config function..."
if reload_config "/tmp/test-vpn-monitor-$$.conf"; then
    echo "  ✓ Configuration reloaded successfully"
else
    echo "  ✗ Configuration reload failed"
fi

echo ""
echo "=== Configuration Tests Complete ==="