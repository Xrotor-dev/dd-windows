#!/usr/bin/env bash
# =============================================================================
#  dd-windows.sh — DD 重装 Windows
#  项目地址：https://github.com/Xrotor-dev/dd-windows
#
#  内容：选择网络方式（DHCP / 静态 IP）与 Windows 镜像，确认后调用 InstallNET.sh 重装。
#  重装会清除整个系统盘的数据。
#  支持系统（重装前）：Debian 12 / 13，Ubuntu 22.04 / 24.04 / 26.04，AlmaLinux 9 / 10；仅支持 x86_64
#
#  用法：以 root 运行：bash dd-windows.sh
#  可选环境变量：IMAGE_PREFIX=https://your-domain.example/folder/（镜像目录地址，跳过询问）
# =============================================================================

if [ -z "${BASH_VERSION:-}" ]; then
  echo "请使用 bash 运行：bash dd-windows.sh" >&2
  exit 1
fi

set -Eeuo pipefail
umask 022

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export DEBIAN_FRONTEND=noninteractive

INSTALLNET_URL="https://raw.githubusercontent.com/fcurrk/reinstall/master/InstallNET.sh"
INSTALLNET="/tmp/InstallNET.sh"
OS_SUPPORTED="Debian 12 / 13，Ubuntu 22.04 / 24.04 / 26.04，AlmaLinux 9 / 10"
APT_OPTS=(-q -o DPkg::Lock::Timeout=300 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)

# 内置镜像：编号|名称|文件名|默认密码
IMAGES=(
  "1|Windows Server 2022 [X64-Legacy-cxthhhhh]|cxthhhhh.com_Windows_Server_2022_DataCenter_CN_v2.12.vhd.gz|cxthhhhh.com"
  "2|Windows Server 2022 [X64-UEFI-cxthhhhh]|cxthhhhh.com_Windows_Server_2022_DataCenter_CN_v2.12_UEFI.vhd.gz|cxthhhhh.com"
  "3|Windows 10 LTSC [X64-Legacy-teddysun]|Teddysun.com_Windows10_LTSC_CN.xz|Teddysun.com"
  "4|Windows 10 LTSC [X64-UEFI-teddysun]|Teddysun.com_Windows10_LTSC_CN_UEFI.xz|Teddysun.com"
  "5|Windows 10 LTSC Lite [X64-Legacy-nat.ee]|nat.ee_Windows 10_Enterprise_LTSC_2021_x64_CN.vhd.gz|nat.ee"
  "6|Windows 10 LTSC Lite [X64-Legacy-aliyun-nat.ee]|nat.ee_Windows 10_Enterprise_LTSC_2021_x64_CN_aliyun.vhd.gz|nat.ee"
  "7|Windows 10 LTSC Lite [X64-UEFI-nat.ee]|nat.ee_Windows 10_Enterprise_LTSC_2021_x64_CN_UEFI.vhd.gz|nat.ee"
  "8|Windows Server 2022 Lite [X64-Legacy-nat.ee]|nat.ee_Windows_Server_2022_DataCenter_x64_CN.vhd.gz|nat.ee"
  "9|Windows Server 2022 Lite [X64-UEFI-nat.ee]|nat.ee_Windows_Server_2022_DataCenter_x64_CN_UEFI.vhd.gz|nat.ee"
)

# ----------------------------- 运行状态 ---------------------------------------
OS_FAMILY=""       # debian | rhel
OS_PRETTY=""
BOOT_MODE=""       # Legacy | UEFI
NET_MODE=""        # dhcp | static
STATIC_DETECTED=false
NET_IFACE=""
MAINIP=""
GATEWAYIP=""
NETMASK=""
IMAGE_NAME=""
IMAGE_URL=""
IMAGE_PASSWORD=""
IMAGE_PREFIX="${IMAGE_PREFIX:-}"

