#!/bin/bash
#
# WhiskyFix — online installer for the UE5 H.264/NV12 video fix on macOS
#
# Installs:
#   1. Rosetta 2 (if missing)
#   2. Whisky 3.10.6 (official community-fork DMG, SHA-256 verified)
#   3. Wine Libraries v4.9.0-beta.1 (Wine 11.23, SHA-256 verified)
#   4. A Whisky bottle configured for DXVK (default name: WhiskyFix)
#   5. Windows Steam in that bottle (silent install; optional with --skip-steam)
#
# It does NOT install games, Steam credentials, the Apple GPTK, or any game
# binaries. After this script, open Whisky, launch Steam in the new bottle,
# sign in, install your game, and launch it.
#
# The actual video fix is upstream in Whisky's Wine Libraries v4.9.0-beta.1.
# This installer only automates and verifies the setup.
#
# Tested building blocks: Apple M5 Pro / macOS 27.2.1 / Whisky 3.10.6.
# Requires: Apple Silicon Mac, macOS 15 or later, internet on first run.
#
set -Eeuo pipefail

SCRIPT_VERSION="0.1.0"
MIN_MACOS_MAJOR=15

WHISKY_VERSION="3.10.6"
WHISKY_TAG="app-v3.10.6"
WHISKY_DMG_URL="https://github.com/frankea/Whisky/releases/download/${WHISKY_TAG}/Whisky-${WHISKY_VERSION}.dmg"
WHISKY_DMG_SHA256="0151aecb9e6d95b3b64009c6ae5276894a474847c869c70e4e4d8fd26540f5a7"

ENGINE_TAG="v4.9.0-beta.1"
ENGINE_VERSION="4.9.0"
ENGINE_WINE_VERSION="wine-11.23"
ENGINE_URL="https://github.com/frankea/Whisky/releases/download/${ENGINE_TAG}/Libraries.tar.gz"
ENGINE_SHA256="bf9808ec714ee516a0265dd5cf9f82a39291ca246b331e5ad39022e20c97e4ec"

# Steam's official Windows installer. Valve updates this URL; it is not
# checksum-pinned because the current installer is what Steam itself serves.
STEAM_SETUP_URLS=(
  "https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe"
  "https://cdn.cloudflare.steamstatic.com/client/installer/SteamSetup.exe"
  "https://media.steampowered.com/client/installer/SteamSetup.exe"
)

GAME_APPID="4150720"

DEFAULT_BOTTLE="WhiskyFix"
BOTTLE="$DEFAULT_BOTTLE"
SKIP_STEAM=0
NO_OPEN=0
ENGINE_LOCAL=""
WHISKY_DMG_LOCAL=""

usage() {
  cat <<EOF
WhiskyFix installer v${SCRIPT_VERSION}

Usage: ./install.command [options]

Options:
  --bottle NAME        Bottle to create/use (default: ${DEFAULT_BOTTLE})
  --skip-steam         Do not download/install Windows Steam
  --no-open            Do not open Whisky at the end
  --engine-tarball P   Use a local Libraries.tar.gz instead of downloading
  --whisky-dmg P       Use a local Whisky-${WHISKY_VERSION}.dmg instead of downloading
  -h, --help           Show this help

Environment:
  WHISKY_FIX_NO_PAUSE=1   Do not wait for Return at the end (scripted use)

The stable 4.8.11 engine does not contain the NV12/H.264 fix. This installer
pins the beta engine ${ENGINE_TAG} (${ENGINE_WINE_VERSION}) and verifies its
SHA-256. It does not include Steam credentials or game files.
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --bottle)
      [ "$#" -ge 2 ] || { usage; exit 64; }
      BOTTLE="$2"
      shift 2
      ;;
    --skip-steam)
      SKIP_STEAM=1
      shift
      ;;
    --no-open)
      NO_OPEN=1
      shift
      ;;
    --engine-tarball)
      [ "$#" -ge 2 ] || { usage; exit 64; }
      ENGINE_LOCAL="$2"
      shift 2
      ;;
    --whisky-dmg)
      [ "$#" -ge 2 ] || { usage; exit 64; }
      WHISKY_DMG_LOCAL="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 64
      ;;
  esac
