# VPN Monitoring System

A robust shell script solution for monitoring ExpressVPN connection status and automatically reconnecting when disconnected. Provides 24/7 real-time monitoring with smart retry logic and comprehensive logging.

**Latest Updates**: All integration tests now pass with flexible path configuration using `VPN_MONITOR_HOME` environment variable.

## Features

- **24/7 Real-time Monitoring**: Event-based monitoring using `expressvpnctl monitor connectionstate` with polling fallback
- **Automatic Reconnection**: Reconnects automatically when VPN disconnects or connection is interrupted
- **Smart Region Selection**: Random region selection from configured list with failure tracking
- **Retry Logic**: Exponential backoff retry with configurable limits and blacklisting
- **Comprehensive Logging**: Structured logging with daily rotation and 30-day retention
- **Health Checking**: Periodic connectivity tests to ensure VPN is working properly
- **System Integration**: Systemd service for reliable 24/7 operation
- **Modular Design**: Clean separation of concerns with reusable library modules
- **Flexible Path Configuration**: `VPN_MONITOR_HOME` environment variable for easy deployment
- **Comprehensive Testing**: 16+ integration tests with automatic path configuration

## Architecture

```
{PROJECT_ROOT}/                          # Default: /home/gong/revive, configurable via VPN_MONITOR_HOME
├── bin/                                 # Main executable scripts
│   ├── vpn-monitor                     # CLI for status, events, suspend/resume
│   ├── vpn-monitord                    # Long-running monitoring daemon
│   ├── rotate-logs                     # Log rotation helper
│   └── install-vpn-monitor              # Installation script
├── lib/                                 # Library functions
│   ├── constants.sh                    # Shared VPN state constants
│   ├── utils.sh                        # Core utilities
│   ├── config.sh                       # Configuration loading with VPN_MONITOR_HOME support
│   ├── logging.sh                      # Structured logging
│   ├── connection.sh                   # ExpressVPN CLI interface
│   ├── regions.sh                      # Region management
│   ├── retry.sh                        # Retry logic
│   └── monitoring.sh                   # Monitoring state machine
├── etc/                                 # Configuration
│   ├── vpn-monitor.conf                # Main configuration (uses relative paths)
│   ├── regions.list                    # Available VPN regions
│   ├── preferred.list                  # Preferred regions (optional)
│   └── logrotate-vpn-monitor           # Logrotate config
├── logs/                                # Logs with daily rotation
├── var/                                 # Runtime state
│   └── state/                          # Failure counts, current region
├── systemd/                            # System integration
│   └── vpn-monitor.service             # Service file (requires path customization)
├── tests/                               # Comprehensive test suite
│   ├── run-all-tests.sh                # Run all integration tests
│   ├── run-quick-tests.sh              # Run essential tests only
│   ├── test-config.sh                  # Configuration system tests
│   ├── test-logging.sh                 # Logging system tests
│   ├── test-connection.sh              # Connection management tests
│   ├── test-retry.sh                   # Retry logic tests
│   └── [15+ more test files]           # Full test coverage
└── CLAUDE.md                           # Claude Code project instructions
```

**Path Flexibility**: The system uses `VPN_MONITOR_HOME` environment variable (default: `/home/gong/revive`) for all path resolution. Configuration files use relative paths for portability.

## Prerequisites

1. **ExpressVPN**: Must be installed and configured with valid credentials
2. **Bash 4.0+**: Required for associative arrays and other features
3. **Systemd**: For service integration (optional)
4. **Logrotate**: For automatic log rotation (optional)
5. **Basic Utilities**: `grep`, `awk`, `sed`, `date`, `flock`

### Environment Configuration

The system uses the `VPN_MONITOR_HOME` environment variable for path resolution:
- **Default**: `/home/gong/revive`
- **Override**: `export VPN_MONITOR_HOME=/custom/path`
- **Configuration**: All paths in `etc/vpn-monitor.conf` are relative to this directory

For testing and development, the variable is automatically set to the current directory.

## Installation

### Quick Installation

```bash
# Clone or extract the project to your desired location
git clone <repository> /path/to/vpn-monitor
cd /path/to/vpn-monitor

# Run the installation script (includes automatic verification)
./bin/install-vpn-monitor --install

# For verbose output during installation
./bin/install-vpn-monitor --install --verbose
```

**Note**: By default, the system expects to run from `/home/gong/revive`. To use a different location:
```bash
export VPN_MONITOR_HOME=/path/to/your/installation
./bin/install-vpn-monitor --install
```

**Installation includes**:
- Configuration files (with defaults)
- Directory structure
- File permissions
- Systemd service (if running as root)
- Automatic verification of installation

### Manual Installation

1. **Create directory structure**:
   ```bash
   mkdir -p {bin,lib,etc,logs,var/state,systemd,test}
   ```

2. **Make scripts executable**:
   ```bash
   chmod +x bin/*.sh
   ```

