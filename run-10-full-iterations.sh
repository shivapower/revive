#!/bin/bash

# Run full test suite 10 times with fixes

TIMESTAMP=$(date +%Y%m%d-%H%M%S)
RESULTS_DIR="/home/gong/revive/test-results-$TIMESTAMP"
mkdir -p "$RESULTS_DIR"

echo "========================================="
echo "Running Full Test Suite 10 Times"
echo "Results directory: $RESULTS_DIR"
echo "========================================="
echo ""

TOTAL_PASS=0
TOTAL_FAIL=0

for i in {1..10}; do
    echo ""
    echo "Iteration $i/10:"
    echo "-----------------------------------------"

    # Clean state before each test
    rm -f /home/gong/revive/var/state/total_failures
    rm -f /home/gong/revive/var/state/retry_state
    rm -f /home/gong/revive/var/state/last_restart

    # Run full test suite
    ./tests/run-all-tests.sh 2>&1 | tee "$RESULTS_DIR/iteration-$i.txt"
    exit_code=${PIPESTATUS[0]}

    # Extract summary from output
    # Look for lines like "Total tests: X", "✅ Passed:   Y", "❌ Failed:   Z"
    total_tests=$(grep -E "Total tests: [0-9]+" "$RESULTS_DIR/iteration-$i.txt" | tail -1 | grep -oE '[0-9]+')
    passed_tests=$(grep -E "✅ Passed: +[0-9]+" "$RESULTS_DIR/iteration-$i.txt" | tail -1 | grep -oE '[0-9]+')
    failed_tests=$(grep -E "❌ Failed: +[0-9]+" "$RESULTS_DIR/iteration-$i.txt" | tail -1 | grep -oE '[0-9]+')

    # If extraction failed, use exit code
    if [[ -z "$failed_tests" ]]; then
        if [[ $exit_code -eq 0 ]]; then
            failed_tests=0
        else
            failed_tests=1
        fi
    fi

    if [[ $failed_tests -eq 0 ]]; then
        echo "✅ All tests passed"
        ((TOTAL_PASS++))
    else
        echo "❌ $failed_tests test(s) failed"
        ((TOTAL_FAIL++))

        # Attempt to fix issues
        echo "Attempting to fix issues..."
        ./fix-issues.sh $i 2>&1 | tee "$RESULTS_DIR/fix-$i.log"
    fi

    # Brief pause
    sleep 1
done

echo ""
echo "========================================="
echo "Final Results - 10 Iterations"
echo "========================================="
echo ""
echo "Passed iterations: $TOTAL_PASS"
echo "Failed iterations: $TOTAL_FAIL"
echo "Success rate: $((TOTAL_PASS * 10))%"
echo ""
if [[ $TOTAL_FAIL -eq 0 ]]; then
    echo "🎉 All 10 iterations passed consistently!"
    exit 0
else
    echo "⚠️  $TOTAL_FAIL iteration(s) failed"
    exit 1
fi