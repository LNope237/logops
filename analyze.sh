#!/usr/bin/env bash
# analyze.sh —— 日志分析：输出 out/report.md 与 out/summary.csv
set -euo pipefail
cd "$(dirname "$0")"

LOG="data/logs/access.log"
TOP=10
OUT="out"

usage() {
  printf '用法: %s [--log 路径] [--top N] [--out 目录]\n' "$0"
  printf '  --log  日志路径，默认 data/logs/access.log\n'
  printf '  --top  TOP N 的 N，默认 10\n'
  printf '  --out  输出目录，默认 out\n'
}

# ---------- 参数解析：缺值/非法 → usage + exit 2 ----------
while [[ $# -gt 0 ]]; do
  case "$1" in
    --log|-log)
      [[ $# -ge 2 ]] || { usage; exit 2; }
      LOG="$2"; shift 2 ;;
    --top)
      [[ $# -ge 2 ]] || { usage; exit 2; }
      TOP="$2"; shift 2 ;;
    --out)
      [[ $# -ge 2 ]] || { usage; exit 2; }
      OUT="$2"; shift 2 ;;
    --help)
      usage; exit 0 ;;
    *)
      usage; exit 2 ;;
  esac
done

# ---------- 运行期校验：exit 1 ----------
[[ -f "$LOG" ]] || { echo "错误: 日志不存在: $LOG" >&2; exit 1; }
[[ "$TOP" =~ ^[0-9]+$ ]] || { usage; exit 2; }
mkdir -p "$OUT"

# ---------- 六类指标 ----------
total=$(awk 'END{print NR}' "$LOG")                          # 1 总请求
ips=$(awk '{print $1}' "$LOG" | sort -u | wc -l)             # 2 独立 IP

# 3 TOP N URL
top_urls=$(awk '{print $7}' "$LOG" | sort | uniq -c | sort -rn | head -n "$TOP")

# 4 状态码分布
code_dist=$(awk '{print $9}' "$LOG" | sort | uniq -c | sort -rn)

# 5 5xx 明细
c5xx=$(awk '$9 ~ /^5/' "$LOG" | wc -l)
detail5xx=$(awk '$9 ~ /^5/ {print $9, $7}' "$LOG" | sort | uniq -c | sort -rn || true)

# 6 按小时趋势
hourly=$(awk '{split($4, a, ":"); print a[2]}' "$LOG" | sort | uniq -c | sort -k2n)

# ---------- 唯一性自检 ----------
code_sum=$(awk '{print $9}' "$LOG" | wc -l)
hour_sum=$(awk '{split($4, a, ":"); print a[2]}' "$LOG" | wc -l)
if [[ "$total" -ne "$code_sum" && "$total" -ne "$hour_sum" ]]; then
  echo "错误: 唯一性自检失败 total=$total code_sum=$code_sum hour_sum=$hour_sum" >&2
  exit 1
fi

# ---------- 写 report.md ----------
{
  echo "# 访问日志分析报告"
  echo
  echo "生成时间: $(date '+%F %T')"
  echo
  echo "## 1. 总览"
  echo "| 指标 | 值 |"
  echo "| --- | --- |"
  echo "| 总请求数 | $total |"
  echo "| 独立 IP 数 | $ips |"
  echo "| 5xx 总数 | $c5xx |"
  echo
  echo "## 2. TOP $TOP URL"
  echo '```'
  echo "$top_urls"
  echo '```'
  echo
  echo "## 3. 状态码分布"
  echo '```'
  echo "$code_dist"
  echo '```'
  echo
  echo "## 4. 5xx 明细"
  echo '```'
  echo "${detail5xx:-（无 5xx）}"
  echo '```'
  echo
  echo "## 5. 按小时请求趋势"
  echo '```'
  echo "$hourly"
  echo '```'
} > "$OUT/report.md"

# ---------- 写 summary.csv ----------
{
  echo "指标,值"
  echo "总请求数,$total"
  echo "独立IP数,$ips"
  echo "5xx总数,$c5xx"
} > "$OUT/summary.csv"

echo "分析完成: $OUT/report.md 与 $OUT/summary.csv"
