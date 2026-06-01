# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is a bash-based VPN monitoring system for ExpressVPN that provides 24/7 real-time monitoring with automatic reconnection when connections drop. The system uses a modular architecture with separate library modules for different concerns.

The system monitors ExpressVPN connection state and automatically reconnects when disconnected, using random region selection from a configured list. All operations are logged with daily rotation.

## Common Development Commands

### Running the System
```bash
# Start monitoring daemon in foreground (for debugging)
./bin/vpn-monitord -f

# Start daemon with verbose logging
./bin/vpn-monitord -f -v

# Run as background daemon (use systemd or nohup)
nohup ./bin/vpn-monitord -f &

# Check daemon status
./bin/vpn-monitor -s

# Show connection time (current or last completed session)
./bin/vpn-monitor -t

# Suspend monitoring
./bin/vpn-monitor --suspend

# Resume monitoring
./bin/vpn-monitor --resume

# Show recent events
./bin/vpn-monitor --events
```

### Testing
```bash
# Run all tests
./tests/run-all-tests.sh

# Run quick tests only
./tests/run-quick-tests.sh

# Run individual test
./tests/test-config.sh
./tests/test-connection.sh
./tests/test-monitoring-simulation.sh
./tests/test-suspend-basic.sh
./tests/test-auto-reconnect-mock.sh
./tests/test-systemd-lifecycle.sh
```

### Systemd Service
```bash
# Install as systemd service (requires root)
sudo ./bin/install-vpn-monitor --install

# Start service
sudo systemctl start vpn-monitor

# Check service status
sudo systemctl status vpn-monitor

# View service logs
sudo journalctl -u vpn-monitor -f

# Stop service
sudo systemctl stop vpn-monitor

# Restart service
sudo systemctl restart vpn-monitor

# Enable auto-start on boot
sudo systemctl enable vpn-monitor
```

### Log Management
```bash
# Rotate logs
./bin/rotate-logs --rotate

# Clean up old logs (keep last N days)
./bin/rotate-logs --cleanup --days 7

# Show log statistics
./bin/rotate-logs --stats

# List all log files
./bin/rotate-logs --list
```

### Installation
```bash
# Full installation (config, permissions, service)
./bin/install-vpn-monitor --install

# Minimal installation (scripts only)
./bin/install-vpn-monitor --install minimal

# Service-only installation
./bin/install-vpn-monitor --install service

# Uninstall system
./bin/install-vpn-monitor --uninstall

# Test installation
./bin/install-vpn-monitor --test
```

## Architecture

### Modular Library System
The codebase is organized into modular libraries in `lib/`:

- **lib/constants.sh** - Shared VPN state constants used across modules
- **lib/config.sh** - Configuration loading, validation, and runtime management
- **lib/utils.sh** - Core utility functions (logging output, file operations, validation)
- **lib/logging.sh** - Structured logging system with levels (DEBUG, INFO, WARN, ERROR)
- **lib/connection.sh** - ExpressVPN CLI interface and connection management
- **lib/regions.sh** - VPN region selection, blacklisting, and failure tracking
- **lib/retry.sh** - Exponential backoff retry logic and failure thresholds
- **lib/network.sh** - Network adapter reset and recovery operations
- **lib/monitoring.sh** - State machine for monitoring connection changes
- **lib/suspend.sh** - Manual suspension management (indefinite suspension)

### Connection State Machine
The event monitor uses a simple binary distinction: the VPN is either `Connected` or it is not. Any state other than `Connected` triggers reconnection. There is no per-state dispatch or transition table.

### Monitoring Mode
A single unified loop (`run_event_monitor`) watches the connection state using real-time event monitoring via `expressvpnctl monitor connectionstate`. When connected, the system uses `wait_for_state_change()` which blocks until a state change occurs (with timeout for periodic suspension checks). If the monitor stream fails, it falls back to polling at `MONITOR_INTERVAL` seconds.

