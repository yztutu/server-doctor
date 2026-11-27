# 🩺 server-doctor

[![Version](https://img.shields.io/badge/version-3.2.0-blue)](CHANGELOG.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![ShellCheck](https://img.shields.io/badge/shellcheck-passing-brightgreen)](.github/workflows/shellcheck.yml)
[![Platform](https://img.shields.io/badge/platform-Linux-lightgrey)](#)

[English](README_EN.md) · [更新日志](CHANGELOG.md) · [评分规则](docs/scoring.md) · [常见问题](docs/faq.md)

**一条命令，给你的服务器做一次全身体检，最后还给你打个分。**

买了新 VPS 不知道好不好？IP 干不干净、解锁行不行、回国延迟高不高——不用再东拼西凑十几个脚本了。

```bash
bash <(curl -sL https://raw.githubusercontent.com/yztutu/server-doctor/main/server-doctor.sh)
```

![bash](https://img.shields.io/badge/bash-4.0%2B-4EAA25) ![license](https://img.shields.io/badge/license-MIT-blue)

## 它查什么

| 板块 | 内容 |
| --- | --- |
| 系统 | 系统版本、内核、虚拟化类型、开机时长 |
| 性能 | CPU 型号与核数、内存/交换、磁盘占用与写入速度 |
| IP 体检 | 归属地、运营商、ASN、Scamalytics 欺诈分、四大 DNS 黑名单，合成一个**纯净度小分** |
| 回国线路 | 三网延迟 + **逐跳 ASN 路由分析**：CN2 / 9929 / CMIN2 / 163 / 4837 自动判定 |
| 解锁 | Netflix（全区/仅自制/被墙）、YouTube 区域、ChatGPT、B 站区域判定 |

输出长这样（节选）：

```
🩺 server-doctor  2026-11-27 19:20:11 CST
────────────────────────────────────────
IP info & risk
  IPv4           134.185.x.x
  Location       South Korea / Gyeonggi-do / Chuncheon
  ✓ not flagged as proxy by ip-api
  ✓ no hits on 3 major DNS blacklists
────────────────────────────────────────
Latency to China (ping ×4)
  Telecom (SH)   71 ms
  Unicom (BJ)    88 ms
  Mobile (BJ)    64 ms
```

## 为什么写这个

市面上的测评脚本要么只测性能、要么只测解锁，查 IP 干净程度还得再开网页一个个输。这个脚本把「买完一台服务器最想知道的几件事」合并成一次运行：**性能、IP 风险、三网延迟、解锁**，半分钟出结果，✓ / ! / ✗ 标好，哪里有问题一眼看见。

零依赖：只需要系统自带的 `curl`、`ping`、`dd`，有 `jq`/`sysbench` 会自动用上，没有也不影响。

## 路线图

- [x] 回程路由判定（逐跳 ASN：CN2 / 9929 / CMIN2 / 163 / 4837 / CMI）
- [x] 国际测速（下载）
- [x] 成绩单卡片（总分 + 纯净度 + 解锁数，存 /tmp 可直接晒到论坛）
- [ ] 结果导出为图片报告
- [ ] IPv6 专项检测

有想加的检测项，欢迎开 issue。

## English

One command, a full health check for your VPS: system info, CPU/memory/disk, IP reputation (proxy/hosting flags + DNSBL), latency to China Telecom/Unicom/Mobile, and unlock checks for Netflix, YouTube, ChatGPT and Bilibili. No dependencies beyond curl/ping/dd.

```bash
bash <(curl -sL https://raw.githubusercontent.com/yztutu/server-doctor/main/server-doctor.sh)
```

## License

MIT
