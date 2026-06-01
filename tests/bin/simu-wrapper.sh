#!/bin/bash
#
# simu 包装脚本 - 模拟 ExpressVPN CLI 接口
# 所有测试代码零修改，只需设置 EXPRESSVPN_CMD 环境变量
#
# 用法: export EXPRESSVPN_CMD=/path/to/simu-wrapper.sh
#
# 支持 ExpressVPN 命令:
#   get connectionstate  → 获取连接状态
#   connect <region>    → 连接到区域
#   disconnect         → 断开连接
#   get region         → 获取当前区域
#   get regions        → 获取可用区域
#   monitor connectionstate → 监控状态变化
#   background enable  → 启用后台模式（no-op）
#

set -o pipefail

# simu 配置
SIMU_PORT="${SIMU_PORT:-19700}"
SIMU_CMD="${SIMU_CMD:-simu}"
SIMU_DAEMON_PID_FILE="${VPN_MONITOR_HOME}/var/state/simu-daemon.pid"

# 日志配置
LOG_DIR="${VPN_MONITOR_HOME}/logs"
LOG_FILE="$LOG_DIR/simu-wrapper-$(date +%Y-%m-%d).log"

# 确保 VPN_MONITOR_HOME 已设置
if [[ -z "$VPN_MONITOR_HOME" ]]; then
    VPN_MONITOR_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../.."
    export VPN_MONITOR_HOME
fi

# 创建必要目录
mkdir -p "$LOG_DIR" 2>/dev/null || true
mkdir -p "$VPN_MONITOR_HOME/var/state" 2>/dev/null || true

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG_FILE"
}

# 启动 simu daemon（如果尚未运行）
ensure_simu_daemon() {
    # 检查 simu 是否已运行
    if EXPRESSVPNCTL_PORT="$SIMU_PORT" "$SIMU_CMD" status &>/dev/null; then
        log "simu already running on port $SIMU_PORT"
        return 0
    fi

    log "Starting simu daemon on port $SIMU_PORT..."

    # 启动 daemon
    EXPRESSVPNCTL_PORT="$SIMU_PORT" "$SIMU_CMD" daemon &
    local pid=$!
    echo $pid > "$SIMU_DAEMON_PID_FILE"

    # 等待启动
    local max_wait=10
    local waited=0
    while [[ $waited -lt $max_wait ]]; do
        if EXPRESSVPNCTL_PORT="$SIMU_PORT" "$SIMU_CMD" status &>/dev/null; then
            log "simu daemon started successfully (PID: $pid)"
            return 0
        fi
        sleep 1
        ((waited++))
    done

    log "ERROR: Failed to start simu daemon"
    return 1
}

# 停止 simu daemon
stop_simu_daemon() {
    if [[ -f "$SIMU_DAEMON_PID_FILE" ]]; then
        local pid=$(cat "$SIMU_DAEMON_PID_FILE")
        log "Stopping simu daemon (PID: $pid)..."
        if kill -0 "$pid" 2>/dev/null; then
            kill "$pid" 2>/dev/null || true
            wait "$pid" 2>/dev/null || true
            log "simu daemon stopped"
        else
            log "simu daemon process not found (may have already stopped)"
        fi
        rm -f "$SIMU_DAEMON_PID_FILE"
    fi
}

# 命令处理
case "$1" in
    "get")
        if [[ -z "$2" ]]; then
            # 没有子命令，默认返回 connectionstate
            EXPRESSVPNCTL_PORT="$SIMU_PORT" "$SIMU_CMD" get connectionstate 2>&1 || true
        else
            case "$2" in
                "connectionstate")
                    # 获取连接状态
                    EXPRESSVPNCTL_PORT="$SIMU_PORT" "$SIMU_CMD" get connectionstate 2>&1 || true
                    ;;
                "region")
                    # 获取当前区域
                    EXPRESSVPNCTL_PORT="$SIMU_PORT" "$SIMU_CMD" get region 2>&1 || true
                    ;;
                "regions")
                    # 返回可用区域列表（与 simu VALID_REGIONS 保持一致）
                    echo "usa-new-york-1"
                    echo "germany-frankfurt-1"
                    echo "japan-tokyo-1"
                    echo "uk-london-1"
                    echo "singapore-1"
                    ;;
                *)
                    echo "ERROR: Unknown get subcommand: $2" >&2
                    exit 1
                    ;;
            esac
        fi
        ;;

    "connect")
        # 连接到区域
        ensure_simu_daemon
        region="$2"
        log "Connecting to $region..."
        EXPRESSVPNCTL_PORT="$SIMU_PORT" "$SIMU_CMD" connect "$region" > /dev/null 2>&1
        exit_code=$?

        if [[ $exit_code -eq 0 ]]; then
            echo "Connected to $region"
            log "Successfully connected to $region"
        else
            echo "ERROR: Failed to connect" >&2
            log "ERROR: Failed to connect to $region"
        fi
        exit $exit_code
        ;;

    "disconnect")
        # 断开连接
        ensure_simu_daemon
        log "Disconnecting..."
        EXPRESSVPNCTL_PORT="$SIMU_PORT" "$SIMU_CMD" disconnect > /dev/null 2>&1
        exit_code=$?

        if [[ $exit_code -eq 0 ]]; then
            echo "Disconnected"
            log "Successfully disconnected"
        else
            echo "ERROR: Failed to disconnect" >&2
            log "ERROR: Failed to disconnect"
        fi
        exit $exit_code
        ;;

    "status")
        # 获取状态信息
        EXPRESSVPNCTL_PORT="$SIMU_PORT" "$SIMU_CMD" status 2>&1 || true
        ;;

    "monitor")
        # 监控状态变化
        ensure_simu_daemon
        case "$2" in
            "connectionstate")
                EXPRESSVPNCTL_PORT="$SIMU_PORT" "$SIMU_CMD" monitor 2>&1 || true
                ;;
            *)
                echo "ERROR: Unknown monitor type: $2" >&2
                exit 1
                ;;
        esac
        ;;

    "background")
        case "$2" in
            "enable")
                # simu 不需要后台模式
                echo "Background mode enabled"
                log "Background mode enabled (no-op for simu)"
                exit 0
                ;;
            *)
                echo "ERROR: Unknown background subcommand: $2" >&2
                exit 1
                ;;
        esac
        ;;

    *)
        echo "ERROR: Unknown command: $1" >&2
        echo "Usage: $0 {get|connect|disconnect|monitor|background|status} ..." >&2
        exit 1
        ;;
esac
