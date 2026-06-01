# lib/constants.sh Design

## Purpose
Shared VPN state constants used across multiple modules to ensure consistency and maintainability.

## Responsibilities
- Define all ExpressVPN connection state constants
- Provide composite patterns for state matching
- Serve as single source of truth for state values

## Constants Defined

### Connection States
- `STATE_DISCONNECTED="Disconnected"`
- `STATE_CONNECTING="Connecting"`
- `STATE_CONNECTED="Connected"`
- `STATE_INTERRUPTED="Interrupted"`
- `STATE_RECONNECTING="Reconnecting"`
- `STATE_DISCONNECTING_TO_RECONNECT="DisconnectingToReconnect"`
- `STATE_DISCONNECTING="Disconnecting"`
- `STATE_UNKNOWN="Unknown"`

### Composite Patterns
- `STATE_ALL_PATTERN` - Regex pattern matching all known states

## Dependencies
- **None** - Pure constants file with no external dependencies

## Used By
- `lib/connection.sh` - Connection management functions
- `lib/monitoring.sh` - State machine logic
- `bin/vpn-monitor` - Connection time display and status checks

## Design Principles
- **Single Source of Truth**: All state constants defined in one place
- **No Dependencies**: Pure constants file for maximum reusability
- **Readonly**: All constants declared as readonly to prevent modification
- **Consistent Naming**: All constants follow STATE_* naming convention

## Benefits
- **Maintainability**: State changes only need updates in one file
- **Consistency**: All modules use identical state values
- **Decoupling**: Lightweight dependency for modules that only need constants
- **Type Safety**: Constants prevent typos in state comparisons