# ----------------------------- 输出与交互 -------------------------------------
# 输出风格：[信息] 蓝、[完成] 绿、[注意] 黄、[错误] 红；「==> 标题」为步骤；「? 」开头为需要输入
RED=$'\033[0;31m'; GREEN=$'\033[0;32m'; YELLOW=$'\033[1;33m'
BLUE=$'\033[0;34m'; BOLD=$'\033[1m'; NC=$'\033[0m'
LINE='------------------------------------------------------------'
banner() { printf '\n%s%s==\n   %s\n%s==%s\n' "$BOLD" "${LINE//-/=}" "$*" "${LINE//-/=}" "$NC"; }
# sub 标题：步骤内的小标题
sub()   { printf '\n  %s：\n' "$*"; }
step()  { printf '\n%s==> %s%s\n' "$BLUE$BOLD" "$*" "$NC"; }
# hint 文本：步骤内的说明（缩进两格，不带标签）
hint()  { printf '  %s\n' "$*"; }
info()  { printf '%s %s\n' "${BLUE}[信息]${NC}" "$*"; }
# 摘要框：frame_open 标题 [颜色]、frame_close [颜色]
frame_open()  { printf '\n%s==================== %s ====================%s\n' "${2:-$BOLD}" "$1" "$NC"; }
frame_close() { printf '%s==================================================%s\n' "${1:-$BOLD}" "$NC"; }
ok()    { printf '%s %s\n' "${GREEN}[完成]${NC}" "$*"; }
warn()  { printf '%s %s\n' "${YELLOW}[注意]${NC}" "$*" >&2; }
err()   { printf '%s %s\n' "${RED}[错误]${NC}" "$*" >&2; }
die()   { err "$*"; exit 1; }
trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

# 读取一行终端输入（去掉回车与首尾空白）。用法：read_line 提示 变量名
read_line() {
  local __reply=""
  if ! IFS= read -rp "${BOLD}?${NC} $1" __reply </dev/tty; then
    echo
    die "输入已中断。"
  fi
  __reply="${__reply//$'\r'/}"
  printf -v "$2" '%s' "$(trim "$__reply")"
}

# 读取输入（带默认值）。用法：ask 提示 默认值 变量名
ask() {
  local __input
  if [[ -n "$2" ]]; then
    read_line "$1 [默认: $2]: " __input
  else
    read_line "$1: " __input
  fi
  printf -v "$3" '%s' "${__input:-$2}"
}

# 是/否选择，返回 0 表示是。用法：ask_yn 提示 Y|N
ask_yn() {
  local reply hint
  if [[ "$2" == Y ]]; then hint="Y/n"; else hint="y/N"; fi
  while true; do
    read_line "$1 [${hint}]: " reply
    reply="${reply:-$2}"
    case "${reply,,}" in
      y|yes|是) return 0 ;;
      n|no|否) return 1 ;;
    esac
    warn "请输入 y 或 n"
  done
}

on_error() {
  local code=$? line="$1" command="$2"
  trap - ERR
  if (( BASH_SUBSHELL > 0 )); then
    exit "$code"
  fi
  err "脚本在第 ${line} 行出错（状态码 ${code}）：${command}"
  exit "$code"
}

on_interrupt() {
  echo >&2
  warn "操作已中断。"
  exit 130
}

# ----------------------------- 系统检测 ---------------------------------------
require_root_tty() {
  [[ $EUID -eq 0 ]] || die "请以 root 身份运行（可先执行 sudo -i 切换到 root）。"
  { true </dev/tty; } 2>/dev/null || die "请在交互式终端中运行：将脚本保存到服务器后执行 bash dd-windows.sh。"
}

detect_os() {
  local info id ver
  # shellcheck disable=SC1091
  info="$(. /etc/os-release 2>/dev/null; printf '%s|%s|%s' "${ID:-}" "${VERSION_ID:-}" "${PRETTY_NAME:-未知系统}")" || info=""
  IFS='|' read -r id ver OS_PRETTY <<< "$info"
  case "${id}:${ver}" in
    debian:12|debian:13|ubuntu:22.04|ubuntu:24.04|ubuntu:26.04) OS_FAMILY=debian ;;
    almalinux:9|almalinux:9.*|almalinux:10|almalinux:10.*) OS_FAMILY=rhel ;;
    *) die "不支持当前系统：${OS_PRETTY}。支持：${OS_SUPPORTED}。" ;;
  esac
  command -v systemctl >/dev/null 2>&1 || die "需要由 systemd 管理的系统。"
  # 内置镜像均为 x64
  [[ "$(uname -m)" == x86_64 ]] || die "仅支持 x86_64，当前为 $(uname -m)。"
  if [[ -d /sys/firmware/efi ]]; then BOOT_MODE=UEFI; else BOOT_MODE=Legacy; fi
  info "系统：${OS_PRETTY}"
  info "启动模式：${BOOT_MODE}"
}

