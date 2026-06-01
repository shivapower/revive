# Integration Test Design

## Purpose

Integration tests validate that multiple modules work together correctly, exercising real cross-module data flow, state transitions, and system boundaries. Unlike unit tests that isolate single functions, integration tests verify the contracts between components.

## Test Categories and Integration Matrix

### Component Integration Map

| Test | config | logging | connection | regions | retry | network | monitoring | suspend | utils | Real sudo | Real daemon | Real net ifaces |
|------|--------|---------|------------|---------|-------|---------|------------|---------|-------|-----------|-------------|-----------------|
| test-suspend-basic | - | X | - | - | - | - | - | X | - | - | - | - |
| test-suspend-monitoring | X | X | - | - | - | - | X | X | - | - | - | - |
| test-suspend-cli | - | - | - | - | - | - | - | X | - | - | - | - |
| test-integration-suspend-resume | X | X | X | X | X | - | X | X | X | - | optional | - |
| test-suspend-resume | - | - | - | - | - | - | X | X | - | - | X | - |
| test-monitoring-simulation | X | X | X | - | - | - | X | - | - | - | simulated | - |
| test-monitoring-auto-reconnect | X | X | X | - | - | - | X | - | - | - | - | - |
| test-retry | X | X | - | - | X | - | - | - | - | - | - | - |
| test-failure-threshold | X | X | - | - | X | - | - | - | - | - | - | - |
| test-max-failures-recovery | X | X | - | - | X | X | - | - | X | optional | - | X |
| test-network | - | X | - | - | X | X | - | - | X | optional | - | X |
| test-sudoers-validation | - | X | - | - | - | X | - | - | X | X | - | X |
| test-real-recovery | X | X | X | X | X | X | X | - | X | X | optional | - |
| test-install | X | - | - | - | - | - | - | - | - | - | - | - |

### Test Environment Tiers

| Tier | Description | Tests |
|------|-------------|-------|
| **T1 - Pure library** | Sources libraries only, no external processes | test-suspend-basic, test-suspend-monitoring, test-suspend-cli, test-monitoring-simulation, test-retry, test-failure-threshold, test-install |
| **T2 - Library with sudo** | Sources libraries, probes sudo for optional real ops | test-max-failures-recovery, test-network, test-sudoers-validation |
| **T3 - Daemon-dependent** | Requires running `bin/vpn-monitor` daemon | test-suspend-resume, test-real-recovery |
| **T4 - Full system** | Requires daemon + active VPN + real network | test-integration-suspend-resume, test-monitoring-auto-reconnect |

---

## Test Suite: Suspend/Resume Integration

### 1. test-suspend-basic.sh (T1)

**Components**: suspend, logging
**Prerequisites**: None

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Write suspension state | `write_suspension_state("manual")` creates flag file with correct reason |
| 2 | Clear suspension state | `clear_suspension_state` removes flag file |
| 3 | Check if suspended (true) | `is_suspended` returns true when flag file exists |
| 4 | Check if suspended (false) | `is_suspended` returns false when flag file absent |
| 5 | Get suspension info | `get_suspension_info` returns "Suspended (reason: manual)" |

**Integration flow**: suspend → flag file → logging → flag file → is_suspended → get_suspension_info

### 2. test-suspend-monitoring.sh (T1)

**Components**: suspend, monitoring, config, logging
**Prerequisites**: None

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | is_suspended true with state file | Flag file existence → suspended state |
| 2 | is_suspended false without state file | No flag file → not suspended |
| 3 | get_suspension_info includes reason | Reason string preserved through write→read cycle |
| 4 | clear_suspension_state removes file | Cleanup actually deletes the flag file |

**Integration flow**: write_suspension_state → is_suspended → get_suspension_info → clear_suspension_state → is_suspended(false)

**Note**: Real-time monitoring changes do not affect suspend/resume tests as they operate at the state machine level, not the monitoring implementation level.

### 3. test-suspend-cli.sh (T1)

**Components**: suspend (function-level only)
**Prerequisites**: None

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Consecutive suspend operations | Multiple suspends are idempotent, flag persists |
| 2 | Resume operations | Resume removes flag, resume-when-not-suspended warns |

### 4. test-integration-suspend-resume.sh (T3-T4)

**Components**: config, logging, connection, regions, retry, monitoring, suspend, utils
**Prerequisites**: Daemon optionally running; VPN optionally active

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Consecutive suspend (CLI level) | Two `--suspend` calls both succeed, flag file persists |
| 2 | Consecutive suspend (function level) | `is_suspended` true after consecutive `write_suspension_state` |
| 3 | Consecutive resume (function level) | First resume succeeds, second warns "not suspended" |
| 4 | Resume when not suspended | Resume warns when no flag file exists |
| 5 | Suspend → Resume cycle | End-to-end: suspend creates flag, resume removes it |
| 6 | State machine transitions | STOPPED→STOPPED on suspend, STOPPED→RUNNING on resume |
| 7 | State file verification | Flag file content matches reason, removed after resume |
| 8 | Start monitoring while suspended | `start_monitoring` fails when suspension flag exists |

**Key invariant tested**: The suspension flag file is the single source of truth. The monitor state machine defers to it — monitoring cannot start while suspended.

### 5. test-suspend-resume.sh (T3)

**Components**: monitoring, suspend, daemon CLI
**Prerequisites**: Running `bin/vpn-monitor` daemon (must already be started)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Initial state | `vpn-monitor -s` reports "Daemon:    RUNNING" (skips if daemon not running) |
| 2 | Suspend creates flag | `--suspend` creates `var/state/suspension_state` |
| 3 | Monitoring stopped after suspend | Status shows "Daemon:    STOPPED" |
| 4 | Event monitor process killed | No `expressvpnctl monitor connectionstate` process remains |
| 5 | Resume removes flag | `--resume` deletes suspension_state file |
| 6 | Monitoring running after resume | Status shows "Daemon:    RUNNING" (skips if daemon not running) |
| 7 | Event monitor restarted | `expressvpnctl monitor` process is running (skips if daemon not active) |
| 8 | Multiple suspends idempotent | Process count unchanged after second suspend |
| 9 | Multiple resumes idempotent | Process count unchanged after second resume |
| 10 | Suspend during reconnection | Disconnect VPN → suspend → verify monitor stops (skips if daemon not running) |
| 11 | Resume while stopped | Suspend → verify stopped → resume → verify running (skips if daemon not running) |
| 12 | SIGUSR1 triggers state check | Signal daemon → daemon processes suspension state (skips if daemon not running) |

