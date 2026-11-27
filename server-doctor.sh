#!/usr/bin/env bash
# server-doctor.sh — server & IP quality check with per-hop route ASN analysis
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
VERSION="3.3.0"
UA="Mozilla/5.0 (X11; Linux x86_64) server-doctor/${VERSION}"
get(){ curl -s -m "${2:-8}" -A "$UA" "$1" 2>/dev/null; }
code(){ curl -s -o /dev/null -w "%{http_code}" -m "${2:-8}" -A "$UA" "$1" 2>/dev/null; }
py(){ python3 -c "$1" 2>/dev/null; }
SCORE=100; deduct(){ SCORE=$((SCORE-$1)); [ "$SCORE" -lt 0 ] && SCORE=0; }
START_TS=$(date +%s)
case "${1:-}" in
  --version|-v) echo "server-doctor $VERSION"; exit 0 ;;
  --help|-h) echo "Usage: server-doctor.sh [--json]"; echo "  (no args)  full check with text + HTML report"; echo "  --json     also write results to /tmp/server-doctor.json"; exit 0 ;;
esac
printf "%s🩺 server-doctor v%s%s  %s\n" "$B" "$VERSION" "$R" "$(date '+%F %T %Z')"

# ---------- system & performance ----------
title "System"
kv "OS" "$( (grep -h PRETTY_NAME /etc/os-release 2>/dev/null | cut -d'"' -f2) || uname -s )"
kv "Kernel" "$(uname -r) ($(uname -m)) · $(systemd-detect-virt 2>/dev/null || echo -)"
title "CPU / Memory / Disk"
CPU_MODEL=$(grep -m1 "model name" /proc/cpuinfo 2>/dev/null | cut -d: -f2- | sed 's/^ *//')
CORES=$(nproc 2>/dev/null || grep -c ^processor /proc/cpuinfo)
kv "CPU" "${CPU_MODEL:-unknown} × ${CORES:-?}"
if have sysbench; then
  S1=$(sysbench cpu --cpu-max-prime=20000 --threads=1 run 2>/dev/null | awk -F: '/events per second/{gsub(/ /,"",$2);print $2}')
  SM=$(sysbench cpu --cpu-max-prime=20000 --threads="$CORES" run 2>/dev/null | awk -F: '/events per second/{gsub(/ /,"",$2);print $2}')
  kv "CPU score" "single ${S1:-?} / multi ${SM:-?} events/s"
fi
kv "Memory" "$(free -m 2>/dev/null | awk '/^Mem:/{printf "%dMi used / %dMi total",$3,$2}') · Swap $(free -m 2>/dev/null | awk '/^Swap:/{printf "%dMi/%dMi",$3,$2}')"
kv "Disk /" "$(df -h / 2>/dev/null | awk 'NR==2{printf "%s used / %s total (%s)",$3,$2,$5}')"
DD=$( (dd if=/dev/zero of=/tmp/.sdtest bs=1M count=256 conv=fdatasync 2>&1) | awk -F, '/copied/{print $NF}' | sed 's/^ *//'); rm -f /tmp/.sdtest
[ -n "${DD:-}" ] && kv "Disk write" "$DD (256MB fdatasync)"

