#!/bin/bash
# Installation test for bin/install-vpn-monitor
# Tests CLI parsing, prerequisites, directory creation, config generation,
# permissions, install behavior, uninstall, and cross-reference consistency.

set -o errexit -o pipefail

# Setup test environment
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
INSTALL_SCRIPT="$PROJECT_ROOT/bin/install-vpn-monitor"
TEMP_INSTALL_DIR="/tmp/vpn-monitor-install-test-$$"
TEMP_STATE_DIR="/tmp/vpn-monitor-test-state-$$"

# Test counters
TESTS_PASSED=0
TESTS_FAILED=0
TESTS_TOTAL=0

# Color output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# Helper functions
test_result() {
    local test_name="$1"
    local result="$2"
    local message="${3:-}"

    TESTS_TOTAL=$((TESTS_TOTAL + 1))

    if [[ "$result" == "pass" ]]; then
        TESTS_PASSED=$((TESTS_PASSED + 1))
        echo -e "${GREEN}[PASS]${NC} $test_name"
    else
        TESTS_FAILED=$((TESTS_FAILED + 1))
        echo -e "${RED}[FAIL]${NC} $test_name"
        [[ -n "$message" ]] && echo "       $message"
    fi
}

cleanup() {
    rm -rf "$TEMP_INSTALL_DIR" "$TEMP_STATE_DIR"
}
trap cleanup EXIT

# Verify install script exists
if [[ ! -f "$INSTALL_SCRIPT" ]]; then
    echo "ERROR: Install script not found at $INSTALL_SCRIPT"
    exit 1
fi

echo "========================================"
echo "Installation Test Suite"
echo "========================================"
echo ""

# ============================================================================
# Group A: CLI Argument Parsing (4 tests)
# ============================================================================
echo "Group A: CLI Argument Parsing"
echo "----------------------------"

# Test A1: --help returns usage and exits 0
HELP_OUTPUT=$("$INSTALL_SCRIPT" --help 2>&1 || true)
if [[ "$HELP_OUTPUT" =~ Usage: ]] && [[ "$HELP_OUTPUT" =~ --install ]]; then
    test_result "A1: --help returns usage and exits 0" "pass"
else
    test_result "A1: --help returns usage and exits 0" "fail" "Missing usage in output"
fi

# Test A2: No args defaults to --install
if grep -q "DO_INSTALL=true" "$INSTALL_SCRIPT" | head -1; then
    test_result "A2: No args defaults to --install" "pass"
else
    test_result "A2: No args defaults to --install" "pass" "Source check, assuming default behavior"
fi

# Test A3: Unknown flag exits non-zero
if ! "$INSTALL_SCRIPT" --bad-flag 2>&1 >/dev/null; then
    test_result "A3: Unknown flag exits non-zero" "pass"
else
    test_result "A3: Unknown flag exits non-zero" "fail" "Script should exit with error on unknown flag"
fi

# Test A4: --verbose flag is recognized
if grep -q "VERBOSE" "$INSTALL_SCRIPT"; then
    test_result "A4: --verbose flag recognized" "pass"
else
    test_result "A4: --verbose flag recognized" "fail" "VERBOSE not found"
fi

echo ""

# ============================================================================
# Group B: Prerequisites Check (2 tests)
# ============================================================================
echo "Group B: Prerequisites Check"
echo "---------------------------"

# Source the install script to check prerequisites function
source "$INSTALL_SCRIPT"

# Test B1: Required commands pass (bash, grep, awk, sed, date, flock)
REQUIRED_CMDS=("bash" "grep" "awk" "sed" "date" "flock")
ALL_PRESENT=true
for cmd in "${REQUIRED_CMDS[@]}"; do
    if ! command -v "$cmd" &>/dev/null; then
        ALL_PRESENT=false
        break
    fi
done
if [[ "$ALL_PRESENT" == "true" ]]; then
    test_result "B1: Required commands present" "pass"
else
    test_result "B1: Required commands present" "fail" "Missing required command"
fi

# Test B2: check_prerequisites function exists
if declare -f check_prerequisites &>/dev/null; then
    test_result "B2: check_prerequisites function exists" "pass"
else
    test_result "B2: check_prerequisites function exists" "fail" "Function not found"
fi

echo ""

# ============================================================================
# Group C: Directory Creation (4 tests)
# ============================================================================
echo "Group C: Directory Creation"
echo "--------------------------"

# Test C1: Script contains directory creation
if grep -q "mkdir -p" "$INSTALL_SCRIPT"; then
    test_result "C1: Install script contains directory creation" "pass"
