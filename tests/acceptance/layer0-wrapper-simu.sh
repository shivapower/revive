#!/bin/bash
#
# Layer 0: wrapper↔simu 命令契约验证
# 每个命令都进行正向测试和反向证明（停掉daemon应失败）
#

set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$PROJECT_DIR" || exit 1

SIMU_PORT="${SIMU_PORT:-19715}"
WRAPPER="$PROJECT_DIR/tests/bin/simu-wrapper.sh"
RESULTS_DIR="$PROJECT_DIR/logs/acceptance-layer0-$(date +%Y%m%d-%H%M%S)"
export VPN_MONITOR_HOME="$PROJECT_DIR"

mkdir -p "$RESULTS_DIR"

echo "========================================="
echo "Layer 0: wrapper↔simu 命令契约验证"
echo "========================================="
echo ""
echo "配置："
echo "  SIMU_PORT = $SIMU_PORT"
echo "  WRAPPER = $WRAPPER"
echo "  RESULTS_DIR = $RESULTS_DIR"
echo ""

# 测试结果统计
TOTAL_TESTS=0
PASSED_TESTS=0
FAILED_TESTS=0

# 启动 daemon
start_daemon() {
    SIMU_PORT="$SIMU_PORT" EXPRESSVPNCTL_PORT="$SIMU_PORT" simu daemon &
    DAEMON_PID=$!
    sleep 3
}

# 停止 daemon（增强版）
stop_daemon() {
    if [[ -n "$DAEMON_PID" ]] && kill -0 "$DAEMON_PID" 2>/dev/null; then
        # 1. 发送SIGTERM优雅关闭
        kill -TERM "$DAEMON_PID" 2>/dev/null || true

        # 2. 等待进程退出（最多5秒）
        local count=0
        while kill -0 "$DAEMON_PID" 2>/dev/null && [[ $count -lt 50 ]]; do
            sleep 0.1
            ((count++))
        done

        # 3. 如果还在运行，强制kill
        if kill -0 "$DAEMON_PID" 2>/dev/null; then
            kill -9 "$DAEMON_PID" 2>/dev/null || true
        fi

        # 4. 等待进程完全退出
        wait "$DAEMON_PID" 2>/dev/null || true
    fi

    # 5. 确保端口完全释放（清理可能的残留进程）
    SIMU_PORT="$SIMU_PORT" lsof -ti:"$SIMU_PORT" 2>/dev/null | xargs kill -9 2>/dev/null || true
    sleep 0.5
}

# 测试函数
test_command() {
    local name="$1"
    local cmd="$2"
    local expected_pattern="$3"

    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    echo "测试 $TOTAL_TESTS: $name"

    # 正向测试（daemon 运行中）
    export SIMU_PORT="$SIMU_PORT" VPN_MONITOR_HOME="$VPN_MONITOR_HOME"
    result=$(bash -c "$cmd" 2>&1 | grep -v "^Using EXPRESSVPNCTL_PORT")  # 过滤掉 banner
    exit_code=${PIPESTATUS[0]}

    echo "$result" > "$RESULTS_DIR/$name-positive.txt"
    echo "  退出码: $exit_code"

    positive_pass=false
    if [[ $exit_code -eq 0 ]] && echo "$result" | grep -qE "$expected_pattern"; then
        echo "  ✓ 正向测试通过"
        positive_pass=true
    else
        echo "  ✗ 正向测试失败"
        echo "    期望模式: $expected_pattern"
        echo "    输出: $result"
    fi

    # 反向证明（daemon 停止后应失败）
    stop_daemon
    sleep 1

    # 确保端口完全释放
    SIMU_PORT="$SIMU_PORT" lsof -ti:"$SIMU_PORT" | xargs kill -9 2>/dev/null || true
    sleep 1

    result=$(SIMU_PORT="$SIMU_PORT" bash -c "$cmd" 2>&1 | grep -v "^Using EXPRESSVPNCTL_PORT" || true)
    echo "$result" > "$RESULTS_DIR/$name-negative.txt"

    negative_pass=false
    if [[ -n "$result" ]] && (echo "$result" | grep -qiE "error|fail|refused|could not connect" || [[ $? -ne 0 ]]); then
        echo "  ✓ 反向证明通过（daemon停止时失败）"
        negative_pass=true
    else
        echo "  ✗ 反向证明失败（daemon停止时应该失败）"
    fi

    # 重启 daemon 用于下一个测试
    start_daemon

    # 判断总体结果
    if $positive_pass && $negative_pass; then
        PASSED_TESTS=$((PASSED_TESTS + 1))
        echo "  ✅ 测试通过"
    else
        FAILED_TESTS=$((FAILED_TESTS + 1))
        echo "  ❌ 测试失败"
    fi
    echo ""
}

# 运行测试
echo "启动 daemon..."
start_daemon
echo ""

echo "开始命令契约测试..."
echo ""

# L0-1: get connectionstate
test_command "get-connectionstate" \
    "$WRAPPER get connectionstate" \
    "^(Disconnected|Connecting|Connected|Interrupted|Reconnecting|DisconnectingToReconnect)$"

# L0-2: connect
test_command "connect" \
    "$WRAPPER connect germany-frankfurt-1" \
    "Connected to germany-frankfurt-1"

# L0-3: disconnect
test_command "disconnect" \
    "$WRAPPER disconnect" \
    "Disconnected"

# L0-4: get region (连接后)
test_command "get-region-after-connect" \
    "SIMU_PORT=$SIMU_PORT $SIMU_CMD connect germany-frankfurt-1 >/dev/null 2>&1 && $WRAPPER get region" \
    "germany-frankfurt-1"

# L0-5: get regions (所有区域都能被 simu 接受)
test_command "get-regions" \
    "$WRAPPER get regions" \
    "usa-new-york-1"

# L0-6: background enable
test_command "background-enable" \
    "$WRAPPER background enable" \
    "Background mode enabled"

# L0-7: status
test_command "status" \
    "$WRAPPER status" \
    "State:"

# L0-8: connect 后状态应该是 Connected
test_command "connect-then-check-state" \
    "$WRAPPER connect japan-tokyo-1 && $WRAPPER get connectionstate" \
    "Connected"

# 清理
stop_daemon

echo "========================================="
echo "Layer 0 测试汇总"
echo "========================================="
echo "总测试数: $TOTAL_TESTS"
echo "通过: $PASSED_TESTS"
echo "失败: $FAILED_TESTS"
echo ""

if [[ $FAILED_TESTS -eq 0 ]]; then
    echo "✅ 所有 Layer 0 测试通过！"
    echo "详细结果保存在: $RESULTS_DIR"
    exit 0
else
    echo "❌ 有 $FAILED_TESTS 个测试失败"
    echo "详细结果保存在: $RESULTS_DIR"
    exit 1
fi
