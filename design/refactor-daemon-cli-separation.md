# Design Specification: Daemon / CLI Process Separation

## 1. Problem Statement

`bin/vpn-monitor` currently serves two incompatible roles: a long-running daemon process (lock management, signal handling, monitoring loop) and a short-lived user CLI (status, events, suspend/resume, time query, install/uninstall). This violates single-responsibility principle and complicates testing.

## 2. Solution

Split into two binaries:
- **vpn-monitord**: Daemon-only (lock, signals, monitoring loop)
- **vpn-monitor**: CLI-only (status, events, suspend/resume, install/uninstall)

Communication via state files only (no new IPC).

## 3. Design Decisions

**D1 — IPC: flag files only**
- Suspension: `var/state/suspension_state`
- Status: `var/state/vpn-monitor.pid` + `var/state/vpn-monitor.lock`

**D2 — Binary naming**
- `vpn-monitord` (daemon, conventional `d` suffix)
- `vpn-monitor` (CLI, keeps familiar name)

**D3 — CLI gets all user-facing commands**
- `vpn-monitord`: only `--foreground`, `--verbose`, `--help`
- `vpn-monitor`: all other commands

**D4 — Shared status functions → lib/utils.sh**
- Move `is_daemon_running` and `is_monitor_running_external` to `lib/utils.sh`

**D5 — CLI sources only necessary libraries**
- CLI: `utils.sh`, `config.sh`, `logging.sh`, `suspend.sh`, `connection.sh`
- Daemon: all libraries

## 4. Library Ownership

| Library | vpn-monitord | vpn-monitor | Notes |
|---|---|---|---|
| utils.sh | ✅ | ✅ | Gains 2 status functions |
| config.sh | ✅ | ✅ | Unchanged |
| logging.sh | ✅ | ✅ | Unchanged |
| suspend.sh | ✅ | ✅ | Unchanged |
| connection.sh | ✅ | ✅ | CLI: `get_connection_state` only |
| monitoring.sh | ✅ | ❌ | Daemon-only |
| retry.sh | ✅ | ❌ | Daemon-only |
| network.sh | ✅ | ❌ | Daemon-only |
| regions.sh | ✅ | ❌ | Daemon-only |

## 5. Function Allocation

**Daemon (vpn-monitord):**
- `initialize_daemon`, `daemonize`, `run_daemon`, `handle_signal`, `cleanup_daemon`
- `acquire_daemon_lock`, `release_daemon_lock`
- `parse_args` (daemon flags only), `main`

**Installation (install-vpn-monitor):**
- `install_systemd_service`, `uninstall_systemd_service`

**CLI (vpn-monitor):**
- `show_daemon_status`, `show_events`, `show_connection_time`
- `parse_args` (user flags), `main`
- Note: Installation/uninstallation handled by separate `bin/install-vpn-monitor` script

**Shared (lib/utils.sh):**
- `is_daemon_running` (moved from bin/vpn-monitor)
- `is_monitor_running_external` (moved from bin/vpn-monitor)

## 6. State File Contract

| File | Writer | Reader | Semantics |
|---|---|---|---|
| vpn-monitor.pid | vpn-monitord | vpn-monitor | Daemon alive iff exists AND `kill -0` succeeds |
| vpn-monitor.lock | vpn-monitord | vpn-monitor | Daemon alive iff lock contested |
| suspension_state | vpn-monitor | vpn-monitord | Suspended iff exists |

## 7. Critical Issues Fixed

1. **Service file**: `ExecStart=vpn-monitord -f` (was `vpn-monitor -f`)
2. **Tests**: Use `vpn-monitord -f` for daemon startup
3. **Tests**: Remove manual PID file writes (daemon does it)
4. **Install script**: `chmod +x` both binaries
5. **CLAUDE.md**: Update Process Responsibilities section

## 8. Files Changed

| File | Change |
|---|---|
| bin/vpn-monitor | Replace with CLI-only |
| bin/vpn-monitord | New daemon-only |
| lib/utils.sh | Add 2 status functions |
| systemd/vpn-monitor.service | ExecStart → vpn-monitord |
| bin/install-vpn-monitor | Make both executable |
| CLAUDE.md | Update Process Responsibilities |
| README.md | Update usage examples |
| design/bin-vpn-monitor.md | Update for CLI |
| design/bin-vpn-monitord.md | New daemon doc |
| tests/*.sh | Use vpn-monitord, remove PID writes |
