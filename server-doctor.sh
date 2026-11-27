#!/usr/bin/env bash
# server-doctor.sh — one-click server & IP quality check
# https://github.com/yztutu/server-doctor
# Usage: bash server-doctor.sh [--no-speed]
set -u
LANG=C

# ---------- tiny helpers ----------
if [ -t 1 ]; then
  B=$'\033[1m'; DIM=$'\033[2m'; R=$'\033[0m'
  RED=$'\033[31m'; GRN=$'\033[32m'; YEL=$'\033[33m'; CYN=$'\033[36m'
else
  B=""; DIM=""; R=""; RED=""; GRN=""; YEL=""; CYN=""
fi
ok()   { printf "%s✓%s %s\n" "$GRN" "$R" "$*"; }
warn() { printf "%s!%s %s\n" "$YEL" "$R" "$*"; }
bad()  { printf "%s✗%s %s\n" "$RED" "$R" "$*"; }
hr()   { printf "%s────────────────────────────────────────%s\n" "$DIM" "$R"; }
title(){ hr; printf "%s%s%s\n" "$B" "$*" "$R"; }
kv()   { printf "  %-14s %s\n" "$1" "$2"; }
have() { command -v "$1" >/dev/null 2>&1; }
get()  { curl -s -m "${2:-8}" -A "server-doctor/1.0" "$1" 2>/dev/null; }
jget() { # json field picker without jq dependency
  if have jq; then jq -r "$2 // \"-\"" <<<"$1" 2>/dev/null
  else python3 -c "import sys,json;d=json.load(sys.stdin);print(eval(sys.argv[1]))" "$3" <<<"$1" 2>/dev/null || echo "-"; fi
}

START_TS=$(date +%s)
printf "%s🩺 server-doctor%s  %s\n" "$B" "$R" "$(date '+%F %T %Z')"

# ---------- system ----------
title "System"
OS=$( (grep -h PRETTY_NAME /etc/os-release 2>/dev/null | cut -d'"' -f2) || uname -s )
KERNEL=$(uname -r); ARCH=$(uname -m)
VIRT=$(systemd-detect-virt 2>/dev/null || echo "-")
UPTIME=$(uptime -p 2>/dev/null | sed 's/^up //')
kv "OS" "$OS"
kv "Kernel" "$KERNEL ($ARCH)"
kv "Virtualization" "$VIRT"
kv "Uptime" "${UPTIME:-$(uptime | awk -F, '{print $1}')}"

# ---------- cpu / mem / disk ----------
title "CPU / Memory / Disk"
CPU_MODEL=$(grep -m1 "model name" /proc/cpuinfo 2>/dev/null | cut -d: -f2- | sed 's/^ *//')
CORES=$(nproc 2>/dev/null || grep -c ^processor /proc/cpuinfo)
kv "CPU" "${CPU_MODEL:-unknown} × ${CORES:-?}"
if have sysbench; then
  CPU_SCORE=$(sysbench cpu --cpu-max-prime=20000 --threads="$CORES" run 2>/dev/null | awk -F: '/events per second/{gsub(/ /,"",$2);print $2}')
  [ -n "${CPU_SCORE:-}" ] && kv "CPU score" "$CPU_SCORE events/s (sysbench, all cores)"
fi
MEM=$(free -m 2>/dev/null | awk '/^Mem:/{printf "%dMi used / %dMi total", $3, $2}')
SWAP=$(free -m 2>/dev/null | awk '/^Swap:/{printf "%dMi used / %dMi total", $3, $2}')
kv "Memory" "${MEM:-unknown}"
kv "Swap" "${SWAP:-unknown}"
DISK=$(df -h / 2>/dev/null | awk 'NR==2{printf "%s used / %s total (%s)", $3, $2, $5}')
kv "Disk /" "${DISK:-unknown}"
# quick sequential write test (64MB, sync) — read-only systems skipped
if dd if=/dev/zero of=/tmp/.sdtest bs=1M count=64 oflag=direct 2>/dev/null; then
  :
fi
if [ -f /tmp/.sdtest ]; then rm -f /tmp/.sdtest; fi
DD=$( (dd if=/dev/zero of=/tmp/.sdtest bs=1M count=64 conv=fdatasync 2>&1) | awk -F, '/copied/{print $NF}' | sed 's/^ *//')
rm -f /tmp/.sdtest
[ -n "${DD:-}" ] && kv "Disk write" "$DD (64MB fdatasync)"

