#!/bin/bash
#
# 测试: simu-wrapper.sh 必须支持 status 命令
#
# TDD Phase: RED - 这个测试应该在添加 status 命令前失败
#

set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$PROJECT_DIR" || exit 1

SIMU_PORT="${SIMU_PORT:-19713}"
WRAPPER="$PROJECT_DIR/tests/bin/simu-wrapper.sh"
export VPN_MONITOR_HOME="$PROJECT_DIR"

echo "=== status 命令支持测试 ==="
echo ""
echo "这个测试验证 simu-wrapper.sh 支持 status 命令"
echo ""

# 启动 simu daemon
SIMU_PORT="$SIMU_PORT" EXPRESSVPNCTL_PORT="$SIMU_PORT" simu daemon &
DAEMON_PID=$!
sleep 2

# 清理函数
cleanup() {
    kill $DAEMON_PID 2>/dev/null || true
    wait $DAEMON_PID 2>/dev/null || true
}

trap cleanup EXIT

echo "测试: 调用 wrapper status ..."
RESULT=$(SIMU_PORT="$SIMU_PORT" VPN_MONITOR_HOME="$VPN_MONITOR_HOME" bash "$WRAPPER" status 2>&1)
EXIT_CODE=$?

echo "输出:"
echo "$RESULT"
echo ""
echo "退出码: $EXIT_CODE"
echo ""

if [[ $EXIT_CODE -ne 0 ]]; then
    echo "❌ RED: status 命令失败 (退出码: $EXIT_CODE)"
    echo "预期行为: 这个测试在添加 status 命令前应该失败"
    exit 1
fi

# 检查输出是否包含必要的状态信息
if echo "$RESULT" | grep -q "State:"; then
    echo "✅ GREEN: status 命令成功，输出包含 State: 信息"
    exit 0
else
    echo "⚠️  部分成功: status 命令执行了，但输出格式可能不符合期望"
    echo "     期望包含: State:"
    echo "     实际输出: $RESULT"
    exit 1
fi
