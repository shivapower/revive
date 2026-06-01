#!/bin/bash

# Test ExpressVPN connection module

echo "=== Testing ExpressVPN Connection Module ==="
echo ""

# Source libraries
source lib/config.sh
source lib/logging.sh
source lib/connection.sh

# Initialize config and logging
init_config
init_logging "$LOG_DIR" "$LOG_LEVEL" "test-connection"

echo "1. Initializing connection module..."
if init_connection "$EXPRESSVPN_CMD" "$BACKGROUND_MODE" "$CHECK_TIMEOUT" "$CONNECT_TIMEOUT"; then
    echo "  ✓ Connection module initialized"
else
    echo "  ✗ Connection module initialization failed"
    exit 1
fi

echo ""
echo "2. Testing connection module functions..."
if test_connection_module; then
    echo "  ✓ Connection module tests passed"
else
    echo "  ✗ Connection module tests failed"
    exit 1
fi

echo ""
echo "3. Testing specific functions..."

echo "  3.1 Getting connection state..."
state=$(get_connection_state)
echo "      Current state: $state"

echo ""
echo "  3.2 Checking connection status..."
if is_connected; then
    echo "      ✓ Currently connected to VPN"

    region=$(get_current_region)
    echo "      Current region: $region"

    vpn_ip=$(get_vpn_ip)
    echo "      VPN IP: $vpn_ip"
else
    echo "      ✗ Not connected to VPN"

    pub_ip=$(get_public_ip)
    echo "      Public IP: $pub_ip"
fi

echo ""
echo "  3.3 Getting available regions..."
regions=$(get_available_regions)
if [[ -n "$regions" ]]; then
    region_count=$(echo "$regions" | wc -l)
    echo "      Found $region_count regions"
    echo "      First 3 regions:"
    echo "$regions" | head -3 | while read r; do echo "        - $r"; done
else
    echo "      ✗ No regions found"
fi

echo ""
echo "  3.4 Testing connectivity..."
if test_connectivity "8.8.8.8" 3; then
    echo "      ✓ Connectivity test passed"
else
    echo "      ✗ Connectivity test failed"
fi

echo ""
echo "  3.5 Getting connection statistics..."
stats=$(get_connection_stats)
echo "      Connection stats:"
echo "$stats" | while read line; do echo "        $line"; done

echo ""
echo "=== Connection Module Tests Complete ==="
echo ""
echo "Note: Actual connection/disconnection tests require ExpressVPN to be"
echo "      installed and configured with valid credentials."