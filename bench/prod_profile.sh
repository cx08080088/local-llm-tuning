#!/usr/bin/env bash
# 生产日志画像脚本模板 —— 从推理服务日志抽 tok/s 分布 + prefill 占比
# 用途：调优前建立基线（见 docs/TUNING_PLAYBOOK.md 第 0 节）
#
# 用法: LOG_FILE=引擎日志路径 bash prod_profile.sh
# 适配: 按你的推理引擎日志格式修改 GREP/正则（示例为 llama.cpp 风格 timings 行）
#
# 日志行示例（llama.cpp llama-server）:
#   prompt eval time =   3864.85 ms /  4521 tokens (1169.77 tokens per second)
#          eval time =   2260.47 ms /   320 tokens (  141.12 tokens per second)

set -euo pipefail
LOG_FILE="${LOG_FILE:?set LOG_FILE=/path/to/engine.log}"
TAIL_N="${TAIL_N:-20000}"   # 取最近 N 行，避免全量扫

echo "=== 生产日志画像: $LOG_FILE (最近 $TAIL_N 行) ==="

# 1) 抽 prefill 行（prompt eval）
grep 'prompt eval time' "$LOG_FILE" | tail "$TAIL_N" > /tmp/prod_prefill.txt || true
# 2) 抽 decode 行（eval）
grep -E '^\s+eval time' "$LOG_FILE" | tail "$TAIL_N" > /tmp/prod_decode.txt || true

python3 - <<'PY'
import re

def parse(path, pat):
    rows = []
    for line in open(path, errors="ignore"):
        m = re.search(pat, line)
        if m:
            tok, sec = int(m.group(2)), float(m.group(1)) / 1000
            if sec > 0:
                rows.append((sec, tok, tok / sec))
    return rows

pre = parse("/tmp/prod_prefill.txt",
            r'(\d+\.?\d*)\s*ms\s*/\s*(\d+)\s*tokens')
dec = parse("/tmp/prod_decode.txt",
            r'(\d+\.?\d*)\s*ms\s*/\s*(\d+)\s*tokens')

def stat(rows, name):
    if not rows:
        print(f"{name}: 无样本"); return None
    tps = sorted(r[2] for r in rows)
    toks = sum(r[1] for r in rows)
    secs = sum(r[0] for r in rows)
    n = len(tps)
    print(f"{name}: 样本={n}  中位={tps[n//2]:.1f} tok/s  "
          f"P25={tps[n//4]:.1f}  P75={tps[3*n//4]:.1f}  "
          f"总token={toks:,}  总耗时={secs:.0f}s")
    return toks

pt = stat(pre, "PREFILL")
dt = stat(dec, "DECODE ")
if pt and dt:
    # agent 场景关键指标: prefill 时间占比
    p_secs = sum(r[0] for r in pre)
    d_secs = sum(r[0] for r in dec)
    total = p_secs + d_secs
    if total > 0:
        print(f"\n>>> prefill 时间占比 = {p_secs/total*100:.1f}%  "
              f"(社区 agent 实证 ~77%; 占比高 => 优先修缓存, 别急着换卡)")
PY

echo "=== 提示: 把本脚本的口径跑在'改动前/后'各一次, 才是 A/B ==="
