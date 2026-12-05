#!/bin/zsh
# clean-mac-cache — pick caches to clear with a small terminal UI.
#   clean-mac-cache            interactive: ↑/↓ move, space toggle, a all, enter clean, q quit
#   clean-mac-cache --dry-run  only show sizes
#   clean-mac-cache -y         clear everything without asking

# "label|paths|process|app name" — paths are relative to $HOME, globs allowed anywhere,
# several joined with ";". The optional process/app name marks caches an app uses while
# it runs: when that process is open the item starts unticked.
# Special paths: @docker (unused images + build cache), @sims (unavailable simulators).
CHROME="Library/Application Support/Google/Chrome"
TARGETS=(
  "Gradle build cache|.gradle/caches"
  "Android build cache|.android/cache;Library/Caches/Google/AndroidStudio*"
  "pip cache|Library/Caches/pip"
  "npm cache|.npm/_cacache"
  "Yarn & pnpm cache|Library/Caches/Yarn;Library/pnpm/store"
  "Bun cache|.bun/install/cache"
  "uv cache|.cache/uv"
  "Go build cache|Library/Caches/go-build"
  "CocoaPods cache|Library/Caches/CocoaPods"
  "Homebrew downloads|Library/Caches/Homebrew"
  "Xcode DerivedData|Library/Developer/Xcode/DerivedData/*"
  "Xcode caches|Library/Caches/com.apple.dt.Xcode"
  "Simulator caches|Library/Developer/CoreSimulator/Caches/*"
  "Old iOS device symbols|Library/Developer/Xcode/iOS DeviceSupport/*"
  "Unavailable simulators|@sims"
  "Chrome cache|Library/Caches/Google/Chrome/*;$CHROME/*/Code Cache;$CHROME/*/GPUCache;$CHROME/*/Service Worker/CacheStorage;$CHROME/*/DawnGraphiteCache;$CHROME/*/DawnWebGPUCache;$CHROME/GrShaderCache;$CHROME/ShaderCache;$CHROME/GraphiteDawnCache;$CHROME/component_crx_cache;$CHROME/extensions_crx_cache|Google Chrome|Chrome"
  "Safari cache|Library/Caches/com.apple.Safari;Library/Containers/com.apple.Safari/Data/Library/Caches/*|Safari|Safari"
  "Firefox cache|Library/Caches/Firefox/Profiles/*|firefox|Firefox"
  "VS Code caches|Library/Application Support/Code/Cache;Library/Application Support/Code/CachedData;Library/Application Support/Code/CachedExtensionVSIXs|Code|VS Code"
  "Slack cache|Library/Application Support/Slack/Cache;Library/Application Support/Slack/Code Cache;Library/Application Support/Slack/GPUCache;Library/Application Support/Slack/Service Worker/CacheStorage|Slack|Slack"
  "Spotify cache|Library/Caches/com.spotify.client|Spotify|Spotify"
  "Discord cache|Library/Application Support/discord/Cache;Library/Application Support/discord/Code Cache;Library/Application Support/discord/GPUCache|Discord|Discord"
  "Zoom cache|Library/Caches/us.zoom.xos|zoom.us|Zoom"
  "WhatsApp cache|Library/Containers/net.whatsapp.WhatsApp/Data/Library/Caches/*|WhatsApp|WhatsApp"
  "Telegram cache|Library/Containers/ru.keepcoder.Telegram/Data/Library/Caches/*|Telegram|Telegram"
  "Docker unused images|@docker"
)

setopt null_glob
cd "$HOME" || exit 1

B=$'\e[1m' D=$'\e[2m' R=$'\e[0m' G=$'\e[32m' C=$'\e[36m' Y=$'\e[33m' M=$'\e[35m'

mode=ask
[[ "$1" == "--dry-run" ]] && mode=dry
[[ "$1" == "-y" ]] && mode=yes
[[ $mode == ask && ! -t 0 ]] && mode=dry

rep() { local s=""; repeat $2 s+="$1"; print -rn -- "$s"; }
human() {
  if (( $1 >= 1048576 )); then printf "%.1f GB" $(( $1 / 1048576.0 ))
  else printf "%d MB" $(( $1 / 1024 )); fi
}
free_kb() { df -k /System/Volumes/Data | awk 'NR==2{print $4}'; }

# Expand a ";"-separated list of globs into $reply.
resolve() {
  reply=()
  local p
  for p in "${(@s:;:)1}"; do reply+=( ${~p} ); done
}
size_kb() {
  (( $# )) || { print 0; return; }
  du -sk "$@" 2>/dev/null | awk '{s+=$1} END{print s+0}'
}

# Docker (Docker Desktop, OrbStack, Colima). Prints 0 if Docker isn't running.
DOCKER=${commands[docker]:-/Applications/OrbStack.app/Contents/MacOS/xbin/docker}
docker_kb() {
  [[ -x $DOCKER ]] || { print 0; return; }
  $DOCKER system df --format '{{.Type}}\t{{.Reclaimable}}' 2>/dev/null | awk -F'\t' '
    $1 == "Images" || $1 == "Build Cache" {
      split($2, a, " "); v = a[1]; n = v + 0; u = v; sub(/^[0-9.]+/, "", u)
      m = (u == "TB") ? 1e12 : (u == "GB") ? 1e9 : (u == "MB") ? 1e6 : (u == "kB" || u == "KB") ? 1e3 : 1
      s += n * m
    }
    END { printf "%d\n", s / 1024 }'
}
docker_clean() {
  [[ -x $DOCKER ]] || return
  $DOCKER image prune -a -f >/dev/null 2>&1     # images no container uses
  $DOCKER builder prune -a -f >/dev/null 2>&1   # build cache
}

# Simulators whose iOS version is no longer installed -> $reply (their folders).
sim_dirs() {
  reply=()
  local u
  for u in $(xcrun simctl list devices unavailable 2>/dev/null |
             grep -oE '[0-9A-F]{8}-([0-9A-F]{4}-){3}[0-9A-F]{12}'); do
    reply+=("$HOME/Library/Developer/CoreSimulator/Devices/$u")
  done
}

# ---- scan ----
labels=() patterns=() sizes=() sel=() opens=()
spin=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
i=0
for t in "${TARGETS[@]}"; do
  parts=( "${(@s:|:)t}" ); label=$parts[1]; pattern=$parts[2]
  printf "\r  ${C}%s${R} Scanning ${D}%-24s${R}" "${spin[i % 10 + 1]}" "$label"
  (( i++ ))
  case $pattern in
    @docker) kb=$(docker_kb) ;;
    @sims)   sim_dirs; kb=$(size_kb "${reply[@]}") ;;
    *)       resolve "$pattern"; kb=$(size_kb "${reply[@]}") ;;
  esac
  (( kb > 1024 )) || continue
  open=""; [[ -n $parts[3] ]] && pgrep -xq "$parts[3]" && open=$parts[4]
  labels+=("$label"); patterns+=("$pattern"); sizes+=($kb); opens+=("$open")
  [[ -n $open ]] && sel+=(0) || sel+=(1)