**Key invariant tested**: The event monitor (child process running `expressvpnctl monitor connectionstate`) must be killed on suspend and restarted on resume. Tests gracefully skip when the daemon is not running, making the test safe in CI environments.

**Note**: Status output format is `Daemon:    RUNNING/STOPPED`. Test code strings use single quotes to prevent premature `$()` expansion before `eval`.

---

## Test Suite: Monitoring Integration

### 6. test-monitoring-simulation.sh (T1)

**Components**: config, logging, connection, monitoring
**Prerequisites**: None (simulated VPN)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Monitoring initialization | `init_monitoring` loads without errors |
| 2 | State transitions | START/STOP cycle works correctly |
| 3 | State validation | Invalid transitions are rejected |

### 7. test-monitoring-auto-reconnect.sh (T2-T4)

**Components**: config, logging, connection, monitoring
**Prerequisites**: Optional — real VPN for full test

Documents the monitoring flow and runs `test_monitoring()` when available. Primarily a manual test guide for the reconnect loop: disconnect VPN, observe logs for reconnect attempts.

---

## Test Suite: Failure Handling Integration

### 8. test-retry.sh (T1)

**Components**: config, logging, retry
**Prerequisites**: None

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Retry system initialization | `init_retry` sets up state dir, initializes in-memory counters to 0 |
| 2 | Failure recording | `record_failure` increments total_failures, per-region counts |
| 3 | Should restart check | `should_restart` returns true when total ≥ MAX_TOTAL_FAILURES |
| 4 | State reset | `reset_retry_state` clears all in-memory counters |
| 5 | Backoff calculation | Exponential backoff: base × 2^(n-1) with ±20% jitter |

**Integration flow**: record_failure → total_failures increments → should_restart triggers at threshold → reset_retry_state clears counter → backoff calculated

### 9. test-failure-threshold.sh (T1)

**Components**: config, logging, retry
**Prerequisites**: None

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Retry init with low thresholds | MAX_TOTAL_FAILURES=3, MAX_FAILURES_WAIT_TIME=10s |
| 2 | Failure recording up to threshold | Each `record_failure` increments, wait triggers at 3 |
| 3 | Wait recording | `record_wait` resets counter, logs timestamp |
| 4 | After-wait state | `should_restart` returns false after wait (not applicable with in-memory counters) |
| 5 | Multi-region failures | Failures across different regions aggregate to same counter |
| 6 | Success recording resets | `record_success` resets total_failures to 0 |

| 7 | State persistence | State file written and readable |

**Key invariant tested**: `TOTAL_FAILURES` is a global counter — failures from any region contribute to the same threshold trigger.

### 10. test-max-failures-recovery.sh (T2)

**Components**: config, logging, retry, network, utils
**Prerequisites**: Optional sudo for real network reset

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1-4 | Recovery with action=sleep | `handle_max_failures_recovery` waits MAX_FAILURES_WAIT_TIME seconds |
| 5-8 | Recovery with action=reset | Network adapters detected, reset, cache flushed |
| 9-11 | Recovery with action=both | Sleeps first, then resets adapters |

**Integration flow**: TOTAL_FAILURES ≥ MAX_TOTAL_FAILURES → handle_max_failures_recovery → (sleep|reset|both) → counters reset

### 11. test-network.sh (T2)

**Components**: logging, retry, network, utils
**Prerequisites**: Optional sudo, real network interfaces

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Network module init | `init_network` detects adapters, verifies sudo |
| 2 | Active adapter detection | `get_active_adapter` returns a real interface name |
| 3 | Adapter listing | `get_network_adapters` filters by pattern |
| 4 | Adapter reset | `reset_network_adapter` brings interface down and up |
| 5 | Cache flush | `flush_network_cache` runs without error |
| 6 | All adapters reset | `reset_network_adapters` iterates all matching interfaces |
| 7 | Sudo access check | `check_sudo_access` reports availability |
| 8-9 | Recovery integration | `handle_max_failures_recovery` with real network operations |

### 12. test-sudoers-validation.sh (T2)

**Components**: logging, network, utils
**Prerequisites**: Optional sudo; optional `/etc/sudoers.d/vpn-monitor`

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Root detection | `$EUID` check, sets RUNNING_AS_ROOT |
| 2 | Network module init | Module loads and detects environment |
| 3 | Sudo access | `check_sudo_access` returns available/not-available |
| 4 | Adapter detection | `get_active_adapter` finds an interface |
| 5 | Adapter listing | `get_network_adapters` filters correctly |
| 6 | Cache flush | `flush_network_cache` with sudo availability check |
| 7 | Sleep recovery | `handle_max_failures_recovery` with action=sleep |
| 8 | Reset recovery | `handle_max_failures_recovery` with action=reset (requires sudo) |
| 9 | Sudoers file check | `/etc/sudoers.d/vpn-monitor` exists and is readable |
| 10 | Template syntax | `visudo -c` validates the sudoers template |

### 13. test-real-recovery.sh (T3)

**Components**: config, logging, connection, regions, retry, network, monitoring
**Prerequisites**: Running daemon; optional real VPN

Interactive test that triggers real recovery:
1. Checks current VPN status
2. Simulates reaching max failures threshold
3. Triggers `handle_max_failures_recovery` based on live config
4. Verifies recovery events in logs

---

## Test Framework Architecture

### Framework Patterns

The test suite uses three distinct framework approaches:

| Pattern | Files Using It | Characteristics |
|---------|---------------|-----------------|
| **Inline counter** | test-suspend-basic, test-suspend-monitoring, test-suspend-cli | Local `TESTS_PASSED/FAILED/TOTAL` variables, `test_result()` function |
| **test-utils.sh framework** | test-suspend-resume | `test_start`, `test_case`, `test_pass`, `test_fail`, `test_skip`, `test_summary` from shared library |
| **Direct pass/fail** | test-sudoers-validation, test-max-failures-recovery, test-network | `test_pass()`/`test_fail()` functions with color output, direct counter increment |

### Test Runner (run-all-tests.sh)

- 30-second timeout per test
- Categories: Core (8), Monitoring (2), Failure (3), Selection (3) = 16 total
- Sets `VPN_MONITOR_HOME` before each test
- Tracks pass/fail/timeout/skip counts

### Uncovered Integration Scenarios

| Scenario | Why Not Covered |
|----------|-----------------|
| Full event monitor loop with real-time monitoring | Requires real ExpressVPN connection; `expressvpnctl monitor connectionstate` blocks until state change |
| Actual auto-reconnect with transient state handling | Requires disconnecting a real VPN mid-test, which disrupts network |
| VPN region switching mid-session | Would interrupt the test machine's connectivity |
| Systemd service lifecycle | ✅ Covered by test-systemd-lifecycle.sh (no root required; uses process-level signal contract + user systemd) |
| Concurrent suspend/resume | Requires daemon running with timing-sensitive process checks |

