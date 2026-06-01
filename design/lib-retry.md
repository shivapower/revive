# lib/retry.sh — Design

## Purpose
Exponential backoff retry logic, total failure tracking, and wait-on-max-failures mechanism.

## Key Data Structures

| Name | Type | Scope | Description |
|------|------|-------|-------------|
| `RETRY_ATTEMPTS` | associative array | Global | `key=region → value=attempt_count` |
| `RETRY_TIMESTAMPS` | associative array | Global | `key=region → value=last_attempt_epoch` |
| `TOTAL_FAILURES` | int | Global | Global failure counter across all regions |
| `MAX_TOTAL_FAILURES` | int | Global | Threshold to trigger wait (default: 10) |
| `MAX_FAILURES_WAIT_TIME` | int | Global | Seconds to wait when max failures reached (default: 3600) |
| `RETRY_DELAY_BASE` | int | Global | Base delay seconds (default: 5) |
| `RETRY_DELAY_MAX` | int | Global | Max delay cap (default: 300) |

### State Management

All failure counters (`TOTAL_FAILURES`, `RETRY_ATTEMPTS`, `RETRY_TIMESTAMPS`) are **in-memory only** and are initialized to zero/reset on daemon start. This aligns with Requirements 6 and the design principle of "fresh start on daemon restart".

**Note:** No state file persistence for failure counters - they reset automatically when the daemon restarts.

## Key Procedures

### Initialization (`init_retry`)
```
init_retry(state_dir, max_total, max_failures_wait_time, delay_base, delay_max)
  1. Set all globals
  2. validate_directory(STATE_DIR)
  3. Initialize counters to zero (in-memory only)
  4. Initialize empty associative arrays for retry attempts and timestamps
```

### Attempt/Failure/Success Recording
```
record_attempt(region)
  RETRY_ATTEMPTS[region]++, record timestamp

record_failure(region, error) → return_code
  1. TOTAL_FAILURES++
  2. RETRY_ATTEMPTS[region]++, record timestamp
  3. Log ERROR with region, total failures, region attempts
  4. If should_wait() → return 2 (wait signal)
     Else → return 0

record_success(region)
  1. Reset RETRY_ATTEMPTS[region] = 0
  2. Clear RETRY_TIMESTAMPS[region]
  3. Reset TOTAL_FAILURES = 0
```

### Backoff Calculation (`calculate_retry_delay`)
```
calculate_retry_delay(region) → delay_seconds
  attempts = RETRY_ATTEMPTS[region] or 1
  delay = RETRY_DELAY_BASE * 2^(attempts-1)
  jitter = delay / 5, add ±20% random
  Cap at RETRY_DELAY_MAX
  Floor at RETRY_DELAY_BASE
```

### Wait Logic
```
should_wait() → 0/1
  If TOTAL_FAILURES ≥ MAX_TOTAL_FAILURES → return 0
  Else → return 1

record_wait()
  TOTAL_FAILURES = 0
  Clear all RETRY_ATTEMPTS and RETRY_TIMESTAMPS
```

### Max Failures Recovery

The `should_wait()` function is called from `lib/monitoring.sh` when the total failure threshold is reached. The monitoring module is responsible for invoking recovery actions.

```
From lib/monitoring.sh:
  if should_wait; then
      handle_max_failures_recovery()
      record_wait()
  fi
```

The `handle_max_failures_recovery()` function is defined in `lib/network.sh` and provides:
- `sleep` action: Wait `MAX_FAILURES_WAIT_TIME` seconds
- `reset` action: Reset network adapters (requires sudo)
- `both` action: Wait and reset network adapters

Configuration keys used:
- `MAX_FAILURES_ACTION`: Controls recovery action ("sleep", "reset", "both")
- `NETWORK_RESET_ENABLED`: Whether network reset is allowed (default: true)

### Maintenance
- `reset_retry_state()`: zeroes all in-memory counters