**Auto-reconnect logic**: When a non-Connected state is first detected after being Connected, the monitor waits one `MONITOR_INTERVAL` cycle before triggering reconnection. This gives ExpressVPN one cycle to self-recover (e.g., `Connected → Reconnecting → Connected`). If the state is still not `Connected` on the next iteration, reconnection fires immediately. Any drop from `Connected` therefore incurs one `MONITOR_INTERVAL` delay before reconnection begins.

### State Persistence
Runtime state is stored in `var/state/`:
- `vpn-monitor.pid` - Daemon process ID (written on start, removed on shutdown)
- `vpn-monitor.lock` - Daemon lock file (flock-based mutual exclusion)
- `suspension_state` - Suspension flag file

**Note:** Failure counters (`TOTAL_FAILURES`, `RETRY_ATTEMPTS`) are in-memory only and reset to zero on daemon start. They are NOT persisted to disk.

## Key Design Patterns

### Configuration Management
Configuration is loaded from `etc/vpn-monitor.conf` with defaults defined in `CONFIG_DEFAULTS` associative array. Runtime configuration changes use `set_config()` and persist to state files.

### Region Selection Algorithm
1. Check `USE_PREFERRED_ONLY` - if true, only use regions from `etc/preferred.list`
2. Filter out blacklisted regions (temporary exclusion after failures)
3. If `RANDOMIZE_REGIONS=true`, select randomly; otherwise use sequential/round-robin
4. Track failures per region and blacklist after `MAX_FAILURES_PER_REGION`

### Retry Logic with Exponential Backoff
- Base delay: `RETRY_DELAY_BASE` seconds
- Exponential: `base * 2^(attempts-1)`
- Jitter: ±20% random variation
- Capped at: `RETRY_DELAY_MAX` seconds
- When `MAX_TOTAL_FAILURES` reached: `handle_max_failures_recovery()` is called
  - Sleeps `MAX_FAILURES_WAIT_TIME` seconds if action is "sleep" or "both"
  - Resets network adapters if action is "reset" or "both" (requires sudo)
  - Counters reset via `record_wait()` after recovery completes

### Retry Logic with Exponential Backoff

### Main Configuration: `etc/vpn-monitor.conf`
Key settings include:
- `MONITOR_INTERVAL` - Polling interval in seconds (event mode preferred)
- `MAX_FAILURES_PER_REGION` - Blacklist region after N failures
- `MAX_TOTAL_FAILURES` - Max total failures before triggering recovery
- `MAX_FAILURES_WAIT_TIME` - Seconds to wait when max failures reached
- `MAX_FAILURES_ACTION` - Recovery action: sleep, reset, or both
- `NETWORK_RESET_ENABLED` - Enable network adapter reset on recovery
- `REGIONS_FILE` - Path to regions list
- `LOG_LEVEL` - DEBUG, INFO, WARN, ERROR

### Regions List: `etc/regions.list`
Format: One region per line (e.g., `us-new-york-1`)
Get actual regions: `expressvpnctl get regions`

### Preferred Regions: `etc/preferred.list` (optional)
Subset of regions to prefer over others

## Important Implementation Details

### Monitor State Machine
The monitoring system uses a simplified state model with two mutually exclusive states:
- `MONITOR_STATE_STOPPED` - Monitor not active (includes both manual stop and suspension)
- `MONITOR_STATE_RUNNING` - Event monitor actively monitoring

**Key Design Principle:** The suspension flag file (`var/state/suspension_state`) is the single source of truth for suspension state. The monitor state machine only tracks whether the event monitor is actively running.

**State Transitions:**
- `STOPPED → RUNNING` via `start_monitoring()` (only if not suspended)
- `RUNNING → STOPPED` via `stop_monitoring()` or `suspend_monitoring()`

