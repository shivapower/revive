# lib/regions.sh — Design

## Purpose
VPN region management: loading region lists, preferred-region filtering, random/sequential selection, blacklisting with time-based expiry, failure tracking per region.

## Key Data Structures

| Name | Type | Scope | Description |
|------|------|-------|-------------|
| `REGIONS_LIST` | indexed array | Global | All available regions loaded from file |
| `PREFERRED_REGIONS` | indexed array | Global | Subset of regions from preferred.list |
| `BLACKLISTED_REGIONS` | associative array | Global | `key=region → value=blacklist_start_timestamp` |
| `REGION_FAILURES` | associative array | Global | `key=region → value=consecutive_failure_count` |
| `STATE_DIR` | string | Global | State directory path (required, set by daemon) |
| `REGIONS_FILE` | string | Global | Path to regions.list |
| `PREFERRED_FILE` | string | Global | Path to preferred.list |
| `USE_PREFERRED_ONLY` | bool | Global | If true, only select from preferred list |
| `RANDOMIZE_REGIONS` | bool | Global | If true, random select; else sequential (first available) |
| `BLACKLIST_DURATION` | int | Global | Seconds before blacklist expires (default: 3600) |
| `MAX_FAILURES_PER_REGION` | int | Global | Failures before blacklisting (default: 3) |

## Key Procedures

### Initialization (`init_regions`)
```
init_regions(regions_file, preferred_file, use_preferred_only, randomize, blacklist_dur, max_failures)
  1. Set all globals from parameters
  2. load_regions() → populate REGIONS_LIST
  3. If PREFERRED_FILE exists → load_preferred_regions()
```

### Loading (`load_regions`, `load_preferred_regions`)
```
load_regions()
  Read REGIONS_FILE line-by-line
  Skip comments (#) and empty lines
  Trim whitespace, append to REGIONS_LIST

load_preferred_regions()
  Same parsing as load_regions
  Only adds lines that also exist in REGIONS_LIST (validates membership)
```

### Selection Algorithm (`select_region`)
```
select_region() → region_string
  1. Determine candidate pool:
     If USE_PREFERRED_ONLY && PREFERRED_REGIONS not empty:
       candidates = get_available_preferred_regions()
     Else:
       candidates = get_available_regions()  [excludes blacklisted]
  2. If candidates empty → return error
  3. If RANDOMIZE_REGIONS:
       index = RANDOM % len(candidates)
     Else:
       index = 0  (first available, round-robin)
  4. Return candidates[index]
```

### Blacklist Management
```
is_region_blacklisted(region) → 0/1
  If region in BLACKLISTED_REGIONS:
    elapsed = now - blacklist_time
    If elapsed ≥ BLACKLIST_DURATION → auto-whitelist, return 1
    Else → return 0 (still blacklisted)

blacklist_region(region, reason)
  BLACKLISTED_REGIONS[region] = current_time
  Log with failure count

whitelist_region(region)
  unset BLACKLISTED_REGIONS[region]
```

### Failure Tracking
```
record_region_failure(region) → 0/1
  1. Increment REGION_FAILURES[region]
  2. If count ≥ MAX_FAILURES_PER_REGION:
       blacklist_region(), reset count to 0, return 1
     Else → return 0

record_region_success(region)
  Reset REGION_FAILURES[region] = 0
  Auto-whitelist if blacklisted
```

### Availability Filtering
```
get_available_regions() → space-delimited region list
  For each region in REGIONS_LIST: add if not blacklisted

get_available_preferred_regions() → space-delimited region list
  For each region in PREFERRED_REGIONS: add if not blacklisted
```

### Maintenance
- `cleanup_blacklists()`: iterates all blacklisted entries, calls `is_region_blacklisted` to auto-expire
- `get_region_stats()`: prints total/preferred/blacklisted/available counts plus failure details
- `get_blacklisted_regions()`: lists blacklisted regions with remaining time

### Persistence
- `save_regions_to_file(path)`: writes REGIONS_LIST with header and timestamped backup
- `save_preferred_to_file(path)`: writes PREFERRED_REGIONS with header and backup

### List Modification
- `add_region(region, is_preferred)`: appends to REGIONS_LIST, optionally to PREFERRED_REGIONS (no duplicates)
- `remove_region(region)`: removes from all lists and tracking structures (immutable pattern: builds new arrays)
