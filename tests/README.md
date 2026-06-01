# VPN Monitor Test Suite

This directory contains test scripts for the VPN Monitor system.

## Test Categories

### Core Functionality Tests
- `test-config.sh` - Configuration loading and validation
- `test-logging-simple.sh` - Basic logging functionality
- `test-logging.sh` - Full logging system with rotation
- `test-utils.sh` - Utility functions
- `test-connection-simple.sh` - Basic connection module tests
- `test-connection.sh` - Full connection module tests
- `test-regions.sh` - Region loading and management
- `test-suspend-basic.sh` - Suspend/resume functionality tests

### Monitoring Tests
- `test-monitoring-simulation.sh` - Mock monitoring simulation
- `test-monitoring-auto-reconnect.sh` - Auto-reconnect logic tests

### Failure Handling Tests
- `test-retry.sh` - Retry logic and failure tracking
- `test-failure-simple.sh` - Simple failure threshold logic
- `test-failure-threshold.sh` - Comprehensive failure threshold testing

### Region Selection Tests
- `test-random-simple.sh` - Basic random selection testing
- `test-random-selection.sh` - Random region selection with distribution
- `test-regions-selection.sh` - Direct region selection API tests

## Test Runners

### `run-all-tests.sh`
Runs all tests in the suite with categorization and timeouts.

```bash
./tests/run-all-tests.sh
```

### `run-quick-tests.sh`
Runs essential tests only for quick verification.

```bash
./tests/run-quick-tests.sh
```

## Running Individual Tests

You can run any test directly:

```bash
./tests/test-config.sh
./tests/test-logging.sh
# etc.
```

## Test Dependencies

Most tests require:
- Bash 4.0+
- Basic utilities: `grep`, `awk`, `sed`, `date`
- ExpressVPN CLI (for connection tests)
- Write permissions to log and state directories

## Test Coverage

The test suite covers:

1. **Configuration System**
   - Loading from file
   - Validation
   - Saving and reloading

2. **Logging System**
   - Log levels (DEBUG, INFO, WARN, ERROR)
   - Daily log rotation
   - Structured log format

3. **Connection Management**
   - ExpressVPN CLI interaction
   - Connection state checking
   - Region selection
   - Connectivity testing

4. **Monitoring Logic**
   - State change detection
   - Auto-reconnect triggering
   - Failure tracking

5. **Failure Handling**
   - Retry logic with exponential backoff
   - Failure threshold detection
   - Application restart logic

6. **Region Management**
   - Random region selection
   - Blacklisting failed regions
   - Preferred regions support

7. **CLI Interface**
   - Connection time display (`-t` flag)
     - Connected with daemon log: shows region, start time, duration
     - Connected manually: shows region, notes external connection
     - Disconnected with history: shows last completed session details
     - Disconnected no history: shows "No connection history found"
   - Status display (`-s` flag)
   - Events display (`--events` flag)

## Adding New Tests

1. Create test script with `test-` prefix
2. Make it executable: `chmod +x test-new-feature.sh`
3. Include in appropriate test runner category
4. Test should exit with 0 on success, non-zero on failure

## Test Design Principles

- **Isolation**: Tests should clean up their own state
- **Independence**: Tests should not depend on each other
- **Clarity**: Test output should clearly indicate pass/fail
- **Speed**: Tests should run quickly (under 30 seconds)
- **Safety**: Tests should not modify production state

## Manual Testing

For full system testing, manually verify:

```bash
# Run monitor in foreground with verbose logging
./bin/vpn-monitor -f -v

# In another terminal, trigger disconnection
expressvpn disconnect

# Watch for auto-reconnect in logs
tail -f logs/vpn-monitor-*.log
```

---

## Integration & System Tests

### Integration Tests
- `test-suspend-monitoring.sh` - Suspend and monitoring integration
- `test-suspend-cli.sh` - CLI-level suspend/resume
- `test-suspend-resume.sh` - Full suspend/resume with daemon
- `test-integration-suspend-resume.sh` - Complete suspend/resume contract
- `test-max-failures-recovery.sh` - Max failures recovery with network reset
- `test-network.sh` - Network adapter operations
- `test-sudoers-validation.sh` - Sudoers configuration validation
- `test-systemd-lifecycle.sh` - Systemd service lifecycle (Tier A: file validation, Tier B: daemon signal contract, Tier C: user systemd)
- `test-auto-reconnect-mock.sh` - Mock-based auto-reconnect E2E test
- `test-install.sh` - Installation and configuration tests
- `test-real-recovery.sh` - Interactive real recovery test

### Running Integration Tests

```bash
# Run all integration tests
./tests/run-all-tests.sh

# Run specific integration test
./tests/test-suspend-resume.sh
./tests/test-auto-reconnect-mock.sh
```

---

## Production E2E Testing

### Automated Production E2E Tests

**File**: `test-production-e2e.sh`

Production E2E tests validate system behavior in a real production environment with actual dependencies (ExpressVPN CLI, systemd, network). These tests are more comprehensive but require specific prerequisites.

### Prerequisites Checklist

- [ ] ExpressVPN installed and activated
- [ ] Valid VPN subscription
- [ ] Network connectivity available
- [ ] Systemd installed and running
- [ ] Sudo access configured (for network reset tests)
- [ ] Log directory has sufficient space
- [ ] No conflicting VPN processes running

### Running Production E2E Tests

```bash
# Run all production E2E tests (requires --production flag)
./tests/test-production-e2e.sh --production

# Run with verbose output
./tests/test-production-e2e.sh --production --verbose

# Run specific test category
./tests/test-production-e2e.sh --production --category service-lifecycle
./tests/test-production-e2e.sh --production --category vpn-monitoring
./tests/test-production-e2e.sh --production --category failure-recovery
./tests/test-production-e2e.sh --production --category suspend-resume
./tests/test-production-e2e.sh --production --category log-management
./tests/test-production-e2e.sh --production --category config-validation

# Skip tests requiring sudo
./tests/test-production-e2e.sh --production --skip-sudo
```

### Test Categories

1. **Service Lifecycle** (3 tests)
   - Service install and start
   - Service stop and restart
   - Service persistence across reboot

2. **VPN Connection Monitoring** (4 tests)
   - Initial connection and monitoring
   - VPN disconnect detection
   - Health check failure handling
   - Persistent connection stability

3. **Failure Recovery** (3 tests)
   - Max failures triggers recovery
   - Network adapter reset recovery
   - Suspend during recovery

4. **Suspend/Resume Integration** (2 tests)
   - Suspend during active connection
   - Concurrent suspend/resume operations

5. **Log Management** (2 tests)
   - Log rotation
   - Log disk space handling

6. **Configuration Validation** (2 tests)
   - Config reload via SIGUSR1
   - Invalid config handling

### Manual Production Validation

**File**: `test-live-vpn.md`

For scenarios that cannot be automated safely, see the manual production validation guide:

```bash
# View manual test scenarios
cat tests/test-live-vpn.md
```

Manual test scenarios include:
- Network interruption recovery
- VPN server outage
- System resource exhaustion
- Long-running stability (24 hours)
- Concurrent operations
- Edge cases

### Running Production Tests via Test Runner

```bash
# Include production E2E tests in full test suite
./tests/run-all-tests.sh --production

# Production tests are skipped by default without --production flag
./tests/run-all-tests.sh
```