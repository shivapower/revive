# lib/suspend.sh — Design

## Purpose
Simplified suspension management using a flag file as the single source of truth. No duration tracking — suspension is always indefinite until explicitly resumed.

## Key Data Structures

| Name | Type | Scope | Description |
|------|------|-------|-------------|
| `STATE_DIR` | string | Global | State directory path (required, set by daemon) |

### Flag File

| Path | Content |
|------|---------|
| `{STATE_DIR}/suspension_state` | Reason string (e.g., "manual") |

The mere *existence* of this file means the system is suspended. Its content records why.

## Design Rationale

Per CLAUDE.md: "The suspension flag file is the single source of truth for suspension state. The monitor state machine only tracks whether the event monitor is actively running."

This avoids orthogonal boolean flags and their associated race conditions.

## Key Procedures

### Flag File Path (`get_suspension_state_file`)
```
get_suspension_state_file() → path
  Returns {STATE_DIR}/suspension_state
  Creates STATE_DIR if needed (mkdir -p)
```

### State Mutations
```
create_suspension_flag(reason)
  Write reason to flag file
  log_info + log_event("SUSPEND", ...)

remove_suspension_flag()
  If flag file exists → rm -f
  log_info + log_event("RESUME", ...)
```

### State Query (`is_suspended`)
```
is_suspended() → 0/1
  [[ -f flag_file ]]
```
Pure existence check — no parsing, no timestamps.

### Status Display (`get_suspension_info`)
```
get_suspension_info() → string
  If not suspended → ""
  Else → "Suspended (reason: {content})"
```

### Convenience Functions
- `write_suspension_state(reason)`: creates indefinite suspension via `create_suspension_flag`
- `clear_suspension_state()`: alias for `remove_suspension_flag`