**Note on real-time monitoring**: The `wait_for_state_change()` function uses `expressvpnctl monitor connectionstate` which blocks until a state change occurs. This cannot be easily tested in automated tests without a real VPN connection. Manual testing recommended.

---

## Running Integration Tests

### Quick smoke test (T1 only, no side effects)
```bash
./tests/run-quick-tests.sh
```

### Full unit+integration suite (T1-T2)
```bash
./tests/run-all-tests.sh
```

### Individual integration tests (T2-T3, requires daemon or sudo)
```bash
# With daemon running:
./tests/test-suspend-resume.sh         # Tests daemon process lifecycle
./tests/test-real-recovery.sh          # Tests actual recovery flow

# With sudo available:
./tests/test-max-failures-recovery.sh  # Tests network reset integration
./tests/test-network.sh                # Tests network module with real interfaces
./tests/test-sudoers-validation.sh     # Tests sudoers configuration

# Any environment:
./tests/test-integration-suspend-resume.sh  # Tests full suspend/resume contract
./tests/test-install.sh                     # Tests installation and configuration
```

### Pre-test checklist for T3-T4 tests
1. Stop systemd service: `sudo systemctl stop vpn-monitor`
2. Start daemon in foreground: `./bin/vpn-monitor -f &`
3. Verify: `./bin/vpn-monitor -s`
4. Run tests
5. Cleanup: `kill %1` or resume systemd service

---

## Requirements Traceability

| Requirement (from requirement.md) | Integration Tests |
|-----------------------------------|-------------------|
| 24/7 real-time connection monitoring via `expressvpnctl monitor` | test-monitoring-simulation, test-monitoring-auto-reconnect (library level) |
| Auto-reconnect only when both states are not connected | test-monitoring-auto-reconnect (validates transient state handling) |
| Auto-reconnect on disconnect from random node | test-retry, test-failure-threshold (library level) |
| Abandon region after persistent failure, try new region | test-retry (backoff), test-failure-threshold (region aggregation) |
| Restart after max cumulative failures exceeded | test-max-failures-recovery, test-network, test-sudoers-validation |
| All state/operation logs saved, daily rotation | *(all tests use logging; log rotation untested)* |
| Installation and configuration | test-install |
| Manual suspend/resume via CLI | test-suspend-basic, test-suspend-monitoring, test-suspend-cli, test-integration-suspend-resume, test-suspend-resume |
| Simplified 2-state design, flag file as single source of truth | test-suspend-basic, test-integration-suspend-resume |
| `--events` CLI with type/time/count filtering | *(untested)* |

### Test Coverage Gaps

| Gap | Risk | Mitigation |
|-----|------|------------|
| No live event monitor loop test | `expressvpnctl monitor connectionstate` behavior untested | Requires real VPN; test manually with `vpn-monitor -f` |
| No actual auto-reconnect test | See proposed solution below | See proposed solution below |
| No log rotation test | `bin/rotate-logs` untested | Run `./bin/rotate-logs --stats` manually |
| No `--events` CLI test | Event display/filtering untested | Test manually with `vpn-monitor --events` |
| No systemd lifecycle test | ✅ Implemented - `test-systemd-lifecycle.sh` | Run `./tests/test-systemd-lifecycle.sh` |
| Installation script test coverage | ✅ Implemented - `test-install.sh` | Run `./tests/test-install.sh` |

---

## Proposed Solution: Actual Auto-Reconnect Test

### Problem

The auto-reconnect flow (`run_event_monitor`) calls `expressvpnctl` directly, which requires a real VPN connection. Disconnecting a live VPN disrupts the test machine's network, making automated testing impractical.

### Approach: Bash Function Override Mock Layer

Bash resolves functions before builtins/external commands. After sourcing libraries, the test overrides the ExpressVPN-facing functions to simulate a state machine without touching a real VPN.

### Mock Layer Design

The test creates a state machine with a scripted scenario:

```
State machine timeline:
  t=0s    get_connection_state() → "Connected"
          (monitor sleeps, health checks pass)

  t=2s    get_connection_state() → "Disconnected"
          (simulates VPN drop)

  t=2s    connect_to_region("us-test-1") → fail
          (first region fails, triggers backoff)

  t=5s    connect_to_region("uk-test-1") → success
          (second region succeeds, monitor returns to watching)

  t=7s    get_connection_state() → "Connected"
          (verify monitor is back to watching state)
```

### Overridden Functions

| Function | Mock Behavior |
|----------|--------------|
| `get_connection_state()` | Returns scripted state from a timeline array indexed by call count |
| `connect_to_region(region)` | Records attempt in a log file, returns success/failure per timeline |
| `test_connectivity(host, timeout)` | Always returns 0 (simulate healthy network) |
| `disconnect_vpn()` | No-op, logs call for verification |
| `select_region()` | Returns scripted regions from a queue |

### Test Cases

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Disconnect triggers reconnection | State changes from Connected → Disconnected, monitor enters reconnect loop |
| 2 | Failed region triggers retry with new region | First `connect_to_region` fails, second with different region succeeds |
| 3 | Backoff delay applied between retries | Timestamps between connect attempts ≥ calculated backoff |
| 4 | Successful reconnect resumes monitoring | After connect success, monitor returns to health-check watching |
| 5 | Max failures triggers recovery | After N cumulative failures, `handle_max_failures_recovery` is called |
| 6 | Suspension stops reconnection mid-loop | `is_suspended=true` causes monitor to exit reconnect loop |
| 7 | Health check failure triggers reconnect | Simulated health check failures cause disconnect + reconnect |

### Mock Timeline File Format

The test defines scenarios as a simple declarative file:

```bash
# test-mock-scenarios/auto-reconnect-basic.conf
# Format: CALL_COUNT|FUNCTION|RETURN_VALUE|DELAY_SECONDS

1|get_connection_state|Connected|0
2|get_connection_state|Disconnected|0
1|connect_to_region|fail:connection timeout|0.5
2|connect_to_region|success|0.3
3|get_connection_state|Connected|0
```

### Integration Points Tested

