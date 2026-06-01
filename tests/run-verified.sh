#!/bin/bash
#
# 分层测试：先 simu 快速验证，再真实环境完整验证
#

set -o errexit

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR/.." || exit 1

echo "========================================="
echo "VPN Monitor - Verified Test Pipeline"
echo "========================================="
echo ""

WRAPPER_DIR="$SCRIPT_DIR/bin"
SIMU_PORT="${SIMU_PORT:-19700}"

# Phase 1: simu 快速逻辑验证
echo ""
echo "Phase 1: Quick Logic Verification (simu)"
echo "=========================================="
echo ""

export EXPRESSVPN_CMD="$WRAPPER_DIR/simu-wrapper.sh"
export SIMU_PORT="$SIMU_PORT"
export VPN_MONITOR_HOME=$(pwd)

echo "Configuration:"
echo "  EXPRESSVPN_CMD = $EXPRESSVPN_CMD"
echo "  SIMU_PORT = $SIMU_PORT"
echo ""

./tests/run-all-tests.sh
SIMU_RESULT=$?

echo ""

# Phase 2: 真实环境验证
if [[ $SIMU_RESULT -eq 0 ]]; then
    echo ""
    echo "Phase 2: Real Environment Verification"
    echo "========================================="
    echo ""
    echo "✅ simu tests passed! Running real VPN tests..."
    echo ""

    # 清理 simu
    PID_FILE="$VPN_MONITOR_HOME/var/state/simu-daemon.pid"
    if [[ -f "$PID_FILE" ]]; then
        local pid=$(cat "$PID_FILE")
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
        rm -f "$PID_FILE"
    fi

    # 重置为真实命令
    unset EXPRESSVPN_CMD
    unset SIMU_PORT

    ./tests/run-all-tests.sh "$@"
else
    echo ""
    echo "⚠️  simu tests failed. Skipping real environment tests."
    echo ""
    echo "Fix logic issues before running real tests:"
    echo "  1. Check simu test output above"
    echo "  2. Fix failing tests"
    echo "  3. Re-run: ./tests/run-with-simu.sh"
    echo ""
    exit 1
fi
