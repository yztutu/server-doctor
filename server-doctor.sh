#!/usr/bin/env bash
# server-doctor.sh v2 — one-click server & IP quality check with scoring
# https://github.com/yztutu/server-doctor
set -u
if [ -t 1 ]; then B=$'\033[1m'; DIM=$'\033[2m'; R=$'\033[0m'; RED=$'\033[31m'; GRN=$'\033[32m'; YEL=$'\033[33m'; CYN=$'\033[36m'
else B=""; DIM=""; R=""; RED=""; GRN=""; YEL=""; CYN=""; fi
ok(){ printf "%s✓%s %s\n" "$GRN" "$R" "$*"; }
warn(){ printf "%s!%s %s\n" "$YEL" "$R" "$*"; }
bad(){ printf "%s✗%s %s\n" "$RED" "$R" "$*"; }
hr(){ printf "%s──────────────────────────────────────────────%s\n" "$DIM" "$R"; }
title(){ hr; printf "%s%s%s\n" "$B" "$*" "$R"; }
kv(){ printf "  %-16s %s\n" "$1" "$2"; }
have(){ command -v "$1" >/dev/null 2>&1; }
get(){ curl -s -m "${2:-8}" -A "Mozilla/5.0 (X11; Linux x86_64) server-doctor/2.0" "$1" 2>/dev/null; }
code(){ curl -s -o /dev/null -w "%{http_code}" -m "${2:-8}" -A "Mozilla/5.0 (X11; Linux x86_64)" "$1" 2>/dev/null; }
SCORE=100
deduct(){ SCORE=$((SCORE-$1)); [ "$SCORE" -lt 0 ] && SCORE=0; }
START_TS=$(date +%s)
REPORT_FILE="/tmp/server-doctor-report.txt"
printf "%s🩺 server-doctor v2%s  %s\n" "$B" "$R" "$(date '+%F %T %Z')"

# ---------- system ----------
title "System"
OS=$( (grep -h PRETTY_NAME /etc/os-release 2>/dev/null | cut -d'"' -f2) || uname -s )
kv "OS" "$OS"
kv "Kernel" "$(uname -r) ($(uname -m))"
kv "Virtualization" "$(systemd-detect-virt 2>/dev/null || echo -)"
kv "Uptime" "$(uptime -p 2>/dev/null | sed 's/^up //')"

# ---------- performance ----------
title "CPU / Memory / Disk"
CPU_MODEL=$(grep -m1 "model name" /proc/cpuinfo 2>/dev/null | cut -d: -f2- | sed 's/^ *//')
CORES=$(nproc 2>/dev/null || grep -c ^processor /proc/cpuinfo)
kv "CPU" "${CPU_MODEL:-unknown} × ${CORES:-?}"
if have sysbench; then
  S1=$(sysbench cpu --cpu-max-prime=20000 --threads=1 run 2>/dev/null | awk -F: '/events per second/{gsub(/ /,"",$2);print $2}')
  SM=$(sysbench cpu --cpu-max-prime=20000 --threads="$CORES" run 2>/dev/null | awk -F: '/events per second/{gsub(/ /,"",$2);print $2}')
  kv "CPU score" "single ${S1:-?} / multi ${SM:-?} events/s"
  MBW=$(sysbench memory --memory-block-size=1M --memory-total-size=10G run 2>/dev/null | awk -F'[()]' '/MiB\/sec/{print $2}')
  [ -n "${MBW:-}" ] && kv "Memory speed" "$MBW"
fi
kv "Memory" "$(free -m 2>/dev/null | awk '/^Mem:/{printf "%dMi used / %dMi total",$3,$2}')"
kv "Swap" "$(free -m 2>/dev/null | awk '/^Swap:/{printf "%dMi used / %dMi total",$3,$2}')"
kv "Disk /" "$(df -h / 2>/dev/null | awk 'NR==2{printf "%s used / %s total (%s)",$3,$2,$5}')"
if have fio; then
  FIO=$(fio --name=t --ioengine=libaio --rw=randrw --rwmixread=70 --bs=4k --size=256M --numjobs=1 --runtime=10 --time_based --filename=/tmp/.fio 2>/dev/null | grep -E "read:|write:" | head -2 | tr '\n' ' ')
  rm -f /tmp/.fio
  [ -n "${FIO:-}" ] && kv "fio randrw" "$FIO"
else
  DD=$( (dd if=/dev/zero of=/tmp/.sdtest bs=1M count=256 conv=fdatasync 2>&1) | awk -F, '/copied/{print $NF}' | sed 's/^ *//')
  rm -f /tmp/.sdtest
  [ -n "${DD:-}" ] && kv "Disk write" "$DD (256MB fdatasync)"
