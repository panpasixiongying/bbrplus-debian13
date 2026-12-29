#!/usr/bin/env bash
#
# bbr-menu.sh - interactive congestion-control switcher for Debian 13 (trixie).
#
# Needs bbr-onekey.sh in the same directory (it calls: install / switch / status).
# Menu: install/repair environment, switch to bbrplus / bbr / bbr1, status, reboot.
#
# Run:
#   chmod +x bbr-menu.sh
#   sudo ./bbr-menu.sh                 # interactive menu
#   sudo ./bbr-menu.sh bbrplus         # non-interactive switch (bbr|bbr1|bbrplus)
#   sudo ./bbr-menu.sh install bbrplus # non-interactive install with default cc
#   ./bbr-menu.sh status
#
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ONEKEY="${SCRIPT_DIR}/bbr-onekey.sh"

RED='\033[31m'; GREEN='\033[32m'; YELLOW='\033[33m'; CYAN='\033[36m'; BOLD='\033[1m'; NC='\033[0m'

die()  { echo "错误: $*" >&2; exit 1; }

require_root() {
  [[ "${EUID:-$(id -u)}" -eq 0 ]] || die "请用 root 运行: sudo bash $0"
}

is_cloudy() { [[ "$(uname -r)" == *cloudy* ]]; }
cur_cc()    { sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || true; }
cur_qdisc() { sysctl -n net.core.default_qdisc 2>/dev/null || true; }
avail_cc()  { sysctl -n net.ipv4.tcp_available_congestion_control 2>/dev/null || true; }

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

switch_cc() {
  local target="$1"
  if ! is_cloudy; then
    echo -e "${RED}当前内核 $(uname -r) 不是 cloudy 内核，无法切换到 ${target}。${NC}"
    echo "请先执行 1 安装环境，然后重启。"
    return 1
  fi
  if [[ ! -f "$ONEKEY" ]]; then
    echo -e "${RED}找不到 ${ONEKEY}，请把 bbr-onekey.sh 放在同一目录。${NC}"
    return 1
  fi
  echo
  echo ">>> 切换拥塞控制算法为 ${target}"
  if bash "$ONEKEY" switch "$target"; then
    echo -e "${GREEN}切换完成：$(cur_cc) / $(cur_qdisc)（新连接生效）${NC}"
  else
    echo -e "${RED}切换失败，请看上面的错误。${NC}"
    return 1
  fi
}

do_status() {
  if [[ -f "$ONEKEY" ]]; then
    bash "$ONEKEY" status
  else
    echo "内核: $(uname -r)"
    echo "cc: $(cur_cc)  qdisc: $(cur_qdisc)"
    echo "available: $(avail_cc)"
  fi
}

do_install() {
  if [[ ! -f "$ONEKEY" ]]; then
    echo -e "${RED}找不到 ${ONEKEY}，请把 bbr-onekey.sh 放在同一目录。${NC}"
    return 1
  fi
  echo
  echo ">>> 安装/修复环境（已装 cloudy 内核会跳过内核下载）"
  bash "$ONEKEY" install --cc "${1:-bbrplus}" || return 1
  echo
  echo -e "${YELLOW}如果当前不是 cloudy 内核，需要重启后才生效。${NC}"
}

do_reboot() {
  echo
  local ans=""
  read -r -p "确定现在重启吗？[y/N] " ans || ans=""
  case "$ans" in
    y|Y|yes|YES) reboot ;;
    *) echo "已取消重启。" ;;
  esac
}

non_interactive() {
  case "$1" in
    install)          do_install "${2:-bbrplus}" ;;
    bbrplus|bbr|bbr1) switch_cc "$1" ;;
    status)           do_status ;;
    *) die "用法: $0 [install [bbrplus|bbr|bbr1] | bbrplus|bbr|bbr1 | status]" ;;
  esac
}

require_root

if [[ $# -gt 0 ]]; then
  non_interactive "$@"
  exit $?
fi

while true; do
  banner
  choice=""
  read -r -p "请输入数字 [0-6]: " choice || choice="0"
  case "$choice" in
    1) do_install "bbrplus"; pause ;;
    2) switch_cc bbrplus; pause ;;
    3) switch_cc bbr; pause ;;
    4) switch_cc bbr1; pause ;;
    5) echo; do_status; pause ;;
    6) do_reboot ;;
    0|q|Q) echo "退出。"; exit 0 ;;
    *) echo -e "${YELLOW}无效输入: ${choice}${NC}"; sleep 1 ;;
  esac
done