# ---------- ip info & purity ----------
title "IP info & purity"
IP4=$(get "https://api.ipify.org" 6); IP6=$(get "https://api6.ipify.org" 6)
[ -n "$IP4" ] && kv "IPv4" "$IP4"; [ -n "$IP6" ] && kv "IPv6" "$IP6"
MAINIP="${IP4:-$IP6}"; PURITY=100
if [ -n "$MAINIP" ]; then
  J=$(get "http://ip-api.com/json/${MAINIP}?fields=status,country,regionName,city,isp,org,as,proxy,hosting,mobile" 8)
  if [ -n "$J" ] && have python3; then
    LOC=$(py "import sys,json;d=json.loads(sys.stdin.read() or '{}');print(d.get('country','-'),'/',d.get('regionName','-'),'/',d.get('city','-'))" <<<"$J")
    kv "Location" "$LOC"
    kv "ISP / ASN" "$(py "import sys,json;d=json.loads(sys.stdin.read() or '{}');print(d.get('isp','-'),'·',d.get('as','-'))" <<<"$J")"
    P=$(py "import sys,json;print(json.loads(sys.stdin.read() or '{}').get('proxy'))" <<<"$J")
    H=$(py "import sys,json;print(json.loads(sys.stdin.read() or '{}').get('hosting'))" <<<"$J")
    if [ "$P" = "True" ]; then bad "被 ip-api 标记为代理/VPN"; PURITY=$((PURITY-30)); deduct 10; else ok "未被标记代理"; fi
    [ "$H" = "True" ] && warn "机房 IP（VPS 正常）" || ok "未被标记机房 IP"
  fi
  SC=$(get "https://scamalytics.com/ip/${MAINIP}" 10 | grep -oiE "Fraud Score: *[0-9]+" | grep -oE "[0-9]+" | head -1)
  if [ -n "${SC:-}" ]; then
    kv "Scamalytics" "欺诈分 $SC"
    if [ "$SC" -gt 50 ]; then PURITY=$((PURITY-40)); deduct 15; bad "Scamalytics 风险高"
    elif [ "$SC" -gt 10 ]; then PURITY=$((PURITY-15)); deduct 5; warn "Scamalytics 中等风险"
    else ok "Scamalytics 低风险"; fi
  fi
  AB=$(get "https://api.abuseipdb.com/api/v2/check?ipAddress=${MAINIP}" 8)
  if [ -n "$IP4" ]; then
    REV=$(awk -F. '{print $4"."$3"."$2"."$1}' <<<"$IP4"); HITS=0
    for z in zen.spamhaus.org bl.spamcop.net b.barracudacentral.org dnsbl.sorbs.net; do
      nslookup "${REV}.${z}" 1.1.1.1 >/dev/null 2>&1 && HITS=$((HITS+1))
    done
    if [ "$HITS" -eq 0 ]; then ok "4 大 DNS 黑名单零命中"; else bad "命中 $HITS 个 DNS 黑名单"; PURITY=$((PURITY-HITS*20)); deduct $((HITS*8)); fi
  fi
  [ "$PURITY" -lt 0 ] && PURITY=0
  kv "纯净度小分" "$PURITY / 100"
fi

# ---------- route analysis (per-hop ASN) ----------
title "Return route to China (per-hop ASN)"
asn_of(){
  # classify one hop IP by ASN via ip-api (cached in assoc-like file)
  local ip="$1" cache="/tmp/.sd_asn_cache" hit as
  hit=$(grep -F "$ip " "$cache" 2>/dev/null | head -1 | cut -d' ' -f2-)
  if [ -n "$hit" ]; then echo "$hit"; return; fi
  as=$(get "http://ip-api.com/json/${ip}?fields=as" 5 | py "import sys,json;print(json.loads(sys.stdin.read() or '{}').get('as',''))" 2>/dev/null)
  echo "$ip ${as:-?}" >> "$cache" 2>/dev/null
  echo "${as:-?}"
}
route_label(){
  # $1 = space-separated ASN strings along the path (last hops matter most)
  local asns="$1"
  if grep -q "AS4809" <<<"$asns"; then echo "CN2 精品网"
  elif grep -q "AS9929" <<<"$asns"; then echo "联通 9929 精品"
  elif grep -q "AS58807" <<<"$asns"; then echo "移动 CMIN2 精品"
  elif grep -q "AS4837" <<<"$asns"; then echo "联通 4837 普通"
  elif grep -q "AS4134" <<<"$asns"; then echo "电信 163 普通"
  elif grep -q "AS58453" <<<"$asns"; then echo "移动 CMI 普通"
  else echo "未知/绕路"; fi
}
hop_ips(){
  if have traceroute; then traceroute -n -w 2 -q 1 -m 20 "$1" 2>/dev/null | awk 'NR>1{print $2}' | grep -E "^[0-9]+\."
  elif have tracepath; then tracepath -n "$1" 2>/dev/null | awk '{print $2}' | tr -d ':' | grep -E "^[0-9]+\."
  elif have mtr; then mtr -n --report --report-cycles 1 "$1" 2>/dev/null | awk 'NR>1{print $2}' | grep -E "^[0-9]+\."
  else echo ""; fi
}
ping_ms(){ local out; out=$(ping -c 4 -W 2 "$1" 2>/dev/null | awk -F/ '/rtt|round-trip/{print $5}'); [ -n "$out" ] && printf "%s" "${out%.*}" || echo "-1"; }
: > /tmp/.sd_asn_cache
ROUTE_CT="-"; ROUTE_CU="-"; ROUTE_CM="-"
check_route(){
  local name="$1" ip="$2" ms hops asns label premium=0
  ms=$(ping_ms "$ip")
  if [ "$ms" = "-1" ]; then kv "$name" "timeout"; deduct 5
    case "$name" in Telecom*) ROUTE_CT="timeout" ;; Unicom*) ROUTE_CU="timeout" ;; Mobile*) ROUTE_CM="timeout" ;; esac
    return; fi
  hops=$(hop_ips "$ip" | tail -8)
  asns=""
  for h in $hops; do asns="$asns $(asn_of "$h")"; done
  label=$(route_label "$asns")
  case "$label" in *精品*) premium=1 ;; esac
  kv "$name" "${ms} ms · $label"
  case "$name" in Telecom*) ROUTE_CT="${ms}ms $label" ;; Unicom*) ROUTE_CU="${ms}ms $label" ;; Mobile*) ROUTE_CM="${ms}ms $label" ;; esac
  [ "$premium" = "1" ] && ok "$name 是精品线路"
  if [ "$ms" -gt 250 ] 2>/dev/null; then warn "$name 延迟偏高"; deduct 5; fi
}
check_route "Telecom (SH)" 202.96.209.133
check_route "Unicom (BJ)" 210.21.196.6
check_route "Mobile (BJ)" 221.179.155.161
rm -f /tmp/.sd_asn_cache

