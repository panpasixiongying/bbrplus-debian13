#!/usr/bin/env bash
#
# bbr.sh - single-script BBRplus / BBRv3 / BBRv1 manager for Debian 13 (trixie) amd64.
#
# Self-contained: the kernel packages (image + headers + linux-libc-dev) are
# hosted in this project's own GitHub Release and verified against pinned
# SHA-256 checksums. No third-party installer or third-party GitHub repo is
# contacted at runtime.
#
# Usage:
#   sudo ./bbr.sh                 interactive menu (when stdin is a TTY)
#   sudo ./bbr.sh install         one-key install/repair (default algorithm bbrplus)
#   sudo ./bbr.sh install --cc bbr --reboot
#   sudo ./bbr.sh switch bbrplus  switch live + persistent: bbrplus | bbr | bbr1
#   sudo ./bbr.sh bbr             shorthand for: switch bbr
#   ./bbr.sh status               show status and verification
#   ./bbr.sh help
#
# Install options:
#   --cc <bbrplus|bbr|bbr1>   congestion control to persist (default bbrplus)
#   --local-dir <dir>         use pre-downloaded .deb files from <dir> (offline install)
#   --force-kernel            reinstall kernel packages even if already installed
#   --reboot                  reboot after a successful install
#
# Environment:
#   BBR_MIRROR_URL            base URL of the kernel mirror (default: this project's
#                             GitHub Release kernel-6.12.107)
#
set -euo pipefail

# ---- pinned kernel packages (mirrored in our own GitHub Release) -------------
KERNEL_VERSION="6.12.107"
KERNEL_FLAVOR="6.12.107-cloudy"
IMAGE_DEB="linux-image-6.12.107-cloudy_6.12.107-1_amd64.deb"
HEADERS_DEB="linux-headers-6.12.107-cloudy_6.12.107-1_amd64.deb"
LIBC_DEB="linux-libc-dev_6.12.107-1_amd64.deb"
IMAGE_SHA="8323b90b9fd9c7f93ce67ccb912ed0067996681b05b1753c5ce93741e7737b6a"
HEADERS_SHA="e94d389ff89db6f59da9e6aa0d86b2ba67fa695d65c27f33aedec8c8d4490625"
LIBC_SHA="302c9f2c94d6343f9cdc0bd01321091788ad95f098c4f3414a3f550c27c5091e"
MIRROR_URL="${BBR_MIRROR_URL:-https://github.com/panpasixiongying/bbrplus-debian13/releases/download/kernel-${KERNEL_VERSION}}"

# ---- system paths ------------------------------------------------------------
SYSCTL_FILE="/etc/sysctl.d/99-bbrv3.conf"
SYSCTL_CONF="/etc/sysctl.conf"
MODULES_FILE="/etc/modules-load.d/99-bbr.conf"
GRUB_DEFAULTS="/etc/default/grub"
GRUB_CFG="/boot/grub/grub.cfg"
HOOK_FILE="/etc/kernel/postinst.d/zzzz-cloudy-default"

# ---- runtime options ---------------------------------------------------------
ACTION=""
CC="bbrplus"
LOCAL_DIR=""
FORCE_KERNEL=0
REBOOT_NOW=0

RED='\033[31m'; GREEN='\033[32m'; YELLOW='\033[33m'; CYAN='\033[36m'; BOLD='\033[1m'; NC='\033[0m'

die()  { echo "ERROR: $*" >&2; exit 1; }
info() { echo "[*] $*"; }
warn() { echo "[!] $*" >&2; }