pkg_installed() {
  if [[ "$OS_FAMILY" == rhel ]]; then
    # --whatprovides：AlmaLinux 默认安装的 curl-minimal 也算已安装
    rpm -q --whatprovides "$1" >/dev/null 2>&1
  else
    [[ "$(dpkg-query -W -f='${Status}' "$1" 2>/dev/null || true)" == "install ok installed" ]]
  fi
}

# 系统后台更新（apt-daily、unattended-upgrades）或其他 apt / dpkg 进程是否在运行
apt_busy() {
  local unit state
  for unit in apt-daily.service apt-daily-upgrade.service; do
    state="$(systemctl show -p ActiveState --value "$unit" 2>/dev/null)" || state=""
    case "$state" in active|activating|deactivating|reloading) return 0 ;; esac
  done
  command -v pgrep >/dev/null 2>&1 && pgrep -x 'apt|apt-get|dpkg' >/dev/null 2>&1
}

# 刚开机的系统常在后台更新软件源，等它结束后再操作，避免 apt 因锁定而失败
wait_apt_idle() {
  local waited=0
  if ! apt_busy; then
    return 0
  fi
  info "系统正在后台更新软件包，等待结束（最长 15 分钟）……"
  while apt_busy; do
    if (( waited >= 900 )); then
      die "后台更新超过 15 分钟仍未结束，系统未修改。请稍后重新执行 bash dd-windows.sh。"
    fi
    sleep 5
    waited=$(( waited + 5 ))
  done
  ok "后台更新已结束"
}