**Suspension Handling:**
- When suspended: `MONITOR_STATE=STOPPED` AND suspension flag file exists
- When stopped (not suspended): `MONITOR_STATE=STOPPED` AND no suspension flag file
- When running: `MONITOR_STATE=RUNNING` AND no suspension flag file

**Event Monitor Control:**
- Event monitor runs ONLY when `MONITOR_STATE=RUNNING`
- When suspended, the flag file prevents the daemon from starting monitoring
- All VPN connection operations go through event monitor state changes

### Process Responsibilities

The VPN monitoring system uses two separate binaries with clear separation of concerns:

**Daemon Process** (`bin/vpn-monitord`) - Long-Running Background Process
- Process lifecycle: starts directly and runs forever until shutdown signal
- Lock acquisition: immediately acquires lock to prevent duplicate instances
- PID file: writes `var/state/vpn-monitor.pid` on start, removes on cleanup
- Signal handling: TERM, INT (graceful shutdown via `DAEMON_RUNNING=false`)
- Monitoring control: start/stop event monitor, sync with suspension flag
- Initialization: load config, init all libraries, set up state directory
- Main loop: checks `is_suspended()` and ensures monitoring state matches
- Main loop sleep: uses `sleep N & wait $!` so traps fire promptly on signal delivery
- Idempotent behavior: returns success if daemon already running (manual starts)
- CLI interface: only `--foreground`, `--verbose`, `--help`

**CLI Process** (`bin/vpn-monitor`) - Short-Lived User Commands
- Status display: `--status` shows daemon and monitor state
- Event display: `--events` shows recent VPN events from logs
- Connection time: `--time` shows current or last connection duration
- Suspend/resume: `--suspend` and `--resume` control monitoring via flag file
- Service management: Use `bin/install-vpn-monitor --install` and `--uninstall` for systemd service
- Communication: reads/writes state files only (no socket/signal IPC)
- Libraries: sources only utils.sh, config.sh, logging.sh, suspend.sh, constants.sh

**Event Monitor** (`lib/monitoring.sh`) - VPN State and Connections
- Single unified loop (`run_event_monitor`): watches connection state, triggers reconnection whenever not `Connected`
- **ALL** connection operations: initial connect, reconnect, region selection
- Reconnection: select region, attempt connect, backoff on failure, blacklist region after retry limit, wait after max total failures

**Key Design Principles:**
- Two-binary architecture: daemon runs forever, CLI is short-lived
- The event monitor is the **sole owner** of VPN connection operations
- systemd Type=simple compatible: main process stays running
- Manual starts: use `nohup` or run under systemd for background execution
- State file IPC: daemon and CLI communicate via `var/state/` files only

### Suspension Feature
The monitoring daemon supports manual suspension via CLI:
- Use `--suspend` to pause monitoring
- Use `--resume` to resume monitoring
- Consecutive suspend operations are idempotent (no error, just informational log)
- Consecutive resume operations fail with warning if not suspended
- Suspension state is persisted in `var/state/suspension_state` (simple flag file)

### Locking Mechanism
Uses `flock` on `var/state/vpn-monitor.lock` to prevent multiple instances. The lock is acquired immediately in the main process when daemon starts via `acquire_daemon_lock()`, and held until shutdown via `release_daemon_lock()`. Timeout: `LOCK_TIMEOUT` seconds.

The daemon uses specialized lock functions (`acquire_daemon_lock()`, `release_daemon_lock()`) that keep FD 200 open for the daemon's lifetime. Generic lock functions (`acquire_lock()`, `release_lock()`) in `lib/utils.sh` remain available for other use cases.

**Idempotent Behavior:**
- When running manually: If daemon is already running, returns success (exit 0)
- When running under systemd: If daemon is already running, returns error (exit 1) to prevent systemd restart loop

### Log Rotation
Logs are rotated daily with filename format: `script-name-YYYY-MM-DD.log`. Current log symlinked to `script-name.log`. Retention: `LOG_RETENTION_DAYS` days.

