#!/bin/bash
#
# 使用 simu 模拟器运行测试
# 不中断真实 VPN 连接
#

set -o errexit

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR/.." || exit 1

echo "========================================="
echo "VPN Monitor Tests (simu Simulator)"
echo "========================================="
echo ""
echo "Using simu simulator for VPN operations"
echo "Tests will run without interrupting real VPN connection"
echo ""

# 配置
WRAPPER_DIR="$SCRIPT_DIR/bin"
SIMU_PORT="${SIMU_PORT:-19700}"
export EXPRESSVPN_CMD="$WRAPPER_DIR/simu-wrapper.sh"
export SIMU_PORT="$SIMU_PORT"
export VPN_MONITOR_HOME=$(pwd)

echo "Configuration:"
echo "  EXPRESSVPN_CMD = $EXPRESSVPN_CMD"
echo "  SIMU_PORT = $SIMU_PORT"
echo "  VPN_MONITOR_HOME = $VPN_MONITOR_HOME"
echo ""

# 清理函数
cleanup() {
    echo ""
    echo "Cleaning up simu daemon..."

    PID_FILE="$VPN_MONITOR_HOME/var/state/simu-daemon.pid"
    if [[ -f "$PID_FILE" ]]; then
        local pid=$(cat "$PID_FILE")
        if kill -0 "$pid" 2>/dev/null; then
            echo "Stopping simu daemon (PID: $pid)..."
            kill "$pid" 2>/dev/null || true
            wait "$pid" 2>/dev/null || true
            echo "simu daemon stopped"
        fi
        rm -f "$PID_FILE"
    fi
}

trap cleanup EXIT

# 运行测试
if [[ -n "$1" ]]; then
    "./tests/$1"
else
    # 如果没有参数，运行所有测试
    ./tests/run-all-tests.sh
fi
