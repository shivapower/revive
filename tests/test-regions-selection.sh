#!/bin/bash

# Test region selection directly

echo "=== Region Selection Direct Test ==="
echo ""

# Source just the regions library
source lib/regions.sh

echo "1. Testing with mock data..."
# Set up test data
REGIONS_LIST=("us-ny" "us-la" "uk-ln" "de-ff" "jp-tk")
PREFERRED_REGIONS=("us-ny" "uk-ln")
BLACKLISTED_REGIONS=()
USE_PREFERRED_ONLY="false"
RANDOMIZE_REGIONS="true"

echo "  Regions: ${REGIONS_LIST[*]}"
echo "  Preferred: ${PREFERRED_REGIONS[*]}"
echo "  Use preferred only: $USE_PREFERRED_ONLY"
echo "  Randomize: $RANDOMIZE_REGIONS"

echo ""
echo "2. Testing get_available_regions..."
available=($(get_available_regions))
echo "  Available regions: ${available[*]}"
echo "  Count: ${#available[@]}"

echo ""
echo "3. Testing get_available_preferred_regions..."
pref_available=($(get_available_preferred_regions))
echo "  Available preferred: ${pref_available[*]}"
echo "  Count: ${#pref_available[@]}"

echo ""
echo "4. Testing select_region with randomize=true..."
RANDOMIZE_REGIONS="true"
echo "  Running 5 selections:"
for i in {1..5}; do
    region=$(select_region)
    echo "    Selection $i: $region"
done

echo ""
echo "5. Testing select_region with randomize=false..."
RANDOMIZE_REGIONS="false"
echo "  Running 5 selections:"
for i in {1..5}; do
    region=$(select_region)
    echo "    Selection $i: $region"
done

echo ""
echo "6. Testing with blacklisted region..."
blacklist_region "us-ny" "Test"
available=($(get_available_regions))
echo "  After blacklisting us-ny:"
echo "  Available regions: ${available[*]}"
echo "  Count: ${#available[@]}"

region=$(select_region)
echo "  Selected region: $region"

echo ""
echo "7. Testing with USE_PREFERRED_ONLY=true..."
USE_PREFERRED_ONLY="true"
region=$(select_region)
echo "  Selected with preferred only: $region"

echo ""
echo "=== Region Selection Test Complete ==="