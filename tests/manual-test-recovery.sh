#!/bin/bash
#
# Manual Test Script for Max Failures Recovery with Sudoers
# This script allows manual testing of the recovery flow
#
# Set up test environment
TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$TEST_DIR")"
cd "$PROJECT_DIR"

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# Source libraries
source "lib/utils.sh"
source "lib/config.sh"
source "lib/logging.sh"
source "lib/retry.sh"
source "lib/network.sh"

echo "==============================================="
echo "  Manual Max Failures Recovery Test"
echo "==============================================="
echo ""
echo "This script allows manual testing of the recovery flow."
echo "It will simulate reaching the max failures threshold."
echo ""
echo "Current Configuration:"
echo "  MAX_TOTAL_FAILURES: 10"
echo "  MAX_FAILURES_ACTION: ${MAX_FAILURES_ACTION:-sleep}"
echo "  NETWORK_RESET_ENABLED: ${NETWORK_RESET_ENABLED:-true}"
echo ""

# Check if running as root
if [[ $EUID -eq 0 ]]; then
    echo "  ✓ Running as root - network reset will work without sudoers"
else
    echo "  ! Running as user - sudoers required for network reset"
fi
echo ""

# Test menu
while true; do
    echo "Select a test:"
    echo "  1) Simulate max failures threshold and trigger recovery (action: sleep)"
    echo "  2) Simulate max failures threshold and trigger recovery (action: reset)"
    echo "  3) Simulate max failures threshold and trigger recovery (action: both)"
    echo "  4) Install sudoers configuration"
    echo "  5) Check sudoers status"
    echo "  6) Reset failure counter"
    echo "  7) Run automated test suite"
    echo "  0) Exit"
    echo ""

    read -p "Enter choice [0-7]: " choice

    case "$choice" in
        1)
            echo ""
            echo "--- Test 1: Sleep Recovery ---"
            echo ""
            echo "Setting MAX_TOTAL_FAILURES to 10..."
            TOTAL_FAILURES=10
            echo "Setting MAX_FAILURES_ACTION to sleep..."
            MAX_FAILURES_ACTION="sleep"
            echo ""
            echo "Calling should_wait()..."
            if should_wait; then
                echo "  ✓ Threshold reached"
                echo ""
                echo "Calling handle_max_failures_recovery()..."
                if handle_max_failures_recovery; then
                    echo "  ✓ Recovery completed"
                else
                    echo "  ✗ Recovery failed"
                fi
            else
                echo "  ! Threshold not reached yet"
            fi
            ;;

        2)
            echo ""
            echo "--- Test 2: Reset Recovery ---"
            echo ""
            echo "Setting MAX_TOTAL_FAILURES to 10..."
            TOTAL_FAILURES=10
            echo "Setting MAX_FAILURES_ACTION to reset..."
            MAX_FAILURES_ACTION="reset"
            echo ""
            echo "Calling should_wait()..."
            if should_wait; then
                echo "  ✓ Threshold reached"
                echo ""
                echo "Calling handle_max_failures_recovery()..."
                if handle_max_failures_recovery; then
                    echo "  ✓ Recovery completed"
                else
                    echo "  ✗ Recovery failed"
                fi
            else
                echo "  ! Threshold not reached yet"
            fi
            ;;

        3)
            echo ""
            echo "--- Test 3: Both Recovery ---"
            echo ""
            echo "Setting MAX_TOTAL_FAILURES to 10..."
            TOTAL_FAILURES=10
            echo "Setting MAX_FAILURES_ACTION to both..."
            MAX_FAILURES_ACTION="both"
            echo ""
            echo "Calling should_wait()..."
            if should_wait; then
                echo "  ✓ Threshold reached"
                echo ""
                echo "Calling handle_max_failures_recovery()..."
                START_TIME=$(date +%s)
                if handle_max_failures_recovery; then
                    ELAPSED=$(($(date +%s) - START_TIME))
                    echo "  ✓ Recovery completed in ${ELAPSED}s"
                else
                    echo "  ✗ Recovery failed"
                fi
            else
                echo "  ! Threshold not reached yet"
            fi
            ;;

        4)
            echo ""
            echo "--- Test 4: Install Sudoers ---"
            echo ""
            echo "Checking if running as root..."
            if [[ $EUID -eq 0 ]]; then
                echo "  ✓ Running as root"
                echo ""
                echo "Sudoers template: etc/sudoers.d/vpn-monitor.template"
                echo ""
                read -p "Install sudoers configuration? (y/n): " install_confirm
                if [[ "$install_confirm" =~ ^[Yy]$ ]]; then
                    local sudoers_file="/etc/sudoers.d/vpn-monitor"
                    local template_file="etc/sudoers.d/vpn-monitor.template"

                    echo "Validating template..."
                    if visudo -c "$template_file" &>/dev/null; then
                        echo "  ✓ Template validation passed"
                    else
                        echo "  ✗ Template validation failed"
                        continue
                    fi

                    echo "Installing to $sudoers_file..."
                    cp "$template_file" "$sudoers_file"
                    chmod 0440 "$sudoers_file"

                    echo "Validating installed file..."
                    if visudo -c "$sudoers_file" &>/dev/null; then
                        echo -e "${GREEN}  ✓ Sudoers installed successfully${NC}"
                    else
                        echo -e "${YELLOW}  ! Sudoers validation failed${NC}"
                    fi

                    echo ""
                    echo "To uninstall: sudo rm -f $sudoers_file"
                else
                    echo -e "${YELLOW}  ! Installation cancelled${NC}"
                fi
                else
                    echo -e "${YELLOW}  ! Must be root to install sudoers${NC}"
                fi
            ;;

        5)
            echo ""
            echo "--- Test 5: Check Sudoers Status ---"
            echo ""
            local sudoers_file="/etc/sudoers.d/vpn-monitor"

            if [[ -f "$sudoers_file" ]]; then
                echo "  ✓ Sudoers file exists: $sudoers_file"
                echo ""
                echo "Contents:"
                cat "$sudoers_file"
                echo ""
                echo "Permissions:"
                ls -la "$sudoers_file"
            else
                echo "  ! Sudoers file not installed"
            fi
            ;;

        6)
            echo ""
            echo "--- Test 6: Reset Failure Counter ---"
            echo ""
            echo "Current TOTAL_FAILURES: $TOTAL_FAILURES"
            echo ""
            read -p "Reset to 0? (y/n): " reset_confirm
            if [[ "$reset_confirm" =~ ^[Yy]$ ]]; then
                echo "  Resetting to 0..."
                TOTAL_FAILURES=0
                save_state
                echo "  ✓ Reset complete. TOTAL_FAILURES = 0"
            else
                echo "  Cancelled"
            fi
            ;;

        7)
            echo ""
            echo "--- Test 7: Run Automated Test Suite ---"
            echo ""
            echo "Running comprehensive test suite..."
            echo ""
            ./tests/test-max-failures-recovery.sh
            ;;

        0)
            echo ""
            echo "Exiting..."
            cd "$TEST_DIR"
            exit 0
            ;;

        *)
            echo ""
            echo -e "${YELLOW}  ! Invalid choice${NC}"
            ;;
    esac
done