This single test exercises the full integration chain:
- **connection.sh**: `get_connection_state()`, `connect_to_region()`, `disconnect_vpn()`, `test_connectivity()`
- **monitoring.sh**: `run_event_monitor()` — the core unified loop
- **retry.sh**: `record_failure()`, `calculate_retry_delay()`, `should_wait()`, `record_wait()`
- **regions.sh**: `select_region()`, `record_region_failure()`
- **network.sh**: `handle_max_failures_recovery()` (when threshold reached)
- **suspend.sh**: `is_suspended()` (for mid-reconnect suspension)
- **logging.sh**: All log output verified for expected messages

### Test File: `tests/test-auto-reconnect-mock.sh`

```bash
#!/bin/bash
# T2 test — sources all libraries, overrides ExpressVPN functions with mock

# 1. Setup: source libs, init state dir
# 2. Override: get_connection_state, connect_to_region, etc.
# 3. Load scenario from mock data file
# 4. Start run_event_monitor in background subshell
# 5. Poll log file / state for expected milestone messages:
#    - "VPN state changed: Connected -> Disconnected"
#    - "Failed to connect to us-test-1"
#    - "Successfully connected to uk-test-1"
#    - "VPN connected"
# 6. Signal monitor to stop, verify clean exit
# 7. Assert each milestone reached within timeout
```

### Key Design Decisions

- **Override, don't fork**: Bash function override is zero-cost — no container, no subprocess, no network. The exact same `run_event_monitor` code runs, only the I/O boundary is mocked.
- **Timeline-based, not event-based**: A simple call-count array is easier to reason about and debug than async event simulation. Each function call increments an internal counter and looks up the scripted response.
- **Log-based assertions**: The monitor already logs every state change and action. The test tail-follows the log file and matches expected milestone messages against a deadline. This avoids brittle timing assumptions.

---

## Proposed Solution: Systemd Lifecycle Test

### Problem

Validating systemd integration (`systemctl start/stop/restart`) requires root privileges and modifies system state (`/etc/systemd/system/`). Running this in an automated test suite is invasive and unsafe.

### Approach: Split into Two Tiers

**Tier A — Service file validation (no root, always safe):**
Validate the `.service` file is syntactically correct and consistent with the daemon.

**Tier B — Daemon signal contract (no root, process-level):**
Test that the daemon process correctly implements the systemd contract: PID file, lock file, signal handling. This is what systemd itself does — the test just does it manually.

**Tier C — User-level systemd (no root, where available):**
Use `systemctl --user` to run a temporary service as the current user.

### Tier A: Service File Validation

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Template vs. shipped service file match | Install template placeholders (`__WORKDIR__`, `__BINDIR__`) are properly substituted |
| 2 | `systemd-analyze verify` passes | Service file is syntactically valid systemd unit |
| 3 | Security directives present | `NoNewPrivileges`, `ProtectSystem=strict`, `PrivateTmp` are in the file |
| 4 | `ExecStart` points to existing script | `bin/vpn-monitor -f` exists and is executable |
| 5 | `WorkingDirectory` is a valid path | Resolved directory exists |
| 6 | `ReadWritePaths` match config | Logs and state dirs in service file match `etc/vpn-monitor.conf` |
| 7 | `Type=simple` matches daemon design | Daemon stays in foreground, matches CLAUDE.md architecture |

### Tier B: Daemon Signal Contract

This test starts `bin/vpn-monitor -f` as a child process and verifies it behaves as systemd expects:

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| B1 | Daemon writes PID file on start | `var/state/vpn-monitor.pid` created with correct PID |
| B2 | Daemon acquires lock on start | `flock` on `var/state/vpn-monitor.lock` is held |
| B3 | Second instance idempotent | Daemon returns 0 for manual double-start (original PID unchanged) |
| B4 | SIGTERM triggers graceful shutdown | Process-group SIGTERM causes daemon to release lock, remove PID file |
| B5 | PID file cleaned up after exit | `vpn-monitor.pid` removed after daemon exits |
| B6 | Lock released after exit | Lock file removed or re-acquirable after daemon exits |

### Tier C: User-Level systemd (Optional)

Where `systemctl --user` is available:

```bash
# Create temporary user service
mkdir -p ~/.config/systemd/user
cp systemd/vpn-monitor.service ~/.config/systemd/user/vpn-monitor-test.service
# Substitute paths
systemctl --user daemon-reload
systemctl --user start vpn-monitor-test
# Verify running, then stop and clean up
```

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | User service starts successfully | `systemctl --user start` exits 0 |
| 2 | Service enters active state | `systemctl --user is-active vpn-monitor-test` |
| 3 | Service stops gracefully | `systemctl --user stop` exits 0, service inactive |
| 4 | RestartSec=10 is honored | Time between stop and auto-restart ≥ 10s (when Restart=on-failure) |

### Test File: `tests/test-systemd-lifecycle.sh`

```bash
#!/bin/bash
# T2/T3 test — validates systemd integration without root

# Phase 1: Service file validation (always runs)
# Phase 2: Daemon signal contract (starts daemon in background)
# Phase 3: User systemd test (skips if systemctl --user unavailable)

# Guard: skip entire test if systemd not installed
if ! command -v systemd-analyze &>/dev/null; then
    echo "SKIP: systemd not available"
    exit 0
fi
```

### Integration Points Tested

- **bin/vpn-monitor**: Signal handlers, PID file, lock file, `-s` status
- **bin/install-vpn-monitor**: Service file template consistency
- **systemd/vpn-monitor.service**: Syntax, security directives, path resolution
- Cross-cutting: Daemon lifecycle contract with the init system

### Key Design Decisions

- **systemd-analyze over visudo**: `systemd-analyze verify` is the standard tool for unit file validation. It catches syntax errors, missing directives, and type mismatches.
- **Signal contract over systemctl**: Testing signal handling directly is more portable than requiring `systemctl --user`. It tests the daemon's half of the contract, which is what the project owns. systemd's half (process supervision) is tested by the systemd project itself.
- **User-level service is additive**: Tier C is gated on `systemctl --user` availability. When present, it provides the full round-trip test. When absent, Tier A+B still provides strong coverage.

---

## CLI Testing (IMPLEMENTED)

### Purpose

Tests CLI command outputs and parsing for user-facing commands like `--time`, `--status`, `--events`. Validates that CLI interfaces produce correct output for various system states.

### Test Suite: CLI Output Testing

**File**: `tests/test-cli.sh` (proposed)

**Tier**: T1-T2 (library-level, optional daemon for some tests)

### Test Categories

