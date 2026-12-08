#!/usr/bin/env bash
# logops/check.sh - M5 patrol: disk / mem / docker / port
# exit 0 = all ok; exit 1 = at least one alert (written to out/alert.log)
# usage: ./check.sh [-h|--help]
set -euo pipefail

# keep caller PATH first (stubs and venv still win), append standard dirs for cron
export PATH="${PATH:+$PATH:}/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
cd "$(dirname "$0")"

ALERT_LOG="out/alert.log"
DISK_THRESHOLD=80
MEM_THRESHOLD=90
WEB_PORT=8080
rc=0

log() { printf '[%s] %s\n' "$(date +%T)" "$*"; }
ok() { log "  [ OK ] $*"; }

alert() {
    # write to file for later review, print to screen for cron mail
    printf '%s ALERT %s\n' "$(date '+%F %T')" "$*" >>"$ALERT_LOG"
    log "  [FAIL] $*"
    rc=1
}

usage() {
    cat <<'EOF'
用法: ./check.sh [选项]

  -h, --help    显示本帮助并退出

检查项: 磁盘使用率, 内存使用率, docker 守护进程, compose 服务是否 running, 端口是否监听.
阈值取自 .env 的 DISK_THRESHOLD / MEM_THRESHOLD, 端口取自 WEB_PORT.
全部正常退出码 0; 任一项异常写入 out/alert.log 并退出码 1.
EOF
}

# ---- 0 args
for arg in "$@"; do
    case "$arg" in
        -h | --help)
            usage
            exit 0
            ;;
        *)
            printf '错误: 未知参数 %s\n\n' "$arg" >&2
            usage >&2
            exit 2
            ;;
    esac
done

# ---- 1 config from .env (missing file is fine, defaults below)
if [[ -f .env ]]; then
    set -a
    . ./.env
    set +a
fi
DISK_THRESHOLD="${DISK_THRESHOLD:-80}"
MEM_THRESHOLD="${MEM_THRESHOLD:-90}"
WEB_PORT="${WEB_PORT:-8080}"

mkdir -p out
log "巡检开始 (磁盘>${DISK_THRESHOLD}%, 内存>${MEM_THRESHOLD}%, 端口 ${WEB_PORT})"

# ---- 2 disk
if command -v df >/dev/null 2>&1; then
    disk_use=$(df -P / 2>/dev/null | awk 'NR==2 { gsub(/%/, "", $5); print $5 }' || true)
    if [[ -z "$disk_use" ]]; then
        alert "取不到磁盘使用率 (df -P / 无第二行)"
    elif [[ "$disk_use" -gt "$DISK_THRESHOLD" ]]; then
        alert "磁盘占用 ${disk_use}%, 超过阈值 ${DISK_THRESHOLD}%"
    else
        ok "磁盘占用 ${disk_use}% (阈值 ${DISK_THRESHOLD}%)"
    fi
else
    alert "系统没有 df 命令, 无法检查磁盘"
fi

# ---- 3 mem
if command -v free >/dev/null 2>&1; then
    mem_use=$(free 2>/dev/null | awk '/^Mem:/ { printf "%d", $3 / $2 * 100 }' || true)
    if [[ -z "$mem_use" ]]; then
        alert "取不到内存使用率 (free 无 Mem: 行)"
    elif [[ "$mem_use" -gt "$MEM_THRESHOLD" ]]; then
        alert "内存占用 ${mem_use}%, 超过阈值 ${MEM_THRESHOLD}%"
    else
        ok "内存占用 ${mem_use}% (阈值 ${MEM_THRESHOLD}%)"
    fi
else
    alert "系统没有 free 命令, 无法检查内存"
fi

# ---- 4 docker + containers
if ! docker info >/dev/null 2>&1; then
    alert "docker 守护进程不可用 (docker info 失败)"
else
    ok "docker 守护进程正常"
    services=$(docker compose config --services 2>/dev/null || true)
    if [[ -z "$services" ]]; then
        alert "读不出 compose 服务列表 (compose.yml 缺失或写法有误)"
    else
        running=$(docker compose ps --status running --format '{{.Service}}' 2>/dev/null || true)
        while read -r svc; do
            [[ -n "$svc" ]] || continue
            if printf '%s\n' "$running" | grep -q "^${svc}$"; then
                ok "容器 ${svc} 正在运行"
            else
                alert "容器 ${svc} 未运行 (期望 running, 已停止或不存在)"
            fi
        done <<<"$services"
    fi
fi

# ---- 5 port
if command -v ss >/dev/null 2>&1; then
    if ss -ltn 2>/dev/null | awk '{ print $4 }' | grep -q ":${WEB_PORT}$"; then
        ok "端口 ${WEB_PORT} 正在监听"
    else
        alert "端口 ${WEB_PORT} 未监听, 外部访问会失败"
    fi
else
    log "  [SKIP] 系统没有 ss 命令, 跳过端口检查"
fi

# ---- 6 summary
if [[ "$rc" -eq 0 ]]; then
    log "巡检通过: 所有检查项正常"
else
    log "巡检异常: 告警已写入 ${ALERT_LOG}, 退出码 1"
fi
exit "$rc"