done

# ---------------------------------------------------------------------------
# Output, logging, error handling
# ---------------------------------------------------------------------------

LOG_DIR="$HOME/Library/Logs/WhiskyFix"
LOG_FILE="$LOG_DIR/install-$(date +%Y%m%d-%H%M%S).log"
mkdir -p "$LOG_DIR"
exec > >(tee -a "$LOG_FILE") 2>&1

log()  { printf '\n\033[1;36m==>\033[0m %s\n' "$*"; }
info() { printf '    %s\n' "$*"; }
warn() { printf '\033[1;33mWARN:\033[0m %s\n' "$*" >&2; }
fail() {
  printf '\n\033[1;31mERROR:\033[0m %s\n' "$*" >&2
  printf '日志：%s\n' "$LOG_FILE" >&2
  pause_before_exit
  exit 1
}
pause_before_exit() {
  if [ -t 0 ] && [ -t 1 ] && [ "${WHISKY_FIX_NO_PAUSE:-0}" != "1" ] && [ -r /dev/tty ]; then
    printf '\n按回车键关闭窗口...'
    read -r _ </dev/tty || true
  fi
}
on_error() {
  local rc=$?
  printf '\n\033[1;31m安装中断\033[0m（第 %s 行，退出码 %s）\n' "${1:-?}" "$rc" >&2
  printf '日志：%s\n' "$LOG_FILE" >&2
  pause_before_exit
  exit "$rc"
}
trap 'on_error "$LINENO"' ERR

if [ "$(id -u)" -eq 0 ]; then
  echo "请用普通用户身份运行本脚本；脚本在需要时会单独请求管理员密码。"
  exit 1
fi

trap 'printf "\n已取消。\n"; exit 130' INT TERM

# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

sha256_of() {
  /usr/bin/shasum -a 256 "$1" | awk '{print $1}' | tr '[:upper:]' '[:lower:]'
}

version_ge() {
  # Returns true when $1 >= $2, comparing up to three numeric components.
  local a="$1" b="$2" i x y
  local -a av bv
  IFS=. read -r -a av <<< "$a"
  IFS=. read -r -a bv <<< "$b"
  for i in 0 1 2; do
    x="${av[$i]:-0}"; y="${bv[$i]:-0}"
    x=$(printf '%s' "$x" | tr -cd '0-9'); y=$(printf '%s' "$y" | tr -cd '0-9')
    x="${x:-0}"; y="${y:-0}"
    if [ "$x" -gt "$y" ]; then return 0; fi
    if [ "$x" -lt "$y" ]; then return 1; fi
  done
  return 0
}

progress() {
  printf '\n\033[1;36m==>\033[0m %s\n' "$*"
}

# GitHub Releases and the Whisky project's documented GitHub mirrors.
# The version feed (frankea.github.io/Whisky/WhiskyWineVersion-v4.plist)
# lists these mirrors for users in mainland China.
download_sources() {
  local url="$1"
  if [ "${PREFER_MIRRORS:-0}" -eq 1 ]; then
    printf '%s\n' "https://gh-proxy.com/${url}" "https://ghfast.top/${url}" "$url"
  else
    printf '%s\n' "$url" "https://gh-proxy.com/${url}" "https://ghfast.top/${url}"
  fi
}

