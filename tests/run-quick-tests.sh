#!/bin/bash

# Quick test runner - runs essential tests

echo "========================================="
echo "VPN Monitor Quick Tests"
echo "========================================="
echo ""

cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1

# Essential tests only
declare -a quick_tests=(
    "tests/test-config.sh"
    "tests/test-logging-simple.sh"
    "tests/test-utils.sh"
    "tests/test-connection-simple.sh"
    "tests/test-retry.sh"
    "tests/test-regions.sh"
)

total=0
passed=0

for test_file in "${quick_tests[@]}"; do
    ((total++))

    test_name=$(basename "$test_file")
    echo "Running: $test_name"
    echo "-----------------------------------------"

    if [[ ! -x "$test_file" ]]; then
        chmod +x "$test_file"
    fi

    # Run test
    "./$test_file" 2>&1
    exit_code=$?

    echo ""
    if [[ $exit_code -eq 0 ]]; then
        echo "✅ PASS: $test_name"
        ((passed++))
    else
        echo "❌ FAIL: $test_name"
    fi
    echo ""
done

echo "========================================="
echo "Quick Test Summary"
echo "========================================="
echo ""
echo "Tests run: $total"
echo "Passed:    $passed"
echo "Failed:    $((total - passed))"
echo ""

if [[ $passed -eq $total ]]; then
    echo "🎉 All quick tests passed!"
    exit 0
else
    echo "⚠️  Some tests failed."
    exit 1
fi