### ExpressVPN Background Mode
The system enables ExpressVPN's background mode (`expressvpnctl background enable`) for reliable state monitoring.

## Testing Strategy

Tests are organized by category in `tests/`:
- **Core functionality**: config, logging, utils, connection, regions
- **Monitoring**: state simulation, auto-reconnect
- **Suspend/Resume**: basic suspension, monitoring during suspension, CLI integration
- **Failure handling**: retry logic, wait threshold, recovery actions
- **Region selection**: randomization, distribution

### Running Tests
```bash
# Run all tests (includes timeout and categorization)
./tests/run-all-tests.sh

# Run essential tests only (quick verification)
./tests/run-quick-tests.sh

# Run individual test
./tests/test-config.sh
./tests/test-connection.sh
./tests/test-monitoring-simulation.sh
```

All tests are bash scripts that exit 0 on success, non-zero on failure. The `run-all-tests.sh` runner includes 30-second timeouts per test and categorizes results.

## Systemd Integration

The service file at `systemd/vpn-monitor.service` includes:
- Security hardening (NoNewPrivileges, ProtectSystem, etc.)
- Resource limits (100M memory, 50% CPU)
- Automatic restart on failure
- Proper dependency ordering (After=network.target)

Service runs as user `gong` with working directory `/home/gong/revive`.

## Code Quality Standards

### File Size Limits
- **Maximum 1500 lines per file** - Split files exceeding this limit
- **Maximum 100 lines per function** - Extract to smaller, focused functions (includes comments)
- Use `wc -l lib/*.sh bin/*.sh` to verify compliance

### Global Variable Declarations (CRITICAL)

When declaring module-level globals at file scope (outside functions), always preserve caller-set values using `${VAR:-default}`. Never use bare literal assignments — they unconditionally overwrite variables the caller may have set before sourcing the library.

```bash
# WRONG — clobbers caller's value when sourced
declare STATE_DIR=""
declare MAX_TOTAL_FAILURES=10
declare NETWORK_RESET_ENABLED=true
declare -A RETRY_ATTEMPTS=()

# CORRECT — preserves caller's value, provides default when unset
declare STATE_DIR="${STATE_DIR:-}"
declare MAX_TOTAL_FAILURES="${MAX_TOTAL_FAILURES:-10}"
declare NETWORK_RESET_ENABLED="${NETWORK_RESET_ENABLED:-true}"
declare -A RETRY_ATTEMPTS
```

For arrays: omit `=()` to avoid resetting an existing array. Bare `declare -A ARR` declares the type without clearing contents.

For variables that may already be `readonly` (declared by another library sourced earlier), use the `-v` test to skip redeclaration:
```bash
[[ -v STATE_CONNECTED ]] || declare -g STATE_CONNECTED="Connected"
```
This avoids "declare: readonly variable" errors when a library provides fallback defaults for constants that another module has already declared as `readonly`.

### State Management
- Use enum-like constants for states (`readonly STATE_VALUE="value"`)
- Single source of truth - avoid orthogonal boolean flags
- State transitions must be explicit and validated
- Document all possible state transitions

### Function Organization
- Keep functions focused on single responsibility
- Prefer early returns over deep nesting
- Use descriptive names with clear intent
- Document complex logic with inline comments

## Path Resolution

### VPN_MONITOR_HOME
The project root directory is determined by the `VPN_MONITOR_HOME` variable:

1. **Main script (bin/vpn-monitor)**: Sets `VPN_MONITOR_HOME` to the parent directory of `bin/`
2. **Libraries**: Use `VPN_MONITOR_HOME` if already set by the caller; otherwise fallback to auto-detection
3. **Override**: Can be set via environment variable for custom installations

**Important**: The main script sets `VPN_MONITOR_HOME` before sourcing libraries, ensuring consistent path resolution regardless of the working directory.