download_verified() {
  # download_verified URL DEST SHA256 LABEL
  local url="$1" dest="$2" expected="$3" label="$4"
  local src part="$dest.part" digest
  mkdir -p "$(dirname "$dest")"

  if [ -f "$dest" ]; then
    digest=$(sha256_of "$dest")
    if [ "$digest" = "$expected" ]; then
      log "$label 已下载，SHA-256 校验通过"
      return 0
    fi
    warn "缓存文件校验失败，重新下载：$dest"
    rm -f "$dest"
  fi

  while IFS= read -r src; do
    log "下载 $label"
    info "$src"
    rm -f "$part"
    if /usr/bin/curl -fL --retry 3 --retry-delay 2 --connect-timeout 20 \
        --progress-bar -o "$part" "$src"; then
      digest=$(sha256_of "$part")
      if [ "$digest" = "$expected" ]; then
        mv "$part" "$dest"
        log "$label SHA-256 校验通过"
        return 0
      fi
      warn "SHA-256 不匹配（$digest），丢弃本次下载"
      rm -f "$part"
    else
      warn "下载失败：$src"
      rm -f "$part"
    fi
  done < <(download_sources "$url")

  fail "无法下载或校验 $label。请检查网络，必要时使用本地文件选项。"
}

download_unverified() {
  # download_unverified URL DEST LABEL
  # Used only for Valve's dynamic Steam installer. Requires HTTPS.
  local url="$1" dest="$2" label="$3" part="$2.part"
  mkdir -p "$(dirname "$dest")"
  if [ -s "$dest" ]; then
    log "$label 已下载"
    return 0
  fi
  log "下载 $label"
  info "$url"
  rm -f "$part"
  /usr/bin/curl -fL --retry 3 --retry-delay 2 --connect-timeout 20 \
    --proto '=https' --tlsv1.2 --progress-bar -o "$part" "$url" \
    || { rm -f "$part"; return 1; }
  if [ ! -s "$part" ]; then rm -f "$part"; return 1; fi
  mv "$part" "$dest"
}

# ---------------------------------------------------------------------------
# Preamble checks
# ---------------------------------------------------------------------------

log "WhiskyFix 安装器 v${SCRIPT_VERSION}"
info "日志：$LOG_FILE"

if [ "$(uname -s)" != "Darwin" ]; then
  fail "本安装器只支持 macOS。"
fi

if [ "$(uname -m)" != "arm64" ]; then
  fail "本安装器只支持 Apple Silicon（M 系列）Mac。Whisky 需要 arm64 + Rosetta 2。"
fi

MACOS_VERSION=$(/usr/bin/sw_vers -productVersion)
MACOS_MAJOR=${MACOS_VERSION%%.*}
if [ "$MACOS_MAJOR" -lt "$MIN_MACOS_MAJOR" ]; then
  fail "需要 macOS ${MIN_MACOS_MAJOR} 或更高版本；当前是 ${MACOS_VERSION}。"
fi
info "macOS ${MACOS_VERSION} / $(uname -m)"

if pgrep -x "Whisky" >/dev/null 2>&1; then
  fail "Whisky 正在运行。请先完全退出 Whisky，然后重新运行本安装器。"
fi

# Prefer the mirrors for users in mainland China; still verify every byte.
PREFER_MIRRORS=0
APPLE_LOCALE=$(defaults read -g AppleLocale 2>/dev/null || true)
case "$APPLE_LOCALE" in
  zh_CN*|zh-Hans_CN*) PREFER_MIRRORS=1 ;;
esac
TZ_TARGET=$(readlink /etc/localtime 2>/dev/null || true)
case "$TZ_TARGET" in
  *Asia/Shanghai*|*Asia/Chongqing*|*Asia/Harbin*|*Asia/Urumqi*) PREFER_MIRRORS=1 ;;
esac
info "下载源优先级：$([ "$PREFER_MIRRORS" -eq 1 ] && echo '镜像 → GitHub' || echo 'GitHub → 镜像')"

CACHE_DIR="${WHISKY_FIX_CACHE:-$HOME/Library/Caches/WhiskyFix}"
mkdir -p "$CACHE_DIR"
APP_SUPPORT="$HOME/Library/Application Support/com.franke.Whisky"
LIB_DIR="$APP_SUPPORT/Libraries"
BOTTLES_DIR="$HOME/Library/Containers/com.franke.Whisky/Bottles"

# ---------------------------------------------------------------------------
# 1. Rosetta 2
# ---------------------------------------------------------------------------

