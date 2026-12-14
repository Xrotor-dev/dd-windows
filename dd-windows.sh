#!/usr/bin/env bash
# =============================================================================
#  dd-windows.sh — DD 重装 Windows
#  项目地址：https://github.com/Xrotor-dev/dd-windows
#
#  内容：选择网络方式（DHCP / 静态 IP）与 Windows 镜像，确认后调用 InstallNET.sh 重装。
#  重装会清除整个系统盘的数据。
#
#  用法：以 root 运行：bash dd-windows.sh
#  可选环境变量：IMAGE_PREFIX=https://your-domain.example/folder/（镜像目录前缀，跳过询问）
# =============================================================================

if [ -z "${BASH_VERSION:-}" ]; then
  echo "请使用 bash 运行：bash dd-windows.sh" >&2
  exit 1
fi

set -Eeuo pipefail
umask 022

INSTALLNET_URL="https://raw.githubusercontent.com/fcurrk/reinstall/master/InstallNET.sh"
INSTALLNET="/tmp/InstallNET.sh"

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
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
BLUE='\033[0;34m'; BOLD='\033[1m'; NC='\033[0m'

info()  { printf '%b %s\n' "${BLUE}[信息]${NC}" "$*"; }
ok()    { printf '%b %s\n' "${GREEN}[完成]${NC}" "$*"; }
warn()  { printf '%b %s\n' "${YELLOW}[注意]${NC}" "$*"; }
err()   { printf '%b %s\n' "${RED}[错误]${NC}" "$*" >&2; }
step()  { printf '\n%b%s%b\n' "${BLUE}${BOLD}" "==> $*" "${NC}"; }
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
  if ! IFS= read -rp "$(printf '%b ' "${BOLD}?${NC}")$1" __reply </dev/tty; then
    echo
    die "无法读取终端输入。"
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
      y|yes) return 0 ;;
      n|no) return 1 ;;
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
  err "脚本在第 ${line} 行出错（退出码 ${code}）：${command}"
  exit "$code"
}

on_interrupt() {
  echo >&2
  warn "操作已中断，系统未修改。"
  exit 130
}

require_root_tty() {
  [[ $EUID -eq 0 ]] || die "请使用 root 执行（可先执行 sudo -i 切换到 root）。"
  { true </dev/tty; } 2>/dev/null || die "未检测到交互终端。请将脚本保存到服务器后执行：bash dd-windows.sh"
  command -v wget >/dev/null 2>&1 || die "缺少 wget，请先按 README 安装依赖。"
}

# ----------------------------- 网络 -------------------------------------------
is_valid_ip() {
  local o='(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])'
  [[ "$1" =~ ^${o}\.${o}\.${o}\.${o}$ ]]
}

# 当前系统是否使用静态 IP（Debian ifupdown、RHEL ifcfg、NetworkManager、netplan）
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
      warn "格式不正确，例如 203.0.113.10"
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
  step "1/2 网络"
  echo "  DD 重装后能否联网，取决于这里的网络配置是否正确。"
  if detect_static; then
    STATIC_DETECTED=true
    info "当前系统使用静态 IP，重装后沿用静态 IP 配置。"
    NET_MODE=static
  elif ask_yn "是否使用 DHCP 自动配置网络？" Y; then
    NET_MODE=dhcp
    return 0
  else
    NET_MODE=static
  fi

  if detect_network; then
    echo
    show_network
    if [[ "$NETMASK" == 255.255.255.255 ]]; then
      warn "子网掩码为 255.255.255.255（Google Cloud 等环境常见的错误值），请核对后手动修改，例如 255.255.255.0。"
    fi
    if ask_yn "确认以上网络配置？" Y; then
      return 0
    fi
  else
    warn "自动检测网络失败，请手动输入。"
  fi
  input_network
}

# ----------------------------- 镜像 -------------------------------------------
# 镜像目录前缀：http(s):// 开头，不含空格、?、#；末尾自动补 /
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
  info "检查镜像文件：$1"
  if ! wget --no-check-certificate --spider -q "$1"; then
    warn "镜像文件不存在或无法访问：$1"
    return 1
  fi
  ok "镜像文件可以访问"
}