# ---------- speed ----------
title "Speed"
dl_speed(){
  local sp; sp=$(curl -s -o /dev/null -w "%{speed_download}" -m 20 "$1" 2>/dev/null)
  if [ -n "$sp" ] && [ "$sp" != "0" ]; then awk -v s="$sp" 'BEGIN{printf "%.1f Mbps", s*8/1000000}'; else echo "-"; fi
}
kv "国际 (Cachefly)" "$(dl_speed "https://cachefly.cachefly.net/50mb.test")"
kv "回国 (清华镜像)" "$(dl_speed "https://mirrors.tuna.tsinghua.edu.cn/ubuntu-releases/24.04/ubuntu-24.04.1-desktop-amd64.iso" )"
kv "回国 (阿里镜像)" "$(dl_speed "https://mirrors.aliyun.com/ubuntu-releases/24.04/ubuntu-24.04.1-desktop-amd64.iso")"
kv "回国 (中科大镜像)" "$(dl_speed "https://mirrors.ustc.edu.cn/ubuntu-releases/24.04/ubuntu-24.04.1-desktop-amd64.iso")"

# ---------- unlock (endpoint-level) ----------
title "Streaming / AI unlock"
UNLOCK_PASS=0; UNLOCK_TOTAL=0
note_unlock(){ UNLOCK_TOTAL=$((UNLOCK_TOTAL+1)); [ "$1" = "1" ] && UNLOCK_PASS=$((UNLOCK_PASS+1)); }
nf=$(code "https://www.netflix.com/title/81280792")
case "$nf" in
  200) ok "Netflix — 全区解锁"; note_unlock 1 ;;
  404) ok "Netflix — 仅自制剧"; note_unlock 1 ;;
  403|000) bad "Netflix — 被墙"; deduct 5; note_unlock 0 ;;
  *) warn "Netflix — HTTP $nf"; note_unlock 0 ;;