log "检查 Rosetta 2"
if /usr/bin/arch -x86_64 /usr/bin/true >/dev/null 2>&1; then
  info "Rosetta 2 已安装"
else
  info "Rosetta 2 未安装，正在安装（会请求管理员密码）..."
  /usr/bin/sudo /usr/sbin/softwareupdate --install-rosetta --agree-to-license
  if ! /usr/bin/arch -x86_64 /usr/bin/true >/dev/null 2>&1; then
    fail "Rosetta 2 安装失败。请手动执行：sudo softwareupdate --install-rosetta --agree-to-license"
  fi
  info "Rosetta 2 安装成功"
fi

# ---------------------------------------------------------------------------
# 2. Whisky app
# ---------------------------------------------------------------------------

find_whisky_app() {
  local app version
  for app in "/Applications/Whisky.app" "$HOME/Applications/Whisky.app"; do
    [ -x "$app/Contents/Resources/WhiskyCmd" ] || continue
    version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist" 2>/dev/null || echo 0)
    if version_ge "$version" "$WHISKY_VERSION"; then
      printf '%s\n' "$app"
      return 0
    fi
  done
  return 1
}

install_whisky_app() {
  local dmg mount target_root dest backup

  if WHISKY_APP=$(find_whisky_app); then
    log "使用已安装的 Whisky"
    info "$WHISKY_APP"
  else
    log "安装 Whisky ${WHISKY_VERSION}"
    if [ -n "$WHISKY_DMG_LOCAL" ]; then
      dmg="$WHISKY_DMG_LOCAL"
      [ -f "$dmg" ] || fail "找不到本地 Whisky DMG：$dmg"
      [ "$(sha256_of "$dmg")" = "$WHISKY_DMG_SHA256" ] || fail "本地 Whisky DMG 的 SHA-256 不匹配。"
    else
      dmg="$CACHE_DIR/Whisky-${WHISKY_VERSION}.dmg"
      download_verified "$WHISKY_DMG_URL" "$dmg" "$WHISKY_DMG_SHA256" "Whisky ${WHISKY_VERSION}"
    fi

    mount=$(mktemp -d "${TMPDIR:-/tmp}/whisky-fix-dmg.XXXXXX")
    if ! /usr/bin/hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$mount" "$dmg" >/dev/null; then
      /bin/rmdir "$mount" 2>/dev/null || true
      fail "无法挂载 Whisky DMG。"
    fi
    if [ ! -d "$mount/Whisky.app" ]; then
      /usr/bin/hdiutil detach "$mount" >/dev/null 2>&1 || true
      fail "Whisky DMG 中没有 Whisky.app。"
    fi

    target_root="/Applications"
    if [ ! -w "$target_root" ]; then
      target_root="$HOME/Applications"
      mkdir -p "$target_root"
    fi
    dest="$target_root/Whisky.app"
    if [ -e "$dest" ]; then
      backup="$dest.backup-$(date +%Y%m%d-%H%M%S)"
      info "备份旧 Whisky：$backup"
      if [ -w "$target_root" ]; then
        mv "$dest" "$backup"
      else
        /usr/bin/sudo mv "$dest" "$backup"
      fi
    fi
    if [ -w "$target_root" ]; then
      /usr/bin/ditto "$mount/Whisky.app" "$dest"
      /usr/bin/xattr -dr com.apple.quarantine "$dest" 2>/dev/null || true
    else
      /usr/bin/sudo /usr/bin/ditto "$mount/Whisky.app" "$dest"
      /usr/bin/sudo /usr/bin/xattr -dr com.apple.quarantine "$dest" 2>/dev/null || true
    fi
    /usr/bin/hdiutil detach "$mount" >/dev/null 2>&1 || true
    WHISKY_APP="$dest"
    log "Whisky 已安装"
    info "$WHISKY_APP"
  fi

  WHISKY_CMD="$WHISKY_APP/Contents/Resources/WhiskyCmd"
  [ -x "$WHISKY_CMD" ] || fail "找不到 WhiskyCmd：$WHISKY_CMD"
}