fi

# ---------- ip info & risk ----------
title "IP info & risk"
IP4=$(get "https://api.ipify.org" 6); IP6=$(get "https://api6.ipify.org" 6)
[ -n "$IP4" ] && kv "IPv4" "$IP4"
[ -n "$IP6" ] && kv "IPv6" "$IP6"
MAINIP="${IP4:-$IP6}"
if [ -n "$MAINIP" ]; then
  J=$(get "http://ip-api.com/json/${MAINIP}?fields=status,country,regionName,city,isp,org,as,proxy,hosting,mobile" 8)
  if [ -n "$J" ] && have python3; then
    read -r LOC ISP ASN PROXY HOSTING <<<"$(python3 -c "
import sys,json
d=json.loads(sys.stdin.read() or '{}')
print(d.get('country','-'),'|',d.get('isp','-'),'|',d.get('as','-'),'|',d.get('proxy'),d.get('hosting'))" <<<"$J" | awk -F'|' '{print $1"§"$2"§"$3"§"$4"§"$5}' | sed 's/§/ /g')"
    kv "Location/ISP" "$(python3 -c "
import sys,json
d=json.loads(sys.stdin.read() or '{}')
print(d.get('country','-'),'/',d.get('regionName','-'),'/',d.get('city','-'),'·',d.get('isp','-'))" <<<"$J")"
    kv "ASN" "$(python3 -c "import sys,json;print(json.loads(sys.stdin.read() or '{}').get('as','-'))" <<<"$J")"
    P=$(python3 -c "import sys,json;print(json.loads(sys.stdin.read() or '{}').get('proxy'))" <<<"$J")
    H=$(python3 -c "import sys,json;print(json.loads(sys.stdin.read() or '{}').get('hosting'))" <<<"$J")
    if [ "$P" = "True" ]; then bad "flagged as proxy/VPN by ip-api"; deduct 15; else ok "not flagged as proxy"; fi
    if [ "$H" = "True" ]; then warn "datacenter IP (normal for a VPS)"; else ok "not flagged as hosting IP"; fi
  fi
  SC=$(get "https://scamalytics.com/ip/${MAINIP}" 10 | grep -oiE "Fraud Score: *[0-9]+" | grep -oE "[0-9]+" | head -1)
  if [ -n "${SC:-}" ]; then
    if [ "$SC" -le 10 ]; then ok "Scamalytics fraud score: $SC (low)"
    elif [ "$SC" -le 50 ]; then warn "Scamalytics fraud score: $SC (medium)"; deduct 10
    else bad "Scamalytics fraud score: $SC (high)"; deduct 25; fi
  fi
  if [ -n "$IP4" ]; then
    REV=$(awk -F. '{print $4"."$3"."$2"."$1}' <<<"$IP4"); HITS=0
    for z in zen.spamhaus.org bl.spamcop.net b.barracudacentral.org dnsbl.sorbs.net; do
      nslookup "${REV}.${z}" 1.1.1.1 >/dev/null 2>&1 && HITS=$((HITS+1))
    done
    if [ "$HITS" -eq 0 ]; then ok "no hits on 4 DNS blacklists"; else bad "listed on $HITS of 4 DNS blacklists"; deduct $((HITS*10)); fi
  fi
fi

# ---------- latency & route ----------
title "Latency & return route to China"
ping_ms(){ local out; out=$(ping -c 4 -W 2 "$1" 2>/dev/null | awk -F/ '/rtt|round-trip/{print $5}'); [ -n "$out" ] && printf "%s" "${out%.*}" || echo "-1"; }
route_name(){
  local hops="$1"
  if grep -qE "59\.43\." <<<"$hops"; then echo "CN2 (GIA/GT)"
  elif grep -qE "218\.105\.|210\.51\." <<<"$hops"; then echo "CUG 9929"
  elif grep -qE "223\.120\." <<<"$hops"; then echo "CMIN2"
  elif grep -qE "219\.158\." <<<"$hops"; then echo "CU 4837"
  elif grep -qE "202\.97\." <<<"$hops"; then echo "CT 163"
  elif grep -qE "221\.183\.|221\.176\." <<<"$hops"; then echo "CMI"
  else echo "普通/未知"; fi
}
trace_hops(){
  if have traceroute; then traceroute -n -w 2 -q 1 -m 18 "$1" 2>/dev/null | awk '{print $2}'
  elif have tracepath; then tracepath -n "$1" 2>/dev/null | awk '{print $2}' | tr -d ':'
  elif have mtr; then mtr -n --report --report-cycles 1 "$1" 2>/dev/null | awk '{print $2}'
  else echo ""; fi
}
check_route(){
  local name="$1" ip="$2" ms hops rn
  ms=$(ping_ms "$ip")
  if [ "$ms" = "-1" ]; then kv "$name" "timeout"; deduct 5; return; fi
  hops=$(trace_hops "$ip" | tr '\n' ' ')
  rn=$(route_name "$hops")
  kv "$name" "${ms} ms · $rn"
  case "$rn" in *"CN2"*|*"9929"*|*"CMIN2"*) ok "$name 走精品线路" ;; esac
  if [ "$ms" -gt 250 ] 2>/dev/null; then warn "$name 延迟偏高"; deduct 5; fi
}
check_route "Telecom (SH)" 202.96.209.133
check_route "Unicom (BJ)" 210.21.196.6
check_route "Mobile (BJ)" 221.179.155.161