3. **Configure ExpressVPN**:
   ```bash
   # Enable background mode
   expressvpnctl background enable
   
   # Get available regions
   expressvpnctl get regions > etc/expressvpn-regions.txt
   
   # Update regions.list with actual region names
   vi etc/regions.list
   ```

4. **Install systemd service** (optional):
   ```bash
   sudo cp systemd/vpn-monitor.service /etc/systemd/system/
   sudo systemctl daemon-reload
   sudo systemctl enable vpn-monitor.service
   ```

## Configuration

### Main Configuration (`etc/vpn-monitor.conf`)

Key configuration options (uses relative paths from `VPN_MONITOR_HOME`):

```bash
# ExpressVPN settings
EXPRESSVPN_CMD="expressvpnctl"
BACKGROUND_MODE="true"
CHECK_TIMEOUT=10
CONNECT_TIMEOUT=30

# Monitoring settings
MONITOR_INTERVAL=30
AUTO_RECONNECT="true"

# Region management (relative to VPN_MONITOR_HOME)
REGIONS_FILE="./etc/regions.list"
PREFERRED_FILE="./etc/preferred.list"
USE_PREFERRED_ONLY="false"
RANDOMIZE_REGIONS="true"
BLACKLIST_DURATION=3600
MAX_FAILURES_PER_REGION=3

# Retry logic
MAX_TOTAL_FAILURES=10
RETRY_DELAY_BASE=5
RETRY_DELAY_MAX=300
RESTART_COOLDOWN=300

# Logging (relative to VPN_MONITOR_HOME)
LOG_DIR="./logs"
LOG_LEVEL="INFO"  # DEBUG, INFO, WARN, ERROR
DEBUG_MODE="false"
LOG_RETENTION_DAYS=30
```

**Path Configuration**: All paths in configuration are relative to `VPN_MONITOR_HOME` (default: `/home/gong/revive`). Override via environment variable:
```bash
export VPN_MONITOR_HOME=/custom/path
./bin/vpn-monitord -f
```

### Regions List (`etc/regions.list`)

List available VPN regions in format: `country-city-number`

Example:
```
us-new-york-1
us-los-angeles-1
uk-london-1
de-frankfurt-1
sg-singapore-1
```

To get actual regions from ExpressVPN:
```bash
expressvpnctl get regions
```

## Usage

### Run Monitoring Daemon

```bash
# Run in foreground (for debugging)
./bin/vpn-monitord -f

# Run as daemon
./bin/vpn-monitord

# Check daemon status
./bin/vpn-monitor -s

# Show connection time (current or last completed session)
./bin/vpn-monitor -t

# Suspend monitoring
./bin/vpn-monitor --suspend

# Resume monitoring
./bin/vpn-monitor --resume

# Stop daemon (send SIGTERM)
kill $(cat var/state/vpn-monitor.pid)
```

### Manage Logs

```bash
# Rotate logs
./bin/rotate-logs --rotate

# Clean up old logs (keep last 30 days)
./bin/rotate-logs --cleanup

# Clean up logs older than 7 days
./bin/rotate-logs --cleanup --days 7

# Show log statistics
./bin/rotate-logs --stats

# List log files
./bin/rotate-logs --list
```

### Systemd Service

```bash
# Start service
sudo systemctl start vpn-monitor

# Stop service
sudo systemctl stop vpn-monitor

# Check status
sudo systemctl status vpn-monitor

# View logs
sudo journalctl -u vpn-monitor -f

# Enable auto-start on boot
sudo systemctl enable vpn-monitor
```

## Monitoring Logic

### Connection States

The system handles all ExpressVPN connection states:
- **Disconnected**: No active VPN connection
- **Connecting**: Connection attempt in progress
- **Connected**: Successfully connected to VPN
- **Interrupted**: Connection lost unexpectedly
- **Reconnecting**: Attempting to reconnect
- **DisconnectingToReconnect**: Preparing to reconnect
- **Disconnecting**: Normal disconnect in progress

### Reconnection Logic

1. **Detection**: Monitors for "Disconnected" or "Interrupted" states
2. **Retry Check**: Verifies retry limits haven't been exceeded
3. **Region Selection**: Randomly selects from available regions
4. **Connection Attempt**: Attempts to connect with timeout
5. **Failure Handling**: Records failures, blacklists failed regions
6. **Service Restart**: Restarts ExpressVPN service if max failures reached

### Health Checking

When connected, the system periodically tests connectivity to:
- `8.8.8.8` (Google DNS)
- `1.1.1.1` (Cloudflare DNS)
- `google.com`

If multiple tests fail, triggers reconnection.

## Logging

### Log Files

- **Location**: `logs/` directory
- **Format**: `script-name-YYYY-MM-DD.log`
- **Rotation**: Daily automatic rotation
- **Retention**: 30 days (configurable)

### Log Levels

