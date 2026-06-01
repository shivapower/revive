#!/bin/bash

# Test runner script for VPN Monitor
# Runs all tests and reports results

echo "========================================="
echo "VPN Monitor Test Suite"
echo "========================================="
echo ""

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$TEST_DIR/.." || exit 1

# Test categories
declare -A test_categories=(
    ["core"]="Basic functionality tests"
    ["monitoring"]="Monitoring and auto-reconnect tests"
    ["failure"]="Failure handling tests"
    ["selection"]="Region selection tests"
    ["integration"]="Integration and system tests"
    ["production"]="Production E2E tests (requires --production flag)"
)

# Test files by category
declare -a core_tests=(
    "test-config.sh"
    "test-logging-simple.sh"
    "test-logging.sh"
    "test-utils.sh"
    "test-connection-simple.sh"
    "test-connection.sh"
    "test-regions.sh"
    "test-suspend-basic.sh"
)

declare -a monitoring_tests=(
    "test-monitoring-simulation.sh"
    "test-monitoring-auto-reconnect.sh"
)

declare -a failure_tests=(
    "test-retry.sh"
    "test-failure-simple.sh"
    "test-failure-threshold.sh"
)

declare -a selection_tests=(
    "test-random-simple.sh"
    "test-random-selection.sh"
    "test-regions-selection.sh"
)

declare -a integration_tests=(
    "test-suspend-monitoring.sh"
    "test-suspend-cli.sh"
    "test-suspend-resume.sh"
    "test-integration-suspend-resume.sh"
    "test-max-failures-recovery.sh"
    "test-network.sh"
    "test-sudoers-validation.sh"
    "test-systemd-lifecycle.sh"
    "test-auto-reconnect-mock.sh"
    "test-install.sh"
)

declare -a production_tests=(
    "test-production-e2e.sh"
)

# Results tracking
total_tests=0
passed_tests=0
failed_tests=0
skipped_tests=0

run_test() {
    local test_file="$1"
    local test_name="$2"

    ((total_tests++))

    echo "Running: $test_name"
    echo "-----------------------------------------"

    if [[ ! -x "$test_file" ]]; then
        chmod +x "$test_file"
    fi

    # Run test with timeout
    export VPN_MONITOR_HOME=$(pwd)
    timeout 30 "./$test_file" 2>&1
    local exit_code=$?

    echo ""
    case $exit_code in
        0)
            echo "✅ PASS: $test_name"
            ((passed_tests++))
            ;;
        124)
            echo "⏱️  TIMEOUT: $test_name (30s)"
            ((failed_tests++))
            ;;
        *)
            echo "❌ FAIL: $test_name (exit code: $exit_code)"
            ((failed_tests++))
            ;;
    esac
    echo ""
}

# Run tests by category
run_category() {
    local category="$1"
    shift
    local tests=("$@")

    echo ""
    echo "========================================="
    echo "Category: $category"
    echo "========================================="
    echo ""

    for test_file in "${tests[@]}"; do
        run_test "tests/$test_file" "$test_file"
    done
}

# Main execution
echo "Starting test suite..."
echo ""

# Run core tests first
run_category "Core Functionality" "${core_tests[@]}"

# Run monitoring tests
run_category "Monitoring" "${monitoring_tests[@]}"

# Run failure handling tests
run_category "Failure Handling" "${failure_tests[@]}"

# Run selection tests
run_category "Region Selection" "${selection_tests[@]}"

# Run integration tests
run_category "Integration & System" "${integration_tests[@]}"

# Run production E2E tests (if --production flag passed)
if [[ "$*" == *"--production"* ]]; then
    echo ""
    echo "========================================="
    echo "Running Production E2E Tests"
    echo "========================================="
    echo ""
    echo "WARNING: Production tests require:"
    echo "  - ExpressVPN installed with valid credentials"
    echo "  - Systemd available"
    echo "  - Sudo access (for some tests)"
    echo ""
    for test_file in "${production_tests[@]}"; do
        run_test "tests/$test_file" "$test_file"
    done
else
    echo ""
    echo "========================================="
    echo "Production E2E Tests"
    echo "========================================="
    echo ""
    echo "Skipping production E2E tests."
    echo "Run with --production flag to enable:"
    echo "  $0 --production"
    echo ""
fi

# Summary
echo ""
echo "========================================="
echo "Test Suite Summary"
echo "========================================="
echo ""
echo "Total tests: $total_tests"
echo "✅ Passed:   $passed_tests"
echo "❌ Failed:   $failed_tests"
echo "⏱️  Skipped:  $skipped_tests"
echo ""

if [[ $failed_tests -eq 0 ]]; then
    echo "🎉 All tests passed!"
    exit 0
else
    echo "⚠️  Some tests failed. Check output above for details."
    exit 1
fi