### Configuration File Path Resolution
The config file supports both absolute and relative paths:
- **Absolute paths** (`/home/user/revive/logs`): Used as-is
- **Relative paths** (`logs`, `var/state`): Resolved relative to `VPN_MONITOR_HOME`

This allows the config file to be portable - if the project is moved, relative paths still work correctly without editing the config.

### State Directory Location
All runtime state is stored in `$VPN_MONITOR_HOME/var/state/`. This includes:
- `vpn-monitor.lock` - Daemon lock file
- `vpn-monitor.pid` - Daemon process ID
- `suspension_state` - Suspension flag file
- `total_failures` - Global failure counter
- `retry_state` - Per-region retry counts

## Cross-Reference Consistency (MANDATORY)

**Any change to the codebase MUST keep all of the following in sync.** Inconsistencies are treated as bugs — they cause runtime failures (dead knobs, missing init calls, name mismatches) just like logic errors.

### Files that must stay consistent

| Layer | Files |
|-------|-------|
| **Source code** | `bin/vpn-monitor`, `bin/install-vpn-monitor`, `lib/*.sh` |
| **Configuration** | `etc/vpn-monitor.conf`, `lib/config.sh` (CONFIG_DEFAULTS array) |
| **Installation** | `bin/install-vpn-monitor` (service file template, config template) |
| **Tests** | `tests/*.sh` |
| **Documentation** | `CLAUDE.md`, `README.md`, `design/*.md` |

### Consistency rules

1. **Config variables**: Every config variable must exist in all three places — `CONFIG_DEFAULTS` array, config file, and be actually read by runtime code. If a variable is defined but never read, it's dead — remove it or implement it. If a variable is read but not in defaults, add it.

2. **Variable names**: Config keys, global `declare` statements, and code references must use the **identical name**. No `CONNECT_TIMEOUT` in config vs `CONNECTION_TIMEOUT` in code.

3. **Function calls**: Every `init_*()` function must be called from `initialize_daemon()` in `bin/vpn-monitor`. Adding a new module means adding the init call.

4. **Install templates**: The config template and service file template in `bin/install-vpn-monitor` must match the shipped config and service file. New config keys added to defaults or the config file must also appear in the template.

5. **Design docs**: When a feature, variable, or behavior changes, update its design doc in `design/`. When a variable is renamed or removed, update all design docs that reference it.

6. **CLAUDE.md**: After any architectural change, verify CLAUDE.md still accurately describes process responsibilities, state management, config keys, and CLI flags.

### Pre-commit audit checklist

Before committing any change, verify:

- [ ] No config variable defined in `CONFIG_DEFAULTS` is missing from the config file or install template
- [ ] No config variable in the config file is missing from `CONFIG_DEFAULTS`
- [ ] Every config variable in `CONFIG_DEFAULTS` is read by at least one runtime code file
- [ ] Variable names match exactly between config defaults, config file, library `declare` statements, and runtime usage
- [ ] No two files define conflicting fallback defaults for the same variable
- [ ] Every `init_*()` function in `lib/` is called from `initialize_daemon()`
- [ ] `bin/install-vpn-monitor` service template and config template reflect current state
- [ ] Design docs updated for any changed variable, function, or behavior
- [ ] CLAUDE.md updated for any architectural change
- [ ] `README.md` updated if user-facing behavior changed
- [ ] Tests still pass

## Development Notes

- All library files use `#!/bin/bash` shebang and require Bash 4.0+ for associative arrays
- Global variables in libraries use `declare -g` for clarity
- Functions use `local` for variables unless explicitly global
- Strict mode (`set -o errexit -o pipefail`) is set in bin/vpn-monitor; library files do not enable strict mode globally to avoid affecting the caller
- All external commands are wrapped with timeout to prevent hanging
- State files are written atomically and validated on load
- **Config file paths**: Use relative paths (e.g., `logs`, `var/state`) for portability; these are resolved relative to `VPN_MONITOR_HOME` at load time