usage() {
  cat <<'EOF'
bbr.sh - BBRplus / BBRv3 / BBRv1 manager for Debian 13 (trixie) amd64

Usage:
  sudo ./bbr.sh                  interactive menu
  sudo ./bbr.sh install [opts]   one-key install/repair (kernel + GRUB + modules + sysctl)
  sudo ./bbr.sh switch <cc>      switch live + persistent: bbrplus | bbr | bbr1
  sudo ./bbr.sh <cc>             shorthand for: switch <cc>
  ./bbr.sh status                show status and verification
  ./bbr.sh help

Install options:
  --cc <bbrplus|bbr|bbr1>   algorithm to persist (default: bbrplus)
  --local-dir <dir>         install from pre-downloaded .deb files in <dir>
  --force-kernel            reinstall kernel packages even if already installed
  --reboot                  reboot after a successful install

Environment:
  BBR_MIRROR_URL            base URL of the kernel mirror
                            (default: this project's GitHub Release kernel-6.12.107)

Kernel packages (self-hosted and checksum-verified):
  linux-image-6.12.107-cloudy      bbr = BBRv3, bbr1 = BBRv1, bbrplus = BBRplus
  linux-headers-6.12.107-cloudy    headers for DKMS
  linux-libc-dev                   matching userspace headers
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    install|switch|status|menu|help) ACTION="$1"; shift ;;
    bbrplus|bbr|bbr1)
      CC="$1"
      if [[ -z "$ACTION" ]]; then ACTION="switch"; fi
      shift ;;
    --cc)
      [[ $# -ge 2 && -n "$2" ]] || die "--cc needs a value (bbrplus|bbr|bbr1)"
      CC="$2"; shift 2 ;;
    --cc=*)      CC="${1#*=}"; shift ;;
    --local-dir)
      [[ $# -ge 2 && -n "$2" ]] || die "--local-dir needs a directory"
      LOCAL_DIR="$2"; shift 2 ;;
    --local-dir=*) LOCAL_DIR="${1#*=}"; shift ;;
    --force-kernel) FORCE_KERNEL=1; shift ;;
    --reboot)       REBOOT_NOW=1; shift ;;
    -h|--help)      ACTION="help"; shift ;;
    *) die "unknown argument: $1 (try: $0 help)" ;;
  esac
done

case "$CC" in bbrplus|bbr|bbr1) ;; *) die "invalid --cc: $CC (bbrplus|bbr|bbr1)" ;; esac

if [[ -z "$ACTION" ]]; then
  if [[ "$REBOOT_NOW" -eq 1 || "$FORCE_KERNEL" -eq 1 || -n "$LOCAL_DIR" ]]; then
    ACTION="install"
  elif [[ -t 0 ]]; then
    ACTION="menu"
  else
    ACTION="install"
  fi
fi

# ==============================================================================
# helpers
# ==============================================================================

need_root() {
  [[ "${EUID:-$(id -u)}" -eq 0 ]] || die "must run as root: sudo $0 $ACTION"
}

need_debian() {
  [[ "$(uname -s)" == "Linux" ]] || die "Linux only"
  [[ -r /etc/os-release ]] || die "/etc/os-release not found"
  # shellcheck disable=SC1091
  . /etc/os-release
  if [[ "${ID:-}" != "debian" || "${VERSION_CODENAME:-}" != "trixie" ]]; then
    die "targets Debian 13 (trixie); found ID=${ID:-?} VERSION_CODENAME=${VERSION_CODENAME:-?}"
  fi
  [[ "$(uname -m)" == "x86_64" ]] || die "x86_64 only (found $(uname -m))"
}

is_cloudy() { [[ "$(uname -r)" == *cloudy* ]]; }
cur_cc()    { sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || true; }
cur_qdisc() { sysctl -n net.core.default_qdisc 2>/dev/null || true; }
avail_cc()  { sysctl -n net.ipv4.tcp_available_congestion_control 2>/dev/null || true; }

newest_cloudy() {
  local series="${1:-}" f=()
  if [[ -n "$series" ]]; then
    f=(/boot/vmlinuz-"${series}"*-cloudy)
  else
    f=(/boot/vmlinuz-*-cloudy)
  fi
  [[ -e "${f[0]}" ]] || return 0
  printf '%s\n' "${f[@]}" | sort -V | tail -n1
}

module_for_cc() {
  case "$1" in
    bbrplus) echo "tcp_bbrplus" ;;
    bbr1)    echo "tcp_bbr1" ;;
    *)       echo "" ;;
  esac
}

deb_expected_sha() {
  case "$1" in
    "$IMAGE_DEB")   echo "$IMAGE_SHA" ;;
    "$HEADERS_DEB") echo "$HEADERS_SHA" ;;
    "$LIBC_DEB")    echo "$LIBC_SHA" ;;
    *) return 1 ;;
  esac
}

# ==============================================================================
# kernel package installation (self-hosted mirror, sha256-verified)
# ==============================================================================

