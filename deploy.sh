#!/usr/bin/env bash
# deploy.sh —— 一键部署：build → up → 等待健康 → 出报告
set -euo pipefail
cd "$(dirname "$0")"

log() { printf '[%s] %s\n' "$(date +%T)" "$*"; }
die() { printf '[%s] 错误: %s\n' "$(date +%T)" "$*" >&2; exit 1; }

usage() {
  printf '用法: %s [--help]\n' "$0"
}

if [[ "${1:-}" == "--help" ]]; then
    usage
    exit 0
fi

# 1. 检查依赖
command -v docker >/dev/null || die "缺少 docker"
docker compose version >/dev/null || die "缺少 docker compose"
command -v awk >/dev/null || die "缺少 awk"

# 2. 检查 .env
[[ -f .env ]] || die "缺少 .env，请先执行 ./init.sh"
# 读取 .env 中的变量
source .env
WEB_PORT="${WEB_PORT:-8080}"
HEALTH_TIMEOUT="${HEALTH_TIMEOUT:-120}"

log "开始部署 (端口: $WEB_PORT, 健康超时: ${HEALTH_TIMEOUT}s)"

# 3. 构建镜像
log "步骤 1/4: 构建镜像..."
docker compose build || die "镜像构建失败，部署中止"

# 4. 启动容器
log "步骤 2/4: 启动容器..."
docker compose up -d || die "容器启动失败，部署中止"

# 5. 等待健康
log "步骤 3/4: 等待服务变为 healthy (最长等待 ${HEALTH_TIMEOUT}s)..."
start_time=$(date +%s)
while true; do
    # 获取当前 web 服务的健康状态，grep 过滤 healthy
    if docker compose ps web | grep -q "(healthy)"; then
        log "服务已健康！"
        break
    fi
    
    current_time=$(date +%s)
    elapsed=$((current_time - start_time))
    if [[ "$elapsed" -ge "$HEALTH_TIMEOUT" ]]; then
        log "等待超时！"
        docker compose down
        die "部署失败，已回滚"
    fi
    sleep 3
done

# 6. 执行分析出报告
log "步骤 4/4: 执行日志分析..."
./analyze.sh || { log "分析失败"; docker compose down; exit 1; }

# 7. 打印访问地址
log "部署成功！"
echo "=================================================="
echo "报告地址: http://127.0.0.1:${WEB_PORT}/report/report.md"
echo "服务地址: http://127.0.0.1:${WEB_PORT}/"
echo "=================================================="
