#!/bin/bash

# Run tests 10 times to verify consistency

echo "========================================="
echo "Running Tests 10 Times - Consistency Check"
echo "========================================="
echo ""

cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1

passed=0
failed=0

for i in {1..10}; do
    echo ""
    echo "Iteration $i/10:"
    echo "-----------------------------------------"

    # Clean state before each test
    rm -f /home/gong/revive/var/state/total_failures
    rm -f /home/gong/revive/var/state/retry_state
    rm -f /home/gong/revive/var/state/last_restart

    ./tests/run-quick-tests.sh > /tmp/test-run-$i.txt 2>&1
    exit_code=$?

    if [[ $exit_code -eq 0 ]]; then
        echo "✅ PASSED"
        ((passed++))
    else
        echo "❌ FAILED"
        ((failed++))
        echo "Last few lines of output:"
        tail -20 /tmp/test-run-$i.txt
    fi

    # Brief pause
    sleep 1
done

echo ""
echo "========================================="
echo "Final Results - 10 Iterations"
echo "========================================="
echo ""
echo "Passed: $passed"
echo "Failed: $failed"
echo "Success rate: $((passed * 10))%"

if [[ $failed -eq 0 ]]; then
    echo ""
    echo "🎉 All 10 iterations passed consistently!"
    exit 0
else
    echo ""
    echo "⚠️  $failed iteration(s) failed"
    exit 1
fi