ensure_tools() {
  if ! command -v curl >/dev/null 2>&1; then
    info "installing prerequisites: curl ca-certificates"
    apt-get update -y
    apt-get install -y --no-install-recommends curl ca-certificates
  fi
}

install_kernel_packages() {
  need_root
  ensure_tools

  local workdir name src actual sha
  workdir="$(mktemp -d /tmp/bbr-debs.XXXXXX)"

  for name in "$IMAGE_DEB" "$HEADERS_DEB" "$LIBC_DEB"; do
    sha="$(deb_expected_sha "$name")"
    if [[ -n "$LOCAL_DIR" ]]; then
      src="${LOCAL_DIR%/}/${name}"
      if [[ ! -f "$src" ]]; then
        rm -rf "$workdir"
        die "local package not found: ${src}"
      fi
      cp -f "$src" "$workdir/$name" || { rm -rf "$workdir"; die "cannot copy ${src}"; }
    else
      info "downloading ${name}"
      if ! curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 1800 \
           "${MIRROR_URL}/${name}" -o "$workdir/$name"; then
        rm -rf "$workdir"
        die "download failed: ${MIRROR_URL}/${name} (set BBR_MIRROR_URL or pass --local-dir DIR)"
      fi
    fi

    actual="$(sha256sum "$workdir/$name" | awk '{print $1}')"
    if [[ "$actual" != "$sha" ]]; then
      rm -rf "$workdir"
      die "SHA256 mismatch for ${name}: got ${actual}, expected ${sha}"
    fi
    info "verified ${name}"
  done

  # initramfs-tools is the only Depends of the image package; install if missing.
  if ! dpkg-query -W -f='${Status}' initramfs-tools 2>/dev/null | grep -q 'install ok installed'; then
    info "installing initramfs-tools"
    apt-get update -y
    apt-get install -y --no-install-recommends initramfs-tools
  fi

  # Keep a newer Debian linux-libc-dev if one is already installed.
  local -a debs=("$workdir/$IMAGE_DEB" "$workdir/$HEADERS_DEB")
  local have_libc
  have_libc="$(dpkg-query -W -f='${Version}' linux-libc-dev 2>/dev/null || true)"
  if [[ -z "$have_libc" ]] || ! dpkg --compare-versions "$have_libc" ge "6.12.107-1"; then
    debs+=("$workdir/$LIBC_DEB")
  else
    info "keeping installed linux-libc-dev ${have_libc} (>= 6.12.107-1)"
  fi

  info "installing mirrored kernel packages"
  if ! apt-get install -y --no-install-recommends --allow-downgrades "${debs[@]}"; then
    rm -rf "$workdir"
    die "apt-get failed to install the kernel packages"
  fi
  rm -rf "$workdir"

  [[ -e "/boot/vmlinuz-${KERNEL_FLAVOR}" ]] || die "kernel installed but /boot/vmlinuz-${KERNEL_FLAVOR} is missing"
  info "installed kernel ${KERNEL_FLAVOR}"
}

# ==============================================================================
# persistence: modules, sysctl, GRUB default + postinst hook
# ==============================================================================

setup_modules() {
  install -d -m 0755 /etc/modules-load.d
  local mod
  mod="$(module_for_cc "$CC")"
  if [[ -n "$mod" ]]; then
    printf '%s\n' "$mod" > "$MODULES_FILE"
  else
    rm -f "$MODULES_FILE"
  fi
}

setup_sysctl() {
  # Comment active legacy BBR keys in /etc/sysctl.conf so they cannot override
  # /etc/sysctl.d/99-bbrv3.conf at boot.
  if [[ -f "$SYSCTL_CONF" ]] && \
     grep -Eq '^[[:space:]]*net\.(core\.default_qdisc|ipv4\.tcp_congestion_control)[[:space:]]*=' "$SYSCTL_CONF"; then
    local bak="${SYSCTL_CONF}.bak.$(date +%Y%m%d-%H%M%S)"
    cp -a "$SYSCTL_CONF" "$bak"
    sed -i -E 's/^([[:space:]]*)(net\.(core\.default_qdisc|ipv4\.tcp_congestion_control)[[:space:]]*=.*)$/# \1\2/' "$SYSCTL_CONF"
    info "commented legacy BBR keys in ${SYSCTL_CONF} (backup: ${bak})"
  fi

  install -d -m 0755 /etc/sysctl.d
  cat > "$SYSCTL_FILE" <<EOF
# BBR family settings managed by bbr.sh
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=${CC}
EOF
  chmod 0644 "$SYSCTL_FILE"
}