# 安装尚未安装的软件包
install_missing() {
  local p
  local -a missing=()
  for p in "$@"; do
    if ! pkg_installed "$p"; then missing+=("$p"); fi
  done
  if (( ${#missing[@]} == 0 )); then
    ok "依赖已就绪"
    return 0
  fi
  info "安装依赖：${missing[*]}"
  if [[ "$OS_FAMILY" == rhel ]]; then
    dnf -y --setopt=install_weak_deps=False install "${missing[@]}" </dev/null || die "依赖安装失败（见上方 dnf 输出）。"
  else
    wait_apt_idle
    apt-get "${APT_OPTS[@]}" update </dev/null || warn "软件源更新失败（见上方 apt 输出），继续尝试安装。"
    apt-get "${APT_OPTS[@]}" install -y --no-install-recommends "${missing[@]}" </dev/null || die "依赖安装失败（见上方 apt 输出）。"
  fi
  ok "依赖已安装"
}

# ----------------------------- 网络 -------------------------------------------
is_valid_ip() {
  local o='(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])'
  [[ "$1" =~ ^${o}\.${o}\.${o}\.${o}$ ]]
}

# 当前系统是否使用静态 IP（ifupdown、ifcfg、NetworkManager、netplan）
detect_static() {
  local f r="${NET_ROOT:-}"
  for f in "$r"/etc/network/interfaces "$r"/etc/network/interfaces.d/*; do
    [[ -f "$f" ]] && grep -qE '^\s*iface\s+\S+\s+inet\s+static' "$f" && return 0
  done
  for f in "$r"/etc/sysconfig/network-scripts/ifcfg-*; do
    [[ -f "$f" && "$f" != *-lo && "$f" != *:[0-9]* ]] || continue
    grep -qiE '^\s*BOOTPROTO=["'"'"']?(static|none)' "$f" && grep -qE '^\s*IPADDR' "$f" && return 0
  done
  for f in "$r"/etc/NetworkManager/system-connections/*; do
    [[ -f "$f" ]] && awk '/^\[ipv4\]/{s=1; next} /^\[/{s=0} s && /^method=manual/{found=1} END{exit !found}' "$f" && return 0
  done
  for f in "$r"/etc/netplan/*.yaml "$r"/etc/netplan/*.yml; do
    [[ -f "$f" ]] || continue
    grep -qE '^\s*dhcp4:\s*(false|no)' "$f" && return 0
    grep -qE '^\s*addresses:' "$f" && ! grep -qE '^\s*dhcp4:\s*(true|yes)' "$f" && return 0
  done
  return 1
}

# 检测当前 IPv4 地址、网关、子网掩码（取默认路由所在的网卡）
detect_network() {
  local route prefix value
  route="$(ip -4 route get 1.1.1.1 2>/dev/null | head -n 1)" || route=""
  MAINIP="$(awk '{for (i = 1; i < NF; i++) if ($i == "src") {print $(i + 1); exit}}' <<<"$route")"
  NET_IFACE="$(awk '{for (i = 1; i < NF; i++) if ($i == "dev") {print $(i + 1); exit}}' <<<"$route")"
  GATEWAYIP="$(awk '{for (i = 1; i < NF; i++) if ($i == "via") {print $(i + 1); exit}}' <<<"$route")"
  if [[ -z "$GATEWAYIP" ]]; then
    GATEWAYIP="$(ip -4 route show default 2>/dev/null | awk '{print $3; exit}')" || GATEWAYIP=""
  fi
  prefix=""
  if [[ -n "$NET_IFACE" && -n "$MAINIP" ]]; then
    prefix="$(ip -o -4 addr show dev "$NET_IFACE" 2>/dev/null \
      | awk -v ip="$MAINIP" '{split($4, a, "/"); if (a[1] == ip) {print a[2]; exit}}')" || prefix=""
  fi
  NETMASK=""
  if [[ "$prefix" =~ ^[0-9]+$ ]] && (( prefix >= 1 && prefix <= 32 )); then
    value=$(( 0xffffffff ^ ((1 << (32 - prefix)) - 1) ))
    NETMASK="$(( (value >> 24) & 0xff )).$(( (value >> 16) & 0xff )).$(( (value >> 8) & 0xff )).$(( value & 0xff ))"
  fi
  is_valid_ip "$MAINIP" && is_valid_ip "$GATEWAYIP" && is_valid_ip "$NETMASK"
}

# 手动输入（以检测值为默认值），每项都校验
input_network() {
  local label var value
  for label in "IP 地址:MAINIP" "网关:GATEWAYIP" "子网掩码:NETMASK"; do
    var="${label#*:}"
    while true; do
      ask "${label%%:*}" "${!var}" value
      if is_valid_ip "$value"; then
        printf -v "$var" '%s' "$value"
        break
      fi
      warn "格式不正确，示例：203.0.113.10。"
    done
  done
}

show_network() {
  echo "  网卡         : ${NET_IFACE:-未知}"
  echo "  IP 地址      : ${MAINIP}"
  echo "  网关         : ${GATEWAYIP}"
  echo "  子网掩码     : ${NETMASK}"
}

collect_network() {
  step "网络设置"
  hint "网络配置错误会导致重装后无法联网，请仔细核对。"
  if detect_static; then
    STATIC_DETECTED=true
    info "当前系统使用静态 IP，重装后沿用静态 IP 配置"
    NET_MODE=static
  elif ask_yn "使用 DHCP 自动配置网络？" Y; then
    NET_MODE=dhcp
    return 0
  else
    NET_MODE=static
  fi

  if detect_network; then
    echo
    show_network
    if [[ "$NETMASK" == 255.255.255.255 ]]; then
      warn "子网掩码为 255.255.255.255（Google Cloud 等环境中常见），不能用于重装后的静态配置。请改为服务商提供的子网掩码，例如 255.255.255.0。"
    fi
    if ask_yn "确认以上网络配置？" Y; then
      return 0
    fi
  else
    warn "网络配置检测失败，请手动输入。"
  fi
  input_network
}

# ----------------------------- 镜像 -------------------------------------------
# 镜像目录地址：http(s):// 开头，不含空格、?、#；末尾自动补 /
normalize_prefix() {
  local p="$1" rest
  case "$p" in
    http://*|https://*) ;;
    *) return 1 ;;
  esac
  case "$p" in
    *[[:space:]]*|*[\?\#]*) return 1 ;;
  esac
  rest="${p#*://}"
  [[ -n "${rest%%/*}" ]] || return 1
  printf '%s' "${p%/}/"
}

# 检查镜像文件是否存在（只检查最终选择的那一个）
check_image_url() {
  local rc=0
  info "检查镜像文件：$1"
  # 此时尚未安装依赖，系统可能只有 wget 或 curl 其中之一
  if command -v wget >/dev/null 2>&1; then
    wget --no-check-certificate --spider -q "$1" || rc=$?
  else
    curl -kfsIL -o /dev/null --connect-timeout 15 "$1" || rc=$?
  fi
  if (( rc != 0 )); then
    warn "镜像文件不存在或无法访问：$1"
    return 1
  fi
  ok "镜像文件可访问"
}

# 镜像与本机启动模式是否匹配；不匹配时重装后无法启动，需确认后才能继续
check_boot_mode() {
  local image_mode=Legacy
  if [[ "$1" == *UEFI* ]]; then image_mode=UEFI; fi
  if [[ "$image_mode" == "$BOOT_MODE" ]]; then
    return 0
  fi
  warn "所选镜像适用于 ${image_mode}，本机启动模式为 ${BOOT_MODE}，重装后可能无法启动。"
  ask_yn "仍使用该镜像？" N
}

collect_image() {
  local entry num name file pass choice prefix url
  step "系统镜像"
  hint "本机启动模式为 ${BOOT_MODE}，请选择名称中带有 ${BOOT_MODE} 的镜像："
  for entry in "${IMAGES[@]}"; do
    IFS='|' read -r num name file pass <<<"$entry"
    printf '    %2s) %s\n' "$num" "$name"
    printf '        文件名：%s\n' "$file"
    printf '        默认密码：%s\n' "$pass"
  done
  echo "    99) 自定义镜像"
  echo "        填写镜像的完整 URL"
  echo "     0) 退出"
  while true; do
    ask "请选择" "" choice
    case "$choice" in
      0) info "已取消，系统未修改"; exit 0 ;;
      99)
        while true; do
          read_line "自定义镜像的完整 URL: " url
          case "$url" in
            http://*|https://*) ;;
            *) warn "镜像 URL 须以 http:// 或 https:// 开头。"; continue ;;
          esac
          check_image_url "$url" && break
        done
        IMAGE_NAME="自定义镜像"
        IMAGE_URL="$url"
        IMAGE_PASSWORD="由镜像决定"
        return 0
        ;;
    esac
    for entry in "${IMAGES[@]}"; do
      IFS='|' read -r num name file pass <<<"$entry"
      [[ "$num" == "$choice" ]] || continue
      check_boot_mode "$name" || continue 2
      IMAGE_NAME="$name"
      IMAGE_PASSWORD="$pass"
      if [[ -n "$IMAGE_PREFIX" ]]; then
        prefix="$(normalize_prefix "$IMAGE_PREFIX")" \
          || die "IMAGE_PREFIX 须以 http:// 或 https:// 开头，且不能包含空格、?、#。"
        IMAGE_URL="${prefix}${file// /%20}"
        check_image_url "$IMAGE_URL" || die "请确认镜像文件已上传到 IMAGE_PREFIX 指定的目录。系统未修改。"
        return 0
      fi
      hint "镜像文件的完整地址 = 镜像目录地址 + 文件名 ${file}"
      while true; do
        read_line "镜像目录地址（例如 https://your-domain.example/folder_name/）: " prefix
        if ! prefix="$(normalize_prefix "$prefix")"; then
          warn "镜像目录地址须以 http:// 或 https:// 开头，且不能包含空格、?、#。"
          continue
        fi
        IMAGE_URL="${prefix}${file// /%20}"
        if check_image_url "$IMAGE_URL"; then return 0; fi
        warn "请确认地址正确且镜像文件已上传，然后重新输入。"
      done
    done
    warn "请输入列表中的编号。"
  done
}

# ----------------------------- 摘要与重装 -------------------------------------
print_plan() {
  frame_open "配置摘要"
  echo "  当前系统     : ${OS_PRETTY}（${BOOT_MODE} 启动）"
  echo "  系统镜像     : ${IMAGE_NAME}"
  echo "  镜像地址     : ${IMAGE_URL}"
  echo "  默认密码     : ${IMAGE_PASSWORD}"
  if [[ "$NET_MODE" == dhcp ]]; then
    echo "  网络         : DHCP 自动获取"
  else
    if [[ "$STATIC_DETECTED" == true ]]; then
      echo "  网络         : 静态 IP（沿用当前系统的配置）"
    else
      echo "  网络         : 静态 IP"
    fi
    show_network
  fi
  frame_close
  echo
  warn "重装会清除整个系统盘的数据，开始后无法撤销。请先备份数据，并确认服务商控制台 VNC 可用。"
  warn "镜像的默认密码是公开的。重装完成后须立即登录并修改密码；修改前，建议在服务商云防火墙 / 安全组中仅对自己的 IP 放行 TCP 3389。"
}

install_deps() {
  step "安装依赖"
  if [[ "$OS_FAMILY" == rhel ]]; then
    install_missing wget ca-certificates xz openssl gawk file cpio glibc-common findutils iproute util-linux
  else
    install_missing wget ca-certificates xz-utils openssl gawk file cpio libc-bin findutils iproute2 util-linux
  fi
}

# grub.cfg 中是否有 Linux 启动项（InstallNET.sh 以其中第一项为模板添加安装启动项）
grub_has_linux_entry() {
  awk '/^[[:space:]]*menuentry /{m = 1} m && /^[[:space:]]*linux/{found = 1} END {exit !found}' "$1" 2>/dev/null
}

# AlmaLinux 默认使用 BLS，启动项不在 grub.cfg 中；关闭 BLS 后重新生成，供 InstallNET.sh 读取
prepare_grub() {
  local cfg mkconfig
  step "检查 GRUB 配置"
  if [[ "$OS_FAMILY" == rhel ]]; then
    cfg=/boot/grub2/grub.cfg; mkconfig=grub2-mkconfig
  else
    cfg=/boot/grub/grub.cfg; mkconfig=grub-mkconfig
  fi
  if grub_has_linux_entry "$cfg"; then
    ok "GRUB 配置可用"
    return 0
  fi
  command -v "$mkconfig" >/dev/null 2>&1 || die "缺少 ${mkconfig}，无法生成 GRUB 配置。"
  info "重新生成 GRUB 配置：${cfg}"
  if [[ "$OS_FAMILY" == rhel ]]; then
    touch /etc/default/grub
    sed -i '/^GRUB_ENABLE_BLSCFG=/d' /etc/default/grub
    printf 'GRUB_ENABLE_BLSCFG=false\n' >> /etc/default/grub
  fi
  "$mkconfig" -o "$cfg" >/dev/null 2>&1 || die "GRUB 配置生成失败，请执行 ${mkconfig} -o ${cfg} 查看原因。"
  grub_has_linux_entry "$cfg" || die "GRUB 配置中缺少 Linux 启动项，无法继续重装。"
  ok "GRUB 配置已生成"
}

download_installnet() {
  local rc=0
  step "下载 InstallNET.sh"
  rm -f "$INSTALLNET"
  wget -qO "$INSTALLNET" "$INSTALLNET_URL" || rc=$?
  if (( rc == 5 )); then
    # wget 状态码 5：证书校验失败
    warn "证书校验失败：${INSTALLNET_URL}"
    die "为避免运行被篡改的脚本，已停止，未开始重装。请检查系统时间是否正确，以及网络是否拦截 HTTPS。"
  elif (( rc != 0 )); then
    die "下载 InstallNET.sh 失败（wget 状态码 ${rc}），未开始重装。请检查服务器能否访问 raw.githubusercontent.com。"
  fi
  [[ "$(head -c 2 "$INSTALLNET")" == '#!' ]] || die "下载的 InstallNET.sh 不是有效的脚本。"
  chmod 700 "$INSTALLNET"
  ok "InstallNET.sh 已下载"
}

start_reinstall() {
  local -a args=()
  if [[ "$NET_MODE" == static ]]; then
    args=(--ip-addr "$MAINIP" --ip-gate "$GATEWAYIP" --ip-mask "$NETMASK")
  fi
  step "开始重装"
  args+=(-dd "$IMAGE_URL")
  info "执行：bash ${INSTALLNET} ${args[*]}"
  exec bash "$INSTALLNET" "${args[@]}"
}

main() {
  banner "DD 重装 Windows"

  step "准备工作"
  detect_os
  info "共 2 项设置，直接回车使用默认值；确认配置摘要前不修改系统"
  info "建议在 tmux / screen 中运行，防止 SSH 断线中断重装"
  collect_network
  collect_image
  print_plan
  ask_yn "开始重装？" N || { info "已取消，系统未修改"; exit 0; }
  install_deps
  prepare_grub
  download_installnet
  start_reinstall
}

trap 'on_error "$LINENO" "$BASH_COMMAND"' ERR
trap on_interrupt INT TERM

if [[ "${DEPLOY_LIB:-0}" != 1 ]]; then
  require_root_tty
  main
fi