#### A. Connection Time Display (`-t` flag)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Connected with daemon log | Shows "Currently connected to <region>" and duration |
| 2 | Connected without log event (manual) | Shows region and "Connection started outside monitoring daemon" |
| 3 | Disconnected with history | Shows "Not connected" + last completed session details |
| 4 | Disconnected no history | Shows "Not connected" + "No connection history found" |
| 5 | Duration formatting | Correct "Xh Ym Zs" format for various durations |

#### B. Status Display (`-s` flag)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 6 | Daemon running status | Reports "Daemon: RUNNING" when daemon active |
| 7 | Daemon stopped status | Reports "Daemon: STOPPED" when no daemon |
| 8 | Monitor state display | Shows monitor state correctly |
| 9 | Suspension status | Shows suspension state correctly |

#### C. Events Display (`--events` flag)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 10 | Default event output | Shows last 20 events in readable format |
| 11 | Type filtering | `--type VPN-STATE` filters correctly |
| 12 | Count filtering | `--last N` shows correct number of events |
| 13 | Date range filtering | `--since` and `--until` work correctly |
| 14 | JSON output | `--json` produces valid JSON format |

### Integration Points Tested

- **bin/vpn-monitor**: CLI argument parsing, `show_connection_time()`, `show_daemon_status()`, `show_events()`
- **lib/connection.sh**: `get_connection_state()` for status checks
- **lib/monitoring.sh**: State file reading for status
- **lib/logging.sh**: Log file parsing for events

**Implementation Status**: ⚠️ Partially implemented. The `show_connection_time()` function is updated and tested manually. Automated CLI test suite not yet created.

---

## Installation Test (IMPLEMENTED)

### Problem

`bin/install-vpn-monitor` (863 lines) has zero automated test coverage. It handles directory creation, config generation, permissions, systemd/logrotate/sudoers installation, `--dry-run` mode, uninstall, and a built-in self-test. All of these can be tested without root by leveraging `--dry-run` and overriding install paths to temp directories.

### Approach: Dry-Run as Test Harness

The install script already has a `--dry-run` flag that prints what it would do without making filesystem changes. The test harness:
1. Overrides `INSTALL_DIR` to `/tmp/vpn-monitor-install-test-$$`
2. Sources the install script to call internal functions directly
3. Uses `--dry-run` for CLI-level tests
4. Calls functions directly for unit-level tests with overridden paths

### Test File: `tests/test-install.sh`

**Tier**: T1 (pure library-level, no root, temp dirs only)

### Test Cases

#### Group A: CLI Argument Parsing (6 tests)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | `--help` returns usage and exits 0 | Help text contains all option descriptions |
| 2 | No args defaults to `--install full` | `DO_INSTALL=true` when no action specified |
| 3 | `--install minimal` selects minimal mode | `INSTALL_MODE=minimal` |
| 4 | `--install service` selects service mode | `INSTALL_MODE=service` |
| 5 | Unknown flag (`--bad-flag`) exits non-zero | Error message printed, exit != 0 |
| 6 | `--test` triggers test mode | `DO_TEST=true` |

#### Group B: Prerequisites Check (3 tests)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Required commands pass (bash, grep, awk, sed, date, flock) | `check_prerequisites` returns 0 |
| 2 | Optional commands warn, not fail (expressvpnctl) | Warning printed, still returns 0 |
| 3 | Missing required command caught | Returns 1 when a required binary is missing |

#### Group C: Directory Creation (4 tests)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | `--dry-run --install` outputs "DRY RUN" for dirs | All 6 required dirs mentioned in output |
| 2 | Actual install creates directories | All dirs exist under temp INSTALL_DIR after run |
| 3 | Directory permissions are 755 | `stat -c %a` shows 755 for LOG_DIR, STATE_DIR |
| 4 | `mkdir -p` creates nested paths | Non-existent parent dirs are created |

#### Group D: Configuration File Generation (6 tests)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Default `vpn-monitor.conf` created when missing | File exists with all required sections |
| 2 | Existing config preserved, not overwritten | Config content unchanged after re-install |
| 3 | `regions.list` created with sample content | File contains 12+ sample regions |
| 4 | `preferred.list` created as empty file | File exists, is empty (0 bytes) |
| 5 | Generated config keys match `CONFIG_DEFAULTS` | Every key in install template present in lib/config.sh defaults |
| 6 | LOG_DIR and STATE_DIR use correct paths | Generated config paths point to INSTALL_DIR subdirs |

#### Group E: Permissions (3 tests)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Scripts made executable (`vpn-monitor`, `rotate-logs`, `install-vpn-monitor`) | `test -x` passes for each |
| 2 | Non-existent script skipped silently | No error when a script in the list is missing |
| 3 | Setuid/setgid NOT set on scripts | No `s` bit in permissions (security check) |

#### Group F: Dry-Run Mode (4 tests)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | `--dry-run --install full` makes no filesystem changes | No new dirs/files created after dry-run |
| 2 | `--dry-run --configure` makes no changes | No config files created |
| 3 | Dry-run service install doesn't require root | Succeeds without sudo |
| 4 | `--dry-run --uninstall` reports but doesn't delete | Files still exist after dry-run uninstall |

#### Group G: Install Modes (4 tests)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Full install: dirs + configs + perms | All three operations performed |
| 2 | Minimal install: perms only, no configs | Only `set_permissions` called |
| 3 | Service mode: root-gated | Non-root exits with "Must be root" message |
| 4 | `--configure`: config files only | Directories and perms unchanged |

#### Group H: Built-in Self-Test (3 tests)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | `--test` checks directory structure | Reports all required dirs |
| 2 | `--test` checks config file existence | Reports missing configs |
| 3 | `--test` checks script executability | Reports non-executable scripts |

#### Group I: Sudoers Template (2 tests)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Template exists at `etc/sudoers.d/vpn-monitor.template` | File is non-empty |
| 2 | Template passes `visudo -c` syntax validation | `visudo -c` exits 0 |

#### Group J: Uninstall (2 tests)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | `--dry-run --uninstall` reports planned removals | Output mentions dirs to be removed |
| 2 | Uninstall stops daemon before removal (PID file check) | Output references PID file check |

#### Group K: Cross-Reference Consistency (3 tests)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | All `CONFIG_DEFAULTS` keys appear in install template | No dead config keys, no missing template keys |
| 2 | No key in install template missing from `CONFIG_DEFAULTS` | Install template is subset of defaults |
| 3 | Value types match (bool/int/string) | `MAX_TOTAL_FAILURES` is numeric, `AUTO_RECONNECT` is boolean string |

### Integration Points Tested