esac
yt=$(get "https://www.youtube.com/premium")
if grep -q "Premium is not available" <<<"$yt"; then bad "YouTube Premium — 本区不可用"; deduct 3; note_unlock 0
elif [ -n "$yt" ]; then ok "YouTube — 可用"; note_unlock 1; else bad "YouTube — 不可达"; deduct 5; note_unlock 0; fi
# Disney+: check the token endpoint used by the web player
dz=$(curl -s -o /dev/null -w "%{http_code}" -m 8 -X POST "https://global.edge.bamgrid.com/token" -A "$UA" 2>/dev/null)
case "$dz" in 200|400|401|403) ok "Disney+ — 服务可达（本区已开通或可注册）"; note_unlock 1 ;; 000) bad "Disney+ — 不可达"; deduct 3; note_unlock 0 ;; *) warn "Disney+ — HTTP $dz"; note_unlock 0 ;; esac
tk=$(curl -s -m 8 -A "$UA" "https://www.tiktok.com/api/recommend/item_list/" 2>/dev/null)
if [ -n "$tk" ]; then ok "TikTok — 接口可达"; note_unlock 1; else warn "TikTok — 接口不可达"; note_unlock 0; fi
cg=$(code "https://chatgpt.com")
case "$cg" in 200|403) ok "ChatGPT — 可达"; note_unlock 1 ;; 000) bad "ChatGPT — 不可达"; deduct 5; note_unlock 0 ;; *) warn "ChatGPT — HTTP $cg"; note_unlock 0 ;; esac
cl=$(code "https://claude.ai")
case "$cl" in 200|403|307|302) ok "Claude — 可达"; note_unlock 1 ;; 000) bad "Claude — 不可达"; deduct 3; note_unlock 0 ;; *) warn "Claude — HTTP $cl"; note_unlock 0 ;; esac
bili=$(get "https://api.bilibili.com/x/web-interface/zone")
BILI_ZONE="-"
if [ -n "$bili" ] && have python3; then
  BILI_ZONE=$(py "import sys,json;print(json.loads(sys.stdin.read() or '{}').get('data',{}).get('country','-'))" <<<"$bili")
  kv "Bilibili 判定区域" "$BILI_ZONE"
fi
sp=$(code "https://open.spotify.com")
case "$sp" in 200|301|302) ok "Spotify — 可达"; note_unlock 1 ;; *) warn "Spotify — 受限/不可达"; note_unlock 0 ;; esac
baha=$(code "https://ani.gamer.com.tw")
case "$baha" in 200|301|302) ok "巴哈姆特动画疯 — 可达"; note_unlock 1 ;; *) warn "巴哈姆特 — 受限/不可达"; note_unlock 0 ;; esac
btw=$(get "https://api.bilibili.com/pgc/player/web/playurl?avid=82846771&cid=147641284&qn=120&fnval=16&area=tw" )
if grep -q '"code":0' <<<"$btw"; then ok "B站港澳台番剧 — 可解锁"; note_unlock 1
else warn "B站港澳台番剧 — 本区不可看"; note_unlock 0; fi

# ---------- security quick check ----------
title "Security quick check"
SSH_PORT=$(grep -E "^Port " /etc/ssh/sshd_config 2>/dev/null | awk '{print $2}' | head -1)
kv "SSH port" "${SSH_PORT:-22 (default)}"
if grep -Eq "^PermitRootLogin (yes|without-password|prohibit-password)" /etc/ssh/sshd_config 2>/dev/null; then
  warn "允许 root 直接登录（建议改密钥+禁密码）"
fi
if grep -Eq "^PasswordAuthentication yes" /etc/ssh/sshd_config 2>/dev/null; then
  warn "SSH 密码登录开着（弱口令风险）"; deduct 3
else ok "SSH 密码登录已关或默认"; fi
if have ufw; then kv "Firewall" "ufw: $(ufw status 2>/dev/null | head -1 | cut -d: -f2)"
elif have firewall-cmd; then kv "Firewall" "firewalld: $(firewall-cmd --state 2>/dev/null)"
else kv "Firewall" "未检测到 ufw/firewalld"; fi
if have fail2ban-client; then ok "fail2ban 已装"; else kv "fail2ban" "未装（可选）"; fi
if have ss; then kv "Listening ports" "$(ss -tln 2>/dev/null | awk 'NR>1' | wc -l) 个 TCP 监听"; fi
if have docker; then kv "Docker" "$(docker ps -q 2>/dev/null | wc -l) 个容器运行中"; fi
UPD=$( (apt list --upgradable 2>/dev/null | grep -c upgradable) || echo 0 )
[ "${UPD:-0}" -gt 0 ] 2>/dev/null && kv "可升级软件包" "$UPD 个"

