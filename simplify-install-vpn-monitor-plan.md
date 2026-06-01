# Simplify bin/install-vpn-monitor

## Context

The `bin/install-vpn-monitor` script has grown organically with overlapping concerns and confusing modes:

- **Installation modes** (`full`, `minimal`, `service`) are unclear and create unnecessary complexity
- **Flags** like `--configure`, `--dry-run`, `--install-sudoers`, `--test` add marginal value
- The script mixes boolean flags with a mode variable that acts like a flag modifier
- Users can edit config files directly, making `--configure` redundant
- `--dry-run` provides little value since installation is idempotent and reversible
- `--test` provides minimal value; verification should be built into install/uninstall

**Goal**: Simplify the CLI to 3 essential flags with clear, single-purpose behavior. Basic verification is automatically included in install/uninstall processes.

## Simplified CLI Interface

```
Usage: ./install-vpn-monitor [options]

Options:
  -h, --help        Show this help message
  -i, --install     Install the system
  -u, --uninstall   Uninstall the system
  -v, --verbose     Verbose output

Examples:
  ./install-vpn-monitor --install    # Full installation with verification
  ./bin/install-vpn-monitor --uninstall  # Uninstall
```

**Removed:**
- `--test` - Basic verification now built into install/uninstall processes
- `--configure` - Users can edit `etc/vpn-monitor.conf` directly
- `--dry-run` - Installation is idempotent; dry run adds little value
- `--install-sudoers` - Will be part of standard install if needed
- `minimal`, `service` modes - `--install` always does full installation

**Added:**
- Basic installation verification runs automatically after `--install`
- Uninstall verification runs automatically after `--uninstall`

## Files to Modify

| File | Changes |
|------|---------|
| `bin/install-vpn-monitor` | Simplify argument parsing, remove modes, remove flags, add inline verification |
| `tests/test-install.sh` | Update tests for simplified interface |
| `README.md` | Update installation documentation |
| `design/bin-install-vpn-monitor.md` | Update design doc |

## Implementation Plan

### Phase 1: Simplify Argument Parsing (bin/install-vpn-monitor)

1. **Remove mode-related variables**
   - Remove `INSTALL_MODE` variable declaration
   - Remove mode parsing logic from `parse_args()`
   - Remove mode switch statement from `install_system()`

2. **Simplify `parse_args()` function**
   - Keep only: `--help`, `--install`, `--uninstall`, `--verbose`
   - Remove: `--configure`, `--dry-run`, `--install-sudoers`, `--test`
   - Remove `DO_TEST` flag
   - Remove mode positional argument parsing
   - Ensure `--install` is default if no action specified

3. **Update `install_system()` function**
   - Remove mode switch statement
   - Always run full installation (dirs + configs + perms + service if root)
   - Call `install_config_files()`, `set_permissions()`, `configure_expressvpn()`
   - Conditionally call `install_systemd_service()` and `install_logrotate_config()` if root
   - **Add**: Run basic verification at end (inline check, not separate function)

4. **Remove unused functions and flags**
   - Remove `DO_CONFIGURE`, `DO_TEST`, `DRY_RUN` flag declarations
   - Remove `--install-sudoers` logic (move to full install if needed)
   - Keep `test_installation()` function as internal helper but remove CLI flag

### Phase 2: Add Inline Verification

5. **Create `verify_installation()` inline function**
   - Lightweight check after install completes
   - Returns summary: directories created, configs created, scripts executable
   - Called automatically from `install_system()` after all steps complete
   - Not user-facing via CLI, but part of installation output

6. **Create `verify_uninstall()` inline function**
   - Lightweight check after uninstall completes
   - Confirms files removed, service stopped/disabled
   - Called automatically from `uninstall_system()` after cleanup

### Phase 3: Update Help Text

7. **Update `show_help()` function**
   - Simplify help output to match new interface
   - Remove installation modes section
   - Remove `--configure`, `--dry-run`, `--install-sudoers`, `--test` from options
   - Update examples
   - Add note that verification is automatic

