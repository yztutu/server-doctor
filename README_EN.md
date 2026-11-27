# 🩺 server-doctor

**One command. A full health check for your server — with a score.**

[中文](README.md) · [Changelog](CHANGELOG.md) · [Scoring rules](docs/scoring.md)

```bash
bash <(curl -sL https://raw.githubusercontent.com/yztutu/server-doctor/main/server-doctor.sh)
```

## What it checks

| Area | Details |
| --- | --- |
| System | OS, kernel, virtualization, uptime |
| Performance | CPU (sysbench if present), memory, swap, disk write |
| IP purity | Geolocation, ISP/ASN, proxy & hosting flags, Scamalytics fraud score, 4 DNS blacklists — combined into a purity sub-score |
| China routes | Latency to Telecom/Unicom/Mobile plus **per-hop ASN analysis**: CN2 / CU 9929 / CMIN2 / 163 / 4837 / CMI |
| Speed | International + back-to-China download |
| Unlock | Netflix (full/originals-only), YouTube, Disney+, TikTok, ChatGPT, Claude, Spotify, Bilibili region |

## Output

- Terminal report with a **0–100 score and S–D grade**
- `/tmp/server-doctor-card.txt` — text card for forums/chats
- `/tmp/server-doctor-report.html` — visual report page, screenshot-ready
- `--json` — machine-readable results in `/tmp/server-doctor.json`

## Requirements

Linux with bash, curl, ping. Optional: jq, sysbench, fio, traceroute (auto-detected).

## License

MIT — see [LICENSE](LICENSE).