install_whisky_app

# ---------------------------------------------------------------------------
# 3. Beta engine
# ---------------------------------------------------------------------------

engine_version() {
  local plist="$LIB_DIR/WhiskyWineVersion.plist" major minor patch
  [ -f "$plist" ] || return 1
  major=$(/usr/libexec/PlistBuddy -c 'Print :version:major' "$plist" 2>/dev/null) || return 1
  minor=$(/usr/libexec/PlistBuddy -c 'Print :version:minor' "$plist" 2>/dev/null) || return 1
  patch=$(/usr/libexec/PlistBuddy -c 'Print :version:patch' "$plist" 2>/dev/null) || return 1
  printf '%s.%s.%s\n' "$major" "$minor" "$patch"
}

write_beta_record() {
  local record="$LIB_DIR/WhiskyWineBeta.plist"
  cat > "$record" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>tag</key>
	<string>${ENGINE_TAG}</string>
	<key>notesURL</key>
	<string>https://github.com/frankea/Whisky/releases/tag/${ENGINE_TAG}</string>
</dict>
</plist>
EOF
}

install_engine() {
  local current="" tar staging backup new_version winever available_kb needed_kb

  if [ -f "$LIB_DIR/WhiskyWineVersion.plist" ] && [ -e "$LIB_DIR/Wine/bin/wine64" ]; then
    current=$(engine_version 2>/dev/null || true)
  fi

  if [ -n "$current" ] && version_ge "$current" "$ENGINE_VERSION"; then
    log "已安装包含该修复的引擎版本：${current}"
    if [ "$current" = "$ENGINE_VERSION" ] && [ ! -f "$LIB_DIR/WhiskyWineBeta.plist" ]; then
      write_beta_record
      info "已补记 Beta 引擎标记（${ENGINE_TAG}）"
    fi
    return 0
  fi

  log "安装 Wine Libraries ${ENGINE_TAG}（Wine 11.23）"
  if [ -n "$current" ]; then
    info "当前引擎版本：${current}，将备份后替换"
  else
    info "当前没有可用引擎"
  fi

  if [ -n "$ENGINE_LOCAL" ]; then
    tar="$ENGINE_LOCAL"
    [ -f "$tar" ] || fail "找不到本地引擎压缩包：$tar"
    [ "$(sha256_of "$tar")" = "$ENGINE_SHA256" ] || fail "本地引擎压缩包的 SHA-256 不匹配。"
  else
    tar="$CACHE_DIR/Libraries-${ENGINE_TAG}.tar.gz"
    download_verified "$ENGINE_URL" "$tar" "$ENGINE_SHA256" "Wine Libraries ${ENGINE_TAG}"
  fi

  # Need room for the extracted engine plus (when replacing) the backup.
  available_kb=$(df -Pk "$HOME" | awk 'NR==2 {print $4}')
  needed_kb=4500000
  if [ "${available_kb:-0}" -lt "$needed_kb" ]; then
    fail "磁盘空间不足：需要约 4.5GB，当前可用约 $((available_kb / 1024))MB。"
  fi

  mkdir -p "$APP_SUPPORT"
  /bin/rm -rf "$APP_SUPPORT"/.runtime-staging-whiskyfix-* 2>/dev/null || true
  staging="$APP_SUPPORT/.runtime-staging-whiskyfix-$(date +%Y%m%d-%H%M%S)-$$"
  mkdir -p "$staging/extracted"
  info "解压引擎..."
  /usr/bin/tar -xzf "$tar" -C "$staging/extracted"
  if [ ! -f "$staging/extracted/Libraries/WhiskyWineVersion.plist" ] \
     || [ ! -x "$staging/extracted/Libraries/Wine/bin/wine64" ]; then
    fail "引擎压缩包内容不完整（缺少 Libraries/Wine/bin/wine64 或版本 plist）。"
  fi

  new_version=$(/usr/libexec/PlistBuddy -c 'Print :version:major' "$staging/extracted/Libraries/WhiskyWineVersion.plist" 2>/dev/null || echo 0).$(/usr/libexec/PlistBuddy -c 'Print :version:minor' "$staging/extracted/Libraries/WhiskyWineVersion.plist" 2>/dev/null || echo 0).$(/usr/libexec/PlistBuddy -c 'Print :version:patch' "$staging/extracted/Libraries/WhiskyWineVersion.plist" 2>/dev/null || echo 0)
  if ! version_ge "$new_version" "$ENGINE_VERSION"; then
    fail "压缩包里的引擎版本是 ${new_version}，不是预期的 ${ENGINE_VERSION}。"
  fi
  info "引擎版本：${new_version}"

  if [ -e "$LIB_DIR" ]; then
    backup="${LIB_DIR}.backup-$(date +%Y%m%d-%H%M%S)"
    info "备份旧引擎：$backup"
    mv "$LIB_DIR" "$backup"
  fi

  if ! mv "$staging/extracted/Libraries" "$LIB_DIR"; then
    fail "无法把新引擎移动到 $LIB_DIR。旧引擎若存在，已保留在同目录的 Libraries.backup-*。"
  fi
  rm -rf "$staging"

  write_beta_record
  winever="$("$LIB_DIR/Wine/bin/wine64" --version 2>/dev/null | head -1 || true)"
  if [ "$winever" != "$ENGINE_WINE_VERSION" ]; then
    warn "引擎的 wine64 --version 输出为 '${winever}'，预期 '${ENGINE_WINE_VERSION}'；SHA 校验已通过，继续。"
  else
    info "wine64 --version：${winever}"
  fi
  log "引擎安装完成"
}