done
printf "\r\e[2K"

if (( ${#labels} == 0 )); then
  print "  ${G}✓${R} Nothing to clean — your caches are already tiny."
  exit 0
fi

max=1
for s in $sizes; do (( s > max )) && max=$s; done

# ---- draw ----
draw() {  # $1 = 1 for interactive (cursor + checkboxes)
  local interactive=$1 i n mark ptr name total=0
  print ""
  print "  ${B}${M}◆ Mac Cache Cleaner${R}   ${D}free space: $(human $(free_kb))${R}"
  print "  ${D}──────────────────────────────────────────────────────────${R}"
  for i in {1..${#labels}}; do
    n=$(( sizes[i] * 22 / max )); (( n < 1 )) && n=1
    if (( interactive )); then
      (( sel[i] )) && mark="${G}◉${R}" || mark="${D}○${R}"
      (( i == cur )) && ptr="${C}❯${R}" || ptr=" "
    else
      mark="${G}•${R}"; ptr=" "
    fi
    (( i == cur && interactive )) && name="${B}" || name=""
    printf "  %s %s  %s%-22s${R} %8s  ${C}%s${R}${D}%s${R}\n" \
      "$ptr" "$mark" "$name" "${labels[i]}" "$(human ${sizes[i]})" \
      "$(rep █ $n)" "$(rep ░ $((22 - n)))"
    [[ -n $opens[i] ]] && print "         ${Y}⚠ $opens[i] is open — quit it first${R}"
    (( !interactive || sel[i] )) && (( total += sizes[i] ))
  done
  print "  ${D}──────────────────────────────────────────────────────────${R}"
  if (( interactive )); then
    print "  Selected: ${B}${Y}$(human $total)${R}"
    print ""
    print "  ${D}↑/↓ move · space select · a all · ${R}${B}enter${R}${D} clean · q quit${R}"
  else
    print "  Total: ${B}${Y}$(human $total)${R}"
  fi
}

# ---- clean ----
clean() {
  local before=$(free_kb) i
  print ""
  pkill -f GradleDaemon 2>/dev/null
  for i in {1..${#labels}}; do
    (( sel[i] )) || continue
    printf "  ${Y}⟳${R} Clearing %s…" "${labels[i]}"
    case $patterns[i] in
      @docker) docker_clean ;;
      @sims)   xcrun simctl delete unavailable 2>/dev/null ;;
      *)       resolve "$patterns[i]"; (( ${#reply} )) && rm -rf "${reply[@]}" 2>/dev/null ;;
    esac
    printf "\r\e[2K  ${G}✓${R} %-22s ${D}%s cleared${R}\n" "${labels[i]}" "$(human ${sizes[i]})"
  done
  local after=$(free_kb)
  print ""
  print "  ${B}${G}Done!${R} Freed ${B}$(human $(( after > before ? after - before : 0 )))${R}" \
        " ${D}·${R}  free space ${D}$(human $before) →${R} ${B}$(human $after)${R}"
  print ""
}

cur=0
if [[ $mode != ask ]]; then
  draw 0
  [[ $mode == yes ]] && clean
  exit 0
fi

# ---- interactive loop ----
cur=1
printf '\e[?1049h\e[?25l'                      # alt screen, hide cursor
trap 'printf "\e[?25h\e[?1049l"' EXIT
trap 'exit 130' INT
while true; do
  printf '\e[H\e[2J'
  draw 1
  read -sk1 key
  case "$key" in
    $'\e')
      read -sk2 -t 0.05 rest
      [[ "$rest" == "[A" ]] && (( cur > 1 )) && (( cur-- ))
      [[ "$rest" == "[B" ]] && (( cur < ${#labels} )) && (( cur++ ))
      [[ -z "$rest" ]] && exit 0 ;;
    k) (( cur > 1 )) && (( cur-- )) ;;
    j) (( cur < ${#labels} )) && (( cur++ )) ;;
    ' ') sel[cur]=$(( 1 - sel[cur] )) ;;
    a)
      if (( ${sel[(I)0]} )); then sel=(${sel//0/1}); else sel=(${sel//1/0}); fi ;;
    $'\n'|$'\r')
      (( ${sel[(I)1]} )) && break ;;
    q|Q) exit 0 ;;
  esac
done
printf '\e[?25h\e[?1049l'
trap - EXIT
clean