- **bin/install-vpn-monitor**: All public functions, CLI parsing, all install modes
- **lib/config.sh**: `CONFIG_DEFAULTS` array consistency with install template
- **etc/vpn-monitor.conf**: Config file structure, key presence
- **etc/sudoers.d/vpn-monitor.template**: Syntax validation
- Cross-cutting: CLAUDE.md consistency rule enforcement (config defaults ↔ install template ↔ shipped config)

### Key Design Decisions

- **`--dry-run` as test harness**: The script's own `--dry-run` flag is the primary test mechanism. Tests verify dry-run output contains expected messages AND that no actual filesystem changes occur. This avoids reimplementing the script's logic in the test.
- **Source-and-call for function-level tests**: For Group B (prerequisites) and Group K (consistency), the test sources `bin/install-vpn-monitor` and calls functions directly with overridden variables. This enables testing internal logic without invoking the full install flow.
- **Temp INSTALL_DIR for real-install tests**: Group C and D tests set `INSTALL_DIR` to `/tmp` before invoking the script, so real file creation is tested but contained.
- **No root required**: Service/sudoers/logrotate tests verify the script's root-gating logic (non-root exits with "Must be root") rather than performing actual privileged operations. This follows the Tier 2 "graceful degradation" pattern.
- **Config consistency cross-check**: Group K directly enforces the CLAUDE.md cross-reference consistency rule — every config variable must exist in all three places (CONFIG_DEFAULTS, config file, install template).

**Implementation Status**: ✅ Implemented as `tests/test-install.sh` with 41 test cases covering all groups (A-K). All tests pass. The test has been added to the `run-all-tests.sh` runner under the "Integration & System" category.

---

## E2E Test Cases

### Overview

End-to-end (E2E) tests validate complete user journeys and system workflows that span multiple components. These tests exercise the full system from CLI input through internal processing to final output/state changes, using real processes where practical and mock layers where external dependencies are unavailable or disruptive.

### E2E Test Matrix

| E2E Scenario | Test File | Tier | Status | External Deps |
|--------------|-----------|------|--------|---------------|
| Auto-reconnect with mock VPN | `test-auto-reconnect-mock.sh` | T2 | ✅ Implemented | Mock ExpressVPN |
| Systemd service lifecycle | `test-systemd-lifecycle.sh` | T2/T3 | ✅ Implemented | systemd, optional sudo |
| Live event monitor loop | *(manual only)* | T4 | ⚠️ Manual test required | Real VPN connection |
| Full suspend/resume cycle | `test-suspend-resume.sh` | T3 | ✅ Implemented | Running daemon |
| Real recovery with network reset | `test-real-recovery.sh` | T3 | ✅ Implemented | Running daemon, optional sudo |

---

### E2E Test Suite 1: Auto-Reconnect with Mock VPN

**File**: `tests/test-auto-reconnect-mock.sh`

**Tier**: T2 (library-level with mock I/O boundary)

**Prerequisites**: None (uses function override mock layer)

#### Purpose

Validates the full `run_event_monitor` reconnect loop without requiring a real VPN connection. Uses bash function override to mock ExpressVPN-facing functions while running the actual monitoring code.

#### Test Cases

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Disconnect triggers reconnection | State changes from Connected → Disconnected, monitor enters reconnect loop |
| 2 | Failed region triggers retry with new region | First `connect_to_region` fails, second with different region succeeds |
| 3 | Backoff delay applied between retries | Timestamps between connect attempts ≥ calculated backoff |
| 4 | Successful reconnect resumes monitoring | After connect success, monitor returns to health-check watching |
| 5 | Max failures triggers recovery | After N cumulative failures, `handle_max_failures_recovery` is called |
| 6 | Suspension stops reconnection mid-loop | `is_suspended=true` causes monitor to exit reconnect loop |
| 7 | Health check failure triggers reconnect | Simulated health check failures cause disconnect + reconnect |

#### Mock Layer Design

| Function | Mock Behavior |
|----------|--------------|
| `get_connection_state()` | Returns scripted state from a timeline array indexed by call count |
| `connect_to_region(region)` | Records attempt in a log file, returns success/failure per timeline |
| `test_connectivity(host, timeout)` | Always returns 0 (simulate healthy network) |
| `disconnect_vpn()` | No-op, logs call for verification |
| `select_region()` | Returns scripted regions from a queue |

#### Integration Points Tested

- **connection.sh**: `get_connection_state()`, `connect_to_region()`, `disconnect_vpn()`, `test_connectivity()`
- **monitoring.sh**: `run_event_monitor()` — the core unified loop
- **retry.sh**: `record_failure()`, `calculate_retry_delay()`, `should_wait()`, `record_wait()`
- **regions.sh**: `select_region()`, `record_region_failure()`
- **network.sh**: `handle_max_failures_recovery()` (when threshold reached)
- **suspend.sh**: `is_suspended()` (for mid-reconnect suspension)
- **logging.sh**: All log output verified for expected messages

#### Key Design Decisions

- **Override, don't fork**: Bash function override is zero-cost — no container, no subprocess, no network
- **Timeline-based, not event-based**: Simple call-count array is easier to reason about than async event simulation
- **Log-based assertions**: Monitor logs every state change; test tail-follows log file for milestone messages

**Implementation Status**: ✅ Fully implemented with 7 test cases. All tests pass.

---

### E2E Test Suite 2: Systemd Service Lifecycle

**File**: `tests/test-systemd-lifecycle.sh`

**Tier**: T2/T3 (service file validation + daemon signal contract)

**Prerequisites**: systemd installed (Tier A); daemon executable (Tier B); optional `systemctl --user` (Tier C)

#### Purpose

Validates systemd integration without requiring root privileges. Tests service file syntax, daemon signal handling, and user-level systemd where available.

#### Test Cases

**Tier A: Service File Validation (7 tests)**

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Template vs. shipped service file match | Install template placeholders are properly substituted |
| 2 | `systemd-analyze verify` passes | Service file is syntactically valid systemd unit |
| 3 | Security directives present | `NoNewPrivileges`, `ProtectSystem=strict`, `PrivateTmp` are in the file |
| 4 | `ExecStart` points to existing script | `bin/vpn-monitor -f` exists and is executable |
| 5 | `WorkingDirectory` is a valid path | Resolved directory exists |
| 6 | `ReadWritePaths` match config | Logs and state dirs in service file match `etc/vpn-monitor.conf` |
| 7 | `Type=simple` matches daemon design | Daemon stays in foreground, matches CLAUDE.md architecture |