### Phase 4: Handle Uninstall Behavior

8. **Simplify `uninstall_system()` function**
   - Remove mode-dependent uninstall logic
   - Always uninstall everything (stop daemon, remove service, remove config/state)
   - Add `verify_uninstall()` call at end
   - Keep confirmation prompt for safety

### Phase 5: Update Tests

9. **Update `tests/test-install.sh`**
   - Remove tests for removed flags: `--configure`, `--dry-run`, `--install-sudoers`, `--test`
   - Remove tests for installation modes: `minimal`, `service`
   - Update Group A (CLI Argument Parsing) - remove test for `--test`
   - Update Group F (Dry-Run Mode) - remove entire group
   - Update Group G (Install Modes) - test single `--install` behavior
   - Update Group H (Built-in Self-Test) - remove or repurpose to test inline verification
   - Ensure all tests pass after changes

10. **Update `tests/test-systemd-lifecycle.sh`**
    - Verify service installation still works with simplified install
    - No changes needed if service installation is preserved

### Phase 6: Update Documentation

11. **Update `README.md`**
    - Simplify installation section
    - Remove references to `--configure`, `--dry-run`, `--install-sudoers`, `--test`
    - Remove references to `minimal` and `service` modes
    - Update examples to use only `--install`
    - Add note that verification is automatic

12. **Update `design/bin-install-vpn-monitor.md`**
    - Remove mode-related key data structures
    - Remove `DO_TEST` flag
    - Simplify CLI interface section
    - Update installation pipeline to show single `--install` path with inline verification
    - Remove uninstall mode coupling
    - Add note about inline verification

### Phase 7: Verification

13. **Test the simplified script**
    - Run `./bin/install-vpn-monitor --help` - verify new help text
    - Run `./bin/install-vpn-monitor --install` - verify full installation with inline verification
    - Run `./bin/install-vpn-monitor --uninstall` - verify uninstall with verification
    - Run `./bin/install-vpn-monitor --verbose` - verify verbose output

14. **Run test suite**
    - `./tests/run-all-tests.sh` - all tests should pass
    - `./tests/test-install.sh` - install-specific tests should pass
    - `./tests/test-systemd-lifecycle.sh` - systemd tests should pass

## Detailed Todo List

### bin/install-vpn-monitor Changes

- [ ] Remove `INSTALL_MODE` variable declaration
- [ ] Remove `DO_CONFIGURE`, `DO_TEST`, `DRY_RUN` flag declarations
- [ ] Remove `--configure`, `--dry-run`, `--install-sudoers`, `--test` from `parse_args()`
- [ ] Remove mode positional argument parsing from `parse_args()`
- [ ] Remove mode switch statement from `install_system()`
- [ ] Update `install_system()` to always run full installation
- [ ] Create `verify_installation()` inline function (lightweight checks)
- [ ] Call `verify_installation()` at end of `install_system()`
- [ ] Create `verify_uninstall()` inline function
- [ ] Call `verify_uninstall()` at end of `uninstall_system()`
- [ ] Keep `test_installation()` as internal helper (for potential future use)
- [ ] Update `show_help()` with simplified output
- [ ] Remove mode-dependent logic from `uninstall_system()`
- [ ] Remove any remaining `DRY_RUN` checks throughout the file

### Tests Changes

- [ ] Update `tests/test-install.sh` Group A (CLI Argument Parsing)
  - Remove test for `--configure`
  - Remove test for `--dry-run`
  - Remove test for `--test`
  - Remove tests for `--install minimal` and `--install service`
- [ ] Update `tests/test-install.sh` Group F (Dry-Run Mode)
  - Remove entire group
- [ ] Update `tests/test-install.sh` Group G (Install Modes)
  - Simplify to test single `--install` behavior
- [ ] Update `tests/test-install.sh` Group H (Built-in Self-Test)
  - Remove or repurpose to test inline verification output
