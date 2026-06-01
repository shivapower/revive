# VPN Monitor Recovery Tests

This directory contains test scripts for validating the max failures recovery functionality with sudoers integration.

## Test Scripts

### manual-test-recovery.sh
Interactive manual testing script that allows:
- Simulating max failures threshold and triggering recovery
- Testing different recovery actions (sleep, reset, both)
- Installing sudoers configuration
- Checking sudoers status
- Running the full automated test suite

Usage:
```bash
./tests/manual-test-recovery.sh
```

### test-sudoers-validation.sh
Comprehensive sudoers validation test that checks:
- Root/user detection
- Network module initialization
- Sudo access for network commands
- Network adapter detection
- Network cache flushing
- Recovery function availability
- Sudoers file installation validation
- Sudoers template syntax validation

Usage:
```bash
./tests/test-sudoers-validation.sh
```

### test-real-recovery.sh
Real-world recovery test that:
- Checks current VPN status
- Simulates reaching max failures threshold
- Triggers actual recovery based on configuration
- Verifies recovery events in logs
- Demonstrates integration with VPN monitoring system

Usage:
```bash
./tests/test-real-recovery.sh
```

## Running Tests

### Before Running Tests

1. Ensure VPN monitor is NOT running (stop it first)
   ```bash
   sudo systemctl stop vpn-monitor
   ```

2. Configure recovery settings in `etc/vpn-monitor.conf`
   ```bash
   MAX_TOTAL_FAILURES=3  # Low threshold for quick testing
   MAX_FAILURES_ACTION=reset  # or "both" or "sleep"
   NETWORK_RESET_ENABLED=true
   ```

3. Install sudoers configuration
   ```bash
   sudo ./bin/install-vpn-monitor --install-sudoers
   ```

4. Verify sudoers installation
   ```bash
   sudo visudo -c /etc/sudoers.d/vpn-monitor
   ```

## After Running Tests

### Check Recovery Logs

View recovery events in logs:
```bash
sudo journalctl -u vpn-monitor -f
```

Filter for recovery events:
```bash
sudo journalctl -u vpn-monitor | grep -i "recovery\|max failures"
```

### Reset Failure Counter

Reset the failure counter:
```bash
# Edit state file
echo "0" > var/state/total_failures

# Or use the reset function in manual test:
./tests/manual-test-recovery.sh
# Select option 6
```

## Troubleshooting

### Sudoers Not Working

If network reset fails with "Root privileges required":
1. Check sudoers file exists: `ls -la /etc/sudoers.d/vpn-monitor`
2. Validate syntax: `sudo visudo -c /etc/sudoers.d/vpn-monitor`
3. Reinstall: `sudo ./bin/install-vpn-monitor --install-sudoers`

### Recovery Not Triggered

If recovery doesn't trigger after reaching threshold:
1. Check `MAX_TOTAL_FAILURES` value in config
2. Verify `MAX_FAILURES_ACTION` is set correctly
3. Check logs for threshold detection
4. Verify retry state file: `cat var/state/total_failures`

### Network Adapter Issues

If adapter detection fails:
1. Check available adapters: `ip -o link show` or `ifconfig -a`
2. Verify adapter pattern: `NETWORK_ADAPTER_PATTERN` in config
3. Test network module: `./tests/test-max-failures-recovery.sh`

### Config Validation Failed

If config validation errors occur:
1. Check `etc/vpn-monitor.conf` syntax
2. Verify no typos in key names
3. Check valid values for `MAX_FAILURES_ACTION` (sleep, reset, both)
4. Check boolean format for `NETWORK_RESET_ENABLED` (true/false)
