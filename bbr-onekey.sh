#!/usr/bin/env bash
#
# bbr-onekey.sh - Debian 13 one-key setup for BBRplus / BBRv3 / BBRv1 on a
# CloudPassenger "cloudy" kernel (6.12 by default), similar in spirit to the
# old Linux-NetSpeed tcp.sh but self-contained and persistent.
#
# What "install" does:
#   1. Installs the CloudPassenger cloudy kernel (series 6.12 by default) which
#      bundles bbr (BBRv3), bbr1 (BBRv1) and bbrplus (BBRplus) congestion
#      controls in one kernel.
#   2. Makes the cloudy kernel the persistent GRUB default:
#      GRUB_DEFAULT=saved + grub-set-default to the cloudy entry, plus a kernel
#      postinst hook that re-pins the newest cloudy kernel after ANY kernel
#      package update (so Debian stock kernel updates cannot steal the default).
#   3. Loads tcp_bbrplus (or tcp_bbr1) at boot via /etc/modules-load.d.
#   4. Writes /etc/sysctl.d/99-bbrv3.conf (fq + chosen algorithm) and comments
#      out conflicting legacy keys in /etc/sysctl.conf (backup kept).
#   5. Applies the settings now if a cloudy kernel is already running.
#
# Usage:
#   sudo ./bbr-onekey.sh
#   sudo ./bbr-onekey.sh install --series 6.12 --cc bbrplus --reboot
#   sudo ./bbr-onekey.sh switch bbr          # bbr | bbr1 | bbrplus, live + persistent
#   ./bbr-onekey.sh status
#
# Options:
#   --series <6.12|6.18|7.1>   cloudy kernel series to install (default 6.12)
#   --cc <bbrplus|bbr|bbr1>    congestion control to persist (default bbrplus)
#   --installer <path>         use a local copy of CloudPassenger install-kernel.sh
#   --reinstall                run the kernel installer even if cloudy is present
#   --reboot                   reboot after a successful install
#   -h, --help
#
set -euo pipefail

INSTALLER_URL="${CLOUD_KERNEL_INSTALLER_URL:-https://raw.githubusercontent.com/CloudPassenger/Cloud-Kernel-BBRv3/main/install-kernel.sh}"
SYSCTL_FILE="/etc/sysctl.d/99-bbrv3.conf"
SYSCTL_CONF="/etc/sysctl.conf"
MODULES_FILE="/etc/modules-load.d/99-bbr.conf"
GRUB_DEFAULTS="/etc/default/grub"
GRUB_CFG="/boot/grub/grub.cfg"
HOOK_FILE="/etc/kernel/postinst.d/zzzz-cloudy-default"

ACTION="install"
SERIES="6.12"
CC="bbrplus"
REBOOT_NOW=0
REINSTALL=0
INSTALLER_PATH=""

die()  { echo "ERROR: $*" >&2; exit 1; }
info() { echo "[*] $*"; }
warn() { echo "[!] $*" >&2; }

usage() {
  sed -n '2,33p' "$0" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    install|switch|status) ACTION="$1"; shift ;;
    bbrplus|bbr|bbr1)      CC="$1"; shift ;;
    --series)    [[ $# -ge 2 && -n "$2" ]] || die "--series needs a value (6.12|6.18|7.1)"; SERIES="$2"; shift 2 ;;
    --series=*)  SERIES="${1#*=}"; shift ;;
    --cc)        [[ $# -ge 2 && -n "$2" ]] || die "--cc needs a value (bbrplus|bbr|bbr1)"; CC="$2"; shift 2 ;;
    --cc=*)      CC="${1#*=}"; shift ;;
    --installer) [[ $# -ge 2 && -n "$2" ]] || die "--installer needs a path"; INSTALLER_PATH="$2"; shift 2 ;;
    --installer=*) INSTALLER_PATH="${1#*=}"; shift ;;
    --reinstall) REINSTALL=1; shift ;;
    --reboot)    REBOOT_NOW=1; shift ;;
    -h|--help)   usage; exit 0 ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done

case "$CC" in bbrplus|bbr|bbr1) ;; *) die "invalid --cc: $CC (bbrplus|bbr|bbr1)" ;; esac
case "$SERIES" in 6.12|6.18|7.1) ;; *) die "invalid --series: $SERIES (6.12|6.18|7.1)" ;; esac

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