install_grub_hook() {
  install -d -m 0755 "$(dirname "$HOOK_FILE")"
  cat > "$HOOK_FILE" <<'HOOK'
#!/bin/sh
# Re-pin the newest cloudy kernel as the GRUB saved default after any kernel
# package postinst. Installed by bbr.sh; remove this file to disable.
set -eu
[ -f /etc/default/grub ] || exit 0
grep -Eq '^[[:space:]]*GRUB_DEFAULT="?saved"?[[:space:]]*$' /etc/default/grub || exit 0
command -v grub-set-default >/dev/null 2>&1 || exit 0
if command -v update-grub >/dev/null 2>&1; then
  update-grub >/dev/null 2>&1 || true
fi
cfg=/boot/grub/grub.cfg
[ -f "$cfg" ] || exit 0

sub_id=$(grep -o 'gnulinux-advanced-[A-Za-z0-9-]*' "$cfg" | head -n1 || true)
cloud_id=$(grep 'menuentry .*cloudy' "$cfg" | grep -o "gnulinux-[^']*cloudy[^']*" | head -n1 || true)
[ -n "$cloud_id" ] || exit 0
if [ -n "$sub_id" ]; then saved="$sub_id>$cloud_id"; else saved="$cloud_id"; fi
grub-set-default "$saved" >/dev/null 2>&1 || true
exit 0
HOOK
  chmod 0755 "$HOOK_FILE"
  info "installed GRUB postinst hook: ${HOOK_FILE}"
}

setup_grub() {
  command -v update-grub >/dev/null 2>&1 || { warn "update-grub not found; skipping GRUB pin"; return 0; }
  command -v grub-set-default >/dev/null 2>&1 || { warn "grub-set-default not found; skipping GRUB pin"; return 0; }
  [[ -f "$GRUB_DEFAULTS" ]] || { warn "$GRUB_DEFAULTS not found; skipping GRUB pin"; return 0; }

  local bak="${GRUB_DEFAULTS}.bak.$(date +%Y%m%d-%H%M%S)"
  cp -a "$GRUB_DEFAULTS" "$bak"

  if grep -Eq '^[[:space:]]*GRUB_DEFAULT=' "$GRUB_DEFAULTS"; then
    sed -i -E 's/^[[:space:]]*GRUB_DEFAULT=.*/GRUB_DEFAULT=saved/' "$GRUB_DEFAULTS"
  else
    printf '\nGRUB_DEFAULT=saved\n' >> "$GRUB_DEFAULTS"
  fi
  if grep -Eq '^[[:space:]]*GRUB_SAVEDEFAULT=' "$GRUB_DEFAULTS"; then
    sed -i -E 's/^[[:space:]]*GRUB_SAVEDEFAULT=.*/GRUB_SAVEDEFAULT=false/' "$GRUB_DEFAULTS"
  else
    printf 'GRUB_SAVEDEFAULT=false\n' >> "$GRUB_DEFAULTS"
  fi

  info "updating GRUB menu"
  update-grub >/dev/null || warn "update-grub returned non-zero; continuing with existing ${GRUB_CFG}"
  [[ -f "$GRUB_CFG" ]] || { warn "$GRUB_CFG missing after update-grub"; return 1; }

  local sub_id cloud_id saved
  sub_id="$(grep -o 'gnulinux-advanced-[A-Za-z0-9-]*' "$GRUB_CFG" | head -n1 || true)"
  cloud_id="$(grep 'menuentry .*cloudy' "$GRUB_CFG" | grep -o "gnulinux-[^']*cloudy[^']*" | head -n1 || true)"

  if [[ -z "$cloud_id" ]]; then
    warn "no cloudy menuentry found in ${GRUB_CFG}; cannot pin default"
    return 1
  fi
  if [[ -n "$sub_id" ]]; then saved="${sub_id}>${cloud_id}"; else saved="$cloud_id"; fi
  grub-set-default "$saved"
  info "GRUB saved default: ${saved}"
  install_grub_hook
}