collect_image() {
  local entry num name file pass choice prefix url
  step "2/2 系统镜像"
  for entry in "${IMAGES[@]}"; do
    IFS='|' read -r num name _ _ <<<"$entry"
    printf '  %2s) %s\n' "$num" "$name"
  done
  echo "  99) 自定义镜像"
  echo "   0) 退出"
  while true; do
    ask "请选择" "" choice
    case "$choice" in
      0) info "已退出，系统未修改。"; exit 0 ;;
      99)
        while true; do
          read_line "自定义镜像完整 URL: " url
          case "$url" in
            http://*|https://*) ;;
            *) warn "镜像 URL 必须以 http:// 或 https:// 开头"; continue ;;
          esac
          check_image_url "$url" && break
        done
        IMAGE_NAME="自定义镜像"
        IMAGE_URL="$url"
        IMAGE_PASSWORD="由镜像本身决定"
        return 0
        ;;
    esac
    for entry in "${IMAGES[@]}"; do
      IFS='|' read -r num name file pass <<<"$entry"
      [[ "$num" == "$choice" ]] || continue
      IMAGE_NAME="$name"
      IMAGE_PASSWORD="$pass"
      if [[ -n "$IMAGE_PREFIX" ]]; then
        prefix="$(normalize_prefix "$IMAGE_PREFIX")" \
          || die "IMAGE_PREFIX 必须以 http:// 或 https:// 开头，且不能包含空格、?、#"
        IMAGE_URL="${prefix}${file// /%20}"
        check_image_url "$IMAGE_URL" || die "请确认镜像文件已上传到 IMAGE_PREFIX 指定的地址。系统未修改。"
        return 0
      fi
      echo "  镜像目录前缀：脚本会在后面拼接文件名 ${file}"
      while true; do
        read_line "镜像目录前缀（例如 https://your-domain.example/folder_name/）: " prefix
        if ! prefix="$(normalize_prefix "$prefix")"; then
          warn "前缀必须以 http:// 或 https:// 开头，且不能包含空格、?、#；可以只填域名根路径"
          continue
        fi
        IMAGE_URL="${prefix}${file// /%20}"
        if check_image_url "$IMAGE_URL"; then return 0; fi
        warn "请确认前缀正确、镜像文件已上传，然后重新输入"
      done
    done
    warn "无效选项：${choice}"
  done
}

# ----------------------------- 摘要与重装 -------------------------------------
print_plan() {
  echo
  printf '%b\n' "${BOLD}==================== 配置摘要 ====================${NC}"
  echo "  系统镜像     : ${IMAGE_NAME}"
  echo "  镜像地址     : ${IMAGE_URL}"
  if [[ "$IMAGE_NAME" == 自定义镜像 ]]; then
    echo "  默认密码     : ${IMAGE_PASSWORD}"
  else
    printf '%b\n' "  默认密码     : ${BOLD}${IMAGE_PASSWORD}${NC}（请记录，重装后用它登录远程桌面）"
  fi
  if [[ "$NET_MODE" == dhcp ]]; then
    echo "  网络         : DHCP 自动获取"
  elif [[ "$STATIC_DETECTED" == true ]]; then
    echo "  网络         : 静态 IP（沿用当前系统的静态配置）"
    show_network
  else
    echo "  网络         : 静态 IP"
    show_network
  fi
  printf '%b\n' "${BOLD}==================================================${NC}"
  echo
  printf '%b\n' "${RED}${BOLD}  重装会清除整个系统盘的数据，开始后无法撤销。建议先确认服务商控制台（VNC）可用。${NC}"
}

download_installnet() {
  local rc=0
  step "下载 InstallNET.sh"
  rm -f "$INSTALLNET"
  wget -qO "$INSTALLNET" "$INSTALLNET_URL" || rc=$?
  if (( rc == 5 )); then
    # wget 退出码 5：证书校验失败（常见于 CA 证书过旧的系统）
    warn "证书校验失败：${INSTALLNET_URL}"
    warn "系统的 CA 证书过旧时会出现这种情况；跳过证书校验存在被篡改的风险。"
    if ! ask_yn "跳过证书校验重新下载？" N; then
      die "已取消，系统未修改。可先更新 CA 证书（ca-certificates）后重试。"
    fi
    wget --no-check-certificate -qO "$INSTALLNET" "$INSTALLNET_URL" || die "下载 InstallNET.sh 失败，请检查网络后重试。"
  elif (( rc != 0 )); then
    die "下载 InstallNET.sh 失败（wget 退出码 ${rc}），请检查服务器能否访问 raw.githubusercontent.com。系统未修改。"
  fi
  [[ -s "$INSTALLNET" ]] && head -n 1 "$INSTALLNET" | grep -q '^#!' || die "下载的 InstallNET.sh 不是有效的脚本。"
  chmod 700 "$INSTALLNET"
  ok "InstallNET.sh 已下载"
}

start_reinstall() {
  local -a args=()
  if [[ "$NET_MODE" == static ]]; then
    args=(--ip-addr "$MAINIP" --ip-gate "$GATEWAYIP" --ip-mask "$NETMASK")
  fi
  step "开始重装"
  # ${args[@]+...}：CentOS 7 的 bash 4.2 在 set -u 下展开空数组会报错
  info "执行：bash ${INSTALLNET} ${args[*]+${args[*]} }-dd ${IMAGE_URL}"
  exec bash "$INSTALLNET" ${args[@]+"${args[@]}"} -dd "$IMAGE_URL"
}

main() {
  printf '%b\n' "${BOLD}"
  echo "=============================================================="
  echo "   DD 重装 Windows"
  echo "=============================================================="
  printf '%b\n' "${NC}"
  echo "共 2 项设置，按回车使用默认值。确认配置摘要之前不会修改系统。"
  collect_network
  collect_image
  print_plan
  ask_yn "开始重装？" N || { info "已取消，系统未修改。"; exit 0; }
  download_installnet
  start_reinstall
}

trap 'on_error "$LINENO" "$BASH_COMMAND"' ERR
trap on_interrupt INT TERM

if [[ "${DEPLOY_LIB:-0}" != 1 ]]; then
  require_root_tty
  main
fi