# ---------- ip info & risk ----------
title "IP info & risk"
IP4=$(get "https://api.ipify.org" 6)
IP6=$(get "https://api6.ipify.org" 6)
[ -n "$IP4" ] && kv "IPv4" "$IP4"
[ -n "$IP6" ] && kv "IPv6" "$IP6"
MAINIP="${IP4:-$IP6}"
if [ -n "$MAINIP" ]; then
  J=$(get "http://ip-api.com/json/${MAINIP}?fields=status,country,regionName,city,isp,org,as,proxy,hosting,mobile" 8)
  if [ -n "$J" ]; then
    kv "Location" "$(jget "$J" '.country' "d.get('country','-')") / $(jget "$J" '.regionName' "d.get('regionName','-')") / $(jget "$J" '.city' "d.get('city','-')")"
    kv "ISP" "$(jget "$J" '.isp' "d.get('isp','-')")"
    kv "ASN" "$(jget "$J" '.as' "d.get('as','-')")"
    PROXY=$(jget "$J" '.proxy' "d.get('proxy')"); HOSTING=$(jget "$J" '.hosting' "d.get('hosting')")
    [ "$PROXY" = "true" ] && warn "flagged as proxy/VPN by ip-api" || ok "not flagged as proxy by ip-api"
    [ "$HOSTING" = "true" ] && warn "datacenter/hosting IP (normal for a VPS)" || ok "not flagged as hosting IP"
  fi
  # DNSBL spot checks
  if [ -n "$IP4" ]; then
    REV=$(awk -F. '{print $4"."$3"."$2"."$1}' <<<"$IP4")
    HITS=0; ZONES="zen.spamhaus.org bl.spamcop.net b.barracudacentral.org"
    for z in $ZONES; do
      if getent hosts "${REV}.${z}" >/dev/null 2>&1 || nslookup "${REV}.${z}" >/dev/null 2>&1; then HITS=$((HITS+1)); fi
    done
    if [ "$HITS" -eq 0 ]; then ok "no hits on 3 major DNS blacklists"; else bad "listed on $HITS of 3 DNS blacklists"; fi
  fi
fi

# ---------- china latency ----------
title "Latency to China (ping ×4)"
ping_ms() {
  local host="$1" out
  out=$(ping -c 4 -W 2 "$host" 2>/dev/null | awk -F/ '/rtt|round-trip/{print $5}')
  if [ -n "$out" ]; then printf "%s ms" "${out%.*}"; else echo "timeout"; fi
}
kv "Telecom (SH)" "$(ping_ms 202.96.209.133)"
kv "Unicom (BJ)"  "$(ping_ms 210.21.196.6)"
kv "Mobile (BJ)"  "$(ping_ms 221.179.155.161)"
kv "Google DNS"   "$(ping_ms 8.8.8.8)"

# ---------- unlock checks ----------
title "Streaming / AI unlock"
nf=$(curl -s -o /dev/null -w "%{http_code}" -m 8 "https://www.netflix.com/title/81280792" -A "Mozilla/5.0" 2>/dev/null)
case "$nf" in
  200) ok "Netflix — full library region" ;;
  404) ok "Netflix — reachable (originals only in this region)" ;;
  403|000) bad "Netflix — blocked" ;;
  *) warn "Netflix — HTTP $nf" ;;
esac
yt=$(get "https://www.youtube.com/premium" 8)
if grep -q "Premium is not available" <<<"$yt"; then bad "YouTube Premium — not available in this region"
elif [ -n "$yt" ]; then
  YTC=$(grep -o '"countryCode":"[A-Z]*"' <<<"$yt" | head -1 | cut -d'"' -f4)
  ok "YouTube — reachable${YTC:+ (region $YTC)}"
else bad "YouTube — unreachable"; fi
cg=$(curl -s -o /dev/null -w "%{http_code}" -m 8 "https://chatgpt.com" -A "Mozilla/5.0" 2>/dev/null)
case "$cg" in 200|403) ok "ChatGPT — web reachable (403 here usually means Cloudflare, not a ban)" ;; 000) bad "ChatGPT — unreachable" ;; *) warn "ChatGPT — HTTP $cg" ;; esac
bili=$(get "https://api.bilibili.com/x/web-interface/zone" 8)
if [ -n "$bili" ]; then
  kv "Bilibili zone" "$(jget "$bili" '.data.country' "d['data'].get('country','-')")"
fi

hr
printf "%sDone in %ss.%s Issues above marked with ! or ✗ are the ones worth a second look.\n" "$DIM" "$(( $(date +%s) - START_TS ))" "$R"