**Tier B: Daemon Signal Contract (6 tests)**

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| B1 | Daemon writes PID file on start | `var/state/vpn-monitor.pid` created with correct PID |
| B2 | Daemon acquires lock on start | `flock` on `var/state/vpn-monitor.lock` is held |
| B3 | Second instance idempotent | Daemon returns 0 for manual start when already running (original PID unchanged) |
| B4 | SIGTERM triggers graceful shutdown | Sending SIGTERM to process group causes daemon to release lock, remove PID file |
| B5 | PID file cleaned up after exit | `vpn-monitor.pid` removed after daemon exits |
| B6 | Lock released after exit | Lock file removed or re-acquirable after daemon exits |

**Signal handling note**: The test sends SIGTERM using `kill -TERM -- -PID` (process group) because bash defers trap execution while a foreground child (`sleep`) is running. The daemon also uses `sleep N & wait $!` to ensure prompt signal response.

**Tier C: User-Level systemd (4 tests, optional)**

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | User service starts successfully | `systemctl --user start` exits 0 |
| 2 | Service enters active state | `systemctl --user is-active vpn-monitor-test` |
| 3 | Service stops gracefully | `systemctl --user stop` exits 0, service inactive |
| 4 | RestartSec=10 is honored | Time between stop and auto-restart ≥ 10s (when Restart=on-failure) |

#### Integration Points Tested

- **bin/vpn-monitor**: Signal handlers, PID file, lock file, `-s` status
- **bin/install-vpn-monitor**: Service file template consistency
- **systemd/vpn-monitor.service**: Syntax, security directives, path resolution
- Cross-cutting: Daemon lifecycle contract with the init system

**Implementation Status**: ✅ Fully implemented. Tiers A and B always run; Tier C runs when `systemctl --user` is available.

---

### E2E Test Suite 3: Full Suspend/Resume Cycle

**File**: `tests/test-suspend-resume.sh`

**Tier**: T3 (daemon-dependent)

**Prerequisites**: Running `bin/vpn-monitor` daemon

#### Purpose

Tests the complete suspend/resume workflow at the daemon process level, verifying that the event monitor (child process) is correctly managed.

#### Test Cases

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Initial state | `vpn-monitor -s` reports "Daemon:    RUNNING" (skips if daemon not running) |
| 2 | Suspend creates flag | `--suspend` creates `var/state/suspension_state` |
| 3 | Monitoring stopped after suspend | Status shows "Daemon:    STOPPED" |
| 4 | Event monitor process killed | No `expressvpnctl monitor connectionstate` process remains |
| 5 | Resume removes flag | `--resume` deletes suspension_state file |
| 6 | Monitoring running after resume | Status shows "Daemon:    RUNNING" (skips if daemon not running) |
| 7 | Event monitor restarted | `expressvpnctl monitor` process is running (skips if daemon not active) |
| 8 | Multiple suspends idempotent | Process count unchanged after second suspend |
| 9 | Multiple resumes idempotent | Process count unchanged after second resume |
| 10 | Suspend during reconnection | Disconnect VPN → suspend → verify monitor stops (skips if daemon not running) |
| 11 | Resume while stopped | Suspend → verify stopped → resume → verify running (skips if daemon not running) |
| 12 | SIGUSR1 triggers state check | Signal daemon → daemon processes suspension state (skips if daemon not running) |

#### Key Invariant Tested

The event monitor (child process running `expressvpnctl monitor connectionstate`) must be killed on suspend and restarted on resume. Tests gracefully skip when daemon is not running.

**Implementation Status**: ✅ Fully implemented with 12 test cases. Uses single-quoted test code strings to prevent premature `$()` expansion.

---

### E2E Test Suite 4: Real Recovery with Network Reset

**File**: `tests/test-real-recovery.sh`

**Tier**: T3 (daemon-dependent, optional real VPN)

**Prerequisites**: Running daemon; optional real VPN connection

#### Purpose

Interactive test that triggers actual max failures recovery with real network operations when available.

#### Test Cases

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Current VPN status check | Reports actual connection state |
| 2 | Simulate reaching max failures threshold | Forces total_failures to MAX_TOTAL_FAILURES |
| 3 | Trigger recovery based on live config | Calls `handle_max_failures_recovery` with configured action |
| 4 | Verify recovery events in logs | Confirms recovery action logged correctly |

#### Key Invariant Tested

The max failures recovery flow works end-to-end with actual network reset (if sudo available) or wait period.

**Implementation Status**: ✅ Implemented as interactive test.

---

### E2E Test Suite 5: Live Event Monitor Loop

**Tier**: T4 (full system)

**Prerequisites**: Active VPN connection, real ExpressVPN installation

#### Purpose

Manual test to validate the actual event monitor behavior with a live VPN connection. Cannot be automated because disconnecting a real VPN disrupts the test machine's network.

#### Manual Test Procedure

1. **Start daemon in foreground**:
   ```bash
   ./bin/vpn-monitor -f
   ```

2. **Verify monitoring started**:
   - Check logs for "Monitoring started"
   - Verify `expressvpnctl monitor connectionstate` process is running

3. **Simulate VPN disconnect** (in another terminal):
   ```bash
   expressvpnctl disconnect
   ```

4. **Observe auto-reconnect**:
   - Check logs for "VPN state changed: Connected -> Disconnected"
   - Verify reconnection attempts with backoff delays
   - Confirm successful reconnection to new region

5. **Test health check failure**:
   - Block health check hosts temporarily: `sudo iptables -A OUTPUT -d 8.8.8.8 -j DROP`
   - Observe health check failure logs
   - Restore: `sudo iptables -D OUTPUT -d 8.8.8.8 -j DROP`

6. **Test max failures recovery**:
   - Force multiple connection failures
   - Observe recovery action (sleep or network reset)
   - Verify counters reset after recovery

7. **Test suspend/resume**:
   - In another terminal: `./bin/vpn-monitor --suspend`
   - Verify monitor stops and event monitor process exits
   - Resume: `./bin/vpn-monitor --resume`
   - Verify monitoring restarts

8. **Clean shutdown**:
   - Send SIGTERM: `kill -TERM $(cat var/state/vpn-monitor.pid)`
   - Verify graceful shutdown and cleanup

**Implementation Status**: ⚠️ Manual test only. Documented for manual verification.

---

### E2E Test Execution

```bash
# Run all E2E tests (except live VPN test)
./tests/test-auto-reconnect-mock.sh
./tests/test-systemd-lifecycle.sh
./tests/test-suspend-resume.sh
./tests/test-real-recovery.sh

# Run via test runner
./tests/run-all-tests.sh  # Includes E2E tests in integration category
```

**Manual E2E Test**: Follow the procedure in "E2E Test Suite 5" above.

---

## Production E2E Tests

