# Manual Production Validation Guide

This guide provides manual test scenarios for validating the VPN monitoring system in a real production environment. These tests require hands-on interaction with the system and are designed to catch issues that automated tests cannot.

## Prerequisites

- [ ] ExpressVPN installed and activated with valid credentials
- [ ] VPN monitoring system installed and configured
- [ ] Network connectivity available
- [ ] Access to terminal/command line
- [ ] Sudo access (for some tests)
- [ ] Understanding of system logs and process monitoring

## General Setup

Before running any manual tests:

```bash
# Navigate to project directory
cd /path/to/revive

# Check current VPN status
expressvpnctl status

# Stop any running VPN monitor instances
./bin/vpn-monitor -s

# Clear old logs if needed
rm -f logs/*.log
```

---

## Test Scenario 1: Network Interruption Recovery

### Purpose
Validate that the monitoring system correctly detects and recovers from network interruptions.

### Steps

1. **Start the monitoring daemon:**
   ```bash
   ./bin/vpn-monitor -f
   ```

2. **Verify monitoring is active:**
   - In another terminal: `./bin/vpn-monitor -s`
   - Should show "Monitoring: Running"
   - Check logs: `tail -f logs/vpn-monitor.log`

3. **Disconnect physical network:**
   - Unplug ethernet cable OR
   - Disable WiFi: `nmcli device disconnect <interface>`

4. **Observe daemon behavior:**
   - Check logs for disconnect detection
   - Verify reconnection attempts
   - Note the time to detection

5. **Reconnect network:**
   - Plug in cable OR
   - Re-enable WiFi: `nmcli device connect <interface>`

6. **Verify recovery:**
   - Daemon should detect network restoration
   - Reconnection should occur automatically
   - Monitoring should resume normally

### Expected Results
- Daemon detects network interruption within `MONITOR_INTERVAL`
- Reconnection attempts start automatically
- System recovers gracefully when network restored

### Failure Indicators
- Daemon crashes on network disconnect
- No reconnection attempts
- Logs show unhandled errors
- Monitoring doesn't resume after network restore

---

## Test Scenario 2: VPN Server Outage

### Purpose
Validate failover behavior when a VPN server becomes unavailable.

### Steps

1. **Connect to a specific (potentially problematic) region:**
   ```bash
   expressvpnctl connect us-west-2-seattle
   ```

2. **Start monitoring daemon:**
   ```bash
   ./bin/vpn-monitor -f
   ```

3. **Simulate server outage:**
   - Option A: Block VPN server IP via firewall
   - Option B: Manually disconnect and try to reconnect to same server
   - Option C: Use `expressvpnctl disconnect` repeatedly

4. **Monitor failover behavior:**
   - Check logs for region failure detection
   - Verify switch to different region
   - Confirm region blacklist working
   - Note number of failures before region switch

5. **Verify recovery:**
   - New region connection should succeed
   - Monitoring resumes normally
   - Old region temporarily blacklisted

### Expected Results
- Failed regions are detected and blacklisted
- System switches to alternative regions
- Blacklist prevents immediate retry of failed regions
- Monitoring continues seamlessly

### Failure Indicators
- System keeps retrying the same failed region
- No region blacklist mechanism working
- Monitoring stops after failures
- Excessive reconnection attempts

---

## Test Scenario 3: System Resource Exhaustion

### Purpose
Validate system behavior under high resource load.

### Steps

#### 3.1 High CPU Load

1. **Generate CPU load:**
   ```bash
   # Spawn CPU-intensive processes
   for i in {1..4}; do
       yes > /dev/null &
   done
   ```

2. **Start monitoring daemon:**
   ```bash
   ./bin/vpn-monitor -f
   ```

3. **Monitor system resources:**
   ```bash
   top -p $(cat var/state/vpn-monitor.pid)
   ```

4. **Verify daemon responsiveness:**
   - Check status: `./bin/vpn-monitor -s`
   - Suspend/resume: `./bin/vpn-monitor --suspend && ./bin/vpn-monitor --resume`
   - Monitor logs for errors

5. **Cleanup:**
   ```bash
   killall yes
   ```

#### 3.2 Memory Pressure

1. **Consume memory:**
   ```bash
   # Allocate memory (be careful!)
   malloc 1G  # or use stress tool: stress --vm 1 --vm-bytes 1G
   ```

2. **Start and monitor daemon as above**

3. **Verify no memory leaks:**
   - Monitor RSS over time
   - Check for OOM kills
   - Verify daemon continues functioning

### Expected Results
- Daemon remains responsive under load
- No memory leaks detected
- CPU usage stays within reasonable bounds
- Errors logged appropriately if resources exhausted

### Failure Indicators
- Daemon becomes unresponsive
- Memory usage grows continuously
- Processes killed by OOM killer
- No error logging when resources exhausted

---

## Test Scenario 4: Long-Running Stability

### Purpose
Validate system stability over extended periods.

### Steps

1. **Initial setup:**
   ```bash
   # Start daemon in background with logging
   nohup ./bin/vpn-monitor -f > logs/stability-test.log 2>&1 &
   echo $! > var/stability-test.pid
   ```

