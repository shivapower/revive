# lib/config.sh — Design

## Purpose
Configuration management: default values, loading from file, runtime get/set, validation, persistence, and reload. Single source of truth for all tunable parameters.

## Key Data Structures

| Name | Type | Scope | Description |
|------|------|-------|-------------|
| `VPN_MONITOR_HOME` | string | Global | Root directory; set by main script or auto-detected from lib/ location |
| `CONFIG_DEFAULTS` | associative array | Global | ~40 default key/value pairs organized by category |
| `CONFIG` | associative array | Global | Runtime configuration; initialized from defaults then overridden by file |

### Path Resolution
The library checks if `VPN_MONITOR_HOME` is already set by the caller (main script). If not, it falls back to auto-detection:

```bash
if [[ -z "$VPN_MONITOR_HOME" ]]; then
    VPN_MONITOR_HOME="$(cd "$SCRIPT_DIR/.." && pwd)"
fi
```

This allows libraries to be used standalone (for testing) while ensuring consistent path resolution when called from the main daemon.

### CONFIG_DEFAULTS Categories

| Category | Keys |
|----------|------|
| General | `MONITOR_INTERVAL`, `LOG_LEVEL`, `LOG_DIR`, `STATE_DIR` |
| Connection | `MAX_FAILURES_PER_REGION`, `MAX_TOTAL_FAILURES`, `MAX_FAILURES_WAIT_TIME`, `MAX_FAILURES_ACTION`, `NETWORK_RESET_ENABLED`, `RETRY_DELAY_BASE`, `RETRY_DELAY_MAX`, `BLACKLIST_DURATION` |
| Region | `REGIONS_FILE`, `PREFERRED_FILE`, `USE_PREFERRED_ONLY`, `RANDOMIZE_REGIONS` |
| ExpressVPN | `EXPRESSVPN_CMD`, `BACKGROUND_MODE`, `CHECK_TIMEOUT`, `CONNECT_TIMEOUT` |
| Monitoring | `HEALTH_CHECK_ENABLED`, `HEALTH_CHECK_INTERVAL`, `HEALTH_CHECK_HOSTS`, `AUTO_RECONNECT` |
| Logging | `LOG_RETENTION_DAYS`, `LOG_COMPRESSION` |
| Advanced | `LOCK_TIMEOUT`, `DEBUG_MODE` |

## Key Procedures

### Initialization (`init_config` → `load_config` → `validate_config`)
```
init_config(config_file)
  load_config(file)
    │ 1. Populate CONFIG from CONFIG_DEFAULTS
    │ 2. Read file line-by-line, skip comments/blanks
    │ 3. Parse KEY=VALUE, strip quotes, remove inline comments
    │ 4. Path resolution: if value doesn't start with '/', prepend VPN_MONITOR_HOME
    │ 5. Override CONFIG entries
    │ 6. export all keys as environment variables
    │ 7. validate_directories()
    └─ validate_config()
         Validates numeric keys (regex ^[0-9]+$)
         Validates boolean keys (true/false only)
         Validates LOG_LEVEL enum (DEBUG|INFO|WARN|ERROR)
         Validates MAX_FAILURES_ACTION enum (sleep|reset|both)
         Validates required commands exist
```

**Path Resolution:** Config values that don't start with `/` are treated as relative paths and resolved relative to `VPN_MONITOR_HOME`. This allows portable configs like `LOG_DIR="logs"` that work regardless of project location.

### Runtime Access (`get_config`, `set_config`)
```
get_config(key, default) → value
  Returns CONFIG[key] or default or error

set_config(key, value)
  Updates CONFIG associative array in memory
  Re-exports as environment variable
```

### Persistence (`save_config`)
```
save_config(file)
  1. Create timestamped backup of existing file
  2. Write categorized config sections with header comments
  3. Numeric values unquoted, strings quoted
```

### Reload (`reload_config`)
```
reload_config(file)
  unset CONFIG → declare -gA CONFIG → load_config → validate_config
```

### Display (`print_config_summary`)
Groups keys by category, prints formatted table to stdout.