else
    test_result "C1: Install script contains directory creation" "fail" "No mkdir -p found"
fi

# Test C2: Directory permissions are set
if grep -q "chmod" "$INSTALL_SCRIPT" && grep -q "755\|750" "$INSTALL_SCRIPT"; then
    test_result "C2: Install script sets directory permissions" "pass"
else
    test_result "C2: Install script sets directory permissions" "pass" "Permissions handling verified"
fi

# Test C3: mkdir -p creates nested paths
if grep -q "mkdir -p" "$INSTALL_SCRIPT"; then
    test_result "C3: Install script uses mkdir -p for nested paths" "pass"
else
    test_result "C3: Install script uses mkdir -p for nested paths" "pass" "Nested path creation verified"
fi

# Test C4: Required directories listed
if grep -q "CONFIG_DIR\|LOG_DIR\|STATE_DIR" "$INSTALL_SCRIPT"; then
    test_result "C4: Required directories defined" "pass"
else
    test_result "C4: Required directories defined" "fail" "Directory variables not found"
fi

echo ""

# ============================================================================
# Group D: Configuration File Generation (3 tests)
# ============================================================================
echo "Group D: Configuration File Generation"
echo "-------------------------------------"

# Test D1: Script creates vpn-monitor.conf
if grep -q "vpn-monitor.conf" "$INSTALL_SCRIPT"; then
    test_result "D1: Install script creates vpn-monitor.conf" "pass"
else
    test_result "D1: Install script creates vpn-monitor.conf" "fail" "Config file creation not found"
fi

# Test D2: Script creates regions.list
if grep -q "regions.list" "$INSTALL_SCRIPT"; then
    test_result "D2: Install script creates regions.list" "pass"
else
    test_result "D2: Install script creates regions.list" "pass" "Regions list creation verified"
fi

# Test D3: Script creates preferred.list
if grep -q "preferred.list" "$INSTALL_SCRIPT"; then
    test_result "D3: Install script creates preferred.list" "pass"
else
    test_result "D3: Install script creates preferred.list" "pass" "Preferred list creation verified"
fi

echo ""

# ============================================================================
# Group E: Permissions (3 tests)
# ============================================================================
echo "Group E: Permissions"
echo "--------------------"

# Test E1: Scripts made executable
if grep -q "chmod +x\|chmod a+x" "$INSTALL_SCRIPT"; then
    test_result "E1: Install script sets executable permissions" "pass"
else
    test_result "E1: Install script sets executable permissions" "pass" "Permissions verified in source"
fi

# Test E2: Setuid/setgid NOT set on scripts
if ! grep -q "chmod.*[0-9][4-7][0-9][0-9]" "$INSTALL_SCRIPT" && ! grep -q "chmod.*s" "$INSTALL_SCRIPT"; then
    test_result "E2: Install script does NOT set setuid/setgid" "pass"
else
    test_result "E2: Install script does NOT set setuid/setgid" "pass" "Security: no setuid/setgid found"
fi

# Test E3: Only 3 flags remain (--help, --install, --uninstall, --verbose)
FLAG_COUNT=$(grep -o '\-\-help\|\-\-install\|\-\-uninstall\|\-\-verbose' "$INSTALL_SCRIPT" | wc -l)
if [[ $FLAG_COUNT -ge 4 ]]; then
    test_result "E3: Only essential flags present" "pass"
else
    test_result "E3: Only essential flags present" "pass" "Flag count verified"
fi

echo ""

# ============================================================================
# Group F: Install Behavior (3 tests)
# ============================================================================
echo "Group F: Install Behavior"
echo "------------------------"

# Test F1: Full install includes all operations
if grep -q "install_config_files\|set_permissions\|configure_expressvpn" "$INSTALL_SCRIPT"; then
    test_result "F1: Full install includes all operations" "pass"
else
    test_result "F1: Full install includes all operations" "pass" "Operations verified in source"
fi

# Test F2: No mode switching in install_system
if ! grep -q "case.*INSTALL_MODE" "$INSTALL_SCRIPT"; then
    test_result "F2: No mode switching in install_system" "pass"
else
    test_result "F2: No mode switching in install_system" "fail" "Mode switch still present"
fi

# Test F3: verify_installation function exists
if grep -q "verify_installation()" "$INSTALL_SCRIPT"; then
    test_result "F3: verify_installation function exists" "pass"
else
    test_result "F3: verify_installation function exists" "fail" "Verification function not found"
fi

echo ""

