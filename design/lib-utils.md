# lib/utils.sh — Design

## Purpose
Foundation utility library providing common functions: output formatting, file/process management, validation, networking, and system info. All other libraries and executables depend on this module.

## Key Data Structures

| Name | Type | Scope | Description |
|------|------|-------|-------------|
| `COLOR_RED/GREEN/YELLOW/BLUE/RESET` | `readonly` string | Global | ANSI color codes for terminal output |
| `LOG_DEBUG/INFO/WARN/ERROR` | `readonly` int (0-3) | Global | Log level constants |
| `LOCK_TIMEOUT` | int | Config | Flock timeout in seconds (default: 30) |
| `SCRIPT_NAME` | mutable string | Global | `basename $0` of calling script |

## Key Procedures

### Locking (`acquire_lock`, `release_lock`)
```
acquire_lock(lock_file, timeout) → fd
  exec {fd}>lock_file → flock -w timeout fd → return fd
release_lock(fd)
  flock -u fd → exec {fd}>&-
```
Uses bash file descriptors and `flock` for mutual exclusion between daemon instances.

### Process Management (`create_pid_file`, `remove_pid_file`, `is_process_running`)
```
create_pid_file(path) → writes $$ to file
remove_pid_file(path) → deletes file if it exists
is_process_running(pid_file) → kill -0 pid
  Cleans stale PID files automatically.
```
Used by `bin/vpn-monitor` for daemon lifecycle: PID file created in `run_daemon()`, removed in `cleanup_daemon()`.

### Signal Handling (`setup_signal_handlers`)
```
setup_signal_handlers(cleanup_func)
  trap "cleanup_func EXIT" EXIT
  trap "cleanup_func INT/TERM/HUP" INT TERM HUP
```

### Networking (`is_port_open`, `is_valid_ip`)
- `is_port_open`: uses `nc -z` or falls back to `telnet`
- `is_valid_ip`: validates IPv4 dotted-quad format with octet range 0-255

### Backoff Calculation (`calculate_backoff`)
```
calculate_backoff(attempt, base_delay, max_delay) → delay
  delay = base * 2^(attempt-1)
  jitter = ±20% random
  cap at max_delay
```

### Wait with Timeout (`wait_for_condition`)
```
wait_for_condition(cmd, timeout, interval)
  Loop: eval cmd → return 0 if true
  If elapsed ≥ timeout → return 1
  Sleep interval
```

### File Utilities
- `random_select(source)`: picks random item from file or space-delimited string
- `rotate_file(file, max_backups)`: renames file with timestamp, prunes old backups
- `load_env_file(path)`: safely sources KEY=VALUE pairs (skips comments, strips quotes)
- `validate_directory(dir)` / `validate_file(file)`: existence/permission checks

### String Utilities
- `trim_string`, `is_empty_string`, `join_by`, `split_string`

### Output Helpers
- `print_color`, `print_error`, `print_warning`, `print_info`, `print_success`
- Each wraps the message in ANSI color codes with a level prefix.

### System Info
- `get_memory_info`, `get_disk_usage`, `get_linux_distro`, `has_systemd`, `is_container`, `get_cpu_count`, `generate_uuid`
