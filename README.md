# 本地大模型调优实录 — 4.5 万条生产请求拆出来的真相

> 压测 67 tok/s，生产只有 35？拆完 45863 条生产请求，真相是：
> **agent 场景 77% 的时间花在 prefill（读你的问题），不是 decode（写答案）。**
> 本仓库是配套系列第二集：第一集[《双模型智能分流》](https://github.com/cx08080088/local-ai-smart-router)解决"谁来回"，本仓库解决"怎么跑得快"。

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
![Platform](https://img.shields.io/badge/platform-Linux%20%2B%20CUDA-blue)

## 📊 实测数据（生产环境，45863 条请求样本）

| 指标 | 数值 | 说明 |
|---|---|---|
| 生产 decode 中位 | 35.1 tok/s | 压测值 67.5 的一半，差距全是 prefill |
| prefill 占比（agent 场景） | **77%** | 与社区 29854 请求实证一致 |
| 前缀缓存命中率 | **93.9%** | 116M/124M prompt token 复用，第一杠杆 |
| 投机解码 decode | **71.4 tok/s** | dflash/lookup 类草稿，无需换卡 |
| 单客户端拖垮全链路 | 120s 超时 → **4.82s** | 负载隔离案例，定位全程 20 分钟 |

## 🎯 调优三板斧（指标驱动，不玄学）

```
① 先看缓存命中率     >90% 健康；<70% 先修 prompt 结构（system 稳定 + 前缀复用）
② 再拆 prefill/decode  prefill 慢 → 缓存/量化/上下文长度；decode 慢 → 投机解码/批量
③ 最后隔离负载        一个客户端一个队列；大请求永远不该排在交互请求前面
```

完整方法论与判读路径：[docs/TUNING_PLAYBOOK.md](docs/TUNING_PLAYBOOK.md)

## 🧰 等价开源配置速查

不绑定任何商业引擎，主流开源栈的等价做法（llama.cpp 为例）：

| 目标 | llama.cpp 参数 | 说明 |
|---|---|---|
| 前缀缓存 | `--cache-reuse 256` | 复用已有前缀 KV，重复 system 场景 TTFT -35% |
| 投机解码（复写场景） | `--spec-type ngram-mod` | JSON/模板输出 +48%，无损 |
| 上下文 | `-c 32768` 起 | 量力而行，KV cache 占显存与上下文线性相关 |
| 全量进显存 | `-ngl 99` | 掉层到内存速度腰斩 |
| 结构化输出 | `--jinja` | 不加则 tool call 变纯文本 |

vLLM 语境：`--enable-prefix-caching`（默认开）、`--block-size`、量化 KV 等，
判读方法一致，指标口径见手册。

## 📁 仓库结构

```
├── docs/
│   ├── TUNING_PLAYBOOK.md   # 调优手册：指标判读 + 排查路径 + 三板斧展开
│   └── OPS_PITFALLS.md      # GPU 服务器运维踩坑（驱动/DKMS/systemd 全真案）
├── bench/
│   └── prod_profile.sh      # 生产日志画像脚本模板：tok/s 分布 + prefill 占比
└── LICENSE
```

## 🔗 系列导航

| 集 | 主题 | 仓库 |
|---|---|---|
| EP1 | 老显卡给大模型当前台（分流提速 3.6×） | [local-ai-smart-router](https://github.com/cx08080088/local-ai-smart-router) |
| **EP2** | **主力机调优实录（35→71 tok/s）（本仓库）** | 本仓库 |
| EP3 | ComfyUI 出图不炸显存（8G 卡） | [local-comfyui-pack](https://github.com/cx08080088/local-comfyui-pack) |
| EP4 | 自建聊天 APP | [freechat-selfhosted](https://github.com/cx08080088/freechat-selfhosted) |
| EP5 | 给老婆做的减脂 APP · 一套代码跑 5 端 | [chili-fatloss-app](https://github.com/cx08080088/chili-fatloss-app) |
| EP6 | 自托管文件盘，替代网盘 | [self-hosted-file-manager](https://github.com/cx08080088/self-hosted-file-manager) |
| EP7 | 律所数字化 · 线索到立案全流程 | [legal-assistant-stack](https://github.com/cx08080088/legal-assistant-stack) |
| EP8 | 闲鱼运营 · 自己当老板 | [xianyu-ops-lab](https://github.com/cx08080088/xianyu-ops-lab) |
| EP9 | 自己搭建私域直播平台 | [private-live-stack](https://github.com/cx08080088/private-live-stack) |
| EP10 | 灵貂网络 · 赋能企业 | [lynferret-enterprise](https://github.com/cx08080088/lynferret-enterprise) |

## 📜 License

[MIT](LICENSE)
