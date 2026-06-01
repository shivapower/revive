# bin/vpn-monitor — Design

## Purpose
Main VPN monitoring daemon. Entry point for starting the monitoring system, querying status, showing events, managing suspension, and installing the systemd service.

## Key Data Structures

| Name | Type | Scope | Description |
|------|------|-------|-------------|
| `VPN_MONITOR_HOME` | string | Global | Project root directory, set before sourcing libraries |
| `SCRIPT_DIR` | string | Global | Same as VPN_MONITOR_HOME (project root) |
| `LIB_DIR` | string | Global | Path to `$VPN_MONITOR_HOME/lib` |
| `DAEMON_RUNNING` | bool | Global | Main loop control flag |
| `FOREGROUND_MODE` | bool | Global | Whether running in foreground (no fork) |
| `LOCK_FILE` | string | Global | Path to `{STATE_DIR}/vpn-monitor.lock` |
| `PID_FILE` | string | Global | Path to `{STATE_DIR}/vpn-monitor.pid` |

### Path Resolution Pattern
The main script sets `VPN_MONITOR_HOME` before sourcing libraries:
```bash
VPN_MONITOR_HOME="${VPN_MONITOR_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SCRIPT_DIR="$VPN_MONITOR_HOME"
LIB_DIR="$SCRIPT_DIR/lib"
```

Libraries use `VPN_MONITOR_HOME` if already set; otherwise fall back to auto-detection for standalone testing.

### Event Filtering (exported, consumed by `show_events`)
| Name | Type | Description |
|------|------|-------------|
| `EVENT_FILTER_TYPE` | string | Filter by event type (e.g., "VPN-STATE") |
| `EVENT_LAST` | int | Max events to show (default: 20) |
| `EVENT_SINCE` | string | Start date filter (YYYY-MM-DD) |
| `EVENT_UNTIL` | string | End date filter (YYYY-MM-DD) |
| `EVENT_FORMAT` | bool | Output as JSON if true |

## CLI Interface

```
vpn-monitor [options]
  -f, --foreground    Run in foreground (no daemonize)
  -s, --status        Show daemon status
  -t, --time          Show latest connected time period
  -v, --verbose       DEBUG log level
  --suspend           Suspend monitoring indefinitely
  --resume            Resume monitoring
  --events            Show recent events
    --type TYPE       Filter events by type
    --last N          Last N events (default: 20)
    --since DATE      Events since date
    --until DATE      Events until date
    --json            JSON output format
  --test              Run tests and exit
```

Signal handling: `SIGTERM/SIGINT` (graceful shutdown only).

## Process Responsibilities

### Daemon Process (bin/vpn-monitor) - Lifecycle and Orchestration
- Process management: start, daemonization, lock file
- Signal handling: TERM, INT (graceful shutdown)
- Monitoring control: start/stop event monitor, sync with suspension flag
- Initialization: load config, init all libraries, set up state directory
- CLI interface: status, events, install/uninstall, suspend/resume
- Main loop: checks `is_suspended()` and ensures monitoring state matches

### Event Monitor Process (lib/monitoring.sh) - VPN State and Connections
- State monitoring: watch ExpressVPN connection state (event or polling mode)
- **ALL** connection operations: initial connect, reconnect, region selection
- State change handling: process all transitions via `handle_state_change()`
- Health checking: periodic connectivity tests
- Reconnection logic: exponential backoff, check suspension during retry

**Key Design Principle:** The event monitor is the **sole owner** of VPN connection operations. The daemon manages lifecycle; the event monitor manages VPN state.

## Key Procedures

### Argument Parsing (`parse_args`)
Mutually exclusive modes handled first: `--status`, `--time`, `--test`, `--events`, `--suspend`, `--resume` — each triggers its action and exits immediately. `--events` supports chained `--type`, `--last`, `--since`, `--until`, `--json` options. Note: Service installation and uninstallation are handled by `bin/install-vpn-monitor`.

### Daemon Initialization (`initialize_daemon`)
```
initialize_daemon()
  1. init_config()                    — load configuration
  2. Set LOCK_FILE from STATE_DIR
  3. mkdir -p STATE_DIR
  4. acquire_daemon_lock()            — flock on LOCK_FILE (blocks duplicate)
  5. init_logging("vpn-monitor")
  6. init_connection()                — init ExpressVPN interface, NO connection
  7. init_regions()
  8. init_retry() — init retry logic with wait-on-failures mechanism
  9. init_monitoring()               — init state tracking, NO connection
```

**Important:** `init_monitoring()` does NOT connect to VPN. Initial connection is deferred to event monitor.

### Daemon Lifecycle
```
daemonize()
  If foreground: run_daemon() directly
  Else: start_daemon_background() &
        sleep 2, verify lock held

start_daemon_background()
  Subshell: call run_daemon()
```

