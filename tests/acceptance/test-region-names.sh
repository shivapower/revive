#!/bin/bash
#
# 测试: simu-wrapper.sh 返回的区域名必须与 simu VALID_REGIONS 匹配
#
# TDD Phase: RED - 这个测试应该在修复前失败
#

set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$PROJECT_DIR" || exit 1

SIMU_PORT="${SIMU_PORT:-19712}"
# wrapper 在项目根目录的 tests/bin/ 下
WRAPPER="$PROJECT_DIR/tests/bin/simu-wrapper.sh"
export VPN_MONITOR_HOME="$PROJECT_DIR"

echo "=== 区域命名一致性测试 ==="
echo ""
echo "这个测试验证 simu-wrapper.sh get regions 返回的每个区域"
echo "都能被 simu connect 接受"
echo ""

# 启动 simu daemon（使用 EXPRESSVPNCTL_PORT 环境变量）
SIMU_PORT="$SIMU_PORT" EXPRESSVPNCTL_PORT="$SIMU_PORT" simu daemon &
DAEMON_PID=$!
sleep 2

# 清理函数
cleanup() {
    kill $DAEMON_PID 2>/dev/null || true
    wait $DAEMON_PID 2>/dev/null || true
}

trap cleanup EXIT

# 获取 wrapper 返回的区域列表
# 注意：SIMU_PORT 需要在 wrapper 调用时设置，因为 wrapper 内部使用 ${SIMU_PORT:-19700}
echo "调试: 调用 wrapper 获取区域列表..."
echo "  SIMU_PORT=$SIMU_PORT"
echo "  VPN_MONITOR_HOME=$VPN_MONITOR_HOME"
echo "  WRAPPER=$WRAPPER"
REGIONS=$(SIMU_PORT="$SIMU_PORT" VPN_MONITOR_HOME="$VPN_MONITOR_HOME" bash "$WRAPPER" get regions 2>/dev/null)
echo "  获取到结果: '$REGIONS'"

if [[ -z "$REGIONS" ]]; then
    echo "❌ FAIL: wrapper get regions 返回空结果"
    exit 1
fi

echo "wrapper 返回的区域:"
echo "$REGIONS"
echo ""

# simu 期望的区域列表（来自 src/ipc/index.ts VALID_REGIONS）
EXPECTED_REGIONS=(
    "usa-new-york-1"
    "germany-frankfurt-1"
    "japan-tokyo-1"
    "uk-london-1"
    "singapore-1"
)

FAILED=0
REGION_COUNT=0
ACCEPTED_COUNT=0

# 测试每个区域
while read -r region; do
    REGION_COUNT=$((REGION_COUNT + 1))
    echo -n "测试区域: $region ... "

    # 尝试用 simu 连接这个区域
    if SIMU_PORT="$SIMU_PORT" EXPRESSVPNCTL_PORT="$SIMU_PORT" simu connect "$region" &>/dev/null; then
        echo "✓ 接受"
        ACCEPTED_COUNT=$((ACCEPTED_COUNT + 1))
    else
        echo "✗ 拒绝"
        FAILED=1
    fi
done <<< "$REGIONS"

echo ""
echo "测试结果: $ACCEPTED_COUNT/$REGION_COUNT 区域被接受"

if [[ $FAILED -eq 1 ]]; then
    echo ""
    echo "❌ RED: 测试失败 - 有区域被 simu 拒绝"
    echo "预期行为: 这个测试在修复前应该失败"
    exit 1
else
    echo ""
    echo "✅ GREEN: 测试通过 - 所有区域都被接受"
    exit 0
fi