ensure_cc_available() {
  local avail mod
  avail="$(avail_cc)"
  [[ " $avail " == *" $CC "* ]] && return 0

  mod="$(module_for_cc "$CC")"
  if [[ -n "$mod" ]]; then
    info "loading module ${mod}"
    modprobe "$mod" 2>/dev/null || true
  fi
  avail="$(avail_cc)"
  [[ " $avail " == *" $CC "* ]]
}

apply_and_verify() {
  ensure_cc_available || die "congestion control '${CC}' unavailable in $(uname -r); available: $(avail_cc)"

  sysctl -w net.core.default_qdisc=fq >/dev/null
  sysctl -w "net.ipv4.tcp_congestion_control=${CC}" >/dev/null

  local q c
  q="$(cur_qdisc)"
  c="$(cur_cc)"
  [[ "$q" == "fq" ]] || die "default_qdisc is '${q}', expected fq (check /etc/sysctl.conf and /etc/sysctl.d)"
  [[ "$c" == "$CC" ]] || die "tcp_congestion_control is '${c}', expected ${CC}"
  info "OK: kernel=$(uname -r) qdisc=${q} cc=${c}"
}

# ==============================================================================
# actions
# ==============================================================================

do_install() {
  need_root
  need_debian

  info "Debian ${VERSION_ID:-13} (${VERSION_CODENAME:-trixie}), running kernel: $(uname -r)"

  if [[ "$FORCE_KERNEL" -eq 0 ]] && \
     dpkg-query -W -f='${Status}' "linux-image-${KERNEL_FLAVOR}" 2>/dev/null | grep -q 'install ok installed' && \
     [[ -e "/boot/vmlinuz-${KERNEL_FLAVOR}" ]]; then
    info "kernel linux-image-${KERNEL_FLAVOR} already installed; skipping download"
  else
    install_kernel_packages
  fi

  setup_modules
  setup_sysctl
  setup_grub

  if is_cloudy; then
    info "cloudy kernel is running; applying settings now"
    apply_and_verify
  else
    warn "running kernel is $(uname -r); settings are persisted and become active after rebooting into a cloudy kernel"
  fi

  if [[ "$REBOOT_NOW" -eq 1 ]]; then
    info "rebooting"
    reboot
  else
    cat <<EOF
[*] Done. Next:
      sudo reboot
      $0 status
EOF
  fi
}

do_switch() {
  need_root
  if ! is_cloudy; then
    die "not running a cloudy kernel ($(uname -r)); run '$0 install' and reboot first"
  fi
  setup_modules
  setup_sysctl
  apply_and_verify
  info "persisted in ${SYSCTL_FILE}"
}

do_status() {
  local k q c avail
  k="$(uname -r)"
  q="$(cur_qdisc)"
  c="$(cur_cc)"
  avail="$(avail_cc)"

  echo "== status =="
  echo "  kernel         : ${k}"
  echo "  boot image     : $(sed -n 's/.*BOOT_IMAGE=\([^ ]*\).*/\1/p' /proc/cmdline 2>/dev/null || true)"
  echo "  default_qdisc  : ${q}"
  echo "  cc             : ${c}"
  echo "  available cc   : ${avail}"
  echo "  sysctl file    : $(grep -hE '^(net\.core\.default_qdisc|net\.ipv4\.tcp_congestion_control)=' "$SYSCTL_FILE" 2>/dev/null | tr '\n' ' ')"
  echo "  modules-load   : $(tr '\n' ' ' < "$MODULES_FILE" 2>/dev/null || echo '<none>')"
  echo "  cloudy kernel  : $(newest_cloudy "" 2>/dev/null || true)"
  if command -v grub-editenv >/dev/null 2>&1; then
    echo "  grub saved     : $(grub-editenv list 2>/dev/null | grep '^saved_entry=' || echo '<none>')"
  fi
  if [[ -r /sys/module/tcp_bbrplus/version ]]; then
    echo "  tcp_bbrplus ver: $(cat /sys/module/tcp_bbrplus/version)"
  fi

  echo
  if [[ "$k" == *cloudy* && "$q" == "fq" && ( "$c" == "bbr" || "$c" == "bbr1" || "$c" == "bbrplus" ) && " $avail " == *" $c "* ]]; then
    echo "RESULT: PASS - cloudy kernel with ${c} active (qdisc fq)"
  elif [[ "$k" != *cloudy* ]]; then
    echo "RESULT: FAIL - not running a cloudy kernel (${k}); run '$0 install' and reboot"
  else
    echo "RESULT: FAIL - kernel=${k} qdisc=${q} cc=${c} (expected fq + bbr/bbr1/bbrplus)"
  fi
}