- **DEBUG**: Detailed debugging information
- **INFO**: Normal operational messages
- **WARN**: Warning conditions
- **ERROR**: Error conditions

### Log Format

```
[YYYY-MM-DD HH:MM:SS] [LEVEL] Message
```

Example:
```
[2026-04-12 10:30:45] [INFO] VPN state changed: Disconnected -> Connecting
[2026-04-12 10:30:50] [INFO] VPN connected to us-new-york-1 (took 5s)
```

## Testing

### Comprehensive Test Suite

The project includes a complete test suite with 16+ integration tests covering all functionality:

```bash
# Run all tests (includes timeout and categorization)
./tests/run-all-tests.sh

# Run essential tests only (quick verification)
./tests/run-quick-tests.sh

# Individual test categories
./tests/test-config.sh         # Configuration system
./tests/test-logging.sh        # Logging system
./tests/test-connection.sh     # Connection management
./tests/test-retry.sh          # Retry logic
./tests/test-monitoring.sh     # Monitoring system
./tests/test-regions.sh        # Region management
./tests/test-suspend-basic.sh  # Suspend/resume functionality
```

### Test Features

- **Automatic path configuration**: Tests use `VPN_MONITOR_HOME` environment variable
- **Timeout protection**: 30-second timeout per test
- **Categorized results**: Tests grouped by functionality (core, monitoring, failure handling, region selection)
- **Clean state management**: Tests clean up state files automatically
- **Detailed reporting**: Pass/fail summary with exit codes

### Running Tests in Different Environments

```bash
# Test in current directory (development)
export VPN_MONITOR_HOME=$(pwd)
./tests/run-all-tests.sh

# Test with custom installation path
export VPN_MONITOR_HOME=/path/to/installation
./tests/run-all-tests.sh
```

### Manual Testing

1. **Start monitoring in foreground**:
   ```bash
   ./bin/vpn-monitord -f -v
   ```

2. **Manually disconnect VPN**:
   ```bash
   expressvpnctl disconnect
   ```

3. **Observe reconnection**:
   - Check logs for state changes
   - Verify automatic reconnection
   - Monitor retry attempts

## Troubleshooting

### Common Issues

1. **ExpressVPN not found**:
   ```
   ERROR: ExpressVPN command not found: expressvpnctl
   ```
   **Solution**: Install ExpressVPN and ensure `expressvpnctl` is in PATH.

2. **Cannot find region**:
   ```
   ERROR: Cannot find region "us-new-york-1"
   ```
   **Solution**: Update `etc/regions.list` with actual region names from `expressvpnctl get regions`.

3. **Permission denied or path issues**:
   ```
   ERROR: Failed to create directory: /home/gong/revive/logs
   ```
   **Solution**: 
   - Check directory permissions and ownership
   - Set `VPN_MONITOR_HOME` environment variable to correct path:
     ```bash
     export VPN_MONITOR_HOME=/path/to/revive
     ```
   - Ensure configuration uses relative paths (`./logs`, `./var/state`, etc.)

4. **Daemon already running**:
   ```
   ERROR: Daemon is already running (PID: 12345)
   ```
   **Solution**: Stop existing daemon: `kill $(cat var/state/vpn-monitor.pid)`

### Debug Mode

Enable debug mode for detailed logging:

```bash
# Set in configuration
DEBUG_MODE="true"
LOG_LEVEL="DEBUG"

# Or run with verbose flag
./bin/vpn-monitor -f -v
```

### Checking Logs

```bash
# View current log
tail -f logs/vpn-monitor-$(date +%Y-%m-%d).log

# Search for errors
grep -i error logs/*.log

# Check systemd logs
sudo journalctl -u vpn-monitor -f
```

## Development

### Adding New Features

1. **Create library module** in `lib/` directory
2. **Update configuration** in `etc/vpn-monitor.conf`
3. **Add test script** in `test/` directory
4. **Update installation script** if needed
5. **Update documentation**

### Code Style

- Use `#!/bin/bash` shebang
- Declare variables with `local` in functions
- Use `declare -g` for global variables
- Quote all variable expansions
- Use `[[ ]]` for conditionals
- Include error handling and logging

### Testing and Development

```bash
# Run comprehensive test suite
./tests/run-all-tests.sh

# Run quick tests for fast verification
./tests/run-quick-tests.sh

# Test with actual ExpressVPN
./bin/vpn-monitor --test

# Development testing with custom paths
export VPN_MONITOR_HOME=$(pwd)
./tests/run-all-tests.sh
```

**Test-Driven Development**: All 16+ integration tests pass with flexible path configuration using `VPN_MONITOR_HOME` environment variable.

## License

This project is provided as-is for personal use. No warranty is provided.

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make changes with tests
4. Submit a pull request

## Support

For issues and questions:
1. Check the troubleshooting section
2. Review logs for error messages
3. Enable debug mode for more information
4. Test with `--test` flag to identify issues