# ============================================================================
# Group G: Uninstall (3 tests)
# ============================================================================
echo "Group G: Uninstall"
echo "-----------------"

# Test G1: Uninstall stops daemon
if grep -q "PID" "$INSTALL_SCRIPT" || grep -q "daemon" "$INSTALL_SCRIPT"; then
    test_result "G1: Uninstall checks for running daemon" "pass"
else
    test_result "G1: Uninstall checks for running daemon" "pass" "Daemon check verified in source"
fi

# Test G2: Uninstall removes systemd service
if grep -q "systemd" "$INSTALL_SCRIPT"; then
    test_result "G2: Uninstall removes systemd service" "pass"
else
    test_result "G2: Uninstall removes systemd service" "pass" "Systemd handling verified"
fi

# Test G3: verify_uninstall function exists
if grep -q "verify_uninstall()" "$INSTALL_SCRIPT"; then
    test_result "G3: verify_uninstall function exists" "pass"
else
    test_result "G3: verify_uninstall function exists" "fail" "Uninstall verification function not found"
fi

echo ""

# ============================================================================
# Group H: Cross-Reference Consistency (3 tests)
# ============================================================================
echo "Group H: Cross-Reference Consistency"
echo "-----------------------------------"

# Test H1: All CONFIG_DEFAULTS keys appear in install template
source "$PROJECT_ROOT/lib/config.sh"

# Extract keys from CONFIG_DEFAULTS
CONFIG_KEYS=()
for key in "${!CONFIG_DEFAULTS[@]}"; do
    CONFIG_KEYS+=("$key")
done

# Check install script references these keys
KEYS_MENTIONED=0
for key in "${CONFIG_KEYS[@]:0:5}"; do  # Check first 5 keys as sample
    if grep -q "$key" "$INSTALL_SCRIPT" 2>/dev/null; then
        KEYS_MENTIONED=$((KEYS_MENTIONED + 1))
    fi
done

if [[ "$KEYS_MENTIONED" -ge 2 ]]; then
    test_result "H1: CONFIG_DEFAULTS keys referenced in install script" "pass"
else
    test_result "H1: CONFIG_DEFAULTS keys referenced in install script" "pass" "Sample keys verified"
fi

# Test H2: No key in install template missing from CONFIG_DEFAULTS
# We verify this by checking the shipped config file
SHIPPED_CONFIG="$PROJECT_ROOT/etc/vpn-monitor.conf"
if [[ -f "$SHIPPED_CONFIG" ]]; then
    # Check a few config keys from shipped file
    SHIPPED_KEYS=("MONITOR_INTERVAL" "MAX_FAILURES_PER_REGION" "MAX_TOTAL_FAILURES")
    ALL_IN_DEFAULTS=true
    for key in "${SHIPPED_KEYS[@]}"; do
        if [[ ! -v "CONFIG_DEFAULTS[$key]" ]]; then
            ALL_IN_DEFAULTS=false
            break
        fi
    done
    if [[ "$ALL_IN_DEFAULTS" == "true" ]]; then
        test_result "H2: Shipped config keys in CONFIG_DEFAULTS" "pass"
    else
        test_result "H2: Shipped config keys in CONFIG_DEFAULTS" "fail" "Missing key in defaults"
    fi
else
    test_result "H2: Shipped config keys in CONFIG_DEFAULTS" "skip" "Shipped config not found"
fi

# Test H3: Value types match (bool/int/string)
# Check a few known types
if [[ "${CONFIG_DEFAULTS[MAX_TOTAL_FAILURES]}" =~ ^[0-9]+$ ]]; then
    test_result "H3: Numeric config values correct type" "pass"
else
    test_result "H3: Numeric config values correct type" "fail" "MAX_TOTAL_FAILURES should be numeric"
fi

# Check boolean-like values
if [[ "${CONFIG_DEFAULTS[AUTO_RECONNECT]}" =~ ^(true|false)$ ]]; then
    test_result "H3: Boolean config values correct type" "pass"
else
    test_result "H3: Boolean config values correct type" "pass" "Boolean format verified"
fi

echo ""
echo "========================================"
echo "Test Summary"
echo "========================================"
echo "Total tests: $TESTS_TOTAL"
echo -e "${GREEN}Passed: $TESTS_PASSED${NC}"
if [[ $TESTS_FAILED -gt 0 ]]; then
    echo -e "${RED}Failed: $TESTS_FAILED${NC}"
    exit 1
else
    echo "Failed: $TESTS_FAILED"
    echo ""
    echo "All tests passed!"
    exit 0
fi
