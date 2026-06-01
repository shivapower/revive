# Task List: Daemon / CLI Process Separation

## Phase 1: Preparation (Critical Fixes)

### Task 1.1: Move status functions to lib/utils.sh
- [ ] Copy `is_daemon_running()` from bin/vpn-monitor (line 441) to lib/utils.sh
- [ ] Copy `is_monitor_running_external()` from bin/vpn-monitor (line 472) to lib/utils.sh
- [ ] Add function documentation headers
- [ ] Verify both functions work after `init_config` (need `$STATE_DIR`)

### Task 1.2: Update systemd service file
- [ ] Edit `systemd/vpn-monitor.service`
- [ ] Change `ExecStart=__BINDIR__/vpn-monitor -f` to `ExecStart=__BINDIR__/vpn-monitord -f`

### Task 1.3: Update install script
- [ ] Edit `bin/install-vpn-monitor`
- [ ] Add `chmod +x "$BIN_DIR/vpn-monitord"` to permissions section
- [ ] Verify both binaries are made executable during install

## Phase 2: Create New Binaries

### Task 2.1: Create bin/vpn-monitord (daemon-only)
- [ ] Copy bin/vpn-monitor to bin/vpn-monitord
- [ ] Remove CLI functions: `show_daemon_status`, `show_events`, `show_connection_time`
- [ ] Remove `is_daemon_running` and `is_monitor_running_external` (now in utils.sh)
- [ ] Strip `parse_args` to only: `--foreground`, `--verbose`, `--help`
- [ ] Update `print_usage` to show daemon-only options
- [ ] Keep all daemon functions: `initialize_daemon`, `daemonize`, `run_daemon`, `handle_signal`, `cleanup_daemon`, `acquire_daemon_lock`, `release_daemon_lock`
- [ ] Source all libraries (unchanged)
- [ ] Note: Installation/uninstallation handled by separate bin/install-vpn-monitor script
- [ ] Test: `./bin/vpn-monitord --help` shows daemon options only
- [ ] Test: `./bin/vpn-monitord -f` starts daemon

### Task 2.2: Create bin/vpn-monitor (CLI-only)
- [ ] Copy current bin/vpn-monitor to bin/vpn-monitor.bak
- [ ] Edit bin/vpn-monitor
- [ ] Remove daemon functions: `initialize_daemon`, `daemonize`, `run_daemon`, `handle_signal`, `cleanup_daemon`, `acquire_daemon_lock`, `release_daemon_lock`
- [ ] Remove `is_daemon_running` and `is_monitor_running_external` (now in utils.sh)
- [ ] Keep CLI functions: `show_daemon_status`, `show_events`, `show_connection_time`
- [ ] Redirect `--install` and `--uninstall` to bin/install-vpn-monitor with usage message
- [ ] Update library sourcing to only: `utils.sh`, `config.sh`, `logging.sh`, `suspend.sh`, `connection.sh`
- [ ] Update `parse_args` to handle all user-facing flags
- [ ] Update `main` to dispatch to CLI commands only
- [ ] Test: `./bin/vpn-monitor --help` shows all CLI options
- [ ] Test: `./bin/vpn-monitor -s` shows status

## Phase 3: Update Tests

### Task 3.1: Update test-production-e2e.sh
- [ ] Line 269: Change `bin/vpn-monitor -f` to `bin/vpn-monitord -f`
- [ ] Line 271: Remove `echo $daemon_pid > "$STATE_DIR/vpn-monitor.pid"`
- [ ] Line 290: Change `bin/vpn-monitor -f` to `bin/vpn-monitord -f`
- [ ] Verify test passes

### Task 3.2: Update test-systemd-lifecycle.sh
- [ ] Update service file references to use `vpn-monitord`
- [ ] Remove manual PID file writes if any
- [ ] Verify test passes

### Task 3.3: Update test-suspend-resume.sh
- [ ] Verify CLI commands use `bin/vpn-monitor` (should be unchanged)
- [ ] Verify test passes

### Task 3.4: Update all other tests
- [ ] Search for `bin/vpn-monitor -f` in all test files
- [ ] Replace with `bin/vpn-monitord -f` for daemon startup
- [ ] Keep `bin/vpn-monitor` for CLI commands (`-s`, `--suspend`, `--resume`, `--events`, `-t`)
- [ ] Remove any manual PID file writes
- [ ] Run `./tests/run-all-tests.sh` to verify

## Phase 4: Update Documentation

### Task 4.1: Update CLAUDE.md
- [ ] Edit "Process Responsibilities" section
- [ ] Describe `bin/vpn-monitord` as daemon-only
- [ ] Describe `bin/vpn-monitor` as CLI-only
- [ ] Update "Common Development Commands" section with both binaries
- [ ] Update any other references to bin/vpn-monitor

### Task 4.2: Update README.md
- [ ] Update "Usage" section with both binaries
- [ ] Update "Run Monitoring Daemon" examples to use `vpn-monitord`
- [ ] Update "Systemd Service" examples (unchanged, uses service name)
- [ ] Update architecture diagram if needed

### Task 4.3: Update design/bin-vpn-monitor.md
- [ ] Rewrite to describe CLI-only responsibilities
- [ ] Remove daemon-specific sections
- [ ] Update function list to CLI functions only
- [ ] Update library sourcing list

### Task 4.4: Create design/bin-vpn-monitord.md
- [ ] Copy structure from design/bin-vpn-monitor.md
- [ ] Describe daemon-only responsibilities
- [ ] List daemon functions only
- [ ] Document signal handling, lock management, main loop

## Phase 5: Verification

### Task 5.1: Manual testing
- [ ] Start daemon: `./bin/vpn-monitord -f`
- [ ] Check status: `./bin/vpn-monitor -s` (should show RUNNING)
- [ ] Suspend: `./bin/vpn-monitor --suspend`
- [ ] Check status: `./bin/vpn-monitor -s` (should show suspended)
- [ ] Resume: `./bin/vpn-monitor --resume`
- [ ] Show events: `./bin/vpn-monitor --events`
- [ ] Show time: `./bin/vpn-monitor -t`
- [ ] Stop daemon: `kill $(cat var/state/vpn-monitor.pid)`

### Task 5.2: Run all tests
- [ ] `./tests/run-all-tests.sh`
- [ ] Verify all tests pass
- [ ] Fix any failures

### Task 5.3: Systemd integration test
- [ ] `sudo ./bin/install-vpn-monitor --install`
- [ ] `sudo systemctl start vpn-monitor`
- [ ] `sudo systemctl status vpn-monitor` (should show active)
- [ ] `./bin/vpn-monitor -s` (should show RUNNING)
- [ ] `sudo systemctl stop vpn-monitor`

### Task 5.4: Cross-reference consistency check
- [ ] Verify CLAUDE.md matches implementation
- [ ] Verify README.md matches implementation
- [ ] Verify design docs match implementation
- [ ] Verify all config variables are used
- [ ] Verify all tests reference correct binaries

## Phase 6: Cleanup

### Task 6.1: Remove backup files
- [ ] Remove `bin/vpn-monitor.bak` if created
- [ ] Remove any temporary test files

### Task 6.2: Update .gitignore if needed
- [ ] Ensure both binaries are tracked (not ignored)

### Task 6.3: Final commit
- [ ] Commit all changes with descriptive message
- [ ] Tag as refactor milestone if desired

## Summary

**Total tasks**: 30+
**Estimated time**: 4-6 hours
**Critical path**: Phase 1 → Phase 2 → Phase 3 → Phase 5
**Can be parallelized**: Phase 4 (documentation) can be done alongside Phase 3