### Purpose

Production E2E tests validate system behavior in a real production environment with actual dependencies. Unlike mock-based tests, these tests catch integration issues that only appear with real ExpressVPN CLI, network state changes, and systemd interactions.

### Test Suite: Production E2E

**File**: `tests/test-production-e2e.sh`

**Tier**: T4 (Full system, requires production environment)

**Prerequisites**:
- ExpressVPN installed with valid credentials
- Systemd available
- Sudo access (for network reset tests)
- Network connectivity

### Test Categories

#### A. Service Lifecycle (3 tests)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 1 | Service Install and Start | Systemd service installs, starts, creates PID/lock files |
| 2 | Service Stop and Restart | Graceful shutdown, PID cleanup, successful restart |
| 3 | Service Persistence | State survives simulated reboot, auto-restart capability |

#### B. VPN Connection Monitoring (4 tests)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 4 | Initial Connection and Monitoring | Auto-connect on startup, monitoring loop active, health checks passing |
| 5 | VPN Disconnect Detection | Detects disconnect within MONITOR_INTERVAL, initiates reconnection |
| 6 | Health Check Failure Handling | Detects health check failures, triggers disconnect/reconnect |
| 7 | Persistent Connection Stability | No unexpected disconnects over extended period, stable memory usage |

#### C. Failure Recovery (3 tests)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 8 | Max Failures Triggers Recovery | Failure counter increments, recovery action triggered, counter reset |
| 9 | Network Adapter Reset Recovery | Network reset executed when MAX_FAILURES_ACTION=reset |
| 10 | Suspend During Recovery | Recovery cancelled when suspended, resumes normally after resume |

#### D. Suspend/Resume Integration (2 tests)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 11 | Suspend During Active Connection | VPN stays connected, monitoring stops, resumes on resume |
| 12 | Concurrent Suspend/Resume | No race conditions, state file consistent, clean lifecycle |

#### E. Log Management (2 tests)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 13 | Log Rotation | Old logs archived, current log symlink updated |
| 14 | Log Disk Space | Logging continues or handles gracefully when disk full |

#### F. Configuration Validation (2 tests)

| # | Test Case | What It Validates |
|---|-----------|-------------------|
| 15 | Config Reload | SIGUSR1 triggers config reload, new values used |
| 16 | Invalid Config Handling | Invalid config detected, graceful failure, error logged |

### Test Execution

```bash
# Run all production E2E tests (requires --production flag)
./tests/test-production-e2e.sh --production

# Run with verbose output
./tests/test-production-e2e.sh --production --verbose

# Run specific test category
./tests/test-production-e2e.sh --production --category vpn-monitoring

# Skip tests requiring sudo
./tests/test-production-e2e.sh --production --skip-sudo
```

### Test Framework Features

- **Gated Execution**: Requires `--production` flag to prevent accidental execution
- **Prerequisite Validation**: Checks prerequisites, skips gracefully if not met
- **Cleanup on Failure**: Ensures cleanup even on failure to avoid bad system state
- **Non-Destructive by Default**: Destructive tests require explicit opt-in
- **Time-Bounded**: Each test has timeout to prevent hanging
- **Category Selection**: Can run specific test categories independently

### Integration Points Tested

- **bin/vpn-monitor**: Full daemon lifecycle, signal handling, CLI interface
- **bin/install-vpn-monitor**: Service installation, systemd integration
- **systemd**: Service lifecycle, dependency management, process supervision
- **ExpressVPN CLI**: Real connection/disconnect behavior, error handling
- **Network Layer**: Actual network state changes, adapter reset (with sudo)
- **File System**: Log rotation, disk space handling, state persistence

### Key Design Decisions

- **Separate from Mock Tests**: Production E2E tests are separate to avoid confusion about environment requirements
- **Gated Execution**: Explicit `--production` flag prevents accidental execution in non-production environments
- **Prerequisite Validation**: Each test checks prerequisites and skips gracefully
- **Cleanup on Failure**: Tests ensure cleanup even on failure
- **Non-Destructive**: Tests designed to be non-destructive; destructive tests require explicit opt-in
- **Time-Bounded**: Timeouts prevent hanging in production environments

**Implementation Status**: ✅ Implemented as `tests/test-production-e2e.sh` with 16 test cases across 6 categories.

---

### Manual Production Validation

**File**: `tests/test-live-vpn.md`

#### Purpose

Manual test scenarios for validating the VPN monitoring system in a real production environment. These tests require hands-on interaction and catch issues that automated tests cannot.

#### Manual Test Scenarios

| Scenario | Purpose | Duration |
|----------|---------|----------|
| Network Interruption Recovery | Validate disconnect detection and recovery | 10 minutes |
| VPN Server Outage | Validate failover behavior and region blacklist | 15 minutes |
| System Resource Exhaustion | Validate behavior under high CPU/memory load | 20 minutes |
| Long-Running Stability | Validate stability over 24 hours | 24 hours |
| Concurrent Operations | Validate no race conditions under concurrent CLI ops | 10 minutes |
| Edge Cases | Startup states, config corruption, log disk full | 30 minutes |

#### Key Manual Tests

1. **Network Interruption Recovery**
   - Disconnect physical network
   - Verify daemon detection and reconnection
   - Confirm recovery on network restore

2. **VPN Server Outage**
   - Connect to problematic server
   - Monitor failover behavior
   - Verify region blacklist working

3. **System Resource Exhaustion**
   - Generate high CPU load
   - Create memory pressure
   - Verify daemon remains responsive

4. **Long-Running Stability**
   - Run daemon for 24 hours
   - Monitor memory usage trends
   - Check for connection drift

5. **Concurrent Operations**
   - Rapid suspend/resume cycles
   - Concurrent status queries
   - Simultaneous config changes

6. **Edge Cases**
   - Startup during VPN connected/disconnected
   - Configuration file corruption
   - Log directory full
   - Signal storm

**Implementation Status**: ✅ Documented in `tests/test-live-vpn.md` with detailed procedures and expected results.

---

## Design Principles

1. **Isolation where possible**: T1 tests use temp dirs (`/tmp/vpn-monitor-test-state-$$`) and cleanup in teardown
2. **Graceful degradation**: T2 tests probe for sudo/root and skip real operations when unavailable; they never fail because of missing privileges
3. **Explicit prerequisites**: T3-T4 tests document what must be running before execution
4. **Single source of truth**: Suspension tests verify the flag file is authoritative; no test creates parallel state
5. **No test pollution**: Each test creates its own STATE_DIR, cleans up after itself, and does not depend on prior test state