install_engine

# ---------------------------------------------------------------------------
# 4. Bottle
# ---------------------------------------------------------------------------

find_bottle_meta() {
  local meta name
  for meta in "$BOTTLES_DIR"/*/Metadata.plist; do
    [ -e "$meta" ] || continue
    name=$(/usr/libexec/PlistBuddy -c 'Print :info:name' "$meta" 2>/dev/null) || continue
    if [ "$name" = "$BOTTLE" ]; then
      printf '%s\n' "$meta"
      return 0
    fi
  done
  return 1
}

ensure_bottle() {
  local meta
  if meta=$(find_bottle_meta); then
    log "使用已有 Whisky 瓶：$BOTTLE"
  else
    log "创建 Whisky 瓶：$BOTTLE"
    if ! "$WHISKY_CMD" create "$BOTTLE"; then
      fail "创建 Whisky 瓶失败。"
    fi
    meta=$(find_bottle_meta) || fail "已创建瓶，但找不到它的 Metadata.plist。"
  fi
  BOTTLE_DIR=$(dirname "$meta")
  info "瓶目录：$BOTTLE_DIR"

  # This is the backend that was verified end-to-end for the NV12 fix.
  # Whisky's own app still offers D3DMetal and other backends if desired.
  /usr/bin/plutil -replace graphicsConfig.backend -string dxvk "$meta"
  /usr/bin/plutil -replace launcherConfig.compatibilityMode -bool true "$meta"
  info "图形后端：DXVK；Launcher Compatibility：开启"
  BOTTLE_META="$meta"
}

ensure_bottle

# ---------------------------------------------------------------------------
# 5. Windows Steam (optional; sign-in is intentionally not automated)
# ---------------------------------------------------------------------------

get_steam_exe() {
  local p
  for p in \
    "$BOTTLE_DIR/drive_c/Program Files (x86)/Steam/steam.exe" \
    "$BOTTLE_DIR/drive_c/Program Files (x86)/Steam/Steam.exe"; do
    if [ -f "$p" ]; then printf '%s\n' "$p"; return 0; fi
  done
  return 1
}

install_steam() {
  local setup="$CACHE_DIR/SteamSetup.exe" i steam_pid waited=0 installed=0

  if [ "$SKIP_STEAM" -eq 1 ]; then
    log "已跳过 Steam 安装（--skip-steam）"
    return 0
  fi
  if get_steam_exe >/dev/null; then
    log "Steam 已安装在这个瓶里"
    return 0
  fi

  log "下载 Windows 版 Steam 安装器"
  for i in 0 1 2; do
    if download_unverified "${STEAM_SETUP_URLS[$i]}" "$setup" "SteamSetup.exe"; then
      break
    fi
  done
  [ -s "$setup" ] || fail "无法下载 SteamSetup.exe。可以在 Whisky 中手动安装 Steam，或用 --skip-steam 跳过。"
  info "$(ls -lh "$setup" | awk '{print $5}')  $setup"

  mkdir -p "$BOTTLE_DIR/drive_c/WhiskyFix"
  cp "$setup" "$BOTTLE_DIR/drive_c/WhiskyFix/SteamSetup.exe"

  log "在瓶内安装 Steam（静默 /S，可能需要 1-3 分钟）"
  # Run in the background and wait for steam.exe to appear. SteamSetup may
  # start the Steam client itself after installation; we must not block on
  # the client forever.
  "$WHISKY_CMD" run "$BOTTLE" 'C:\WhiskyFix\SteamSetup.exe' /S \
    >"$LOG_DIR/steam-install.log" 2>&1 &
  steam_pid=$!
  while [ "$waited" -lt 300 ]; do
    if get_steam_exe >/dev/null; then
      installed=1
      break
    fi
    if ! kill -0 "$steam_pid" 2>/dev/null; then
      break
    fi
    sleep 2
    waited=$((waited + 2))
  done

  if [ "$installed" -eq 1 ]; then
    info "检测到 steam.exe：$(get_steam_exe)"
    # Give the silent installer time to finish, but do not hang forever if
    # SteamSetup starts the Steam client itself and waits for it.
    waited=0
    while kill -0 "$steam_pid" 2>/dev/null && [ "$waited" -lt 60 ]; do
      sleep 2
      waited=$((waited + 2))
    done
    sleep 3
    log "Steam 安装完成（若安装器还在收尾，让它继续运行即可）"
  else
    warn "未在 5 分钟内检测到 Steam。安装器日志：$LOG_DIR/steam-install.log"
    warn "可以稍后在 Whisky 中手动运行 C:\\WhiskyFix\\SteamSetup.exe，或用 Whisky 的界面安装 Steam。"
  fi
  return 0
}

install_steam

# ---------------------------------------------------------------------------
# Done
# ---------------------------------------------------------------------------

STEAM_STATUS="未安装"
if get_steam_exe >/dev/null 2>&1; then
  STEAM_STATUS="已安装"
fi

log "安装完成"
info "Whisky：$WHISKY_APP"
info "引擎：Wine Libraries ${ENGINE_TAG}（Wine 11.23）"
info "瓶：${BOTTLE}（DXVK）"
info "Steam：${STEAM_STATUS}"
info "日志：$LOG_FILE"

cat <<EOF

下一步：

  1. 打开 Whisky，进入瓶 "${BOTTLE}"。
  2. 启动 Steam（WhiskyFix 的 Steam 通常已安装），登录你的 Steam 账号。
  3. 在 Steam 里安装游戏（本文验证的游戏 Steam AppID：${GAME_APPID}）。
  4. 启动游戏。角色/开场 H.264 视频应当正常显示。

也可以在终端启动游戏（Steam 需已登录并且游戏已安装）：

  "${WHISKY_CMD}" launch ${GAME_APPID} --bottle "${BOTTLE}"

如果 Steam 未自动安装，可在 Whisky 里手动运行：
  ${BOTTLE_DIR}/drive_c/WhiskyFix/SteamSetup.exe
或者先运行安装器并加上 --skip-steam。

本脚本不包含游戏、Steam 账号/密码、Apple GPTK 或任何游戏文件。
EOF

if [ "$NO_OPEN" -eq 0 ]; then
  log "打开 Whisky"
  /usr/bin/open "$WHISKY_APP" >/dev/null 2>&1 || true
fi

pause_before_exit
