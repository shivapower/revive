# lib/connection.sh — Design

## Purpose
ExpressVPN CLI interface: wraps all `expressvpnctl` commands, manages connection lifecycle (connect/disconnect/wait), monitors connection state changes.

## Key Data Structures

| Name | Type | Scope | Description |
|------|------|-------|-------------|
| `STATE_DISCONNECTED` | `readonly` string | Global | "Disconnected" |
| `STATE_CONNECTING` | `readonly` string | Global | "Connecting" |
| `STATE_CONNECTED` | `readonly` string | Global | "Connected" |
| `STATE_INTERRUPTED` | `readonly` string | Global | "Interrupted" |
| `STATE_RECONNECTING` | `readonly` string | Global | "Reconnecting" |
| `STATE_DISCONNECTING_TO_RECONNECT` | `readonly` string | Global | "DisconnectingToReconnect" |
| `STATE_DISCONNECTING` | `readonly` string | Global | "Disconnecting" |
| `EXPRESSVPN_CMD` | mutable string | Global | Path to CLI (default: `expressvpnctl`) |
| `CONNECT_TIMEOUT` | int | Global | Max seconds for connect operation (default: 30) |
| `CHECK_TIMEOUT` | int | Global | Max seconds for status queries (default: 10) |
| `BACKGROUND_MODE` | bool | Global | Whether background mode is enabled |

## ExpressVPN State Machine
```
Disconnected ──connect──▶ Connecting ──success──▶ Connected
     ▲                       │                      │
     │                       │failure               │interruption
     │                       ▼                      ▼
     │                   Disconnected          Interrupted
     │                                            │
     └────────────────────────────────────────────┘
                                                  
Connected ──reconnect──▶ DisconnectingToReconnect ──▶ Reconnecting ──▶ Connecting
Connected ──disconnect─▶ Disconnecting ──▶ Disconnected
```

## Key Procedures

### Initialization (`init_connection`)
```
init_connection(expressvpn_cmd, background_mode, check_timeout, connect_timeout)
  1. Set globals
  2. Validate command exists
  3. If BACKGROUND_MODE=true → enable_background_mode()
```

### State Queries
```
get_connection_state() → state_string
  timeout CHECK_TIMEOUT expressvpnctl get connectionstate
  Parse output for valid state enum value
  Falls back to "Disconnected" on error

is_connected()    → 0 if state == Connected
is_disconnected()  → 0 if state == Disconnected
is_connecting()    → 0 if state in (Connecting, Reconnecting)
```

### Connection Lifecycle (`connect_to_region`)
```
connect_to_region(region, timeout)
  1. Log "[VPN-MONITOR-INIT] Initiating connection to $region"
  2. Build command: expressvpnctl connect ["region"|smart]
  3. Execute with timeout
  4. Wait loop: check is_connected() every 1s up to timeout
     - Success → log_connection_success, return 0
     - Disconnected detected → return 1 (connection failed)
     - Timeout → return 1
```

### Disconnection (`disconnect_vpn`)
```
disconnect_vpn()
  1. timeout CHECK_TIMEOUT expressvpnctl disconnect
  2. Wait loop: check is_disconnected() up to CHECK_TIMEOUT
  3. Return 0 on confirmed disconnect
```

### Information Queries
- `get_current_region()`: `expressvpnctl get region` — parses region string
- `get_available_regions()`: `expressvpnctl get regions` — parses `xx-name-N` pattern, falls back to line-by-line
- `get_vpn_ip()`: `expressvpnctl get vpnip` — extracts IPv4 via regex
- `get_public_ip()`: `expressvpnctl get pubip` — extracts IPv4 via regex
- `get_status_summary()`: `expressvpnctl status` — raw output

### Event Monitoring (`monitor_connection_state`)
```
monitor_connection_state()
  1. Start coproc: expressvpnctl monitor connectionstate
  2. Read lines from coproc output fd
  3. Match valid state enum → echo state to stdout
  4. On exit: kill coproc, wait
```

### Event Monitoring (`monitor_connection_state`)
```
monitor_connection_state()
  1. Start coproc: expressvpnctl monitor connectionstate
  2. Read lines from coproc output fd
  3. Match valid state enum → echo state to stdout
  4. On exit: kill coproc, wait
```

### Connectivity Test (`test_connectivity`)
```
test_connectivity(host, timeout)
  ping -c 1 -W timeout host → return 0/1
```

### State Wait (`wait_for_state`)
```
wait_for_state(target_state, timeout, interval)
  Poll get_connection_state() until match or timeout
```

### VPN State Logging (`log_vpn_state_info`)
```
log_vpn_state_info()
  Gets full status via expressvpnctl status
  Parses: state, region, protocol, network_lock, split_tunnel
  Gets vpn_ip + public_ip if connected
  Builds JSON: {state, region, protocol, network_lock, split_tunnel, vpn_ip, public_ip}
  Logs as log_event("VPN-STATE", json)
```

### Statistics (`get_connection_stats`)
Returns formatted multi-line string: State, Region (if connected), VPN/Public IP, Connectivity test result.
