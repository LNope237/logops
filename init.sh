#!/usr/bin/env bash
# logops/init.sh - M1: check deps, create dirs, generate .env
# idempotent: 2nd run prints "exists, skip"; never overwrite .env
# usage: ./init.sh [-h|--help]
set -euo pipefail

# cron PATH only has /usr/bin:/bin, docker may live in /usr/local/bin
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH:-}"

cd "$(dirname "$0")"

log() { printf '[%s] %s\n' "$(date +%T)" "$*"; }
die() {
    printf '[%s] 错误: %s\n' "$(date +%T)" "$*" >&2
    exit 1
}

usage() {
    cat <<'EOF'
用法: ./init.sh [选项]

  -h, --help    显示本帮助并退出

作用: 检查 bash/docker/compose/awk 等依赖, 创建 data/logs out conf 目录,
      从 .env.example 生成 .env 并写入随机密码.
      脚本可重复执行; .env 已存在时不会覆盖.
退出码: 0 成功 / 1 运行期错误 / 2 参数错误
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

# ---- 1 deps
log "步骤 1/3 检查依赖"

for cmd in bash docker awk sed grep chmod date; do
    command -v "$cmd" >/dev/null 2>&1 || die "缺少依赖: $cmd (请先安装后再执行 ./init.sh)"
    log "  [ OK ] $cmd"
done

# compose v2 is a docker subcommand, not a separate binary; must probe by running
if ! docker compose version >/dev/null 2>&1; then
    die "缺少 docker compose (需要 Compose v2 插件, 命令是 docker compose, 中间是空格不是连字符)"
fi
log "  [ OK ] docker compose $(docker compose version --short 2>/dev/null || printf 'v2')"

# ---- 2 dirs
log "步骤 2/3 创建目录"

for dir in data/logs out conf; do
    if [[ -d "$dir" && -f .env ]]; then  # only 2nd+ run skips; 1st run always creates
        log "  目录 $dir 已存在, 跳过"
    else
        mkdir -p "$dir"
        log "  创建目录 $dir"
    fi
done

# ---- 3 .env
log "步骤 3/3 生成 .env"

if [[ -f .env ]]; then
    # idempotent core: skip when exists, never overwrite
    log "  .env 已存在, 跳过 (不覆盖已有密码)"
    chmod 600 .env 2>/dev/null || true
else
    [[ -f .env.example ]] || die "找不到 .env.example, 仓库不完整 (.env.example 必须入库)"
    cp .env.example .env

    # random password: epoch + PID + two $RANDOM, no openssl needed
    random_pass="logops$(date +%s)$$${RANDOM}${RANDOM}"
    sed -i "s/^DB_PASSWORD=.*/DB_PASSWORD=${random_pass}/" .env

    # sed returns 0 even when nothing matched; read back to confirm
    grep -q "^DB_PASSWORD=${random_pass}$" .env ||
        die ".env 里的 DB_PASSWORD 没有被替换 (检查 .env.example 是否有 DB_PASSWORD= 这一行)"

    chmod 600 .env
    log "  .env 已生成 (DB_PASSWORD 已替换为随机值, 权限 600)"
fi

# ---- done
port=$(awk -F= '/^WEB_PORT=/{print $2}' .env 2>/dev/null || true)
log "初始化完成: 依赖齐全, data/logs out conf .env 就绪"
log "  对外端口 WEB_PORT=${port:-未设置}"
log "  下一步: ./analyze.sh --log data/logs/access.log --top 10 --out out"