# ---------- speed ----------
title "Download speed"
dl_speed(){
  local url="$1" sp
  sp=$(curl -s -o /dev/null -w "%{speed_download}" -m 15 "$url" 2>/dev/null)
  if [ -n "$sp" ] && [ "$sp" != "0" ]; then awk -v s="$sp" 'BEGIN{printf "%.1f Mbps", s*8/1000000}'; else echo "-"; fi
}
kv "Cachefly (global)" "$(dl_speed "https://cachefly.cachefly.net/50mb.test")"
kv "Hetzner (DE)" "$(dl_speed "https://speed.hetzner.de/100MB.bin")"

# ---------- unlock ----------
title "Streaming / AI unlock"
nf=$(code "https://www.netflix.com/title/81280792")
case "$nf" in
  200) ok "Netflix — 全区解锁" ;;
  404) ok "Netflix — 仅自制剧" ;;
  403|000) bad "Netflix — 被墙"; deduct 5 ;;
  *) warn "Netflix — HTTP $nf" ;;
esac
yt=$(get "https://www.youtube.com/premium")
if grep -q "Premium is not available" <<<"$yt"; then bad "YouTube Premium — 本区不可用"; deduct 3
elif [ -n "$yt" ]; then ok "YouTube — 可用 (区域 $(grep -o '"countryCode":"[A-Z]*"' <<<"$yt" | head -1 | cut -d'"' -f4))"; else bad "YouTube — 不可达"; deduct 5; fi
dz=$(code "https://www.disneyplus.com")
case "$dz" in 200|301|302|307) ok "Disney+ — 可达" ;; 403|000) bad "Disney+ — 被墙"; deduct 3 ;; *) warn "Disney+ — HTTP $dz" ;; esac
tk=$(get "https://www.tiktok.com" )
if [ -n "$tk" ]; then ok "TikTok — 网页可达"; else warn "TikTok — 网页不可达"; fi
cg=$(code "https://chatgpt.com")
case "$cg" in 200|403) ok "ChatGPT — 可达" ;; 000) bad "ChatGPT — 不可达"; deduct 5 ;; *) warn "ChatGPT — HTTP $cg" ;; esac
cl=$(code "https://claude.ai")
case "$cl" in 200|403|307|302) ok "Claude — 可达" ;; 000) bad "Claude — 不可达"; deduct 3 ;; *) warn "Claude — HTTP $cl" ;; esac
bili=$(get "https://api.bilibili.com/x/web-interface/zone")
if [ -n "$bili" ] && have python3; then
  kv "Bilibili 判定区域" "$(python3 -c "import sys,json;print(json.loads(sys.stdin.read() or '{}').get('data',{}).get('country','-'))" <<<"$bili")"
fi
sp=$(code "https://open.spotify.com")
case "$sp" in 200|301|302) ok "Spotify — 可达" ;; 403|000) warn "Spotify — 受限/不可达" ;; *) warn "Spotify — HTTP $sp" ;; esac

# ---------- verdict ----------
hr
if   [ "$SCORE" -ge 90 ]; then GRADE="S · 极品"
elif [ "$SCORE" -ge 80 ]; then GRADE="A · 优秀"
elif [ "$SCORE" -ge 65 ]; then GRADE="B · 良好"
elif [ "$SCORE" -ge 50 ]; then GRADE="C · 一般"
else GRADE="D · 较差"; fi
printf "%s体检评分：%d / 100 — %s%s\n" "$B" "$SCORE" "$GRADE" "$R"
printf "%s用时 %ss · 完整报告可加 --report 导出（开发中）%s\n" "$DIM" "$(( $(date +%s) - START_TS ))" "$R"