- [ ] Update `tests/test-install.sh` Group I (Sudoers Template)
  - Remove or repurpose if sudoers is part of standard install
- [ ] Verify all tests pass

### Documentation Changes

- [ ] Update `README.md` Installation section
- [ ] Update `README.md` examples
- [ ] Add note about automatic verification in README
- [ ] Update `design/bin-install-vpn-monitor.md`
- [ ] Update CLAUDE.md if needed

## Inline Verification Design

### `verify_installation()` Function

Called automatically at the end of `install_system()`:

```bash
verify_installation() {
    local passed=0
    local total=0

    # Check directories
    for dir in "$CONFIG_DIR" "$LOG_DIR" "$STATE_DIR"; do
        ((total++))
        if [[ -d "$dir" ]]; then
            ((passed++))
            [[ "$VERBOSE" == "true" ]] && print_success "Directory OK: $dir"
        fi
    done

    # Check configs
    for cfg in "$CONFIG_DIR/vpn-monitor.conf" "$CONFIG_DIR/regions.list"; do
        ((total++))
        if [[ -f "$cfg" ]]; then
            ((passed++))
            [[ "$VERBOSE" == "true" ]] && print_success "Config OK: $cfg"
        fi
    done

    # Summary (always shown)
    if [[ $passed -eq $total ]]; then
        print_success "Installation verified: $passed/$total checks passed"
    else
        print_warning "Installation partially verified: $passed/$total checks passed"
    fi
}
```

### `verify_uninstall()` Function

Called automatically at the end of `uninstall_system()`:

```bash
verify_uninstall() {
    local cleaned=0
    local total=0

    # Check files removed
    for path in "$CONFIG_DIR" "$STATE_DIR"; do
        ((total++))
        if [[ ! -e "$path" ]]; then
            ((cleaned++))
            [[ "$VERBOSE" == "true" ]] && print_success "Removed: $path"
        fi
    done

    # Check service (if root)
    if [[ $EUID -eq 0 ]]; then
        ((total++))
        if ! systemctl is-enabled vpn-monitor &>/dev/null; then
            ((cleaned++))
            [[ "$VERBOSE" == "true" ]] && print_success "Service disabled"
        fi
    fi

    # Summary
    if [[ $cleaned -eq $total ]]; then
        print_success "Uninstall verified: $cleaned/$total items removed"
    else
        print_warning "Uninstall partially verified: $cleaned/$total items removed"
    fi
}
```

## Verification Steps

1. **Manual Testing**
   ```bash
   # Test help
   ./bin/install-vpn-monitor --help

   # Test install with inline verification
   ./bin/install-vpn-monitor --install --verbose

   # Test uninstall with verification
   ./bin/install-vpn-monitor --uninstall --verbose
   ```

2. **Automated Testing**
   ```bash
   # Run all tests
   ./tests/run-all-tests.sh

   # Run install tests specifically
   ./tests/test-install.sh
   ```

3. **Systemd Integration Test**
   ```bash
   # Ensure service installation still works
   sudo ./bin/install-vpn-monitor --install
   sudo systemctl status vpn-monitor
   ```

## Key Design Decisions

1. **No modes**: `--install` always does full installation (config, permissions, service if root)
2. **No dry-run**: Installation is idempotent - can be run multiple times safely
3. **No configure flag**: Users can edit `etc/vpn-monitor.conf` directly
4. **No test flag**: Basic verification is automatic after install/uninstall
5. **Sudoers in standard install**: If needed, sudoers config should be part of `--install`
6. **Uninstall removes everything**: Simplifies behavior; users can keep config by copying before uninstall
7. **Inline verification is lightweight**: Just checks files exist/removed, doesn't test functionality

## Backward Compatibility

This is a **breaking change**:
- Scripts using `--install minimal` or `--install service` will fail
- Scripts using `--configure` will fail
- Scripts using `--dry-run` will fail
- Scripts using `--test` will fail
- Scripts relying on `test_installation()` output format will break

**Mitigation**: Update all documentation and provide clear migration path in release notes.