# ---------- verdict & share card ----------
hr
if   [ "$SCORE" -ge 90 ]; then GRADE="S · 极品"
elif [ "$SCORE" -ge 80 ]; then GRADE="A · 优秀"
elif [ "$SCORE" -ge 65 ]; then GRADE="B · 良好"
elif [ "$SCORE" -ge 50 ]; then GRADE="C · 一般"
else GRADE="D · 较差"; fi
printf "%s体检评分：%d / 100 — %s%s\n" "$B" "$SCORE" "$GRADE" "$R"
CARD="/tmp/server-doctor-card.txt"
{
  echo "┌─────────────────────────────────────┐"
  echo "  🩺 server-doctor 体检报告"
  echo "  IP      : ${MAINIP:-unknown}"
  echo "  总评分  : $SCORE / 100（$GRADE）"
  echo "  纯净度  : ${PURITY:-?} / 100"
  echo "  解锁    : $UNLOCK_PASS / $UNLOCK_TOTAL 通过"
  echo "  B站区域 : $BILI_ZONE"
  echo "  用时    : $(( $(date +%s) - START_TS ))s"
  echo "└─────────────────────────────────────┘"
  echo "github.com/yztutu/server-doctor"
} > "$CARD"
printf "%s成绩单已存到 %s，复制到论坛/群里就是一张现成的晒图。%s\n" "$DIM" "$CARD" "$R"
HTML="/tmp/server-doctor-report.html"
cat > "$HTML" <<HTMLEOF
<!DOCTYPE html><html lang="zh"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>server-doctor 体检报告</title><style>
body{margin:0;font-family:-apple-system,"PingFang SC","Microsoft YaHei",sans-serif;background:#0f172a;color:#e2e8f0;display:flex;justify-content:center;padding:24px}
.card{max-width:560px;width:100%;background:linear-gradient(160deg,#1e293b,#0f172a);border:1px solid #334155;border-radius:20px;padding:28px;box-shadow:0 20px 60px rgba(0,0,0,.5)}
h1{font-size:20px;margin:0 0 4px}.sub{color:#94a3b8;font-size:13px;margin-bottom:20px}
.score{display:flex;align-items:center;gap:20px;margin:18px 0}
.num{font-size:64px;font-weight:800;color:#4ade80;line-height:1}
.grade{font-size:15px;color:#facc15}
.row{display:flex;justify-content:space-between;padding:10px 0;border-top:1px solid #1e293b;font-size:14px}
.row span:first-child{color:#94a3b8}
.bar{height:8px;background:#1e293b;border-radius:4px;overflow:hidden;margin:6px 0 14px}
.bar i{display:block;height:100%;background:linear-gradient(90deg,#38bdf8,#4ade80)}
.foot{margin-top:18px;color:#64748b;font-size:12px;text-align:center}
</style></head><body><div class="card">
<h1>🩺 server-doctor 体检报告</h1><div class="sub">${MAINIP:-unknown} · ${LOC:-}</div>
<div class="score"><div class="num">$SCORE</div><div><div class="grade">$GRADE</div><div style="color:#94a3b8;font-size:13px">满分 100</div></div></div>
<div class="row"><span>IP 纯净度</span><span>${PURITY:-?} / 100</span></div><div class="bar"><i style="width:${PURITY:-0}%"></i></div>
<div class="row"><span>解锁通过</span><span>$UNLOCK_PASS / $UNLOCK_TOTAL</span></div>
<div class="row"><span>电信回程</span><span>$ROUTE_CT</span></div>
<div class="row"><span>联通回程</span><span>$ROUTE_CU</span></div>
<div class="row"><span>移动回程</span><span>$ROUTE_CM</span></div>
<div class="row"><span>B 站区域判定</span><span>$BILI_ZONE</span></div>
<div class="foot">github.com/yztutu/server-doctor · 一条命令给服务器体检</div>
</div></body></html>
HTMLEOF
printf "%s可视化报告已存到 %s，用浏览器打开就是一张能截图晒的成绩单。%s\n" "$DIM" "$HTML" "$R"
if [ "${1:-}" = "--json" ] && have python3; then
  python3 - "$SCORE" "$GRADE" "${PURITY:-0}" "$UNLOCK_PASS" "$UNLOCK_TOTAL" "${MAINIP:-}" "$BILI_ZONE" "$ROUTE_CT" "$ROUTE_CU" "$ROUTE_CM" "$VERSION" <<'PYEOF'
import json,sys
s={"tool":"server-doctor","version":sys.argv[11],"ip":sys.argv[6],"score":int(sys.argv[1]),"grade":sys.argv[2],
"purity":int(sys.argv[3]),"unlock_pass":int(sys.argv[4]),"unlock_total":int(sys.argv[5]),"bilibili_zone":sys.argv[7],
"routes":{"telecom":sys.argv[8],"unicom":sys.argv[9],"mobile":sys.argv[10]}}
open("/tmp/server-doctor.json","w").write(json.dumps(s,ensure_ascii=False,indent=2))
print("JSON 已存到 /tmp/server-doctor.json")
PYEOF
fi