### Main Loop (`run_daemon`)
```
run_daemon()
  1. log_event("DAEMON-START")
  2. create_pid_file("var/state/vpn-monitor.pid")  — write PID for systemd/tests
  3. Set up signal traps: TERM, INT
  4. DAEMON_RUNNING = true
  5. Main loop (while DAEMON_RUNNING):
       - Sync suspension: if is_suspended() → stop_monitoring()
                          else → start_monitoring()
       - Heartbeat (debug mode only, hourly)
       - sleep 30 & wait $!   — background+wait so traps fire promptly on signal
  6. cleanup_daemon()
```
Note: `sleep & wait` is used instead of foreground `sleep` because bash defers trap
execution while a foreground child is running. With `sleep 30 & wait $!`, a SIGTERM
sent to the bash process fires the trap immediately rather than after the sleep completes.

### Signal Handler (`handle_signal`)
```
handle_signal(signal)
  TERM/INT → DAEMON_RUNNING = false
```
Setting `DAEMON_RUNNING=false` causes the main loop to exit, which triggers `cleanup_daemon()`.

### Cleanup (`cleanup_daemon`)
```
cleanup_daemon()
  1. log_event("DAEMON-STOP")
  2. stop_monitoring()          — kill event monitor child process
  3. remove_pid_file()          — delete var/state/vpn-monitor.pid
  4. release_daemon_lock()      — release flock, remove lock file
  5. cleanup_logging()          — close log file handles
```

### Daemon Status
```
show_daemon_status()
  Prints daemon state (RUNNING/STOPPED), monitor state (RUNNING/STOPPED), and suspension state
  Uses is_monitor_running_external() to check monitor via process tree
```

### Event Monitor Status Check (Cross-Process)
```
is_monitor_running_external()
  1. Read daemon PID from var/state/vpn-monitor.pid
  2. Verify daemon process exists (kill -0)
  3. Use ps to find child processes with PPID=daemon_pid
  4. Count children matching "bin/vpn-monitor"
  5. Return 0 if child exists (monitor running), 1 otherwise
```
Note: This function works across process boundaries by checking the actual process tree, unlike `is_monitor_running()` which checks in-memory state within the daemon process.

### Event Display (`show_events`)
```
show_events()
  1. Find log files matching date filters (newermt / !newermt)
  2. Build grep pattern: [EVENT-{type}] or [EVENT-
  3. Collect matching lines from all log files
  4. Apply date range filtering (since/until)
  5. Limit to last N events
  6. Output:
     JSON mode: Build JSON array with timestamp, type, parsed message
     Text mode: Formatted columns "timestamp | type | message"
       VPN-STATE events: parse JSON payload for readable display
```

### Connection Time Query (`show_connection_time`)
```
show_connection_time()
  1. Check current VPN status via get_connection_state()
  2. Collect [EVENT-VPN-STATE] lines from all log files (chronological order)
  3. Find current session:
     - Walk backwards to find last "Connected" with no subsequent non-Connected
     - If found and currently connected: show current session with duration
  4. If currently connected but no log event (manual connection):
     - Show region from expressvpnctl status
     - Note: "(Connection started outside monitoring daemon)"
  5. If disconnected:
     - Find last "Connected" event
     - Find its corresponding "Disconnected" event
     - Calculate and display last completed session details
  6. Output formats:
     - Connected with daemon log:
       "Currently connected to <region>"
       "Connected since: <timestamp> (<duration>)"
     - Connected manually:
       "Currently connected to <region>"
       "(Connection started outside monitoring daemon)"
     - Disconnected with history:
       "Not connected"
       "Last connection: <region>"
       "  Started: <timestamp>"
       "  Ended: <timestamp>"
       "  Duration: <duration>"
     - No history:
       "Not connected"
       "(No connection history found)"
```

### PID File Management
```
create_pid_file(path)  → writes $$ to path (from lib/utils.sh)
remove_pid_file(path)  → deletes path if it exists (from lib/utils.sh)
```
PID file is created in `run_daemon()` and removed in `cleanup_daemon()`.

### Locking
```
acquire_daemon_lock()  → exec 200>LOCK_FILE; flock -w timeout 200 (daemon-specific)
release_daemon_lock()  → flock -u 200; rm -f LOCK_FILE (daemon-specific)
is_daemon_running() → flock -n LOCK_FILE (returns 1 if lock available, 0 if held)
is_monitor_running_external() → ps check for child process (cross-process status check)
```

Note: The daemon uses specialized lock functions that keep FD 200 open for the daemon's lifetime. The generic `acquire_lock()` and `release_lock()` functions in `lib/utils.sh` remain available for other use cases.

### Systemd Integration
Systemd service installation and removal are handled by the separate `bin/install-vpn-monitor` script:
- `install_systemd_service()`: writes `/etc/systemd/system/vpn-monitor.service` with security hardening (NoNewPrivileges), then `systemctl daemon-reload` + `enable`
- `uninstall_systemd_service()`: stops, disables, removes service file, reloads systemd
