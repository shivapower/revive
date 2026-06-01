#!/bin/bash

# Simple test for connection module

echo "=== Simple Connection Module Test ==="
echo ""

# Source connection library directly
source lib/connection.sh

echo "1. Initializing connection module..."
if init_connection "expressvpnctl" true 10 30; then
    echo "  ✓ Connection module initialized"
else
    echo "  ✗ Connection module initialization failed"
    echo "  Note: This test requires expressvpnctl to be installed"
    exit 1
fi

echo ""
echo "2. Testing basic functions..."

echo "  2.1 Getting connection state..."
state=$(get_connection_state)
echo "      Current state: $state"

echo ""
echo "  2.2 Checking if connected..."
if is_connected; then
    echo "      ✓ Currently connected to VPN"
else
    echo "      ✗ Not connected to VPN"
fi

echo ""
echo "  2.3 Testing connectivity..."
if test_connectivity "8.8.8.8" 3; then
    echo "      ✓ Connectivity test passed"
else
    echo "      ✗ Connectivity test failed"
fi

echo ""
echo "=== Simple Connection Test Complete ==="
echo ""
echo "Note: This is a basic test. Full functionality requires ExpressVPN"
echo "      to be properly installed and configured."