# 使用说明

## 一键运行

```bash
bash <(curl -sL https://raw.githubusercontent.com/yztutu/server-doctor/main/server-doctor.sh)
```

## 环境要求

- Linux（Debian / Ubuntu / CentOS / Alpine 均可），bash 4+
- 必需：curl、ping、dd（系统自带）
- 可选：jq、sysbench、fio、traceroute（装了会自动用上，检测更全）

Debian/Ubuntu 装齐可选依赖：

```bash
apt update && apt install -y jq sysbench traceroute fio
```

## 输出文件

| 文件 | 内容 |
| --- | --- |
| `/tmp/server-doctor-card.txt` | 文本成绩单，适合贴论坛/群 |
| `/tmp/server-doctor-report.html` | 可视化报告页，浏览器打开可截图 |

## 常见问题

见 [faq.md](faq.md)。
