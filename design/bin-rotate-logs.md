# bin/rotate-logs — Design

## Purpose
Log rotation and cleanup utility. Supports rotating current logs, cleaning up old logs by age, showing statistics, and listing log files.

## Key Data Structures

| Name | Type | Scope | Description |
|------|------|-------|-------------|
| `ROTATE_LOGS` | bool | Global | Perform rotation action |
| `CLEANUP_LOGS` | bool | Global | Perform cleanup action |
| `SHOW_STATS` | bool | Global | Show statistics |
| `LIST_LOGS` | bool | Global | List log files |
| `DAYS_TO_KEEP` | int | Global | Retention days for cleanup (default: 30) |
| `VERBOSE` | bool | Global | Verbose output |
| `TEST_MODE` | bool | Global | Dry-run simulation |

## CLI Interface

```
rotate-logs [options]
  -r, --rotate      Rotate logs (rename current to dated)
  -c, --cleanup     Remove logs older than N days
  -s, --stats       Show log statistics
  -l, --list        List all log files
  -d, --days N      Retention days for cleanup (default: 30)
  -v, --verbose     Verbose output
  --test            Dry-run mode
```

At least one action flag is required; otherwise prints help.

## Key Procedures

### Rotation (`rotate_logs`)
```
rotate_logs()
  For each .log file in LOG_DIR:
    Skip if already named with current date
    If file age ≥ 1 day:
      Rename: {name}.log → {name}.{YYYY-MM-DD}.log
```

### Cleanup (`cleanup_logs`)
```
cleanup_logs()
  For each .log file in LOG_DIR:
    If get_file_age_days(file) > DAYS_TO_KEEP:
      rm -f file
    Else: count as kept
```

### Statistics (`show_log_stats`)
```
show_log_stats()
  Print: total file count, total size
  Oldest/newest file with age
  Size distribution by age buckets: 1d, 7d, 30d, 90d
  Top 5 largest files with age
```

### File Listing (`list_log_files`)
```
list_log_files()
  If verbose: table format (Filename, Size, Age, Path)
  Else: "filename (size, Xd old)" per line
  Print total count
```

### Utilities
- `get_file_age_days(file)`: `(now - mtime) / 86400`
- `format_bytes(bytes)`: converts to human-readable B/KB/MB/GB/TB
