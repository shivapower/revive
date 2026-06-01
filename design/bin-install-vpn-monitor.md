# bin/install-vpn-monitor — Design

## Purpose
**Sole installation and uninstallation tool for the VPN monitoring system.** Creates directory structure, sets permissions, installs systemd service and logrotate config, configures ExpressVPN. Note: The `bin/vpn-monitor` CLI does not handle installation — use this script for all install/uninstall operations.

## Key Data Structures

| Name | Type | Scope | Description |
|------|------|-------|-------------|
| `VERSION` | `readonly` string | Global | "1.0.0" |
| `INSTALL_DIR` | string | Global | Root install path (parent of script) |
| `CONFIG_DIR` | string | Global | `INSTALL_DIR/etc` |
| `LOG_DIR` | string | Global | `INSTALL_DIR/logs` |
| `STATE_DIR` | string | Global | `INSTALL_DIR/var/state` |
| `BIN_DIR` | string | Global | `INSTALL_DIR/bin` |
| `LIB_DIR` | string | Global | `INSTALL_DIR/lib` |
| `SYSTEMD_DIR` | string | Global | `INSTALL_DIR/systemd` |
| `DO_INSTALL/UNINSTALL` | bool | Global | Action flags |
| `VERBOSE` | bool | Global | Verbose output |

## CLI Interface

```
install-vpn-monitor [options]
  -h, --help     Show usage
  -i, --install  Install (default if no action)
  -u, --uninstall Uninstall (prompts for confirmation)
  -v, --verbose  Verbose output
```

**Simplified Design**: Only 4 essential flags. Basic verification runs automatically after install/uninstall.

## Key Procedures

### Prerequisites (`check_prerequisites`)
```
check_prerequisites()
  Required: bash, grep, awk, sed, date, flock
  Optional (warn if missing): expressvpnctl, systemctl, logrotate
```

### Installation Pipeline (`install_system`)
```
install_system()
  check_prerequisites() → create_directories()
  install_config_files()
    → Creates default vpn-monitor.conf from template
    → Creates sample regions.list (14 sample regions)
    → Creates empty preferred.list
  set_permissions()
    → chmod +x all scripts in bin/
    → chmod 755 on key directories
  configure_expressvpn()
    → Enables background mode
    → If verbose: saves region list to expressvpn-regions.txt
  If root:
    install_systemd_service()
    install_logrotate_config()
  show_summary()
  verify_installation()  # Automatic verification
```

### Inline Verification (`verify_installation`)
Lightweight automatic check after install completes:
```
verify_installation()
  Check directories exist (CONFIG_DIR, LOG_DIR, STATE_DIR)
  Check configs exist (vpn-monitor.conf, regions.list)
  Check scripts executable (vpn-monitor, rotate-logs)
  Output: "Installation verified: X/Y checks passed"
```

### Inline Verification (`verify_uninstall`)
Lightweight automatic check after uninstall completes:
```
verify_uninstall()
  Check files removed (CONFIG_DIR, STATE_DIR)
  Check service disabled (if root)
  Output: "Uninstall verified: X/Y items removed"
```

### Systemd Service (`install_systemd_service`)
Writes `/etc/systemd/system/vpn-monitor.service` with:
- `Type=simple`, runs as user `gong`
- `ExecStart=$BIN_DIR/vpn-monitor -f` (foreground for systemd)
- Security hardening: NoNewPrivileges, ProtectSystem=strict, ProtectHome=read-only, PrivateTmp, PrivateDevices
- Resource limits: MemoryLimit=100M, CPUQuota=50%
- `Restart=on-failure` with 10s delay

### Uninstallation (`uninstall_system`)
```
uninstall_system()
  1. Confirm with user (y/N)
  2. Stop daemon if running (kill PID)
  3. If root: stop/disable/remove systemd service, remove logrotate config, remove sudoers config
  4. Remove config/state/log directories
  5. verify_uninstall()  # Automatic verification
```

### Configuration Templates
- **vpn-monitor.conf**: 40+ settings with defaults, categorized with section comments
- **regions.list**: 14 sample regions across US, Europe, Asia, Australia
- **preferred.list**: empty file (user-configurable)

## Simplified Design Decisions

1. **No installation modes**: `--install` always does full installation
2. **No dry-run**: Installation is idempotent and reversible
3. **No configure flag**: Users can edit `etc/vpn-monitor.conf` directly
4. **No test flag**: Basic verification is automatic after install/uninstall
5. **Sudoers in standard install**: If needed, part of `--install` when running as root
6. **Inline verification**: Lightweight checks run automatically, not user-facing via CLI