2. **Monitor over 24 hours:**
   ```bash
   # Resource monitoring (sample every 5 minutes)
   while true; do
       echo "$(date): $(ps -p $(cat var/state/vpn-monitor.pid) -o pid,rss,vsz,pcpu,pmem)"
       sleep 300
   done > resources.log &
   ```

3. **Periodic checks:**
   - Every hour: `./bin/vpn-monitor -s`
   - Review logs for errors/warnings
   - Check VPN status: `expressvpnctl status`

4. **Analyze results after 24 hours:**
   ```bash
   # Check for crashes
   grep -i "fatal\|panic\|abort" logs/stability-test.log

   # Check for disconnects
   grep "Disconnected" logs/stability-test.log | wc -l

   # Check memory trend
   awk '{print $3}' resources.log | plot

   # Verify log rotation
   ls -lh logs/*.log
   ```

### Expected Results
- No crashes or unexpected exits
- Memory usage stable (no leaks)
- Reasonable number of disconnects (network-dependent)
- Log rotation working correctly
- System continues monitoring after 24 hours

### Failure Indicators
- Daemon crashed during test period
- Memory leak detected (RSS growing)
- Excessive disconnects
- Logs not rotating
- Monitoring stopped unexpectedly

---

## Test Scenario 5: Concurrent Operations

### Purpose
Validate system behavior under concurrent CLI operations.

### Steps

1. **Start daemon:**
   ```bash
   ./bin/vpn-monitor -f
   ```

2. **Test concurrent suspend/resume:**
   ```bash
   # In multiple terminals, run rapid suspend/resume
   for i in {1..10}; do
       ./bin/vpn-monitor --suspend &
       ./bin/vpn-monitor --resume &
       sleep 0.1
   done
   ```

3. **Test concurrent status queries:**
   ```bash
   for i in {1..20}; do
       ./bin/vpn-monitor -s &
   done
   ```

4. **Test concurrent config changes:**
   ```bash
   # Modify config in loop
   for i in {1..5}; do
       sed -i "s/MONITOR_INTERVAL=.*/MONITOR_INTERVAL=$((10 + i))/" etc/vpn-monitor.conf
       kill -USR1 $(cat var/state/vpn-monitor.pid)
       sleep 1
   done
   ```

5. **Verify system integrity:**
   - Check daemon is still running
   - Verify state file consistency
   - Check for race conditions in logs
   - Ensure PID file still valid

### Expected Results
- All operations complete without hanging
- No race conditions or deadlocks
- State remains consistent
- PID file and lock file intact
- Logs show sequential, not concurrent, state changes

### Failure Indicators
- Deadlock (daemon unresponsive)
- Stale PID file
- Corrupted state files
- Race condition errors in logs
- Concurrent operations causing crashes

---

## Test Scenario 6: Edge Cases

### 6.1 Startup During VPN Connected

1. Connect VPN manually: `expressvpnctl connect`
2. Start daemon: `./bin/vpn-monitor -f`
3. Verify daemon doesn't disrupt existing connection

### 6.2 Startup During VPN Disconnected

1. Disconnect VPN: `expressvpnctl disconnect`
2. Start daemon: `./bin/vpn-monitor -f`
3. Verify auto-connect to a region

### 6.3 Configuration File Corruption

1. Corrupt config file: `echo "invalid" > etc/vpn-monitor.conf`
2. Try to start daemon
3. Verify graceful error handling

### 6.4 Log Directory Full

1. Fill log directory: `dd if=/dev/zero of=logs/fill.log bs=1M count=1000`
2. Start daemon
3. Verify logging handles disk space gracefully

### 6.5 Signal Storm

1. Start daemon
2. Send rapid signals:
   ```bash
   for sig in TERM INT USR1 USR1 USR1 TERM; do
       kill -$sig $(cat var/state/vpn-monitor.pid)
       sleep 0.1
   done
   ```
3. Verify clean shutdown

---

## Reporting Results

For each test scenario, document:

1. **Test Environment:**
   - OS version
   - ExpressVPN version
   - VPN monitoring system version
   - Network type (WiFi/Ethernet)

2. **Test Results:**
   - Pass/Fail
   - Deviations from expected behavior
   - Timestamps of key events

3. **Observations:**
   - Performance metrics
   - Resource usage
   - Error messages
   - Unexpected behavior

4. **Issues Found:**
   - Bug description
   - Steps to reproduce
   - Impact assessment
   - Suggested fix

---

## Safety Precautions

- **Backup configuration** before modifying
- **Test in staging environment** first if possible
- **Have recovery plan** for system state
- **Monitor system resources** during tests
- **Stop tests immediately** if system becomes unstable
- **Document all changes** for rollback

---

## Automation Opportunities

Consider automating these scenarios using:
- Expect scripts for CLI interaction
- Network simulation tools (tc, iptables)
- Resource generation tools (stress, dd)
- Log analysis scripts
- Monitoring and alerting integration
