#!/bin/bash

# Simple test to check region loading

source lib/config.sh
source lib/logging.sh
source lib/regions.sh

# Initialize config
init_config

# Initialize logging
init_logging "$LOG_DIR" "$LOG_LEVEL" "test-regions"

# Initialize regions
echo "Initializing regions with file: $REGIONS_FILE"
if init_regions "$REGIONS_FILE" "$PREFERRED_FILE" "$USE_PREFERRED_ONLY" \
                "$RANDOMIZE_REGIONS" "$BLACKLIST_DURATION" "$MAX_FAILURES_PER_REGION"; then
    echo "Region initialization successful"
else
    echo "Region initialization failed"
    exit 1
fi

# Check loaded regions
echo ""
echo "Total regions loaded: ${#REGIONS_LIST[@]}"
echo "Regions:"
for region in "${REGIONS_LIST[@]}"; do
    echo "  - $region"
done

# Check available regions
available=$(get_available_regions)
available_array=($available)
echo ""
echo "Available regions (not blacklisted): ${#available_array[@]}"
for region in "${available_array[@]}"; do
    echo "  - $region"
done

# Check if any regions are blacklisted
echo ""
echo "Blacklisted regions:"
for region in "${!BLACKLISTED_REGIONS[@]}"; do
    echo "  - $region (since: ${BLACKLISTED_REGIONS[$region]})"
done
