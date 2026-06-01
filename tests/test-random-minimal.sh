#!/bin/bash

# Minimal test to isolate the issue

echo "=== Minimal Random Selection Test ==="
echo ""

# Source libraries
source lib/config.sh
source lib/logging.sh
source lib/regions.sh

# Initialize config and logging
init_config
init_logging "$LOG_DIR" "INFO" "test-random-minimal"

echo "1. Initializing regions..."
if init_regions "$REGIONS_FILE" "$PREFERRED_FILE" "$USE_PREFERRED_ONLY" \
                "$RANDOMIZE_REGIONS" "$BLACKLIST_DURATION" "$MAX_FAILURES_PER_REGION"; then
    echo "  ✓ Regions initialized successfully"
    echo "  Total regions loaded: ${#REGIONS_LIST[@]}"
else
    echo "  ✗ Region initialization failed"
    exit 1
fi

echo ""
echo "2. Testing select_region once..."
selected=$(select_region)
echo "  Selected: $selected"

echo ""
echo "3. Testing blacklist..."
echo "  Blacklisting usa-new-york..."
blacklist_region "usa-new-york" "Test"
echo "  After blacklist"

echo ""
echo "4. Testing select_region after blacklist..."
selected2=$(select_region)
echo "  Selected: $selected2"

echo ""
echo "=== Test Complete ==="