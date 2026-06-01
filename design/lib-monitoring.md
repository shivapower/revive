# lib/monitoring.sh — Design

## Purpose
VPN connection monitoring. A single unified loop watches ExpressVPN connection state and reconnects whenever the state deviates from "Connected", using backoff, region rotation, and configurable wait on max failures.

## Key Data Structures

| Name | Type | Scope | Description |
|------|------|-------|-------------|
| `MONITOR_PID` | int | Global | PID of background monitoring process |
| `MONITOR_STATE` | enum string | Global | Current state: `stopped` or `running` |
| `MONITOR_STATE_STOPPED` | `readonly` string | Global | "stopped" |
| `MONITOR_STATE_RUNNING` | `readonly` string | Global | "running" |
| `STATE_CONNECTED` | string (fallback) | Global | "Connected" — set by connection.sh; fallback if standalone |
| `STATE_DISCONNECTED` | string (fallback) | Global | "Disconnected" — set by connection.sh; fallback if standalone |
| `STATE_UNKNOWN` | string (fallback) | Global | "unknown" — set by connection.sh; fallback if standalone |

`STATE_*` constants use `[[ -v VAR ]] || declare -g VAR="default"` to avoid
"readonly variable" errors when `connection.sh` (which declares them `readonly`)
is sourced before `monitoring.sh`.

## Monitor State Machine (2-state)

```
                 start_monitoring()
  STOPPED ─────────────────────────────▶ RUNNING
     ▲                                      │
     │         stop_monitoring()             │
     └──────────────────────────────────────┘
     
  Invalid transitions (logged as warning, rejected):
    STOPPED → STOPPED, RUNNING → RUNNING
```

Suspension is tracked separately via flag file (see lib/suspend.sh). The daemon's main loop checks `is_suspended()` and stops/starts monitoring accordingly.

## Key Procedures

### Initialization (`init_monitoring`)
```
init_monitoring()
  1. Validate ExpressVPN command exists
  2. Enable background mode if configured
  3. Return success
```

Initial connection is NOT performed here. The unified monitor loop decides when to connect based on current state.

### Monitor Lifecycle
```
start_monitoring()
  Guard: if is_suspended() → reject
  Guard: if already running → no-op
  run_event_monitor & (background)
  MONITOR_PID = $!
  set_monitor_state(RUNNING)

stop_monitoring()
  Guard: if already stopped → no-op
  kill -TERM -MONITOR_PID (process group)
  wait MONITOR_PID
  set_monitor_state(STOPPED)
```

### Unified Monitor Loop (`run_event_monitor`)
```
run_event_monitor()
  Trap INT/TERM for graceful exit
  While true:
    1. state = get_connection_state()
    
    2. If state == "Connected":
         - Log state change if transitioning to Connected
         - Wait for state change using real-time monitor:
           wait_for_state_change(MONITOR_INTERVAL)
             → Blocks on expressvpnctl monitor connectionstate
             → Returns on state change or timeout
             → Falls back to sleep if monitor fails
         - Continue watching
    
    3. If state != "Connected":
         - Check auto-reconnect condition:
           should_reconnect = (last_state != Connected AND current_state != Connected)
           Note: last_state is read BEFORE being updated below.
           When last_state == Connected, this is the first iteration after leaving
           Connected — should_reconnect is false, giving ExpressVPN one MONITOR_INTERVAL
           cycle to self-recover (e.g., Connected → Reconnecting → Connected).
         - Log state change and update last_state  ← last_state updated HERE
         - If !should_reconnect (last_state was Connected, first non-Connected iteration):
             → Sleep MONITOR_INTERVAL
             → Continue  (next iteration: last_state=non-Connected → should_reconnect=true)
         - If !AUTO_RECONNECT → return (stop monitoring)
         
         Enter reconnection loop:
         While state != "Connected":
           - If is_suspended() → return (stop monitoring)
           - If should_wait():
               handle_max_failures_recovery()
               record_wait()
           - region = select_region()  (blacklisted regions excluded)
           - If no region → sleep 30, continue
           - If connect_to_region(region) succeeds:
               record_region_success(region)
               reset_retry_state()
               break  (back to outer watch loop)
           - On failure:
               record_failure(region, "connection failed")
               record_region_failure(region)
               delay = calculate_retry_delay(region)
               sleep delay
               state = get_connection_state()
```

**Key design changes:**
- **Real-time monitoring**: Uses `wait_for_state_change()` which blocks on `expressvpnctl monitor connectionstate` for immediate state change detection (no polling delay)
- **Auto-reconnect logic**: Defers reconnection by one `MONITOR_INTERVAL` cycle after leaving `Connected`, giving ExpressVPN one cycle to self-recover (e.g., `Connected → Reconnecting → Connected`). Reconnection fires on the following iteration if still not `Connected`. Any drop from `Connected` incurs one `MONITOR_INTERVAL` delay before reconnection begins.
- **No health checks**: Removed periodic connectivity tests, trusts expressvpnctl monitor completely
- **Fallback**: If monitor stream fails, falls back to polling with sleep

### Status Reporting (`get_monitoring_status`)
```
get_monitoring_status()
  If stopped → nothing (status is displayed via daemon state in vpn-monitor -s)
  Else:
    Show PID, current state
    If Connected: show region
```
