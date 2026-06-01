# lib/logging.sh — Design

## Purpose
Structured logging system with leveled output (DEBUG/INFO/WARN/ERROR), daily log rotation, log file management, and event logging with standardized format.

## Key Data Structures

| Name | Type | Scope | Description |
|------|------|-------|-------------|
| `LOG_FILE` | mutable string | Global | Path to today's dated log file |
| `LOG_LEVEL_INT` | int (0-3) | Global | Current log level threshold |
| `LOG_LEVEL_STRINGS` | associative array | Global | Map: 0→DEBUG, 1→INFO, 2→WARN, 3→ERROR |
| `LOG_COMPRESSION` | bool | Global | Whether to gzip archived logs |
| `LOG_RETENTION_DAYS` | int | Global | Days to keep archived logs |

## Key Procedures

### Initialization (`init_logging`)
```
init_logging(log_dir, log_level, script_name)
  1. validate_directory(log_dir)
  2. LOG_LEVEL_INT = log_level_to_int(log_level)
  3. LOG_FILE = "{log_dir}/{script_name}-{YYYY-MM-DD}.log"
  4. ln -sf LOG_FILE → {log_dir}/{script_name}.log (current symlink)
  5. Write header: timestamp, level, PID, user, hostname
```

### Core Write (`write_log`)
```
write_log(level, message)
  1. If log_level_to_int(level) < LOG_LEVEL_INT → skip (return 0)
  2. Format: "[YYYY-MM-DD HH:MM:SS] [LEVEL] message"
  3. Append to LOG_FILE
  4. Console output based on level:
     ERROR → print_error, WARN → print_warning
     INFO → print_info, DEBUG → only if DEBUG_MODE=true
```

### Level Convenience Functions
`log_debug()`, `log_info()`, `log_warn()`, `log_error()` — each delegates to `write_log` with the appropriate level string.

### Domain-Specific Loggers
- `log_command(cmd, output, exit_code)`: logs command execution details at DEBUG
- `log_connection_state(old, new, region)`: "Connection state changed: X -> Y"
- `log_connection_attempt(region, attempt, max)`: "Connection attempt N/M to region"
- `log_connection_success(region, duration)`: "Connected successfully, took Xs"
- `log_connection_failure(region, error, attempt, max)`: dual ERROR lines
- `log_region_blacklisted(region, failures, duration)`: WARN level
- `log_region_whitelisted(region)`: INFO level
- `log_monitor_start(mode)` / `log_monitor_stop(reason)`: INFO level
- `log_health_check(host, success, latency)`: DEBUG on pass, WARN on fail
- `log_statistics(connections, failures, total_time, avg_connect_time)`: INFO level
- `log_event(type, description)`: `[EVENT-{type}] description` format

### Log Rotation (`rotate_log`)
```
rotate_log()
  1. Create archive/ subdirectory
  2. Find all {script}-*.log files
  3. Skip current date's file
  4. For older files: gzip + move to archive/ (or plain move)
  5. Delete archives older than LOG_RETENTION_DAYS
```

### Log Management Utilities
- `get_log_size()`: `du -h` on current log
- `get_log_line_count()`: `wc -l` on current log
- `tail_log(lines)`: tail last N lines
- `search_log(pattern)`: case-insensitive grep
- `export_log(output_file, start_date, end_date)`: date-range filtered export using awk

### Logrotate System Integration (`setup_log_rotation`)
Writes `/etc/logrotate.d/{script_name}` with daily rotation, compression, delaycompress, and postrotate symlink recreation.