# ==============================================================================
# interactive menu
# ==============================================================================

banner() {
  clear 2>/dev/null || true
  local k cc qd av
  k="$(uname -r)"; cc="$(cur_cc)"; qd="$(cur_qdisc)"; av="$(avail_cc)"
  echo -e "${CYAN}======================================================${NC}"
  echo -e "${BOLD} BBR 加速管理脚本 - Debian 13 (trixie) x86_64${NC}"
  echo -e "${CYAN}======================================================${NC}"
  echo -e " 内核版本 : ${GREEN}${k}${NC}"
  if is_cloudy; then
    echo -e " 内核状态 : ${GREEN}cloudy 内核（含 bbr / bbr1 / bbrplus）${NC}"
  else
    echo -e " 内核状态 : ${YELLOW}非 cloudy 内核 —— 请先执行 1 安装并重启${NC}"
  fi
  echo -e " 当前算法 : ${GREEN}${cc}${NC}    队列调度 : ${GREEN}${qd}${NC}"
  echo -e " 可用算法 : ${av}"
  echo -e "${CYAN}------------------------------------------------------${NC}"
  echo -e "  ${GREEN}1${NC}) 安装 / 修复环境（cloudy 内核 + GRUB 固定 + 模块 + sysctl）"
  echo -e "  ${GREEN}2${NC}) 切换到 BBRplus ${YELLOW}(bbrplus)${NC}  抗丢包、单连接大文件下载"
  echo -e "  ${GREEN}3${NC}) 切换到 BBRv3   ${YELLOW}(bbr)${NC}     多连接、均衡、低排队"
  echo -e "  ${GREEN}4${NC}) 切换到 BBRv1   ${YELLOW}(bbr1)${NC}    官方旧版 BBR"
  echo -e "  ${GREEN}5${NC}) 查看状态与验收"
  echo -e "  ${GREEN}6${NC}) 重启系统"
  echo -e "  ${GREEN}0${NC}) 退出"
  echo -e "${CYAN}------------------------------------------------------${NC}"
}

pause() { echo; read -r -p "按回车继续..." _ || true; }

menu_switch() {
  local target="$1"
  if ! is_cloudy; then
    echo -e "${RED}当前内核 $(uname -r) 不是 cloudy 内核，无法切换到 ${target}。${NC}"
    echo "请先执行 1 安装环境，然后重启。"
    return 1
  fi
  CC="$target"
  echo
  echo ">>> 切换拥塞控制算法为 ${target}"
  if do_switch; then
    echo -e "${GREEN}切换完成：$(cur_cc) / $(cur_qdisc)（新连接生效）${NC}"
  else
    echo -e "${RED}切换失败，请看上面的错误。${NC}"
    return 1
  fi
}

menu_reboot() {
  echo
  local ans=""
  read -r -p "确定现在重启吗？[y/N] " ans || ans=""
  case "$ans" in
    y|Y|yes|YES) reboot ;;
    *) echo "已取消重启。" ;;
  esac
}

do_menu() {
  need_root
  while true; do
    banner
    local choice=""
    read -r -p "请输入数字 [0-6]: " choice || choice="0"
    case "$choice" in
      1) if do_install; then :; fi; pause ;;
      2) if menu_switch bbrplus; then :; fi; pause ;;
      3) if menu_switch bbr; then :; fi; pause ;;
      4) if menu_switch bbr1; then :; fi; pause ;;
      5) echo; do_status; pause ;;
      6) menu_reboot ;;
      0|q|Q) echo "退出。"; exit 0 ;;
      *) echo -e "${YELLOW}无效输入: ${choice}${NC}"; sleep 1 ;;
    esac
  done
}

# ==============================================================================
# dispatch
# ==============================================================================

case "$ACTION" in
  install) do_install ;;
  switch)  do_switch ;;
  status)  do_status ;;
  menu)    do_menu ;;
  help)    usage ;;
  *) die "unknown action: $ACTION" ;;
esac