newest_cloudy() {
  # $1 optional series prefix; echoes newest /boot/vmlinuz-*-cloudy or nothing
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

ensure_cc_available() {
  # Makes sure $CC is registered in the running kernel (loads its module if needed).
  local avail mod
  avail="$(sysctl -n net.ipv4.tcp_available_congestion_control 2>/dev/null || true)"
  [[ " $avail " == *" $CC "* ]] && return 0

  mod="$(module_for_cc "$CC")"
  if [[ -n "$mod" ]]; then
    info "loading module ${mod}"
    modprobe "$mod" 2>/dev/null || true
  fi
  avail="$(sysctl -n net.ipv4.tcp_available_congestion_control 2>/dev/null || true)"
  [[ " $avail " == *" $CC "* ]]
}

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
# BBR family settings managed by bbr-onekey.sh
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
# package postinst. Installed by bbr-onekey.sh; remove this file to disable.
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

apply_and_verify() {
  ensure_cc_available || die "congestion control '${CC}' unavailable in $(uname -r); available: $(sysctl -n net.ipv4.tcp_available_congestion_control 2>/dev/null || true)"

  sysctl -w net.core.default_qdisc=fq >/dev/null
  sysctl -w "net.ipv4.tcp_congestion_control=${CC}" >/dev/null

  local q c
  q="$(sysctl -n net.core.default_qdisc 2>/dev/null || true)"
  c="$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || true)"
  [[ "$q" == "fq" ]] || die "default_qdisc is '${q}', expected fq (check /etc/sysctl.conf and /etc/sysctl.d)"
  [[ "$c" == "$CC" ]] || die "tcp_congestion_control is '${c}', expected ${CC}"
  info "OK: kernel=$(uname -r) qdisc=${q} cc=${c}"
}

do_install() {
  need_root
  need_debian

  info "Debian ${VERSION_ID:-13} (${VERSION_CODENAME:-trixie}), running kernel: $(uname -r)"

  local kpath
  kpath="$(newest_cloudy "$SERIES")"
  if [[ -n "$kpath" && "$REINSTALL" -eq 0 ]]; then
    info "cloudy kernel already installed: $(basename "$kpath")"
  else
    local installer="$INSTALLER_PATH"
    if [[ -z "$installer" ]]; then
      installer="$(mktemp /tmp/cloud-kernel-install.XXXXXX.sh)"
      info "downloading CloudPassenger kernel installer"
      curl -fsSL --retry 3 --connect-timeout 15 --max-time 240 "$INSTALLER_URL" -o "$installer" \
        || die "failed to download installer; download install-kernel.sh manually and pass --installer /path/to/install-kernel.sh"
      chmod 0700 "$installer"
    fi
    [[ -f "$installer" ]] || die "installer not found: ${installer}"
    info "running: install --series ${SERIES} --no-reboot"
    bash "$installer" install --series "$SERIES" --no-reboot
    kpath="$(newest_cloudy "$SERIES")"
    [[ -n "$kpath" ]] || die "installer finished but /boot/vmlinuz-${SERIES}*-cloudy is missing"
    info "cloudy kernel installed: $(basename "$kpath")"
  fi

  setup_modules
  setup_sysctl
  setup_grub

  if [[ "$(uname -r)" == *cloudy* ]]; then
    info "cloudy kernel is running; applying settings now"
    apply_and_verify
  else
    warn "running kernel is $(uname -r); settings are persisted and become active after rebooting into $(basename "${kpath:-cloudy}")"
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
  if [[ "$(uname -r)" != *cloudy* ]]; then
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
  q="$(sysctl -n net.core.default_qdisc 2>/dev/null || true)"
  c="$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || true)"
  avail="$(sysctl -n net.ipv4.tcp_available_congestion_control 2>/dev/null || true)"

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
    echo "RESULT: FAIL - not running a cloudy kernel (${k}); install and reboot first"
  else
    echo "RESULT: FAIL - kernel=${k} qdisc=${q} cc=${c} (expected fq + bbr/bbr1/bbrplus)"
  fi
}

case "$ACTION" in
  install) do_install ;;
  switch)  do_switch ;;
  status)  do_status ;;
  *) die "unknown action: $ACTION" ;;
esac
