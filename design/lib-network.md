# lib/network.sh — Design

## Purpose
Network adapter reset and recovery operations for VPN Monitor. Provides sudo-aware network reset functionality to recover from persistent failures.

## Key Data Structures

| Name | Type | Scope | Description |
|------|------|-------|-------------|
| `STATE_DIR` | string | Global | State directory path (required, set by daemon) |
| `NETWORK_RESET_ENABLED` | boolean | Global | Enable/disable network reset (default: true) |
| `NETWORK_RESET_TIMEOUT` | int | Global | Timeout for reset operations (default: 30) |
| `NETWORK_ADAPTER_PATTERN` | string | Global | Regex pattern for adapter matching (default: eth*|wlan*|en*|wl*) |
| `CURRENT_ADAPTER` | string | Global | Detected active network adapter |
| `SUDO_AVAILABLE` | boolean | Global | Whether sudo access is available |

## Key Procedures

### Initialization (`init_network`)
```
init_network()
  1. Read configuration globals (if set)
  2. Set defaults if not set
  3. Check sudo access with check_sudo_access()
  4. Detect active adapter with get_active_adapter()
  5. Log initialization status
```

### Sudo Execution (`run_sudo`)
```
run_sudo()
  If EUID == 0:
    Run command directly (root)
  Else:
    Run via sudo -n (no password prompt)
```

### Sudo Access Check (`check_sudo_access`)
```
check_sudo_access() → 0/1
  For each required command (/sbin/ip, /sbin/ip route, /sbin/ip link):
    If command exists:
      Run with --help via sudo
      If succeeds:
        Mark available
      Else:
        Mark unavailable
  Return true if all available, false otherwise
```

### Adapter Detection

```
get_network_adapters(pattern) → list
  Using ip command:
    ip -o link show | grep pattern

get_active_adapter() → adapter
  Using ip route:
    ip route show default | awk '/default/ {print $5}'
```

### Network Cache Flush (`flush_network_cache`)
```
flush_network_cache()
  Run: ip route flush cache
  Log success/failure
```

### Adapter Reset (`reset_network_adapter`)
```
reset_network_adapter(adapter)
  1. Validate adapter parameter
  2. Log reset start with adapter name and current MAC (for debugging)
  3. Bring adapter down: run_sudo ip link set adapter down
  4. Flush network cache
  5. Bring adapter up: run_sudo ip link set adapter up
  6. Wait up to 5 seconds for adapter to be ready
  7. Verify adapter is UP: ip link show adapter | grep "state UP"
  8. Log completion
```

### Multiple Adapter Reset (`reset_network_adapters`)
```
reset_network_adapters()
  1. Check if reset is enabled
  2. Check sudo availability
  3. Get all matching adapters
  4. For each adapter:
       reset_network_adapter(adapter)
       Count successes/failures
  5. Log summary
```

### Max Failures Recovery (`handle_max_failures_recovery`)
```
handle_max_failures_recovery() → result
  Read MAX_FAILURES_ACTION from config (default: "sleep")
  Read TOTAL_FAILURES, MAX_TOTAL_FAILURES from globals
  Log action being taken

  If action == "sleep" or action == "both":
    Sleep MAX_FAILURES_WAIT_TIME seconds

  If action == "reset" or action == "both":
    If NETWORK_RESET_ENABLED == true:
      reset_network_adapters()
    Else:
      Log warning that reset is disabled

  Log recovery completed
  Return 0 (success) or 1 (partial failure)
```

## Maintenance

- `test_network_reset()` - Internal test function for network operations

## Sudoers Configuration

For passwordless network reset operations, install:

```bash
sudo visudo -f /etc/sudoers.d/vpn-monitor
```

With content:

```bash
# VPN Monitor sudoers configuration
# This allows the vpn-monitor daemon (running as user gong)
# to execute specific network commands without password

gong ALL=(ALL) NOPASSWD: /sbin/ip, /sbin/ip link, /sbin/ip route
```

Validate syntax:

```bash
sudo visudo -c /etc/sudoers.d/vpn-monitor
```

## Integration Points

- **bin/vpn-monitor**: Sources `lib/network.sh` in library list
- **lib/monitoring.sh**: Calls `handle_max_failures_recovery()` when threshold reached
- **lib/config.sh**: Provides `MAX_FAILURES_ACTION` and `NETWORK_RESET_ENABLED` configuration

## Error Handling

- All sudo operations use `run_sudo()` wrapper
- Sudo unavailability is logged as warning, not fatal error
- Reset failures are logged but don't stop monitoring (system continues)
- Adapter detection failures log warning but don't fail initialization

## Security Considerations

- Network reset affects entire system connectivity
- Reset should be used cautiously with appropriate timeout
- Sudoers provides least-privilege access (only ip commands)
- Service runs as user, not root
