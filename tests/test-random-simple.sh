#!/bin/bash

# Simple test for random selection

echo "=== Simple Random Selection Test ==="
echo ""

# Create a test regions file
TEST_REGIONS=$(mktemp)
cat > "$TEST_REGIONS" << 'EOF'
region-1
region-2
region-3
region-4
region-5
EOF

echo "1. Testing random number generation..."
echo "  Generating 5 random numbers between 0 and 4:"
for i in {1..5}; do
    echo $(( RANDOM % 5 ))
done

echo ""
echo "2. Testing region selection simulation..."
echo "  With 5 regions, random selection should pick any of them"
regions=("region-1" "region-2" "region-3" "region-4" "region-5")
echo "  Available regions: ${regions[*]}"

echo ""
echo "3. Simulating random selection 10 times:"
declare -A counts=()
for i in {1..10}; do
    index=$(( RANDOM % 5 ))
    selected="${regions[$index]}"
    ((counts["$selected"]++))
    echo "  Selection $i: $selected (index: $index)"
done

echo ""
echo "4. Distribution:"
for region in "${regions[@]}"; do
    count=${counts["$region"]:-0}
    echo "  $region: $count time(s)"
done

echo ""
echo "5. Testing with bash arrays..."
echo "  Array size: ${#regions[@]}"
echo "  First element: ${regions[0]}"
echo "  Last element: ${regions[4]}"

# Clean up
rm -f "$TEST_REGIONS"

echo ""
echo "=== Simple Random Test Complete ==="