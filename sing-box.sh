#!/usr/bin/env bash
# =============================================================================
# sing-box one-click installer -- independent reimplementation
# -----------------------------------------------------------------------------
# This file was written from scratch. It is NOT a copy of any other
# installer script. It implements a similar user-visible workflow
# (language choice, protocol selection, install / manage / uninstall)
# because that workflow is what users expect from a sing-box helper,
# but every function, variable name, control flow and message in this
# file is original work by the author of this repository.
#
# License: MIT (see LICENSE in the same repository).
# Upstream sing-box itself is a separate project (SagerNet/sing-box,
# licensed under GPL-3.0). This installer only downloads its official
# release binary; it does not bundle sing-box source code.
#
# Usage:
#   bash <(wget -qO- https://raw.githubusercontent.com/<user>/sing-box/main/sing-box.sh)
#   bash sing-box.sh            # interactive menu
#   cj                          # shortcut created on first run
#   bash sing-box.sh -n         # show node links
#   bash sing-box.sh -s         # toggle sing-box service
#   bash sing-box.sh -u         # uninstall
#   bash sing-box.sh --help     # show all options
#
# Supported systems: Debian, Ubuntu, CentOS / RHEL, Alpine, Armbian,
# Fedora, Arch Linux (x86_64 and aarch64).
# =============================================================================

# ---------------------------------------------------------------------------
# 1. Metadata and global defaults
# ---------------------------------------------------------------------------
MY_VERSION="v1.0.52 (2026.12.31)"
MY_NAME="sing-box installer (independent build)"
# The URL this installer is downloaded from. `cj` re-fetches the
# installer from here when the script was run via a one-liner, because
# a one-liner's script comes through a pipe that cannot be copied back
# (see create_shortcut). Set SB_INSTALLER_URL in the environment to
# override it, e.g. for a local test server.
INSTALLER_URL="https://raw.githubusercontent.com/caoj8898-tech/jiaoben/main/sing-box.sh"
# Default sing-box release to install when the GitHub API is unreachable.
# The installer normally queries the GitHub API for the newest release.
FALLBACK_SB_VERSION="1.14.4"
# Where everything lives on the server.
SB_HOME="/etc/sing-box"
# v1.0.30: atomic upgrade backups — one rollback per component,
# kept here after a successful upgrade (never deleted silently),
# so a manual rollback is always possible.
SB_BACKUP_DIR="${SB_HOME}/backup"
SB_CONF_DIR="${SB_HOME}/conf"
SB_BIN="${SB_HOME}/sing-box"
SB_JQ="${SB_HOME}/jq"
SB_LIST_FILE="${SB_HOME}/list"
SB_FIREWALL_DIR="${SB_HOME}/firewall"
SB_FIREWALL_PORTS_FILE="${SB_FIREWALL_DIR}/service_ports.list"
# v1.0.24 (H-17): state file recording every firewall rule this
# installer added (single ports and ranges), so sync_firewall can
# purge the previous set before rebuilding and uninstall can clean
# up even if the backend changed. Lines: "port 8080/tcp" or
# "range 20000-21000/udp".
SB_FIREWALL_STATE_FILE="${SB_HOME}/firewall/state"
# v1.0.24 (H-18): ufw before.rules path (SB_UFW_BEFORE_RULES env
# override exists for tests only).
SB_UFW_BEFORE_RULES="${SB_UFW_BEFORE_RULES:-/etc/ufw/before.rules}"
SB_TMP="/tmp/sb-installer"
SB_ARGO_BIN="/usr/local/bin/cloudflared"
SB_ARGO_CONF="${SB_HOME}/argo.json"
SB_ARGO_DAEMON="/usr/local/bin/argo-daemon"
# Working defaults for the install wizard. The user may override them
# interactively or with command line flags.
DEFAULT_START_PORT=8881
PORT_MIN=100
PORT_MAX=65520
HOP_MIN=10000
HOP_MAX=65535
DEFAULT_TLS_HOST="addons.mozilla.org"
DEFAULT_FINGERPRINT="chrome"
DEFAULT_CDN_HOST="cf.3666888.xyz"
# The nineteen protocols, in the exact order shown to the user.
# Display names use the WS abbreviation, as the user requested
# (v1.0.5: WebSocket is written "WS" in user-visible protocol names).
# Shadowsocks is never "SS", and Hysteria2 is never "Hy2". Short tags
# are used only inside file names, JSON tags and the standard
# client-link parameters (type=ws, etc.), which are part of the
# client protocol format and cannot be renamed.
# (CF) after a name means the protocol is routed through Cloudflare
# (CDN / Argo tunnel / nginx reverse proxy).
PROTO_NAMES=(
  "Hysteria2"
  "VLESS + Reality"
  "VLESS + Reality (Vision) / XTLS + Reality"
  "AnyTLS"
  "TUIC"
  "Trojan"
  "Shadowsocks"
  "VLESS + WS + TLS (CF)"
  "Trojan + WS (CF)"
  "VMess + WS + TLS (CF)"
  "Trojan + HTTP (CF)"
  "Shadowsocks 2022 AES-256"
  "VLESS + WS + Reality"
  "VLESS + TCP + TLS (Vision)"
  "Trojan + Reality"
  "Shadowsocks 2022"
  "H2 + Reality"
  "gRPC + Reality"
  "AnyTLS + Reality"
)
# Suffix used after "#" in client links: protocol name, spaces
# replaced with "-", no "(CF)" annotation. WS is the user-required
# abbreviation for WebSocket (v1.0.5).
PROTO_LINK_NAMES=(
  "Hysteria2" "VLESS-Reality" "VLESS-Reality-Vision" "AnyTLS" "TUIC"
  "Trojan" "Shadowsocks" "VLESS-WS-TLS" "Trojan-WS" "VMess-WS-TLS"
  "Trojan-HTTP" "Shadowsocks-2022-AES-256" "VLESS-WS-Reality" "VLESS-TCP-TLS"
  "Trojan-Reality" "Shadowsocks-2022" "H2-Reality" "gRPC-Reality"
  "AnyTLS-Reality"
)
PROTO_TAGS=(
  "hysteria2" "vless-reality" "xtls-reality" "anytls" "tuic" "trojan"
  "shadowsocks" "vless-ws-tls" "trojan-ws-tls" "vmess-ws-tls" "trojan-http"
  "ss2022-256" "vless-ws-reality" "vless-tls" "trojan-reality" "ss2022"
  "h2-reality" "grpc-reality" "anytls-reality"
)
# 1 = routed through Cloudflare (CDN / Argo / nginx), 0 = direct.
PROTO_CF=(0 0 0 0 0 0 0 1 1 1 1 0 0 0 0 0 0 0 0)
# Letters shown in the protocol picker: a = all, then b..t.
PROTO_LETTERS=(a b c d e f g h i j k l m n o p q r s t)
# CDN / preferred-address candidates offered for WebSocket nodes.
CDN_CANDIDATES=(
  "skk.moe" "ip.sb" "time.is" "bestcf.top"
  "cdn.2020111.xyz" "cf.090227.xyz"
  "cf.xreak.top" "cf.3666888.xyz" "cfsaas.080112.xyz" "cf.92555.xyz"
  "xn--b6gac.eu.org" "cfvip.cf.3666888.xyz" "fn.130519.xyz"
)
# GitHub mirrors used only when the direct download is slow or blocked.
GH_MIRRORS=(
  "https://ghproxy.lvedong.eu.org/"
  "https://accel.cloudflare.nyc.mn/"
)
# Runtime state, filled in as the script runs.
LANG_CODE="E"          # E = English, C = Simplified Chinese
SYS_ID=""              # debian | ubuntu | centos | alpine | armbian | fedora | arch
SYS_PRETTY=""          # human readable OS name
SYS_MAJOR=0
ARCH_RAW=""            # uname -m
ARCH_SB=""             # amd64 | arm64
ARCH_JQ=""             # amd64 | arm64
IS_INSTALLED=0
SB_RUNNING=""          # running | stopped | not-installed
RUN_COUNT=""           # cumulative interactive menu runs (v1.0.15)
ARGO_RUNNING=""
NGINX_RUNNING=""
SB_VERSION_INSTALLED=""
ARGO_VERSION_INSTALLED=""
NGINX_VERSION_INSTALLED=""
WAN4="" WAN6="" COUNTRY4="" COUNTRY6="" ASN4="" ASN6=""
WARP4="" WARP6=""
VIRT_KIND=""
# Wizard answers (empty = ask the user, or fall back to a default).
WIZ_PROTOCOLS=""       # e.g. "b c d" or "a"
WIZ_START_PORT=""
WIZ_SERVER_ADDR=""
WIZ_UUID=""
WIZ_NODE_NAME=""
WIZ_SERVER_NAME=""   # v1.0.43: server name for the subscription profile (DD / CC / Oracle); empty = no # fragment (old behaviour)
WIZ_EXIT_FLAG=""     # v1.0.47: exit-country flag emoji prefixed to CF node names on export; v1.0.49: empty = auto-detect from exit IP and save, "off" = disabled, flag = manual/detected (never overwritten)
WIZ_CDN=""
WIZ_SUBSCRIBE=""       # yes | no | dynamic
WIZ_ARGO=""            # yes | no
WIZ_ARGO_AUTH=""
WIZ_ARGO_DOMAIN=""
WIZ_NGINX_PORT=""
WIZ_HY2_HOP=""         # e.g. "20000:21000"
WIZ_HY2_REALM=""       # yes | no
WIZ_HY2_IGNORE="false" # Hysteria2 ignore_client_bandwidth (BBR CC) flag
WIZ_HY2_UP=""          # Hysteria2 upload bandwidth, Mbps (default 200)
WIZ_HY2_DOWN=""        # Hysteria2 download bandwidth, Mbps (default 1000)
# v1.0.20: TCP brutal availability, computed by check_brutal() at
# config-write time (brutal only when the kernel module is loaded).
# "true" / "false", used as a JSON boolean.
IS_BRUTAL=false
WIZ_BIND_IFACE=""
WIZ_REALITY_PRIV=""
WIZ_FINGERPRINT=""
WIZ_SNI=""
FAST_INSTALL=0
QUIET_INSTALL=0
CONFIG_FILE=""
INPUT_ERRORS=0
MAX_INPUT_ERRORS=5
# Per-protocol ports, filled by assign_ports().
declare -a PORT_FOR=()
declare -a UUID_FOR=()
# Reality key pair, generated once per install.
REALITY_PRIV_KEY=""
REALITY_PUB_KEY=""
# Hysteria2 password (shared secret).
HY2_SECRET=""
# Shadowsocks / trojan passwords.
SS_PASSWORD=""
SS256_PASSWORD=""    # Shadowsocks 2022 AES-256 (32-byte key, base64)
SS2022_PASSWORD=""   # Shadowsocks 2022 (16-byte key, base64)
# v1.0.40: Shadowsocks 2022 multi-user uses identity PSK (iPSK):
# the client password is "main:user" (the server's main password,
# then this user's password). *_MAIN always holds the ADMIN's main
# password; SS_* holds the current user's password (the admin's own,
# or a customer's while building their links).
SS_MAIN=""
SS256_MAIN=""
SS2022_MAIN=""
TROJAN_PASSWORD=""
TUIC_PASSWORD=""

export DEBIAN_FRONTEND=noninteractive

# ---------------------------------------------------------------------------
# 2. Small helpers: cleanup, colours, logging
# ---------------------------------------------------------------------------
cleanup_tmp() {
  rm -rf "$SB_TMP"
}
trap cleanup_tmp EXIT
trap 'cleanup_tmp; printf "\n"; exit 1' INT QUIT TERM
mkdir -p "$SB_TMP"

# Colour helpers. Keep them tiny; the menu uses them everywhere.
c_red()    { printf '\033[31m\033[01m%s\033[0m\n' "$*"; }
c_green()  { printf '\033[32m\033[01m%s\033[0m\n' "$*"; }
c_yellow() { printf '\033[33m\033[01m%s\033[0m\n' "$*"; }
c_blue()   { printf '\033[34m\033[01m%s\033[0m\n' "$*"; }
c_bold()   { printf '\033[01m%s\033[0m\n' "$*"; }
msg_ok()   { c_green "$*"; }
msg_warn() { c_yellow "$*"; }
msg_err()  { c_red "$*"; }
msg_info() { c_blue "$*"; }
die() { msg_err "$*"; exit 1; }

# Count a failed input. After MAX_INPUT_ERRORS failures the script stops
# instead of looping forever on a broken terminal or a bot.
note_bad_input() {
  INPUT_ERRORS=$((INPUT_ERRORS + 1))
  if [ "$INPUT_ERRORS" -ge "$MAX_INPUT_ERRORS" ]; then
    msg_err "$(tr_text too_many_errors)"
    exit 1
  fi
}
reset_bad_input() { INPUT_ERRORS=0; }

# Read one line from the user. First argument is the prompt (already
# translated), second is the variable name to store the answer in.
# Returns 0 on success.
ask_line() {
  local prompt="$1" var="$2" answer=""
  printf '%s ' "$prompt"
  IFS= read -r answer || answer=""
  printf -v "$var" '%s' "$answer"
}

# Like ask_line, but the option-selection prompt ("请选择：")
# is printed in bold green (v1.0.15). Used for every "choose an option"
# prompt in the menus; value prompts (SNI, node name, ...) stay plain.
ask_choice() {
  local var="$1" answer=""
  printf '\033[32m\033[01m%s\033[0m ' "$(tr_text choose_option)"
  IFS= read -r answer || answer=""
  printf -v "$var" '%s' "$answer"
}

# Like ask_choice, but with a caller-supplied prompt printed in bold
# green (v1.0.16). Used for selection/confirm prompts inside submenus
# whose text is not the generic "请选择：" (protocol letters,
# remove/add/confirm, upgrade yes/no, ...). Value prompts (SNI,
# node name, token, ...) stay plain ask_line.
ask_prompt() {
  local prompt="$1" var="$2" answer=""
  printf '\033[32m\033[01m%s\033[0m ' "$prompt"
  IFS= read -r answer || answer=""
  printf -v "$var" '%s' "$answer"
}

# Yes / no helper: returns 0 for yes, 1 for no. Default is given by $2
# ("y" or "n"). Accepts y/yes/n/no in either case, plus an empty answer.
ask_yes_no() {
  local prompt="$1" def="${2:-n}" ans=""
  while true; do
    if [ "$def" = "y" ]; then
      ask_prompt "${prompt} [Y/n]:" ans
      ans="${ans:-y}"
    else
      ask_prompt "${prompt} [y/N]:" ans
      ans="${ans:-n}"
    fi
    case "${ans,,}" in
      y|yes) return 0 ;;
      n|no)  return 1 ;;
      *) msg_warn "$(tr_text invalid_choice)"; note_bad_input ;;
    esac
  done
}

# ---------------------------------------------------------------------------
# 3. Bilingual messages
# ---------------------------------------------------------------------------
# This is deliberately NOT an indexed E[]/C[] copy of any other script.
# Messages are stored as "english|chinese" pairs in one associative
# array, keyed by a short English slug that describes the meaning.
# Adding a language later only means adding a third field.
declare -A MSG=(
  [too_many_errors]="Too many invalid inputs, exiting.|输入错误次数过多，脚本退出。"
  [invalid_choice]="Invalid choice, please try again.|输入无效，请重新输入。"
  [need_root]="Please run this script as root.|请使用 root 用户运行本脚本。"
  [unsupported_os]="This system is not supported. Supported: Debian, Ubuntu, CentOS, Alpine, Armbian, Fedora, Arch.|当前系统不受支持。支持 Debian、Ubuntu、CentOS、Alpine、Armbian、Fedora、Arch。"
  [os_too_old]="Your system version is too old for this installer.|当前系统版本过低，不支持安装。"
  [unsupported_arch]="Your CPU architecture is not supported.|当前 CPU 架构不受支持。"
  [choose_lang]="Choose language:|请选择语言："
  [lang_en]="1. English (default)"
  [lang_zh]="2. 简体中文"
  [checking_system]="Checking system information...|正在检查系统信息..."
  [installing_deps]="Installing dependencies:|正在安装依赖："
  [deps_ok]="All dependencies are already installed.|所有依赖均已安装，无需额外安装。"
  [downloading_sb]="Downloading sing-box, please wait...|正在下载 sing-box，请稍候..."
  [download_failed]="Download failed. Please check your network and try again.|下载失败，请检查网络后重试。"
  [core_auto_install]="Sing-box core not found. Auto-installing the core only (no protocols will be installed)...|检测到 sing-box 主程序缺失，正在自动补装主程序（不安装协议）..."
  [core_auto_ok]="Sing-box core installed.|sing-box 主程序补装成功。"
  [core_auto_failed]="Failed to auto-install the sing-box core. Please install it from the menu and try again.|sing-box 主程序自动补装失败，请从菜单安装后重试。"
  [argo_auto_failed]="Failed to auto-install cloudflared (Argo). You can still use the menu; Argo will be installed when needed.|cloudflared（Argo）自动补装失败，菜单仍可使用，需要时再装 Argo。"
  [xray_auto_install]="Xray not found. Auto-installing Xray for ArgoX (BOSS J itself runs on sing-box and does not need Xray)...|检测到未安装 Xray，正在自动安装（供 ArgoX 使用，BOSS J 自身不需要 Xray）..."
  [xray_auto_ok]="Xray installed and running.|Xray 安装完成，已启动。"
  [xray_auto_no_config]="Xray installed, but no ArgoX config (inbound.json/outbound.json) was found, so Xray is not started yet. Configure it in the ArgoX menu, then start Xray there.|Xray 已安装，但未找到 ArgoX 配置（inbound.json/outbound.json），暂未启动。请在 ArgoX 菜单里配置后开启 Xray。"
  # v1.0.30: native component upgrades (menus 11/12/13) — atomic,
  # with the old binary kept in ${SB_HOME}/backup/ for rollback.
  [already_latest]="%s is already the latest version (%s).|%s 已是最新版本（%s）。"
  [upgraded_kept_backup]="%s upgraded: %s -> %s (backup kept at %s).|%s 已升级：%s -> %s（备份保留在 %s）。"
  [dl_failed_keep]="Download failed for %s; keeping the current version (%s).|%s 下载失败，保留当前版本（%s）。"
  [verify_failed_keep]="Downloaded %s failed verification; keeping the current version (%s).|下载的 %s 校验失败，保留当前版本（%s）。"
  [rollback_to]="New %s failed to run; rolled back to %s.|新版 %s 无法运行，已回滚到 %s。"
  [backup_failed_abort]="Could not back up the current %s; aborting the upgrade.|无法备份当前 %s，已中止升级。"
  [brutal_installed]="TCP Brutal %s installed and loaded.|TCP Brutal %s 已安装并加载。"
  [brutal_already]="TCP Brutal %s is already installed and loaded.|TCP Brutal %s 已安装并加载。"
  [brutal_failed]="TCP Brutal install failed; the previous setup was kept.|TCP Brutal 安装失败，已保留原有配置。"
  [brutal_no_headers]="linux-headers for the running kernel are missing; the DKMS module cannot be built.|当前内核的 linux-headers 缺失，无法编译 DKMS 模块。"
  [brutal_no_version]="Could not determine the latest TCP Brutal version; check the network and retry.|无法获取 TCP Brutal 最新版本，请检查网络后重试。"
  [brutal_menu_title]="TCP Brutal management|TCP Brutal 管理"
  [brutal_menu_install]="Install TCP Brutal|安装 TCP Brutal"
  [brutal_menu_uninstall]="Uninstall TCP Brutal|卸载 TCP Brutal"
  [back_main]="Back to main menu|返回主菜单"
  [brutal_status_installed]="TCP Brutal %s is installed but not loaded.|TCP Brutal %s 已安装，未加载。"
  [brutal_status_none]="TCP Brutal is not installed.|TCP Brutal 未安装。"
  [brutal_not_installed]="TCP Brutal is not installed; nothing to uninstall.|TCP Brutal 未安装，无需卸载。"
  [brutal_uninstall_confirm]="Uninstall TCP Brutal? This removes the kernel module, the DKMS record and brutalctl.|确定要卸载 TCP Brutal 吗？这会移除内核模块、DKMS 记录和 brutalctl。"
  [brutal_uninstalled]="TCP Brutal uninstalled.|TCP Brutal 已卸载。"
  [brutal_uninstall_aborted]="Uninstall aborted; TCP Brutal was kept.|已取消卸载，TCP Brutal 保留。"
  [brutal_uninstall_failed]="TCP Brutal uninstall failed; the previous setup was kept.|TCP Brutal 卸载失败，已保留原有配置。"
  [xray_auto_failed]="Failed to auto-install Xray. This does not affect BOSS J; you can install Xray from the ArgoX menu later.|Xray 自动安装失败（不影响 BOSS J 使用），可稍后在 ArgoX 菜单中手动安装。"
  [heal_started]="Auto-started a stopped service:|已自动启动停止的服务："
  [heal_failed]="Failed to auto-start a service; the menu still works:|自动启动服务失败，菜单仍可使用："
  [heal_cloudflared_link]="Found cloudflared outside the standard path; linked it so the version shows correctly:|在非标准路径找到 cloudflared，已建立链接以便正常显示版本："
  [install_done]="sing-box has been installed successfully.|sing-box 安装成功。"
  [uninstall_done]="sing-box has been completely removed.|sing-box 已彻底卸载。"
  [not_installed]="sing-box is not installed yet.|sing-box 尚未安装。"
  [no_protocols_yet]="No protocols installed yet. Add some from menu 8 (Add / remove protocols).|暂无协议，请从菜单 8 增加 / 删除协议里添加。"
  [sb_start_failed]="Sing-box failed to start after saving. Check 'systemctl status sing-box' and the config.|sing-box 服务保存后启动失败，请用 systemctl status sing-box 检查服务和配置。"
  [sub_not_running]="Subscription is not running: nginx is stopped, so the subscription link above will not open. Enable subscription from menu 5 or re-run menu 8.|订阅未启动：nginx 未运行，上面这个订阅链接打不开。请从菜单 5 开启订阅，或重新跑一次菜单 8。"
  [sub_auto_failed]="Failed to enable the subscription (nginx). Node links are saved, but the subscription link will not open until nginx starts.|订阅（nginx）自动启用失败。节点链接已保存，但订阅链接在 nginx 启动前打不开。"
  [nginx_port_busy]="The subscription port is already used by another program (not nginx). Stop that program or change the subscription port, then try again.|订阅端口已被其他程序（不是 nginx）占用。请停掉那个程序或换个订阅端口，再试一次。"
  [nginx_reloaded]="nginx reloaded with the new config; the old nginx process was already listening, so no new master was started.|nginx 已用新配置重载；旧 nginx 进程已在监听，不再另起新进程。"
  [argo_none]="3. No Argo tunnel (CF nodes may not connect)|3. 不启用 Argo（CF 节点可能不通）"
  [argo_ask_cf]="CF protocols are selected. Their inbounds listen on 127.0.0.1 behind nginx, so they can only be reached through an Argo tunnel (or a CDN domain). Choose an Argo tunnel:|已选择走 CF 的协议，它们的入站只监听在 127.0.0.1 上，要靠 Argo 隧道（或 CDN 域名）才能从外面访问，请选择 Argo 隧道："
  [argo_ask_auto]="CF protocols are installed but no Argo tunnel is configured, so the CF nodes and the subscription cannot be reached. Choose the Argo tunnel type (press Enter to use the default, 1 = try tunnel):|已安装 CF 协议，但未配置 Argo 隧道，CF 节点和订阅都访问不了。请选择 Argo 隧道类型（直接回车默认选 1 临时隧道）："
  [argo_try_wait]="Starting the temporary tunnel, waiting for its domain...|正在启动临时隧道，等待分配域名..."
  [argo_try_ok]="Temporary tunnel is up.|临时隧道已开通。"
  [argo_started]="Argo tunnel started.|Argo 隧道已启动。"
  [argo_try_failed]="Temporary tunnel started but no domain was found. Check 'systemctl status argo' and '/var/log/argo.log'. CF nodes will use the CDN domain for now.|临时隧道已启动但没拿到域名，请检查 systemctl status argo 和 /var/log/argo.log。CF 节点暂时仍用 CDN 域名。"
  [argo_start_failed]="Failed to start the Argo tunnel. Check 'systemctl status argo'.|Argo 隧道启动失败，请检查 systemctl status argo。"
  [argo_no_cf_warn]="Argo is not enabled. CF nodes need an Argo tunnel or a CDN domain to be reachable.|未启用 Argo，CF 节点需要 Argo 隧道或 CDN 域名才能访问。"
  [argo_domain_is]="Argo tunnel domain:|Argo 隧道域名："
  [service_started]="Service started.|服务已启动。"
  [service_stopped]="Service stopped.|服务已停止。"
  [service_failed]="Service operation failed.|服务操作失败。"
  [choose_option]="Choose an option:|请选择："
  [option_out_of_range]="Please enter a number in the range shown.|请输入菜单中显示的数字范围。"
  [press_enter]="Press Enter to continue...|按回车键继续..."
  [script_version]="Script version|脚本版本"
  [script_update_available]="New version %s is available but not installed yet. Use option 13 to update.|已有新版本 %s 未安装，选 13 升级。"
  [new_features]="What's new|功能新增"
  [system_info]="System information|系统信息"
  [os_label]="Operating system|当前操作系统"
  [kernel_label]="Kernel|内核"
  [arch_label]="Architecture|处理器架构"
  [virt_label]="Virtualization|虚拟化"
  [view_nodes]="View node links|查看节点信息"
  [close_sb]="Close Sing-box|关闭 Sing-box"
  [open_sb]="Open Sing-box|开启 Sing-box"
  [close_argo]="Close Argo|关闭 Argo"
  [open_argo]="Open Argo|开启 Argo"
  [toggle_sb]="Toggle sing-box service|开/关 sing-box"
  [toggle_argo]="Toggle Argo tunnel|开/关 Argo"
  [change_argo]="Change Argo tunnel|更换 Argo 隧道"
  [change_config]="Modify node configuration|修改节点配置"
  [check_update]="Sync Sing-box and Argo to the latest version|同步 Sing-box 和 Argo 至最新版本"
  [update_script]="Upgrade script to the latest version|升级脚本至最新版本"
  [test_try_tunnel]="Test tunnel status|隧道运行状况测试"
  [try_tunnel_not_enabled]="Argo is not enabled, no tunnel to test.|Argo 未开启，没有隧道可测。"
  [try_tunnel_alive_try]="Temporary tunnel is working (%s)|临时隧道正常（%s）"
  [try_tunnel_alive_fixed]="Fixed tunnel is working (%s)|固定隧道正常（%s）"
  [try_tunnel_dead_try]="Temporary tunnel is down (%s)|临时隧道失效（%s）"
  [try_tunnel_dead_fixed]="Fixed tunnel is down (%s)|固定隧道失效（%s）"
  [try_tunnel_log_dead]="Argo log shows: Tunnel not found|Argo 日志显示：Tunnel not found"
  [try_tunnel_goto_menu5]="Go to menu 5 to reconfigure the Argo tunnel.|请到菜单 5 重新配置 Argo 隧道。"
  [restore_prev_version]="Restore previous version|恢复上个版本"
  [restore_no_backup]="No previous version available to restore.|没有可恢复的上一个版本。"
  [restore_confirm]="Restore to %s? The current script will be replaced.|确认恢复到 %s 吗？当前脚本将被替换。"
  [restore_running]="Restoring to %s ...|正在恢复到 %s……"
  [restore_done]="Restored to %s.|已恢复到 %s。"
  [restore_failed]="Restore failed; the current version is kept.|恢复失败，已保留当前版本。"
  [customer_menu]="Customer node management|客户节点管理"
  [cust_modify_nodes]="Modify customer nodes|修改客户节点"
  [cust_pick_protos]="Choose the nodes for this customer (all 19 protocols):|请选择给这个客户的节点（全部 19 种协议）："
  [cust_pick_protos_hint]="Enter numbers separated by spaces; Enter = all|输入编号，多个用空格分开，直接回车 = 全部"
  [cust_current_protos]="Current nodes for customer %s:|客户 %s 现在的节点："
  [cust_remove_prompt]="Which ones to remove? Enter numbers separated by spaces, or 'all' to remove all; Enter = remove none|要删掉哪几个？输入编号，多个用空格分开，或输入 all 删除全部，直接回车 = 一个不删"
  [cust_addable_protos]="Nodes that can be added (not yet assigned):|可加的节点（他现在没有的）:"
  [cust_not_installed]=" (not installed)|（未安装）"
  [cust_newly_installed]=" (newly installed)|（新装）"
  [cust_install_failed]="Failed to install the new protocol(s); the customer was not changed.|新协议安装失败，客户未做任何修改。"
  [cust_add_prompt]="Which ones to add? Enter numbers separated by spaces, or 'all' to add all; Enter = add none|要加上哪几个？输入编号，多个用空格分开，或输入 all 全部加上，直接回车 = 一个不加"
  [cust_no_addable]="No more nodes to add.|没有可加的节点了。"
  [cust_confirm_modify]="Confirm modifying customer %s's nodes?|确认修改客户 %s 的节点吗？"
  [cust_modify_remove]="Remove:|删除："
  [cust_modify_add]="Add:|增加："
  [cust_modify_final]="After change:|修改后："
  [cust_modify_done]="Customer %s's nodes updated.|客户 %s 的节点已更新。"
  [cust_no_change]="No change; nothing was modified.|没有改动。"
  [cust_invalid_numbers]="Invalid input; enter numbers from the list.|输入无效，请输入列表中的编号。"
  [cust_modify_cancel]="Modification cancelled.|已取消修改。"
  [cust_confirm_prompt]="Enter y to confirm, any other key to cancel|输入 y 确认，其他任意键取消"
  [script_up_to_date]="Script is already the latest version.|脚本已是最新版本。"
  [script_updated]="Script updated to %s. Config and subscriptions regenerated with the new version.|脚本已更新到 %s，配置和订阅已用新版重新生成。"
  [script_updated_no_state]="Script updated to %s. There was no installed configuration to regenerate.|脚本已更新到 %s，当前没有已安装的配置需要重新生成。"
  [script_backup_failed]="Failed to back up the current script. The upgrade was not performed.|备份当前脚本失败，未执行升级。"
  [script_verify_failed]="Downloaded script failed verification. The current script was not changed.|下载的脚本校验失败，当前脚本未改动。"
  [script_sha_missing]="Published checksum file (sing-box.sha256) not found in the repo; continuing without SHA256 verification. Upload sing-box.sha256 from the release zip next to sing-box.sh to enable it.|未在仓库中找到已发布的校验文件（sing-box.sha256），本次跳过 SHA256 校验。请把发布包里的 sing-box.sha256 上传到仓库 sing-box.sh 同一目录以启用校验。"
  [script_sha_mismatch]="SHA256 mismatch: the downloaded script does not match the published checksum; upgrade refused.|SHA256 不匹配：下载的脚本与已发布的校验值不一致，已拒绝升级。"
  [bin_digest_mismatch]="SHA256 mismatch for %s; refusing to install it.|%s 的 SHA256 不匹配，已拒绝安装。"
  [bin_digest_unavailable]="Could not fetch the published checksum for %s; continuing without verification.|无法获取 %s 的已发布校验值，本次跳过校验继续安装。"
  [regen_step_failed]="Regeneration failed at step: %s|重新生成失败，步骤：%s"
  [regen_rolled_back]="The upgrade was rolled back and the old script is still installed.|本次升级已回滚，当前仍是旧版脚本。"
  [sb_latest_check_failed]="Could not check the latest sing-box version; keeping the installed one.|无法检查 sing-box 最新版本，保留已安装的版本。"
  [sb_latest_fallback]="Could not reach GitHub for the latest sing-box version; installing fallback version %s.|无法从 GitHub 获取 sing-box 最新版本，使用备用版本 %s 继续安装。"
  [sb_backup_failed]="Failed to back up the current sing-box binary. The update was not performed.|备份当前 sing-box 二进制失败，未执行更新。"
  [sb_update_failed]="sing-box update failed; the previous version was restored and the service was restarted.|sing-box 更新失败，已恢复旧版并重启服务。"
  [argo_backup_failed]="Failed to back up the current Argo binary. The update was not performed.|备份当前 Argo 二进制失败，未执行更新。"
  [argo_verify_failed]="Downloaded Argo binary failed verification; the running service was not touched.|下载的 Argo 二进制校验失败，未动正在运行的服务。"
  [argo_update_failed]="Argo update failed; the previous version was restored and the service was restarted.|Argo 更新失败，已恢复旧版并重启服务。"
  [script_replace_failed]="Failed to replace the installed script. The current script was not changed.|替换已安装脚本失败，当前脚本未改动。"
  [script_downgrade_refused]="Refusing to downgrade the script from %s to %s.|拒绝降级：当前脚本为 %s，不会降级到 %s。"
  [installed_newer_warn]="Installed script version %s is newer than the running version %s. The running copy is older; use option 13 to update.|已安装脚本版本 %s 比当前运行的版本 %s 更新，当前运行的是旧版，请用 13 升级。"
  [installed_ver_unknown]="Could not read the installed script version; showing the running version %s instead.|无法读取已安装脚本版本，显示当前运行版本 %s。"
  [config_rebuild_failed]="The rebuilt configuration still fails validation; the previous configuration was restored.|重建后的配置仍未通过校验，已恢复旧配置。"
  [verify_services_failed]="Service verification failed after the upgrade; please check the services manually.|升级后服务自检失败，请手动检查服务状态。"
  [speed_test]="Network speed test|网络测速"
  [kernel_bbr]="Upgrade kernel, install BBR, DD script|升级内核、安装BBR、DD脚本"
  [change_protocols]="Add / remove protocols|增加 / 删除协议"
  [installed_protocols]="Installed protocols.|已安装的协议"
  [uninstalled_protocols]="Uninstalled protocols.|未安装的协议"
  [remove_protocols_prompt]="Please select the protocols to be removed (type 'all' to remove all installed protocols, multiple selections possible. Press Enter to skip):|请选择需要删除的协议（输入 all 删除全部已安装协议，也可以多选，回车跳过）："
  [add_protocols_prompt]="Please select the protocols to be added (type 'all' to add all uninstalled protocols, multiple choices possible. Press Enter to skip):|请选择需要增加的协议（输入 all 一键安装全部未安装协议，也可以多选，回车跳过）："
  [confirm_reinstall]="Confirm all protocols for reloading.|确认重装的所有协议"
  [keep_protocols]="Keep protocols|保留协议"
  [add_protocols_label]="Add protocols|新增协议"
  [confirm_continue]="Press [n] if there is an error, other keys to continue:|如有错误请按 [n]，其他键继续："
  [selected_order]="The order of the selected protocols and ports is as follows:|选择的协议及端口次序如下："
  [uninstall]="Uninstall|卸载"
  [argo_tool]="Upgrade ArgoX components (argo + xray)|升级 ArgoX 组件 (argo + xray)"
  [subscribe_tool]="Upgrade sba components (argo + sing-box)|升级 sba 组件 (argo + sing-box)"
  [hy2_tool]="TCP Brutal management|TCP Brutal 管理"
  [exit_menu]="Exit|退出"
  [fast_install]="Quick install (all protocols)|一键快速安装（全部协议）"
  [install_with_sub_argo]="Install + subscription + Argo|安装 + 订阅 + Argo"
  [install_with_argo]="Install + Argo|安装 + Argo"
  [install_with_sub]="Install + subscription|安装 + 订阅"
  [custom_install]="Custom install|自定义安装"
  [select_protocols]="Select protocols to install (a = all, e.g. b c, or a):|请选择要安装的协议（a = 全部，例如输入 b c，也可以只输入 a）："
  [enter_start_port]="Enter the starting port|请输入起始端口"
  [port_range_hint]="Port must be between 100 and 65520, and the following consecutive ports must be free|端口须在 100-65520 之间，且以下连续端口必须空闲"
  [enter_server]="Enter server address, IP or domain|请输入服务器地址（IP 或域名）"
  [enter_uuid]="Enter UUID (leave empty for a random one)|请输入 UUID（留空则随机生成）"
  [uuid_bad]="UUID must be 36 characters long, please re-enter|UUID 须为 36 位字符，请重新输入"
  [server_name_bad]="Server name is invalid (max 20 characters; no #, ?, / or spaces or control characters)|服务器名称无效（最多 20 个字符，不能包含 # ? / |、空格或控制字符）"
  [enter_node_name]="Enter node name|请输入节点名称"
  [enter_server_name]="Enter server name (e.g. DD, CC, Oracle; Enter keeps current, single space clears)|请输入服务器名称（如 DD、CC、Oracle；直接回车保持不变，单个空格清除）"
  [enter_server_name_wizard]="Enter server name (required, e.g. DD, CC, Oracle)|请输入服务器名称（必填，如 DD、CC、Oracle）"
  [enter_exit_flag]="CF exit flag is auto-detected from the exit IP; to correct it type a country code (GB, US, JP) or country name, auto to re-detect, off to disable; Enter keeps current|CF 节点出口国旗按出口 IP 自动检测；不对就输入国家代码（如 GB、US、JP）或国家名（如 英国、美国、日本）修正，auto 重新检测，off 关闭；直接回车保持不变"
  [exit_flag_saved_code]="Exit flag saved for country %s|已保存 %s 的国旗"
  [exit_flag_bad]="Not recognized: type a country code (GB, US, JP), a country name, auto, or off.|没认出来：请输入国家代码（如 GB、US、JP）、国家名（如 英国）、auto 或 off。"
  [exit_flag_detecting]="Detecting exit country...|正在检测出口国家……"
  [exit_flag_detected]="Detected exit IP %s, country %s, flag %s|检测到出口 IP %s，国家 %s，国旗 %s"
  [exit_flag_detect_failed]="Detection failed (no geo source reachable); paste a flag emoji manually instead.|自动检测失败（查不到出口国家），请手动粘贴国旗 Emoji。"
  [exit_flag_value_auto]="auto-detect|自动检测"
  [exit_flag_value_off]="off|关闭"
  [enter_cdn]="Enter preferred address / CDN domain|请输入优选地址 / CDN 域名"
  [choose_fingerprint]="Choose client fingerprint|请选择客户端指纹"
  [enter_reality_priv]="Enter Reality private key (leave empty to generate one)|请输入 Reality 私钥（留空则自动生成）"
  [choose_hy2_realm]="Use Realm for Hysteria2?|Hysteria2 是否使用 Realm？"
  [choose_hopping]="Use port hopping for Hysteria2?|Hysteria2 是否使用端口跳跃？"
  [enter_hop_range]="Enter Hysteria2 port hopping range, e.g. 20000:21000 (Enter to skip, no port hopping)|请输入 Hysteria2 端口跳跃范围，例如 20000:21000（直接回车跳过，不用端口跳跃）"
  [enter_hy2_bandwidth]="Enter Hysteria2 bandwidth in Mbps, upload/download, e.g. 200/1000 (Enter for the default 200/1000)|请输入 Hysteria2 带宽（Mbps，上行/下行，例如 200/1000，直接回车用默认 200/1000）"
  [hop_explain]="Port hopping: some carriers throttle or block a single UDP port. Port hopping spreads Hysteria2 traffic over a range of UDP ports so one blocked port does not stop the node. Use about 1000 ports (for example 20000:21000). On a NAT VPS only 20-30 ports may be open; hopping ports that are not open will make the node unreachable, so be careful. Leave it empty to turn port hopping off (default).|端口跳跃说明：有些运营商会限速或阻断单个 UDP 端口。端口跳跃把 Hysteria2 的流量分散到一段 UDP 端口上，一个端口被封也不会导致节点全断。推荐用 1000 个左右的端口（例如 20000:21000）。NAT 小鸡能用的端口一般只有 20-30 个，填了没开放的端口会导致节点不通，请慎用。直接回车表示不开启端口跳跃（默认）。"
  [argo_guide]="How to get Argo credentials (Cloudflare): 1. Open https://dash.cloudflare.com/ , go to Zero Trust > Networks > Connectors, create a tunnel and choose Cloudflared; the token is shown there. 2. Or get a JSON credential from a tunnel you already created. 3. Or use a Cloudflare API token: https://dash.cloudflare.com/profile/api-tokens > Create Token > Create Custom Token, and grant these permissions: Account > Cloudflare One Connector: Cloudflared > Edit, and Zone > DNS > Edit; Account Resources: Include > your account; Zone Resources: Include > Specific zone > your domain. Without these permissions the API call will fail.|获取 Argo 凭证的方法（Cloudflare）：1. 打开 https://dash.cloudflare.com/ ，进入 Zero Trust > 网络 > 连接器，创建隧道并选择 Cloudflared，Token 就显示在那里。2. 或者用已建隧道的 JSON 凭证。3. 或者用 Cloudflare API 令牌：https://dash.cloudflare.com/profile/api-tokens > 创建令牌 > 创建自定义令牌，授予以下权限：帐户 > Cloudflare One 连接器：Cloudflared > 编辑，以及区域 > DNS > 编辑；帐户资源：包括 > 你的账户；区域资源：包括 > 特定区域 > 你的域名。权限不够时 API 调用会失败。"
  [enter_nginx_port]="Enter the nginx subscription port|请输入 nginx 订阅端口"
  [choose_argo_type]="Choose Argo tunnel type|请选择 Argo 隧道类型"
  [enter_argo_auth]="Enter Argo Token, JSON, or Cloudflare API credentials|请输入 Argo Token、JSON 或 Cloudflare API 信息"
  [enter_domain]="Enter domain for the tunnel|请输入隧道域名"
  [config_saved]="Configuration saved.|配置已保存。"
  [config_check_ok]="Configuration check passed.|配置校验通过。"
  [config_check_bad]="Configuration check failed, please check the JSON files.|配置校验失败，请检查 JSON 文件。"
  [restarting]="Restarting services...|正在重启服务..."
  [updating]="Checking for updates...|正在检查更新..."
  [already_latest]="You are already on the latest version.|当前已是最新版本。"
  [update_available]="A new version is available.|发现新版本。"
  [no_change]="No change made.|未做任何修改。"
  [back]="Back|返回"
  [confirm_uninstall]="This will remove sing-box, its configuration and the cj shortcut. Continue?|将删除 sing-box、配置文件和 cj 快捷命令，确定继续吗？"
  [enter_port]="Enter port|请输入端口"
  [port_in_use]="Port is already in use, please choose another one|端口已被占用，请换一个"
  [port_bad]="Invalid port number|端口号无效"
  [domain_bad]="Invalid domain or IP address|域名或 IP 地址无效"
  [generating_keys]="Generating keys...|正在生成密钥..."
  [fetching_ip]="Detecting public IP address...|正在检测公网 IP..."
  [warp_register]="Registering a free WARP account...|正在注册免费 WARP 账户..."
  [firewall_sync]="Syncing firewall rules...|正在同步防火墙规则..."
  [subscribe_on]="Subscription: enabled|订阅：已开启"
  [subscribe_off]="Subscription: disabled|订阅：已关闭"
  [dynamic_on]="Dynamic subscription: enabled|动态订阅：已开启"
  [dynamic_off]="Dynamic subscription: disabled|动态订阅：已关闭"
  [change_what]="Please select what to modify:|请选择修改项目："
  [cdn_label]="Preferred CDN|优选域名/IP"
  [sni_label]="Reality SNI|Reality SNI"
  [ports_label]="Listen ports|监听端口"
  [node_name_label]="Node name|节点名称"
  [server_name_label]="Server name|服务器名称"
  [exit_flag_label]="CF exit flag|CF 节点出口国旗"
  [uuid_label]="UUID / Password / PSK|UUID / 密码 / PSK"
  [server_label]="Server address|服务器地址"
  [fp_label]="Client Fingerprint|客户端指纹"
  [bind_label]="Bind network interface|指定网络出口"
  [sub_enable]="Enable subscription|开启订阅"
  [sub_disable]="Disable subscription|关闭订阅"
  [dyn_enable]="Enable dynamic subscription|开启动态订阅"
  [dyn_disable]="Disable dynamic subscription|关闭动态订阅"
  [hy2_cc_bbr]="Hysteria2 force clients to use the BBR CC -> the declared up/down, i.e. Hysteria CC|Hysteria2 强制客户端使用 BBR 拥塞控制 -> 声明的 up/down，即 Hysteria CC"
  [hy2_cc_declared]="Hysteria2 the declared up/down, i.e. Hysteria CC (default) -> force clients to use the BBR CC|Hysteria2 声明的 up/down，即 Hysteria CC（默认）-> 强制客户端使用 BBR 拥塞控制"
  [hy2_bw_label]="Hysteria2 bandwidth|Hysteria2 带宽"
  [hy2_hop_label]="Hysteria2 Port Hopping|Hysteria2 端口跳跃"
  [hy2_hop_disabled]="disabled|禁用"
  [realm_close]="Close Realm|关闭 Realm"
  [realm_open]="Open Realm|开启 Realm"
  [xtls_to_mux]="Switch XTLS reality to Multiplex (current: vision)|XTLS reality 切换为多路复用（当前：vision）"
  [xtls_to_vision]="Switch XTLS reality to Vision (current: multiplex)|XTLS reality 切换为 vision（当前：多路复用）"
  [custom_route_label]="Custom warp-ep outbounds rules|自定义 warp-ep 出站路由规则"
  [warp_change]="Change WARP account|更换 WARP 账户"
  [enter_hy2_up]="Please enter Hysteria2 client upload speed in Mbps (e.g. 200)|请输入 Hysteria2 客户端上行速率 Mbps（纯数字，如 200）"
  [enter_hy2_down]="Please enter Hysteria2 client download speed in Mbps (e.g. 1000)|请输入 Hysteria2 客户端下行速率 Mbps（纯数字，如 1000）"
  [positive_int]="Invalid input, please enter a positive integer.|输入无效，请输入正整数。"
  [hop_realm_confirm]="Port hopping is enabled. Enabling Realm will disable port hopping. Continue? [y/N] (default N)|端口跳跃已开启，启用 Realm 将关闭端口跳跃。是否继续？[y/N]（默认 N）"
  [realm_hop_confirm]="Realm is enabled. Enabling port hopping will disable Realm. Continue? [y/N] (default N)|Realm 已开启，启用端口跳跃将关闭 Realm。是否继续？[y/N]（默认 N）"
  [enter_hop_disable]="Enter the port range, e.g. 50000:51000. Leave blank to disable|请输入端口范围，例如 50000:51000，如要禁用请留空"
  [enter_domain_suffix]="Enter domain suffix (comma-separated, e.g. google.com,telegram.org)|输入域名后缀（逗号分隔，如 google.com,telegram.org）"
  [enter_ruleset]="Enter rule_set name (comma-separated, e.g. geosite-google,geosite-telegram)|输入规则集名称（逗号分隔，如 geosite-google,geosite-telegram）"
  [ruleset_common]="Common rule_set: openai / google / youtube / netflix / telegram / tiktok / twitter / anthropic / google-gemini. Enter name will auto-prefix geosite- and validate existence|常用规则集：openai / google / youtube / netflix / telegram / tiktok / twitter / anthropic / google-gemini。输入名称会自动补全 geosite- 前缀"
  [domain_bad_format]="Invalid domain format|无效的域名格式"
  [warp_ipv6]="Enter the WARP IPv6 address|请输入 WARP IPv6 地址"
  [warp_privkey]="Enter the WARP private key|请输入 WARP Private Key"
  [warp_reserved]="Enter WARP reserved values (format: 123,456,789)|请输入 WARP reserved 保留值（格式：123,456,789）"
  [warp_reserved_bad]="Invalid reserved format. Please enter 3 numbers like 123,456,789|reserved 格式错误，请输入 3 个数字，如 123,456,789"
  [warp_register_failed]="New account registration failed. Please try again later. The existing account is kept.|注册新账户失败，请稍后再试。已保留原有账户。"
  [remove_nginx]="Whether to uninstall Nginx [y/N] (default is N)|是否卸载 Nginx [y/N] (默认为 N)"
  [remove_fcgi]="To uninstall fcgiwrap / spawn-fcgi press [y], they are not uninstalled by default|如要卸载 fcgiwrap / spawn-fcgi 请按 [y]，默认不卸载"
  [apply_changes]="Apply the changes [y/N] (default N)|是否应用以上修改 [y/N] (默认为 N)"
  [ports_updated]="Ports updated and hot-reloaded.|端口已更新并已热加载。"
  [whether_upgrade]="Whether to upgrade [y/N] (default is N)|是否升级 [y/N] (默认为 N)"
  [no_upgrade]="No upgrade required.|不需要升级"
  [argo_try]="1. Try|1. 临时隧道（try）"
  [argo_token]="2. Token or Json. Including created through Cloudflare API|2. Token 或者 Json，包括通过 Cloudflare API 创建"
  [add_rule]="Add rule|添加规则"
  [view_rules]="View rules|查看规则"
  [delete_rule]="Delete rule|删除规则"
  [enter_rule_domain]="Enter a domain suffix, e.g. example.com|请输入域名后缀，例如 example.com"
  [rule_added]="Rule added.|规则已添加。"
  [rule_deleted]="Rule deleted.|规则已删除。"
  [no_rules]="No custom rules yet.|暂无自定义规则。"
  [traffic_label]="Traffic|流量"
  [memory_label]="Memory|内存"
  # --- v1.0.15 ---
  [cdn_current]=" (current)| （当前）"
  [run_count_total]="Total runs: %s|累计运行 %s 次"
  [status_running]="Running|开启"
  [status_stopped]="Stopped|关闭"
  [status_not_installed]="Not installed|未安装"
  [current_value]=" (current: %s)| （当前：%s）"
  [leave_blank_disable]=" [leave blank to disable]| [留空禁用]"
  [hy2_bw_current]="up %s Mbps, down %s Mbps|上行 %s Mbps，下行 %s Mbps"
  [argo_tunnel_is]="Argo tunnel is: %s|Argo 隧道类型：%s"
  [argo_domain_line]="The domain is: %s|隧道域名：%s"
  [rule_type_title]="Select rule type:|选择规则类型："
  [enter_rule_delete]="Enter rule number to delete (0 = cancel):|输入要删除的规则编号（0 = 取消）："
  [port_mode_title]="Port modification mode:|修改端口方式："
  [port_mode_start]="1. Modify start port (protocols occupy sequential ports, default)|1. 修改开始端口（各协议按顺序占用，默认）"
  [port_mode_each]="2. Set an independent port for each protocol|2. 给每个协议单独设端口"
  [start_port_preview]="Start port %s -> %s: %s protocol ports will become %s - %s.|起始端口 %s -> %s：%s 个协议端口将变为 %s - %s。"
  [installed_protocols_list]="Installed protocols:|已安装的协议："
  [proto_port_line]="  - %s (port %s)|  - %s（端口 %s）"
  [port_for_prompt]="Port for %s (current: %s):|%s 的端口（当前：%s）："
  [port_changes_title]="Port changes:|端口变化："
  [warp_account_title]="Select WARP account operation:|选择 WARP 账户操作："
  [warp_register_new]="1. Register a new free account|1. 重新注册免费账户"
  [warp_enter_manual]="2. Enter account info manually|2. 手动输入账户信息"
  [argo_version_newest]="Argo local version: %s. The newest version: %s|Argo 本地版本：%s，最新版本：%s"
  [sb_version_newest]="Sing-box local version: %s. The newest version: %s|sing-box 本地版本：%s，最新版本：%s"
  [argo_check_failed]="Could not check the latest Argo version; keeping the installed one.|无法检查 Argo 最新版本，保留已安装的版本。"
  [net_ifaces]="Network interfaces:|网络接口："
  [picker_all]="a. ALL (all 19 protocols)|a. 全部（全部 19 种协议）"
  [picker_top]="--- Top protocols ---|--- 置顶协议 ---"
  [picker_cf]="--- Cloudflare (CF) protocols ---|--- Cloudflare (CF) 协议 ---"
  [picker_other]="--- Other protocols ---|--- 其他协议 ---"
  [new_features_list]="quick install, subscription, Argo, port hopping, WARP|一键安装、订阅、Argo、端口跳跃、WARP"
  # --- v1.0.16 ---
  [argo_sync_not_installed]="Not installed, nothing to sync.|未安装，无需同步。"
  [argo_sync_fixed]="Fixed tunnel, nothing to sync.|固定隧道，无需同步。"
  [argo_sync_off]="Argo is off, nothing to sync.|Argo 未开启，无需同步。"
  [argo_sync_no_domain]="No tunnel domain found in the log.|日志里没有找到隧道域名。"
  [argo_sync_no_change]="Argo domain unchanged: %s|Argo 域名没有变化：%s"
  [argo_sync_done]="Argo domain updated to %s; subscription re-exported.|Argo 域名已更新为 %s，订阅已重新生成。"
  [tunnel_fixed]="Fixed tunnel|固定隧道"
  [tunnel_try]="Temporary tunnel|临时隧道"
  # --- v1.0.24 (Batch B: Argo credential validation / API creation) ---
  [argo_auth_empty]="Argo credential is empty. Please paste the token or JSON again.|Argo 凭证为空，请重新粘贴 Token 或 JSON。"
  [argo_auth_bad]="That Argo credential does not look valid. Paste a tunnel token (starts with eyJ), a JSON credential (contains TunnelSecret), or a Cloudflare API token.|Argo 凭证格式不正确，请粘贴隧道 Token（以 eyJ 开头）、JSON 凭证（包含 TunnelSecret）或 Cloudflare API 令牌。"
  [argo_auth_failed]="Too many invalid Argo credentials. Argo will stay disabled for now.|Argo 凭证多次无效，本次暂不启用 Argo。"
  [argo_api_need]="Enter the Cloudflare account ID, zone ID and domain to create the tunnel:|请输入 Cloudflare 帐户 ID、区域 ID 和域名来创建隧道："
  [argo_api_account]="Cloudflare account ID:|Cloudflare 帐户 ID："
  [argo_api_zone]="Cloudflare zone ID:|Cloudflare 区域 ID："
  [argo_api_domain]="Domain for the tunnel (e.g. sub.example.com):|隧道域名（例如 sub.example.com）："
  [argo_api_failed]="Failed to create the Argo tunnel with the API token. Check the token permissions and try again.|使用 API 令牌创建 Argo 隧道失败，请检查令牌权限后重试。"
  [argo_api_ok]="Argo tunnel created with the Cloudflare API token.|已用 Cloudflare API 令牌创建 Argo 隧道。"
  [argo_api_missing]="Account ID, zone ID and domain are all required.|帐户 ID、区域 ID 和域名都必须填写。"
  # --- v1.0.24 (Batch C) ---
  [warp_no_tun]="No TUN device (/dev/net/tun) on this machine, WARP is unavailable.|本机没有 TUN 设备（/dev/net/tun），无法使用 WARP。"
  [warp_privkey_bad]="Invalid private key. Enter a 43-character base64url key (as printed by wgcf, without the trailing =).|私钥格式无效，请输入 43 位 base64url 私钥（wgcf 打印的格式，不含尾部的 =）。"
  [warp_applied]="WARP account changed and hot-reloaded.|WARP 账户已更换并热加载。"
  [warp_apply_failed]="WARP account change failed, the old account was restored.|WARP 账户更换失败，已恢复原有账户。"
  [ruleset_not_found]="rule_set '%s' was not found on GitHub. Please enter a corrected name.|规则集 '%s' 在 GitHub 上不存在，请重新输入正确名称。"
  [ruleset_net_failed]="Could not reach GitHub to validate the rule_set name; nothing was written. Check the network and try again.|无法连接 GitHub 校验规则集名称，未写入任何内容。请检查网络后重试。"
  [ruleset_giveup]="Too many invalid names, nothing was written.|多次输入无效名称，未写入任何内容。"
  [route_apply_ok]="Custom route applied, sing-box is running.|自定义路由已应用，sing-box 运行正常。"
  [route_apply_failed]="Custom route written but sing-box failed to reload; check the configuration.|自定义路由已写入，但 sing-box 重载失败，请检查配置。"
  [dyn_probe_failed]="Dynamic subscription probe failed; rolled back to static subscription.|动态订阅探测失败，已回退到静态订阅。"
  [dyn_probe_ok]="Dynamic subscription probe passed.|动态订阅探测通过。"
  [dyn_fcgi_missing]="fcgiwrap / spawn-fcgi is not available, dynamic subscription cannot start.|未找到 fcgiwrap / spawn-fcgi，无法启动动态订阅。"
)

# Translate a key. If LANG_CODE is C return the Chinese half, else English.
tr_text() {
  local key="$1"
  local pair="${MSG[$key]:-$key}"
  if [ "$LANG_CODE" = "C" ]; then
    printf '%s' "${pair#*|}"
  else
    printf '%s' "${pair%%|*}"
  fi
}

# Print the two-line language picker used at startup.
pick_language() {
  if [ -n "$LANG_CODE" ] && [ "$LANG_CODE" != "E" ] && [ "$LANG_CODE" != "C" ]; then
    LANG_CODE="E"
  fi
  # If the caller already set the language via -E / -C / --LANGUAGE,
  # do not ask again.
  if [ "${LANG_PRESET:-0}" = "1" ]; then
    return 0
  fi
  c_green "$(tr_text choose_lang)"
  c_yellow " $(tr_text lang_en)"
  c_yellow " $(tr_text lang_zh)"
  local ans=""
  ask_choice ans
  case "$ans" in
    2|c|C|zh|ZH) LANG_CODE="C" ;;
    *) LANG_CODE="E" ;;
  esac
}

# ---------------------------------------------------------------------------
# 4. Generic utilities
# ---------------------------------------------------------------------------
# Is the string a valid IPv4 address?
is_ipv4() {
  local ip="$1"
  [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
  local IFS='.' part
  for part in $ip; do
    [ "$part" -le 255 ] 2>/dev/null || return 1
  done
  return 0
}
# Is the string a valid IPv6 address (loose check, brackets optional)?
is_ipv6() {
  local ip="${1#[}"; ip="${ip%]}"
  [[ "$ip" == *:* ]] || return 1
  [[ "$ip" =~ ^[0-9a-fA-F:]+$ ]] || return 1
  return 0
}
# Is the string a plausible domain name?
is_domain() {
  local d="$1"
  [[ "$d" =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$ ]] || return 1
  return 0
}
is_ip_or_domain() { is_ipv4 "$1" || is_ipv6 "$1" || is_domain "$1"; }

# UUID validation: 8-4-4-4-12 hex, case-insensitive.
is_valid_uuid() {
  [[ "$1" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]
}
make_uuid() {
  if command -v uuidgen >/dev/null 2>&1; then
    uuidgen
  elif [ -r /proc/sys/kernel/random/uuid ]; then
    cat /proc/sys/kernel/random/uuid
  else
    # Fallback built from /dev/urandom.
    local h
    h=$(od -An -tx1 -N16 /dev/urandom | tr -d ' \n')
    printf '%s-%s-%s-%s-%s' "${h:0:8}" "${h:8:4}" "${h:12:4}" "${h:16:4}" "${h:20:12}"
  fi
}
make_password() {
  # URL-safe random string, default length 16.
  local n="${1:-16}"
  tr -dc 'A-Za-z0-9' < /dev/urandom | head -c "$n"
  printf '\n'
}
# Shadowsocks 2022-blake3-aes-128-gcm needs a 16-byte key, base64
# encoded (24 characters). A plain random string is rejected by
# sing-box with "bad key", so generate a real key here.
make_ss_key() {
  head -c 16 /dev/urandom | base64 | tr -d '\n'
  printf '\n'
}
# Shadowsocks 2022-blake3-aes-256-gcm needs a 32-byte key, base64
# encoded (44 characters).
make_ss_key_256() {
  head -c 32 /dev/urandom | base64 | tr -d '\n'
  printf '\n'
}
# Port helpers.
is_port_number() {
  [[ "$1" =~ ^[0-9]+$ ]] && [ "$1" -ge "$PORT_MIN" ] && [ "$1" -le "$PORT_MAX" ]
}
is_port_free() {
  local p="$1"
  if command -v ss >/dev/null 2>&1; then
    ! ss -tuln 2>/dev/null | grep -qE "[:.]${p}[[:space:]]"
  elif command -v netstat >/dev/null 2>&1; then
    ! netstat -tuln 2>/dev/null | grep -qE "[:.]${p}[[:space:]]"
  else
    # No ss/netstat: prefer a real bind test (TCP *and* UDP) via
    # python3 when available. Bash /dev/tcp only tests TCP, and a
    # bare /dev/udp open succeeds even with no listener, so neither
    # alone can prove a UDP port free (H-15).
    if command -v python3 >/dev/null 2>&1; then
      python3 -c 'import socket,sys; p=int(sys.argv[1])
for fam in (socket.SOCK_STREAM, socket.SOCK_DGRAM):
    s=socket.socket(socket.AF_INET, fam)
    try:
        s.bind(("127.0.0.1", p))
    except OSError:
        sys.exit(1)
    finally:
        s.close()' "$p" 2>/dev/null
    else
      # Last resort: TCP-only probe, and say so once per process.
      if [ -z "${SB_PORT_CHECK_WARNED:-}" ]; then
        SB_PORT_CHECK_WARNED=1
        msg_warn "ss, netstat and python3 are all missing; port check is TCP-only and may miss a UDP listener."
      fi
      ! (exec 3<>"/dev/tcp/127.0.0.1/${p}") 2>/dev/null
    fi
  fi
}
# v1.0.24 (H-15): verify every port this install is about to use,
# before anything is written. No args; returns 1 (with an error
# message) on any problem: an invalid, duplicate or overlapping
# port, a port already in use, or a Hysteria2 port-hopping range
# whose start/end is in use or overlaps another assigned port.
# Covers all selected protocol ports, WIZ_NGINX_PORT, the clash_api
# port (from ${SB_HOME}/clash_api_port, else the 9090 default) and
# the hopping range start/end.
verify_assigned_ports() {
  local idx port seen="" api_port="" hop_start="" hop_end="" p
  for idx in "${SELECTED_IDX[@]}"; do
    port="${PORT_FOR[$idx]:-}"
    [ -n "$port" ] || { msg_err "No port assigned for ${PROTO_NAMES[$idx]:-protocol $idx}; aborting install."; return 1; }
    is_port_number "$port" || { msg_err "Invalid port ${port} for ${PROTO_NAMES[$idx]:-protocol $idx}; aborting install."; return 1; }
    case " $seen " in
      *" $port "*) msg_err "Duplicate port ${port} assigned (protocol ${PROTO_NAMES[$idx]:-idx $idx}); aborting install."; return 1 ;;
    esac
    seen="$seen $port"
  done
  if [ -n "${WIZ_NGINX_PORT:-}" ]; then
    is_port_number "$WIZ_NGINX_PORT" || { msg_err "Invalid nginx port ${WIZ_NGINX_PORT}; aborting install."; return 1; }
    case " $seen " in
      *" $WIZ_NGINX_PORT "*) msg_err "Nginx port ${WIZ_NGINX_PORT} collides with a protocol port; aborting install."; return 1 ;;
    esac
    seen="$seen $WIZ_NGINX_PORT"
  fi
  if [ -s "${SB_HOME}/clash_api_port" ]; then
    api_port="$(tr -d ' \n' < "${SB_HOME}/clash_api_port" 2>/dev/null)"
  else
    api_port="9090"
  fi
  if is_port_number "$api_port"; then
    case " $seen " in
      *" $api_port "*) msg_err "Clash API port ${api_port} collides with a protocol/nginx port; aborting install."; return 1 ;;
    esac
    seen="$seen $api_port"
  fi
  if [ -n "${WIZ_HY2_HOP:-}" ] && proto_selected 0; then
    hop_start="${WIZ_HY2_HOP%%:*}"; hop_end="${WIZ_HY2_HOP##*:}"
    if ! [[ "$hop_start" =~ ^[0-9]+$ ]] || ! [[ "$hop_end" =~ ^[0-9]+$ ]] || [ "$hop_start" -ge "$hop_end" ] || [ "$hop_start" -lt "$HOP_MIN" ] || [ "$hop_end" -gt "$HOP_MAX" ]; then
      msg_err "Invalid Hysteria2 port-hopping range ${WIZ_HY2_HOP}; aborting install."; return 1
    fi
    # Overlap with any assigned port other than the Hysteria2
    # listen port itself (the hopping range redirects *to* it).
    for p in $seen; do
      [ "$p" = "${PORT_FOR[0]:-}" ] && continue
      if [ "$p" -ge "$hop_start" ] && [ "$p" -le "$hop_end" ]; then
        msg_err "Hysteria2 port-hopping range ${WIZ_HY2_HOP} overlaps assigned port ${p}; aborting install."; return 1
      fi
    done
    is_port_free "$hop_start" || { msg_err "Hysteria2 port-hopping range start ${hop_start} is already in use; aborting install."; return 1; }
    is_port_free "$hop_end" || { msg_err "Hysteria2 port-hopping range end ${hop_end} is already in use; aborting install."; return 1; }
  fi
  for p in $seen; do
    is_port_free "$p" || { msg_err "Port ${p} is already in use; aborting install."; return 1; }
  done
  return 0
}
# Are $2 consecutive ports starting at $1 all free?
ports_free_range() {
  local start="$1" count="$2" i p
  for ((i = 0; i < count; i++)); do
    p=$((start + i))
    is_port_free "$p" || return 1
  done
  return 0
}
# Find a free port at or after $1.
find_free_port_from() {
  local p="$1"
  while [ "$p" -le "$PORT_MAX" ]; do
    is_port_free "$p" && { printf '%s' "$p"; return 0; }
    p=$((p + 1))
  done
  return 1
}
# Human readable byte count, e.g. 1536 -> 1.50 KiB style (uses B/KB/MB).
human_bytes() {
  local n="${1:-0}"
  if [ "$n" -ge 1073741824 ]; then
    awk -v v="$n" 'BEGIN{printf "%.2f GB", v/1073741824}'
  elif [ "$n" -ge 1048576 ]; then
    awk -v v="$n" 'BEGIN{printf "%.2f MB", v/1048576}'
  elif [ "$n" -ge 1024 ]; then
    awk -v v="$n" 'BEGIN{printf "%.2f KB", v/1024}'
  else
    printf '%s B' "$n"
  fi
}
# Download a URL to a file, trying direct, then the mirrors.
# $1 = url, $2 = output file. Returns 0 on success.
fetch_file() {
  local url="$1" out="$2"
  if curl -fsSL --retry 2 --connect-timeout 15 "$url" -o "$out" 2>/dev/null; then
    [ -s "$out" ] && return 0
  fi
  if command -v wget >/dev/null 2>&1; then
    wget -q --tries=2 --timeout=15 -O "$out" "$url" 2>/dev/null && [ -s "$out" ] && return 0
  fi
  local m
  for m in "${GH_MIRRORS[@]}"; do
    case "$url" in
      *github.com*|*raw.githubusercontent.com*|*objects.githubusercontent.com*)
        curl -fsSL --retry 1 --connect-timeout 15 "${m}${url}" -o "$out" 2>/dev/null && [ -s "$out" ] && return 0
        ;;
    esac
  done
  return 1
}
# GET a URL to stdout (for small JSON API calls).
# v1.0.24 (H-7): curl first, then wget, then one mirror attempt each.
# The old version was a single curl call, so any transient curl
# failure made every "latest version" probe fail.
fetch_text() {
  local url="$1" out=""
  out="$(curl -fsSL --retry 2 --connect-timeout 10 "$url" 2>/dev/null)" && [ -n "$out" ] && { printf '%s' "$out"; return 0; }
  if command -v wget >/dev/null 2>&1; then
    out="$(wget -q --tries=2 --timeout=10 -O- "$url" 2>/dev/null)" && [ -n "$out" ] && { printf '%s' "$out"; return 0; }
  fi
  local m
  for m in "${GH_MIRRORS[@]}"; do
    case "$url" in
      *github.com*|*raw.githubusercontent.com*|*objects.githubusercontent.com*|*api.github.com*)
        out="$(curl -fsSL --retry 1 --connect-timeout 10 "${m}${url}" 2>/dev/null)" && [ -n "$out" ] && { printf '%s' "$out"; return 0; }
        ;;
    esac
  done
  return 1
}
# v1.0.44: integrity helpers. Downloads are TLS-verified (curl /
# wget check certificates; the old --no-check-certificate flags are
# gone), but TLS only proves who served the bytes, not that they
# are the bytes the publisher released. These helpers compare a
# downloaded file against a published SHA256:
#  - verify_sha256_file <file> <expected-hex>: 0 when they match.
#  - github_asset_digest <api-url> <asset-name>: the "digest"
#    field the GitHub release API publishes per asset
#    ("sha256:<hex>"), or empty when the API cannot be reached.
#  - installer_sha256_url: the published checksum file for this
#    installer (sing-box.sha256 next to sing-box.sh in the repo).
# All callers fail OPEN when the checksum source is unreachable
# (warn and continue, the old behaviour) and fail CLOSED on a
# mismatch (refuse to install), so a missing checksum can never
# break an install, but a wrong one always stops it.
verify_sha256_file() {
  local file="$1" want="$2" got=""
  [ -n "$want" ] || return 1
  case "$want" in *[!0-9a-fA-F]*) return 1 ;; esac
  [ "${#want}" -eq 64 ] || return 1
  got="$(sha256sum "$file" 2>/dev/null | awk '{print $1}')"
  [ -n "$got" ] || return 1
  [ "$got" = "$want" ]
}
github_asset_digest() {
  local api_url="$1" asset="$2" body digest
  body="$(fetch_text "$api_url" 2>/dev/null || true)"
  [ -n "$body" ] || return 1
  digest="$(printf '%s' "$body" | "$(jq_bin)" -r --arg name "$asset" '.assets[]? | select(.name == $name) | .digest // empty' 2>/dev/null | head -1)"
  digest="${digest#sha256:}"
  [ -n "$digest" ] && printf '%s' "$digest" && return 0
  return 1
}
installer_sha256_url() {
  local url="${SB_INSTALLER_URL:-$INSTALLER_URL}"
  case "$url" in
    */sing-box.sh) printf '%s' "${url%/sing-box.sh}/sing-box.sha256" ;;
    *) return 1 ;;
  esac
}
# Check a downloaded file against the SHA256 digest the GitHub
# release API publishes for it. Returns 0 when the file may be
# used: digest matches, or no digest could be fetched (warned).
# Returns 1 on mismatch. $1 = file, $2 = release API URL,
# $3 = asset name.
verify_github_digest() {
  local file="$1" api_url="$2" asset="$3" digest="" line=""
  digest="$(github_asset_digest "$api_url" "$asset" 2>/dev/null || true)"
  if [ -z "$digest" ]; then
    printf -v line "$(tr_text bin_digest_unavailable)" "$asset"
    msg_warn "$line"
    return 0
  fi
  if verify_sha256_file "$file" "$digest"; then
    return 0
  fi
  printf -v line "$(tr_text bin_digest_mismatch)" "$asset"
  msg_warn "$line"
  return 1
}
# Escape a value for safe inclusion inside single quotes in a
# sourced env file: ' becomes '\'' (close quote, escaped quote,
# reopen quote). Values without a quote pass through unchanged.
# v1.0.44: install.env is sourced back by load_install_env, so an
# unescaped quote in a node name / CDN / token would break out of
# the quoting and execute as shell code on the next run.
sq_escape() {
  printf '%s' "${1//\'/\'\\\'\'}"
}
# Harden the credential files this installer owns: 600, root-only.
# v1.0.44: install.env, customers.env, argo_token, argo.json and
# conf/*.json used to be created with the default umask (644,
# world-readable), so any local user could read every node
# credential and the Argo token. Called on every run (main) and
# after config regeneration, so files written by older versions
# are fixed the next time the script runs. Deliberately NOT a
# global umask 077: that would also change the permissions of the
# nginx-served subscription files and break the subscription.
harden_credential_files() {
  [ -d "${SB_HOME:-/etc/sing-box}" ] || return 0
  local f
  for f in "${SB_HOME}/install.env" "${SB_HOME}/customers.env" "${SB_HOME}/argo_token" "${SB_HOME}/argo.json"; do
    [ -f "$f" ] && chmod 600 "$f" 2>/dev/null || true
  done
  for f in "${SB_HOME}/conf/"*.json; do
    [ -f "$f" ] && chmod 600 "$f" 2>/dev/null || true
  done
  return 0
}

# ---------------------------------------------------------------------------
# 5. System detection and dependency installation
# ---------------------------------------------------------------------------
require_root() {
  if [ "$(id -u)" -ne 0 ]; then
    msg_err "$(tr_text need_root)"
    exit 1
  fi
}
detect_arch() {
  ARCH_RAW="$(uname -m)"
  case "$ARCH_RAW" in
    x86_64|amd64) ARCH_SB="amd64"; ARCH_JQ="amd64" ;;
    aarch64|arm64) ARCH_SB="arm64"; ARCH_JQ="arm64" ;;
    *) msg_err "$(tr_text unsupported_arch) ($ARCH_RAW)"; exit 1 ;;
  esac
}
detect_os() {
  # Sets SYS_ID, SYS_PRETTY, SYS_MAJOR, VIRT_KIND.
  local id="" ver="" pretty=""
  if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    id="${ID:-}"; ver="${VERSION_ID:-}"; pretty="${PRETTY_NAME:-$id}"
  fi
  SYS_PRETTY="$pretty"
  case "$id" in
    debian)  SYS_ID="debian";  SYS_MAJOR="${ver%%.*}" ;;
    ubuntu)  SYS_ID="ubuntu";  SYS_MAJOR="${ver%%.*}" ;;
    centos|rhel|rocky|almalinux|ol)
      SYS_ID="centos"; SYS_MAJOR="${ver%%.*}" ;;
    alpine)  SYS_ID="alpine";  SYS_MAJOR="${ver%%.*}" ;;
    armbian) SYS_ID="armbian"; SYS_MAJOR="${ver%%.*}" ;;
    fedora)  SYS_ID="fedora";  SYS_MAJOR="${ver%%.*}" ;;
    arch|archarm|manjaro) SYS_ID="arch"; SYS_MAJOR="${ver:-0}" ;;
    *) msg_err "$(tr_text unsupported_os)"; exit 1 ;;
  esac
  # Minimum versions, kept deliberately conservative.
  case "$SYS_ID" in
    debian)  [ "${SYS_MAJOR:-0}" -lt 10 ] && { msg_err "$(tr_text os_too_old)"; exit 1; } ;;
    ubuntu)  [ "${SYS_MAJOR:-0}" -lt 18 ] && { msg_err "$(tr_text os_too_old)"; exit 1; } ;;
    centos)  [ "${SYS_MAJOR:-0}" -lt 7 ]  && { msg_err "$(tr_text os_too_old)"; exit 1; } ;;
    alpine)  [ "${SYS_MAJOR:-0}" -lt 3 ]  && { msg_err "$(tr_text os_too_old)"; exit 1; } ;;
    fedora)  [ "${SYS_MAJOR:-0}" -lt 32 ] && { msg_err "$(tr_text os_too_old)"; exit 1; } ;;
  esac
  # Virtualization, best effort.
  if command -v systemd-detect-virt >/dev/null 2>&1; then
    VIRT_KIND="$(systemd-detect-virt 2>/dev/null || echo unknown)"
  elif [ -r /proc/cpuinfo ] && grep -qi hypervisor /proc/cpuinfo; then
    VIRT_KIND="vm"
  else
    VIRT_KIND="unknown"
  fi
  [ "$VIRT_KIND" = "none" ] && VIRT_KIND="bare-metal"
}
# Does this host use systemd or OpenRC?
uses_openrc() {
  [ -d /run/openrc ] || command -v rc-service >/dev/null 2>&1
}
# Install a list of packages with the native package manager.
# Missing tools are collected first so the user sees one summary.
install_deps() {
  local wanted=("$@") missing=() tool
  for tool in "${wanted[@]}"; do
    command -v "$tool" >/dev/null 2>&1 || missing+=("$tool")
  done
  if [ "${#missing[@]}" -eq 0 ]; then
    msg_ok "$(tr_text deps_ok)"
    return 0
  fi
  msg_info "$(tr_text installing_deps) ${missing[*]}"
  case "$SYS_ID" in
    debian|ubuntu|armbian)
      apt-get update -qq 2>/dev/null || true
      DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${missing[@]}" 2>/dev/null || \
        apt-get install -y "${missing[@]}"
      ;;
    centos)
      if command -v dnf >/dev/null 2>&1; then dnf install -y -q "${missing[@]}"; else yum install -y -q "${missing[@]}"; fi
      ;;
    fedora)
      dnf install -y -q "${missing[@]}"
      ;;
    alpine)
      apk add --no-cache "${missing[@]}"
      ;;
    arch)
      pacman -Sy --noconfirm --needed "${missing[@]}"
      ;;
  esac
}
# v1.0.19: qrencode draws the subscription QR code (terminal ANSI
# art + /<UUID>/sub/qr PNG). A fresh server may not have it, and without it
# the QR is silently skipped. Install it on startup when missing so
# the QR shows without a manual install. Best-effort only: never
# abort the script when the install fails (the QR is then skipped
# exactly as before).
ensure_qrencode() {
  command -v qrencode >/dev/null 2>&1 && return 0
  case "${SYS_ID:-}" in
    debian|ubuntu|armbian)
      (apt-get update -qq 2>/dev/null; DEBIAN_FRONTEND=noninteractive apt-get install -y -qq qrencode 2>/dev/null) || true
      ;;
    centos)
      if command -v dnf >/dev/null 2>&1; then (dnf install -y -q qrencode 2>/dev/null) || true; else (yum install -y -q qrencode 2>/dev/null) || true; fi
      ;;
    fedora)
      (dnf install -y -q qrencode 2>/dev/null) || true
      ;;
    alpine)
      (apk add --no-cache qrencode 2>/dev/null) || true
      ;;
    arch)
      (pacman -Sy --noconfirm --needed qrencode 2>/dev/null) || true
      ;;
  esac
  return 0
}
# Ensure jq exists as a standalone binary under $SB_HOME (used by the
# config writers even if the distro jq is old).
ensure_jq() {
  if [ -x "$SB_JQ" ]; then return 0; fi
  if command -v jq >/dev/null 2>&1; then
    mkdir -p "$SB_HOME"
    cp "$(command -v jq)" "$SB_JQ" 2>/dev/null || ln -sf "$(command -v jq)" "$SB_JQ"
    return 0
  fi
  mkdir -p "$SB_HOME"
  local jq_url="https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-${ARCH_JQ}"
  if fetch_file "$jq_url" "$SB_TMP/jq"; then
    # v1.0.44: verify the binary against the SHA256 digest the
    # GitHub release API publishes for this asset.
    if verify_github_digest "$SB_TMP/jq" "https://api.github.com/repos/jqlang/jq/releases/tags/jq-1.7.1" "jq-linux-${ARCH_JQ}"; then
      chmod +x "$SB_TMP/jq"
      mv "$SB_TMP/jq" "$SB_JQ"
    else
      rm -f "$SB_TMP/jq" 2>/dev/null || true
    fi
  else
    msg_warn "jq download failed; JSON editing will use the system jq if present."
  fi
}
jq_bin() {
  if [ -x "$SB_JQ" ]; then printf '%s' "$SB_JQ";
  elif command -v jq >/dev/null 2>&1; then command -v jq;
  else printf '%s' "jq"; fi
}

# ---------------------------------------------------------------------------
# 6. Network detection: public IP, country, WARP status
# ---------------------------------------------------------------------------
detect_public_ip() {
  # Sets WAN4 / WAN6 / COUNTRY4 / COUNTRY6 / ASN4 / ASN6 / WARP4 / WARP6.
  # Uses a public IP API; failures are tolerated (fields stay empty).
  local body=""
  body="$(fetch_text "https://ip.cloudflare.now.cc" 2>/dev/null || true)"
  if [ -z "$body" ]; then
    body="$(fetch_text "https://ip.sb" 2>/dev/null || true)"
  fi
  if [ -n "$body" ]; then
    WAN4="$(printf '%s' "$body" | grep -oE '"ip"[[:space:]]*:[[:space:]]*"[^"]+"' | head -1 | cut -d'"' -f4)"
    # Fallback: the body may be plain text.
    if [ -z "$WAN4" ]; then
      WAN4="$(printf '%s' "$body" | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | head -1)"
    fi
  fi
  if [ -z "$WAN4" ]; then
    WAN4="$(curl -fsSL --max-time 8 https://api.ipify.org 2>/dev/null || true)"
  fi
  # Some IP APIs answer with an IPv6 address first; keep the fields
  # honest instead of showing an IPv6 address in the IPv4 slot.
  if [ -n "$WAN4" ] && ! is_ipv4 "$WAN4"; then
    if is_ipv6 "$WAN4" && [ -z "$WAN6" ]; then WAN6="$WAN4"; fi
    WAN4=""
  fi
  # v1.0.17: if the first source answered with an IPv6 address, WAN4
  # was just cleared and the api.ipify.org fallback above never ran
  # (WAN4 was non-empty at that point). Retry the IPv4-only API so
  # the IPv4 slot (and the provider name that depends on it) is not
  # left blank on IPv6-preferring networks.
  if [ -z "$WAN4" ]; then
    WAN4="$(curl -fsSL --max-time 8 https://api.ipify.org 2>/dev/null || true)"
    if [ -n "$WAN4" ] && ! is_ipv4 "$WAN4"; then WAN4=""; fi
  fi
  if [ -z "$WAN6" ]; then
    WAN6="$(curl -fsSL --max-time 8 https://api64.ipify.org 2>/dev/null || true)"
    if [ "$WAN6" = "$WAN4" ]; then WAN6=""; fi
  fi
  # WARP detection: Cloudflare trace reports warp=on when traffic goes
  # through WARP.
  local trace=""
  trace="$(curl -fsSL --max-time 8 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null || true)"
  if printf '%s' "$trace" | grep -q "warp=on"; then WARP4="WARP"; fi
  if printf '%s' "$trace" | grep -q "warp=plus"; then WARP4="WARP+"; fi
}
# Which address should node links use by default?
default_server_addr() {
  if [ -n "$WAN4" ]; then printf '%s' "$WAN4";
  elif [ -n "$WAN6" ]; then printf '[%s]' "$WAN6";
  else printf '127.0.0.1'; fi
}
# v1.0.17: VPS provider (ISP) for the public IPv4, shown after
# the IP in the system-info block (e.g. "IPv4: 1.2.3.4 (HostPapa)").
# Fetched from ip-api.com with a 3s timeout and cached under
# SB_HOME keyed by IP, so the menu does not query on every
# display; re-fetch only when the cache is missing or the IP
# changed. The `isp` field is preferred over `org`: for the
# user's IP the org field is a generic "NOC Operator" while isp
# is the recognizable network operator ("HostPapa"); org is the
# fallback when isp is empty. The name comes from the public IP
# database, so it is the network operator / ISP, not the VPS
# reseller brand (no public database returns "Dedirock" for this
# IP). Any failure returns empty — never blocks or breaks the
# menu. The same provider is shown after the IPv6 address too
# (same VPS).
# v1.0.19: map an ip-api.com country code to a Chinese country
# name for the system-info display. Falls back to the English
# country name (2nd arg) and then to the code itself when unmapped.
country_zh() {
  local code="$1" en="$2"
  case "$code" in
    US) printf '美国' ;; CN) printf '中国' ;; HK) printf '中国香港' ;;
    TW) printf '中国台湾' ;; MO) printf '中国澳门' ;;
    JP) printf '日本' ;; KR) printf '韩国' ;; SG) printf '新加坡' ;;
    MY) printf '马来西亚' ;; TH) printf '泰国' ;; VN) printf '越南' ;;
    PH) printf '菲律宾' ;; ID) printf '印度尼西亚' ;; IN) printf '印度' ;;
    PK) printf '巴基斯坦' ;; BD) printf '孟加拉国' ;;
    DE) printf '德国' ;; GB) printf '英国' ;; FR) printf '法国' ;;
    NL) printf '荷兰' ;; IE) printf '爱尔兰' ;; BE) printf '比利时' ;;
    CH) printf '瑞士' ;; AT) printf '奥地利' ;; SE) printf '瑞典' ;;
    NO) printf '挪威' ;; FI) printf '芬兰' ;; DK) printf '丹麦' ;;
    IT) printf '意大利' ;; ES) printf '西班牙' ;; PT) printf '葡萄牙' ;;
    PL) printf '波兰' ;; CZ) printf '捷克' ;; SK) printf '斯洛伐克' ;;
    HU) printf '匈牙利' ;; GR) printf '希腊' ;; RO) printf '罗马尼亚' ;;
    BG) printf '保加利亚' ;; HR) printf '克罗地亚' ;; RS) printf '塞尔维亚' ;;
    UA) printf '乌克兰' ;; RU) printf '俄罗斯' ;; TR) printf '土耳其' ;;
    IL) printf '以色列' ;; AE) printf '阿联酋' ;; SA) printf '沙特阿拉伯' ;;
    QA) printf '卡塔尔' ;; KW) printf '科威特' ;; BH) printf '巴林' ;;
    OM) printf '阿曼' ;; JO) printf '约旦' ;; LB) printf '黎巴嫩' ;;
    IQ) printf '伊拉克' ;; IR) printf '伊朗' ;; YE) printf '也门' ;;
    EG) printf '埃及' ;; ZA) printf '南非' ;; NG) printf '尼日利亚' ;;
    KE) printf '肯尼亚' ;; GH) printf '加纳' ;; MA) printf '摩洛哥' ;;
    DZ) printf '阿尔及利亚' ;; TN) printf '突尼斯' ;;
    CA) printf '加拿大' ;; MX) printf '墨西哥' ;; BR) printf '巴西' ;;
    AR) printf '阿根廷' ;; CL) printf '智利' ;; CO) printf '哥伦比亚' ;;
    PE) printf '秘鲁' ;; VE) printf '委内瑞拉' ;; UY) printf '乌拉圭' ;;
    AU) printf '澳大利亚' ;; NZ) printf '新西兰' ;;
    KZ) printf '哈萨克斯坦' ;; UZ) printf '乌兹别克斯坦' ;;
    GE) printf '格鲁吉亚' ;; AM) printf '亚美尼亚' ;; AZ) printf '阿塞拜疆' ;;
    IS) printf '冰岛' ;; LU) printf '卢森堡' ;; MT) printf '马耳他' ;;
    CY) printf '塞浦路斯' ;; EE) printf '爱沙尼亚' ;; LV) printf '拉脱维亚' ;;
    LT) printf '立陶宛' ;; SI) printf '斯洛文尼亚' ;;
    *) if [ -n "$en" ]; then printf '%s' "$en"; else printf '%s' "$code"; fi ;;
  esac
}
provider_for_ip() {
  local ip="$1" cache="${SB_HOME}/provider_cache" cached_ip="" cached_org="" cached_cc="" cached_en="" isp="" org="" cc="" en="" body=""
  [ -n "$ip" ] || return 0
  if [ -s "$cache" ]; then
    cached_ip="$(sed -n '1p' "$cache" 2>/dev/null || true)"
    cached_org="$(sed -n '2p' "$cache" 2>/dev/null || true)"
    cached_cc="$(sed -n '3p' "$cache" 2>/dev/null || true)"
    cached_en="$(sed -n '4p' "$cache" 2>/dev/null || true)"
    if [ "$cached_ip" = "$ip" ] && [ -n "$cached_org" ] && [ -n "$cached_cc" ]; then
      printf '%s\n%s' "$cached_org" "$(country_zh "$cached_cc" "$cached_en")"
      return 0
    fi
  fi
  # NOTE: ip-api.com free tier is HTTP-only; https returns 403, so
  # the lookup would silently fail and the provider would never
  # show. The data is public IP metadata (the server's own
  # public-IP record), so plain HTTP is fine here.
  body="$(curl -fsSL --max-time 3 "http://ip-api.com/json/${ip}?fields=isp,org,countryCode,country" 2>/dev/null || true)"
  isp="$(printf '%s' "$body" | grep -oE '"isp"[[:space:]]*:[[:space:]]*"[^"]*"' | head -1 | cut -d'"' -f4)"
  org="$(printf '%s' "$body" | grep -oE '"org"[[:space:]]*:[[:space:]]*"[^"]*"' | head -1 | cut -d'"' -f4)"
  cc="$(printf '%s' "$body" | grep -oE '"countryCode"[[:space:]]*:[[:space:]]*"[^"]*"' | head -1 | cut -d'"' -f4)"
  en="$(printf '%s' "$body" | grep -oE '"country"[[:space:]]*:[[:space:]]*"[^"]*"' | head -1 | cut -d'"' -f4)"
  # Prefer isp (recognizable network operator); fall back to org.
  if [ -z "$isp" ]; then isp="$org"; fi
  if [ -n "$isp" ]; then
    { printf '%s\n%s\n%s\n%s\n' "$ip" "$isp" "$cc" "$en" > "$cache"; } 2>/dev/null || true
    if [ -n "$cc" ]; then
      printf '%s\n%s' "$isp" "$(country_zh "$cc" "$en")"
    else
      printf '%s' "$isp"
    fi
  fi
}

# ---------------------------------------------------------------------------
# 7. Installation state, service helpers
# ---------------------------------------------------------------------------
refresh_status() {
  # Re-read installed versions and service states into globals.
  if [ -x "$SB_BIN" ]; then
    IS_INSTALLED=1
    SB_VERSION_INSTALLED="$("$SB_BIN" version 2>/dev/null | head -1 | awk '{print $3}')"
    [ -z "$SB_VERSION_INSTALLED" ] && SB_VERSION_INSTALLED="installed"
  else
    IS_INSTALLED=0
    SB_VERSION_INSTALLED=""
  fi
  # v1.0.29: resolve cloudflared wherever it lives (standard path,
  # /etc/sing-box, or the running process) so the menu never shows
  # "Not installed" while Argo is actually running (CC, 2026-11-28).
  resolve_cloudflared
  if [ -n "$CLOUDFLARED_BIN" ]; then
    ARGO_VERSION_INSTALLED="$("$CLOUDFLARED_BIN" --version 2>/dev/null | awk '{print $3}' | head -1)"
    [ -z "$ARGO_VERSION_INSTALLED" ] && ARGO_VERSION_INSTALLED="installed"
  fi
  if command -v nginx >/dev/null 2>&1; then
    NGINX_VERSION_INSTALLED="$(nginx -v 2>&1 | awk -F/ '{print $2}')"
  fi
  SB_RUNNING="not-installed"; ARGO_RUNNING="not-installed"; NGINX_RUNNING="not-installed"
  if [ "$IS_INSTALLED" = "1" ]; then
    if uses_openrc; then
      rc-service sing-box status >/dev/null 2>&1 && SB_RUNNING="running" || SB_RUNNING="stopped"
      rc-service argo status >/dev/null 2>&1 && ARGO_RUNNING="running" || ARGO_RUNNING="stopped"
      rc-service nginx status >/dev/null 2>&1 && NGINX_RUNNING="running" || NGINX_RUNNING="stopped"
    elif command -v systemctl >/dev/null 2>&1; then
      systemctl is-active --quiet sing-box 2>/dev/null && SB_RUNNING="running" || SB_RUNNING="stopped"
      systemctl is-active --quiet argo 2>/dev/null && ARGO_RUNNING="running" || ARGO_RUNNING="stopped"
      systemctl is-active --quiet nginx 2>/dev/null && NGINX_RUNNING="running" || NGINX_RUNNING="stopped"
    fi
  fi
  # v1.0.24 (H-14): ownership check. An existing service file whose
  # ExecStart was not written by this installer (e.g. s-ui on the
  # same machine) must never be silently overwritten by
  # write_services(); flag it here so the menu can see it too.
  SB_FOREIGN_SERVICE=0
  if ! uses_openrc && command -v systemctl >/dev/null 2>&1; then
    if ! service_file_owned_by_us /etc/systemd/system/sing-box.service "${SB_HOME}/sing-box"; then
      msg_warn "Existing /etc/systemd/system/sing-box.service was not installed by this script; it will not be overwritten."
      SB_FOREIGN_SERVICE=1
    fi
    if ! service_file_owned_by_us /etc/systemd/system/argo.service "argo-daemon"; then
      msg_warn "Existing /etc/systemd/system/argo.service was not installed by this script; it will not be overwritten."
      SB_FOREIGN_SERVICE=1
    fi
  fi
}
# v1.0.24 (H-14): does an existing service file belong to this
# installer? $1 = unit file, $2 = text its ExecStart line must
# contain. Missing file = nothing to overwrite (owned). A file
# with no matching ExecStart belongs to someone else.
service_file_owned_by_us() {
  local file="$1" pattern="$2" exec_line=""
  [ -e "$file" ] || return 0
  exec_line="$(grep -E '^ExecStart=' "$file" 2>/dev/null | head -1)"
  [ -n "$exec_line" ] || return 1
  case "$exec_line" in *"$pattern"*) return 0 ;; *) return 1 ;; esac
}
# Wrapper so systemd and OpenRC call sites look the same.
svc() {
  # svc <action> <service> ; action = start|stop|restart|enable|disable|reload|status
  local action="$1" svcname="$2"
  if uses_openrc; then
    case "$action" in
      enable)  rc-update add "$svcname" default >/dev/null 2>&1 ;;
      disable) rc-update del "$svcname" default >/dev/null 2>&1 ;;
      reload)  rc-service "$svcname" reload >/dev/null 2>&1 || rc-service "$svcname" restart >/dev/null 2>&1 ;;
      status)  rc-service "$svcname" status >/dev/null 2>&1 ;;
      *)       rc-service "$svcname" "$action" >/dev/null 2>&1 ;;
    esac
  else
    systemctl "$action" "$svcname" >/dev/null 2>&1
  fi
}
svc_is_active() {
  if uses_openrc; then rc-service "$1" status >/dev/null 2>&1;
  else systemctl is-active --quiet "$1" 2>/dev/null; fi
}
# Memory used by a service's main process, best effort.
svc_memory() {
  local name="$1" pid=""
  if uses_openrc; then
    pid="$(cat "/var/run/${name}.pid" 2>/dev/null || true)"
  elif command -v systemctl >/dev/null 2>&1; then
    pid="$(systemctl show -p MainPID "$name" 2>/dev/null | cut -d= -f2)"
  fi
  if [ -n "$pid" ] && [ "$pid" != "0" ] && [ -r "/proc/${pid}/status" ]; then
    local kb
    kb="$(awk '/VmRSS/{print $2}' "/proc/${pid}/status" 2>/dev/null)"
    [ -n "$kb" ] && human_bytes $((kb * 1024))
  fi
}

# ---------------------------------------------------------------------------
# 8. Port assignment and wizard questions
# ---------------------------------------------------------------------------
# Assign consecutive ports starting at $1, one per selected protocol.
# Selected protocols are in SELECTED_IDX (indexes into PROTO_NAMES).
declare -a SELECTED_IDX=()
assign_ports() {
  local start="$1" i idx
  PORT_FOR=()
  for ((i = 0; i < ${#SELECTED_IDX[@]}; i++)); do
    idx="${SELECTED_IDX[$i]}"
    PORT_FOR[$idx]=$((start + i))
  done
}
# Is protocol index $1 selected?
proto_selected() {
  local want="$1" idx
  for idx in "${SELECTED_IDX[@]}"; do [ "$idx" = "$want" ] && return 0; done
  return 1
}
# Is any Cloudflare (CF) protocol selected? PROTO_CF marks 7-10 (0-based).
has_cf_protocol() {
  local idx
  for idx in "${SELECTED_IDX[@]}"; do [ "${PROTO_CF[$idx]:-0}" = "1" ] && return 0; done
  return 1
}
# Parse a protocol answer such as "a", "b c", "bcd", "B, C", "1 2 14".
# Letters: a = all, b..t = protocols 1..19. Numbers 1..19 also work.
# Sets SELECTED_IDX.
# Returns 1 when nothing valid was chosen.
parse_protocol_answer() {
  local raw="$1" token idx
  raw="${raw,,}"
  raw="${raw//,/ }"
  if [[ "$raw" =~ (^|[[:space:]])a([[:space:]]|$) ]]; then
    SELECTED_IDX=($(seq 0 18))
    return 0
  fi
  SELECTED_IDX=()
  for token in $raw; do
    if [[ "$token" =~ ^[0-9]+$ ]] && [ "$token" -ge 1 ] && [ "$token" -le 19 ]; then
      SELECTED_IDX+=($((token - 1))); continue
    fi
    # A token of single letters, e.g. "bcd", is split into letters.
    local i ch
    for ((i = 0; i < ${#token}; i++)); do
      ch="${token:$i:1}"
      case "$ch" in
        [b-t]) SELECTED_IDX+=($(( $(printf '%d' "'$ch") - 98 ))) ;;
      esac
    done
  done
  # De-duplicate, keep the order the user typed.
  local uniq=() seen="" idx
  for idx in "${SELECTED_IDX[@]}"; do
    case " $seen " in *" $idx "*) ;; *) uniq+=("$idx"); seen="$seen $idx";; esac
  done
  SELECTED_IDX=("${uniq[@]}")
  [ "${#SELECTED_IDX[@]}" -gt 0 ]
}
# Print the protocol picker, grouped: top 7, Cloudflare (CF) 8-11,
# other protocols 12-19. Names are full names, never abbreviated.
show_protocol_picker() {
  local i letter line
  printf -v line '  %s' "$(tr_text picker_all)"; c_yellow "$line"
  printf '%s\n' ""
  printf -v line '  %s' "$(tr_text picker_top)"; c_green "$line"
  for ((i = 0; i < 7; i++)); do
    letter="${PROTO_LETTERS[$((i + 1))]}"
    printf -v line '  %s. %s' "$letter" "${PROTO_NAMES[$i]}"; c_yellow "$line"
  done
  printf '%s\n' ""
  printf -v line '  %s' "$(tr_text picker_cf)"; c_green "$line"
  for ((i = 7; i < 11; i++)); do
    letter="${PROTO_LETTERS[$((i + 1))]}"
    printf -v line '  %s. %s' "$letter" "${PROTO_NAMES[$i]}"; c_yellow "$line"
  done
  printf '%s\n' ""
  printf -v line '  %s' "$(tr_text picker_other)"; c_green "$line"
  for ((i = 11; i < 19; i++)); do
    letter="${PROTO_LETTERS[$((i + 1))]}"
    printf -v line '  %s. %s' "$letter" "${PROTO_NAMES[$i]}"; c_yellow "$line"
  done
}
ask_wizard_protocols() {
  if [ -n "$WIZ_PROTOCOLS" ]; then
    parse_protocol_answer "$WIZ_PROTOCOLS" && return 0
    WIZ_PROTOCOLS=""
  fi
  while true; do
    show_protocol_picker
    local ans=""
    ask_prompt "$(tr_text select_protocols)" ans
    ans="${ans:-a}"
    if parse_protocol_answer "$ans"; then reset_bad_input; return 0; fi
    msg_warn "$(tr_text invalid_choice)"; note_bad_input
  done
}
ask_wizard_start_port() {
  local need="${#SELECTED_IDX[@]}"
  if [ -n "$WIZ_START_PORT" ] && is_port_number "$WIZ_START_PORT" \
     && ports_free_range "$WIZ_START_PORT" "$need"; then
    return 0
  fi
  while true; do
    local ans=""
    printf '%s (%s %s-%s, %s %s %s): ' \
      "$(tr_text enter_start_port)" "$(tr_text port_range_hint)" \
      "$PORT_MIN" "$PORT_MAX" "$need" \
      "$([ "$LANG_CODE" = C ] && echo "个连续空闲端口" || echo "consecutive free ports")" \
      "$([ "$LANG_CODE" = C ] && echo "，默认" || echo "default") $DEFAULT_START_PORT"
    ask_line "" ans
    ans="${ans:-$DEFAULT_START_PORT}"
    if ! is_port_number "$ans"; then msg_warn "$(tr_text port_bad)"; note_bad_input; continue; fi
    if ! ports_free_range "$ans" "$need"; then msg_warn "$(tr_text port_in_use)"; note_bad_input; continue; fi
    WIZ_START_PORT="$ans"; reset_bad_input; return 0
  done
}
ask_wizard_server() {
  if [ -n "$WIZ_SERVER_ADDR" ] && is_ip_or_domain "$WIZ_SERVER_ADDR"; then return 0; fi
  local def
  def="$(default_server_addr)"
  while true; do
    local ans=""
    ask_line "$(tr_text enter_server) (default: ${def}):" ans
    ans="${ans:-$def}"
    if is_ip_or_domain "$ans"; then WIZ_SERVER_ADDR="$ans"; reset_bad_input; return 0; fi
    msg_warn "$(tr_text domain_bad)"; note_bad_input
  done
}
ask_wizard_uuid() {
  if [ -n "$WIZ_UUID" ]; then
    is_valid_uuid "$WIZ_UUID" && return 0
    WIZ_UUID=""
  fi
  local def
  def="$(make_uuid)"
  while true; do
    local ans=""
    ask_line "$(tr_text enter_uuid) (default: ${def}):" ans
    ans="${ans:-$def}"
    if is_valid_uuid "$ans"; then WIZ_UUID="$ans"; reset_bad_input; return 0; fi
    msg_warn "$(tr_text uuid_bad)"; note_bad_input
  done
}
# Set WIZ_NODE_NAME from a prompt answer. Empty input (just Enter)
# -> the default name ("<J>"); whitespace-only input (e.g. a single
# space) -> empty (no prefix at all); anything else -> the typed
# name as-is. v1.0.16: a space must NOT fall back to the default.
# v1.0.18: the default is "<J>" (with angle brackets).
apply_node_name_input() {
  local ans="$1" def="${2:-<J>}"
  if [ -z "$ans" ]; then
    WIZ_NODE_NAME="$def"
  elif [ -z "${ans//[[:space:]]/}" ]; then
    WIZ_NODE_NAME=""
  else
    WIZ_NODE_NAME="$ans"
  fi
}
# v1.0.47: exit-country flag prefix for CF node names. Clients
# (ShadowRocket) match a flag from the node remark first: a CF
# name containing "WS" was matched as Samoa (country code WS) and
# showed the wrong flag, even though the exit IP never changed.
# Putting the real exit flag emoji at the very front of the name
# wins that match. Only the 4 CF protocols (PROTO_CF) get the
# prefix; direct nodes keep their names untouched. The flag is a
# per-machine setting (menu 6, WIZ_EXIT_FLAG in install.env),
# auto-detected from the exit IP when unset (v1.0.49, see
# ensure_exit_flag); "off" means the user disabled it, and a
# manually pasted flag is never overwritten by detection.
# Prints "<flag> " for a CF protocol when a flag is set, else
# nothing. $1 = protocol index.
exit_flag_for() {
  if [ -n "${WIZ_EXIT_FLAG:-}" ] && [ "$WIZ_EXIT_FLAG" != "off" ] && [ "${PROTO_CF[$1]:-0}" = "1" ]; then
    printf '%s ' "$WIZ_EXIT_FLAG"
  fi
}
# v1.0.47: exit-flag validation, shared by menu 6. The input must
# already be trimmed: one flag emoji (2 regional-indicator
# characters; up to 4 allowed), no spaces, control characters or
# the same metacharacters valid_server_name rejects (the value is
# written into install.env and into link fragments).
valid_exit_flag() {
  local _s="$1"
  [ -n "$_s" ] || return 1
  [ "$(utf8_len "$_s")" -gt 4 ] && return 1
  case "$_s" in *'#'*|*'?'*|*"/"*|*'|'*|*" "*|*"'"*|*'"'*|*'`'*|*'$'*|*"\\"*|*';'*) return 1 ;; esac
  [[ "$_s" =~ [[:cntrl:]] ]] && return 1
  return 0
}
# v1.0.48: flag emoji from a two-letter country code. Regional
# indicator symbols U+1F1E6..U+1F1FF encode in UTF-8 as the four
# bytes F0 9F 87 A6..BF, the last byte being 0xA6 + (letter - A),
# so a flag is just two of those sequences. Prints nothing and
# returns 1 for anything that is not exactly [A-Z]{2}.
flag_from_country_code() {
  local code="$1" a b
  [[ "$code" =~ ^[A-Z]{2}$ ]] || return 1
  a=$(printf '%d' "'${code:0:1}"); b=$(printf '%d' "'${code:1:1}")
  printf "\\360\\237\\207\\$(printf '%03o' $((166 + a - 65)))\\360\\237\\207\\$(printf '%03o' $((166 + b - 65)))"
}
# v1.0.50: reverse of flag_from_country_code, for display. Many
# terminals (FinalShell included) render flag emoji as tofu
# boxes, so menus show the country code next to the flag; the
# code is recovered from the flag's UTF-8 bytes (byte 4 and 8
# are 0xA6 + letter offset). Prints the code, or nothing when
# the value is not a regional-indicator flag.
flag_to_country_code() {
  local flag="$1" b4 b8
  local LC_ALL=C
  [ "${#flag}" = "8" ] || return 1
  b4=$(printf '%d' "'${flag:3:1}"); b8=$(printf '%d' "'${flag:7:1}")
  [ "$b4" -ge 166 ] && [ "$b4" -le 191 ] && [ "$b8" -ge 166 ] && [ "$b8" -le 191 ] || return 1
  printf "\\$(printf '%03o' $((65 + b4 - 166)))\\$(printf '%03o' $((65 + b8 - 166)))"
}
# v1.0.50: common VPS countries by Chinese name, so correcting a
# wrong auto-detected flag never means hunting for a flag emoji
# to paste (which terminals often cannot even display). Menu 6
# also accepts the two-letter code directly for anything not in
# this list. Prints the code, returns 1 for unknown names.
country_code_for_name() {
  case "$1" in
    美国) echo US ;; 英国) echo GB ;; 日本) echo JP ;; 香港) echo HK ;;
    台湾) echo TW ;; 新加坡) echo SG ;; 德国) echo DE ;; 法国) echo FR ;;
    荷兰) echo NL ;; 加拿大) echo CA ;; 澳大利亚|澳洲) echo AU ;; 韩国) echo KR ;;
    印度) echo IN ;; 巴西) echo BR ;; 瑞典) echo SE ;; 瑞士) echo CH ;;
    意大利) echo IT ;; 西班牙) echo ES ;; 波兰) echo PL ;; 芬兰) echo FI ;;
    挪威) echo NO ;; 丹麦) echo DK ;; 爱尔兰) echo IE ;; 奥地利) echo AT ;;
    比利时) echo BE ;; 捷克) echo CZ ;; 匈牙利) echo HU ;; 葡萄牙) echo PT ;;
    希腊) echo GR ;; 土耳其) echo TR ;; 俄罗斯) echo RU ;; 乌克兰) echo UA ;;
    泰国) echo TH ;; 越南) echo VN ;; 马来西亚) echo MY ;; 印度尼西亚|印尼) echo ID ;;
    菲律宾) echo PH ;; 新西兰) echo NZ ;; 南非) echo ZA ;; 墨西哥) echo MX ;;
    阿根廷) echo AR ;; 智利) echo CL ;; 哥伦比亚) echo CO ;; 阿联酋) echo AE ;;
    沙特|沙特阿拉伯) echo SA ;; 以色列) echo IL ;; 埃及) echo EG ;;
    尼日利亚) echo NG ;; 肯尼亚) echo KE ;; 中国) echo CN ;;
    *) return 1 ;;
  esac
}
# v1.0.48: detect the exit country from this server's public
# egress IP. Sets DETECTED_EXIT_IP / _CODE / _FLAG and returns 0;
# returns 1 when no source answers with a valid country code.
# Sources in order: Cloudflare trace, ip-api, ip.sb; each query
# is time-bounded ($1 seconds, default 8) so callers cannot hang.
# The query leaves on the server's own default route, not
# through sing-box, so a WARP or custom-route exit does not skew
# the result.
detect_exit_flag() {
  local timeout="${1:-8}"
  DETECTED_EXIT_IP=""; DETECTED_EXIT_CODE=""; DETECTED_EXIT_FLAG=""
  local body="" ip="" code=""
  body="$(curl -fsS --max-time "$timeout" https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null || true)"
  if [ -n "$body" ]; then
    ip="$(printf '%s\n' "$body" | sed -n 's/^ip=//p' | head -1)"
    code="$(printf '%s\n' "$body" | sed -n 's/^loc=//p' | head -1)"
  fi
  if ! [[ "$code" =~ ^[A-Z]{2}$ ]] || [ "$code" = "XX" ]; then
    body="$(curl -fsS --max-time "$timeout" 'http://ip-api.com/json/?fields=status,countryCode,query' 2>/dev/null || true)"
    ip=""; code=""
    if [ -n "$body" ]; then
      code="$(printf '%s' "$body" | sed -n 's/.*"countryCode"[[:space:]]*:[[:space:]]*"\([A-Z][A-Z]\)".*/\1/p')"
      ip="$(printf '%s' "$body" | sed -n 's/.*"query"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
    fi
  fi
  if ! [[ "$code" =~ ^[A-Z]{2}$ ]]; then
    body="$(curl -fsS --max-time "$timeout" https://api.ip.sb/geoip 2>/dev/null || true)"
    ip=""; code=""
    if [ -n "$body" ]; then
      code="$(printf '%s' "$body" | sed -n 's/.*"country_code"[[:space:]]*:[[:space:]]*"\([A-Z][A-Z]\)".*/\1/p')"
      ip="$(printf '%s' "$body" | sed -n 's/.*"ip"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
    fi
  fi
  [[ "$code" =~ ^[A-Z]{2}$ ]] || return 1
  DETECTED_EXIT_IP="$ip"
  DETECTED_EXIT_CODE="$code"
  DETECTED_EXIT_FLAG="$(flag_from_country_code "$code")"
  [ -n "$DETECTED_EXIT_FLAG" ] || return 1
  return 0
}
# v1.0.49: persist WIZ_EXIT_FLAG into install.env with a targeted
# line update. save_install_env cannot be used from export_list:
# it rewrites selected.env / ports.env from globals that export
# never loaded, which would clobber them. This touches only the
# one line (append when absent, replace when present) and keeps
# the file at mode 600 like save_install_env does.
save_exit_flag() {
  local f="${SB_HOME}/install.env"
  [ -s "$f" ] || return 1
  local line="WIZ_EXIT_FLAG='$(sq_escape "$WIZ_EXIT_FLAG")'"
  if grep -q '^WIZ_EXIT_FLAG=' "$f" 2>/dev/null; then
    local tmp="${f}.tmp.$$"
    grep -v '^WIZ_EXIT_FLAG=' "$f" > "$tmp" && printf '%s\n' "$line" >> "$tmp" && mv "$tmp" "$f" || { rm -f "$tmp"; return 1; }
  else
    printf '%s\n' "$line" >> "$f" || return 1
  fi
  chmod 600 "$f" 2>/dev/null || true
  return 0
}
# v1.0.49: automatic exit flag, minimal human intervention. When
# the flag has never been set (empty: fresh install, or an older
# install.env without the line), detect it from the exit IP,
# save it, and say what was detected so a wrong result (broadcast
# or misregistered IP) is visible and can be corrected by pasting
# a flag in menu 6. A saved flag — detected or manual — and the
# explicit "off" are never overwritten, and detection runs only
# while unset, so exports stay offline once the flag exists.
# Detection failure changes nothing and is retried on the next
# export. $1 = per-source timeout seconds (default 8).
ensure_exit_flag() {
  [ -n "${WIZ_EXIT_FLAG:-}" ] && return 0
  detect_exit_flag "${1:-8}" || return 1
  WIZ_EXIT_FLAG="$DETECTED_EXIT_FLAG"
  save_exit_flag || true
  local detected_line=""
  printf -v detected_line "$(tr_text exit_flag_detected)" "${DETECTED_EXIT_IP:-?}" "$DETECTED_EXIT_CODE" "$DETECTED_EXIT_FLAG"
  msg_info "$detected_line"
  return 0
}
# Combine a node name and a protocol name for display. When the node
# name is empty (or whitespace-only), the result is just the protocol
# name — no leading space. v1.0.16. The optional third argument is
# the protocol index: CF protocols get the exit-flag prefix
# (v1.0.47) so Clash / sing-box names match the link names.
display_name_for() {
  local n="$1" p="$2" idx="${3:-}" flag=""
  [ -n "$idx" ] && flag="$(exit_flag_for "$idx")"
  if [ -z "${n//[[:space:]]/}" ]; then printf '%s%s' "$flag" "$p"; else printf '%s%s %s' "$flag" "$n" "$p"; fi
}
# v1.0.43: server-name validation, shared by the install wizard
# and menu 6 so the two can never drift apart. The input must
# already be trimmed (see trim_server_name): non-empty, at most 20
# characters (utf8_len), no '#', '?', '/', '|', spaces or control
# characters.
trim_server_name() {
  printf '%s' "$1" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//'
}
valid_server_name() {
  local _s="$1"
  [ -n "$_s" ] || return 1
  [ "$(utf8_len "$_s")" -gt 20 ] && return 1
  # v1.0.44: also reject shell metacharacters. The name is written
  # into install.env (single-quoted, escaped on write) and into
  # subscription URL fragments; a quote / backtick / $ / backslash
  # / semicolon has no business in a server name.
  case "$_s" in *'#'*|*'?'*|*"/"*|*'|'*|*" "*|*"'"*|*'"'*|*'`'*|*'$'*|*"\\"*|*';'*) return 1 ;; esac
  [[ "$_s" =~ [[:cntrl:]] ]] && return 1
  return 0
}
# v1.0.43: ask for the server name in the fresh-install wizard.
# Required, no default: an empty or whitespace-only answer is
# warned and re-asked until a valid name is given (note_bad_input
# stops the install after 5 failures instead of looping forever on
# a broken terminal). Already set (flags / config file / a previous
# run) -> return at once and never ask again. Called only from
# run_install(), first among the wizard prompts; never on upgrade,
# --post-update, menu open or export_list.
ask_wizard_server_name() {
  if [ -n "$WIZ_SERVER_NAME" ]; then return 0; fi
  while true; do
    local ans=""
    ask_line "$(tr_text enter_server_name_wizard):" ans
    ans="$(trim_server_name "$ans")"
    if valid_server_name "$ans"; then WIZ_SERVER_NAME="$ans"; reset_bad_input; return 0; fi
    msg_warn "$(tr_text server_name_bad)"; note_bad_input
  done
}
ask_wizard_node_name() {
  if [ -n "$WIZ_NODE_NAME" ]; then return 0; fi
  local def="<J>"
  local ans=""
  ask_line "$(tr_text enter_node_name) (default: ${def}):" ans
  apply_node_name_input "$ans" "$def"
}
ask_wizard_fingerprint() {
  if [ -n "$WIZ_FINGERPRINT" ]; then return 0; fi
  c_green "$(tr_text choose_fingerprint):"
  printf -v line '  1. chrome (default)'; c_yellow "$line"
  printf -v line '  2. firefox'; c_yellow "$line"
  local ans=""
  ask_choice ans
  case "$ans" in
    2) WIZ_FINGERPRINT="firefox" ;;
    *) WIZ_FINGERPRINT="chrome" ;;
  esac
}
# $1 (optional): the current CDN, shown with a marker in the list.
# When given, an empty answer keeps it instead of resetting to the
# default (v1.0.15: in menu 5 the old code cleared WIZ_CDN first, so
# pressing Enter silently switched the CDN to the default).
ask_wizard_cdn() {
  local current="${1:-}"
  # Only needed when a Cloudflare (CF) protocol is selected.
  has_cf_protocol || return 0
  if [ -n "$WIZ_CDN" ]; then return 0; fi
  c_green "$(tr_text enter_cdn):"
  local i line
  for ((i = 0; i < ${#CDN_CANDIDATES[@]}; i++)); do
    line="  $((i + 1)). ${CDN_CANDIDATES[$i]}"
    if [ -n "$current" ] && [ "${CDN_CANDIDATES[$i]}" = "$current" ]; then
      line="$line$(tr_text cdn_current)"
    fi
    c_yellow "$line"
  done
  local ans=""
  ask_choice ans
  if [[ "$ans" =~ ^[0-9]+$ ]] && [ "$ans" -ge 1 ] && [ "$ans" -le "${#CDN_CANDIDATES[@]}" ]; then
    WIZ_CDN="${CDN_CANDIDATES[$((ans - 1))]}"
  elif [ -n "$ans" ]; then
    WIZ_CDN="$ans"
  else
    # Empty answer: keep the current CDN when one was passed in
    # (menu 5); otherwise the install-wizard default.
    if [ -n "$current" ]; then WIZ_CDN="$current"; else WIZ_CDN="$DEFAULT_CDN_HOST"; fi
  fi
}
ask_wizard_hy2() {
  proto_selected 0 || return 0
  # Realm: only ask when not preset.
  if [ -z "$WIZ_HY2_REALM" ]; then
    if ask_yes_no "$(tr_text choose_hy2_realm)" "n"; then WIZ_HY2_REALM="yes"; else WIZ_HY2_REALM="no"; fi
  fi
  # Bandwidth (upload/download, Mbps). Asked once; Enter = 200/1000.
  if [ -z "$WIZ_HY2_UP" ] || [ -z "$WIZ_HY2_DOWN" ]; then
    local bw=""
    ask_line "$(tr_text enter_hy2_bandwidth):" bw
    bw="${bw:-200/1000}"
    if [[ "$bw" =~ ^([0-9]+)/([0-9]+)$ ]]; then
      WIZ_HY2_UP="${BASH_REMATCH[1]}"; WIZ_HY2_DOWN="${BASH_REMATCH[2]}"
    elif [[ "$bw" =~ ^[0-9]+$ ]]; then
      WIZ_HY2_UP="$bw"; WIZ_HY2_DOWN="$bw"
    else
      WIZ_HY2_UP="200"; WIZ_HY2_DOWN="1000"
    fi
  fi
  # Port hopping, one step: the range is asked right here, in the
  # middle of the install wizard. Enter = skip, no port hopping.
  if [ -z "${WIZ_HY2_HOP_SET:-}" ]; then
    c_bold "$(tr_text hop_explain)"
    local ans=""
    while true; do
      ask_line "$(tr_text enter_hop_range):" ans
      if [ -z "$ans" ]; then WIZ_HY2_HOP=""; WIZ_HY2_HOP_SET="1"; break; fi
      ans="${ans//-/:}"
      if [[ "$ans" =~ ^([0-9]+):([0-9]+)$ ]] && [ "${BASH_REMATCH[1]}" -ge "$HOP_MIN" ] \
         && [ "${BASH_REMATCH[2]}" -le "$HOP_MAX" ] && [ "${BASH_REMATCH[1]}" -lt "${BASH_REMATCH[2]}" ]; then
        WIZ_HY2_HOP="$ans"; WIZ_HY2_HOP_SET="1"; break
      fi
      msg_warn "$(tr_text invalid_choice)"; note_bad_input
    done
  fi
}
ask_wizard_argo() {
  # Only relevant when a Cloudflare (CF) protocol is selected
  # (0-based 7-10).
  has_cf_protocol || return 0
  c_bold "$(tr_text argo_guide)"
  printf '%s\n' ""
  # Already answered try/token: do not ask again. A stale "no" from a
  # core-only install is asked again here (fresh install wizard).
  if [ "$WIZ_ARGO" = "try" ] || [ "$WIZ_ARGO" = "token" ]; then return 0; fi
  c_green "$(tr_text choose_argo_type):"
  local line
  printf -v line '  %s' "$(tr_text argo_try)"; c_yellow "$line"
  printf -v line '  %s' "$(tr_text argo_token)"; c_yellow "$line"
  printf -v line '  %s' "$(tr_text argo_none)"; c_yellow "$line"
  local ans=""
  ask_choice ans
  case "$ans" in
    2) WIZ_ARGO="token" ;;
    3) WIZ_ARGO="no" ;;
    *) WIZ_ARGO="try" ;;
  esac
  if [ "$WIZ_ARGO" = "token" ] && [ -z "$WIZ_ARGO_AUTH" ]; then
    # v1.0.24 (Batch B, H-8/H-9): validated prompt (up to 6
    # attempts; empty / malformed input never reaches setup_argo).
    # An API token (30-69 chars) creates the tunnel through the
    # Cloudflare API instead of being written as a tunnel token.
    local api_tries=0
    while true; do
      if ! prompt_argo_auth; then
        # Validation failed: abort the Argo step instead of
        # installing with a bad/empty credential.
        WIZ_ARGO="no"; WIZ_ARGO_AUTH=""
        return 0
      fi
      [ "${ARGO_AUTH_KIND:-}" = "api" ] || break
      api_tries=$((api_tries + 1))
      if argo_api_create_flow "$WIZ_ARGO_AUTH"; then break; fi
      if [ "$api_tries" -ge 3 ]; then
        msg_warn "$(tr_text argo_api_failed)"
        WIZ_ARGO="no"; WIZ_ARGO_AUTH=""
        return 0
      fi
      msg_warn "$(tr_text argo_api_failed)"
      # Loop: re-prompt for a fresh credential (bounded by api_tries).
    done
  fi
}

# ---------------------------------------------------------------------------
# 9. Configuration files (JSON, built with jq where practical)
# ---------------------------------------------------------------------------
# Write one inbound file per selected protocol into $SB_CONF_DIR.
# Files are named NN_<tag>_inbounds.json so the order is stable.
write_base_config() {
  mkdir -p "$SB_CONF_DIR"
  local api_port
  api_port="$(find_free_port_from 9090)"
  cat > "${SB_CONF_DIR}/00_base.json" <<EOF
{
  "log": { "level": "info", "timestamp": true },
  "dns": {
    "servers": [
      { "tag": "dns-remote", "type": "https", "server": "1.1.1.1" }
    ],
    "final": "dns-remote"
  },
  "ntp": { "enabled": true, "server": "time.apple.com" }
}
EOF
  # Note: the "dns" outbound type was removed in sing-box 1.13, so
  # DNS traffic is handled with a hijack-dns rule action instead.
  cat > "${SB_CONF_DIR}/02_outbounds.json" <<'EOF'
{
  "outbounds": [
    { "type": "direct", "tag": "direct" },
    { "type": "block", "tag": "block" }
  ]
}
EOF
  # v1.0.24 (Batch C): WARP endpoint (WireGuard warp-ep) when TUN
  # exists and credentials are stored; a stale endpoint is removed
  # so a half-configured WARP never breaks `sing-box check`.
  write_warp_endpoint || true
  # v1.0.24 (Batch C): one-time migration — custom rules written
  # into 03_route.json by older versions move to 08_custom_route.json.
  migrate_legacy_custom_routes || true
  cat > "${SB_CONF_DIR}/03_route.json" <<'EOF'
{
  "route": {
    "rules": [
      { "action": "sniff" },
      { "protocol": "dns", "action": "hijack-dns" },
      { "ip_is_private": true, "outbound": "direct" }
    ],
    "final": "direct",
    "default_domain_resolver": "dns-remote",
    "default_http_client": "http-client-direct",
    "auto_detect_interface": true
  }
}
EOF
  # v1.0.24 (Batch C, H-13): sing-box 1.16 removes the implicit
  # default HTTP client; remote rule_set downloads need an explicit
  # one (referenced by route.default_http_client above).
  cat > "${SB_CONF_DIR}/07_http_clients.json" <<'EOF'
{
  "http_clients": [
    { "tag": "http-client-direct", "detour": "direct" }
  ]
}
EOF
  cat > "${SB_CONF_DIR}/04_experimental.json" <<EOF
{
  "experimental": {
    "clash_api": { "external_controller": "127.0.0.1:${api_port}", "external_ui": "ui" },
    "cache_file": { "enabled": true }
  }
}
EOF
  printf '%s' "$api_port" > "${SB_HOME}/clash_api_port"
}
# Reality key pair via the sing-box binary itself.
generate_reality_keys() {
  if [ -n "$WIZ_REALITY_PRIV" ]; then
    REALITY_PRIV_KEY="$WIZ_REALITY_PRIV"
  else
    msg_info "$(tr_text generating_keys)"
    local out=""
    out="$("$SB_BIN" generate reality-keypair 2>/dev/null || true)"
    REALITY_PRIV_KEY="$(printf '%s' "$out" | awk '/PrivateKey/{print $2}')"
    REALITY_PUB_KEY="$(printf '%s' "$out" | awk '/PublicKey/{print $2}')"
    if [ -z "$REALITY_PRIV_KEY" ]; then
      # Fallback: random base64 key material; the public key is derived
      # by sing-box on first check, so we store the private key and let
      # export_list derive the public key from the binary output.
      REALITY_PRIV_KEY="$(head -c 32 /dev/urandom | base64 | tr -d '\n' | tr '/+' '_-')"
      REALITY_PUB_KEY=""
    fi
  fi
  if [ -z "$REALITY_PUB_KEY" ] && [ -n "$REALITY_PRIV_KEY" ]; then
    # sing-box can print the public key for a private key via generate.
    REALITY_PUB_KEY="$(printf '%s' "$REALITY_PRIV_KEY" | "$SB_BIN" generate reality-keypair --private-key - 2>/dev/null | awk '/PublicKey/{print $2}')"
  fi
  printf '%s' "$REALITY_PRIV_KEY" > "${SB_HOME}/reality_private.key"
  printf '%s' "$REALITY_PUB_KEY" > "${SB_HOME}/reality_public.key"
}
# One inbound JSON object per protocol, written with jq so quoting is safe.
# Arguments: protocol index, port, uuid, node name.
# Indexes follow the final 19-protocol order (see PROTO_NAMES).
# Replaced protocols: 11 is Shadowsocks 2022 AES-256 (the requested
# Shadowsocks + WebSocket has no transport field in official sing-box),
# 10 is Trojan + HTTP (the requested XHTTP transport does not exist
# in official sing-box; HTTP is the supported equivalent).
# v1.0.20: check whether the TCP brutal kernel module is loaded
# (same logic as the reference implementation). Sets IS_BRUTAL=true
# only when the module is present (lsmod) or can be loaded
# (modprobe); otherwise false.
# The CF inbounds bake ${IS_BRUTAL} into their multiplex block, so
# a machine without the module gets brutal off, exactly like
# the reference script — never assume it is available.
check_brutal() {
  IS_BRUTAL=false && command -v lsmod >/dev/null 2>&1 && lsmod 2>/dev/null | grep -q 'brutal' && IS_BRUTAL=true
  [ "$IS_BRUTAL" = 'false' ] && command -v modprobe >/dev/null 2>&1 && modprobe brutal 2>/dev/null && IS_BRUTAL=true
}
write_inbound() {
  local idx="$1" port="$2" uuid="$3" node="$4"
  local tag="${PROTO_TAGS[$idx]}" file=""
  local jq
  jq="$(jq_bin)"
  # v1.0.20: refresh the brutal flag at every config write, so the
  # CF multiplex blocks always reflect the current kernel state.
  check_brutal
  file="$(printf '%s/01_%s_inbounds.json' "$SB_CONF_DIR" "$tag")"
  local sni="${WIZ_SNI:-$DEFAULT_TLS_HOST}" fp="${WIZ_FINGERPRINT:-$DEFAULT_FINGERPRINT}"
  case "$idx" in
    0) # Hysteria2 (no server-side bandwidth cap: up/down are
      # client-declared values in the subscription only, v1.0.24)
      HY2_SECRET="${HY2_SECRET:-$(make_password 16)}"
      # v1.0.39: multi-user — admin password + every ENABLED customer's Hy2 password.
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --argjson passes "$(cust_passwords_json "$tag" HY2)" \
        --argjson ignore "${WIZ_HY2_IGNORE:-false}" \
        '{inbounds: [{type: "hysteria2", tag: $tag, listen: "::", listen_port: $port,
          users: [$passes[] | {password: .}],
          ignore_client_bandwidth: $ignore,
          tls: {enabled: true, alpn: ["h3"],
            certificate_path: "/etc/sing-box/cert.pem", key_path: "/etc/sing-box/key.pem"}}]}' > "$file"
      # v1.0.24 (Batch C): Realm — only when enabled, and nothing
      # else in this inbound changes. The realm block is the
      # reference shape (realm.hy2.io rendezvous); realm_id is the
      # node UUID. Verified against `sing-box check` on 1.14.4.
      if [ "${WIZ_HY2_REALM:-no}" = "yes" ]; then
        "$jq" --arg rid "$uuid" \
          '.inbounds[0].realm = {"server_url": "https://realm.hy2.io", "token": "public", "realm_id": $rid, "stun_servers": ["turn.cloudflare.com:3478", "stun.nextcloud.com:3478", "stun.sip.us:3478", "global.stun.twilio.com:3478"]}' \
          "$file" > "${SB_TMP}/hy2.json" && mv "${SB_TMP}/hy2.json" "$file"
      fi
      ;;
    1) # VLESS + Reality (no Vision flow)
      # v1.0.39: multi-user — admin UUID + every ENABLED customer's UUID.
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --argjson uuids "$(cf_uuids_json "$tag")" \
        --arg sni "$sni" --arg fp "$fp" --arg priv "$REALITY_PRIV_KEY" \
        '{inbounds: [{type: "vless", tag: $tag, listen: "::", listen_port: $port,
          users: [$uuids[] | {uuid: .}],
          tls: {enabled: true, server_name: $sni,
            reality: {enabled: true, handshake: {server: $sni, server_port: 443},
              private_key: $priv, short_id: [""]},
            alpn: ["h2", "http/1.1"]}}]}' > "$file"
      ;;
    2) # VLESS + Reality (Vision) / XTLS + Reality
      # v1.0.24: starts with a complete multiplex block (Vision mode,
      # so enabled/padding are false; the toggle flips all three
      # fields together, leaving no residue).
      # v1.0.39: multi-user — admin UUID + every ENABLED customer's UUID.
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --argjson uuids "$(cf_uuids_json "$tag")" \
        --arg sni "$sni" --arg fp "$fp" --arg priv "$REALITY_PRIV_KEY" \
        --argjson brutal_enabled "${IS_BRUTAL:-false}" \
        '{inbounds: [{type: "vless", tag: $tag, listen: "::", listen_port: $port,
          users: [$uuids[] | {uuid: ., flow: "xtls-rprx-vision"}],
          multiplex: ({enabled: false, padding: false} + (if $brutal_enabled then {brutal: {enabled: false, up_mbps: 1000, down_mbps: 1000}} else {} end)),
          tls: {enabled: true, server_name: $sni,
            reality: {enabled: true, handshake: {server: $sni, server_port: 443},
              private_key: $priv, short_id: [""]},
            alpn: ["h2", "http/1.1"]}}]}' > "$file"
      ;;
    3) # AnyTLS
      # v1.0.39: multi-user — admin UUID + every ENABLED customer's UUID (as password).
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --argjson uuids "$(cf_uuids_json "$tag")" \
        '{inbounds: [{type: "anytls", tag: $tag, listen: "::", listen_port: $port,
          users: [$uuids[] | {name: "user", password: .}],
          tls: {enabled: true, alpn: ["h2", "http/1.1"],
            certificate_path: "/etc/sing-box/cert.pem", key_path: "/etc/sing-box/key.pem"}}]}' > "$file"
      ;;
    4) # TUIC
      TUIC_PASSWORD="${TUIC_PASSWORD:-$(make_password 12)}"
      # v1.0.39: multi-user — admin (UUID, password) + every ENABLED customer's (UUID, password).
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --argjson pairs "$(cust_pairs_json "$tag" TUIC uuid)" \
        '{inbounds: [{type: "tuic", tag: $tag, listen: "::", listen_port: $port,
          users: $pairs,
          congestion_control: "bbr",
          tls: {enabled: true, alpn: ["h3"],
            certificate_path: "/etc/sing-box/cert.pem", key_path: "/etc/sing-box/key.pem"}}]}' > "$file"
      ;;
    5) # Trojan
      TROJAN_PASSWORD="${TROJAN_PASSWORD:-$(make_password 16)}"
      # v1.0.39: multi-user — admin password + every ENABLED customer's Trojan password.
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --argjson passes "$(cf_trojan_passwords_json "$tag")" \
        --argjson brutal_enabled "${IS_BRUTAL:-false}" \
        '{inbounds: [{type: "trojan", tag: $tag, listen: "::", listen_port: $port,
          users: [$passes[] | {password: .}],
          multiplex: ({enabled: true, padding: true} + (if $brutal_enabled then {brutal: {enabled: true, up_mbps: 1000, down_mbps: 1000}} else {} end)),
          tls: {enabled: true, alpn: ["http/1.1"],
            certificate_path: "/etc/sing-box/cert.pem", key_path: "/etc/sing-box/key.pem"}}]}' > "$file"
      ;;
    6) # Shadowsocks (2022-blake3-aes-128-gcm)
      SS_PASSWORD="${SS_PASSWORD:-$(make_ss_key)}"
      # v1.0.39: multi-user — admin key stays the top-level
      # password; a users entry per user (name = their UUID).
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --arg pass "$SS_PASSWORD" \
        --argjson pairs "$(cust_pairs_json "$tag" SS name)" \
        --argjson brutal_enabled "${IS_BRUTAL:-false}" \
        '{inbounds: [{type: "shadowsocks", tag: $tag, listen: "::", listen_port: $port,
          method: "2022-blake3-aes-128-gcm", password: $pass, users: $pairs,
          multiplex: ({enabled: true, padding: true} + (if $brutal_enabled then {brutal: {enabled: true, up_mbps: 1000, down_mbps: 1000}} else {} end))}]}' > "$file"
      ;;
    # v1.0.24 (H-19): the four CF inbounds listen on 127.0.0.1 only,
    # so they are reachable solely via the local nginx reverse proxy
    # and never directly from the internet.
    7) # VLESS + WebSocket + TLS (CF, behind nginx)
      # v1.0.27: multi-user — admin UUID + every ENABLED customer's UUID.
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --argjson uuids "$(cf_uuids_json "$tag")" \
        --argjson brutal_enabled "${IS_BRUTAL:-false}" \
        '{inbounds: [{type: "vless", tag: $tag, listen: "127.0.0.1", listen_port: $port,
          users: [$uuids[] | {uuid: ., flow: ""}],
          tls: {enabled: true, min_version: "1.3", max_version: "1.3", alpn: ["http/1.1"],
            certificate_path: "/etc/sing-box/cert.pem", key_path: "/etc/sing-box/key.pem"},
          multiplex: {enabled: true, padding: true, brutal: {enabled: $brutal_enabled, up_mbps: 1000, down_mbps: 1000}},
          transport: {type: "ws", path: "/vless-ws-tls", max_early_data: 2560, early_data_header_name: "Sec-WebSocket-Protocol"}}]}' > "$file"
      ;;
    8) # Trojan + WebSocket (CF, behind nginx)
      TROJAN_PASSWORD="${TROJAN_PASSWORD:-$(make_password 16)}"
      # v1.0.27: multi-user — admin password + every ENABLED customer's password.
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --argjson passes "$(cf_trojan_passwords_json "$tag")" \
        --argjson brutal_enabled "${IS_BRUTAL:-false}" \
        '{inbounds: [{type: "trojan", tag: $tag, listen: "127.0.0.1", listen_port: $port,
          users: [$passes[] | {password: .}],
          tls: {enabled: true, min_version: "1.3", max_version: "1.3", alpn: ["http/1.1"],
            certificate_path: "/etc/sing-box/cert.pem", key_path: "/etc/sing-box/key.pem"},
          multiplex: {enabled: true, padding: true, brutal: {enabled: $brutal_enabled, up_mbps: 1000, down_mbps: 1000}},
          transport: {type: "ws", path: "/trojan-ws", max_early_data: 2560, early_data_header_name: "Sec-WebSocket-Protocol"}}]}' > "$file"
      ;;
    9) # VMess + WebSocket + TLS (CF, behind nginx)
      # v1.0.19: no TLS on this inbound — nginx proxies to it over
      # plain HTTP; the client still connects
      # with TLS to the Cloudflare edge, so the links are unchanged.
      # v1.0.27: multi-user — admin UUID + every ENABLED customer's UUID.
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --argjson uuids "$(cf_uuids_json "$tag")" \
        --argjson brutal_enabled "${IS_BRUTAL:-false}" \
        '{inbounds: [{type: "vmess", tag: $tag, listen: "127.0.0.1", listen_port: $port,
          users: [$uuids[] | {uuid: ., alterId: 0}],
          multiplex: {enabled: true, padding: true, brutal: {enabled: $brutal_enabled, up_mbps: 1000, down_mbps: 1000}},
          transport: {type: "ws", path: "/vmess-ws-tls", max_early_data: 2560, early_data_header_name: "Sec-WebSocket-Protocol"}}]}' > "$file"
      ;;
    10) # Trojan + HTTP (CF, behind nginx; replacement for Trojan + XHTTP)
      TROJAN_PASSWORD="${TROJAN_PASSWORD:-$(make_password 16)}"
      # v1.0.27: multi-user — admin password + every ENABLED customer's password.
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --argjson passes "$(cf_trojan_passwords_json "$tag")" \
        --argjson brutal_enabled "${IS_BRUTAL:-false}" \
        '{inbounds: [{type: "trojan", tag: $tag, listen: "127.0.0.1", listen_port: $port,
          users: [$passes[] | {password: .}],
          tls: {enabled: true, min_version: "1.3", max_version: "1.3", alpn: ["http/1.1"],
            certificate_path: "/etc/sing-box/cert.pem", key_path: "/etc/sing-box/key.pem"},
          multiplex: {enabled: true, padding: true, brutal: {enabled: $brutal_enabled, up_mbps: 1000, down_mbps: 1000}},
          transport: {type: "http", path: "/trojan-http"}}]}' > "$file"
      ;;
    11) # Shadowsocks 2022 AES-256 (replacement for Shadowsocks + WebSocket; direct-only, not CF — v1.0.10)
      SS256_PASSWORD="${SS256_PASSWORD:-$(make_ss_key_256)}"
      # v1.0.39: multi-user — admin key stays the top-level
      # password; a users entry per user (name = their UUID).
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --arg pass "$SS256_PASSWORD" \
        --argjson pairs "$(cust_pairs_json "$tag" SS256 name)" \
        '{inbounds: [{type: "shadowsocks", tag: $tag, listen: "::", listen_port: $port,
          method: "2022-blake3-aes-256-gcm", password: $pass, users: $pairs}]}' > "$file"
      ;;
    12) # VLESS + WebSocket + Reality
      # v1.0.39: multi-user — admin UUID + every ENABLED customer's UUID.
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --argjson uuids "$(cf_uuids_json "$tag")" \
        --arg sni "$sni" --arg fp "$fp" --arg priv "$REALITY_PRIV_KEY" \
        '{inbounds: [{type: "vless", tag: $tag, listen: "::", listen_port: $port,
          users: [$uuids[] | {uuid: .}],
          tls: {enabled: true, server_name: $sni,
            reality: {enabled: true, handshake: {server: $sni, server_port: 443},
              private_key: $priv, short_id: [""]},
            alpn: ["h2", "http/1.1"]},
          transport: {type: "ws", path: "/vless-ws-reality"}}]}' > "$file"
      ;;
    13) # VLESS + TCP + TLS (Vision)
      # v1.0.39: multi-user — admin UUID + every ENABLED customer's UUID.
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --argjson uuids "$(cf_uuids_json "$tag")" \
        --arg sni "$sni" --arg fp "$fp" \
        '{inbounds: [{type: "vless", tag: $tag, listen: "::", listen_port: $port,
          users: [$uuids[] | {uuid: ., flow: "xtls-rprx-vision"}],
          tls: {enabled: true, server_name: $sni, alpn: ["h2", "http/1.1"],
            certificate_path: "/etc/sing-box/cert.pem", key_path: "/etc/sing-box/key.pem"}}]}' > "$file"
      ;;
    14) # Trojan + Reality
      TROJAN_PASSWORD="${TROJAN_PASSWORD:-$(make_password 16)}"
      # v1.0.39: multi-user — admin password + every ENABLED customer's Trojan password.
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --argjson passes "$(cf_trojan_passwords_json "$tag")" \
        --arg sni "$sni" --arg fp "$fp" --arg priv "$REALITY_PRIV_KEY" \
        '{inbounds: [{type: "trojan", tag: $tag, listen: "::", listen_port: $port,
          users: [$passes[] | {password: .}],
          tls: {enabled: true, server_name: $sni,
            reality: {enabled: true, handshake: {server: $sni, server_port: 443},
              private_key: $priv, short_id: [""]},
            alpn: ["h2", "http/1.1"]}}]}' > "$file"
      ;;
    15) # Shadowsocks 2022 (2022-blake3-aes-128-gcm, own key)
      SS2022_PASSWORD="${SS2022_PASSWORD:-$(make_ss_key)}"
      # v1.0.39: multi-user — admin key stays the top-level
      # password; a users entry per user (name = their UUID).
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --arg pass "$SS2022_PASSWORD" \
        --argjson pairs "$(cust_pairs_json "$tag" SS2022 name)" \
        '{inbounds: [{type: "shadowsocks", tag: $tag, listen: "::", listen_port: $port,
          method: "2022-blake3-aes-128-gcm", password: $pass, users: $pairs}]}' > "$file"
      ;;
    16) # H2 + Reality
      # v1.0.39: multi-user — admin UUID + every ENABLED customer's UUID.
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --argjson uuids "$(cf_uuids_json "$tag")" \
        --arg sni "$sni" --arg fp "$fp" --arg priv "$REALITY_PRIV_KEY" \
        --argjson brutal_enabled "${IS_BRUTAL:-false}" \
        '{inbounds: [{type: "vless", tag: $tag, listen: "::", listen_port: $port,
          users: [$uuids[] | {uuid: .}],
          multiplex: ({enabled: true, padding: true} + (if $brutal_enabled then {brutal: {enabled: true, up_mbps: 1000, down_mbps: 1000}} else {} end)),
          tls: {enabled: true, server_name: $sni, alpn: ["h2"],
            reality: {enabled: true, handshake: {server: $sni, server_port: 443},
              private_key: $priv, short_id: [""]}},
          transport: {type: "http"}}]}' > "$file"
      ;;
    17) # gRPC + Reality
      # v1.0.39: multi-user — admin UUID + every ENABLED customer's UUID.
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --argjson uuids "$(cf_uuids_json "$tag")" \
        --arg sni "$sni" --arg priv "$REALITY_PRIV_KEY" \
        --argjson brutal_enabled "${IS_BRUTAL:-false}" \
        '{inbounds: [{type: "vless", tag: $tag, listen: "::", listen_port: $port,
          users: [$uuids[] | {uuid: .}],
          multiplex: ({enabled: true, padding: true} + (if $brutal_enabled then {brutal: {enabled: true, up_mbps: 1000, down_mbps: 1000}} else {} end)),
          tls: {enabled: true, server_name: $sni,
            reality: {enabled: true, handshake: {server: $sni, server_port: 443},
              private_key: $priv, short_id: [""]}},
          transport: {type: "grpc", service_name: "grpc"}}]}' > "$file"
      ;;
    18) # AnyTLS + Reality
      # v1.0.39: multi-user — admin UUID + every ENABLED customer's UUID (as password).
      "$jq" -n \
        --arg tag "$tag" --argjson port "$port" --argjson uuids "$(cf_uuids_json "$tag")" \
        --arg sni "$sni" --arg priv "$REALITY_PRIV_KEY" \
        '{inbounds: [{type: "anytls", tag: $tag, listen: "::", listen_port: $port,
          users: [$uuids[] | {name: "user", password: .}],
          tls: {enabled: true, server_name: $sni,
            reality: {enabled: true, handshake: {server: $sni, server_port: 443},
              private_key: $priv, short_id: [""]},
            alpn: ["h2", "http/1.1"]}}]}' > "$file"
      ;;
  esac
  printf '%s=%s\n' "$tag" "$port" >> "${SB_HOME}/ports.env"
}
# Self-signed certificate for TLS inbounds that need one.
make_self_signed_cert() {
  if [ -s /etc/sing-box/cert.pem ] && [ -s /etc/sing-box/key.pem ]; then return 0; fi
  if ! command -v openssl >/dev/null 2>&1; then
    install_deps openssl
  fi
  # v1.0.24 (H-26): EC P-256 with subjectAltName for the configured
  # SNI/TLS server name, 36500 days. Existing installs keep their
  # current certificate (generated only when missing); to pick up
  # the new one, delete /etc/sing-box/cert.pem + key.pem and
  # re-run the install / menu 8 so the cert is regenerated.
  local _tls_host="${WIZ_SNI:-$DEFAULT_TLS_HOST}"
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 36500 \
    -keyout /etc/sing-box/key.pem -out /etc/sing-box/cert.pem \
    -subj "/CN=${_tls_host}" -addext "subjectAltName=DNS:${_tls_host}" >/dev/null 2>&1 || true
}
# v1.0.24 (H-21): subscription URL prefix. The UUID acts as the
# subscription password, so every subscription path is
# /<UUID>/sub[/...]. An empty UUID (should not happen after
# install — the wizard always generates one) falls back to the
# legacy /sub path rather than emitting a broken `//sub`.
sub_prefix() {
  if [ -n "${WIZ_UUID:-}" ]; then printf '/%s/sub' "$WIZ_UUID"; else printf '/sub'; fi
}
# v1.0.43: subscription profile name. Proxy clients (Shadowrocket,
# Clash/Mihomo, sing-box, V2RayNG, ...) use the URL fragment after
# '#' as the subscription's display name, so the imported
# subscription shows the server name (DD / CC / Oracle) instead of
# a bare URL. The fragment is never sent to the server, so it
# changes nothing server-side — nginx, the health checks and the
# tunnel test all keep using fragment-free URLs. Empty server name
# = old behaviour (no fragment at all).
# Clean one fragment part: strip '#', '?', '/', newlines, tabs and
# control characters; spaces become '-'.
frag_clean() {
  local s="$1"
  s="$(printf '%s' "$s" | tr -d '#?/' | tr -d '\n\r\t' | tr -d '[:cntrl:]' | tr ' ' '-')"
  printf '%s' "$s"
}
# Admin subscription fragment: "#<server-name>", or "" when no
# server name is set.
sub_name_fragment() {
  local _s
  _s="$(frag_clean "${WIZ_SERVER_NAME:-}")"
  if [ -n "$_s" ]; then printf '#%s' "$_s"; else printf ''; fi
}
# Customer subscription fragment: "#<server-name>-<customer-name>",
# or "" when no server name is set. The customer part is cleaned
# (spaces become '-'), so e.g. server CC + customer 测试A gives
# "#CC-测试A". A customer name that cleans to empty falls back to
# just "#<server-name>".
customer_sub_fragment() {
  local _cname="${1:-}"
  local _s _c
  _s="$(frag_clean "${WIZ_SERVER_NAME:-}")"
  [ -n "$_s" ] || { printf ''; return 0; }
  _c="$(frag_clean "$_cname")"
  if [ -n "$_c" ]; then printf '#%s-%s' "$_s" "$_c"; else printf '#%s' "$_s"; fi
}
# v1.0.24 (H-26): JSON-escaped PEM of the self-signed server
# certificate, for embedding as sing-box's tls.certificate trust
# anchor. Empty when the cert is missing.
cert_pem_json() {
  if [ -s /etc/sing-box/cert.pem ]; then
    json_escape "$(cat /etc/sing-box/cert.pem)"
  fi
}
# Validate the whole configuration directory.
check_config() {
  if [ ! -x "$SB_BIN" ]; then return 1; fi
  "$SB_BIN" check -C "$SB_CONF_DIR" >/dev/null 2>&1
}

# ---------------------------------------------------------------------------
# 10. Downloading sing-box and cloudflared
# ---------------------------------------------------------------------------
# Ask the GitHub API for the newest sing-box release tag (vX.Y.Z).
# Returns 0 and prints the tag on success; returns 1 and prints
# nothing when the probe fails.
# v1.0.24 (H-7): NEVER fall back to FALLBACK_SB_VERSION as "latest".
# The old code silently returned v1.14.4 on any API failure, which
# then compared as "newer" or "older" and could prompt a silent
# downgrade. Callers that genuinely need a version for a fresh
# install (install_singbox_binary, install_singbox_binary_safe)
# fall back explicitly, with a loud warning; comparison callers
# (show_version) must treat an empty result as "check failed" and
# skip the upgrade prompt.
latest_sb_tag() {
  local body tag
  body="$(fetch_text "https://api.github.com/repos/SagerNet/sing-box/releases/latest" || true)"
  tag="$(printf '%s' "$body" | grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' | head -1 | cut -d'"' -f4)"
  if [ -n "$tag" ]; then printf '%s' "$tag"; return 0; fi
  return 1
}
# Installed sing-box version as a tag (e.g. v1.14.4), or "none".
# v1.0.31: release_tag may not exist (e.g. installed by another
# script, which never writes it). Fall back to the binary's own
# version so the upgrade compare works instead of always forcing
# an upgrade attempt; the binary reports "1.15.0-alpha.13" (no
# leading v), so prepend one to match the tag format.
installed_sb_tag() {
  local tag="" ver=""
  # v1.0.33: prefer the binary's own version (ground truth). A
  # release_tag file can be stale or wrong — e.g. written by an
  # upgrade that installed a new binary, failed the config check,
  # and rolled the binary back while leaving the new tag behind.
  if [ -x "$SB_BIN" ]; then
    ver="$("$SB_BIN" version 2>/dev/null | head -1 | awk '{print $3}')"
    if [ -n "$ver" ]; then printf 'v%s' "$ver"; return 0; fi
  fi
  tag="$(cat "${SB_HOME}/release_tag" 2>/dev/null || true)"
  if [ -n "$tag" ]; then printf '%s' "$tag"; return 0; fi
  printf 'none'
}
install_singbox_binary() {
  msg_info "$(tr_text downloading_sb)"
  local tag version file url
  # v1.0.24 (H-7): latest_sb_tag no longer silently returns the
  # fallback. A fresh install genuinely needs a version, so fall
  # back explicitly — but say so loudly.
  if ! tag="$(latest_sb_tag)"; then
    local fb_line=""
    printf -v fb_line "$(tr_text sb_latest_fallback)" "$FALLBACK_SB_VERSION"
    msg_warn "$fb_line"
    tag="v${FALLBACK_SB_VERSION}"
  fi
  version="${tag#v}"
  file="sing-box-${version}-linux-${ARCH_SB}.tar.gz"
  url="https://github.com/SagerNet/sing-box/releases/download/${tag}/${file}"
  mkdir -p "$SB_TMP" "$SB_HOME"
  if ! fetch_file "$url" "$SB_TMP/$file"; then
    die "$(tr_text download_failed)"
  fi
  # v1.0.44: verify the tarball against the SHA256 digest the
  # GitHub release API publishes for this asset.
  if ! verify_github_digest "$SB_TMP/$file" "https://api.github.com/repos/SagerNet/sing-box/releases/tags/${tag}" "$file"; then
    local _dm=""
    printf -v _dm "$(tr_text bin_digest_mismatch)" "$file"
    die "$_dm"
  fi
  tar -xzf "$SB_TMP/$file" -C "$SB_TMP" 2>/dev/null || die "$(tr_text download_failed)"
  local found
  found="$(find "$SB_TMP" -name sing-box -type f | head -1)"
  [ -n "$found" ] || die "$(tr_text download_failed)"
  # v1.0.32: mv (rename), not cp — cp over a running executable fails
  # with ETXTBSY ("Text file busy"); rename replaces the directory
  # entry, so it works while the old binary is still running.
  mv "$found" "$SB_BIN"
  chmod +x "$SB_BIN"
  printf '%s\n' "$version" > "${SB_HOME}/version"
  printf '%s\n' "$tag" > "${SB_HOME}/release_tag"
}
install_cloudflared() {
  if [ -x "$SB_ARGO_BIN" ] || command -v cloudflared >/dev/null 2>&1; then return 0; fi
  local url=""
  case "$ARCH_SB" in
    amd64) url="https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64" ;;
    arm64) url="https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-arm64" ;;
  esac
  fetch_file "$url" "$SB_TMP/cloudflared" || return 1
  # v1.0.44: verify the binary against the SHA256 digest the
  # GitHub release API publishes for this asset.
  if ! verify_github_digest "$SB_TMP/cloudflared" "https://api.github.com/repos/cloudflare/cloudflared/releases/latest" "cloudflared-linux-${ARCH_SB}"; then
    rm -f "$SB_TMP/cloudflared" 2>/dev/null || true
    return 1
  fi
  chmod +x "$SB_TMP/cloudflared"
  mv "$SB_TMP/cloudflared" "$SB_ARGO_BIN"
}
# v1.0.3: non-exiting version of install_singbox_binary() for the
# first-run core auto-install. The original helper calls die() (exit 1)
# on any download failure, which would kill the whole script; this
# version reuses latest_sb_tag() and fetch_file() but returns 1 on
# every failure instead, so the caller can stay in the uninstalled
# menu and explain what happened. Only installs the sing-box binary
# itself: no config, no service, no nginx, no protocols.
install_singbox_binary_safe() {
  local tag version file url found
  # v1.0.24 (H-7): see install_singbox_binary — the fallback is
  # used explicitly for a fresh install, with a loud warning, and
  # never as a comparison "latest".
  if ! tag="$(latest_sb_tag)"; then
    local fb_line=""
    printf -v fb_line "$(tr_text sb_latest_fallback)" "$FALLBACK_SB_VERSION"
    msg_warn "$fb_line"
    tag="v${FALLBACK_SB_VERSION}"
  fi
  version="${tag#v}"
  file="sing-box-${version}-linux-${ARCH_SB}.tar.gz"
  url="https://github.com/SagerNet/sing-box/releases/download/${tag}/${file}"
  mkdir -p "$SB_TMP" "$SB_HOME" || return 1
  fetch_file "$url" "$SB_TMP/$file" || return 1
  # v1.0.44: verify the tarball against the SHA256 digest the
  # GitHub release API publishes for this asset.
  verify_github_digest "$SB_TMP/$file" "https://api.github.com/repos/SagerNet/sing-box/releases/tags/${tag}" "$file" || return 1
  tar -xzf "$SB_TMP/$file" -C "$SB_TMP" 2>/dev/null || return 1
  found="$(find "$SB_TMP" -name sing-box -type f | head -1)"
  [ -n "$found" ] || return 1
  # v1.0.32: mv (rename), not cp — the old binary is running, and cp
  # over a running executable fails with ETXTBSY ("Text file busy").
  # A rename works while it runs; the caller restarts the service.
  mv "$found" "$SB_BIN" || return 1
  chmod +x "$SB_BIN" || return 1
  "$SB_BIN" version >/dev/null 2>&1 || return 1
  printf '%s\n' "$version" > "${SB_HOME}/version"
  printf '%s\n' "$tag" > "${SB_HOME}/release_tag"
  return 0
}
# v1.0.4: create an empty install state after a core-only
# auto-install. Menu 1 (export_list), menu 5 (change_config_menu)
# and menu 8 (change_protocols_menu) all refuse to run without
# /etc/sing-box/install.env, which save_install_env() only writes
# during a full protocol install. v1.0.3 installed only the binary,
# so those menus still reported "not installed" even though the
# binary was there and the 1-12 menu was showing. This fills
# install.env with defaults and zero protocols (SELECTED_IDX=())
# so the menus open and protocols can be added from menu 8. It
# never overwrites an existing install.env.
# It also writes the protocol-independent base files that adding a
# protocol needs: the base config (write_base_config, no inbounds),
# the self-signed TLS cert, the Reality key pair and the systemd /
# OpenRC service units (written only, never enabled or started).
# Without them, menu 8 would fail writing inbounds (no conf dir)
# and `sing-box check` would fail (no cert / empty Reality private
# key), and menu 2 / menu 8's restart would silently do nothing (no
# unit file). No protocol config is created and no service is started.
ensure_empty_install_env() {
  [ -s "${SB_HOME}/install.env" ] && return 0
  SELECTED_IDX=()
  [ -n "$WIZ_SERVER_ADDR" ] || WIZ_SERVER_ADDR="$(default_server_addr)"
  [ -n "$WIZ_UUID" ] || WIZ_UUID="$(make_uuid)"
  [ -n "$WIZ_NODE_NAME" ] || WIZ_NODE_NAME="<J>"
  [ -n "$WIZ_START_PORT" ] || WIZ_START_PORT="$DEFAULT_START_PORT"
  [ -n "$WIZ_FINGERPRINT" ] || WIZ_FINGERPRINT="$DEFAULT_FINGERPRINT"
  [ -n "$WIZ_SNI" ] || WIZ_SNI="$DEFAULT_TLS_HOST"
  [ -n "$WIZ_CDN" ] || WIZ_CDN="$DEFAULT_CDN_HOST"
  [ -n "$WIZ_SUBSCRIBE" ] || WIZ_SUBSCRIBE="no"
  [ -n "$WIZ_ARGO" ] || WIZ_ARGO="no"
  [ -n "$WIZ_ARGO_AUTH" ] || WIZ_ARGO_AUTH=""
  [ -n "$WIZ_ARGO_DOMAIN" ] || WIZ_ARGO_DOMAIN=""
  [ -n "$WIZ_NGINX_PORT" ] || WIZ_NGINX_PORT="8080"
  [ -n "$WIZ_HY2_HOP" ] || WIZ_HY2_HOP=""
  [ -n "$WIZ_HY2_REALM" ] || WIZ_HY2_REALM="no"
  [ -n "$WIZ_HY2_IGNORE" ] || WIZ_HY2_IGNORE="false"
  [ -n "$WIZ_HY2_UP" ] || WIZ_HY2_UP="200"
  [ -n "$WIZ_HY2_DOWN" ] || WIZ_HY2_DOWN="1000"
  [ -n "$WIZ_BIND_IFACE" ] || WIZ_BIND_IFACE=""
  [ -n "$WIZ_REALITY_PRIV" ] || WIZ_REALITY_PRIV=""
  [ -n "$HY2_SECRET" ] || HY2_SECRET="$(make_password 16)"
  [ -n "$SS_PASSWORD" ] || SS_PASSWORD="$(make_ss_key)"
  [ -n "$SS256_PASSWORD" ] || SS256_PASSWORD="$(make_ss_key_256)"
  [ -n "$SS2022_PASSWORD" ] || SS2022_PASSWORD="$(make_ss_key)"
  # v1.0.40: admin main passwords for the iPSK client links.
  SS_MAIN="$SS_PASSWORD"; SS256_MAIN="$SS256_PASSWORD"; SS2022_MAIN="$SS2022_PASSWORD"
  [ -n "$TROJAN_PASSWORD" ] || TROJAN_PASSWORD="$(make_password 16)"
  [ -n "$TUIC_PASSWORD" ] || TUIC_PASSWORD="$(make_password 16)"
  save_install_env
  # Base config (no inbounds), TLS cert, Reality keys and service
  # units: the prerequisites for adding a protocol from menu 8.
  # Without the units, menu 2 (toggle) and menu 8's restart after
  # adding a protocol would silently do nothing. Units are written
  # only, never enabled or started here.
  [ -s "${SB_CONF_DIR}/00_base.json" ] || write_base_config
  if uses_openrc; then
    [ -x /etc/init.d/sing-box ] || write_services
  else
    [ -s /etc/systemd/system/sing-box.service ] || write_services
  fi
  make_self_signed_cert
  if [ -z "$REALITY_PRIV_KEY" ] && [ -s "${SB_HOME}/reality_private.key" ]; then
    REALITY_PRIV_KEY="$(cat "${SB_HOME}/reality_private.key")"
  fi
  if [ -z "$REALITY_PRIV_KEY" ]; then
    generate_reality_keys
    WIZ_REALITY_PRIV="$REALITY_PRIV_KEY"
    save_install_env
  elif [ -z "$REALITY_PUB_KEY" ] && [ -s "${SB_HOME}/reality_public.key" ]; then
    REALITY_PUB_KEY="$(cat "${SB_HOME}/reality_public.key")"
    save_install_env
  fi
  return 0
}
# v1.0.3: first-run core auto-install, called from main() only on the
# interactive-menu path (after refresh_status(), before
# create_shortcut() / main_menu()). -h, -K/-L quick install and the
# single-action flags (-s/-a/-t/-d/-u/-n/-v/-b/-r) all exit in
# parse_args() or before this point, so this runs once per menu entry
# and never inside a full install. If the core is missing it installs
# only the sing-box binary plus cloudflared (Argo); it does not
# create any protocol config, does not write config.json, does not
# start any service, and does not install nginx / subscription /
# ArgoX / xray. v1.0.4: whether the binary was just installed or was
# already there, an empty install state is created when install.env
# is missing (ensure_empty_install_env: empty install.env /
# selected.env / ports.env plus the protocol-independent base config,
# TLS cert, Reality keys and service units), so menus 1/5/8 work
# with zero protocols. On success refresh_status() is re-run so
# IS_INSTALLED becomes 1 and main_menu() shows the installed 1-12
# menu with no protocols yet (add them from menu 8). On core failure
# it returns 1 and the uninstalled 1-9 menu is shown instead; a
# cloudflared failure only warns and does not block the menu.
ensure_core_installed() {
  if [ -x "$SB_BIN" ]; then
    ensure_empty_install_env
    return 0
  fi
  msg_info "$(tr_text core_auto_install)"
  if ! install_singbox_binary_safe; then
    msg_err "$(tr_text core_auto_failed)"
    return 1
  fi
  msg_ok "$(tr_text core_auto_ok)"
  if ! install_cloudflared; then
    msg_warn "$(tr_text argo_auto_failed)"
  fi
  ensure_empty_install_env
  refresh_status
  return 0
}

# v1.0.28: Xray auto-install for ArgoX. BOSS J itself runs on
# sing-box and does NOT need Xray; Xray is ArgoX's proxy core.
# On the interactive menu path only, if Xray is missing we install
# it non-interactively (no prompt, no Argo tunnel questions):
# download the Xray release zip, verify it, unzip the binary +
# geoip/geosite dat files into ArgoX's WORK_DIR (/etc/argox),
# write the xray.service unit (the same ExecStart ArgoX uses),
# enable it, and start it when an ArgoX config already exists.
# Failure only warns; the menu always opens. We never touch
# BOSS J's Argo tunnel, nginx, or sing-box, and never reconfigure
# ArgoX's Argo tunnel. On failure we also never delete existing
# files (the zip is only removed after a verified install).
ARGOX_WORK_DIR='/etc/argox'
ARGOX_TEMP_DIR='/tmp/argox'
XRAY_DAEMON_FILE='/etc/systemd/system/xray.service'
XRAY_DEFAULT_VERSION='26.11.9'

# Xray counts as installed when the ArgoX binary runs AND the
# systemd unit exists (ArgoX's own check is the unit file).
xray_installed() {
  [ -x "$ARGOX_WORK_DIR/xray" ] && [ -s "$ARGOX_WORK_DIR/xray" ] \
    && [ -s "$XRAY_DAEMON_FILE" ] \
    && "$ARGOX_WORK_DIR/xray" version >/dev/null 2>&1
}

get_xray_latest_version() {
  local v=""
  # v1.0.44: fetch the release feed with certificate verification
  # (the old wget --no-check-certificate is gone); fetch_text
  # already tries curl, then wget, with certificates checked.
  v="$(fetch_text "https://github.com/XTLS/Xray-core/releases.atom" 2>/dev/null | sed -n '/alternate/ s#.*/tag/v\([^"]\+\)".*#\1#p' | sort -Vr | sed -n '1p')"
  if [ -n "$v" ]; then printf '%s' "$v"; else printf '%s' "$XRAY_DEFAULT_VERSION"; fi
}

install_xray_auto() {
  local arch="" ver="" zip="" url="" i=0 new_dir=""
  case "${ARCH_SB:-}" in
    amd64) arch='64' ;;
    arm64) arch='arm64-v8a' ;;
    *) return 1 ;;
  esac
  # v1.0.46: unzip verifies/extracts the Xray zip below but was
  # missing from the dependency list, so on a fresh host without
  # it every download "failed" validation. Install it on demand
  # here so already-installed hosts fixed by a script upgrade
  # (menu 15) are covered too, not only fresh installs.
  if ! command -v unzip >/dev/null 2>&1; then
    install_deps unzip || true
    command -v unzip >/dev/null 2>&1 || return 1
  fi
  ver="$(get_xray_latest_version)"
  mkdir -p "$ARGOX_WORK_DIR" "$ARGOX_TEMP_DIR" 2>/dev/null || return 1
  zip="$ARGOX_TEMP_DIR/Xray-linux-${arch}.zip"
  # v1.0.44: verify the zip against the SHA256 digest the GitHub
  # release API publishes for this asset. A mismatch is refused
  # outright; when the digest cannot be fetched at all the old
  # checks (non-empty + unzip -tq + version smoke test) still apply.
  local xray_digest=""
  xray_digest="$(github_asset_digest "https://api.github.com/repos/XTLS/Xray-core/releases/tags/v${ver}" "Xray-linux-${arch}.zip" 2>/dev/null || true)"
  while [ "$i" -lt 3 ]; do
    rm -f "$zip"
    url="https://github.com/XTLS/Xray-core/releases/download/v${ver}/Xray-linux-${arch}.zip"
    fetch_file "$url" "$zip" || { i=$((i+1)); sleep 2; continue; }
    if [ -s "$zip" ] && unzip -tq "$zip" >/dev/null 2>&1; then
      if [ -n "$xray_digest" ]; then
        if verify_sha256_file "$zip" "$xray_digest"; then break; fi
        local _m=""
        printf -v _m "$(tr_text bin_digest_mismatch)" "Xray-linux-${arch}.zip"
        msg_warn "$_m"
        rm -f "$zip" 2>/dev/null || true
        return 1
      fi
      break
    fi
    i=$((i+1)); sleep 2
  done
  [ -s "$zip" ] && unzip -tq "$zip" >/dev/null 2>&1 || return 1
  # v1.0.30 (atomic upgrade): extract to a temp dir and verify the
  # new binary runs BEFORE touching the live one, so a bad archive
  # can never leave a corrupt Xray in place.
  new_dir="${ARGOX_TEMP_DIR}/xray-new.$$"
  rm -rf "$new_dir" 2>/dev/null || true
  mkdir -p "$new_dir" 2>/dev/null || return 1
  unzip -qo "$zip" xray geoip.dat geosite.dat -d "$new_dir" >/dev/null 2>&1 || { rm -rf "$new_dir" "$zip" 2>/dev/null || true; return 1; }
  chmod +x "$new_dir/xray" 2>/dev/null || true
  if ! [ -x "$new_dir/xray" ] || ! "$new_dir/xray" version >/dev/null 2>&1; then
    rm -rf "$new_dir" "$zip" 2>/dev/null || true
    return 1
  fi
  # v1.0.32: mv the xray binary (it may be running — cp over a running
  # executable fails with ETXTBSY); the geo data files are plain data,
  # cp is fine for them.
  mv -f "$new_dir/xray" "$ARGOX_WORK_DIR/xray" 2>/dev/null || { rm -rf "$new_dir" "$zip" 2>/dev/null || true; return 1; }
  cp -f "$new_dir/geoip.dat" "$new_dir/geosite.dat" "$ARGOX_WORK_DIR/" 2>/dev/null || { rm -rf "$new_dir" "$zip" 2>/dev/null || true; return 1; }
  chmod +x "$ARGOX_WORK_DIR/xray" 2>/dev/null
  rm -rf "$new_dir" "$zip" 2>/dev/null || true
  [ -x "$ARGOX_WORK_DIR/xray" ] && "$ARGOX_WORK_DIR/xray" version >/dev/null 2>&1 || return 1
  cat > "$XRAY_DAEMON_FILE" <<EOF
[Unit]
Description=Xray Service
Documentation=https://github.com/XTLS/Xray-core
After=network.target

[Service]
User=root
ExecStart=$ARGOX_WORK_DIR/xray run -c $ARGOX_WORK_DIR/inbound.json -c $ARGOX_WORK_DIR/outbound.json
Restart=on-failure
RestartPreventExitStatus=23

[Install]
WantedBy=multi-user.target
EOF
  [ -s "$XRAY_DAEMON_FILE" ] || return 1
  if command -v systemctl >/dev/null 2>&1; then
    systemctl daemon-reload 2>/dev/null
    systemctl enable xray >/dev/null 2>&1
  fi
  return 0
}

ensure_xray() {
  xray_installed && return 0
  msg_info "$(tr_text xray_auto_install)"
  if ! install_xray_auto; then
    msg_warn "$(tr_text xray_auto_failed)"
    return 1
  fi
  # Start Xray only when an ArgoX config already exists; otherwise
  # the binary + service are ready and ArgoX starts it after config.
  if [ -s "$ARGOX_WORK_DIR/inbound.json" ] && [ -s "$ARGOX_WORK_DIR/outbound.json" ] \
     && command -v systemctl >/dev/null 2>&1 \
     && systemctl start xray 2>/dev/null \
     && systemctl is-active --quiet xray 2>/dev/null; then
    msg_ok "$(tr_text xray_auto_ok)"
  else
    msg_warn "$(tr_text xray_auto_no_config)"
  fi
  return 0
}

# ---------------------------------------------------------------------------
# v1.0.29: one-click self-healing. The user does not hunt for
# non-standard paths or fix services by hand; the one-liner / menu
# handles it. Real incidents (CC server, 2026-11-28): (1) cloudflared
# lived at /etc/sing-box/cloudflared, not /usr/local/bin/cloudflared,
# so the menu showed Argo as "Not installed" while the tunnel was
# running; (2) nginx was installed but its service was stopped and
# disabled, so the menu showed "Nginx: stopped". Both were fixed by
# hand on the server; this section makes the script do it itself.
# Runs once on the interactive menu path (next to ensure_xray);
# silent when everything is already fine, failures only warn and
# never block the menu.
# ---------------------------------------------------------------------------
# Self-heal paths. Tests override these after sourcing; production
# values are the real system paths.
HEAL_ARGO_BIN="$SB_ARGO_BIN"
HEAL_ARGO_ALT="/etc/sing-box/cloudflared"
HEAL_SYSTEMD_DIRS="/etc/systemd/system /lib/systemd/system /usr/lib/systemd/system"
HEAL_INITD_DIR="/etc/init.d"
# Resolved cloudflared binary path (empty = not found anywhere).
CLOUDFLARED_BIN=""

# Find a working cloudflared, in order: PATH, the standard path,
# the known non-standard path, then the binary of a running
# cloudflared process. Sets CLOUDFLARED_BIN ("" when not found).
resolve_cloudflared() {
  local p=""
  if command -v cloudflared >/dev/null 2>&1; then
    p="$(command -v cloudflared 2>/dev/null)"
    if [ -n "$p" ] && [ -x "$p" ]; then CLOUDFLARED_BIN="$p"; return 0; fi
  fi
  if [ -x "$HEAL_ARGO_BIN" ]; then CLOUDFLARED_BIN="$HEAL_ARGO_BIN"; return 0; fi
  if [ -x "$HEAL_ARGO_ALT" ]; then CLOUDFLARED_BIN="$HEAL_ARGO_ALT"; return 0; fi
  # Running process: pull the executable path out of its cmdline.
  # (The grep pattern cannot match its own argv: the literal text
  # contains a space inside "[^ ]", which breaks the regex match.)
  p="$(ps -eo args 2>/dev/null | grep -oE '/[^ ]*cloudflared' 2>/dev/null | head -1)"
  if [ -n "$p" ] && [ -x "$p" ]; then CLOUDFLARED_BIN="$p"; return 0; fi
  CLOUDFLARED_BIN=""
  return 1
}

# Does a service unit exist? (systemd dirs / OpenRC init.d)
svc_unit_exists() {
  local svc="$1" d=""
  if uses_openrc; then
    [ -x "${HEAL_INITD_DIR}/$svc" ] && return 0 || return 1
  fi
  for d in $HEAL_SYSTEMD_DIRS; do
    [ -f "$d/$svc.service" ] && return 0
  done
  return 1
}

# Is an Argo tunnel configured? (credential files, or install.env
# recording a try/token tunnel). "no" means the user chose no Argo.
argo_configured() {
  file_has_content "${SB_HOME}/argo_token" && return 0
  file_has_content "${SB_HOME}/argo.json" && return 0
  [ -s "${SB_HOME}/install.env" ] \
    && grep -q "^WIZ_ARGO='\(try\|token\)'" "${SB_HOME}/install.env" 2>/dev/null
}

# Start + enable one service when its unit exists, its program is
# installed, and it is currently stopped. Returns 0 when nothing
# needed doing or the start worked, 1 when the start failed.
heal_service() {
  local svc="$1"
  svc_unit_exists "$svc" || return 0
  case "$svc" in
    sing-box)
      [ -x "$SB_BIN" ] || return 0 ;;
    argo)
      resolve_cloudflared
      [ -n "$CLOUDFLARED_BIN" ] || return 0
      argo_configured || return 0 ;;
    nginx)
      command -v nginx >/dev/null 2>&1 || return 0
      nginx -t >/dev/null 2>&1 || return 0 ;;
    *) return 0 ;;
  esac
  svc_is_active "$svc" && return 0
  if svc start "$svc" && svc_is_active "$svc"; then
    svc enable "$svc" 2>/dev/null
    msg_ok "$(tr_text heal_started) $svc"
    return 0
  fi
  msg_warn "$(tr_text heal_failed) $svc"
  return 1
}

# v1.0.30: kill nginx master processes that systemd does not manage
# (e.g. an old nginx from the previous installer started with `-c
# /etc/sing-box/nginx.conf` on CC kept port 8080 while the systemd
# nginx never took effect). The systemd master's PID comes from
# `systemctl show nginx MainPID`; every other master is stale and
# gets SIGTERM, then SIGKILL if it is still alive after a short
# wait. Workers are never touched (only `nginx: master process`
# lines match), and the systemd master is never killed. When
# systemd reports no MainPID, all masters are stale. Runs before
# any nginx config write/reload so the BOSS J nginx starts with no
# port conflict. Set HEAL_PS to an alternate ps binary (tests only).
cleanup_nginx_masters() {
  local ps_bin="${HEAL_PS:-ps}" main_pid="" pid="" killed=""
  uses_openrc && return 0
  command -v systemctl >/dev/null 2>&1 || return 0
  command -v "$ps_bin" >/dev/null 2>&1 || return 0
  main_pid="$(systemctl show nginx --property=MainPID 2>/dev/null | sed -n 's/^MainPID=//p')"
  case "$main_pid" in ''|0) main_pid="" ;; esac
  for pid in $("$ps_bin" -eo pid,args 2>/dev/null | awk '/nginx: master process/ {print $1}'); do
    case "$pid" in ''|*[!0-9]*) continue ;; esac
    [ -n "$main_pid" ] && [ "$pid" = "$main_pid" ] && continue
    kill -TERM "$pid" 2>/dev/null || continue
    killed="$killed $pid"
  done
  [ -z "$killed" ] && return 0
  sleep 2
  for pid in $killed; do
    if kill -0 "$pid" 2>/dev/null; then kill -KILL "$pid" 2>/dev/null || true; fi
  done
  msg_warn "Stale nginx master process(es) removed:${killed}"
  return 0
}

# --- v1.0.30: sing-box config-conflict auto-heal -------------------------
# A mixed install (previous installer + BOSS J) can leave two conf files defining
# the same outbound tag or the same listen port (CC, 2026-11-28: the
# 26-day-old sing-box never reloaded, and when restarted it refused
# to start — duplicate "direct" outbound tag and duplicate port
# 8881). This heals that at menu open: validate the config, back
# up + remove the legacy file, restart sing-box, and verify
# the inbounds listen. It also restarts sing-box when a conf file
# is newer than the running process (config changed, process stale).

# Back up a conf file before deleting it. Prints the backup path.
# $1 = file. Backup dir: ${CONF_HEAL_BACKUP_DIR:-/root}.
conf_backup_file() {
  local src="$1" dest_dir="${CONF_HEAL_BACKUP_DIR:-/root}" dest=""
  dest="${dest_dir}/$(basename "$src").legacy-bak"
  if [ -e "$dest" ]; then dest="${dest}.$(date +%s)"; fi
  if cp "$src" "$dest" 2>/dev/null; then
    printf '%s' "$dest"
    return 0
  fi
  return 1
}

# List conf files that must go (one per line) because they duplicate
# a tag or a listen port another file already defines. Prefers the
# BOSS J file (02_outbounds.json / 01_*_inbounds.json, plain tag,
# 127.0.0.1 listen) over a legacy file (01_outbounds.json /
# 18_*_inbounds.json, flag-emoji or ipv4-cc-argo tag, "::" listen).
# A tie for the best file skips that group (never guess). A port
# only conflicts when the listen addresses overlap (a wildcard
# "::"/"0.0.0.0"/empty, or the same address).
heal_conflict_scan_list() {
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$SB_CONF_DIR" <<'PYEOF' 2>/dev/null
import json, os, sys, glob
d = sys.argv[1]
tags = {}
ports = {}
for f in sorted(glob.glob(os.path.join(d, '*.json'))):
    try:
        with open(f, encoding='utf-8') as fh:
            cfg = json.load(fh)
    except Exception:
        continue
    if not isinstance(cfg, dict):
        continue
    for ob in cfg.get('outbounds') or []:
        if isinstance(ob, dict) and ob.get('tag'):
            tags.setdefault(('outbound', str(ob['tag'])), {})[f] = ('', str(ob['tag']))
    for ib in cfg.get('inbounds') or []:
        if not isinstance(ib, dict):
            continue
        if ib.get('tag'):
            tags.setdefault(('inbound', str(ib['tag'])), {})[f] = (str(ib.get('listen', '')), str(ib['tag']))
        if ib.get('listen_port') is not None:
            ports.setdefault(str(ib['listen_port']), {})[f] = (str(ib.get('listen', '')), str(ib.get('tag', '')))
def score(f, listen, tag, kind):
    s = 0
    b = os.path.basename(f)
    if b == '02_outbounds.json':
        s += 10
    if b.startswith('01_') and b.endswith('_inbounds.json'):
        s += 10
    if b == '01_outbounds.json':
        s -= 10
    if b.startswith('18_') and b.endswith('_inbounds.json'):
        s -= 10
    if 'ipv4-cc-argo' in tag:
        s -= 5
    if any(0x1F1E6 <= ord(c) <= 0x1F1FF for c in tag):
        s -= 5
    if kind == 'inbound':
        if listen == '127.0.0.1':
            s += 3
        if listen in ('::', '0.0.0.0', ''):
            s -= 3
    return s
def wild(l):
    return l in ('::', '0.0.0.0', '')
def overlap(l1, l2):
    return wild(l1) or wild(l2) or l1 == l2
delete = set()
for (kind, tag), files in tags.items():
    if len(files) < 2:
        continue
    scored = sorted(((score(f, l, t, kind), f) for f, (l, t) in files.items()), reverse=True)
    if len(scored) > 1 and scored[0][0] == scored[1][0]:
        continue
    for _, f in scored[1:]:
        delete.add(f)
for port, files in ports.items():
    if len(files) < 2:
        continue
    scored = sorted(((score(f, l, t, 'inbound'), f) for f, (l, t) in files.items()), reverse=True)
    if len(scored) > 1 and scored[0][0] == scored[1][0]:
        continue
    keep = scored[0][1]
    keep_listen = files[keep][0]
    for _, f in scored[1:]:
        if overlap(files[f][0], keep_listen):
            delete.add(f)
for f in sorted(delete):
    print(f)
PYEOF
    return 0
  fi
  heal_conflict_grep_list
}

# No python3: only the known legacy patterns (the exact CC case).
heal_conflict_grep_list() {
  if [ -f "$SB_CONF_DIR/01_outbounds.json" ] && [ -f "$SB_CONF_DIR/02_outbounds.json" ]; then
    if grep -q '"tag"[[:space:]]*:[[:space:]]*"direct"' "$SB_CONF_DIR/01_outbounds.json" 2>/dev/null \
       && grep -q '"tag"[[:space:]]*:[[:space:]]*"direct"' "$SB_CONF_DIR/02_outbounds.json" 2>/dev/null; then
      printf '%s\n' "$SB_CONF_DIR/01_outbounds.json"
    fi
  fi
  local f="" p="" g=""
  for f in "$SB_CONF_DIR"/18_*_inbounds.json; do
    [ -f "$f" ] || continue
    p="$(grep -o '"listen_port"[[:space:]]*:[[:space:]]*[0-9]*' "$f" 2>/dev/null | grep -o '[0-9]*$' | head -1)"
    [ -n "$p" ] || continue
    for g in "$SB_CONF_DIR"/01_*_inbounds.json; do
      [ -f "$g" ] || continue
      if grep -q "\"listen_port\"[[:space:]]*:[[:space:]]*$p" "$g" 2>/dev/null; then
        printf '%s\n' "$f"
        break
      fi
    done
  done
  return 0
}

# Back up + delete every file the scan lists. Sets the global
# HEAL_REMOVED_COUNT. A file is only deleted after its backup
# succeeded, and only when another file keeps the same tag/port
# (the scan never lists a sole definition, and ties are skipped).
heal_conflict_scan() {
  HEAL_REMOVED_COUNT=0
  local del_list="" del_file="" backup=""
  del_list="$(heal_conflict_scan_list)"
  [ -z "$del_list" ] && return 0
  while IFS= read -r del_file; do
    [ -n "$del_file" ] || continue
    [ -f "$del_file" ] || continue
    backup="$(conf_backup_file "$del_file")" || { msg_warn "Could not back up $del_file; leaving it."; continue; }
    if rm -f "$del_file"; then
      msg_warn "Removed conflicting config $del_file (backed up to $backup)."
      HEAL_REMOVED_COUNT=$((HEAL_REMOVED_COUNT + 1))
    fi
  done < <(printf '%s\n' "$del_list")
  return 0
}

# All listen_port values the conf defines (one per line, sorted).
conf_listen_ports() {
  grep -h -o '"listen_port"[[:space:]]*:[[:space:]]*[0-9]*' "$SB_CONF_DIR"/*.json 2>/dev/null \
    | grep -o '[0-9]*$' | sort -un
}

ss_listen_has_port() {
  local p="$1"
  if command -v ss >/dev/null 2>&1; then
    ss -tln 2>/dev/null | grep -qE "[:.]${p}[[:space:]]"
  elif command -v netstat >/dev/null 2>&1; then
    netstat -tln 2>/dev/null | grep -qE "[:.]${p}[[:space:]]"
  else
    return 0
  fi
}

# After a repair + restart, verify the inbounds the config defines
# are actually listening. Returns 1 when any expected port is not.
verify_inbound_ports() {
  local ports="" p="" missing="" ok=1
  ports="$(conf_listen_ports | tr '\n' ' ')"
  [ -z "${ports//[[:space:]]/}" ] && return 0
  for p in $ports; do
    if ss_listen_has_port "$p"; then :; else missing="$missing $p"; ok=0; fi
  done
  if [ "$ok" = "1" ]; then
    msg_ok "sing-box inbounds listening on:${ports}"
    return 0
  fi
  msg_warn "sing-box inbounds NOT listening on:${missing}"
  return 1
}

# The running sing-box PID (systemd MainPID first, pgrep fallback).
# If any conf file is newer than the running sing-box process, the
# process never loaded it (the CC 26-day-old process) — restart so
# the new inbounds take effect.
heal_stale_singbox_process() {
  [ -x "$SB_BIN" ] || return 0
  command -v stat >/dev/null 2>&1 || return 0
  local pid="" proc_start="" newest="" f="" m=""
  pid="$(singbox_pid)"
  [ -n "$pid" ] || return 0
  [ -d "/proc/$pid" ] || return 0
  proc_start="$(stat -c %Y "/proc/$pid" 2>/dev/null)"
  [ -n "$proc_start" ] || return 0
  for f in "$SB_CONF_DIR"/*.json; do
    [ -f "$f" ] || continue
    m="$(stat -c %Y "$f" 2>/dev/null)" || continue
    [ -n "$m" ] && [ "$m" -gt "${newest:-0}" ] && newest="$m"
  done
  [ -n "$newest" ] || return 0
  if [ "$newest" -gt "$proc_start" ]; then
    msg_warn "sing-box config is newer than the running process (config changed after the process started); restarting sing-box."
    svc restart sing-box || true
  fi
  return 0
}

# Validate the sing-box config and auto-repair duplicate-tag /
# duplicate-port conflicts, then catch a stale process. Runs once
# on the interactive menu path (inside ensure_self_heal). Never
# loops: one repair pass, one re-check, then warn if it still fails.
heal_singbox_conflicts() {
  [ -x "$SB_BIN" ] || return 0
  [ -d "$SB_CONF_DIR" ] || return 0
  local check_failed=0
  if ! check_config >/dev/null 2>&1; then
    check_failed=1
  fi
  # Scan even when check passes: a duplicate listen port only
  # fails at runtime (bind), not in `sing-box check`.
  heal_conflict_scan
  if [ "${HEAL_REMOVED_COUNT:-0}" -gt 0 ]; then
    if check_config >/dev/null 2>&1; then
      msg_ok "Config conflicts repaired (${HEAL_REMOVED_COUNT} file(s) backed up and removed); restarting sing-box."
      svc restart sing-box || true
      sleep 2
      verify_inbound_ports || true
    else
      msg_warn "sing-box config still fails after repair; not retrying."
      "$SB_BIN" check -C "$SB_CONF_DIR" 2>&1 | grep -i "fatal" | head -3
    fi
  elif [ "$check_failed" = "1" ]; then
    msg_warn "sing-box config check failed but no repairable conflict was found; not retrying."
    "$SB_BIN" check -C "$SB_CONF_DIR" 2>&1 | grep -i "fatal" | head -3
  fi
  heal_stale_singbox_process || true
  return 0
}

ensure_self_heal() {
  # v1.0.30: remove stale non-systemd nginx masters first, so the
  # BOSS J nginx starts with no port conflict (see
  # cleanup_nginx_masters).
  cleanup_nginx_masters || true
  # v1.0.30: validate the sing-box config, auto-repair duplicate
  # tag/port conflicts left by a mixed install, and restart a
  # stale process that never loaded the new config.
  heal_singbox_conflicts || true
  resolve_cloudflared
  # 1. cloudflared found somewhere non-standard: link the standard
  # path at it so version checks and other tools find it. Never
  # replace an existing standard binary or symlink.
  if [ -n "$CLOUDFLARED_BIN" ] && [ "$CLOUDFLARED_BIN" != "$HEAL_ARGO_BIN" ] \
     && [ ! -e "$HEAL_ARGO_BIN" ] && [ ! -L "$HEAL_ARGO_BIN" ]; then
    if ln -sf "$CLOUDFLARED_BIN" "$HEAL_ARGO_BIN" 2>/dev/null; then
      msg_ok "$(tr_text heal_cloudflared_link) $CLOUDFLARED_BIN"
    fi
  fi
  # 2. Installed-but-stopped services: start them (nginx only when
  # its config test passes; argo only when a tunnel is configured).
  # Already-running services are never restarted.
  heal_service sing-box || true
  heal_service argo || true
  heal_service nginx || true
  return 0
}

# Download the WARP client helper (wgcf) when WARP is requested.
install_wgcf() {
  if command -v wgcf >/dev/null 2>&1; then return 0; fi
  local url=""
  case "$ARCH_SB" in
    amd64) url="https://github.com/ViRb3/wgcf/releases/latest/download/wgcf_2.2.23_linux_amd64" ;;
    arm64) url="https://github.com/ViRb3/wgcf/releases/latest/download/wgcf_2.2.23_linux_arm64" ;;
  esac
  if ! fetch_file "$url" "$SB_TMP/wgcf"; then return 1; fi
  # v1.0.44: verify the binary against the SHA256 digest the
  # GitHub release API publishes for this asset.
  if ! verify_github_digest "$SB_TMP/wgcf" "https://api.github.com/repos/ViRb3/wgcf/releases/latest" "wgcf_2.2.23_linux_${ARCH_SB}"; then
    rm -f "$SB_TMP/wgcf" 2>/dev/null || true
    return 1
  fi
  chmod +x "$SB_TMP/wgcf" && mv "$SB_TMP/wgcf" /usr/local/bin/wgcf
}

# ---------------------------------------------------------------------------
# 11. systemd / OpenRC service files
# ---------------------------------------------------------------------------
write_services() {
  if uses_openrc; then
    cat > /etc/init.d/sing-box <<'EOS'
#!/sbin/openrc-run
name="sing-box"
description="sing-box proxy platform"
command="/etc/sing-box/sing-box"
command_args="run -C /etc/sing-box/conf"
command_background="yes"
pidfile="/var/run/sing-box.pid"
depend() { need net; after firewall; }
start_pre() {
    # Refuse to start with a broken config instead of crashing in a loop.
    /etc/sing-box/sing-box check -C /etc/sing-box/conf || return 1
}
reload() {
    # sing-box has no config-reload signal, so reload restarts it.
    restart
}
stop() {
    ebegin "Stopping $RC_SVCNAME"
    start-stop-daemon --stop --pidfile "$pidfile" --retry TERM/5/KILL/5
    eend $?
}
EOS
    chmod +x /etc/init.d/sing-box
    # v1.0.24 (Batch B, H-11): OpenRC argo used to hardcode
    # `--token $(cat argo_token)`, so JSON / try tunnels started
    # with an empty --token on Alpine. Build the args from the
    # stored credential mode instead (JSON file wins over the
    # token file; neither means a try tunnel proxying nginx).
    # v1.0.44: the token is passed through the TUNNEL_TOKEN
    # environment variable (the documented equivalent of --token),
    # not on the command line -- see write_argo_daemon. The export
    # below is emitted into the init script and only runs when a
    # token file exists, so JSON / try tunnels are unaffected.
    local argo_args="" argo_env=""
    if file_has_content "$SB_ARGO_CONF"; then
      argo_args="tunnel --edge-ip-version auto --protocol http2 --no-autoupdate --config /etc/sing-box/argo.json run"
    elif file_has_content "${SB_HOME}/argo_token"; then
      argo_args="tunnel --edge-ip-version auto --protocol http2 --no-autoupdate run"
      argo_env="if [ -s /etc/sing-box/argo_token ]; then
    export TUNNEL_TOKEN=\"\$(cat /etc/sing-box/argo_token 2>/dev/null)\"
fi"
    else
      argo_args="tunnel --edge-ip-version auto --protocol http2 --no-autoupdate --url http://127.0.0.1:${WIZ_NGINX_PORT:-8080}"
    fi
    cat > /etc/init.d/argo <<EOS
#!/sbin/openrc-run
name="argo"
description="Cloudflare Argo tunnel"
command="/usr/local/bin/cloudflared"
command_args="${argo_args}"
command_background="yes"
output_log="/var/log/argo.log"
error_log="/var/log/argo.log"
pidfile="/var/run/argo.pid"
${argo_env}
depend() { need net; after sing-box; }
start_pre() {
    [ -x /usr/local/bin/cloudflared ] || return 1
}
reload() {
    # cloudflared has no config-reload signal, so reload restarts it.
    restart
}
stop() {
    ebegin "Stopping \$RC_SVCNAME"
    start-stop-daemon --stop --pidfile "\$pidfile" --retry TERM/5/KILL/5
    eend \$?
}
EOS
    chmod +x /etc/init.d/argo
  else
    # v1.0.24 (H-14): refuse to overwrite another installer's
    # service files. Non-interactive paths refuse outright; there
    # is no prompt here. (OpenRC section above is untouched.)
    if ! service_file_owned_by_us /etc/systemd/system/sing-box.service "${SB_HOME}/sing-box"; then
      msg_err "Refusing to overwrite /etc/systemd/system/sing-box.service: its ExecStart does not belong to this installer."
      return 1
    fi
    if ! service_file_owned_by_us /etc/systemd/system/argo.service "argo-daemon"; then
      msg_err "Refusing to overwrite /etc/systemd/system/argo.service: its ExecStart does not belong to this installer."
      return 1
    fi
    mkdir -p /etc/systemd/system
    cat > /etc/systemd/system/sing-box.service <<'EOS'
[Unit]
Description=sing-box proxy platform
Documentation=https://sing-box.sagernet.org/
After=network.target nss-lookup.target
Wants=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/etc/sing-box
NoNewPrivileges=true
TimeoutStartSec=60
ExecStart=/etc/sing-box/sing-box run -C /etc/sing-box/conf
ExecReload=/bin/kill -HUP $MAINPID
Restart=on-failure
RestartSec=5
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
EOS
    cat > /etc/systemd/system/argo.service <<'EOS'
[Unit]
Description=Cloudflare Argo tunnel
After=network.target sing-box.service
Wants=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/etc/sing-box
NoNewPrivileges=true
TimeoutStartSec=60
ExecStart=/usr/local/bin/argo-daemon
# v1.0.6: log the tunnel output so resolve_try_domain() can find the
# temporary trycloudflare.com domain (before this nothing wrote the log).
StandardOutput=append:/var/log/argo.log
StandardError=append:/var/log/argo.log
ExecReload=/bin/kill -HUP $MAINPID
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOS
    systemctl daemon-reload 2>/dev/null || true
  fi
}
# The argo daemon wrapper reads the stored token / json at start time,
# so the service file itself never contains a secret.
# v1.0.24 (Batch B, H-11/P0-6): the try branch proxies nginx on the
# configured port (was hardcoded 8080), and a whitespace-only
# credential file must not count as a credential ([ -s ] alone is
# fooled by spaces/newlines). Kept no-arg callable: Batch A calls it
# from post_update_regen() during menu-13 upgrades.
write_argo_daemon() {
  local nginx_port="${WIZ_NGINX_PORT:-8080}"
  cat > "$SB_ARGO_DAEMON" <<EOS
#!/usr/bin/env bash
# Small launcher for the Argo tunnel. Reads credentials from
# /etc/sing-box/argo_token or /etc/sing-box/argo.json at start time.
set -e
if [ -s /etc/sing-box/argo_token ] && grep -q '[^[:space:]]' /etc/sing-box/argo_token; then
  # v1.0.44: the token is passed through the TUNNEL_TOKEN
  # environment variable (the documented equivalent of --token),
  # not on the command line -- a command-line token is visible to
  # every local user in ps / /proc/<pid>/cmdline, while the
  # environment of a root process is only readable by root.
  TUNNEL_TOKEN="\$(cat /etc/sing-box/argo_token)"
  export TUNNEL_TOKEN
  exec /usr/local/bin/cloudflared tunnel --edge-ip-version auto --protocol http2 --no-autoupdate run
elif [ -s /etc/sing-box/argo.json ] && grep -q '[^[:space:]]' /etc/sing-box/argo.json; then
  exec /usr/local/bin/cloudflared tunnel --edge-ip-version auto --protocol http2 --no-autoupdate --config /etc/sing-box/argo.json run
else
  exec /usr/local/bin/cloudflared tunnel --edge-ip-version auto --protocol http2 --no-autoupdate --url "http://127.0.0.1:${nginx_port}"
fi
EOS
  chmod +x "$SB_ARGO_DAEMON"
}
create_shortcut() {
  # `cj` is the shortcut that opens the menu; it forwards its
  # arguments, so `cj -n`, `cj -d`, `cj -s` run the matching action
  # directly. (v1.0.27: the old `sb` shortcut is gone; only `cj`
  # is created, and an existing /usr/local/bin/sb is removed below.)
  #
  # v1.0.2 fix -- two real bugs, not a menu-text issue:
  # 1) v1.0.1 only called this from run_install(), so on a machine
  #    that had never been installed there was no `cj` at all
  #    and typing `cj` gave "command not found". main() now calls
  #    this once before entering main_menu(), whether installed or not.
  # 2) The old code did `cp "$0" /etc/sing-box/installer.sh`. With the
  #    one-liner `bash <(wget -qO- URL)` $0 is /dev/fd/63 (a pipe, not
  #    a file), so cp failed and installer.sh was never written, and
  #    even a created `cj` would then say "Installer script
  #    not found". So: first try a real file ($0, then
  #    ${BASH_SOURCE[0]}); if the only source is a /dev/fd/* pipe,
  #    try cat from that fd, and if that copy does not verify (in
  #    practice it never does -- see below), fall back to writing
  #    installer.sh as a re-download wrapper (INSTALLER_URL).
  #    /dev/fd is a symlink to /proc/self/fd on Linux, so the fd path
  #    is the same file the shell is already reading.
  local name src="" fd_source="" candidate installer="${SB_HOME}/installer.sh"
  mkdir -p "$SB_HOME" 2>/dev/null || true
  for candidate in "$0" "${BASH_SOURCE[0]:-}"; do
    [ -n "$candidate" ] || continue
    case "$candidate" in /dev/fd/*) continue ;; esac
    if [ -f "$candidate" ]; then src="$candidate"; break; fi
  done
  if [ -z "$src" ]; then
    for candidate in "${BASH_SOURCE[0]:-}" "$0"; do
      [ -n "$candidate" ] || continue
      case "$candidate" in
        /dev/fd/*) if [ -r "$candidate" ]; then fd_source="$candidate"; break; fi ;;
      esac
    done
  fi
  # v1.0.9: copy into a TEMP file and verify it before moving it
  # into place. The old code copied straight onto installer.sh, so
  # a truncated `cat` from /dev/fd/* destroyed a previously good
  # local copy before the verification step could reject it.
  local copied=0 tmp_copy="${installer}.tmp.$$"
  rm -f "$tmp_copy" 2>/dev/null || true
  if [ -n "$src" ]; then
    cp "$src" "$tmp_copy" 2>/dev/null && copied=1 || copied=0
  elif [ -n "$fd_source" ]; then
    cat "$fd_source" > "$tmp_copy" 2>/dev/null && copied=1 || copied=0
  fi
  # v1.0.27: `cj` is now the ONLY shortcut command; `sb` is gone.
  # create_shortcut() creates only /usr/local/bin/cj and removes
  # /usr/local/bin/sb if it still exists (cleanup for installs
  # upgrading from an earlier version, e.g. DD). The cj wrapper
  # forwards its arguments exactly like the old sb wrapper did, so
  # `cj -n`, `cj -d`, `cj -s` work the same as `cj -n` used to.
  cat > /usr/local/bin/cj <<'EOS'
#!/usr/bin/env bash
# Shortcut created by the independent sing-box installer.
SCRIPT="/etc/sing-box/installer.sh"
if [ -s "$SCRIPT" ]; then
  # Mark the run as coming from a shortcut: main() then defaults
  # to Chinese and goes straight to the menu instead of asking for
  # a language again (see main()).
  SB_VIA_SHORTCUT=1 exec bash "$SCRIPT" "$@"
else
  echo "Installer script not found at $SCRIPT" >&2
  exit 1
fi
EOS
  chmod +x /usr/local/bin/cj 2>/dev/null || true
  # Remove the retired `cj` shortcut if it is still present.
  rm -f /usr/local/bin/sb 2>/dev/null || true
  # Verify the copy before claiming success. A missing / truncated /
  # broken installer must not silently break `cj` later.
  if [ "$copied" = "1" ] && [ -s "$tmp_copy" ]; then
    local sz=0
    sz="$(wc -c < "$tmp_copy" 2>/dev/null || echo 0)"
    if [ "${sz:-0}" -gt 10240 ] && bash -n "$tmp_copy" 2>/dev/null; then
      mv "$tmp_copy" "$installer" 2>/dev/null || true
      chmod +x "$installer" 2>/dev/null || true
      return 0
    fi
  fi
  rm -f "$tmp_copy" 2>/dev/null || true
  # A usable full copy already exists (e.g. from a local-file
  # install): keep it. A re-download wrapper is strictly worse --
  # it fails whenever the network or the repo is unreachable --
  # so never replace a good local copy with one.
  if [ -s "$installer" ]; then
    local old_sz=0
    old_sz="$(wc -c < "$installer" 2>/dev/null || echo 0)"
    if [ "${old_sz:-0}" -gt 10240 ] && bash -n "$installer" 2>/dev/null; then
      return 0
    fi
  fi
  # Fallback for the one-liner case. `cat` from /dev/fd/* only yields
  # the unread tail of the script (tested: 24 bytes out of a 251KB
  # script when called from main(), because bash has already consumed
  # almost everything by then), so a truncated copy is useless and
  # must NOT be kept. Write installer.sh as a re-download wrapper
  # instead -- the same approach the original script's sb.sh uses:
  # `cj` re-fetches the installer from its repo URL every time
  # they run. That is the only way a shortcut can work after a
  # one-liner install, and it is why the repo must be public.
  # Failure here only warns; it never aborts the menu.
  local url="${SB_INSTALLER_URL:-$INSTALLER_URL}"
  cat > "$installer" <<EOF
#!/usr/bin/env bash
# Re-download wrapper created by the independent sing-box installer.
# The installer was run via a one-liner, so there is no local file to
# copy; fetch it again from its repo URL on every run.
# v1.0.44: the download verifies the server certificate (the old
# wget --no-check-certificate is gone).
# v1.0.9: download to a temp file and verify it FIRST. The old
# version did \`exec bash <(wget -qO- URL)\`, which runs an empty
# script and exits 0 with no message at all when the download fails
# (network blocked, repo private, 404) -- \`cj\` then looked
# completely dead ("no reaction"). A failed download now prints a
# clear error instead of silently doing nothing.
INSTALLER_URL="$url"
# v1.0.24 (H-5): record the version this wrapper was written from,
# so the installed-version lookup (grep '^MY_VERSION=' installer.sh)
# finds a value instead of coming back empty.
MY_VERSION="$MY_VERSION"
_tmp="\$(mktemp)"
_ok=0
if command -v wget >/dev/null 2>&1; then
  wget -qO "\$_tmp" "\$INSTALLER_URL" 2>/dev/null && _ok=1 || true
elif command -v curl >/dev/null 2>&1; then
  curl -fsSL -o "\$_tmp" "\$INSTALLER_URL" 2>/dev/null && _ok=1 || true
else
  echo "Cannot download the installer: neither wget nor curl is available." >&2
  exit 1
fi
if [ "\$_ok" != "1" ] || [ ! -s "\$_tmp" ] || ! head -1 "\$_tmp" | grep -q '^#!' || ! bash -n "\$_tmp" 2>/dev/null; then
  echo "下载安装脚本失败：无法从 \$INSTALLER_URL 拉取脚本。" >&2
  echo "请检查：1) 网络是否能访问 raw.githubusercontent.com；2) 仓库 https://github.com/caoj8898-tech/jiaoben 是否公开、main 分支根目录下是否有 sing-box.sh。" >&2
  echo "Failed to download the installer from \$INSTALLER_URL. Check the network and that the repo is public." >&2
  rm -f "\$_tmp" 2>/dev/null || true
  exit 1
fi
exec bash "\$_tmp" "\$@"
EOF
  chmod +x "$installer" 2>/dev/null || true
  if bash -n "$installer" 2>/dev/null; then
    return 0
  fi
  msg_warn "Warning: could not save a working copy of the installer to $installer; 'cj' may not work until you install from a downloaded file."
  return 0
}

# ---------------------------------------------------------------------------
# 12. nginx + subscription (static and dynamic)
# ---------------------------------------------------------------------------
# The subscription is a base64 list of node links, served by nginx.
# Static mode: one file rendered at install time.
# Dynamic mode: nginx renders the list per request Host, so a direct
# node's server field follows the address the client actually used.
# Dynamic mode is implemented with a tiny CGI-style helper served
# through fcgiwrap when available; when fcgiwrap is missing it falls
# back to the static file (documented in README).
write_nginx_conf() {
  local nginx_port="${WIZ_NGINX_PORT:-8080}"
  # v1.0.24 (H-21): subscription paths carry the UUID prefix
  # (see sub_prefix above). v1.0.24 (P0-3, Batch C): in dynamic
  # mode the per-client endpoints are FastCGI locations served by
  # render.sh through the fcgiwrap worker; the static locations
  # are NOT emitted then (an exact-match static location would
  # shadow the FastCGI locations).
  local sub_path="$(sub_prefix)"
  mkdir -p /etc/nginx/conf.d "${SB_HOME}/subscribe"
  # Store the chosen mode so the manage menu can show it.
  printf '%s\n' "${WIZ_SUBSCRIBE:-no}" > "${SB_HOME}/subscribe/mode"
  printf '%s\n' "$nginx_port" > "${SB_HOME}/subscribe/port"
  if [ -d /etc/nginx/conf.d ]; then
    {
      printf '# Managed by the independent sing-box installer. Do not edit by hand\n'
      printf '# unless you know what you are doing; use `cj -d` to change it.\n'
      # v1.0.13: do NOT put `http2` on the listen sockets. v1.0.9
      # added it so cloudflared could speak HTTP/2 cleartext (h2c)
      # to nginx for gRPC, but `listen ... http2` makes the socket
      # h2c-only: a plain HTTP/1.1 request (the /<UUID>/sub subscription,
      # curl, a client syncing the subscription) gets a response
      # that is not valid HTTP at all — curl reports
      # "Received HTTP/0.9 when not allowed" and the client sees a
      # connection error and pulls no nodes, while the script sees
      # only "port 8080 is listening" and reports no error. The
      # same port must serve HTTP/1.1 (/<UUID>/sub) and proxy WS / HTTP,
      # and cloudflared connects to nginx with
      # `--url http://127.0.0.1:8080` (HTTP/1.1) anyway, so a plain
      # listen is correct.
      # v1.0.17: per-client subscription formats. The `map` picks a
      # format from the client's User-Agent for /<UUID>/sub/auto (adaptive).
      # `map` lives in the http context; this file is included there
      # (Ubuntu/Debian nginx includes conf.d inside `http`), so it
      # is valid here. First regex match wins; default is v2rayn.
      printf 'map $http_user_agent $sb_sub_format {\n'
      printf '    default "v2rayn";\n'
      printf '    "~*clash|mihomo" "clash";\n'
      printf '    "~*sing-box|sfa|sfi|sfm" "sing-box";\n'
      printf '    "~*shadowrocket" "shadowrocket";\n'
      printf '    "~*throne|neko" "throne";\n'
      printf '}\n'
      printf 'server {\n    listen %s;\n    listen [::]:%s;\n    server_name _;\n' "$nginx_port" "$nginx_port"
      printf '    location = %s {\n        alias %s/subscribe/list.txt;\n        default_type text/plain;\n        add_header Content-Disposition '"'"'attachment; filename="sub.txt"'"'"';\n    }\n' "$sub_path" "$SB_HOME"
      # v1.0.27: per-customer subscription locations — one per
      # customer, /<customer-UUID>/sub serving that customer's
      # node list (subscribe/customers/<uuid>/list.txt). The
      # customer's own nodes keep working when they are enabled;
      # when disabled their nodes timeout (UUID/password no longer
      # in the inbound users list) but the subscription file stays
      # so re-enabling restores them at once.
      load_customers
      local _ci _cuuid
      for _ci in "${!CUST_NAMES[@]}"; do
        _cuuid="${CUST_UUIDS[$_ci]}"
        [ -n "$_cuuid" ] || continue
        printf '    location = /%s/sub {\n        alias %s/subscribe/customers/%s/list.txt;\n        default_type text/plain;\n        add_header Content-Disposition '"'"'attachment; filename="sub.txt"'"'"';\n    }\n' "$_cuuid" "$SB_HOME" "$_cuuid"
        printf '    location = /%s/sub/qr {\n        alias %s/subscribe/customers/%s/qr.png;\n        default_type image/png;\n    }\n' "$_cuuid" "$SB_HOME" "$_cuuid"
      done
      # v1.0.17: per-client subscription endpoints. These are exact
      # locations (longest match wins over the /<UUID>/sub prefix), so the
      # existing /<UUID>/sub and the CF locations below are untouched.
      # Files are generated by write_perclient_subs() (called from
      # export_list); a missing file answers 404 until export_list
      # runs, same as /<UUID>/sub when list.txt does not exist yet.
      printf '    location = %s/index {\n        alias %s/subscribe/index.html;\n        default_type text/html;\n    }\n' "$sub_path" "$SB_HOME"
      printf '    location = %s/qr {\n        alias %s/subscribe/qr.png;\n        default_type image/png;\n    }\n' "$sub_path" "$SB_HOME"
      if [ "${WIZ_SUBSCRIBE:-no}" = "dynamic" ]; then
        # v1.0.24 (P0-3, Batch C): dynamic subscription. The
        # per-client endpoints are served by render.sh through the
        # fcgiwrap worker (see write_dynamic_render /
        # dynamic_fcgiwrap_start). The named capture (?<sb_fmt>...)
        # MUST be used, NOT $1: a map regex evaluated in the same
        # request would clobber the numbered capture.
        printf '    location ~ ^%s/(?<sb_fmt>v2rayn|throne|shadowrocket|clash2?|sing-box)$ {\n        include                 /etc/nginx/fastcgi_params;\n        fastcgi_param SCRIPT_FILENAME /etc/sing-box/subscribe/dynamic/render.sh;\n        fastcgi_param SUB_FORMAT      $sb_fmt;\n        fastcgi_param CLIENT_HOST     $host;\n        fastcgi_param DYNAMIC_DIR     /etc/sing-box/subscribe/dynamic;\n        fastcgi_pass            unix:/etc/sing-box/subscribe/dynamic/fcgiwrap.sock;\n    }\n' "$sub_path"
        printf '    location = %s/auto {\n        include                 /etc/nginx/fastcgi_params;\n        fastcgi_param SCRIPT_FILENAME /etc/sing-box/subscribe/dynamic/render.sh;\n        fastcgi_param SUB_FORMAT      $sb_sub_format;\n        fastcgi_param CLIENT_HOST     $host;\n        fastcgi_param DYNAMIC_DIR     /etc/sing-box/subscribe/dynamic;\n        fastcgi_pass            unix:/etc/sing-box/subscribe/dynamic/fcgiwrap.sock;\n    }\n' "$sub_path"
        printf '    location = %s/auto2 {\n        include                 /etc/nginx/fastcgi_params;\n        fastcgi_param SCRIPT_FILENAME /etc/sing-box/subscribe/dynamic/render.sh;\n        fastcgi_param SUB_FORMAT      clash2;\n        fastcgi_param CLIENT_HOST     $host;\n        fastcgi_param DYNAMIC_DIR     /etc/sing-box/subscribe/dynamic;\n        fastcgi_pass            unix:/etc/sing-box/subscribe/dynamic/fcgiwrap.sock;\n    }\n' "$sub_path"
      else
      printf '    location = %s/v2rayn {\n        alias %s/subscribe/list.txt;\n        default_type text/plain;\n        add_header Content-Disposition '"'"'attachment; filename="v2rayn.txt"'"'"';\n    }\n' "$sub_path" "$SB_HOME"
      printf '    location = %s/throne {\n        alias %s/subscribe/list.txt;\n        default_type text/plain;\n        add_header Content-Disposition '"'"'attachment; filename="throne.txt"'"'"';\n    }\n' "$sub_path" "$SB_HOME"
      printf '    location = %s/shadowrocket {\n        alias %s/subscribe/shadowrocket.b64;\n        default_type text/plain;\n        add_header Content-Disposition '"'"'attachment; filename="shadowrocket.txt"'"'"';\n    }\n' "$sub_path" "$SB_HOME"
      printf '    location = %s/clash {\n        alias %s/subscribe/clash.yaml;\n        default_type text/yaml;\n        add_header Content-Disposition '"'"'attachment; filename="clash.yaml"'"'"';\n    }\n' "$sub_path" "$SB_HOME"
      printf '    location = %s/clash2 {\n        alias %s/subscribe/clash2.yaml;\n        default_type text/yaml;\n        add_header Content-Disposition '"'"'attachment; filename="clash2.yaml"'"'"';\n    }\n' "$sub_path" "$SB_HOME"
      printf '    location = %s/sing-box {\n        alias %s/subscribe/sing-box.json;\n        default_type application/json;\n        add_header Content-Disposition '"'"'attachment; filename="sing-box.json"'"'"';\n    }\n' "$sub_path" "$SB_HOME"
      printf '    location = %s/auto {\n        rewrite ^ %s/$sb_sub_format last;\n    }\n' "$sub_path" "$sub_path"
      fi
      # Reverse-proxy locations for the CF inbounds. This is what
      # makes the Cloudflare (CF) protocols work: the CDN / Argo
      # tunnel reaches nginx, and nginx forwards the path to the
      # matching local inbound. Direct protocols do not go through
      # nginx and need no location here.
      # v1.0.9: the WS / HTTP inbounds have TLS enabled
      # (self-signed cert), so nginx must proxy to them over TLS
      # (https:// with verification off); the old plain http://
      # proxy sent a cleartext request to an inbound waiting for a
      # TLS handshake, so every CF node behind nginx timed out.
      # v1.0.19: VMess-WS-TLS is the exception — its inbound has
      # no TLS, so nginx proxies to it over
      # plain http://. The other three CF inbounds keep TLS and
      # get proxy_ssl_protocols TLSv1.3.
      # Shadowsocks 2022 has no transport for nginx to proxy, so it
      # has no location (direct-only).
      # v1.0.14: the HTTP / HTTPUpgrade / gRPC CF protocols are
      # removed (they timed out), so only four locations remain:
      # /vless-ws-tls, /vmess-ws-tls, /trojan-ws and /trojan-http.
      local idx tag path port scheme ssl_lines ws_guard
      for idx in "${SELECTED_IDX[@]}"; do
        tag="${PROTO_TAGS[$idx]}"
        case "$tag" in
          vless-ws-tls) path="/vless-ws-tls" ;;
          vmess-ws-tls) path="/vmess-ws-tls" ;;
          trojan-ws-tls) path="/trojan-ws" ;;
          trojan-http) path="/trojan-http" ;;
          *) path="" ;;
        esac
        [ -n "$path" ] || continue
        port="${PORT_FOR[$idx]:-}"
        [ -n "$port" ] || continue
        if [ "$tag" = "vmess-ws-tls" ]; then
          scheme="http"
          ssl_lines=""
        else
          scheme="https"
          ssl_lines=$'\n        proxy_ssl_verify off;\n        proxy_ssl_protocols TLSv1.3;'
        fi
        # v1.0.20: the reference CF blocks reject non-WebSocket requests
        # with 404. Trojan-HTTP uses plain HTTP transport (no Upgrade
        # header), so it gets no guard.
        ws_guard=""
        if [ "$tag" != "trojan-http" ]; then
          ws_guard=$'\n        if ($http_upgrade != "websocket") {\n            return 404;\n        }'
        fi
        printf "    location %s {%s\\n        proxy_pass %s://127.0.0.1:%s;\\n        proxy_http_version 1.1;\\n        proxy_set_header Upgrade \$http_upgrade;\\n        proxy_set_header Connection \"upgrade\";\\n        proxy_set_header X-Real-IP \$remote_addr;\\n        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;\\n        proxy_set_header Host \$host;\\n        proxy_redirect off;%s\\n    }\\n" "$path" "$ws_guard" "$scheme" "$port" "$ssl_lines"
      done
      # v1.0.44: the root location no longer answers 200 with a
      # service banner (it only advertised the service). Unknown
      # paths are now a plain 404.
      printf '    location / {\n        return 404;\n    }\n}\n'
    } > /etc/nginx/conf.d/sing-box-sub.conf
  fi
}
# Start nginx safely (v1.0.6). User report 2026-11-24: `nginx -t` was
# fine, but `systemctl start nginx` failed with
# "bind() to 0.0.0.0:8080 failed (98: Address already in use)" because
# an old nginx master (pid 79018, not managed by systemd) was already
# listening on 8080 with the OLD config (no /sub). Starting a second
# master can never bind, so the service stays failed and the
# subscription never opens. This function therefore:
#  - runs `nginx -t` first and prints its output when it fails;
#  - if any nginx master is already running, reloads it
#    (`nginx -s reload`) instead of starting a new master, then
#    verifies /sub answers; only if reload fails does it quit
#    the old master and start fresh;
#  - if the port is held by a program that is NOT nginx, refuses to
#    kill it and reports who holds the port;
#  - otherwise enables + starts nginx via systemd and verifies /sub.
# Returns 0 when /sub answers, 1 otherwise. Never kills a
# non-nginx process. Port and path are unchanged (8080, /sub).
start_nginx_safe() {
  local nginx_port="${WIZ_NGINX_PORT:-8080}"
  local t_out="" i=""
  if ! command -v nginx >/dev/null 2>&1; then
    msg_err "$(tr_text sub_auto_failed)"
    return 1
  fi
  # 1. Config check first; print the real error when it fails.
  t_out="$(nginx -t 2>&1 || true)"
  if ! printf '%s' "$t_out" | grep -q "test is successful"; then
    printf '%s\n' "$t_out"
    msg_err "$(tr_text sub_auto_failed)"
    return 1
  fi
  # Helpers: is any nginx process running / kill all nginx masters.
  # pgrep/pkill (procps) are standard on Ubuntu but may be missing on
  # minimal systems, so fall back to ss / pid files.
  _nginx_running() {
    if command -v pgrep >/dev/null 2>&1; then pgrep -x nginx >/dev/null 2>&1;
    elif command -v ss >/dev/null 2>&1; then ss -tlnp 2>/dev/null | grep -qE ":${nginx_port}[[:space:]].*nginx";
    else ps aux 2>/dev/null | grep -q "[n]ginx: master"; fi
  }
  _nginx_kill() {
    local sig="$1" pid=""
    if command -v pkill >/dev/null 2>&1; then pkill "$sig" -x nginx 2>/dev/null || true;
    else
      for pid in $(cat /run/nginx.pid /var/run/nginx.pid 2>/dev/null); do kill "$sig" "$pid" 2>/dev/null || true; done
    fi
  }
  # Helper: does /sub answer with the NEW config? The old config has
  # no /sub location, so /sub falls through to `location /` and
  # answers 200 with the body "sing-box subscription server". The new
  # config answers with the base64 list (200) or 404 when list.txt
  # does not exist yet (export_list writes it afterwards), so 404
  # also counts as "nginx is serving the new config". Anything else
  # (connection refused, old-config body) means it is not.
  # v1.0.13: a curl exit with HTTP code 000 means nginx answered with
  # something that is not valid HTTP at all (e.g. an HTTP/0.9-style
  # reply, which is what an http2-only listen socket sends to a
  # plain HTTP/1.1 request — the v1.0.9 regression). _sub_ok already
  # returns 1 for that case; the failure branch below now also
  # prints the code so it is visible instead of a generic warning.
  _sub_ok() {
    local body code
    body="$(curl -fsS --max-time 3 "http://127.0.0.1:${nginx_port}$(sub_prefix)" 2>/dev/null || true)"
    if [ -n "$body" ] && [ "$body" != "sing-box subscription server" ]; then return 0; fi
    code="$(curl -s -o /dev/null -w "%{http_code}" --max-time 3 "http://127.0.0.1:${nginx_port}$(sub_prefix)" 2>/dev/null || echo 000)"
    [ "$code" = "404" ]
  }
  # Helper: is the subscription port currently listening?
  _port_busy() { ! is_port_free "$nginx_port"; }
  # 2. A nginx master is already running: reload it so it picks up
  # the new config instead of starting a new master that can never
  # bind. This must NOT be limited to "port busy": the 2026-11-24
  # user report was the opposite case, a running master with NO
  # 8080 listener at all (old config, curl 8080 connection
  # refused). With the port free the old code skipped the reload
  # and fell through to `systemctl start`, which is a no-op on an
  # already-active service, so the new config (with /sub) never
  # loaded until the user ran `nginx -s reload` by hand.
  if _nginx_running; then
    nginx -s reload 2>/dev/null || true
    sleep 1
    if _sub_ok; then
      msg_ok "$(tr_text nginx_reloaded)"
      return 0
    fi
    # Reload did not take (stale master, bad pid file, ...): quit the
    # old master gracefully, wait for the port to free, then start
    # fresh below. Kill only nginx processes, never anything else.
    nginx -s quit 2>/dev/null || true
    for i in 1 2 3 4 5; do is_port_free "$nginx_port" && break; sleep 1; done
    if ! is_port_free "$nginx_port" && _nginx_running; then
      _nginx_kill "-TERM"
      for i in 1 2 3 4 5; do is_port_free "$nginx_port" && break; sleep 1; done
    fi
    if ! is_port_free "$nginx_port" && _nginx_running; then
      _nginx_kill "-KILL"
      for i in 1 2 3 4 5; do is_port_free "$nginx_port" && break; sleep 1; done
    fi
  fi
  # 3. Port held by something that is not nginx: do not kill it.
  if _port_busy && ! _nginx_running; then
    if command -v ss >/dev/null 2>&1; then
      ss -tlnp 2>/dev/null | grep -E ":${nginx_port}[[:space:]]" || true
    fi
    msg_err "$(tr_text nginx_port_busy)"
    return 1
  fi
  # 4. No nginx process at all (or the old one is gone): start
  # via systemd.
  svc enable nginx
  svc start nginx
  sleep 2
  if ! svc_is_active nginx; then svc start nginx; sleep 2; fi
  if svc_is_active nginx && _sub_ok; then
    return 0
  fi
  # Last resort: the service is active but /sub still does not
  # answer (e.g. the master started with a stale config). One
  # explicit reload, then check again before giving up.
  if svc_is_active nginx; then
    nginx -s reload 2>/dev/null || true
    sleep 1
    if _sub_ok; then
      msg_ok "$(tr_text nginx_reloaded)"
      return 0
    fi
  fi
  # Failed: print the real diagnostics instead of only a generic
  # "auto-enable failed" warning.
  printf '%s\n' "$t_out"
  # v1.0.13: also print the actual HTTP code from /sub. 000 means
  # nginx answered with something that is not valid HTTP at all
  # (connection failed, or an HTTP/0.9-style reply from a broken
  # listen config), which is exactly the failure a "port is
  # listening" check cannot see.
  local _code=""
  _code="$(curl -s -o /dev/null -w "%{http_code}" --max-time 3 "http://127.0.0.1:${nginx_port}$(sub_prefix)" 2>/dev/null || echo 000)"
  printf '  /sub HTTP code: %s\n' "$_code"
  if command -v systemctl >/dev/null 2>&1; then
    systemctl status nginx --no-pager 2>/dev/null | grep -E "Active:|bind\(\)|failed|error" | head -10 || true
  fi
  # v1.0.16: final re-check before warning. The _sub_ok checks
  # above can run during the nginx restart transition and give up
  # too early (the 2026-11-25 false alarm: /sub was already 200 by
  # the time this branch printed its diagnostics). Wait a moment
  # and check once more; only warn if it still fails.
  sleep 2
  if _sub_ok; then
    msg_ok "$(tr_text nginx_reloaded)"
    return 0
  fi
  msg_warn "$(tr_text sub_auto_failed)"
  return 1
}
# Write the renderer's metadata (server address, tunnel domain, WAN
# IPs). Called by write_dynamic_render and by sync_dynamic_render.
# The WAN IP is kept across server-address changes: when the server
# address is a domain, the previously stored WAN IP survives, so a
# menu-5 server change to a domain does not lose it.
dynamic_meta_write() {
  local dir="${SB_HOME}/subscribe/dynamic"
  mkdir -p "$dir" || return 1
  local argo="" wan4="" wan6="" old_wan4="" old_wan6=""
  argo="$(cat "${SB_HOME}/argo_domain" 2>/dev/null || true)"
  [ -n "$argo" ] || argo="${WIZ_ARGO_DOMAIN:-}"
  if [[ "${WIZ_SERVER_ADDR:-}" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    wan4="$WIZ_SERVER_ADDR"
  elif [[ "${WIZ_SERVER_ADDR:-}" == *:* ]]; then
    wan6="$WIZ_SERVER_ADDR"
  fi
  [ -n "$wan4" ] || wan4="${WAN4:-}"
  [ -n "$wan6" ] || wan6="${WAN6:-}"
  if [ -s "$dir/meta.env" ]; then
    old_wan4="$(grep '^WAN4=' "$dir/meta.env" 2>/dev/null | cut -d"'" -f2)"
    old_wan6="$(grep '^WAN6=' "$dir/meta.env" 2>/dev/null | cut -d"'" -f2)"
    [ -n "$wan4" ] || wan4="$old_wan4"
    [ -n "$wan6" ] || wan6="$old_wan6"
  fi
  cat > "$dir/meta.env" <<EOF
SERVER_ADDR='${WIZ_SERVER_ADDR:-}'
ARGO_DOMAIN='${argo}'
WAN4='${wan4}'
WAN6='${wan6}'
EOF
}
# Re-sync the dynamic renderer (render.sh + meta.env) after the node
# list changes. Called at the end of export_list when dynamic mode
# is on, so a server-address change (menu 5) reaches the renderer.
sync_dynamic_render() {
  [ "${WIZ_SUBSCRIBE:-no}" = "dynamic" ] || return 0
  write_dynamic_render
}
# Render the dynamic-subscription helper script + metadata. The
# renderer is standalone: it reads only the stored per-format
# subscription files and meta.env, and writes the CGI response to
# stdout. It never sources or executes sing-box.sh.
# Format dispatch (SUB_FORMAT, from the nginx FastCGI location):
#   v2rayn / throne -> base64 of list_plain.txt
#   shadowrocket    -> shadowrocket.b64 (decoded, substituted, re-encoded)
#   clash / clash2  -> clash.yaml / clash2.yaml
#   sing-box        -> sing-box.json
# The direct nodes' server field follows the request Host; when the
# Host is the Argo/tunnel domain, direct nodes use the WAN IP
# instead (tunnel domain + direct port is dead). IPv6 hosts are
# bracketed in URL links and bare in clash/sing-box files.
write_dynamic_render() {
  mkdir -p "${SB_HOME}/subscribe/dynamic" || return 1
  dynamic_meta_write || return 1
  cat > "${SB_HOME}/subscribe/dynamic/render.sh" <<'EOS'
#!/usr/bin/env bash
# Dynamic subscription renderer (see README, "Dynamic subscription").
# Input: $SUB_FORMAT / $CLIENT_HOST from the web server (FastCGI
# params), $REQUEST_URI / $HTTP_HOST as fallback. Output: the CGI
# response for the requested subscription format.
umask 077
DYNAMIC_DIR="${DYNAMIC_DIR:-$(dirname "$0")}"
SUB_DIR="$(dirname "$DYNAMIC_DIR")"
META_FILE="$DYNAMIC_DIR/meta.env"
SERVER_ADDR="" ARGO_DOMAIN="" WAN4="" WAN6=""
[ -s "$META_FILE" ] && . "$META_FILE"

# Escape a string for use as a sed BRE pattern (delimiter |).
sed_pat() { printf '%s' "$1" | sed -e 's/[][\\/$*.^|]/\\&/g'; }
# Escape a string for use as a sed replacement (delimiter |).
sed_rep() { printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g'; }

# Split an HTTP_HOST value into a bare host and a URI host
# (bracketed when IPv6). Handles bare, bracketed and host:port.
split_host() {
  local raw="$1" h=""
  if [[ "$raw" =~ ^\[([0-9a-fA-F:]+)\](:[0-9]+)?$ ]]; then
    h="${BASH_REMATCH[1]}"
  elif [[ "$raw" =~ ^([^:]+)(:[0-9]+)?$ ]]; then
    h="${BASH_REMATCH[1]}"
  else
    h="$raw"
  fi
  HOST_BARE="$h"
  if [[ "$h" == *:* ]]; then HOST_URI="[$h]"; else HOST_URI="$h"; fi
}

is_valid_host() {
  local h="$1"
  [[ "$h" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] && return 0
  [[ "$h" =~ ^[0-9a-fA-F:]+$ && "$h" == *:* ]] && return 0
  [[ "$h" =~ ^[a-zA-Z0-9]([a-zA-Z0-9_-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9_-]{0,61}[a-zA-Z0-9])?)+$ ]] && return 0
  return 1
}

# Replace the stored server address with the direct host (URI form
# in links, bare form in clash/sing-box files). Only occurrences of
# the stored server address are touched, so CF nodes keep their
# CDN / tunnel address.
substitute_server() {
  local body="$1" pat rep_uri rep_bare
  [ -n "$SERVER_ADDR" ] || { printf '%s' "$body"; return 0; }
  pat="$(sed_pat "$SERVER_ADDR")"
  rep_uri="$(sed_rep "$DIRECT_URI")"
  rep_bare="$(sed_rep "$DIRECT_BARE")"
  printf '%s' "$body" | sed \
    -e "s|@${pat}:|@${rep_uri}:|g" \
    -e "s|server: ${pat},|server: ${rep_bare},|g" \
    -e "s|\"server\": \"${pat}\"|\"server\": \"${rep_bare}\"|g"
}

FORMAT="${SUB_FORMAT:-}"
HOST_RAW="${CLIENT_HOST:-${HTTP_HOST:-}}"
if [ -z "$FORMAT" ]; then
  case "${REQUEST_URI:-}" in
    */sub/auto2) FORMAT="clash2" ;;
    */sub/auto)  FORMAT="v2rayn" ;;
    */sub/v2rayn) FORMAT="v2rayn" ;;
    */sub/throne) FORMAT="throne" ;;
    */sub/shadowrocket) FORMAT="shadowrocket" ;;
    */sub/clash2) FORMAT="clash2" ;;
    */sub/clash) FORMAT="clash" ;;
    */sub/sing-box) FORMAT="sing-box" ;;
    *) FORMAT="v2rayn" ;;
  esac
fi
case "$FORMAT" in
  auto) FORMAT="v2rayn" ;;
  auto2) FORMAT="clash2" ;;
  v2rayn|throne|shadowrocket|clash|clash2|sing-box) ;;
  *) printf 'Status: 421\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nInvalid format\r\n'; exit 0 ;;
esac

split_host "$HOST_RAW"
DIRECT_BARE="$HOST_BARE"
DIRECT_URI="$HOST_URI"
if [ -z "$HOST_BARE" ] || ! is_valid_host "$HOST_BARE"; then
  # No usable Host (direct curl, HTTP/1.0): fall back to the stored
  # server address, i.e. the static subscription behaviour.
  split_host "$SERVER_ADDR"
  DIRECT_BARE="$HOST_BARE"
  DIRECT_URI="$HOST_URI"
elif [ -n "$ARGO_DOMAIN" ] && [ "$HOST_BARE" = "$ARGO_DOMAIN" ]; then
  # Reached via the tunnel domain: direct nodes must use the WAN IP,
  # not the tunnel domain (tunnel domain + direct port is dead).
  DIRECT_BARE="${WAN4:-$WAN6}"
  [ -n "$DIRECT_BARE" ] || DIRECT_BARE="$SERVER_ADDR"
  if [[ "$DIRECT_BARE" == *:* ]]; then DIRECT_URI="[$DIRECT_BARE]"; else DIRECT_URI="$DIRECT_BARE"; fi
fi

TPL="" CTYPE="text/plain; charset=utf-8" B64=0
case "$FORMAT" in
  v2rayn|throne) TPL="$SUB_DIR/list_plain.txt"; B64=1 ;;
  shadowrocket)  TPL="$SUB_DIR/shadowrocket.b64"; B64=2 ;;
  clash)         TPL="$SUB_DIR/clash.yaml"; CTYPE="text/yaml; charset=utf-8" ;;
  clash2)        TPL="$SUB_DIR/clash2.yaml"; CTYPE="text/yaml; charset=utf-8" ;;
  sing-box)      TPL="$SUB_DIR/sing-box.json"; CTYPE="application/json; charset=utf-8" ;;
esac
if [ ! -s "$TPL" ]; then
  printf 'Status: 404\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nTemplate not found\r\n'
  exit 0
fi
BODY="$(cat "$TPL")"
if [ "$B64" = "2" ]; then
  BODY="$(printf '%s' "$BODY" | base64 -d 2>/dev/null)"
fi
BODY="$(substitute_server "$BODY")"
if [ "$B64" != "0" ]; then
  BODY="$(printf '%s' "$BODY" | base64 -w0)"
fi
printf 'Content-Type: %s\r\n\r\n' "$CTYPE"
printf '%s\n' "$BODY"
EOS
  chmod +x "${SB_HOME}/subscribe/dynamic/render.sh"
  if ! bash -n "${SB_HOME}/subscribe/dynamic/render.sh" 2>/dev/null; then
    rm -f "${SB_HOME}/subscribe/dynamic/render.sh"
    return 1
  fi
  printf 'dynamic\n' > "${SB_HOME}/subscribe/mode"
  return 0
}
# v1.0.24 (Batch C): fcgiwrap worker for dynamic subscriptions.
# Socket + pidfile live in the dynamic directory so switching back
# to static (rm -rf the directory) removes all of them. The start
# script is idempotent (also usable as a service ExecStartPre /
# start_pre hook if a future batch adds one). SB_FCGI_SOCK /
# SB_FCGI_PID override the paths (tests only).
dynamic_fcgiwrap_start() {
  local dir="${SB_HOME}/subscribe/dynamic"
  local sock="${SB_FCGI_SOCK:-$dir/fcgiwrap.sock}"
  local pidf="${SB_FCGI_PID:-$dir/fcgiwrap.pid}"
  local start_script="$dir/fcgiwrap-start"
  local fcgi=""
  fcgi="$(command -v fcgiwrap 2>/dev/null || ls /usr/sbin/fcgiwrap /usr/bin/fcgiwrap 2>/dev/null | head -1)"
  if [ -z "$fcgi" ]; then
    install_deps fcgiwrap spawn-fcgi 2>/dev/null || true
    fcgi="$(command -v fcgiwrap 2>/dev/null || ls /usr/sbin/fcgiwrap /usr/bin/fcgiwrap 2>/dev/null | head -1)"
  fi
  [ -n "$fcgi" ] || return 1
  command -v spawn-fcgi >/dev/null 2>&1 || return 1
  mkdir -p "$dir" || return 1
  # spawn-fcgi refuses to set uid/gid to 0 explicitly, so no -U/-G
  # flags: it inherits the caller (root). The socket is 0777
  # because nginx runs as www-data here, not root.
  cat > "$start_script" <<EOF
#!/usr/bin/env bash
if [ -s "${pidf}" ] && kill -0 "\$(cat "${pidf}")" 2>/dev/null && [ -S "${sock}" ]; then
  exit 0
fi
[ -s "${pidf}" ] && kill "\$(cat "${pidf}")" 2>/dev/null
rm -f "${sock}" "${pidf}"
$(command -v spawn-fcgi) -s "${sock}" -M 0777 -P "${pidf}" -- "${fcgi}" >/dev/null 2>&1
EOF
  chmod +x "$start_script"
  if [ -s "$pidf" ] && kill -0 "$(cat "$pidf")" 2>/dev/null && [ -S "$sock" ]; then
    return 0
  fi
  [ -s "$pidf" ] && kill "$(cat "$pidf")" 2>/dev/null
  rm -f "$sock" "$pidf"
  spawn-fcgi -s "$sock" -M 0777 -P "$pidf" -- "$fcgi" >/dev/null 2>&1 || return 1
  # spawn-fcgi forks and returns at once; the socket appears a
  # moment later, so retry briefly before declaring failure.
  local i=0
  while [ "$i" -lt 10 ]; do
    [ -S "$sock" ] && return 0
    sleep 0.2
    i=$((i + 1))
  done
  return 1
}
# Stop the fcgiwrap worker started by dynamic_fcgiwrap_start. Only
# the recorded PID is signalled; the socket and pidfile are removed.
dynamic_fcgiwrap_stop() {
  local dir="${SB_HOME}/subscribe/dynamic"
  local sock="${SB_FCGI_SOCK:-$dir/fcgiwrap.sock}"
  local pidf="${SB_FCGI_PID:-$dir/fcgiwrap.pid}"
  [ -s "$pidf" ] && kill "$(cat "$pidf")" 2>/dev/null
  rm -f "$sock" "$pidf"
  return 0
}
# Clean up all dynamic-subscription runtime state without touching
# the static subscription: stop the worker and delete the dynamic
# directory (render.sh + startup script + meta + socket + pidfile).
dynamic_cleanup() {
  dynamic_fcgiwrap_stop
  rm -rf "${SB_HOME}/subscribe/dynamic"
}
# Probe the dynamic subscription endpoint: HTTP 200 + a body that
# decodes to node links. Tries the UUID-prefixed URL first (H-21),
# then the legacy /sub/auto (pre-Batch-D nginx config). When dynamic
# mode is on, the fcgiwrap worker must also be alive — that is the
# signal that distinguishes dynamic from the static fallback.
dynamic_probe() {
  local port="${WIZ_NGINX_PORT:-8080}" uuid="${WIZ_UUID:-}"
  local dir="${SB_HOME}/subscribe/dynamic"
  local sock="${SB_FCGI_SOCK:-$dir/fcgiwrap.sock}"
  local pidf="${SB_FCGI_PID:-$dir/fcgiwrap.pid}"
  if [ "${WIZ_SUBSCRIBE:-no}" = "dynamic" ]; then
    { [ -S "$sock" ] && [ -s "$pidf" ] && kill -0 "$(cat "$pidf")" 2>/dev/null; } || return 1
  fi
  local url="" body=""
  local -a urls=()
  [ -n "$uuid" ] && urls+=("http://127.0.0.1:${port}/${uuid}/sub/auto")
  urls+=("http://127.0.0.1:${port}/sub/auto")
  for url in "${urls[@]}"; do
    body="$(curl -fsS --max-time 5 -A "v2rayn" "$url" 2>/dev/null || true)"
    [ -n "$body" ] || continue
    if printf '%s' "$body" | base64 -d 2>/dev/null | grep -q "://"; then
      return 0
    fi
  done
  return 1
}
# Roll dynamic subscription back to static: stop the worker, drop
# the dynamic directory, rewrite nginx. Used after a failed probe.
dynamic_rollback_to_static() {
  WIZ_SUBSCRIBE="yes"
  save_install_env
  dynamic_cleanup
  write_nginx_conf 2>/dev/null || true
  svc reload nginx 2>/dev/null || start_nginx_safe 2>/dev/null || true
  msg_warn "$(tr_text dyn_probe_failed)"
}
# ---------------------------------------------------------------------------
# v1.0.24 (Batch B): Argo credential helpers.
# ---------------------------------------------------------------------------
# Print $1 with leading/trailing whitespace removed.
trim_ws() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}
# True when $1 exists and contains at least one non-whitespace byte.
# A whitespace-only file must not fool the [ -s ] size test (P0-6).
file_has_content() {
  [ -s "$1" ] && grep -q '[^[:space:]]' "$1" 2>/dev/null
}
# Persist an Argo domain: argo_domain file + WIZ_ARGO_DOMAIN +
# install.env (when it exists). Used by the resolvers so a domain
# found inside a command substitution still survives (P0-9: the
# assignment alone would be lost in the subshell).
save_argo_domain() {
  local domain="$1"
  [ -n "$domain" ] || return 1
  printf '%s' "$domain" > "${SB_HOME}/argo_domain"
  WIZ_ARGO_DOMAIN="$domain"
  if [ -f "${SB_HOME}/install.env" ]; then
    if grep -q "^WIZ_ARGO_DOMAIN=" "${SB_HOME}/install.env" 2>/dev/null; then
      sed -i "s|^WIZ_ARGO_DOMAIN='.*'|WIZ_ARGO_DOMAIN='${domain}'|" "${SB_HOME}/install.env"
    else
      printf "WIZ_ARGO_DOMAIN='%s'\n" "$domain" >> "${SB_HOME}/install.env"
    fi
  fi
  return 0
}
# Validate one Argo credential. Sets ARGO_AUTH_CLEAN (trimmed, and
# extracted when a whole command was pasted) and ARGO_AUTH_KIND
# (json | token | api). Returns 0 when valid, 1 otherwise.
# Rules (H-8): trim first (a leading-space "{" is JSON, not a token);
# a pasted full command ("cloudflared tunnel run --token eyJ...") is
# reduced to its token; JSON must contain TunnelSecret; a tunnel
# token is a JWT of plausible length (~120-250 chars); anything else
# of 30-69 chars is a Cloudflare API token. Empty input is invalid.
is_valid_argo_auth() {
  local raw="$1" v=""
  ARGO_AUTH_CLEAN=""; ARGO_AUTH_KIND=""
  v="$(trim_ws "$raw")"
  [ -n "$v" ] || return 1
  if [ "${v:0:1}" = "{" ]; then
    case "$v" in
      *TunnelSecret*) ARGO_AUTH_CLEAN="$v"; ARGO_AUTH_KIND="json"; return 0 ;;
      *) return 1 ;;
    esac
  fi
  # Pasted command or stray whitespace: the credential is the field
  # after --token, else the last whitespace-separated field.
  case "$v" in
    *--token*) v="$(trim_ws "${v##*--token}")"; v="${v%%[[:space:]]*}" ;;
    *[[:space:]]*) v="${v##*[[:space:]]}" ;;
  esac
  [ -n "$v" ] || return 1
  if [ "${v:0:1}" = "{" ]; then
    case "$v" in
      *TunnelSecret*) ARGO_AUTH_CLEAN="$v"; ARGO_AUTH_KIND="json"; return 0 ;;
      *) return 1 ;;
    esac
  fi
  local len="${#v}"
  case "$v" in
    eyJ*)
      if [ "$len" -ge 120 ] && [ "$len" -le 250 ]; then
        ARGO_AUTH_CLEAN="$v"; ARGO_AUTH_KIND="token"; return 0
      fi
      return 1
      ;;
    *)
      if [ "$len" -ge 30 ] && [ "$len" -le 69 ]; then
        ARGO_AUTH_CLEAN="$v"; ARGO_AUTH_KIND="api"; return 0
      fi
      return 1
      ;;
  esac
}
# Ask for an Argo credential with validation, up to 6 attempts.
# On success sets WIZ_ARGO_AUTH to the cleaned value and returns 0.
# On failure clears WIZ_ARGO_AUTH and returns 1; no bad credential
# is ever written. (H-8)
prompt_argo_auth() {
  local i raw=""
  for i in 1 2 3 4 5 6; do
    ask_line "$(tr_text enter_argo_auth):" raw
    if is_valid_argo_auth "$raw"; then
      WIZ_ARGO_AUTH="$ARGO_AUTH_CLEAN"
      return 0
    fi
    if [ -z "$(trim_ws "$raw")" ]; then
      msg_warn "$(tr_text argo_auth_empty)"
    else
      msg_warn "$(tr_text argo_auth_bad)"
    fi
    note_bad_input
  done
  msg_warn "$(tr_text argo_auth_failed)"
  WIZ_ARGO_AUTH=""
  return 1
}
# Create a tunnel from a Cloudflare API token (H-9 wiring for the
# previously dead create_argo_via_api). $1 = API token. Prompts for
# account ID, zone ID and domain (up to 3 rounds), then calls the
# API. On success deletes the JSON credential file (P0-6 interplay),
# sets WIZ_ARGO_DOMAIN, and stores the real tunnel token in
# WIZ_ARGO_AUTH so setup_argo() later writes the same token back
# instead of the API token. Returns 0 on success, 1 on failure.
argo_api_create_flow() {
  local api_token="$1" account="" zone="" domain="" i=""
  for i in 1 2 3; do
    msg_info "$(tr_text argo_api_need)"
    ask_line "$(tr_text argo_api_account):" account
    ask_line "$(tr_text argo_api_zone):" zone
    ask_line "$(tr_text argo_api_domain):" domain
    account="$(trim_ws "$account")"; zone="$(trim_ws "$zone")"; domain="$(trim_ws "$domain")"
    if [ -z "$account" ] || [ -z "$zone" ] || [ -z "$domain" ]; then
      msg_warn "$(tr_text argo_api_missing)"
      continue
    fi
    if create_argo_via_api "$api_token" "$account" "$zone" "$domain"; then
      rm -f "$SB_ARGO_CONF"
      WIZ_ARGO_DOMAIN="$domain"
      WIZ_ARGO_AUTH="$(cat "${SB_HOME}/argo_token" 2>/dev/null)"
      msg_ok "$(tr_text argo_api_ok)"
      return 0
    fi
    msg_warn "$(tr_text argo_api_failed)"
  done
  return 1
}
# Reconcile the stored Argo credential files with the current
# WIZ_ARGO type: delete the credential file of the WRONG type.
# No args; Batch A calls it from post_update_regen() during menu-13
# upgrades, so it also cleans up pre-v1.0.24 dual-file installs.
# Whitespace-only files count as absent (P0-6).
reconcile_argo_credentials() {
  local auth=""
  auth="$(trim_ws "${WIZ_ARGO_AUTH:-}")"
  case "${WIZ_ARGO:-}" in
    token)
      if [ -n "$auth" ]; then
        case "$auth" in
          \{*) rm -f "${SB_HOME}/argo_token" ;;
          *) rm -f "$SB_ARGO_CONF" ;;
        esac
      elif file_has_content "${SB_HOME}/argo_token"; then
        rm -f "$SB_ARGO_CONF"
      elif file_has_content "$SB_ARGO_CONF"; then
        rm -f "${SB_HOME}/argo_token"
      fi
      ;;
    try)
      rm -f "${SB_HOME}/argo_token" "$SB_ARGO_CONF"
      ;;
  esac
  return 0
}
# JSON mode has no log-derived domain source, so record the tunnel
# id + ingress in tunnel.yml when the JSON credential is written;
# resolve_fixed_domain() reads the hostname back from it as a
# fallback (H-10). The daemon still uses argo.json; this file is
# only a domain source.
write_argo_tunnel_yml() {
  local tid="" host="${WIZ_ARGO_DOMAIN:-}" port="${WIZ_NGINX_PORT:-8080}"
  tid="$(grep -oE '"TunnelID"[[:space:]]*:[[:space:]]*"[^"]+"' "$SB_ARGO_CONF" 2>/dev/null | head -1 | cut -d'"' -f4)"
  {
    printf 'tunnel: %s\n' "$tid"
    printf 'credentials-file: %s\n' "$SB_ARGO_CONF"
    printf 'ingress:\n'
    if [ -n "$host" ]; then
      printf '  - hostname: %s\n' "$host"
      printf '    service: http://127.0.0.1:%s\n' "$port"
    else
      printf '  - service: http://127.0.0.1:%s\n' "$port"
    fi
    printf '  - service: http_status:404\n'
  } > "${SB_HOME}/tunnel.yml"
}
# Cloudflare API: create a tunnel and a DNS record, store the token.
# $1 = api token, $2 = account id, $3 = zone id, $4 = domain.
create_argo_via_api() {
  local token="$1" account="$2" zone="$3" domain="$4"
  local api="https://api.cloudflare.com/client/v4"
  local body resp tunnel_id tunnel_token
  body="$(printf '{"name":"sing-box-%s","config_src":"cloudflare"}' "$(date +%s)")"
  resp="$(curl -fsSL --max-time 20 -X POST "$api/accounts/${account}/cfd_tunnel" \
    -H "Authorization: Bearer ${token}" -H "Content-Type: application/json" \
    -d "$body" 2>/dev/null || true)"
  tunnel_id="$(printf '%s' "$resp" | grep -oE '"id"[[:space:]]*:[[:space:]]*"[^"]+"' | head -1 | cut -d'"' -f4)"
  tunnel_token="$(printf '%s' "$resp" | grep -oE '"token"[[:space:]]*:[[:space:]]*"[^"]+"' | head -1 | cut -d'"' -f4)"
  [ -n "$tunnel_id" ] || return 1
  [ -n "$tunnel_token" ] || return 1
  # DNS record pointing at the tunnel.
  curl -fsSL --max-time 20 -X POST "$api/zones/${zone}/dns_records" \
    -H "Authorization: Bearer ${token}" -H "Content-Type: application/json" \
    -d "{\"type\":\"CNAME\",\"name\":\"${domain}\",\"content\":\"${tunnel_id}.cfargotunnel.com\",\"proxied\":true}" >/dev/null 2>&1 || true
  printf '%s' "$tunnel_token" > "${SB_HOME}/argo_token"
  chmod 600 "${SB_HOME}/argo_token" 2>/dev/null || true
  printf '%s' "$domain" > "${SB_HOME}/argo_domain"
  return 0
}
# v1.0.30: pick a random free port (10000-60000) for the nginx
# listener used by a try tunnel. Sets WIZ_NGINX_PORT and saves
# install.env. Returns 1 when no free port was found after a few
# tries (the caller keeps the current port).
assign_try_nginx_port() {
  local i p=""
  for i in 1 2 3 4 5 6 7 8 9 10; do
    p=$((RANDOM % 50001 + 10000))
    if is_port_free "$p"; then
      WIZ_NGINX_PORT="$p"
      save_install_env
      return 0
    fi
  done
  return 1
}

# v1.0.30: after an Argo (re)setup the nginx listener port may have
# moved (a try tunnel picks a random port; switching from try to a
# fixed tunnel resets it to 8080). Rewrite the nginx config and
# reload nginx when the port moved, so the tunnel forward URL and
# the listener always match. No-op when the subscription is off or
# the port did not change. $1 = the port before the Argo setup.
sync_nginx_port_after_argo() {
  local before="$1"
  [ "${WIZ_SUBSCRIBE:-no}" = "no" ] && return 0
  [ "${WIZ_NGINX_PORT:-8080}" != "$before" ] || return 0
  write_nginx_conf
  svc reload nginx 2>/dev/null || start_nginx_safe || true
  return 0
}

setup_argo() {
  # Called during install when a WebSocket protocol is present and the user
  # chose Argo. Returns 0 when a tunnel is configured.
  [ -n "$WIZ_ARGO" ] && [ "$WIZ_ARGO" != "no" ] || return 1
  # v1.0.30: a try tunnel gets a random local nginx port — but only
  # when the port is still the 8080 default, so an Argo restart and
  # an explicitly customized port are never touched. It must be
  # picked here, before write_argo_daemon writes the forward URL.
  if [ "$WIZ_ARGO" = "try" ] && [ "${WIZ_NGINX_PORT:-8080}" = "8080" ]; then
    assign_try_nginx_port || true
  fi
  install_cloudflared || return 1
  write_argo_daemon
  case "$WIZ_ARGO" in
    token)
      # v1.0.24 (Batch B, P0-6): trim first (a leading-space "{" is
      # JSON, not a token), and delete the stale file of the OTHER
      # type even when the new credential is empty — the deletes
      # live outside the non-empty guard now, so switching types
      # with an empty input can no longer leave the old file
      # behind for the daemon to keep running.
      WIZ_ARGO_AUTH="$(trim_ws "${WIZ_ARGO_AUTH:-}")"
      # A preset (flag/config) credential is validated here too:
      # invalid input, and API tokens (which need account/zone/
      # domain that are only asked interactively), are refused
      # instead of being written as a tunnel token.
      if [ -n "$WIZ_ARGO_AUTH" ]; then
        if ! is_valid_argo_auth "$WIZ_ARGO_AUTH" || [ "$ARGO_AUTH_KIND" = "api" ]; then
          msg_err "$(tr_text argo_auth_bad)"
          return 1
        fi
        WIZ_ARGO_AUTH="$ARGO_AUTH_CLEAN"
      fi
      case "$WIZ_ARGO_AUTH" in
        \{*)
          # Real JSON credentials (a "{" object, containing
          # TunnelSecret): store as-is and let cloudflared use
          # them as a config file.
          printf '%s' "$WIZ_ARGO_AUTH" > "$SB_ARGO_CONF"
          chmod 600 "$SB_ARGO_CONF" 2>/dev/null || true
          rm -f "${SB_HOME}/argo_token"
          # H-10: record the ingress in tunnel.yml so the fixed
          # domain has a source even when the log line is missing.
          write_argo_tunnel_yml
          ;;
        ?*)
          # Anything else is a tunnel token. A Cloudflare tunnel
          # token is a JWT starting with "eyJ"; argo-daemon runs
          # it with `cloudflared tunnel run --token`. (v1.0.16:
          # the old pattern also matched "eyJ*" as JSON and wrote
          # the token to argo.json, where cloudflared failed to
          # parse it as YAML and the service looped on exit 1.)
          printf '%s' "$WIZ_ARGO_AUTH" > "${SB_HOME}/argo_token"
          chmod 600 "${SB_HOME}/argo_token" 2>/dev/null || true
          rm -f "$SB_ARGO_CONF"
          ;;
        *)
          # Empty credential: nothing to write, but the stale JSON
          # file must still go, or the daemon keeps running it
          # while the menu shows Token.
          rm -f "$SB_ARGO_CONF"
          ;;
      esac
      ;;
    try|*)
      # Temporary tunnel: cloudflared picks a random trycloudflare.com
      # domain at runtime. The domain is resolved after first start
      # by reading the daemon log.
      rm -f "${SB_HOME}/argo_token" "$SB_ARGO_CONF"
      ;;
  esac
  if [ -n "$WIZ_ARGO_DOMAIN" ]; then
    printf '%s' "$WIZ_ARGO_DOMAIN" > "${SB_HOME}/argo_domain"
  fi
  return 0
}
# After the tunnel starts, find its public domain from the log.
# v1.0.16: the log is chronological, so take the NEWEST domain
# (tail -1), not the oldest (head -1). A restarted tunnel gets a new
# domain and the old one is dead (that is how a stale domain got
# written before). Used by `cj --sync-argo` and the 5-minute timer.
resolve_try_domain() {
  local log="/var/log/argo.log" domain=""
  if [ -s "$log" ]; then
    domain="$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' "$log" | tail -1 | sed 's#https://##')"
  fi
  # v1.0.6: nothing wrote /var/log/argo.log before (the argo.service
  # unit had no log redirect), so also try the systemd journal.
  if [ -z "$domain" ] && command -v journalctl >/dev/null 2>&1; then
    domain="$(journalctl -u argo --no-pager -n 300 2>/dev/null | grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' | tail -1 | sed 's#https://##')"
  fi
  if [ -n "$domain" ]; then
    # v1.0.24 (Batch B, P0-9): also update WIZ_ARGO_DOMAIN and
    # persist it to install.env — callers used to discard the
    # printed value, so a fresh try install kept the CDN domain.
    save_argo_domain "$domain"
    printf '%s' "$domain"
  fi
}

# v1.0.19: detect the fixed (Token) tunnel hostname from the argo
# log. When cloudflared starts with a token it fetches the tunnel
# config from Cloudflare and logs "Updated to new configuration"
# with the ingress JSON, which carries the public hostname. One
# token = one tunnel = one hostname, so the hostname follows the
# token and must be detected, never hardcoded. Parses the NEWEST
# such line (tail -1) from /var/log/argo.log (falls back to the
# systemd journal). On success writes ${SB_HOME}/argo_domain,
# updates WIZ_ARGO_DOMAIN + install.env, and prints the hostname.
# On failure prints nothing and returns 1; callers must not break
# the setup flow when detection fails.
resolve_fixed_domain() {
  [ "${WIZ_ARGO:-}" = "token" ] || return 1
  local log="/var/log/argo.log" domain="" line="" i=""
  # v1.0.24 (Batch B, H-10): retry a few times — cloudflared may
  # not have logged the config line yet when the caller runs, and
  # a single sleep-2 + one parse used to miss it permanently.
  for i in 1 2 3 4 5; do
    line=""
    if [ -s "$log" ]; then
      line="$(grep 'Updated to new configuration' "$log" 2>/dev/null | tail -1)"
    fi
    if [ -z "$line" ] && command -v journalctl >/dev/null 2>&1; then
      line="$(journalctl -u argo --no-pager -n 300 2>/dev/null | grep 'Updated to new configuration' | tail -1)"
    fi
    [ -n "$line" ] && break
    sleep 2
  done
  if [ -n "$line" ]; then
    # The log embeds the ingress JSON with escaped quotes:
    # config="{\"ingress\":[{\"hostname\":\"example.com\", ...}]}"
    domain="$(printf '%s' "$line" | grep -oE '\\"hostname\\":\\"[^\\"]+' | head -1 | sed 's/.*\\"//')"
    if [ -z "$domain" ]; then
      domain="$(printf '%s' "$line" | grep -oE '"hostname":"[^"]+' | head -1 | sed 's/.*:"//')"
    fi
  fi
  # Fallbacks when the log line never appears: the ingress hostname
  # recorded in tunnel.yml (JSON mode), then the stored domain —
  # a missed detection must not wipe a known-good domain.
  if [ -z "$domain" ] && [ -s "${SB_HOME}/tunnel.yml" ]; then
    domain="$(grep -m1 'hostname:' "${SB_HOME}/tunnel.yml" 2>/dev/null | sed 's/.*hostname:[[:space:]]*//;s/[[:space:]]*$//')"
  fi
  if [ -z "$domain" ] && [ -s "${SB_HOME}/argo_domain" ]; then
    domain="$(trim_ws "$(cat "${SB_HOME}/argo_domain" 2>/dev/null)")"
  fi
  [ -n "$domain" ] || return 1
  save_argo_domain "$domain"
  # Keep tunnel.yml in sync so the fallback stays correct.
  [ -s "${SB_HOME}/tunnel.yml" ] && write_argo_tunnel_yml
  printf '%s' "$domain"
}

# v1.0.16: `cj --sync-argo` — refresh the try-tunnel domain.
# Reads the NEWEST tunnel domain from the argo log and, if it differs
# from the stored one, updates argo_domain + install.env and
# re-exports the subscription. Token tunnels have a fixed domain, so
# this is a no-op for them; Argo off is a no-op too. Only touches the
# subscription file; no sing-box/nginx restart. Run every 5 minutes
# by the sb-sync-argo timer (see install_argo_sync_timer).
sync_argo_domain() {
  local stored="" newest="" line=""
  load_install_env 2>/dev/null || { msg_info "$(tr_text argo_sync_not_installed)"; return 0; }
  case "${WIZ_ARGO:-no}" in
    token)
      # v1.0.24 (Batch B, H-10): the timer used to be a no-op for
      # fixed tunnels, so a domain missed at install time stayed
      # missing. Probe the log (with retries + stored fallbacks)
      # the same way the install path does.
      newest="$(resolve_fixed_domain || true)"
      if [ -z "$newest" ]; then
        msg_info "$(tr_text argo_sync_fixed)"
        return 0
      fi
      ;;
    try)
      newest="$(resolve_try_domain)"
      if [ -z "$newest" ]; then
        msg_info "$(tr_text argo_sync_no_domain)"
        return 0
      fi
      ;;
    *)
      msg_info "$(tr_text argo_sync_off)"
      return 0
      ;;
  esac
  stored="$(cat "${SB_HOME}/argo_domain" 2>/dev/null || true)"
  [ -n "$stored" ] || stored="${WIZ_ARGO_DOMAIN:-}"
  if [ "$newest" = "$stored" ] && [ "$newest" = "${WIZ_ARGO_DOMAIN:-}" ]; then
    printf -v line "$(tr_text argo_sync_no_change)" "$newest"
    msg_info "$line"
    return 0
  fi
  save_argo_domain "$newest"
  export_list >/dev/null
  printf -v line "$(tr_text argo_sync_done)" "$newest"
  msg_ok "$line"
}

# v1.0.16: install + enable the 5-minute Argo sync timer.
# A oneshot service runs `installer.sh --sync-argo`; the timer fires
# every 5 minutes (and 1 minute after boot). systemd only; on
# non-systemd machines, or when the unit dir is not writable, this
# is a silent no-op. Called from run_install (fresh install) and
# show_version / menu 6 (upgrade), so existing installs get it too.
# SB_SYNC_TIMER_DIR overrides the unit dir (tests only).
install_argo_sync_timer() {
  local unit_dir="${SB_SYNC_TIMER_DIR:-/etc/systemd/system}"
  command -v systemctl >/dev/null 2>&1 || return 0
  [ -d "$unit_dir" ] || return 0
  [ -w "$unit_dir" ] || return 0
  cat > "$unit_dir/sb-sync-argo.service" <<'EOS'
[Unit]
Description=Sync Argo tunnel domain and re-export subscription
After=network.target

[Service]
Type=oneshot
ExecStart=/etc/sing-box/installer.sh --sync-argo
EOS
  cat > "$unit_dir/sb-sync-argo.timer" <<'EOS'
[Unit]
Description=Sync Argo tunnel domain every 5 minutes

[Timer]
OnBootSec=1min
OnUnitActiveSec=5min
Persistent=true

[Install]
WantedBy=timers.target
EOS
  systemctl daemon-reload 2>/dev/null || true
  systemctl enable --now sb-sync-argo.timer 2>/dev/null || true
}

# v1.0.24 (H-16): whether Argo should be running. This is the SAME
# expression as the Argo start condition in run_install(); both the
# start and the verification use this helper, so a stale argo_token
# can never make Argo start but skip verification (or vice versa).
argo_should_run() {
  [ -s "${SB_HOME}/argo_token" ] || [ -s "$SB_ARGO_CONF" ] || [ "${WIZ_ARGO:-no}" = "try" ]
}
# v1.0.24 (H-16): verify the installed services are really healthy,
# not just "active". No args; returns 0 when everything expected is
# up, 1 with a clear error otherwise. It does NOT stop anything
# itself — the caller decides the rollback (run_install stops the
# services it just started; menu 8 leaves them running and reports).
# Defined with exactly this name and no args so Batch A can call it
# from show_version after binary upgrades. Business-level checks:
# sing-box must be active; nginx (when the subscription is on) must
# answer the subscription path with HTTP 200 — the H-21 prefixed
# path /${WIZ_UUID}/sub when a UUID is set, falling back to the
# current plain /sub; Argo (when argo_should_run) must be active
# AND have a non-empty resolved tunnel domain.
verify_install_services() {
  local ok=1 i nginx_port="" code="" domain=""
  for i in 1 2 3 4 5; do svc_is_active sing-box && break; sleep 2; done
  if ! svc_is_active sing-box; then
    msg_err "Service verification failed: sing-box is not running."
    ok=0
  fi
  if [ "${WIZ_SUBSCRIBE:-no}" != "no" ]; then
    nginx_port="${WIZ_NGINX_PORT:-8080}"
    for i in 1 2 3 4 5; do svc_is_active nginx && break; sleep 2; done
    if ! svc_is_active nginx; then
      msg_err "Service verification failed: nginx is not running but the subscription is enabled."
      ok=0
    elif command -v curl >/dev/null 2>&1; then
      code="000"
      if [ -n "${WIZ_UUID:-}" ]; then
        code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "http://127.0.0.1:${nginx_port}/${WIZ_UUID}/sub" 2>/dev/null || echo 000)"
      fi
      if [ "$code" != "200" ]; then
        code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "http://127.0.0.1:${nginx_port}/sub" 2>/dev/null || echo 000)"
      fi
      if [ "$code" != "200" ]; then
        msg_err "Service verification failed: nginx is running but the subscription does not answer HTTP 200 (got ${code})."
        ok=0
      fi
    else
      msg_err "Service verification failed: curl is missing, cannot check the subscription endpoint."
      ok=0
    fi
  fi
  if argo_should_run; then
    for i in 1 2 3 4 5; do svc_is_active argo && break; sleep 2; done
    if ! svc_is_active argo; then
      msg_err "Service verification failed: Argo is not running."
      ok=0
    else
      domain="$(cat "${SB_HOME}/argo_domain" 2>/dev/null || true)"
      [ -n "$domain" ] || domain="${WIZ_ARGO_DOMAIN:-}"
      if [ -z "$domain" ]; then
        if [ "${WIZ_ARGO:-}" = "try" ]; then domain="$(resolve_try_domain 2>/dev/null || true)";
        elif [ "${WIZ_ARGO:-}" = "token" ]; then domain="$(resolve_fixed_domain 2>/dev/null || true)"; fi
      fi
      if [ -z "$domain" ]; then
        msg_err "Service verification failed: Argo is running but no tunnel domain could be resolved."
        ok=0
      fi
    fi
  fi
  [ "$ok" = "1" ]
}

# ---------------------------------------------------------------------------
# 13. Firewall and port hopping
# ---------------------------------------------------------------------------
firewall_backend() {
  if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -qi active; then printf 'ufw';
  elif command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state 2>/dev/null | grep -q running; then printf 'firewalld';
  elif command -v nft >/dev/null 2>&1; then printf 'nft';
  elif command -v iptables >/dev/null 2>&1; then printf 'iptables';
  else printf 'none'; fi
}
# v1.0.24 (H-20): make sure the nft `inet filter` table/chain exist
# before adding a rule to them. Idempotent; returns 1 with an error
# (never a swallowed `|| true`) when the table cannot be created.
nft_ensure_filter() {
  if ! nft list table inet filter >/dev/null 2>&1; then
    nft add table inet filter 2>/dev/null || { msg_err "nft: cannot create table inet filter."; return 1; }
  fi
  if ! nft list chain inet filter input >/dev/null 2>&1; then
    nft add chain inet filter input '{ type filter hook input priority filter; policy accept; }' 2>/dev/null || { msg_err "nft: cannot create chain inet filter input."; return 1; }
  fi
  return 0
}
# v1.0.24 (H-17): record / unrecord one rule in the firewall state
# file. $1 = "port 8080/tcp" or "range 20000-21000/udp".
firewall_record() {
  mkdir -p "$SB_FIREWALL_DIR"
  grep -qxF "$1" "$SB_FIREWALL_STATE_FILE" 2>/dev/null || printf '%s\n' "$1" >> "$SB_FIREWALL_STATE_FILE"
}
firewall_unrecord() {
  local tmp="${SB_TMP}/fw-state"
  [ -s "$SB_FIREWALL_STATE_FILE" ] || return 0
  mkdir -p "$SB_TMP"
  grep -vxF "$1" "$SB_FIREWALL_STATE_FILE" 2>/dev/null > "$tmp" || true
  mv "$tmp" "$SB_FIREWALL_STATE_FILE" 2>/dev/null || true
}
# v1.0.24 (H-17): persist the live firewall rules where the backend
# supports it, so a reboot does not lose them. Best effort.
firewall_persist() {
  local backend
  backend="$(firewall_backend)"
  case "$backend" in
    ufw) ufw reload >/dev/null 2>&1 || true ;;
    firewalld) firewall-cmd --reload >/dev/null 2>&1 || true ;;
    nft)
      if command -v netfilter-persistent >/dev/null 2>&1; then netfilter-persistent save >/dev/null 2>&1 || true;
      elif [ -f /etc/nftables.conf ]; then nft list ruleset > /etc/nftables.conf 2>/dev/null || true; fi
      ;;
    iptables)
      if command -v netfilter-persistent >/dev/null 2>&1; then netfilter-persistent save >/dev/null 2>&1 || true;
      elif [ -d /etc/iptables ]; then iptables-save > /etc/iptables/rules.v4 2>/dev/null || true; ip6tables-save > /etc/iptables/rules.v6 2>/dev/null || true;
      elif uses_openrc && command -v rc-service >/dev/null 2>&1; then rc-service iptables save >/dev/null 2>&1 || true; rc-service ip6tables save >/dev/null 2>&1 || true; fi
      ;;
  esac
  return 0
}
allow_port() {
  local port="$1" proto="${2:-tcp}" backend
  backend="$(firewall_backend)"
  mkdir -p "$SB_FIREWALL_DIR"
  grep -qx "$port/$proto" "$SB_FIREWALL_PORTS_FILE" 2>/dev/null || printf '%s/%s\n' "$port" "$proto" >> "$SB_FIREWALL_PORTS_FILE"
  case "$backend" in
    ufw) ufw allow "${port}/${proto}" >/dev/null 2>&1 || true ;;
    firewalld) firewall-cmd --permanent --add-port="${port}/${proto}" >/dev/null 2>&1; firewall-cmd --reload >/dev/null 2>&1 || true ;;
    nft)
      # v1.0.24 (H-20): create the table/chain first; a failure is
      # reported and returned, never swallowed by `|| true`.
      nft_ensure_filter || return 1
      nft add rule inet filter input "${proto}" dport "$port" accept 2>/dev/null || { msg_err "nft: failed to allow ${port}/${proto}."; return 1; }
      ;;
    iptables) iptables -C INPUT -p "$proto" --dport "$port" -j ACCEPT 2>/dev/null || iptables -I INPUT -p "$proto" --dport "$port" -j ACCEPT 2>/dev/null || true ;;
  esac
  firewall_record "port ${port}/${proto}"
}
remove_port_rule() {
  local port="$1" proto="${2:-tcp}" backend
  backend="$(firewall_backend)"
  sed -i "\#^${port}/${proto}\$#d" "$SB_FIREWALL_PORTS_FILE" 2>/dev/null || true
  firewall_unrecord "port ${port}/${proto}"
  case "$backend" in
    ufw) ufw delete allow "${port}/${proto}" >/dev/null 2>&1 || true ;;
    firewalld) firewall-cmd --permanent --remove-port="${port}/${proto}" >/dev/null 2>&1; firewall-cmd --reload >/dev/null 2>&1 || true ;;
    nft) nft delete rule inet filter input "${proto}" dport "$port" accept 2>/dev/null || true ;;
    iptables) iptables -D INPUT -p "$proto" --dport "$port" -j ACCEPT 2>/dev/null || true ;;
  esac
}
# v1.0.24 (P0-4): open a whole port range on the live backend
# (Hysteria2 port hopping), instead of sampling one port in N.
# Records "range START-END/proto" in the state file.
allow_port_range() {
  local start="$1" end="$2" proto="${3:-udp}" backend
  backend="$(firewall_backend)"
  case "$backend" in
    ufw) ufw allow "${start}:${end}/${proto}" >/dev/null 2>&1 || true ;;
    firewalld) firewall-cmd --permanent --add-port="${start}-${end}/${proto}" >/dev/null 2>&1; firewall-cmd --reload >/dev/null 2>&1 || true ;;
    nft)
      nft_ensure_filter || return 1
      nft add rule inet filter input "${proto}" dport "${start}-${end}" accept 2>/dev/null || { msg_err "nft: failed to allow ${start}-${end}/${proto}."; return 1; }
      ;;
    iptables) iptables -C INPUT -p "$proto" --dport "${start}:${end}" -j ACCEPT 2>/dev/null || iptables -I INPUT -p "$proto" --dport "${start}:${end}" -j ACCEPT 2>/dev/null || true ;;
  esac
  firewall_record "range ${start}-${end}/${proto}"
}
remove_port_range() {
  local start="$1" end="$2" proto="${3:-udp}" backend
  backend="$(firewall_backend)"
  firewall_unrecord "range ${start}-${end}/${proto}"
  case "$backend" in
    ufw) ufw delete allow "${start}:${end}/${proto}" >/dev/null 2>&1 || true ;;
    firewalld) firewall-cmd --permanent --remove-port="${start}-${end}/${proto}" >/dev/null 2>&1; firewall-cmd --reload >/dev/null 2>&1 || true ;;
    nft) nft delete rule inet filter input "${proto}" dport "${start}-${end}" accept 2>/dev/null || true ;;
    iptables) iptables -D INPUT -p "$proto" --dport "${start}:${end}" -j ACCEPT 2>/dev/null || true ;;
  esac
}
# v1.0.24 (H-17): remove every rule recorded in the state file
# (single ports and ranges), then empty the state file. The file
# content is snapshotted first because removal edits it.
firewall_purge_state() {
  [ -s "$SB_FIREWALL_STATE_FILE" ] || return 0
  local entries="" line="" rest="" port="" proto="" start="" end=""
  entries="$(cat "$SB_FIREWALL_STATE_FILE")"
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    case "$line" in
      port\ *)
        rest="${line#port }"; port="${rest%/*}"; proto="${rest##*/}"
        remove_port_rule "$port" "$proto" 2>/dev/null || true
        ;;
      range\ *)
        rest="${line#range }"; proto="${rest##*/}"; rest="${rest%/*}"; start="${rest%-*}"; end="${rest##*-}"
        remove_port_range "$start" "$end" "$proto" 2>/dev/null || true
        ;;
    esac
  done <<< "$entries"
  : > "$SB_FIREWALL_STATE_FILE"
  return 0
}
# v1.0.24 (H-17): remove only the recorded Hysteria2 hopping range
# rules (used when hopping is disabled or its range changes).
remove_hopping_firewall() {
  [ -s "$SB_FIREWALL_STATE_FILE" ] || return 0
  local entries="" line="" rest="" proto="" start="" end=""
  entries="$(cat "$SB_FIREWALL_STATE_FILE")"
  while IFS= read -r line; do
    case "$line" in
      range\ *)
        rest="${line#range }"; proto="${rest##*/}"; rest="${rest%/*}"; start="${rest%-*}"; end="${rest##*-}"
        remove_port_range "$start" "$end" "$proto" 2>/dev/null || true
        ;;
    esac
  done <<< "$entries"
  return 0
}
sync_firewall() {
  msg_info "$(tr_text firewall_sync)"
  # v1.0.24 (H-17): purge the previously recorded rules first, then
  # rebuild from the current selection and persist the result.
  firewall_purge_state
  local idx port
  for idx in "${SELECTED_IDX[@]}"; do
    port="${PORT_FOR[$idx]:-}"
    [ -n "$port" ] || continue
    # v1.0.24 (H-19): Cloudflare (CF) protocols (7-10) are reached
    # only through nginx / the Argo tunnel, so their inbound ports
    # are NOT opened here — only the nginx port below is opened
    # when CF protocols are present. Direct protocols still get
    # their ports.
    if [ "${PROTO_CF[$idx]:-0}" != "1" ]; then
      allow_port "$port" tcp
    fi
    # UDP inbounds need UDP too: Hysteria2 (0, QUIC/UDP), TUIC (4,
    # QUIC/UDP), Shadowsocks (6, UDP relay), Shadowsocks 2022
    # AES-256 (11, UDP relay, direct-only) and Shadowsocks 2022
    # (15, UDP relay). The CF group (7-10) and all VLESS/VMess/
    # Trojan/H2/gRPC/AnyTLS inbounds are TCP-only.
    case "$idx" in 0|4|6|11|15) allow_port "$port" udp ;; esac
  done
  if [ -n "$WIZ_NGINX_PORT" ]; then allow_port "$WIZ_NGINX_PORT" tcp; fi
  # v1.0.24 (P0-4): open the FULL Hysteria2 hopping range, not
  # sampled ports.
  if [ -n "${WIZ_HY2_HOP:-}" ] && proto_selected 0; then
    allow_port_range "${WIZ_HY2_HOP%%:*}" "${WIZ_HY2_HOP##*:}" udp
  fi
  firewall_persist
}
# v1.0.24 (H-18): strip a previously written sb-hop DNAT block
# from a ufw before.rules file. $1 = file. Idempotent.
ufw_remove_hop_block() {
  local file="$1" tmp=""
  [ -f "$file" ] || return 0
  grep -q '# sb-hop-start' "$file" 2>/dev/null || return 0
  tmp="${SB_TMP}/before.rules"
  mkdir -p "$SB_TMP"
  awk '/^# sb-hop-start$/ { skip=1; next } /^# sb-hop-end$/ { skip=0; next } !skip { print }' "$file" > "$tmp" && mv "$tmp" "$file"
  return 0
}
# Hysteria2 port hopping: forward a range of UDP ports to the real port.
# v1.0.24 (H-18): backends per live firewall — ufw (before.rules
# DNAT block; the whole-range allow is opened by the call sites via
# allow_port_range / sync_firewall), firewalld (forward-port +
# masquerade), nft (sb-hop table), iptables + ip6tables (REDIRECT).
# Rules are persisted via firewall_persist().
add_hopping_nat() {
  local real_port="$1" range="$2"  # range like 20000:21000
  local start="${range%%:*}" end="${range##*:}" backend
  backend="$(firewall_backend)"
  case "$backend" in
    ufw)
      if [ -w "$SB_UFW_BEFORE_RULES" ]; then
        ufw_remove_hop_block "$SB_UFW_BEFORE_RULES"
        awk -v s="$start" -v e="$end" -v r="$real_port" '
          /^\*filter/ && !done {
            print "# sb-hop-start"
            print "*nat"
            print ":PREROUTING ACCEPT [0:0]"
            print "-A PREROUTING -p udp --dport " s ":" e " -j DNAT --to-destination 127.0.0.1:" r
            print "COMMIT"
            print "# sb-hop-end"
            done=1
          }
          { print }
          END {
            if (!done) {
              print "# sb-hop-start"
              print "*nat"
              print ":PREROUTING ACCEPT [0:0]"
              print "-A PREROUTING -p udp --dport " s ":" e " -j DNAT --to-destination 127.0.0.1:" r
              print "COMMIT"
              print "# sb-hop-end"
            }
          }' "$SB_UFW_BEFORE_RULES" > "${SB_TMP}/before.rules" && mv "${SB_TMP}/before.rules" "$SB_UFW_BEFORE_RULES"
        ufw reload >/dev/null 2>&1 || true
      fi
      ;;
    firewalld)
      firewall-cmd --permanent --add-forward-port="port=${start}-${end}:proto=udp:toport=${real_port}" >/dev/null 2>&1 || true
      firewall-cmd --permanent --add-masquerade >/dev/null 2>&1 || true
      firewall-cmd --reload >/dev/null 2>&1 || true
      ;;
    nft)
      nft add table inet sb-hop 2>/dev/null || true
      nft add chain inet sb-hop prerouting '{ type nat hook prerouting priority -100; }' 2>/dev/null || true
      nft add rule inet sb-hop prerouting udp dport "${start}-${end}" redirect to ":${real_port}" 2>/dev/null || true
      ;;
    iptables)
      iptables -t nat -C PREROUTING -p udp --dport "${start}:${end}" -j REDIRECT --to-port "$real_port" 2>/dev/null || iptables -t nat -A PREROUTING -p udp --dport "${start}:${end}" -j REDIRECT --to-port "$real_port" 2>/dev/null || true
      if command -v ip6tables >/dev/null 2>&1; then
        ip6tables -t nat -C PREROUTING -p udp --dport "${start}:${end}" -j REDIRECT --to-port "$real_port" 2>/dev/null || ip6tables -t nat -A PREROUTING -p udp --dport "${start}:${end}" -j REDIRECT --to-port "$real_port" 2>/dev/null || true
      fi
      ;;
    *)
      if command -v nft >/dev/null 2>&1; then
        nft add table inet sb-hop 2>/dev/null || true
        nft add chain inet sb-hop prerouting '{ type nat hook prerouting priority -100; }' 2>/dev/null || true
        nft add rule inet sb-hop prerouting udp dport "${start}-${end}" redirect to ":${real_port}" 2>/dev/null || true
      elif command -v iptables >/dev/null 2>&1; then
        iptables -t nat -C PREROUTING -p udp --dport "${start}:${end}" -j REDIRECT --to-port "$real_port" 2>/dev/null || iptables -t nat -A PREROUTING -p udp --dport "${start}:${end}" -j REDIRECT --to-port "$real_port" 2>/dev/null || true
        if command -v ip6tables >/dev/null 2>&1; then
          ip6tables -t nat -C PREROUTING -p udp --dport "${start}:${end}" -j REDIRECT --to-port "$real_port" 2>/dev/null || ip6tables -t nat -A PREROUTING -p udp --dport "${start}:${end}" -j REDIRECT --to-port "$real_port" 2>/dev/null || true
        fi
      fi
      ;;
  esac
  printf '%s %s\n' "$real_port" "$range" > "${SB_HOME}/hopping.env"
  firewall_persist
}
# v1.0.24 (H-18): remove the hopping NAT from the LIVE rules, not
# only from hopping.env. When hopping.env is missing the range is
# unknown, so every backend is swept for hopping REDIRECT / DNAT /
# forward-port rules and removed. Also drops the recorded hopping
# firewall range rules (H-17). Always returns 0.
remove_hopping_nat() {
  local real_port="" range="" start="" end="" ipt="" line="" args="" fp=""
  if [ -s "${SB_HOME}/hopping.env" ]; then
    read -r real_port range < "${SB_HOME}/hopping.env"
    start="${range%%:*}"; end="${range##*:}"
  fi
  # nft: the whole sb-hop table is ours; drop it if it exists.
  if command -v nft >/dev/null 2>&1; then
    nft list table inet sb-hop >/dev/null 2>&1 && nft delete table inet sb-hop 2>/dev/null || true
  fi
  # iptables + ip6tables: delete the exact rule when the range is
  # known, else sweep every live REDIRECT rule in PREROUTING.
  for ipt in iptables ip6tables; do
    command -v "$ipt" >/dev/null 2>&1 || continue
    if [ -n "$range" ]; then
      "$ipt" -t nat -D PREROUTING -p udp --dport "${start}:${end}" -j REDIRECT --to-port "$real_port" 2>/dev/null || true
    else
      while IFS= read -r line; do
        case "$line" in
          *REDIRECT*)
            args="${line#-A PREROUTING }"
            # shellcheck disable=SC2086
            "$ipt" -t nat -D PREROUTING $args 2>/dev/null || true
            ;;
        esac
      done < <("$ipt" -t nat -S PREROUTING 2>/dev/null | grep -E 'REDIRECT' || true)
    fi
  done
  # ufw: strip the DNAT block from before.rules.
  if [ -f "$SB_UFW_BEFORE_RULES" ]; then
    ufw_remove_hop_block "$SB_UFW_BEFORE_RULES" && ufw reload >/dev/null 2>&1 || true
  fi
  # firewalld: remove every live UDP forward-port.
  if command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state 2>/dev/null | grep -q running; then
    for fp in $(firewall-cmd --permanent --list-forward-ports 2>/dev/null); do
      case "$fp" in
        *proto=udp*) firewall-cmd --permanent --remove-forward-port="$fp" >/dev/null 2>&1 || true ;;
      esac
    done
    firewall-cmd --reload >/dev/null 2>&1 || true
  fi
  remove_hopping_firewall
  rm -f "${SB_HOME}/hopping.env"
  firewall_persist
  return 0
}
# ---------------------------------------------------------------------------
# 14. WARP (Cloudflare WARP as an outbound)
# ---------------------------------------------------------------------------
# v1.0.24 (Batch C): TUN detection. A WireGuard endpoint needs a
# TUN device; without one sing-box fails to start the endpoint, so
# WARP registration and endpoint generation are both skipped.
has_tun() {
  if [ -c /dev/net/tun ] || cat /dev/net/tun 2>&1 | grep -q "in bad state"; then return 0; fi
  return 1
}
# Load normalized WARP credentials from ${SB_HOME}/warp.env into
# WARP_ADDRESS6 / WARP_PRIVATE_KEY / WARP_RESERVED. Returns 1 when
# the file is missing or incomplete.
warp_load_env() {
  local f="${SB_HOME}/warp.env"
  unset WARP_ADDRESS6 WARP_PRIVATE_KEY WARP_RESERVED
  [ -s "$f" ] || return 1
  # shellcheck disable=SC1090
  . "$f"
  [ -n "${WARP_ADDRESS6:-}" ] && [ -n "${WARP_PRIVATE_KEY:-}" ] && [ -n "${WARP_RESERVED:-}" ]
}
# Write 02_endpoints.json (WireGuard warp-ep) from the normalized
# credentials in warp.env. Only called when TUN exists; removes a
# stale endpoint file when credentials are missing/incomplete so a
# half-configured WARP can never break `sing-box check`. The peer
# is the public WARP endpoint (same as the reference).
write_warp_endpoint() {
  local ep="${SB_CONF_DIR}/02_endpoints.json"
  local addr6="" priv="" res="0,0,0" r1=0 r2=0 r3=0
  if has_tun && warp_load_env; then
    # Normalize the address: bare IPv6, no prefix length, no brackets.
    addr6="${WARP_ADDRESS6#[}"
    addr6="${addr6%]}"
    addr6="${addr6%%/*}"
    priv="$WARP_PRIVATE_KEY"
    res="$WARP_RESERVED"
    IFS=',' read -r r1 r2 r3 <<< "$res"
    r1="${r1:-0}"; r2="${r2:-0}"; r3="${r3:-0}"
    local jq
    jq="$(jq_bin)"
    "$jq" -n \
      --arg addr6 "$addr6" --arg priv "$priv" \
      --argjson r1 "$r1" --argjson r2 "$r2" --argjson r3 "$r3" \
      '{endpoints: [{type: "wireguard", tag: "warp-ep", mtu: 1400,
        address: ["172.16.0.2/32", ($addr6 + "/128")],
        private_key: $priv,
        peers: [{address: "engage.cloudflareclient.com", port: 2408,
          public_key: "bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo=",
          allowed_ips: ["0.0.0.0/0", "::/0"],
          reserved: [$r1, $r2, $r3]}]}]}' > "$ep" || { rm -f "$ep"; return 1; }
    return 0
  fi
  rm -f "$ep"
  return 1
}
# Parse a wgcf-profile.conf into staged ${SB_HOME}/warp.env.new
# (WARP_ADDRESS6 / WARP_PRIVATE_KEY / WARP_RESERVED). The staging
# file is installed by the caller only after validation, so a failed
# registration never leaves partial credentials behind. Returns 1
# when the private key or IPv6 address is missing.
warp_profile_to_env() {
  local prof="$1" priv="" addr6=""
  priv="$(awk -F' *= *' '$1 == "PrivateKey" {print $2; exit}' "$prof" 2>/dev/null)"
  addr6="$(awk -F' *= *' '$1 == "Address" && $2 ~ /:/ {gsub(/\/[0-9]+$/, "", $2); print $2; exit}' "$prof" 2>/dev/null)"
  [ -n "$priv" ] && [ -n "$addr6" ] || return 1
  {
    printf 'WARP_ADDRESS6=%s\n' "$addr6"
    printf 'WARP_PRIVATE_KEY=%s\n' "$priv"
    printf 'WARP_RESERVED=%s\n' "0,0,0"
  } > "${SB_HOME}/warp.env.new"
  chmod 600 "${SB_HOME}/warp.env.new" 2>/dev/null || true
  return 0
}
# Parse a WARP registration API response (+ the request private key)
# into staged ${SB_HOME}/warp.env.new. Returns 1 on missing fields.
warp_api_response_to_env() {
  local resp="$1" key="$2"
  local jq
  jq="$(jq_bin)"
  local addr6="" res="0,0,0" r=""
  addr6="$(printf '%s' "$resp" | "$jq" -r '.config.interface.addresses.v6 // empty' 2>/dev/null)"
  [ -n "$addr6" ] && [ -n "$key" ] || return 1
  r="$(printf '%s' "$resp" | "$jq" -r '(.config.peers[0].reserved // []) | join(",")' 2>/dev/null)"
  [ -n "$r" ] && res="$r"
  {
    printf 'WARP_ADDRESS6=%s\n' "$addr6"
    printf 'WARP_PRIVATE_KEY=%s\n' "$key"
    printf 'WARP_RESERVED=%s\n' "$res"
  } > "${SB_HOME}/warp.env.new"
  chmod 600 "${SB_HOME}/warp.env.new" 2>/dev/null || true
  return 0
}
# Normalize a WARP private key to the standard base64 form sing-box
# accepts (44 chars, +/ alphabet, = padding). Accepts 43-char
# base64url (unpadded) and 44-char padded keys in either alphabet.
# sing-box 1.14.4 rejects unpadded and URL-safe keys (verified with
# `sing-box check`: "illegal base64 data"), so the stored form must
# always be standard base64.
warp_normalize_key() {
  local k="$1"
  k="$(printf '%s' "$k" | tr -- '-_' '+/')"
  if [ "${#k}" = "43" ]; then k="${k}="; fi
  printf '%s' "$k"
}
# Main PID of the running sing-box service (empty when not running).
singbox_pid() {
  local pid=""
  if uses_openrc; then
    pid="$(cat /var/run/sing-box.pid 2>/dev/null || true)"
  elif command -v systemctl >/dev/null 2>&1; then
    pid="$(systemctl show -p MainPID sing-box 2>/dev/null | cut -d= -f2)"
  fi
  printf '%s' "${pid:-}"
}
# Restore the pre-change WARP state after a failed apply: the
# backed-up endpoint and warp.env return, or are removed when there
# was no previous state.
_warp_rollback() {
  local ep_bak="$1" env_bak="$2"
  local ep="${SB_CONF_DIR}/02_endpoints.json"
  if [ -s "$ep_bak" ]; then mv -f "$ep_bak" "$ep"; else rm -f "$ep"; fi
  if [ -s "$env_bak" ]; then mv -f "$env_bak" "${SB_HOME}/warp.env"; else rm -f "${SB_HOME}/warp.env"; fi
}
# Apply new WARP credentials: backup -> install credentials ->
# regenerate the endpoint -> sing-box check -> SIGHUP hot-reload ->
# verify the service is alive. Any failure rolls back to the old
# credentials and endpoint and reloads them. Shared by the register
# and manual paths (P0-1 / H-22).
# $1 = IPv6 address, $2 = private key (standard base64),
# $3 = reserved "a,b,c" (default 0,0,0).
warp_account_apply() {
  local addr6="$1" priv="$2" res="${3:-0,0,0}"
  local ep="${SB_CONF_DIR}/02_endpoints.json"
  local ep_bak="${ep}.bak" env_bak="${SB_HOME}/warp.env.bak"
  rm -f "$ep_bak" "$env_bak"
  [ -s "$ep" ] && cp "$ep" "$ep_bak"
  [ -s "${SB_HOME}/warp.env" ] && cp "${SB_HOME}/warp.env" "$env_bak"
  {
    printf 'WARP_ADDRESS6=%s\n' "$addr6"
    printf 'WARP_PRIVATE_KEY=%s\n' "$priv"
    printf 'WARP_RESERVED=%s\n' "$res"
  } > "${SB_HOME}/warp.env"
  chmod 600 "${SB_HOME}/warp.env" 2>/dev/null || true
  if ! write_warp_endpoint; then
    _warp_rollback "$ep_bak" "$env_bak"
    msg_warn "$(tr_text warp_apply_failed)"
    return 1
  fi
  if ! check_config; then
    _warp_rollback "$ep_bak" "$env_bak"
    msg_warn "$(tr_text warp_apply_failed)"
    return 1
  fi
  svc reload sing-box 2>/dev/null || svc restart sing-box 2>/dev/null || true
  sleep 1
  local pid_after
  pid_after="$(singbox_pid)"
  if [ -n "$pid_after" ] && [ "$pid_after" != "0" ] && svc_is_active sing-box; then
    rm -f "$ep_bak" "$env_bak"
    msg_ok "$(tr_text warp_applied)"
    return 0
  fi
  _warp_rollback "$ep_bak" "$env_bak"
  # The running service may still hold the bad config; reload the
  # restored endpoint so the live service matches the files.
  svc reload sing-box 2>/dev/null || svc restart sing-box 2>/dev/null || true
  msg_warn "$(tr_text warp_apply_failed)"
  return 1
}
# Install staged credentials from register_warp_account
# (${SB_HOME}/warp.env.new) through warp_account_apply. Consumes
# the staging file.
warp_account_apply_staged() {
  local staged="${SB_HOME}/warp.env.new"
  [ -s "$staged" ] || return 1
  local addr6="" priv="" res="0,0,0"
  # shellcheck disable=SC1090
  . "$staged"
  addr6="${WARP_ADDRESS6:-}"; priv="${WARP_PRIVATE_KEY:-}"; res="${WARP_RESERVED:-0,0,0}"
  rm -f "$staged"
  warp_account_apply "$addr6" "$priv" "$res"
}
register_warp_account() {
  # Registers a free WARP account via wgcf (or the API fallback) and
  # stages the normalized credentials in ${SB_HOME}/warp.env.new —
  # the form write_warp_endpoint() consumes. The caller installs the
  # staged file (run_install moves it into place; the menu applies it
  # through warp_account_apply_staged with backup + rollback).
  # Returns 1 on failure; a failed registration never writes a
  # partial warp.env, so no broken endpoint can be generated.
  # Skipped entirely without TUN (P0-1).
  if ! has_tun; then
    msg_warn "$(tr_text warp_no_tun)"
    return 1
  fi
  msg_info "$(tr_text warp_register)"
  install_wgcf || return 1
  rm -f "${SB_HOME}/warp.env.new"
  local tmp_prof="${SB_TMP}/wgcf-profile.conf" tmp_acct="${SB_TMP}/wgcf-account.toml"
  rm -f "$tmp_prof" "$tmp_acct"
  # wgcf register writes wgcf-account.toml in the current directory.
  (cd "$SB_TMP" && wgcf register --accept-tos >/dev/null 2>&1 || true)
  if [ -s "$tmp_acct" ]; then
    cp "$tmp_acct" "${SB_HOME}/warp-account.toml"
    # wgcf generate writes wgcf-profile.conf next to the account
    # file: it carries the private key, addresses and peer.
    (cd "$SB_TMP" && wgcf generate >/dev/null 2>&1 || true)
    if [ -s "$tmp_prof" ] && warp_profile_to_env "$tmp_prof"; then
      return 0
    fi
    return 1
  fi
  # API fallback: create an account directly.
  local key resp
  key="$(head -c 32 /dev/urandom | base64 | tr -d '\n')"
  resp="$(curl -fsSL --max-time 20 -X POST https://api.cloudflareclient.com/v0a4005/reg \
    -H "Content-Type: application/json" \
    -d "{\"install_id\":\"$(make_uuid)\",\"tos\":\"$(date -u +%Y-%m-%dT%H:%M:%S.000Z)\",\"model\":\"PC\",\"fcm_token\":\"\",\"key\":\"${key}\",\"locale\":\"en-US\"}" 2>/dev/null || true)"
  if printf '%s' "$resp" | grep -q '"id"'; then
    printf '%s' "$resp" > "${SB_HOME}/warp-account.json"
    if warp_api_response_to_env "$resp" "$key"; then
      return 0
    fi
  fi
  return 1
}

# ---------------------------------------------------------------------------
# 15. Node links, subscription file and client configs
# ---------------------------------------------------------------------------
# URL-encode a node name for use in a link fragment.
# v1.0.47: encode byte by byte. Under a UTF-8 locale bash counts
# and slices by character, so a flag emoji or a Chinese name used
# to encode as one %XX per character codepoint (%1F1FA...), which
# no client can decode back. Pinning LC_ALL=C inside the function
# makes ${#s} and ${s:$i:1} operate on bytes, producing proper
# UTF-8 percent-encoding in every locale. ASCII output is
# unchanged.
url_encode_name() {
  local s="$1" out="" i c
  local LC_ALL=C
  for ((i = 0; i < ${#s}; i++)); do
    c="${s:$i:1}"
    case "$c" in
      [A-Za-z0-9._~-]) out+="$c" ;;
      ' ') out+="%20" ;;
      *) out+=$(printf '%%%02X' "'$c") ;;
    esac
  done
  printf '%s' "$out"
}
# Build one link per selected protocol and append it to the plain list.
# v1.0.24 (H-26): generic share links have no standard field to carry
# a certificate fingerprint or trust anchor, so the plain-TLS links
# below keep skip-verify (insecure=1 / allowInsecure=1) — flipping
# them to verify without a trust anchor would break working nodes.
# The trust anchor IS carried where the format supports it: the
# sing-box JSON subscription embeds the server certificate
# (singbox_outbound_for) and Clash pins its SHA-256 fingerprint
# (clash_proxy_for).
# Globals read: WIZ_SERVER_ADDR, WIZ_UUID, WIZ_NODE_NAME, PORT_FOR,
# REALITY_PUB_KEY, HY2_SECRET, SS_PASSWORD, SS256_PASSWORD,
# SS2022_PASSWORD, SS_MAIN, SS256_MAIN, SS2022_MAIN,
# TROJAN_PASSWORD, TUIC_PASSWORD, WIZ_CDN,
# WIZ_ARGO_DOMAIN.
# The "#" suffix uses the protocol name (PROTO_LINK_NAMES),
# with WS as the user-required abbreviation for WebSocket (v1.0.5).
# The query parameters (type=ws, type=http,
# flow, security, ...) are the standard client-link format.
build_link_for() {
  local idx="$1" port="$2" server="$3" name="$4" enc="" suffix=""
  # v1.0.16: a whitespace-only node name means "no prefix" — treat
  # it as empty so link names have no leading space (a stored/CLI
  # space must not leak one in either).
  if [ -z "${name//[[:space:]]/}" ]; then name=""; fi
  # v1.0.47: CF nodes get the exit-flag prefix at the very front
  # of the name (see exit_flag_for), so clients matching a flag
  # from the remark show the real exit country instead of
  # matching "WS" as Samoa. Direct nodes are untouched, and with
  # no flag set the name is exactly as before.
  local _flag="$(exit_flag_for "$idx")"
  if [ -n "$_flag" ]; then
    if [ -n "$name" ]; then name="${_flag}${name}"; else name="$WIZ_EXIT_FLAG"; fi
  fi
  enc="$(url_encode_name "$name")"
  suffix="$(url_encode_name "${PROTO_LINK_NAMES[$idx]}")"
  # The "#" fragment: "<name>%20<protocol>" normally, just
  # "<protocol>" when the name is empty. Build it once and use it
  # in every branch below (pname is the same name for VMess "ps").
  local frag="" pname=""
  if [ -n "$name" ]; then frag="${enc}%20${suffix}"; pname="${name} ${PROTO_LINK_NAMES[$idx]}"; else frag="$suffix"; pname="${PROTO_LINK_NAMES[$idx]}"; fi
  local sni="${WIZ_SNI:-$DEFAULT_TLS_HOST}"
  local fp="${WIZ_FINGERPRINT:-$DEFAULT_FINGERPRINT}"
  local cdn="${WIZ_CDN:-$server}"
  # v1.0.45: CF links always use the preferred domain (WIZ_CDN)
  # as the server, whether or not any direct protocol is also
  # installed (the v1.0.16 all-CF auto-switch to the tunnel domain
  # is removed). Only when no preferred domain is set does the
  # server fall back to the tunnel domain, so the address is never
  # empty. With an Argo tunnel up the port is 443 (the tunnel only
  # serves 443); SNI/Host stays the tunnel domain (see cf_sni
  # below). Without Argo, CF links keep using the CDN domain and
  # the local port as before.
  local cf_host="$cdn" cf_port="$port"
  if [ -n "${WIZ_ARGO_DOMAIN:-}" ] && { [ "${WIZ_ARGO:-no}" = "try" ] || [ "${WIZ_ARGO:-no}" = "token" ]; }; then
    cf_port="443"
    if [ -z "${WIZ_CDN:-}" ]; then cf_host="$WIZ_ARGO_DOMAIN"; fi
  fi
  # CF SNI fix: when the link goes through the Argo tunnel, the TLS SNI
  # must be the tunnel domain itself. Cloudflare edge rejects a handshake
  # whose SNI (addons.mozilla.org) matches no cert/tunnel it hosts
  # (SSL alert 40), so every CF node timed out.
  local cf_sni="$sni"
  if [ -n "${WIZ_ARGO_DOMAIN:-}" ] && { [ "${WIZ_ARGO:-no}" = "try" ] || [ "${WIZ_ARGO:-no}" = "token" ]; }; then
    cf_sni="$WIZ_ARGO_DOMAIN"
  fi
  case "$idx" in
    0) printf 'hysteria2://%s@%s:%s?insecure=1&sni=%s#%s\n' \
        "$HY2_SECRET" "$server" "$port" "$sni" "$frag" ;;
    1) printf 'vless://%s@%s:%s?encryption=none&security=reality&sni=%s&fp=%s&pbk=%s&sid=&type=tcp#%s\n' \
        "$WIZ_UUID" "$server" "$port" "$sni" "$fp" "$REALITY_PUB_KEY" "$frag" ;;
    2) printf 'vless://%s@%s:%s?encryption=none&flow=xtls-rprx-vision&security=reality&sni=%s&fp=%s&pbk=%s&sid=&type=tcp#%s\n' \
        "$WIZ_UUID" "$server" "$port" "$sni" "$fp" "$REALITY_PUB_KEY" "$frag" ;;
    3) printf 'anytls://%s@%s:%s?insecure=1&sni=%s#%s\n' \
        "$WIZ_UUID" "$server" "$port" "$sni" "$frag" ;;
    4) printf 'tuic://%s:%s@%s:%s?congestion_control=bbr&udp_relay_mode=native&alpn=h3&allow_insecure=1#%s\n' \
        "$WIZ_UUID" "$TUIC_PASSWORD" "$server" "$port" "$frag" ;;
    5) printf 'trojan://%s@%s:%s?security=tls&sni=%s&allowInsecure=1#%s\n' \
        "$TROJAN_PASSWORD" "$server" "$port" "$sni" "$frag" ;;
    6) printf 'ss://%s@%s:%s#%s\n' \
        "$(printf '2022-blake3-aes-128-gcm:%s' "${SS_MAIN}:${SS_PASSWORD}" | base64 -w0)" "$server" "$port" "$frag" ;;
    7) printf 'vless://%s@%s:%s?encryption=none&security=tls&sni=%s&type=ws&host=%s&path=/vless-ws-tls#%s\n' \
        "$WIZ_UUID" "$cf_host" "$cf_port" "$cf_sni" "$cf_sni" "$frag" ;;
    8) printf 'trojan://%s@%s:%s?security=tls&sni=%s&type=ws&host=%s&path=/trojan-ws#%s\n' \
        "$TROJAN_PASSWORD" "$cf_host" "$cf_port" "$cf_sni" "$cf_sni" "$frag" ;;
    # v1.0.52: VMess uses the URI form with the name in the
    # fragment, like every other protocol, instead of the old
    # base64-JSON "ps" form. Shadowrocket strips a leading flag
    # emoji from fragment names into the node icon but leaves it
    # visible in ps, so VMess was the only CF node showing the
    # flag in its name (verified on device 2026-12-31: URI form
    # shows clean name + correct icon; ps code-prefix and
    # flag-suffix forms either show text or match WS as Samoa).
    9) printf 'vmess://%s@%s:%s?encryption=auto&security=tls&type=ws&host=%s&path=/vmess-ws-tls&sni=%s#%s\n' \
        "$WIZ_UUID" "$cf_host" "$cf_port" "$cf_sni" "$cf_sni" "$frag" ;;
    10) printf 'trojan://%s@%s:%s?security=tls&sni=%s&type=http&host=%s&path=/trojan-http#%s\n' \
        "$TROJAN_PASSWORD" "$cf_host" "$cf_port" "$cf_sni" "$cf_sni" "$frag" ;;
    11) printf 'ss://%s@%s:%s#%s\n' \
        "$(printf '2022-blake3-aes-256-gcm:%s' "${SS256_MAIN}:${SS256_PASSWORD}" | base64 -w0)" "$server" "$port" "$frag" ;;
    # NOTE (v1.0.9, v1.0.10): Shadowsocks 2022 AES-256 is
    # direct-only. Shadowsocks has no WS / HTTP / gRPC transport,
    # so neither nginx nor an Argo tunnel can proxy it: there is
    # nothing for nginx to reverse-proxy and nothing for
    # Cloudflare to route. Its inbound listens on "::" and the
    # link must use the server IP and its own local port. Using
    # $cf_port here was a bug: with Argo on, cf_port is 443 while
    # the inbound listens on $port, so the node could never connect.
    # v1.0.10 dropped the "(CF)" from its name and moved it after
    # the CF group (now no. 12).
    12) printf 'vless://%s@%s:%s?encryption=none&security=reality&sni=%s&fp=%s&pbk=%s&type=ws&host=%s&path=/vless-ws-reality#%s\n' \
        "$WIZ_UUID" "$server" "$port" "$sni" "$fp" "$REALITY_PUB_KEY" "$server" "$frag" ;;
    13) printf 'vless://%s@%s:%s?encryption=none&flow=xtls-rprx-vision&security=tls&sni=%s&allowInsecure=1#%s\n' \
        "$WIZ_UUID" "$server" "$port" "$sni" "$frag" ;;
    14) printf 'trojan://%s@%s:%s?security=reality&sni=%s&fp=%s&pbk=%s&type=tcp#%s\n' \
        "$TROJAN_PASSWORD" "$server" "$port" "$sni" "$fp" "$REALITY_PUB_KEY" "$frag" ;;
    15) printf 'ss://%s@%s:%s#%s\n' \
        "$(printf '2022-blake3-aes-128-gcm:%s' "${SS2022_MAIN}:${SS2022_PASSWORD}" | base64 -w0)" "$server" "$port" "$frag" ;;
    16) printf 'vless://%s@%s:%s?encryption=none&security=reality&sni=%s&fp=%s&pbk=%s&type=http#%s\n' \
        "$WIZ_UUID" "$server" "$port" "$sni" "$fp" "$REALITY_PUB_KEY" "$frag" ;;
    17) printf 'vless://%s@%s:%s?encryption=none&security=reality&sni=%s&fp=%s&pbk=%s&type=grpc&serviceName=grpc#%s\n' \
        "$WIZ_UUID" "$server" "$port" "$sni" "$fp" "$REALITY_PUB_KEY" "$frag" ;;
    18) printf 'anytls://%s@%s:%s?security=reality&sni=%s&fp=%s&pbk=%s#%s\n' \
        "$WIZ_UUID" "$server" "$port" "$sni" "$fp" "$REALITY_PUB_KEY" "$frag" ;;
  esac
}
# Per-node links grouped by client (v1.0.18). v1.0.17 only listed
# per-client SUBSCRIPTION URLs; the per-node links themselves were
# never grouped by client. For each installed node, show the link
# in each client's format, grouped by client:
#   V2rayN       — the standard link (same as the main list)
#   ShadowRocket — the base64 link (WS nodes carry ShadowRocket's
#                  native WS parameters; the rest are standard)
#   Clash        — the Mihomo YAML proxy entry for that node
# Called inside export_list's display block, so its output goes
# into $SB_LIST_FILE (display only — never into list.txt /
# list_plain.txt, which are the subscription data). Links are
# green+bold (standing rule); groups are separated by several
# blank lines so the links are not crowded together.
print_pernode_client_links() {
  local server="$1" name="$2"
  local idx port
  local sel=()
  [ -s "${SB_HOME}/selected.env" ] && . "${SB_HOME}/selected.env"
  sel=("${SELECTED_IDX[@]}")
  [ "${#sel[@]}" -eq 0 ] && return 0
  c_bold 'Per-node links by client:'
  printf '\n\n\n'
  c_bold '  V2rayN:'
  for idx in "${sel[@]}"; do
    port="$(grep "^${PROTO_TAGS[$idx]}=" "${SB_HOME}/ports.env" 2>/dev/null | cut -d= -f2)"
    [ -n "$port" ] || continue
    c_green "$(build_link_for "$idx" "$port" "$server" "$name")"
  done
  printf '\n\n\n'
  c_bold '  ShadowRocket:'
  for idx in "${sel[@]}"; do
    port="$(grep "^${PROTO_TAGS[$idx]}=" "${SB_HOME}/ports.env" 2>/dev/null | cut -d= -f2)"
    [ -n "$port" ] || continue
    c_green "$(shadowrocket_link_for "$idx" "$port" "$server" "$name")"
  done
  printf '\n\n\n'
  c_bold '  Clash:'
  for idx in "${sel[@]}"; do
    port="$(grep "^${PROTO_TAGS[$idx]}=" "${SB_HOME}/ports.env" 2>/dev/null | cut -d= -f2)"
    [ -n "$port" ] || continue
    c_green "$(clash_proxy_for "$idx" "$port" "$server" "$name")"
  done
}
# Regenerate the node list, subscription file and Clash config from the
# stored wizard answers in $SB_HOME/install.env.
export_list() {
  local mode="${1:-}"
  [ -s "${SB_HOME}/install.env" ] || { msg_err "$(tr_text not_installed)"; return 1; }
  # shellcheck disable=SC1091
  . "${SB_HOME}/install.env"
  # v1.0.40: admin main passwords for the iPSK client links.
  SS_MAIN="$SS_PASSWORD"; SS256_MAIN="$SS256_PASSWORD"; SS2022_MAIN="$SS2022_PASSWORD"
  # v1.0.49: auto-detect the CF exit flag once, while it has
  # never been set (fresh install / upgrade from before v1.0.47),
  # so node names carry it with zero human steps. Short timeout:
  # export must not stall; failure just exports without a flag
  # and retries next time. A saved flag or explicit "off" is
  # never touched (see ensure_exit_flag).
  ensure_exit_flag 4 || true
  # v1.0.21: refresh the brutal flag before regenerating the
  # subscriptions, so the multiplex blocks in clash.yaml /
  # clash2.yaml / sing-box.json carry the same brutal value as
  # the server inbounds (write_inbound refreshes it only when
  # the config itself is rewritten; `cj -n` never reaches it).
  check_brutal
  mkdir -p "${SB_HOME}/subscribe"
  : > "${SB_HOME}/subscribe/list_plain.txt"
  : > "$SB_LIST_FILE"
  local idx port server name
  server="$WIZ_SERVER_ADDR"
  name="$WIZ_NODE_NAME"
  # v1.0.24 (H-21): subscription URLs carry the UUID prefix.
  local _sub="$(sub_prefix)"
  # v1.0.43: "#<server-name>" fragment ("" when unset) — the client
  # shows it as the subscription profile name.
  local _frag="$(sub_name_fragment)"
  # Load the selected indexes back from install.env.
  local saved_idx=()
  # shellcheck disable=SC1091
  [ -s "${SB_HOME}/selected.env" ] && . "${SB_HOME}/selected.env"
  saved_idx=("${SELECTED_IDX[@]}")
  for idx in "${saved_idx[@]}"; do
    port="$(grep "^${PROTO_TAGS[$idx]}=" "${SB_HOME}/ports.env" 2>/dev/null | cut -d= -f2)"
    [ -n "$port" ] || continue
    build_link_for "$idx" "$port" "$server" "$name" >> "${SB_HOME}/subscribe/list_plain.txt"
  done
  base64 -w0 "${SB_HOME}/subscribe/list_plain.txt" > "${SB_HOME}/subscribe/list.txt"
  # Human-readable list file (display only — `cat`ed to the
  # terminal; the subscription data files stay plain). Every link
  # is green+bold (standing rule), and link groups are separated
  # by several blank lines so they are not crowded together.
  {
    if [ -n "$name" ]; then printf 'sing-box nodes -- %s\n' "$name"; else printf 'sing-box nodes\n'; fi
    printf 'Server: %s\n\n' "$server"
    # Standard node links, green+bold. Read them from
    # list_plain.txt (the subscription data stays plain).
    local _link=""
    while IFS= read -r _link || [ -n "$_link" ]; do
      [ -n "$_link" ] && c_green "$_link"
    done < "${SB_HOME}/subscribe/list_plain.txt"
    # Per-node links grouped by client (v1.0.18).
    printf '\n\n\n'
    print_pernode_client_links "$server" "$name"
    printf '\n\n\n'
    c_green "Subscription: http://${server}:${WIZ_NGINX_PORT:-8080}${_sub}${_frag}"
    # v1.0.43: tunnel form of the same subscription (same fragment).
    # Printed only when a tunnel domain is configured; with no server
    # name set the URL has no fragment, as before.
    if [ -n "${WIZ_ARGO_DOMAIN:-}" ]; then
      printf '\n\n\n'
      c_green "Subscription (tunnel): https://${WIZ_ARGO_DOMAIN}${_sub}${_frag}"
    fi
    printf '\n\n\n'
    c_bold 'Per-client subscriptions:'
    c_green "  Index:         http://${server}:${WIZ_NGINX_PORT:-8080}${_sub}/index${_frag}"
    printf '\n\n\n'
    c_green "  V2rayN:        http://${server}:${WIZ_NGINX_PORT:-8080}${_sub}/v2rayn${_frag}"
    printf '\n\n\n'
    c_green "  ShadowRocket:  http://${server}:${WIZ_NGINX_PORT:-8080}${_sub}/shadowrocket${_frag}"
    printf '\n\n\n'
    c_green "  Clash:         http://${server}:${WIZ_NGINX_PORT:-8080}${_sub}/clash${_frag}"
    printf '\n\n\n'
    c_green "  Clash 2:       http://${server}:${WIZ_NGINX_PORT:-8080}${_sub}/clash2${_frag}"
    printf '\n\n\n'
    c_green "  sing-box:      http://${server}:${WIZ_NGINX_PORT:-8080}${_sub}/sing-box${_frag}"
    printf '\n\n\n'
    c_green "  Throne:        http://${server}:${WIZ_NGINX_PORT:-8080}${_sub}/throne${_frag}"
    printf '\n\n\n'
    c_green "  QR:            http://${server}:${WIZ_NGINX_PORT:-8080}${_sub}/qr${_frag}"
    printf '\n\n\n'
    c_green "  Auto:          http://${server}:${WIZ_NGINX_PORT:-8080}${_sub}/auto${_frag}"
    printf '\n\n\n'
    # v1.0.24 (H-21) breaking change: subscription links now carry
    # the UUID prefix; every old /sub link is dead. Clients must
    # re-sync with the new links above. Green+bold (standing rule).
    c_green "WARNING (v1.0.24 breaking change): subscription links now carry a UUID prefix — old /sub links no longer work. Re-sync your clients with the new links above. | 注意（v1.0.24 破坏性变更）：订阅链接现已带 UUID 前缀，旧 /sub 链接已失效，请用上方新链接重新同步客户端。"
  } > "$SB_LIST_FILE"
  # Clash YAML (subset: proxies + groups).
  write_clash_yaml
  # v1.0.17: per-client subscription files (Clash 2, sing-box
  # JSON, ShadowRocket, Index page, QR). Generated here so every
  # node-list refresh regenerates them.
  write_perclient_subs
  # v1.0.27: per-customer subscription files (one /<uuid>/sub per
  # customer, only that customer's CF nodes). Regenerated here so
  # `cj -n` keeps them in sync without disturbing customers.
  write_customer_subs
  if [ "$mode" = "install" ]; then
    cat "$SB_LIST_FILE"
  else
    cat "$SB_LIST_FILE"
    # v1.0.4: a core-only machine has zero protocols, so the list is
    # header-only. Say so plainly instead of showing an empty list.
    if [ "${#saved_idx[@]}" -eq 0 ]; then
      printf '\n'; c_bold "$(tr_text no_protocols_yet)"
    elif ! svc_is_active nginx; then
      # v1.0.5: the subscription link printed above is served by
      # nginx; if nginx is stopped the link does not open. Say so
      # instead of leaving a dead link with no explanation.
      printf '\n'; c_bold "$(tr_text sub_not_running)"
    elif command -v qrencode >/dev/null 2>&1; then
      printf '\n'; c_bold 'Subscription QR:'
      qrencode -t ANSIUTF8 "http://${server}:${WIZ_NGINX_PORT:-8080}${_sub}${_frag}" 2>/dev/null || true
    fi
  fi
  # v1.0.16: show the run counter at the end of the node list too
  # (same right-aligned line as the main menu). Do NOT increment
  # here — the count only grows on main-menu display
  # (bump_run_count). Create the file with 1 if missing so the
  # very first install shows "累计运行 1 次"; skip silently if it
  # cannot be created.
  local rc_file="${SB_HOME}/run_count" rc_val=""
  if [ -s "$rc_file" ]; then
    rc_val="$(cat "$rc_file" 2>/dev/null || true)"
    [[ "$rc_val" =~ ^[0-9]+$ ]] || rc_val=""
  fi
  if [ -z "$rc_val" ]; then
    if printf '1\n' > "$rc_file" 2>/dev/null; then rc_val="1"; fi
  fi
  if [ -n "$rc_val" ]; then
    RUN_COUNT="$rc_val"
    print_run_count
  fi
  # v1.0.24 (Batch C): keep the dynamic renderer in sync with the
  # node list / server address (menu 5 changes land here).
  sync_dynamic_render
}
# One Clash proxy entry per installed protocol, expanded (not
# commented out). Names are "<node name> <full protocol name>".
clash_proxy_for() {
  local idx="$1" port="$2" server="$3" name="$4"
  local sni="${WIZ_SNI:-$DEFAULT_TLS_HOST}" fp="${WIZ_FINGERPRINT:-$DEFAULT_FINGERPRINT}"
  local cdn="${WIZ_CDN:-$server}" pname="$(display_name_for "$name" "${PROTO_NAMES[$idx]}" "$idx")"
  # v1.0.6: same Argo matching as build_link_for (see above).
  local cf_host="$cdn" cf_port="$port"
  if [ -n "${WIZ_ARGO_DOMAIN:-}" ] && { [ "${WIZ_ARGO:-no}" = "try" ] || [ "${WIZ_ARGO:-no}" = "token" ]; }; then
    cf_port="443"
    # v1.0.45: same as build_link_for — preferred domain as the
    # server, tunnel domain only when no preferred domain is set.
    if [ -z "${WIZ_CDN:-}" ]; then cf_host="$WIZ_ARGO_DOMAIN"; fi
  fi
  # CF SNI fix: when the link goes through the Argo tunnel, the TLS SNI
  # must be the tunnel domain itself. Cloudflare edge rejects a handshake
  # whose SNI (addons.mozilla.org) matches no cert/tunnel it hosts
  # (SSL alert 40), so every CF node timed out.
  local cf_sni="$sni"
  if [ -n "${WIZ_ARGO_DOMAIN:-}" ] && { [ "${WIZ_ARGO:-no}" = "try" ] || [ "${WIZ_ARGO:-no}" = "token" ]; }; then
    cf_sni="$WIZ_ARGO_DOMAIN"
  fi
  # v1.0.21: smux + brutal-opts for the CF proxies, matching the
  # reference implementation. Same IS_BRUTAL as the server
  # inbounds (refreshed by export_list before this runs).
  # Direct protocols get neither.
  local csmux="smux: { enabled: true, protocol: 'h2mux', padding: true, max-connections: '8', min-streams: '16', statistic: true, only-tcp: false }, brutal-opts: { enabled: ${IS_BRUTAL:-false}, up: '1000 Mbps', down: '1000 Mbps' }"
  # v1.0.24 (H-26): Clash/Mihomo has no certificate-pinning field
  # — its `fingerprint` is the uTLS ClientHello profile
  # (chrome/firefox/...), NOT a cert pin — so the self-signed
  # cert cannot be pinned in this format. The plain-TLS proxies
  # below therefore keep skip-cert-verify: true (v1.0.23
  # behaviour); the sing-box JSON format carries the embedded
  # certificate instead. Reality and Cloudflare-edge proxies do
  # not use this cert and are untouched.
  case "$idx" in
    0) printf '  - {name: "%s", type: hysteria2, server: %s, port: %s, password: "%s", sni: %s, skip-cert-verify: true}\n' "$pname" "$server" "$port" "$HY2_SECRET" "$sni" ;;
    1) printf '  - {name: "%s", type: vless, server: %s, port: %s, uuid: %s, tls: true, servername: %s, reality-opts: {public-key: "%s", short-id: ""}, client-fingerprint: %s}\n' "$pname" "$server" "$port" "$WIZ_UUID" "$sni" "$REALITY_PUB_KEY" "$fp" ;;
    2) printf '  - {name: "%s", type: vless, server: %s, port: %s, uuid: %s, flow: xtls-rprx-vision, tls: true, servername: %s, reality-opts: {public-key: "%s", short-id: ""}, client-fingerprint: %s}\n' "$pname" "$server" "$port" "$WIZ_UUID" "$sni" "$REALITY_PUB_KEY" "$fp" ;;
    3) printf '  - {name: "%s", type: anytls, server: %s, port: %s, password: "%s", sni: %s, skip-cert-verify: true}\n' "$pname" "$server" "$port" "$WIZ_UUID" "$sni" ;;
    4) printf '  - {name: "%s", type: tuic, server: %s, port: %s, uuid: %s, password: "%s", alpn: [h3], skip-cert-verify: true}\n' "$pname" "$server" "$port" "$WIZ_UUID" "$TUIC_PASSWORD" ;;
    5) printf '  - {name: "%s", type: trojan, server: %s, port: %s, password: "%s", sni: %s, skip-cert-verify: true}\n' "$pname" "$server" "$port" "$TROJAN_PASSWORD" "$sni" ;;
    6) printf '  - {name: "%s", type: ss, server: %s, port: %s, cipher: 2022-blake3-aes-128-gcm, password: "%s"}\n' "$pname" "$server" "$port" "${SS_MAIN}:${SS_PASSWORD}" ;;
    7) printf '  - {name: "%s", type: vless, server: %s, port: %s, uuid: %s, tls: true, servername: %s, network: ws, ws-opts: {path: /vless-ws-tls, headers: {Host: %s}}, %s}\n' "$pname" "$cf_host" "$cf_port" "$WIZ_UUID" "$cf_sni" "$cf_sni" "$csmux" ;;
    8) printf '  - {name: "%s", type: trojan, server: %s, port: %s, password: "%s", sni: %s, network: ws, ws-opts: {path: /trojan-ws, headers: {Host: %s}}, %s}\n' "$pname" "$cf_host" "$cf_port" "$TROJAN_PASSWORD" "$cf_sni" "$cf_sni" "$csmux" ;;
    9) printf '  - {name: "%s", type: vmess, server: %s, port: %s, uuid: %s, alterId: 0, cipher: auto, tls: true, servername: %s, network: ws, ws-opts: {path: /vmess-ws-tls, headers: {Host: %s}}, %s}\n' "$pname" "$cf_host" "$cf_port" "$WIZ_UUID" "$cf_sni" "$cf_sni" "$csmux" ;;
    10) printf '  - {name: "%s", type: trojan, server: %s, port: %s, password: "%s", sni: %s, network: http, http-opts: {path: [/trojan-http], headers: {Host: [%s]}}, %s}\n' "$pname" "$cf_host" "$cf_port" "$TROJAN_PASSWORD" "$cf_sni" "$cf_sni" "$csmux" ;;
    11) printf '  - {name: "%s", type: ss, server: %s, port: %s, cipher: 2022-blake3-aes-256-gcm, password: "%s"}\n' "$pname" "$server" "$port" "${SS256_MAIN}:${SS256_PASSWORD}" ;;
    # NOTE (v1.0.9, v1.0.10): Shadowsocks has no transport for
    # nginx / Argo to proxy, so this entry is direct-only (see
    # build_link_for); v1.0.10 dropped the "(CF)" from its name.
    12) printf '  - {name: "%s", type: vless, server: %s, port: %s, uuid: %s, tls: true, servername: %s, reality-opts: {public-key: "%s", short-id: ""}, client-fingerprint: %s, network: ws, ws-opts: {path: /vless-ws-reality, headers: {Host: %s}}}\n' "$pname" "$server" "$port" "$WIZ_UUID" "$sni" "$REALITY_PUB_KEY" "$fp" "$server" ;;
    13) printf '  - {name: "%s", type: vless, server: %s, port: %s, uuid: %s, flow: xtls-rprx-vision, tls: true, servername: %s, skip-cert-verify: true}\n' "$pname" "$server" "$port" "$WIZ_UUID" "$sni" ;;
    14) printf '  - {name: "%s", type: trojan, server: %s, port: %s, password: "%s", tls: true, servername: %s, reality-opts: {public-key: "%s", short-id: ""}, client-fingerprint: %s}\n' "$pname" "$server" "$port" "$TROJAN_PASSWORD" "$sni" "$REALITY_PUB_KEY" "$fp" ;;
    15) printf '  - {name: "%s", type: ss, server: %s, port: %s, cipher: 2022-blake3-aes-128-gcm, password: "%s"}\n' "$pname" "$server" "$port" "${SS2022_MAIN}:${SS2022_PASSWORD}" ;;
    16) printf '  - {name: "%s", type: vless, server: %s, port: %s, uuid: %s, tls: true, servername: %s, reality-opts: {public-key: "%s", short-id: ""}, client-fingerprint: %s, network: http}\n' "$pname" "$server" "$port" "$WIZ_UUID" "$sni" "$REALITY_PUB_KEY" "$fp" ;;
    17) printf '  - {name: "%s", type: vless, server: %s, port: %s, uuid: %s, tls: true, servername: %s, reality-opts: {public-key: "%s", short-id: ""}, client-fingerprint: %s, network: grpc, grpc-opts: {grpc-service-name: grpc}}\n' "$pname" "$server" "$port" "$WIZ_UUID" "$sni" "$REALITY_PUB_KEY" "$fp" ;;
    18) printf '  - {name: "%s", type: anytls, server: %s, port: %s, password: "%s", sni: %s, reality-opts: {public-key: "%s", short-id: ""}}\n' "$pname" "$server" "$port" "$WIZ_UUID" "$sni" "$REALITY_PUB_KEY" ;;
  esac
}
write_clash_yaml() {
  local out="${SB_HOME}/subscribe/clash.yaml"
  local server="$WIZ_SERVER_ADDR" name="$WIZ_NODE_NAME"
  {
    printf 'port: 7890\nsocks-port: 7891\nallow-lan: false\nmode: rule\nlog-level: info\n'
    printf 'external-controller: 127.0.0.1:9090\n'
    printf 'proxies:\n'
    local idx port
    [ -s "${SB_HOME}/selected.env" ] && . "${SB_HOME}/selected.env"
    for idx in "${SELECTED_IDX[@]}"; do
      port="$(grep "^${PROTO_TAGS[$idx]}=" "${SB_HOME}/ports.env" 2>/dev/null | cut -d= -f2)"
      [ -n "$port" ] || continue
      clash_proxy_for "$idx" "$port" "$server" "$name"
    done
    printf 'proxy-groups:\n  - name: PROXY\n    type: select\n    proxies:\n'
    for idx in "${SELECTED_IDX[@]}"; do
      printf '      - "%s"\n' "$(display_name_for "$name" "${PROTO_NAMES[$idx]}" "$idx")"
    done
    printf '      - DIRECT\n'
    printf 'rules:\n  - MATCH,PROXY\n'
  } > "$out"
}
# ---------------------------------------------------------------------------
# 15b. Per-client subscriptions (v1.0.17)
# ---------------------------------------------------------------------------
# Per-client subscription endpoints under the existing subscription
# server (port WIZ_NGINX_PORT, default 8080), alongside the
# existing /<UUID>/sub (v1.0.24, H-21: every path carries the
# UUID prefix — see sub_prefix):
#   /<UUID>/sub/index        Index page (all clients + QR)
#   /<UUID>/sub/qr           QR code image of the subscription URL
#   /<UUID>/sub/v2rayn       V2rayN / V2rayNG (standard base64 links)
#   /<UUID>/sub/throne       Throne (standard base64 links)
#   /<UUID>/sub/shadowrocket ShadowRocket (base64 links; VLESS-WS and
#                     Trojan-WS carry ShadowRocket's native WS
#                     parameters, the rest are standard links)
#   /<UUID>/sub/clash        Clash / Mihomo YAML (clash.yaml)
#   /<UUID>/sub/clash2       Clash YAML variant 2 (auto group + TUN + DNS)
#   /<UUID>/sub/sing-box     sing-box client JSON (SFI / SFA / SFM)
#   /<UUID>/sub/auto         Adaptive: the format is picked from the
#                     client's User-Agent (nginx map, see
#                     write_nginx_conf).
# Additive only: these generators read the same install.env /
# selected.env / ports.env as export_list and reuse
# build_link_for / clash_proxy_for. They never change the
# existing /<UUID>/sub, list.txt or clash.yaml output.
# JSON string escaping (for sing-box.json tags and names).
json_escape() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\t'/\\t}"
  s="${s//$'\r'/\\r}"
  printf '%s' "$s"
}
# One ShadowRocket-style link for a protocol. VLESS-WS-TLS and
# Trojan-WS get ShadowRocket's native WS parameters (obfs /
# obfsParam / peer / tls + early-data ed=2560, matching the
# server's max_early_data 2560) on top of the standard link
# parameters; every other protocol uses the standard link from
# build_link_for (ShadowRocket already imports those).
shadowrocket_link_for() {
  local idx="$1" port="$2" server="$3" name="$4"
  local sni="${WIZ_SNI:-$DEFAULT_TLS_HOST}"
  local cdn="${WIZ_CDN:-$server}"
  local cf_host="$cdn" cf_port="$port"
  if [ -n "${WIZ_ARGO_DOMAIN:-}" ] && { [ "${WIZ_ARGO:-no}" = "try" ] || [ "${WIZ_ARGO:-no}" = "token" ]; }; then
    cf_port="443"
    if [ -z "${WIZ_CDN:-}" ]; then cf_host="$WIZ_ARGO_DOMAIN"; fi
  fi
  local cf_sni="$sni"
  if [ -n "${WIZ_ARGO_DOMAIN:-}" ] && { [ "${WIZ_ARGO:-no}" = "try" ] || [ "${WIZ_ARGO:-no}" = "token" ]; }; then
    cf_sni="$WIZ_ARGO_DOMAIN"
  fi
  if [ -z "${name//[[:space:]]/}" ]; then name=""; fi
  # v1.0.47: same exit-flag prefix as build_link_for (CF nodes
  # only), so the ShadowRocket fragment and remarks carry it too.
  # v1.0.51: keep the original name for the build_link_for
  # fallback below — it prepends the flag itself, and passing
  # the already-flagged name gave VMess (ps) and Trojan-HTTP
  # (fragment) a double flag in the ShadowRocket subscription.
  local orig_name="$name"
  local _flag="$(exit_flag_for "$idx")"
  if [ -n "$_flag" ]; then
    if [ -n "$name" ]; then name="${_flag}${name}"; else name="$WIZ_EXIT_FLAG"; fi
  fi
  local enc="" suffix="" frag="" pname=""
  enc="$(url_encode_name "$name")"
  suffix="$(url_encode_name "${PROTO_LINK_NAMES[$idx]}")"
  if [ -n "$name" ]; then frag="${enc}%20${suffix}"; pname="${name} ${PROTO_LINK_NAMES[$idx]}"; else frag="$suffix"; pname="${PROTO_LINK_NAMES[$idx]}"; fi
  local remarks="$(url_encode_name "$pname")"
  case "$idx" in
    7) printf 'vless://%s@%s:%s?encryption=none&security=tls&sni=%s&type=ws&host=%s&path=/vless-ws-tls?ed=2560&remarks=%s&obfs=websocket&obfsParam=%s&tls=1&peer=%s#%s\n' \
        "$WIZ_UUID" "$cf_host" "$cf_port" "$cf_sni" "$cf_sni" "$remarks" "$cf_sni" "$cf_sni" "$frag" ;;
    8) printf 'trojan://%s@%s:%s?security=tls&sni=%s&type=ws&host=%s&path=/trojan-ws?ed=2560&remarks=%s&obfs=websocket&obfsParam=%s&tls=1&peer=%s#%s\n' \
        "$TROJAN_PASSWORD" "$cf_host" "$cf_port" "$cf_sni" "$cf_sni" "$remarks" "$cf_sni" "$cf_sni" "$frag" ;;
    *) build_link_for "$idx" "$port" "$server" "$orig_name" ;;
  esac
}
# One sing-box client outbound (JSON, single line) for a protocol.
# Mirrors build_link_for / clash_proxy_for: same server / port /
# SNI / Reality keys / CF preferred-domain rule, so the sing-box JSON
# subscription connects to the same inbounds. Names are the
# display names (display_name_for), JSON-escaped.
singbox_outbound_for() {
  local idx="$1" port="$2" server="$3" name="$4"
  local sni="${WIZ_SNI:-$DEFAULT_TLS_HOST}" fp="${WIZ_FINGERPRINT:-$DEFAULT_FINGERPRINT}"
  local cdn="${WIZ_CDN:-$server}" pname="$(display_name_for "$name" "${PROTO_NAMES[$idx]}" "$idx")"
  local jname="$(json_escape "$pname")"
  local cf_host="$cdn" cf_port="$port"
  if [ -n "${WIZ_ARGO_DOMAIN:-}" ] && { [ "${WIZ_ARGO:-no}" = "try" ] || [ "${WIZ_ARGO:-no}" = "token" ]; }; then
    cf_port="443"
    if [ -z "${WIZ_CDN:-}" ]; then cf_host="$WIZ_ARGO_DOMAIN"; fi
  fi
  local cf_sni="$sni"
  if [ -n "${WIZ_ARGO_DOMAIN:-}" ] && { [ "${WIZ_ARGO:-no}" = "try" ] || [ "${WIZ_ARGO:-no}" = "token" ]; }; then
    cf_sni="$WIZ_ARGO_DOMAIN"
  fi
  local juuid="$(json_escape "$WIZ_UUID")"
  local jpub="$(json_escape "$REALITY_PUB_KEY")"
  local jsni="$(json_escape "$sni")"
  local jfp="$(json_escape "$fp")"
  local jcfhost="$(json_escape "$cf_host")"
  local jcfsni="$(json_escape "$cf_sni")"
  local jserver="$(json_escape "$server")"
  local jhy2="$(json_escape "$HY2_SECRET")"
  local jtrojan="$(json_escape "$TROJAN_PASSWORD")"
  local jtuic="$(json_escape "$TUIC_PASSWORD")"
  local jss="$(json_escape "${SS_MAIN}:${SS_PASSWORD}")"
  local jss256="$(json_escape "${SS256_MAIN}:${SS256_PASSWORD}")"
  local jss2022="$(json_escape "${SS2022_MAIN}:${SS2022_PASSWORD}")"
  local jreality="\"tls\":{\"enabled\":true,\"server_name\":\"$jsni\",\"utls\":{\"enabled\":true,\"fingerprint\":\"$jfp\"},\"reality\":{\"enabled\":true,\"public_key\":\"$jpub\",\"short_id\":\"\"}}"
  # v1.0.21: multiplex block for the CF outbounds, matching the
  # reference implementation (h2mux, 16 streams, padding, brutal
  # 1000/1000 with the same IS_BRUTAL the server inbounds use).
  # IS_BRUTAL is refreshed by export_list (check_brutal) before
  # this function runs, so the client value always matches the
  # server value. Direct protocols get no multiplex block.
  # NOTE: this is the multiplex OBJECT only — the "multiplex":
  # key lives in the case format strings below.
  local jmux="{\"enabled\":true,\"protocol\":\"h2mux\",\"max_streams\":16,\"padding\":true,\"brutal\":{\"enabled\":${IS_BRUTAL:-false},\"up_mbps\":1000,\"down_mbps\":1000}}"
  # v1.0.24 (H-26): trust anchor for the plain-TLS outbounds
  # below (Hysteria2, AnyTLS, TUIC, Trojan, VLESS + TCP + TLS).
  # When the self-signed cert exists, embed it and verify
  # (insecure:false); when it is missing, keep insecure:true so
  # the node still connects instead of failing on a missing file.
  # Reality and Cloudflare-edge outbounds do not use this cert
  # and are untouched.
  local jcert="$(cert_pem_json)"
  local jtls_self=""
  if [ -n "$jcert" ]; then
    jtls_self="\"certificate\":\"$jcert\",\"insecure\":false"
  else
    jtls_self="\"insecure\":true"
  fi
  case "$idx" in
    0) printf '{"type":"hysteria2","tag":"%s","server":"%s","server_port":%s,"password":"%s","up_mbps":%s,"down_mbps":%s,"tls":{"enabled":true,"server_name":"%s",%s,"alpn":["h3"]}}' \
        "$jname" "$jserver" "$port" "$jhy2" "${WIZ_HY2_UP:-200}" "${WIZ_HY2_DOWN:-1000}" "$jsni" "$jtls_self" ;;
    1) printf '{"type":"vless","tag":"%s","server":"%s","server_port":%s,"uuid":"%s",%s}' \
        "$jname" "$jserver" "$port" "$juuid" "$jreality" ;;
    2) printf '{"type":"vless","tag":"%s","server":"%s","server_port":%s,"uuid":"%s","flow":"xtls-rprx-vision",%s}' \
        "$jname" "$jserver" "$port" "$juuid" "$jreality" ;;
    3) printf '{"type":"anytls","tag":"%s","server":"%s","server_port":%s,"password":"%s","tls":{"enabled":true,"server_name":"%s",%s}}' \
        "$jname" "$jserver" "$port" "$juuid" "$jsni" "$jtls_self" ;;
    4) printf '{"type":"tuic","tag":"%s","server":"%s","server_port":%s,"uuid":"%s","password":"%s","congestion_control":"bbr","udp_relay_mode":"native","tls":{"enabled":true,"server_name":"%s","alpn":["h3"],%s}}' \
        "$jname" "$jserver" "$port" "$juuid" "$jtuic" "$jsni" "$jtls_self" ;;
    5) printf '{"type":"trojan","tag":"%s","server":"%s","server_port":%s,"password":"%s","tls":{"enabled":true,"server_name":"%s",%s}}' \
        "$jname" "$jserver" "$port" "$jtrojan" "$jsni" "$jtls_self" ;;
    6) printf '{"type":"shadowsocks","tag":"%s","server":"%s","server_port":%s,"method":"2022-blake3-aes-128-gcm","password":"%s"}' \
        "$jname" "$jserver" "$port" "$jss" ;;
    7) printf '{"type":"vless","tag":"%s","server":"%s","server_port":%s,"uuid":"%s","tls":{"enabled":true,"server_name":"%s"},"transport":{"type":"ws","path":"/vless-ws-tls","headers":{"Host":"%s"},"max_early_data":2560,"early_data_header_name":"Sec-WebSocket-Protocol"},"multiplex":%s}' \
        "$jname" "$jcfhost" "$cf_port" "$juuid" "$jcfsni" "$jcfsni" "$jmux" ;;
    8) printf '{"type":"trojan","tag":"%s","server":"%s","server_port":%s,"password":"%s","tls":{"enabled":true,"server_name":"%s"},"transport":{"type":"ws","path":"/trojan-ws","headers":{"Host":"%s"},"max_early_data":2560,"early_data_header_name":"Sec-WebSocket-Protocol"},"multiplex":%s}' \
        "$jname" "$jcfhost" "$cf_port" "$jtrojan" "$jcfsni" "$jcfsni" "$jmux" ;;
    9) printf '{"type":"vmess","tag":"%s","server":"%s","server_port":%s,"uuid":"%s","security":"auto","alter_id":0,"tls":{"enabled":true,"server_name":"%s"},"transport":{"type":"ws","path":"/vmess-ws-tls","headers":{"Host":"%s"},"max_early_data":2560,"early_data_header_name":"Sec-WebSocket-Protocol"},"multiplex":%s}' \
        "$jname" "$jcfhost" "$cf_port" "$juuid" "$jcfsni" "$jcfsni" "$jmux" ;;
    10) printf '{"type":"trojan","tag":"%s","server":"%s","server_port":%s,"password":"%s","tls":{"enabled":true,"server_name":"%s"},"transport":{"type":"http","host":"%s","path":"/trojan-http"},"multiplex":%s}' \
        "$jname" "$jcfhost" "$cf_port" "$jtrojan" "$jcfsni" "$jcfsni" "$jmux" ;;
    11) printf '{"type":"shadowsocks","tag":"%s","server":"%s","server_port":%s,"method":"2022-blake3-aes-256-gcm","password":"%s"}' \
        "$jname" "$jserver" "$port" "$jss256" ;;
    12) printf '{"type":"vless","tag":"%s","server":"%s","server_port":%s,"uuid":"%s",%s,"transport":{"type":"ws","path":"/vless-ws-reality","headers":{"Host":"%s"}}}' \
        "$jname" "$jserver" "$port" "$juuid" "$jreality" "$jserver" ;;
    13) printf '{"type":"vless","tag":"%s","server":"%s","server_port":%s,"uuid":"%s","flow":"xtls-rprx-vision","tls":{"enabled":true,"server_name":"%s",%s}}' \
        "$jname" "$jserver" "$port" "$juuid" "$jsni" "$jtls_self" ;;
    14) printf '{"type":"trojan","tag":"%s","server":"%s","server_port":%s,"password":"%s",%s}' \
        "$jname" "$jserver" "$port" "$jtrojan" "$jreality" ;;
    15) printf '{"type":"shadowsocks","tag":"%s","server":"%s","server_port":%s,"method":"2022-blake3-aes-128-gcm","password":"%s"}' \
        "$jname" "$jserver" "$port" "$jss2022" ;;
    16) printf '{"type":"vless","tag":"%s","server":"%s","server_port":%s,"uuid":"%s",%s,"transport":{"type":"http","host":"%s"}}' \
        "$jname" "$jserver" "$port" "$juuid" "$jreality" "$jsni" ;;
    17) printf '{"type":"vless","tag":"%s","server":"%s","server_port":%s,"uuid":"%s",%s,"transport":{"type":"grpc","service_name":"grpc"}}' \
        "$jname" "$jserver" "$port" "$juuid" "$jreality" ;;
    18) printf '{"type":"anytls","tag":"%s","server":"%s","server_port":%s,"password":"%s",%s}' \
        "$jname" "$jserver" "$port" "$juuid" "$jreality" ;;
  esac
}
# Full sing-box client config (SFI / SFA / SFM) for the selected
# protocols: TUN + mixed inbounds, one outbound per protocol, a
# `proxy` selector, direct / block / dns outbounds and routing.
# Written to ${SB_HOME}/subscribe/sing-box.json and served at
# /<UUID>/sub/sing-box. Validated with `sing-box check` in tests.
write_singbox_json() {
  local out="${SB_HOME}/subscribe/sing-box.json"
  local server="$WIZ_SERVER_ADDR" name="$WIZ_NODE_NAME"
  {
    printf '{\n  "log": {"level": "info", "timestamp": true},\n'
    printf '  "dns": {\n    "servers": [\n      {"tag": "google", "type": "tls", "server": "8.8.8.8"},\n      {"tag": "local", "type": "udp", "server": "223.5.5.5", "detour": "direct"}\n    ],\n    "rules": [{"server": "local", "domain_suffix": [".cn"]}],\n    "final": "google",\n    "strategy": "ipv4_only"\n  },\n'
    printf '  "inbounds": [\n    {"type": "tun", "tag": "tun-in", "interface_name": "tun0", "address": ["172.19.0.1/30"], "auto_route": true, "strict_route": false, "stack": "mixed"},\n    {"type": "mixed", "tag": "mixed-in", "listen": "127.0.0.1", "listen_port": 2080}\n  ],\n'
    printf '  "outbounds": [\n'
    local tags="" first="" idx port
    [ -s "${SB_HOME}/selected.env" ] && . "${SB_HOME}/selected.env"
    for idx in "${SELECTED_IDX[@]}"; do
      local t
      t="$(display_name_for "$name" "${PROTO_NAMES[$idx]}" "$idx")"
      tags+="\"$(json_escape "$t")\", "
      [ -z "$first" ] && first="$t"
    done
    tags="${tags%, }"
    if [ -n "$first" ]; then
      printf '    {"type": "selector", "tag": "proxy", "outbounds": [%s, "direct"], "default": "%s"},\n' "$tags" "$(json_escape "$first")"
    else
      printf '    {"type": "selector", "tag": "proxy", "outbounds": ["direct"], "default": "direct"},\n'
    fi
    # Every protocol outbound ends with a comma: direct / block /
    # dns always follow, so no counting is needed.
    for idx in "${SELECTED_IDX[@]}"; do
      port="$(grep "^${PROTO_TAGS[$idx]}=" "${SB_HOME}/ports.env" 2>/dev/null | cut -d= -f2)"
      [ -n "$port" ] || continue
      printf '    '
      singbox_outbound_for "$idx" "$port" "$server" "$name"
      printf ',\n'
    done
    printf '    {"type": "direct", "tag": "direct"},\n'
    printf '    {"type": "block", "tag": "block"}\n'
    printf '  ],\n'
    printf '  "route": {\n    "rules": [\n      {"action": "sniff"},\n      {"protocol": "dns", "action": "hijack-dns"},\n      {"ip_is_private": true, "outbound": "direct"},\n      {"domain_suffix": [".cn"], "outbound": "direct"}\n    ],\n    "final": "proxy",\n    "auto_detect_interface": true,\n    "default_domain_resolver": "google",\n    "default_http_client": "http-client-direct"\n  },\n'
    printf '  "http_clients": [{"tag": "http-client-direct", "detour": "direct"}],\n'
    printf '  "experimental": {"cache_file": {"enabled": true}}\n}\n'
  } > "$out"
}
# Clash YAML variant 2 (served at /<UUID>/sub/clash2): same proxies as
# clash.yaml, plus an `auto` url-test group, a TUN section and a
# DNS section. clash.yaml stays the plain variant (proxies +
# PROXY select + MATCH).
write_clash2_yaml() {
  local out="${SB_HOME}/subscribe/clash2.yaml"
  local server="$WIZ_SERVER_ADDR" name="$WIZ_NODE_NAME"
  {
    printf 'port: 7890\nsocks-port: 7891\nallow-lan: false\nmode: rule\nlog-level: info\n'
    printf 'external-controller: 127.0.0.1:9090\n'
    printf 'tun:\n  enable: true\n  stack: system\n  auto-route: true\n  auto-detect-interface: true\n'
    printf 'dns:\n  enable: true\n  nameserver:\n    - 8.8.8.8\n    - 1.1.1.1\n  fallback:\n    - tls://8.8.8.8:853\n    - tls://1.1.1.1:853\n'
    printf 'proxies:\n'
    local idx port
    [ -s "${SB_HOME}/selected.env" ] && . "${SB_HOME}/selected.env"
    for idx in "${SELECTED_IDX[@]}"; do
      port="$(grep "^${PROTO_TAGS[$idx]}=" "${SB_HOME}/ports.env" 2>/dev/null | cut -d= -f2)"
      [ -n "$port" ] || continue
      clash_proxy_for "$idx" "$port" "$server" "$name"
    done
    printf 'proxy-groups:\n  - name: PROXY\n    type: select\n    proxies:\n'
    for idx in "${SELECTED_IDX[@]}"; do
      printf '      - "%s"\n' "$(display_name_for "$name" "${PROTO_NAMES[$idx]}" "$idx")"
    done
    printf '      - auto\n      - DIRECT\n'
    printf '  - name: auto\n    type: url-test\n    url: http://www.gstatic.com/generate_204\n    interval: 300\n    proxies:\n'
    for idx in "${SELECTED_IDX[@]}"; do
      printf '      - "%s"\n' "$(display_name_for "$name" "${PROTO_NAMES[$idx]}" "$idx")"
    done
    printf 'rules:\n  - MATCH,PROXY\n'
  } > "$out"
}
# ShadowRocket subscription: one ShadowRocket-style link per
# protocol (plain text), then base64. Served at
# /<UUID>/sub/shadowrocket (shadowrocket.b64).
write_shadowrocket_sub() {
  local server="$WIZ_SERVER_ADDR" name="$WIZ_NODE_NAME"
  : > "${SB_HOME}/subscribe/shadowrocket.txt"
  local idx port
  [ -s "${SB_HOME}/selected.env" ] && . "${SB_HOME}/selected.env"
  for idx in "${SELECTED_IDX[@]}"; do
    port="$(grep "^${PROTO_TAGS[$idx]}=" "${SB_HOME}/ports.env" 2>/dev/null | cut -d= -f2)"
    [ -n "$port" ] || continue
    shadowrocket_link_for "$idx" "$port" "$server" "$name" >> "${SB_HOME}/subscribe/shadowrocket.txt"
  done
  base64 -w0 "${SB_HOME}/subscribe/shadowrocket.txt" > "${SB_HOME}/subscribe/shadowrocket.b64"
}
# Subscription Index page (served at /<UUID>/sub/index): a clean list of
# every per-client subscription URL plus the QR code. Modelled on
# the reference Index page layout (client name + URL + QR).
write_sub_index() {
  local server="$WIZ_SERVER_ADDR" port="${WIZ_NGINX_PORT:-8080}"
  local base="http://${server}:${port}"
  local subp="$(sub_prefix)"
  # v1.0.43: "#<server-name>" fragment ("" when unset). It goes on
  # the subscription-format rows only — NOT on the index-page row
  # itself and NOT on the QR <img src> (those are page navigation /
  # an image fetch, not a subscription import).
  local _frag="$(sub_name_fragment)"
  local out="${SB_HOME}/subscribe/index.html"
  local esc_name
  esc_name="$(printf '%s' "${WIZ_NODE_NAME:-（无前缀）}" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g')"
  cat > "$out" <<EOF
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>BOSS J 订阅中心</title>
<style>
body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,"Helvetica Neue",Arial,"PingFang SC","Microsoft YaHei",sans-serif;background:#fff;color:#000;margin:0;padding:24px;line-height:1.6}
h1{font-size:22px;margin:0 0 4px}
p.sub{color:#333;margin:0 0 18px}
table{border-collapse:collapse;width:100%;max-width:760px}
th,td{border:1px solid #000;padding:8px 10px;text-align:left;font-size:14px}
th{background:#000;color:#fff}
td a{color:#000;word-break:break-all}
.qr{margin-top:22px}
.qr img{image-rendering:pixelated;border:1px solid #000}
.note{color:#333;font-size:13px;max-width:760px}
</style>
</head>
<body>
<h1>BOSS J 订阅中心</h1>
<p class="sub">服务器 ${server} · 订阅端口 ${port} · 节点名 ${esc_name}</p>
<table>
<tr><th>客户端</th><th>订阅地址</th></tr>
<tr><td>订阅中心（本页）</td><td><a href="${base}${subp}/index">${base}${subp}/index</a></td></tr>
<tr><td>通用订阅（V2rayN / 通用）</td><td><a href="${base}${subp}${_frag}">${base}${subp}${_frag}</a></td></tr>
<tr><td>V2rayN</td><td><a href="${base}${subp}/v2rayn${_frag}">${base}${subp}/v2rayn${_frag}</a></td></tr>
<tr><td>ShadowRocket</td><td><a href="${base}${subp}/shadowrocket${_frag}">${base}${subp}/shadowrocket${_frag}</a></td></tr>
<tr><td>Clash / Mihomo</td><td><a href="${base}${subp}/clash${_frag}">${base}${subp}/clash${_frag}</a></td></tr>
<tr><td>Clash 2（自动测速 + TUN）</td><td><a href="${base}${subp}/clash2${_frag}">${base}${subp}/clash2${_frag}</a></td></tr>
<tr><td>sing-box（SFI / SFA / SFM）</td><td><a href="${base}${subp}/sing-box${_frag}">${base}${subp}/sing-box${_frag}</a></td></tr>
<tr><td>Throne</td><td><a href="${base}${subp}/throne${_frag}">${base}${subp}/throne${_frag}</a></td></tr>
<tr><td>自适应（按客户端自动识别）</td><td><a href="${base}${subp}/auto${_frag}">${base}${subp}/auto${_frag}</a></td></tr>
</table>
<div class="qr">
<h2>订阅二维码</h2>
<p>扫码导入通用订阅（${base}${subp}${_frag}）：</p>
<img src="${subp}/qr" alt="订阅二维码">
</div>
<p class="note">自适应地址（${subp}/auto）按客户端的 User-Agent 自动返回对应格式：Clash / Mihomo 返回 Clash YAML，SFI / SFA / SFM 返回 sing-box JSON，ShadowRocket 返回 ShadowRocket 格式，其他返回通用 base64 订阅。二维码是纯黑白高对比图，黑色 #000000、白色 #FFFFFF，无灰色抗锯齿。</p>
</body>
</html>
EOF
}
# QR code image of the /<UUID>/sub subscription URL (served at /<UUID>/sub/qr
# and embedded in the Index page). High black-white contrast:
# qrencode PNG output is pure black (#000000) on pure white
# (#FFFFFF) with crisp module edges — no gray anti-aliasing, no
# blur. Module size 10px and a 4-module margin keep it sharp and
# easy to scan. Skipped silently if qrencode is missing.
write_sub_qr() {
  local server="$WIZ_SERVER_ADDR" port="${WIZ_NGINX_PORT:-8080}"
  # v1.0.43: the QR encodes the subscription URL WITH the
  # "#<server-name>" fragment, so a client scanning it names the
  # subscription after the server.
  local url="http://${server}:${port}$(sub_prefix)$(sub_name_fragment)"
  if command -v qrencode >/dev/null 2>&1; then
    qrencode -t PNG -s 10 -m 4 -o "${SB_HOME}/subscribe/qr.png" "$url" 2>/dev/null || true
  fi
}
# Generate all per-client subscription files. Called from
# export_list after write_clash_yaml, so every node-list refresh
# (install, menu 5, menu 8, cj -n, sync-argo) regenerates them.
write_perclient_subs() {
  mkdir -p "${SB_HOME}/subscribe"
  write_clash2_yaml
  write_singbox_json
  write_shadowrocket_sub
  write_sub_index
  write_sub_qr
}
# Save the wizard answers so later `cj -d` / `cj -n` runs can reuse them.
save_install_env() {
  # v1.0.38: pin IFS to a space. Callers may run with a changed IFS
  # (v1.0.37's customer_modify_nodes leaked ',' into this function),
  # and the SELECTED_IDX join below must always use spaces.
  local IFS=' '
  # v1.0.44: every value goes through sq_escape. install.env is
  # sourced back by load_install_env, so a quote in a node name,
  # CDN or token used to break out of the quoting and execute as
  # shell code on the next run. Values without a quote are
  # unchanged, so existing files load exactly as before.
  cat > "${SB_HOME}/install.env" <<EOF
WIZ_SERVER_ADDR='$(sq_escape "$WIZ_SERVER_ADDR")'
WIZ_UUID='$(sq_escape "$WIZ_UUID")'
WIZ_NODE_NAME='$(sq_escape "$WIZ_NODE_NAME")'
WIZ_SERVER_NAME='$(sq_escape "$WIZ_SERVER_NAME")'
WIZ_EXIT_FLAG='$(sq_escape "$WIZ_EXIT_FLAG")'
WIZ_CDN='$(sq_escape "$WIZ_CDN")'
WIZ_SUBSCRIBE='$(sq_escape "$WIZ_SUBSCRIBE")'
WIZ_ARGO='$(sq_escape "$WIZ_ARGO")'
WIZ_ARGO_AUTH='$(sq_escape "$WIZ_ARGO_AUTH")'
WIZ_ARGO_DOMAIN='$(sq_escape "$WIZ_ARGO_DOMAIN")'
WIZ_NGINX_PORT='$(sq_escape "$WIZ_NGINX_PORT")'
WIZ_HY2_HOP='$(sq_escape "$WIZ_HY2_HOP")'
WIZ_HY2_REALM='$(sq_escape "$WIZ_HY2_REALM")'
WIZ_HY2_IGNORE='$(sq_escape "${WIZ_HY2_IGNORE:-false}")'
WIZ_HY2_UP='$(sq_escape "${WIZ_HY2_UP:-200}")'
WIZ_HY2_DOWN='$(sq_escape "${WIZ_HY2_DOWN:-1000}")'
WIZ_BIND_IFACE='$(sq_escape "$WIZ_BIND_IFACE")'
WIZ_REALITY_PRIV='$(sq_escape "$WIZ_REALITY_PRIV")'
WIZ_FINGERPRINT='$(sq_escape "$WIZ_FINGERPRINT")'
WIZ_SNI='$(sq_escape "$WIZ_SNI")'
WIZ_START_PORT='$(sq_escape "$WIZ_START_PORT")'
REALITY_PUB_KEY='$(sq_escape "$REALITY_PUB_KEY")'
HY2_SECRET='$(sq_escape "$HY2_SECRET")'
SS_PASSWORD='$(sq_escape "$SS_PASSWORD")'
SS256_PASSWORD='$(sq_escape "$SS256_PASSWORD")'
SS2022_PASSWORD='$(sq_escape "$SS2022_PASSWORD")'
TROJAN_PASSWORD='$(sq_escape "$TROJAN_PASSWORD")'
TUIC_PASSWORD='$(sq_escape "$TUIC_PASSWORD")'
EOF
  # v1.0.44: install.env holds every credential (UUIDs, passwords,
  # Reality key, Argo token); it used to be 644 world-readable.
  chmod 600 "${SB_HOME}/install.env" 2>/dev/null || true
  printf 'SELECTED_IDX=(%s)\n' "${SELECTED_IDX[*]}" > "${SB_HOME}/selected.env"
  : > "${SB_HOME}/ports.env"
  local idx
  for idx in "${SELECTED_IDX[@]}"; do
    printf '%s=%s\n' "${PROTO_TAGS[$idx]}" "${PORT_FOR[$idx]}" >> "${SB_HOME}/ports.env"
  done
}
load_install_env() {
  [ -s "${SB_HOME}/install.env" ] || return 1
  # shellcheck disable=SC1091
  . "${SB_HOME}/install.env"
  # v1.0.40: admin main passwords for the iPSK client links.
  SS_MAIN="$SS_PASSWORD"; SS256_MAIN="$SS256_PASSWORD"; SS2022_MAIN="$SS2022_PASSWORD"
  [ -s "${SB_HOME}/selected.env" ] && . "${SB_HOME}/selected.env"
  # Restore per-protocol ports from ports.env (independent ports survive
  # here); fall back to consecutive ports from the start port.
  local idx port
  for idx in "${SELECTED_IDX[@]}"; do
    # v1.0.27: -m1 — ports.env can hold duplicate tag= lines
    # (write_inbound appends on every regen); take the first match
    # so the port is a single number, never a multi-line string
    # (which would break write_inbound's --argjson port).
    port="$(grep -m1 "^${PROTO_TAGS[$idx]}=" "${SB_HOME}/ports.env" 2>/dev/null | cut -d= -f2)"
    [ -n "$port" ] && PORT_FOR[$idx]="$port"
  done
  if [ "${#PORT_FOR[@]}" -eq 0 ] && [ -n "${WIZ_START_PORT:-}" ]; then
    assign_ports "$WIZ_START_PORT"
  fi
  return 0
}

# ---------------------------------------------------------------------------
# 15b. Per-customer nodes (v1.0.27 CF only; v1.0.39 all 19 protocols)
# ---------------------------------------------------------------------------
# Each customer gets their OWN credentials: one UUID (all VLESS /
# VMess / AnyTLS protocols) + one Trojan password (all Trojan
# protocols) + one password per Hy2 / TUIC / Shadowsocks protocol
# (stored in the customer record, v1.0.39). The admin keeps the
# existing WIZ_UUID / passwords as the default/owner credentials,
# always enabled. Approach: ONE inbound per protocol, with MULTIPLE
# users — sing-box inbounds natively accept a users list. A customer
# connects to the same inbound/port/domain as the admin but with
# their own UUID/password; the server accepts all of them.
# Customers are stored in ${SB_HOME}/customers.env, one line each:
#   name|uuid|trojan_password|enabled|protocols|hy2_password|tuic_password|ss_password|ss2022_password|ss256_password
# enabled is 1 (enabled) or 0 (disabled). Disabling does NOT delete
# credentials: it only excludes the customer from the inbound users
# list on regenerate, so their nodes timeout; re-enabling adds them
# back with the SAME UUID/password (no re-issue). Deleting removes
# the customer entirely (credentials gone, nodes die permanently).
# protocols (v1.0.37) is a comma-separated list of PROTO_TAGs this
# customer gets (e.g. hysteria2,vless-ws-tls). EMPTY means "all
# installed protocols" — that is also what old 4-field lines
# (written before v1.0.37) mean, so no migration is needed. The five
# password fields (v1.0.39) are empty for old records and generated
# lazily the first time the customer is assigned the matching
# protocol (or the first regen after the v1.0.39 upgrade).
# Count Unicode characters in a UTF-8 string (not bytes), regardless
# of locale. In UTF-8 a continuation byte is 0x80-0xBF (128-191);
# every other byte starts a new character, so the character count is
# the number of non-continuation bytes. This is what the 20-character
# customer-name limit uses, so 20 Chinese characters are allowed even
# when the shell runs in the C/POSIX locale (where ${#var} counts bytes).
utf8_len() {
  local s="$1" i=0 n=0 b
  local total="${#s}"
  while [ "$i" -lt "$total" ]; do
    b="$(printf '%d' "'${s:$i:1}")"
    if [ "$b" -lt 128 ] || [ "$b" -ge 192 ]; then n=$((n + 1)); fi
    i=$((i + 1))
  done
  printf '%s' "$n"
}
load_customers() {
  CUST_NAMES=(); CUST_UUIDS=(); CUST_TROJAN_PWS=(); CUST_ENABLED=(); CUST_PROTOS=()
  CUST_HY2_PWS=(); CUST_TUIC_PWS=(); CUST_SS_PWS=(); CUST_SS2022_PWS=(); CUST_SS256_PWS=()
  local f="${SB_HOME}/customers.env"
  [ -s "$f" ] || return 0
  local name uuid tp en pr hy2 tuic ss ss2022 ss256
  while IFS='|' read -r name uuid tp en pr hy2 tuic ss ss2022 ss256 || [ -n "$name" ]; do
    [ -n "$name" ] || continue
    [ -n "$uuid" ] || continue
    CUST_NAMES+=("$name"); CUST_UUIDS+=("$uuid")
    CUST_TROJAN_PWS+=("$tp"); CUST_ENABLED+=("${en:-1}")
    CUST_PROTOS+=("${pr:-}")
    CUST_HY2_PWS+=("${hy2:-}"); CUST_TUIC_PWS+=("${tuic:-}")
    CUST_SS_PWS+=("${ss:-}"); CUST_SS2022_PWS+=("${ss2022:-}")
    CUST_SS256_PWS+=("${ss256:-}")
  done < "$f"
}
save_customers() {
  local f="${SB_HOME}/customers.env"
  : > "$f"
  local i
  for i in "${!CUST_NAMES[@]}"; do
    printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' "${CUST_NAMES[$i]}" "${CUST_UUIDS[$i]}" "${CUST_TROJAN_PWS[$i]}" "${CUST_ENABLED[$i]}" "${CUST_PROTOS[$i]:-}" "${CUST_HY2_PWS[$i]:-}" "${CUST_TUIC_PWS[$i]:-}" "${CUST_SS_PWS[$i]:-}" "${CUST_SS2022_PWS[$i]:-}" "${CUST_SS256_PWS[$i]:-}" >> "$f"
  done
  # v1.0.44: every customer's UUID and passwords live here; it
  # used to be 644 world-readable.
  chmod 600 "$f" 2>/dev/null || true
}
# v1.0.37: does customer $1 get protocol $2 (a PROTO_TAG)? True
# when the customer's protocol list is empty (old customers: all
# installed protocols) or contains the tag. v1.0.39: the list may
# now hold any of the 19 protocol tags, CF or direct. v1.0.40:
# "none" means the customer has NO nodes (stored when every node
# was deleted); it matches no tag, so it is not the same as empty.
cust_has_proto() {
  local ci="$1" tag="$2" pr
  pr="${CUST_PROTOS[$ci]:-}"
  [ -z "$pr" ] && return 0
  [ "$pr" = "none" ] && return 1
  case ",$pr," in
    *",$tag,"*) return 0 ;;
  esac
  return 1
}
# JSON array of UUIDs accepted by a UUID-based inbound (CF or
# direct): the admin UUID first, then every ENABLED customer's UUID
# that gets this protocol (optional first argument = PROTO_TAG;
# without it, all enabled customers, as before). With no customers
# this is just ["<admin-uuid>"], identical to v1.0.26.
cf_uuids_json() {
  load_customers
  local tag="${1:-}"
  local -a arr=()
  [ -n "${WIZ_UUID:-}" ] && arr+=("$WIZ_UUID")
  local i
  for i in "${!CUST_NAMES[@]}"; do
    [ "${CUST_ENABLED[$i]:-1}" = "1" ] || continue
    [ -n "${CUST_UUIDS[$i]:-}" ] || continue
    [ -n "$tag" ] && ! cust_has_proto "$i" "$tag" && continue
    arr+=("${CUST_UUIDS[$i]}")
  done
  "$(jq_bin)" -n --args '$ARGS.positional' "${arr[@]}"
}
# JSON array of Trojan passwords accepted by a CF Trojan inbound:
# the admin password first, then every ENABLED customer's password
# that gets this protocol (optional first argument = PROTO_TAG;
# without it, all enabled customers, as before).
cf_trojan_passwords_json() {
  load_customers
  local tag="${1:-}"
  local -a arr=()
  [ -n "${TROJAN_PASSWORD:-}" ] && arr+=("$TROJAN_PASSWORD")
  local i
  for i in "${!CUST_NAMES[@]}"; do
    [ "${CUST_ENABLED[$i]:-1}" = "1" ] || continue
    [ -n "${CUST_TROJAN_PWS[$i]:-}" ] || continue
    [ -n "$tag" ] && ! cust_has_proto "$i" "$tag" && continue
    arr+=("${CUST_TROJAN_PWS[$i]}")
  done
  "$(jq_bin)" -n --args '$ARGS.positional' "${arr[@]}"
}
# Admin password for credential field $1 (HY2/TUIC/SS/SS2022/SS256).
cust_admin_pw() {
  case "$1" in
    HY2) printf '%s' "${HY2_SECRET:-}" ;;
    TUIC) printf '%s' "${TUIC_PASSWORD:-}" ;;
    SS) printf '%s' "${SS_PASSWORD:-}" ;;
    SS2022) printf '%s' "${SS2022_PASSWORD:-}" ;;
    SS256) printf '%s' "${SS256_PASSWORD:-}" ;;
  esac
}
# Customer $1's password for credential field $2 (same field names).
cust_pw_for() {
  case "$2" in
    HY2) printf '%s' "${CUST_HY2_PWS[$1]:-}" ;;
    TUIC) printf '%s' "${CUST_TUIC_PWS[$1]:-}" ;;
    SS) printf '%s' "${CUST_SS_PWS[$1]:-}" ;;
    SS2022) printf '%s' "${CUST_SS2022_PWS[$1]:-}" ;;
    SS256) printf '%s' "${CUST_SS256_PWS[$1]:-}" ;;
  esac
}
# JSON array of passwords accepted by a password-only inbound
# (Hysteria2): the admin password first, then every ENABLED
# customer's password for credential field $2 who gets protocol
# $1 (a PROTO_TAG). Same shape/filter as cf_uuids_json.
cust_passwords_json() {
  local tag="${1:-}" field="${2:-}"
  load_customers
  local -a arr=()
  local _ap
  _ap="$(cust_admin_pw "$field")"
  [ -n "$_ap" ] && arr+=("$_ap")
  local i val
  for i in "${!CUST_NAMES[@]}"; do
    [ "${CUST_ENABLED[$i]:-1}" = "1" ] || continue
    [ -n "$tag" ] && ! cust_has_proto "$i" "$tag" && continue
    val="$(cust_pw_for "$i" "$field")"
    [ -n "$val" ] || continue
    arr+=("$val")
  done
  "$(jq_bin)" -n --args '$ARGS.positional' "${arr[@]}"
}
# JSON array of {<ukey>, password} pairs for a paired-credential
# inbound: TUIC ($3 = "uuid") and Shadowsocks ($3 = "name", the
# name being the user's UUID). Admin first, then every ENABLED
# customer who gets protocol $1 and has a password for field $2.
# The pairs are built in one loop so UUID and password can never
# drift apart.
cust_pairs_json() {
  local tag="${1:-}" field="${2:-}" ukey="${3:-uuid}"
  load_customers
  local -a uuids=() passes=()
  local _ap
  _ap="$(cust_admin_pw "$field")"
  if [ -n "${WIZ_UUID:-}" ] && [ -n "$_ap" ]; then uuids+=("$WIZ_UUID"); passes+=("$_ap"); fi
  local i val
  for i in "${!CUST_NAMES[@]}"; do
    [ "${CUST_ENABLED[$i]:-1}" = "1" ] || continue
    [ -n "${CUST_UUIDS[$i]:-}" ] || continue
    [ -n "$tag" ] && ! cust_has_proto "$i" "$tag" && continue
    val="$(cust_pw_for "$i" "$field")"
    [ -n "$val" ] || continue
    uuids+=("${CUST_UUIDS[$i]}"); passes+=("$val")
  done
  local uj pj
  uj="$("$(jq_bin)" -n --args '$ARGS.positional' "${uuids[@]}")"
  pj="$("$(jq_bin)" -n --args '$ARGS.positional' "${passes[@]}")"
  "$(jq_bin)" -n --argjson u "$uj" --argjson p "$pj" --arg k "$ukey" \
    '[ $u | keys[] as $i | {($k): $u[$i], password: $p[$i]} ]'
}
# Generate any missing per-customer passwords for the protocols
# customer $1 has. Empty protocol list means all installed
# protocols (SELECTED_IDX must be loaded by the caller); an
# explicit list means the listed tags. Sets CUST_PWS_CHANGED=1
# when it generated anything (caller saves via save_customers).
# Never called on plain load — only from the assignment path
# (customer_add, customer_modify_nodes) and the regen paths
# (regen_customer_configs, write_customer_subs), so old customers
# gain their Hy2/TUIC/SS passwords the first time a regen runs
# after the v1.0.39 upgrade.
cust_ensure_passwords() {
  local ci="$1"
  CUST_PWS_CHANGED=0
  local -a need_tags=()
  local pr="${CUST_PROTOS[$ci]:-}"
  if [ -z "$pr" ]; then
    local j
    for j in "${SELECTED_IDX[@]}"; do need_tags+=("${PROTO_TAGS[$j]}"); done
  else
    IFS=',' read -ra need_tags <<< "$pr"
  fi
  local tag
  for tag in "${need_tags[@]}"; do
    case "$tag" in
      hysteria2)
        if [ -z "${CUST_HY2_PWS[$ci]:-}" ]; then CUST_HY2_PWS[$ci]="$(make_password 16)"; CUST_PWS_CHANGED=1; fi ;;
      tuic)
        if [ -z "${CUST_TUIC_PWS[$ci]:-}" ]; then CUST_TUIC_PWS[$ci]="$(make_password 12)"; CUST_PWS_CHANGED=1; fi ;;
      shadowsocks)
        if [ -z "${CUST_SS_PWS[$ci]:-}" ]; then CUST_SS_PWS[$ci]="$(make_ss_key)"; CUST_PWS_CHANGED=1; fi ;;
      ss2022)
        if [ -z "${CUST_SS2022_PWS[$ci]:-}" ]; then CUST_SS2022_PWS[$ci]="$(make_ss_key)"; CUST_PWS_CHANGED=1; fi ;;
      ss2022-256)
        if [ -z "${CUST_SS256_PWS[$ci]:-}" ]; then CUST_SS256_PWS[$ci]="$(make_ss_key_256)"; CUST_PWS_CHANGED=1; fi ;;
    esac
  done
}
# Generate per-customer subscription files. Each customer gets
# ${SB_HOME}/subscribe/customers/<uuid>/list_plain.txt and list.txt
# (base64), containing ONLY that customer's assigned nodes (v1.0.39:
# all assigned protocols, CF and direct; empty protocol list means
# all installed protocols) with that customer's own credentials.
# The admin's subscription is untouched. Called from export_list
# (so `cj -n` keeps them in sync) and after customer changes.
write_customer_subs() {
  local cust_dir="${SB_HOME}/subscribe/customers"
  mkdir -p "$cust_dir"
  [ -s "${SB_HOME}/install.env" ] || return 0
  # shellcheck disable=SC1091
  . "${SB_HOME}/install.env"
  # v1.0.40: admin main passwords for the iPSK client links.
  SS_MAIN="$SS_PASSWORD"; SS256_MAIN="$SS256_PASSWORD"; SS2022_MAIN="$SS2022_PASSWORD"
  [ -s "${SB_HOME}/selected.env" ] && . "${SB_HOME}/selected.env"
  load_customers
  # Old customers created before v1.0.39 have no Hy2/TUIC/SS
  # passwords; generate them here (persisted via save_customers)
  # so a plain `cj -n` also keeps their direct nodes working.
  local _ci _any=0
  for _ci in "${!CUST_NAMES[@]}"; do
    cust_ensure_passwords "$_ci"
    [ "${CUST_PWS_CHANGED:-0}" = "1" ] && _any=1
  done
  [ "$_any" = "1" ] && save_customers
  local server="$WIZ_SERVER_ADDR" name="$WIZ_NODE_NAME"
  local admin_uuid="$WIZ_UUID" admin_tp="$TROJAN_PASSWORD"
  local admin_hy2="$HY2_SECRET" admin_tuic="$TUIC_PASSWORD"
  local admin_ss="$SS_PASSWORD" admin_ss2022="$SS2022_PASSWORD" admin_ss256="$SS256_PASSWORD"
  local i idx port
  for i in "${!CUST_NAMES[@]}"; do
    local cuuid="${CUST_UUIDS[$i]}" ctp="${CUST_TROJAN_PWS[$i]}"
    [ -n "$cuuid" ] || continue
    local dir="$cust_dir/$cuuid"
    mkdir -p "$dir"
    : > "$dir/list_plain.txt"
    # Customer env overrides: build links with this customer's
    # credentials, then restore the admin's (same pattern as the
    # admin subscription code). v1.0.39: all five per-customer
    # passwords as well as UUID/Trojan password.
    WIZ_UUID="$cuuid"; TROJAN_PASSWORD="$ctp"
    HY2_SECRET="${CUST_HY2_PWS[$i]:-}"; TUIC_PASSWORD="${CUST_TUIC_PWS[$i]:-}"
    SS_PASSWORD="${CUST_SS_PWS[$i]:-}"; SS2022_PASSWORD="${CUST_SS2022_PWS[$i]:-}"
    SS256_PASSWORD="${CUST_SS256_PWS[$i]:-}"
    for idx in "${SELECTED_IDX[@]}"; do
      cust_has_proto "$i" "${PROTO_TAGS[$idx]}" || continue
      port="$(grep "^${PROTO_TAGS[$idx]}=" "${SB_HOME}/ports.env" 2>/dev/null | cut -d= -f2)"
      [ -n "$port" ] || continue
      build_link_for "$idx" "$port" "$server" "$name" >> "$dir/list_plain.txt"
    done
    WIZ_UUID="$admin_uuid"; TROJAN_PASSWORD="$admin_tp"
    HY2_SECRET="$admin_hy2"; TUIC_PASSWORD="$admin_tuic"
    SS_PASSWORD="$admin_ss"; SS2022_PASSWORD="$admin_ss2022"
    SS256_PASSWORD="$admin_ss256"
    base64 -w0 "$dir/list_plain.txt" > "$dir/list.txt"
    # v1.0.27: per-customer web QR (/ <cuuid>/sub/qr, served by nginx
    # from this file). Encodes the same (tunnel) subscription URL as
    # the terminal QR. Compact: lowest error correction (L), small
    # margin/module size. Skipped silently if qrencode is missing.
    if command -v qrencode >/dev/null 2>&1; then
      qrencode -t PNG -l L -m 2 -s 8 -o "$dir/qr.png" "$(customer_sub_url "$cuuid" "${CUST_NAMES[$i]}")" 2>/dev/null || true
    fi
  done
  WIZ_UUID="$admin_uuid"; TROJAN_PASSWORD="$admin_tp"
}
# Regenerate the inbounds (multi-user, v1.0.39: all installed
# protocols, not just CF), the customer subscription files and the
# nginx config (which carries the per-customer /<uuid>/sub
# locations), validate, then reload sing-box + nginx. Called after
# every customer add / disable-enable / delete.
regen_customer_configs() {
  # Old customers created before v1.0.39 have no Hy2/TUIC/SS
  # passwords; generate them before the inbound loop so the
  # regenerated inbounds carry real credentials, not empty ones.
  load_customers
  local _ci _any=0
  for _ci in "${!CUST_NAMES[@]}"; do
    cust_ensure_passwords "$_ci"
    [ "${CUST_PWS_CHANGED:-0}" = "1" ] && _any=1
  done
  [ "$_any" = "1" ] && save_customers
  # v1.0.40: same Reality-key restore as cust_install_protocols
  # (fresh process: load_install_env does not restore
  # REALITY_PRIV_KEY). Without it, any later customer operation
  # after Reality protocols were installed would rewrite their
  # inbounds with an empty private key and fail check_config.
  if [ -z "$REALITY_PRIV_KEY" ] && [ -s "${SB_HOME}/reality_private.key" ]; then
    REALITY_PRIV_KEY="$(cat "${SB_HOME}/reality_private.key")"
  fi
  if [ -z "$REALITY_PRIV_KEY" ]; then
    local need_reality=0 _idx
    for _idx in "${SELECTED_IDX[@]}"; do
      case "$_idx" in 1|2|12|14|16|17|18) need_reality=1 ;; esac
    done
    if [ "$need_reality" = "1" ]; then
      generate_reality_keys
      WIZ_REALITY_PRIV="$REALITY_PRIV_KEY"
    fi
  fi
  local idx
  for idx in "${SELECTED_IDX[@]}"; do
    write_inbound "$idx" "${PORT_FOR[$idx]}" "$WIZ_UUID" "$WIZ_NODE_NAME"
  done
  # write_inbound appends to ports.env on every call; rewrite it
  # cleanly now (like change_protocols_menu does) so duplicates
  # never accumulate across customer operations.
  save_install_env
  write_customer_subs
  write_nginx_conf
  if ! check_config; then
    msg_err "$(tr_text config_check_bad)"
    return 1
  fi
  [ -s /etc/systemd/system/sing-box.service ] || [ -x /etc/init.d/sing-box ] || write_services
  svc enable sing-box
  svc restart sing-box
  if ! svc_is_active sing-box; then sleep 2; svc start sing-box; sleep 2; fi
  if ! svc_is_active sing-box; then
    # The config is valid and saved; the service restart is a
    # separate concern (same tolerance as change_protocols_menu:
    # report it, do not roll back the customer change).
    msg_err "$(tr_text sb_start_failed)"
  fi
  start_nginx_safe || true
  return 0
}

# ---------------------------------------------------------------------------
# 16. Full install flow
# ---------------------------------------------------------------------------
run_install() {
  require_root
  detect_os
  detect_arch
  msg_info "$(tr_text checking_system)"
  install_deps curl wget jq tar openssl socat iproute2 qrencode
  ensure_jq
  detect_public_ip
  # Wizard (skipped values come from flags / config file).
  # v1.0.43: the server name is asked FIRST, before every other
  # wizard prompt.
  ask_wizard_server_name
  ask_wizard_protocols
  ask_wizard_start_port
  ask_wizard_server
  ask_wizard_uuid
  ask_wizard_node_name
  ask_wizard_fingerprint
  # Reality keys are needed before writing inbounds.
  if proto_selected 1 || proto_selected 2 || proto_selected 12 || proto_selected 14 || proto_selected 16 || proto_selected 17 || proto_selected 18; then
    if [ -z "$WIZ_REALITY_PRIV" ] && [ "$QUIET_INSTALL" -eq 0 ]; then
      local ans=""
      ask_line "$(tr_text enter_reality_priv):" ans
      [ -n "$ans" ] && WIZ_REALITY_PRIV="$ans"
    fi
  fi
  ask_wizard_hy2
  ask_wizard_cdn
  # Subscription / Argo defaults for the WebSocket protocols.
  if has_cf_protocol; then
    if [ -z "$WIZ_SUBSCRIBE" ]; then
      if ask_yes_no "Enable subscription (nginx)?" "y"; then WIZ_SUBSCRIBE="yes"; else WIZ_SUBSCRIBE="no"; fi
    fi
    if [ -z "$WIZ_ARGO" ]; then
      if ask_yes_no "Enable Argo tunnel for WebSocket nodes?" "y"; then WIZ_ARGO="try"; else WIZ_ARGO="no"; fi
    fi
    if [ "$WIZ_SUBSCRIBE" != "no" ] && [ -z "$WIZ_NGINX_PORT" ]; then
      local ans=""
      while true; do
        ask_line "$(tr_text enter_nginx_port) (default 8080):" ans
        ans="${ans:-8080}"
        is_port_number "$ans" && is_port_free "$ans" && { WIZ_NGINX_PORT="$ans"; break; }
        msg_warn "$(tr_text port_bad)"; note_bad_input
      done
    fi
    # v1.0.6: the block above already asked enable/disable when
    # WIZ_ARGO was empty, so only ask the tunnel type when it was
    # not already answered "no" (avoids asking twice).
    if [ "${WIZ_ARGO:-}" != "no" ]; then ask_wizard_argo; fi
  fi
  assign_ports "$WIZ_START_PORT"
  # v1.0.24 (H-15): abort before writing anything when the assigned
  # ports conflict with each other or with something already listening.
  verify_assigned_ports || exit 1
  install_singbox_binary
  make_self_signed_cert
  generate_reality_keys
  write_base_config
  # WARP outbound for hysteria2 Realm, best effort.
  if [ "$WIZ_HY2_REALM" = "yes" ]; then
    if register_warp_account; then
      # Install the staged credentials, then generate the endpoint
      # (write_base_config ran before registration, so the endpoint
      # is generated here, before check_config below).
      mv -f "${SB_HOME}/warp.env.new" "${SB_HOME}/warp.env"
      write_warp_endpoint || true
    else
      msg_warn "WARP registration failed; Hysteria2 will run without Realm."
    fi
  fi
  local idx
  for idx in "${SELECTED_IDX[@]}"; do
    write_inbound "$idx" "${PORT_FOR[$idx]}" "$WIZ_UUID" "$WIZ_NODE_NAME"
  done
  save_install_env
  if ! check_config; then
    msg_err "$(tr_text config_check_bad)"
    exit 1
  fi
  msg_ok "$(tr_text config_check_ok)"
  # Subscription + Argo.
  if [ "$WIZ_SUBSCRIBE" != "no" ] && [ -n "$WIZ_SUBSCRIBE" ]; then
    install_deps nginx
    # v1.0.24 (Batch C): dynamic mode — start the fcgiwrap worker
    # BEFORE writing the nginx location that points at it, so the
    # FastCGI location is never left dangling.
    if [ "$WIZ_SUBSCRIBE" = "dynamic" ]; then
      dynamic_fcgiwrap_start || msg_warn "$(tr_text dyn_fcgi_missing)"
      write_dynamic_render
    fi
    write_nginx_conf
  fi
  if [ "$WIZ_ARGO" != "no" ] && [ -n "$WIZ_ARGO" ]; then
    local _port_before="${WIZ_NGINX_PORT:-8080}"
    setup_argo || msg_warn "Argo setup did not complete; WebSocket nodes will use direct mode."
    # v1.0.30: a try tunnel may have picked a random nginx port;
    # the config was written above with the old port, so rewrite
    # it (start_nginx_safe below starts nginx with the new one).
    if [ "${WIZ_SUBSCRIBE:-no}" != "no" ] && [ "${WIZ_NGINX_PORT:-8080}" != "$_port_before" ]; then
      write_nginx_conf
    fi
  fi
  write_services
  install_argo_sync_timer
  sync_firewall
  if [ -n "$WIZ_HY2_HOP" ] && proto_selected 0; then
    add_hopping_nat "${PORT_FOR[0]}" "$WIZ_HY2_HOP"
    # v1.0.24 (P0-4): open the FULL hopping range in the firewall as
    # UDP — the old sampled loop (every 500th port) left 499/500 of
    # the range blocked on default-deny firewalls.
    allow_port_range "${WIZ_HY2_HOP%%:*}" "${WIZ_HY2_HOP##*:}" udp
  fi
  # Start everything.
  msg_info "$(tr_text restarting)"
  svc enable sing-box
  svc start sing-box
  if argo_should_run; then
    svc enable argo
    svc start argo
    sleep 2
    resolve_try_domain || true
    # v1.0.19: token tunnel — detect its hostname from the argo log.
    resolve_fixed_domain || true
  fi
  if [ "$WIZ_SUBSCRIBE" != "no" ] && [ -n "$WIZ_SUBSCRIBE" ]; then
    # v1.0.6: use the safe starter — a stale nginx master outside
    # systemd would make a plain `systemctl start` fail on bind.
    start_nginx_safe || true
  fi
  export_list install
  # v1.0.24 (Batch C): verify the dynamic endpoint; fall back to
  # static subscription when the probe fails.
  if [ "${WIZ_SUBSCRIBE:-no}" = "dynamic" ]; then
    if dynamic_probe; then
      msg_ok "$(tr_text dyn_probe_ok)"
    else
      dynamic_rollback_to_static
    fi
  fi
  # v1.0.24 (H-16): business-level verification of the services this
  # install just started. On failure roll back (stop the services
  # just started) and exit non-zero instead of reporting success
  # with a half-finished install. nginx is left alone: it may serve
  # other sites and was possibly only reloaded, not started, here.
  if ! verify_install_services; then
    msg_err "Install verification failed; stopping the services started by this install."
    svc stop sing-box 2>/dev/null || true
    if argo_should_run; then svc stop argo 2>/dev/null || true; fi
    exit 1
  fi
  create_shortcut
  msg_ok "$(tr_text install_done)"
}
apply_quiet_defaults() {
  # Fill every wizard answer with a safe default for non-interactive use.
  [ -n "$WIZ_PROTOCOLS" ] || WIZ_PROTOCOLS="a"
  parse_protocol_answer "$WIZ_PROTOCOLS"
  [ -n "$WIZ_START_PORT" ] || WIZ_START_PORT="$DEFAULT_START_PORT"
  [ -n "$WIZ_SERVER_ADDR" ] || { detect_public_ip; WIZ_SERVER_ADDR="$(default_server_addr)"; }
  [ -n "$WIZ_UUID" ] || WIZ_UUID="$(make_uuid)"
  [ -n "$WIZ_NODE_NAME" ] || WIZ_NODE_NAME="<J>"
  [ -n "$WIZ_FINGERPRINT" ] || WIZ_FINGERPRINT="$DEFAULT_FINGERPRINT"
  [ -n "$WIZ_CDN" ] || WIZ_CDN="$DEFAULT_CDN_HOST"
  [ -n "$WIZ_SUBSCRIBE" ] || WIZ_SUBSCRIBE="no"
  [ -n "$WIZ_ARGO" ] || WIZ_ARGO="no"
  [ -n "$WIZ_NGINX_PORT" ] || WIZ_NGINX_PORT="8080"
  QUIET_INSTALL=1
}

# ---------------------------------------------------------------------------
# 17. Manage: change config (cj -d), change protocols (cj -r)
# ---------------------------------------------------------------------------
# Custom route rules live in 08_custom_route.json as warp-ep rules,
# separate from the two base rules in 03_route.json. The menu can
# add (domain_suffix or rule_set), list and delete them by item.
# Split comma-separated input into lines: half/full-width comma,
# enumeration comma, semicolon and pipe are all separators.
custom_route_csv_lines() {
  printf '%s\n' "$1" | sed 's/[，、；;|]/,/g; s/[[:space:]]//g; s/,/\n/g; /^$/d'
}
# Merge the warp-ep domain_suffix / rule_set items into a single
# route rule (deduped), keeping the file compact.
custom_route_compact_rules() {
  local jq file tmp
  jq="$(jq_bin)"
  file="${SB_CONF_DIR}/08_custom_route.json"
  tmp="${SB_TMP}/custom_route.json"
  [ -s "$file" ] || return 0
  "$jq" '
    (.route.rules // []) as $rules |
    ($rules | map(select((.outbound // "warp-ep") == "warp-ep") | .domain_suffix // []) | add // [] | reduce .[] as $x ([]; if index($x) then . else . + [$x] end)) as $domains |
    ($rules | map(select((.outbound // "warp-ep") == "warp-ep") | .rule_set // []) | add // [] | reduce .[] as $x ([]; if index($x) then . else . + [$x] end)) as $sets |
    ($rules | map(select((.outbound // "warp-ep") != "warp-ep"))) as $others |
    .route.rules = ($others + (if (($domains | length) + ($sets | length)) > 0 then [((if ($sets | length) > 0 then {rule_set: $sets} else {} end) + (if ($domains | length) > 0 then {domain_suffix: $domains} else {} end) + {action: "route", outbound: "warp-ep"})] else [] end))
  ' "$file" > "$tmp" && mv "$tmp" "$file"
}
# Expand the custom rules to one JSON object per item, for
# numbering in the view and for index-based deletion.
custom_route_items_json() {
  local jq file
  jq="$(jq_bin)"
  file="${SB_CONF_DIR}/08_custom_route.json"
  "$jq" -c '
    [.route.rules[]?] as $rules |
    reduce range(0; ($rules | length)) as $i ([]; ($rules[$i]) as $r |
      . + [($r.rule_set[]? | {rule_index: $i, type: "rule_set", match: ., outbound: ($r.outbound // "warp-ep")})]
        + [($r.domain_suffix[]? | {rule_index: $i, type: "domain_suffix", match: ., outbound: ($r.outbound // "warp-ep")})]
        + (if (($r.rule_set? == null) and ($r.domain_suffix? == null)) then [{rule_index: $i, type: "unknown", match: "N/A", outbound: ($r.outbound // "warp-ep")}] else [] end)
    ) | .[]
  ' "$file" 2>/dev/null
}
# One-time migration: custom rules written into 03_route.json by
# older versions move to 08_custom_route.json (outbound becomes
# warp-ep, rule_set URLs become the official raw form). Called from
# write_base_config before 03_route.json is rewritten. Never fails
# the caller.
migrate_legacy_custom_routes() {
  local old="${SB_CONF_DIR}/03_route.json" custom="${SB_CONF_DIR}/08_custom_route.json"
  local jq
  jq="$(jq_bin)"
  [ -s "$old" ] || return 0
  local n
  n="$("$jq" -r '.route.rules | length' "$old" 2>/dev/null || echo 0)"
  case "$n" in ''|*[!0-9]*) return 0 ;; esac
  [ "$n" -gt 2 ] || return 0
  [ -s "$custom" ] || printf '%s' '{"route":{"rule_set":[],"rules":[]}}' > "$custom"
  "$jq" --slurpfile old "$old" '
    (.route.rules // []) as $have |
    ($old[0].route.rules[2:] // []) as $legacy |
    ($old[0].route.rule_set // []) as $legacy_rs |
    .route.rules = ($have + ($legacy | map(.outbound = "warp-ep"))) |
    .route.rule_set = ((.route.rule_set // []) + ($legacy_rs | map(.url |= (sub("^https://github.com/"; "https://raw.githubusercontent.com/") | sub("/raw/"; "/")))) | unique_by(.tag))
  ' "$custom" > "${SB_TMP}/custom_route.json" && mv "${SB_TMP}/custom_route.json" "$custom" || return 1
  custom_route_compact_rules
}
# Validate a rule_set name against the GitHub API (SagerNet first,
# MetaCubeX second). Prints the official raw download URL on
# success. Returns 1 when the name exists in neither source,
# 2 when the API could not be reached at all — callers must refuse
# to write on 2 (fail safe, never silently skip validation).
check_rule_set_exists() {
  local name="$1" srs="${1}.srs"
  local cache_dir="${SB_TMP}/ruleset_cache"
  mkdir -p "$cache_dir" 2>/dev/null || true
  local sag_cache="$cache_dir/sagernet_tree.json"
  local meta_cache="$cache_dir/metacubex_tree.json"
  local tmp_cache="" jq
  jq="$(jq_bin)"
  local net_ok=0
  if [ ! -s "$sag_cache" ]; then
    tmp_cache="$cache_dir/sagernet_tree.json.tmp"
    if fetch_text "https://api.github.com/repos/SagerNet/sing-geosite/git/trees/rule-set?recursive=1" > "$tmp_cache" 2>/dev/null && [ -s "$tmp_cache" ]; then
      mv "$tmp_cache" "$sag_cache"
    else
      rm -f "$tmp_cache"
    fi
  fi
  if [ -s "$sag_cache" ] && "$jq" -e '.tree' "$sag_cache" >/dev/null 2>&1; then
    net_ok=1
    if "$jq" -e --arg p "$srs" '.tree[]? | select(.path == $p)' "$sag_cache" >/dev/null 2>&1; then
      printf 'https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/%s' "$srs"
      return 0
    fi
  fi
  if [ ! -s "$meta_cache" ]; then
    tmp_cache="$cache_dir/metacubex_tree.json.tmp"
    if fetch_text "https://api.github.com/repos/MetaCubeX/meta-rules-dat/git/trees/sing?recursive=1" > "$tmp_cache" 2>/dev/null && [ -s "$tmp_cache" ]; then
      mv "$tmp_cache" "$meta_cache"
    else
      rm -f "$tmp_cache"
    fi
  fi
  if [ -s "$meta_cache" ] && "$jq" -e '.tree' "$meta_cache" >/dev/null 2>&1; then
    net_ok=1
    local match
    match="$("$jq" -r --arg p "$srs" '[.tree[]? | select(.path | endswith("/" + $p) or . == $p) | .path] | first // empty' "$meta_cache" 2>/dev/null)"
    if [ -n "$match" ]; then
      printf 'https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/sing/%s' "$match"
      return 0
    fi
  fi
  # Both APIs unreachable (no usable tree data): fail safe.
  [ "$net_ok" = "1" ] && return 1
  return 2
}
# After a custom-route change: validate, hot-reload, and report the
# service state. Never proceeds silently on a check failure.
custom_route_apply() {
  if ! check_config; then
    msg_err "$(tr_text config_check_bad)"
    return 1
  fi
  svc reload sing-box 2>/dev/null || svc restart sing-box 2>/dev/null || true
  sleep 2
  if svc_is_active sing-box; then
    msg_ok "$(tr_text route_apply_ok)"
    return 0
  fi
  msg_err "$(tr_text route_apply_failed)"
  return 1
}
# Count custom-route ITEMS (each domain_suffix / rule_set entry),
# never the base rules in 03_route.json.
custom_route_count() {
  local jq file
  jq="$(jq_bin)"
  file="${SB_CONF_DIR}/08_custom_route.json"
  if [ -s "$file" ]; then
    "$jq" -r '[.route.rules[]? | ((.domain_suffix // []) | length) + ((.rule_set // []) | length)] | add // 0' "$file" 2>/dev/null || echo 0
  else
    echo 0
  fi
}
custom_route_add() {
  local jq file
  jq="$(jq_bin)"
  file="${SB_CONF_DIR}/08_custom_route.json"
  # Rule type first, as in the original (text 152).
  printf '\n'; c_green "$(tr_text rule_type_title)"
  local line
  printf -v line '  1. domain_suffix'; c_yellow "$line"
  printf -v line '  2. rule_set'; c_yellow "$line"
  local kind=""
  ask_choice kind
  case "$kind" in
    1) ;;
    2) ;;
    *) msg_info "$(tr_text no_change)"; return 0 ;;
  esac
  if [ ! -s "$file" ]; then
    printf '%s' '{"route":{"rule_set":[],"rules":[]}}' | "$jq" '.' > "$file"
  fi
  if [ "$kind" = "1" ]; then
    local input="" d
    local -a valid=()
    ask_line "$(tr_text enter_domain_suffix):" input
    [ -n "$input" ] || { msg_info "$(tr_text no_change)"; return 0; }
    local _doms=()
    mapfile -t _doms < <(custom_route_csv_lines "$input")
    for d in "${_doms[@]}"; do
      d="$(printf '%s' "$d" | tr -d ' ' | sed 's/。/./g' | tr '[:upper:]' '[:lower:]')"
      if [[ "$d" =~ ^[a-z0-9]([a-z0-9.-]*[a-z0-9])?\.[a-z]{2,}$ ]]; then
        valid+=("$d")
      else
        msg_warn "$(tr_text domain_bad_format): $d"
      fi
    done
    [ "${#valid[@]}" -eq 0 ] && { msg_warn "$(tr_text no_change)"; return 0; }
    local doms_json
    doms_json="$(printf '%s\n' "${valid[@]}" | "$jq" -R . | "$jq" -s 'reduce .[] as $x ([]; if index($x) then . else . + [$x] end)')"
    # Custom routes always use the warp-ep outbound (never direct,
    # which would be identical to `final: direct`).
    "$jq" --argjson domains "$doms_json" --arg out "warp-ep" '
      .route.rules = (.route.rules // []) |
      (.route.rules | map(select((.outbound // $out) == $out) | .domain_suffix // []) | add // []) as $old_domains |
      (.route.rules | map(select((.outbound // $out) == $out) | .rule_set // []) | add // []) as $old_sets |
      (.route.rules | map(select((.outbound // $out) != $out))) as $others |
      (($old_domains + $domains) | reduce .[] as $x ([]; if index($x) then . else . + [$x] end)) as $new_domains |
      ($old_sets | reduce .[] as $x ([]; if index($x) then . else . + [$x] end)) as $new_sets |
      .route.rules = ($others + (if (($new_domains | length) + ($new_sets | length)) > 0 then [((if ($new_sets | length) > 0 then {rule_set: $new_sets} else {} end) + (if ($new_domains | length) > 0 then {domain_suffix: $new_domains} else {} end) + {action: "route", outbound: $out})] else [] end))
    ' "$file" > "${SB_TMP}/route.json" && mv "${SB_TMP}/route.json" "$file"
  else
    c_bold "$(tr_text ruleset_common)"
    local input="" name url rc retry
    local -a valid=() urls=()
    ask_line "$(tr_text enter_ruleset):" input
    [ -n "$input" ] || { msg_info "$(tr_text no_change)"; return 0; }
    local _sets=()
    mapfile -t _sets < <(custom_route_csv_lines "$input")
    for name in "${_sets[@]}"; do
      name="$(printf '%s' "$name" | tr -d ' ' | tr '[:upper:]' '[:lower:]' | sed -E 's#^.*/##; s/\.srs$//')"
      [[ "$name" =~ ^geo(site|ip)- ]] || name="geosite-$name"
      [ -n "$name" ] && [ "$name" != "geosite-" ] || continue
      retry=3; url=""
      while [ "$retry" -gt 0 ]; do
        url="$(check_rule_set_exists "$name" 2>/dev/null)"; rc=$?
        if [ "$rc" = "0" ]; then
          valid+=("$name"); urls+=("$url")
          break
        elif [ "$rc" = "2" ]; then
          # Network failure: fail safe, write nothing.
          msg_err "$(tr_text ruleset_net_failed)"
          return 1
        else
          retry=$((retry - 1))
          if [ "$retry" -gt 0 ]; then
            printf -v line "$(tr_text ruleset_not_found)" "$name"; msg_warn "$line"
            ask_line "$(tr_text enter_ruleset):" name
            [ -n "$name" ] || break
            name="$(printf '%s' "$name" | tr -d ' ' | tr '[:upper:]' '[:lower:]' | sed -E 's#^.*/##; s/\.srs$//')"
            [[ "$name" =~ ^geo(site|ip)- ]] || name="geosite-$name"
            [ -n "$name" ] && [ "$name" != "geosite-" ] || break
          else
            printf -v line "$(tr_text ruleset_not_found)" "$name"; msg_warn "$line"
            msg_warn "$(tr_text ruleset_giveup)"
          fi
        fi
      done
    done
    [ "${#valid[@]}" -eq 0 ] && { msg_warn "$(tr_text no_change)"; return 0; }
    local i rs_name rs_url
    for i in "${!valid[@]}"; do
      rs_name="${valid[$i]}"; rs_url="${urls[$i]}"
      "$jq" --arg tag "$rs_name" --arg url "$rs_url" '
        .route.rule_set = (.route.rule_set // []) |
        .route.rule_set |= (if any(.[]; .tag == $tag) then . else . + [{"tag": $tag, "type": "remote", "format": "binary", "url": $url, "download_detour": "direct"}] end)
      ' "$file" > "${SB_TMP}/route.json" && mv "${SB_TMP}/route.json" "$file"
    done
    local names_json
    names_json="$(printf '%s\n' "${valid[@]}" | "$jq" -R . | "$jq" -s 'reduce .[] as $x ([]; if index($x) then . else . + [$x] end)')"
    "$jq" --argjson names "$names_json" --arg out "warp-ep" '
      .route.rules = (.route.rules // []) |
      (.route.rules | map(select((.outbound // $out) == $out) | .domain_suffix // []) | add // []) as $old_domains |
      (.route.rules | map(select((.outbound // $out) == $out) | .rule_set // []) | add // []) as $old_sets |
      (.route.rules | map(select((.outbound // $out) != $out))) as $others |
      ($old_domains | reduce .[] as $x ([]; if index($x) then . else . + [$x] end)) as $new_domains |
      (($old_sets + $names) | reduce .[] as $x ([]; if index($x) then . else . + [$x] end)) as $new_sets |
      .route.rules = ($others + (if (($new_domains | length) + ($new_sets | length)) > 0 then [((if ($new_sets | length) > 0 then {rule_set: $new_sets} else {} end) + (if ($new_domains | length) > 0 then {domain_suffix: $new_domains} else {} end) + {action: "route", outbound: $out})] else [] end))
    ' "$file" > "${SB_TMP}/route.json" && mv "${SB_TMP}/route.json" "$file"
  fi
  custom_route_compact_rules
  msg_ok "$(tr_text rule_added)"
  custom_route_apply
}
custom_route_view() {
  local jq file
  jq="$(jq_bin)"
  file="${SB_CONF_DIR}/08_custom_route.json"
  if [ ! -s "$file" ]; then msg_info "$(tr_text no_rules)"; return 1; fi
  local items=()
  mapfile -t items < <(custom_route_items_json)
  if [ "${#items[@]}" -eq 0 ]; then msg_info "$(tr_text no_rules)"; return 1; fi
  printf '\n'; c_bold "$(tr_text custom_route_label)"
  printf '  %-4s %-16s %s\n' "#" "Type" "Match"
  printf '  %-4s %-16s %s\n' "---" "---------------" "---------------------------------------"
  local idx=0 item type match
  for item in "${items[@]}"; do
    idx=$((idx + 1))
    type="$("$jq" -r '.type' <<< "$item")"
    match="$("$jq" -r '.match' <<< "$item")"
    printf '  %-4s %-16s %s\n' "$idx" "$type" "$match"
  done
  printf '\n'
  return 0
}
custom_route_delete() {
  local jq file
  jq="$(jq_bin)"
  file="${SB_CONF_DIR}/08_custom_route.json"
  custom_route_view || return 0
  [ "$(custom_route_count)" = "0" ] && { msg_info "$(tr_text no_change)"; return 0; }
  local items=()
  mapfile -t items < <(custom_route_items_json)
  [ "${#items[@]}" -eq 0 ] && { msg_info "$(tr_text no_change)"; return 0; }
  local n=""
  ask_prompt "$(tr_text enter_rule_delete)" n
  [ -n "$n" ] || { msg_info "$(tr_text no_change)"; return 0; }
  local _nums=()
  mapfile -t _nums < <(custom_route_csv_lines "$n")
  local del_items=() num
  for num in "${_nums[@]}"; do
    num="$(printf '%s' "$num" | tr -cd '0-9')"
    if [[ "$num" =~ ^[0-9]+$ ]] && [ "$num" -ge 1 ] && [ "$num" -le "${#items[@]}" ]; then
      del_items+=("${items[$((num - 1))]}")
    fi
  done
  [ "${#del_items[@]}" -eq 0 ] && { msg_info "$(tr_text no_change)"; return 0; }
  local del_json tmp
  del_json="$(printf '%s\n' "${del_items[@]}" | "$jq" -s 'unique_by(.rule_index, .type, .match)')"
  tmp="${SB_TMP}/route.json"
  # Only the selected array elements are removed; a rule is dropped
  # once its arrays are empty (compact below rebuilds the file).
  "$jq" --argjson del "$del_json" '
    .route.rules |= (
      [.[]?] as $rules |
      reduce range(0; ($rules | length)) as $idx ([]; ($rules[$idx]) as $rule |
        ($del | map(select(.rule_index == $idx and .type == "domain_suffix") | .match)) as $remove_domains |
        ($del | map(select(.rule_index == $idx and .type == "rule_set") | .match)) as $remove_sets |
        ($rule
          | if .domain_suffix? != null then .domain_suffix = ([.domain_suffix[]? as $v | select(($remove_domains | index($v)) | not) | $v]) else . end
          | if .rule_set? != null then .rule_set = ([.rule_set[]? as $v | select(($remove_sets | index($v)) | not) | $v]) else . end
          | if ((.domain_suffix // []) | length) == 0 then del(.domain_suffix) else . end
          | if ((.rule_set // []) | length) == 0 then del(.rule_set) else . end
        ) as $new_rule |
        if (($new_rule.domain_suffix? != null) or ($new_rule.rule_set? != null)) then . + [$new_rule]
        elif ($del | any(.rule_index == $idx and .type == "unknown")) then .
        else . + [$new_rule] end
      )
    )
  ' "$file" > "$tmp" && mv "$tmp" "$file"
  custom_route_compact_rules
  # Drop rule_set definitions no longer referenced by any rule.
  "$jq" '
    (.route.rules | [.[]? | .rule_set // [] | .[]] | unique) as $used |
    .route.rule_set |= [.[]? | select(.tag as $t | $used | index($t) | not | not)]
  ' "$file" > "$tmp" && mv "$tmp" "$file"
  # No rules left: remove the file.
  local remaining
  remaining="$("$jq" -r '.route.rules | length' "$file" 2>/dev/null || echo 0)"
  if [ "${remaining:-0}" -eq 0 ]; then
    rm -f "$file"
  fi
  msg_ok "$(tr_text rule_deleted)"
  custom_route_apply
}
custom_route_menu() {
  while true; do
    printf -v line '%s (rules: %s)' "$(tr_text custom_route_label)" "$(custom_route_count)"
    printf '\n'; c_green "$line"
    local line
    printf -v line '  1. %s' "$(tr_text add_rule)"; c_yellow "$line"
    printf -v line '  2. %s' "$(tr_text view_rules)"; c_yellow "$line"
    printf -v line '  3. %s' "$(tr_text delete_rule)"; c_yellow "$line"
    printf -v line '  0. %s' "$(tr_text back)"; c_yellow "$line"
    local ans=""
    ask_choice ans
    case "$ans" in
      1) custom_route_add ;;
      2) custom_route_view ;;
      3) custom_route_delete ;;
      0) return 0 ;;
      *) msg_info "$(tr_text no_change)"; return 0 ;;
    esac
  done
}
# Helpers for the dynamic cj -d menu and the port menus.
hy2_listen_port() {
  local f
  f="$(ls "${SB_CONF_DIR}/01_${PROTO_TAGS[0]}_inbounds.json" 2>/dev/null | head -1)"
  [ -n "$f" ] && [ -s "$f" ] && "$(jq_bin)" -r '.inbounds[0].listen_port // empty' "$f" 2>/dev/null
}
hy2_ignore_now() {
  local f
  f="$(ls "${SB_CONF_DIR}/01_${PROTO_TAGS[0]}_inbounds.json" 2>/dev/null | head -1)"
  if [ -n "$f" ] && [ -s "$f" ]; then
    "$(jq_bin)" -r '.inbounds[0].ignore_client_bandwidth // false' "$f" 2>/dev/null || echo false
  else
    printf '%s' "${WIZ_HY2_IGNORE:-false}"
  fi
}
xtls_mode_now() {
  local f
  f="$(ls "${SB_CONF_DIR}/01_${PROTO_TAGS[2]}_inbounds.json" 2>/dev/null | head -1)"
  if [ -n "$f" ] && [ -s "$f" ]; then
    local flow
    flow="$("$(jq_bin)" -r '.inbounds[0].users[0].flow // empty' "$f" 2>/dev/null)"
    [ "$flow" = "xtls-rprx-vision" ] && printf 'vision' || printf 'multiplex'
  else
    printf 'vision'
  fi
}
warp_configured() {
  [ -s "${SB_HOME}/warp-account.toml" ] || [ -s "${SB_HOME}/warp-account.json" ] || [ -s "${SB_HOME}/warp.env" ]
}
ports_display() {
  local idx out=""
  for idx in "${SELECTED_IDX[@]}"; do
    [ -n "$out" ] && out+=", "
    out+="${PORT_FOR[$idx]}"
  done
  printf '%s' "$out"
}
hy2_rewrite() {
  write_inbound 0 "${PORT_FOR[0]}" "$WIZ_UUID" "$WIZ_NODE_NAME"
}
apply_ports_post() {
  local hy2_old="$1" hy2_new="$2"
  write_nginx_conf 2>/dev/null || true
  # v1.0.9: port changes rewrite the nginx reverse-proxy locations,
  # so a running nginx must reload to pick them up.
  if [ "${WIZ_SUBSCRIBE:-no}" != "no" ]; then start_nginx_safe 2>/dev/null || true; fi
  if check_config; then
    svc reload sing-box
    sync_firewall
    msg_ok "$(tr_text ports_updated)"
  else
    msg_err "$(tr_text config_check_bad)"
    return 1
  fi
  if [ -n "$hy2_old" ] && [ -n "$hy2_new" ] && [ "$hy2_old" != "$hy2_new" ] && [ -n "$WIZ_HY2_HOP" ]; then
    remove_hopping_nat 2>/dev/null || true
    add_hopping_nat "$hy2_new" "$WIZ_HY2_HOP" 2>/dev/null || true
  fi
  export_list >/dev/null
}
# Port modification mode, as in the original (text 161): 1 = change the
# start port (protocols keep consecutive ports, default), 2 = an
# independent port per protocol. Invalid input is retried.
change_ports_menu() {
  local mode="" errors=0
  while true; do
    printf '\n'; c_green "$(tr_text port_mode_title)"
    local line
    printf -v line '  %s' "$(tr_text port_mode_start)"; c_yellow "$line"
    printf -v line '  %s' "$(tr_text port_mode_each)"; c_yellow "$line"
    ask_choice mode
    case "${mode:-1}" in
      1) change_start_port; return 0 ;;
      2) change_independent_port; return 0 ;;
      *)
        msg_warn "$(tr_text positive_int)"
        errors=$((errors + 1))
        [ "$errors" -ge 5 ] && { msg_err "$(tr_text too_many_errors)"; return 1; }
        ;;
    esac
  done
}
# Way 1: change the start port, with a preview and a confirm step.
change_start_port() {
  load_install_env
  local old_start new_start count new_end hy2_old hy2_new
  old_start="${WIZ_START_PORT:-$DEFAULT_START_PORT}"
  count="${#SELECTED_IDX[@]}"
  local new=""
  ask_line "$(tr_text enter_start_port) (default: $old_start):" new
  new="${new:-$old_start}"
  is_port_number "$new" || { msg_warn "$(tr_text port_bad)"; return 1; }
  [ "$new" = "$old_start" ] && { msg_info "$(tr_text no_change)"; return 0; }
  new_end=$((new + count - 1))
  local preview=""
  printf -v preview "$(tr_text start_port_preview)" "$old_start" "$new" "$count" "$new" "$new_end"
  printf '\n'; c_bold "$preview"
  local confirm=""
  ask_prompt "$(tr_text apply_changes)" confirm
  case "${confirm,,}" in y|yes) ;; *) msg_info "$(tr_text no_change)"; return 0 ;; esac
  hy2_old="$(hy2_listen_port)"
  assign_ports "$new"
  WIZ_START_PORT="$new"
  save_install_env
  local idx
  for idx in "${SELECTED_IDX[@]}"; do write_inbound "$idx" "${PORT_FOR[$idx]}" "$WIZ_UUID" "$WIZ_NODE_NAME"; done
  hy2_new="$(hy2_listen_port)"
  apply_ports_post "$hy2_old" "$hy2_new"
}
# Way 2: pick installed protocols by letter (a = all, Enter = skip),
# ask a new port for each, preview, confirm, then apply.
change_independent_port() {
  load_install_env
  c_green "$(tr_text installed_protocols_list)"
  local idx
  local line
  for idx in "${SELECTED_IDX[@]}"; do printf -v line "$(tr_text proto_port_line)" "${PROTO_NAMES[$idx]}" "${PORT_FOR[$idx]}"; c_yellow "$line"; done
  show_protocol_picker
  local ans=""
  ask_choice ans
  [ -n "$ans" ] || { msg_info "$(tr_text no_change)"; return 0; }
  local old_sel=("${SELECTED_IDX[@]}")
  parse_protocol_answer "$ans" || { msg_info "$(tr_text no_change)"; return 0; }
  local chosen=() c ok
  for c in "${SELECTED_IDX[@]}"; do
    ok=0
    for idx in "${old_sel[@]}"; do [ "$c" = "$idx" ] && ok=1; done
    [ "$ok" = "1" ] && chosen+=("$c")
  done
  SELECTED_IDX=("${old_sel[@]}")
  [ "${#chosen[@]}" -gt 0 ] || { msg_info "$(tr_text no_change)"; return 0; }
  local -a new_ports=()
  local i port
  for i in "${!chosen[@]}"; do
    idx="${chosen[$i]}"
    port=""
    local pprompt=""
    printf -v pprompt "$(tr_text port_for_prompt)" "${PROTO_NAMES[$idx]}" "${PORT_FOR[$idx]}"
    ask_line "$pprompt" port
    if [ -z "$port" ]; then new_ports[$i]="${PORT_FOR[$idx]}"; continue; fi
    if is_port_number "$port" && is_port_free "$port"; then new_ports[$i]="$port"; else msg_warn "$(tr_text port_bad)"; new_ports[$i]="${PORT_FOR[$idx]}"; fi
  done
  printf '\n'; c_green "$(tr_text port_changes_title)"
  for i in "${!chosen[@]}"; do
    idx="${chosen[$i]}"
    printf -v line '  %s: %s -> %s' "${PROTO_NAMES[$idx]}" "${PORT_FOR[$idx]}" "${new_ports[$i]}"; c_yellow "$line"
  done
  local confirm=""
  ask_prompt "$(tr_text apply_changes)" confirm
  case "${confirm,,}" in y|yes) ;; *) msg_info "$(tr_text no_change)"; return 0 ;; esac
  local hy2_old hy2_new
  hy2_old="$(hy2_listen_port)"
  for i in "${!chosen[@]}"; do
    idx="${chosen[$i]}"
    PORT_FOR[$idx]="${new_ports[$i]}"
    write_inbound "$idx" "${new_ports[$i]}" "$WIZ_UUID" "$WIZ_NODE_NAME"
  done
  save_install_env
  hy2_new="$(hy2_listen_port)"
  apply_ports_post "$hy2_old" "$hy2_new"
}
# Change the WARP account (original submenu, text 175): register a new
# free account, or enter the account info manually.
warp_account_menu() {
  while true; do
    printf '\n'; c_green "$(tr_text warp_account_title)"
    local line
    printf -v line '  %s' "$(tr_text warp_register_new)"; c_yellow "$line"
    printf -v line '  %s' "$(tr_text warp_enter_manual)"; c_yellow "$line"
    printf -v line '  0. %s' "$(tr_text back)"; c_yellow "$line"
    local ans=""
    ask_choice ans
    case "$ans" in
      1)
        if register_warp_account; then warp_account_apply_staged; else msg_warn "$(tr_text warp_register_failed)"; fi
        ;;
      2) warp_account_manual ;;
      0) return 0 ;;
      *) msg_info "$(tr_text no_change)" ;;
    esac
  done
}
warp_account_manual() {
  local addr="" key="" reserved="" r1 r2 r3 tries=0
  while true; do
    ask_line "$(tr_text warp_ipv6):" addr
    [[ "$addr" == *:* ]] && break
    msg_warn "$(tr_text domain_bad)"
  done
  # v1.0.24 (Batch C, H-22): the private key must be a 43-char
  # base64url key (or the equivalent 44-char padded form, as printed
  # by wgcf). Bounded retries, then give up without writing anything.
  # The stored form is normalized to standard base64 by
  # warp_normalize_key: sing-box rejects unpadded / URL-safe keys.
  while true; do
    ask_line "$(tr_text warp_privkey):" key
    if [[ "$key" =~ ^[A-Za-z0-9_-]{43}$ ]] || [[ "$key" =~ ^[A-Za-z0-9+/_-]{43}=$ ]]; then
      key="$(warp_normalize_key "$key")"
      break
    fi
    tries=$((tries + 1))
    msg_warn "$(tr_text warp_privkey_bad)"
    [ "$tries" -ge 5 ] && { msg_warn "$(tr_text too_many_errors)"; return 1; }
  done
  while true; do
    ask_line "$(tr_text warp_reserved):" reserved
    if [[ "$reserved" =~ ^([0-9]+),([0-9]+),([0-9]+)$ ]]; then
      r1="${BASH_REMATCH[1]}"; r2="${BASH_REMATCH[2]}"; r3="${BASH_REMATCH[3]}"
      break
    fi
    msg_warn "$(tr_text warp_reserved_bad)"
  done
  printf '%s\n' "$key" > "${SB_HOME}/warp-private.key"
  # Backup -> replace credentials -> check -> SIGHUP hot-reload ->
  # verify -> roll back on failure (shared with the register path).
  warp_account_apply "$addr" "$key" "$r1,$r2,$r3"
}
# Hysteria2 helpers used by the dynamic cj -d menu.
hy2_bandwidth_change() {
  local up="" down=""
  while true; do
    ask_line "$(tr_text enter_hy2_up):" up
    [[ "$up" =~ ^[1-9][0-9]*$ ]] && break
    msg_warn "$(tr_text positive_int)"
  done
  while true; do
    ask_line "$(tr_text enter_hy2_down):" down
    [[ "$down" =~ ^[1-9][0-9]*$ ]] && break
    msg_warn "$(tr_text positive_int)"
  done
  WIZ_HY2_UP="$up"; WIZ_HY2_DOWN="$down"
  save_install_env; hy2_rewrite
  check_config && svc reload sing-box
  export_list >/dev/null
  msg_ok "$(tr_text config_saved)"
}
hy2_realm_toggle() {
  if [ "${WIZ_HY2_REALM:-no}" = "yes" ]; then
    WIZ_HY2_REALM="no"; save_install_env
    # v1.0.24 (Batch C): disabling Realm must really remove the
    # realm block — write_inbound regenerates the file without it.
    hy2_rewrite
    check_config && svc reload sing-box
    export_list >/dev/null
    return 0
  fi
  # Enabling Realm while port hopping is on disables hopping (original).
  if [ -n "$WIZ_HY2_HOP" ]; then
    local confirm=""
    ask_prompt "$(tr_text hop_realm_confirm)" confirm
    case "${confirm,,}" in y|yes) ;; *) msg_info "$(tr_text no_change)"; return 0 ;; esac
    remove_hopping_nat 2>/dev/null || true
    WIZ_HY2_HOP=""
  fi
  WIZ_HY2_REALM="yes"
  save_install_env
  # v1.0.24 (Batch C): write_inbound now really writes the realm
  # block when Realm is enabled (it used to only flip the flag).
  hy2_rewrite
  check_config && svc reload sing-box
  export_list >/dev/null
}
hy2_hopping_change() {
  # Enabling hopping while Realm is on disables Realm (original).
  if [ "${WIZ_HY2_REALM:-no}" = "yes" ]; then
    local confirm=""
    ask_prompt "$(tr_text realm_hop_confirm)" confirm
    case "${confirm,,}" in y|yes) ;; *) msg_info "$(tr_text no_change)"; return 0 ;; esac
    WIZ_HY2_REALM="no"
  fi
  printf '\n'; c_bold "$(tr_text hop_explain)"
  local ans="" errors=0
  while true; do
    ask_line "$(tr_text enter_hop_disable):" ans
    ans="${ans//-/:}"
    if [ -z "$ans" ] || [[ "${ans,,}" =~ ^(n|no)$ ]]; then
      remove_hopping_nat 2>/dev/null || true
      WIZ_HY2_HOP=""
      save_install_env
      # v1.0.24 (H-17/H-18): disabling hopping rebuilds the firewall
      # without the hopping range (remove_hopping_nat already drops
      # the recorded range rules; sync rebuilds the rest).
      sync_firewall
      export_list >/dev/null
      return 0
    fi
    if [[ "$ans" =~ ^([0-9]{4,5}):([0-9]{4,5})$ ]] && [ "${BASH_REMATCH[1]}" -lt "${BASH_REMATCH[2]}" ] && [ "${BASH_REMATCH[1]}" -ge "$HOP_MIN" ] && [ "${BASH_REMATCH[2]}" -le "$HOP_MAX" ]; then
      remove_hopping_nat 2>/dev/null || true
      WIZ_HY2_HOP="$ans"
      save_install_env
      add_hopping_nat "$(hy2_listen_port)" "$ans" 2>/dev/null || true
      # v1.0.24 (H-18/P0-4): a range change must also update the
      # firewall — sync_firewall purges the old range rules and
      # opens the FULL new range.
      sync_firewall
      export_list >/dev/null
      return 0
    fi
    msg_warn "$(tr_text positive_int)"
    errors=$((errors + 1))
    [ "$errors" -ge 5 ] && { msg_err "$(tr_text too_many_errors)"; return 1; }
  done
}
xtls_mux_toggle() {
  local f
  f="$(ls "${SB_CONF_DIR}/01_${PROTO_TAGS[2]}_inbounds.json" 2>/dev/null | head -1)"
  [ -n "$f" ] && [ -s "$f" ] || { msg_err "$(tr_text not_installed)"; return 1; }
  local jq
  jq="$(jq_bin)"
  # v1.0.24: refresh the brutal flag so the toggle writes the same
  # multiplex shape write_inbound does, and update enabled, padding
  # AND brutal together in both directions (no padding residue).
  check_brutal
  if [ "$(xtls_mode_now)" = "vision" ]; then
    "$jq" --argjson brutal_enabled "${IS_BRUTAL:-false}" \
      '.inbounds[0].users[0].flow = "" | .inbounds[0].multiplex = ({enabled: true, padding: true} + (if $brutal_enabled then {brutal: {enabled: true, up_mbps: 1000, down_mbps: 1000}} else {} end))' "$f" > "${SB_TMP}/xtls.json" && mv "${SB_TMP}/xtls.json" "$f"
  else
    "$jq" --argjson brutal_enabled "${IS_BRUTAL:-false}" \
      '.inbounds[0].users[0].flow = "xtls-rprx-vision" | .inbounds[0].multiplex = ({enabled: false, padding: false} + (if $brutal_enabled then {brutal: {enabled: false, up_mbps: 1000, down_mbps: 1000}} else {} end))' "$f" > "${SB_TMP}/xtls.json" && mv "${SB_TMP}/xtls.json" "$f"
  fi
  if check_config; then svc reload sing-box; else msg_err "$(tr_text config_check_bad)"; return 1; fi
  export_list >/dev/null
}
change_bind_interface() {
  local -a ifaces=()
  if command -v ip >/dev/null 2>&1; then
    while read -r _ iface; do
      iface="${iface%%:*}"; iface="${iface%%@*}"
      [ "$iface" != "lo" ] && [ -n "$iface" ] && ifaces+=("$iface")
    done < <(ip -o link show up 2>/dev/null)
  fi
  if [ "${#ifaces[@]}" -eq 0 ]; then
    local i
    for i in /sys/class/net/*; do i="${i##*/}"; [ "$i" != "lo" ] && ifaces+=("$i"); done
  fi
  c_green "$(tr_text net_ifaces)"
  local i
  local line
  for i in "${!ifaces[@]}"; do printf -v line '  %s. %s' "$((i + 1))" "${ifaces[$i]}"; c_yellow "$line"; done
  local ans=""
  ask_choice ans
  if [ -z "$ans" ]; then
    WIZ_BIND_IFACE=""; save_install_env
  elif [[ "$ans" =~ ^[0-9]+$ ]] && [ "$ans" -ge 1 ] && [ "$ans" -le "${#ifaces[@]}" ]; then
    WIZ_BIND_IFACE="${ifaces[$((ans - 1))]}"; save_install_env
  else
    WIZ_BIND_IFACE="$ans"; save_install_env
  fi
  local jq
  jq="$(jq_bin)"
  if [ -s "${SB_CONF_DIR}/02_outbounds.json" ]; then
    if [ -n "$WIZ_BIND_IFACE" ]; then
      "$jq" --arg iface "$WIZ_BIND_IFACE" '.outbounds |= map(if .type == "direct" then . + {bind_interface: $iface} else . end)' "${SB_CONF_DIR}/02_outbounds.json" > "${SB_TMP}/out.json" && mv "${SB_TMP}/out.json" "${SB_CONF_DIR}/02_outbounds.json"
    else
      "$jq" '.outbounds |= map(del(.bind_interface))' "${SB_CONF_DIR}/02_outbounds.json" > "${SB_TMP}/out.json" && mv "${SB_TMP}/out.json" "${SB_CONF_DIR}/02_outbounds.json"
    fi
  fi
  check_config && svc reload sing-box
}
# Suffix " (current: X)" / "（当前：X）" for the menu-5
# labels (v1.0.15). The format comes from our own message table.
current_suffix() {
  local fmt
  fmt="$(tr_text current_value)"
  # shellcheck disable=SC2059
  printf "$fmt" "$1"
}
# The `cj -d` menu, as in the original: a dynamic list, in the original
# order, showing only the items that apply to this install, each with
# its current value. One change per visit; an invalid choice prints
# "No change was made." and returns to the main menu.
change_config_menu() {
  load_install_env || { msg_err "$(tr_text not_installed)"; return 1; }
  # v1.0.49: if the exit flag has never been set, detect and
  # save it before showing the menu (and refresh the exported
  # subscriptions), so the label shows the real flag instead of
  # a pending state. No-op once a flag or "off" is saved.
  if [ -z "${WIZ_EXIT_FLAG:-}" ] && ensure_exit_flag 8; then
    export_list >/dev/null
    load_install_env || true
  fi
  local -a keys=() labels=()
  local has_ws=0 has_reality=0
  if proto_selected 7 || proto_selected 8 || proto_selected 9 || proto_selected 12; then has_ws=1; fi
  if proto_selected 1 || proto_selected 2 || proto_selected 12 || proto_selected 14 || proto_selected 16 || proto_selected 17 || proto_selected 18; then has_reality=1; fi
  if [ "$has_ws" = "1" ]; then keys+=(cdn); labels+=("$(tr_text cdn_label)$(current_suffix "${WIZ_CDN}")"); fi
  if [ "$has_reality" = "1" ]; then keys+=(sni); labels+=("$(tr_text sni_label)$(current_suffix "${WIZ_SNI:-$DEFAULT_TLS_HOST}")"); fi
  keys+=(ports); labels+=("$(tr_text ports_label)$(current_suffix "$(ports_display)")")
  keys+=(name); labels+=("$(tr_text node_name_label)$(current_suffix "${WIZ_NODE_NAME}")")
  keys+=(servername); labels+=("$(tr_text server_name_label)$(current_suffix "${WIZ_SERVER_NAME}")")
  local exit_flag_disp="$WIZ_EXIT_FLAG"
  case "$WIZ_EXIT_FLAG" in
    "") exit_flag_disp="$(tr_text exit_flag_value_auto)" ;;
    off) exit_flag_disp="$(tr_text exit_flag_value_off)" ;;
    *)
      # Terminals without flag-emoji fonts show tofu boxes;
      # the country code next to the flag stays readable.
      local exit_flag_code=""
      exit_flag_code="$(flag_to_country_code "$WIZ_EXIT_FLAG" || true)"
      [ -n "$exit_flag_code" ] && exit_flag_disp="$WIZ_EXIT_FLAG ($exit_flag_code)"
      ;;
  esac
  keys+=(exitflag); labels+=("$(tr_text exit_flag_label)$(current_suffix "$exit_flag_disp")")
  keys+=(uuid); labels+=("$(tr_text uuid_label)$(current_suffix "${WIZ_UUID}")")
  keys+=(serverip); labels+=("$(tr_text server_label)$(current_suffix "${WIZ_SERVER_ADDR}")")
  keys+=(fingerprint); labels+=("$(tr_text fp_label)$(current_suffix "${WIZ_FINGERPRINT:-chrome}")")
  keys+=(bindinterface); labels+=("$(tr_text bind_label)$(current_suffix "${WIZ_BIND_IFACE:-default}")")
  if [ "${WIZ_SUBSCRIBE:-no}" = "no" ]; then keys+=(subscribe); labels+=("$(tr_text sub_enable)"); else keys+=(subscribe); labels+=("$(tr_text sub_disable)"); fi
  if [ "${WIZ_SUBSCRIBE:-no}" != "no" ]; then
    if [ "$WIZ_SUBSCRIBE" = "dynamic" ]; then keys+=(dynamic_subscribe); labels+=("$(tr_text dyn_disable)"); else keys+=(dynamic_subscribe); labels+=("$(tr_text dyn_enable)"); fi
  fi
  if proto_selected 0; then
    if [ "$(hy2_ignore_now)" = "true" ]; then keys+=(hy2cc); labels+=("$(tr_text hy2_cc_bbr)"); else keys+=(hy2cc); labels+=("$(tr_text hy2_cc_declared)"); fi
    if [ "$(hy2_ignore_now)" != "true" ]; then local bw_cur=""; printf -v bw_cur "$(tr_text hy2_bw_current)" "${WIZ_HY2_UP:-200}" "${WIZ_HY2_DOWN:-1000}"; keys+=(hy2bw); labels+=("$(tr_text hy2_bw_label)$(current_suffix "$bw_cur")"); fi
    if [ "${WIZ_HY2_REALM:-no}" = "yes" ]; then keys+=(hy2realm); labels+=("$(tr_text realm_close)"); else keys+=(hy2realm); labels+=("$(tr_text realm_open)"); fi
    keys+=(hy2hopping); labels+=("$(tr_text hy2_hop_label)$(current_suffix "${WIZ_HY2_HOP:-$(tr_text hy2_hop_disabled)}")$(tr_text leave_blank_disable)")
  fi
  if proto_selected 2; then
    if [ "$(xtls_mode_now)" = "multiplex" ]; then keys+=(xtlsmux); labels+=("$(tr_text xtls_to_vision)"); else keys+=(xtlsmux); labels+=("$(tr_text xtls_to_mux)"); fi
  fi
  if warp_configured; then
    keys+=(customroute); labels+=("$(tr_text custom_route_label)  (rules: $(custom_route_count))")
    keys+=(warpaccount); labels+=("$(tr_text warp_change)")
  fi
  [ "${#keys[@]}" -eq 0 ] && { msg_err "$(tr_text not_installed)"; return 1; }
  printf '\n'; c_green "$(tr_text change_what)"
  local i line
  for i in "${!keys[@]}"; do printf -v line ' %2d. %s' "$((i + 1))" "${labels[$i]}"; c_yellow "$line"; done
  printf '
'
  local ans=""
  ask_choice ans
  if ! [[ "$ans" =~ ^[0-9]+$ ]] || [ "$ans" -lt 1 ] || [ "$ans" -gt "${#keys[@]}" ]; then
    msg_info "$(tr_text no_change)"
    return 0
  fi
  local key="${keys[$((ans - 1))]}"
  case "$key" in
    cdn) local old_cdn="$WIZ_CDN"; WIZ_CDN=""; ask_wizard_cdn "$old_cdn"; save_install_env; export_list >/dev/null ;;
    sni)
      local sni=""
      ask_line "SNI$(current_suffix "${WIZ_SNI:-$DEFAULT_TLS_HOST}"):" sni
      [ -n "$sni" ] && WIZ_SNI="$sni"
      save_install_env
      local idx
      for idx in 1 2 12 14 16 17 18; do proto_selected "$idx" && write_inbound "$idx" "${PORT_FOR[$idx]}" "$WIZ_UUID" "$WIZ_NODE_NAME"; done
      check_config && svc reload sing-box
      export_list >/dev/null
      ;;
    ports) change_ports_menu ;;
    name)
      local new_name=""
      ask_line "$(tr_text enter_node_name):" new_name
      apply_node_name_input "$new_name" "<J>"
      save_install_env; export_list >/dev/null
      ;;
    servername)
      # v1.0.43: server name for the subscription profile ("#DD" /
      # "#CC-客户名" in the subscription URLs). Empty input keeps
      # the current value; whitespace-only clears it (no fragment);
      # anything over 20 chars, or containing '#', '?', '/', '|',
      # spaces or control chars is rejected with a warning and no
      # change. No wizard prompt and no CLI flag for this setting.
      local new_server=""
      ask_line "$(tr_text enter_server_name):" new_server
      if [ -z "$new_server" ]; then
        : # Enter: keep current, no change
      elif [ -z "${new_server//[[:space:]]/}" ]; then
        WIZ_SERVER_NAME=""
        save_install_env; export_list >/dev/null
      else
        # v1.0.43: trim first, then the same validation as the
        # install wizard (shared valid_server_name).
        new_server="$(trim_server_name "$new_server")"
        if valid_server_name "$new_server"; then
          WIZ_SERVER_NAME="$new_server"
          save_install_env; export_list >/dev/null
        else
          msg_warn "$(tr_text server_name_bad)"
        fi
      fi
      ;;
    exitflag)
      # v1.0.47: exit-country flag prefixed to CF node names on
      # export (see exit_flag_for). v1.0.49: fully automatic by
      # default — the flag is detected from the exit IP and saved
      # without asking (ensure_exit_flag on export / menu open);
      # this item is only the correction path. Type a country
      # code or name to override a wrong detection (manual always
      # wins and is never overwritten), "auto" re-detects and saves at once,
      # "off" or whitespace-only disables the prefix for good,
      # Enter keeps the current value. Re-exporting is enough:
      # node names live only in the exported links and
      # subscription files, no inbound or service changes.
      local new_flag=""
      ask_line "$(tr_text enter_exit_flag):" new_flag
      if [ -z "$new_flag" ]; then
        : # Enter: keep current, no change
      elif [ -z "${new_flag//[[:space:]]/}" ] || [ "$(printf '%s' "$(trim_server_name "$new_flag")" | tr '[:upper:]' '[:lower:]')" = "off" ]; then
        WIZ_EXIT_FLAG="off"
        save_install_env; export_list >/dev/null
      elif [ "$(printf '%s' "$(trim_server_name "$new_flag")" | tr '[:upper:]' '[:lower:]')" = "auto" ]; then
        msg_info "$(tr_text exit_flag_detecting)"
        if detect_exit_flag 8; then
          local detected_line=""
          printf -v detected_line "$(tr_text exit_flag_detected)" "${DETECTED_EXIT_IP:-?}" "$DETECTED_EXIT_CODE" "$DETECTED_EXIT_FLAG"
          msg_info "$detected_line"
          WIZ_EXIT_FLAG="$DETECTED_EXIT_FLAG"
          save_install_env; export_list >/dev/null
          msg_ok "$(tr_text config_saved)"
        else
          msg_warn "$(tr_text exit_flag_detect_failed)"
        fi
      else
        # v1.0.50: correction by country code (GB) or Chinese
        # country name （英国）, converted to the flag here —
        # nobody should have to find a flag emoji to paste, and
        # many terminals render flags as tofu boxes anyway. A
        # pasted flag emoji is still accepted.
        new_flag="$(trim_server_name "$new_flag")"
        local flag_code=""
        if [[ "$new_flag" =~ ^[A-Za-z]{2}$ ]]; then
          flag_code="$(printf '%s' "$new_flag" | tr '[:lower:]' '[:upper:]')"
        else
          flag_code="$(country_code_for_name "$new_flag" || true)"
        fi
        if [ -n "$flag_code" ]; then
          WIZ_EXIT_FLAG="$(flag_from_country_code "$flag_code")"
          save_install_env; export_list >/dev/null
          local saved_line=""
          printf -v saved_line "$(tr_text exit_flag_saved_code)" "$flag_code"
          msg_ok "$saved_line"
        elif valid_exit_flag "$new_flag"; then
          WIZ_EXIT_FLAG="$new_flag"
          save_install_env; export_list >/dev/null
        else
          msg_warn "$(tr_text exit_flag_bad)"
        fi
      fi
      ;;
    uuid)
      local u=""
      ask_line "$(tr_text enter_uuid):" u
      if is_valid_uuid "$u"; then
        WIZ_UUID="$u"; save_install_env
        local idx
        for idx in "${SELECTED_IDX[@]}"; do write_inbound "$idx" "${PORT_FOR[$idx]}" "$WIZ_UUID" "$WIZ_NODE_NAME"; done
        check_config && svc reload sing-box && msg_ok "$(tr_text config_saved)"
      else msg_warn "$(tr_text uuid_bad)"; fi
      ;;
    serverip) WIZ_SERVER_ADDR=""; ask_wizard_server; save_install_env; export_list >/dev/null ;;
    fingerprint) WIZ_FINGERPRINT=""; ask_wizard_fingerprint; save_install_env; export_list >/dev/null ;;
    bindinterface) change_bind_interface ;;
    subscribe)
      # v1.0.9: write the config BEFORE starting nginx, and use the
      # safe starter so a running nginx actually reloads it. The
      # old order (start first, write after, never reload) left a
      # running nginx serving the old config with no /sub.
      # v1.0.24 (Batch C): turning the subscription off must also
      # stop the fcgiwrap worker (no orphan worker) and drop the
      # dynamic directory.
      local prev_sub="$WIZ_SUBSCRIBE"
      if [ "$WIZ_SUBSCRIBE" = "no" ]; then WIZ_SUBSCRIBE="yes"; else WIZ_SUBSCRIBE="no"; fi
      save_install_env
      if [ "$WIZ_SUBSCRIBE" = "no" ] && [ "$prev_sub" = "dynamic" ]; then
        dynamic_cleanup
      fi
      if [ "$WIZ_SUBSCRIBE" = "yes" ]; then
        write_nginx_conf; start_nginx_safe || true
      elif has_cf_protocol; then
        # CF inbounds still need the nginx reverse-proxy locations,
        # so keep the config; only stop nginx, as before.
        write_nginx_conf; svc stop nginx
      else
        # v1.0.24 (P0-11): no CF location needs this config any more.
        # Delete it, or a later nginx start would reload the stale
        # /sub and resurrect the closed subscription.
        rm -f /etc/nginx/conf.d/sing-box-sub.conf
        svc stop nginx
      fi
      ;;
    dynamic_subscribe)
      if [ "$WIZ_SUBSCRIBE" = "dynamic" ]; then
        # Switch back to static: stop the worker and delete the
        # dynamic directory (render.sh + startup script + meta).
        WIZ_SUBSCRIBE="yes"
        save_install_env
        dynamic_cleanup
        write_nginx_conf
        svc reload nginx 2>/dev/null || start_nginx_safe 2>/dev/null || true
        msg_info "$(tr_text dynamic_off)"
      else
        # Enable dynamic: worker FIRST (before the nginx location
        # that points at it), then render + meta, then nginx, then
        # probe; any failure rolls back to static.
        WIZ_SUBSCRIBE="dynamic"
        save_install_env
        if ! dynamic_fcgiwrap_start; then
          msg_warn "$(tr_text dyn_fcgi_missing)"
          dynamic_rollback_to_static
        elif ! write_dynamic_render; then
          msg_warn "$(tr_text dyn_fcgi_missing)"
          dynamic_rollback_to_static
        else
          write_nginx_conf
          svc reload nginx 2>/dev/null || start_nginx_safe 2>/dev/null || true
          sleep 1
          if dynamic_probe; then
            msg_ok "$(tr_text dyn_probe_ok)"
          else
            dynamic_rollback_to_static
          fi
        fi
      fi
      ;;
    hy2cc)
      if [ "$(hy2_ignore_now)" = "true" ]; then WIZ_HY2_IGNORE="false"; else WIZ_HY2_IGNORE="true"; fi
      save_install_env; hy2_rewrite
      check_config && svc reload sing-box
      export_list >/dev/null
      ;;
    hy2bw) hy2_bandwidth_change ;;
    hy2realm) hy2_realm_toggle ;;
    hy2hopping) hy2_hopping_change ;;
    xtlsmux) xtls_mux_toggle ;;
    customroute) custom_route_menu ;;
    warpaccount) warp_account_menu ;;
  esac
  return 0
}
# Parse a per-list letter answer (e.g. "b d" or "bcd") into
# 0-based positions within a list of at most 19 items. Letters are
# per-list (a = first item of that list), NOT the global picker
# (where a = all). Result in PARSED_POS.
parse_list_letters() {
  local raw="$1" max="$2" letters=(a b c d e f g h i j k l m n o p q r s t)
  local token ch pos seen=""
  PARSED_POS=()
  raw="${raw,,}"
  raw="${raw//,/ }"
  for token in $raw; do
    local i
    for ((i = 0; i < ${#token}; i++)); do
      ch="${token:$i:1}"
      for pos in "${!letters[@]}"; do [ "${letters[$pos]}" = "$ch" ] && [ "$pos" -lt "$max" ] && case " $seen " in *" $pos "*) ;; *) PARSED_POS+=("$pos"); seen="$seen $pos";; esac; done
    done
  done
}

# Wait for a temporary (try) tunnel to get its public domain, polling
# resolve_try_domain() for up to ~30s. Prints the domain on stdout.
wait_try_domain() {
  local i domain=""
  for i in $(seq 1 15); do
    domain="$(resolve_try_domain || true)"
    [ -n "$domain" ] && { printf '%s' "$domain"; return 0; }
    sleep 2
  done
  return 1
}
# v1.0.6: after protocols are added in menu 8, CF protocols need an
# Argo tunnel to be reachable (their inbounds listen on 127.0.0.1
# behind nginx; without a tunnel the CF node links never connect,
# while direct nodes work fine). Ask which tunnel to use, start it,
# resolve the temporary domain and match it to the CF node links
# (build_link_for / clash_proxy_for use WIZ_ARGO_DOMAIN on 443 when
# an Argo tunnel is up). Reuses setup_argo / resolve_try_domain.
prompt_argo_for_cf() {
  has_cf_protocol || return 0
  # Already configured and running: refresh the try domain (it
  # changes on every tunnel restart) and do not ask again.
  if { [ "${WIZ_ARGO:-no}" = "try" ] || [ "${WIZ_ARGO:-no}" = "token" ]; } && svc_is_active argo; then
    if [ "${WIZ_ARGO}" = "try" ]; then
      local d=""; d="$(wait_try_domain || true)"
      if [ -n "$d" ] && [ "$d" != "${WIZ_ARGO_DOMAIN:-}" ]; then WIZ_ARGO_DOMAIN="$d"; save_install_env; fi
    elif [ "${WIZ_ARGO}" = "token" ] && [ -z "${WIZ_ARGO_DOMAIN:-}" ]; then
      # v1.0.19: fixed tunnel running but no domain stored yet.
      resolve_fixed_domain >/dev/null || true
      save_install_env
    fi
    return 0
  fi
  # Configured but stopped: restart it instead of asking again.
  if [ "${WIZ_ARGO:-no}" = "try" ] || [ "${WIZ_ARGO:-no}" = "token" ]; then
    write_services; setup_argo || { msg_warn "$(tr_text argo_start_failed)"; return 1; }
    svc enable argo; svc start argo; sleep 2
    if ! svc_is_active argo; then sleep 2; svc start argo; sleep 2; fi
    if svc_is_active argo; then
      if [ "${WIZ_ARGO}" = "try" ]; then
        local d=""; d="$(wait_try_domain || true)"
        if [ -n "$d" ]; then
          WIZ_ARGO_DOMAIN="$d"; save_install_env
          printf -v line '%s %s' "$(tr_text argo_domain_is)" "$d"; c_bold "$line"
        else
          msg_warn "$(tr_text argo_try_failed)"; WIZ_ARGO_DOMAIN=""; save_install_env
        fi
      elif [ "${WIZ_ARGO}" = "token" ]; then
        # v1.0.19: detect the fixed tunnel hostname from the argo log.
        resolve_fixed_domain >/dev/null || true
        save_install_env
      fi
      return 0
    fi
    msg_err "$(tr_text argo_start_failed)"; return 1
  fi
  # Not configured yet: ask which tunnel to use.
  printf '\n'; c_green "$(tr_text argo_ask_cf)"
  local line
  printf -v line '  %s' "$(tr_text argo_try)"; c_yellow "$line"
  printf -v line '  %s' "$(tr_text argo_token)"; c_yellow "$line"
  printf -v line '  %s' "$(tr_text argo_none)"; c_yellow "$line"
  local ans=""; ask_choice ans
  case "$ans" in
    2)
      c_bold "$(tr_text argo_guide)"
      WIZ_ARGO="token"
      # v1.0.24 (Batch B, H-8/H-9): validated prompt; an API token
      # creates the tunnel via the API instead of being written
      # to argo_token as a tunnel token.
      if ! prompt_argo_auth; then msg_err "$(tr_text argo_start_failed)"; return 1; fi
      if [ "${ARGO_AUTH_KIND:-}" = "api" ] && ! argo_api_create_flow "$WIZ_ARGO_AUTH"; then
        msg_err "$(tr_text argo_start_failed)"; return 1
      fi
      save_install_env
      write_services; setup_argo || { msg_err "$(tr_text argo_start_failed)"; return 1; }
      svc enable argo; svc start argo; sleep 2
      if ! svc_is_active argo; then sleep 2; svc start argo; sleep 2; fi
      if svc_is_active argo; then
        # v1.0.19: detect the fixed tunnel hostname from the argo log.
        resolve_fixed_domain >/dev/null || true
        save_install_env
        msg_ok "$(tr_text argo_started)"; return 0
      fi
      msg_err "$(tr_text argo_start_failed)"; return 1
      ;;
    3)
      WIZ_ARGO="no"; WIZ_ARGO_DOMAIN=""; save_install_env
      msg_warn "$(tr_text argo_no_cf_warn)"; return 0
      ;;
    *)
      WIZ_ARGO="try"; WIZ_ARGO_AUTH=""; save_install_env
      write_services; setup_argo || { msg_err "$(tr_text argo_start_failed)"; return 1; }
      svc enable argo; svc start argo
      msg_info "$(tr_text argo_try_wait)"
      sleep 2
      if ! svc_is_active argo; then sleep 2; svc start argo; sleep 2; fi
      if svc_is_active argo; then
        local d=""; d="$(wait_try_domain || true)"
        if [ -n "$d" ]; then
          WIZ_ARGO_DOMAIN="$d"; save_install_env
          printf -v line '%s %s' "$(tr_text argo_domain_is)" "$d"; c_bold "$line"
          msg_ok "$(tr_text argo_try_ok)"
        else
          msg_warn "$(tr_text argo_try_failed)"; WIZ_ARGO_DOMAIN=""; save_install_env
        fi
        return 0
      fi
      msg_err "$(tr_text argo_start_failed)"; return 1
      ;;
  esac
}
# ---------------------------------------------------------------------------
# v1.0.30: auto-Argo prompt. A machine can end up with CF protocols
# installed but no Argo tunnel configured at all (CC server,
# 2026-11-28: the script file was upgraded to v1.0.29 over the
# previous installer's setup, WIZ_ARGO='no', WIZ_ARGO_DOMAIN empty, and no
# BOSS J nginx subscription config, so port 8080 never listened and
# the client reported "无法获取订阅"). The v1.0.29 self-heal can
# only fix things that are installed-but-stopped; it cannot invent
# a tunnel configuration. So on the interactive menu path, when CF
# protocols are installed but Argo is unconfigured, ask which
# tunnel to use — two options only, Enter defaults to the try
# tunnel — set it up, then regenerate the subscription + nginx
# config and reload nginx so the subscription is fetchable at
# once. Runs once on the interactive menu path (after ensure_xray
# / ensure_self_heal); silent when Argo is already configured or
# no CF protocol is installed. Failures only warn and never block
# the menu. Menu 5 stays the way to switch tunnels later.
# ---------------------------------------------------------------------------
# Make sure the subscription is served: enable it, install nginx
# if missing, write the config, (re)start nginx, regenerate the
# subscription files. Mirrors the menu-9 add-protocols flow.
ensure_sub_serving() {
  if [ "${WIZ_SUBSCRIBE:-no}" = "no" ]; then
    WIZ_SUBSCRIBE="yes"; save_install_env
  fi
  if ! command -v nginx >/dev/null 2>&1; then install_deps nginx; fi
  write_nginx_conf
  if [ "${WIZ_SUBSCRIBE}" = "dynamic" ]; then write_dynamic_render; fi
  start_nginx_safe || true
  export_list || true
}

ensure_argo_for_cf() {
  local ans="" ok=0 line="" d=""
  # Not installed, or nothing selected: nothing to do.
  load_install_env 2>/dev/null || return 0
  has_cf_protocol || return 0
  # Already configured: never ask again on menu open. A stopped
  # tunnel is restarted by ensure_self_heal, which runs before this.
  case "${WIZ_ARGO:-no}" in try|token) return 0 ;; esac
  # Two options only; Enter defaults to the try tunnel. When stdin
  # is not a terminal nobody is there to answer, so default to try
  # silently instead of hanging on a read.
  if [ -t 0 ]; then
    printf '\n'; c_green "$(tr_text argo_ask_auto)"
    printf -v line '  %s' "$(tr_text argo_try)"; c_yellow "$line"
    printf -v line '  %s' "$(tr_text argo_token)"; c_yellow "$line"
    ask_choice ans
  else
    ans=""
  fi
  case "$ans" in
    2)
      c_bold "$(tr_text argo_guide)"
      WIZ_ARGO="token"
      # v1.0.24 (Batch B, H-8/H-9): validated prompt, same as menu 5;
      # an API token creates the tunnel via the API. A failed prompt
      # leaves the previous tunnel untouched (nothing saved yet).
      if ! prompt_argo_auth; then
        msg_err "$(tr_text argo_start_failed)"
        return 0
      fi
      if [ "${ARGO_AUTH_KIND:-}" = "api" ] && ! argo_api_create_flow "$WIZ_ARGO_AUTH"; then
        msg_err "$(tr_text argo_start_failed)"
        return 0
      fi
      save_install_env
      write_services
      if setup_argo; then
        svc enable argo; svc start argo; sleep 2
        if ! svc_is_active argo; then sleep 2; svc start argo; sleep 2; fi
        if svc_is_active argo; then
          # v1.0.19: detect the fixed tunnel hostname from the argo
          # log (one token = one tunnel = one hostname).
          resolve_fixed_domain >/dev/null || true
          save_install_env
          msg_ok "$(tr_text argo_started)"
          ok=1
        fi
      fi
      ;;
    *)
      WIZ_ARGO="try"; WIZ_ARGO_AUTH=""; save_install_env
      write_services
      if setup_argo; then
        svc enable argo; svc start argo
        msg_info "$(tr_text argo_try_wait)"
        sleep 2
        if ! svc_is_active argo; then sleep 2; svc start argo; sleep 2; fi
        if svc_is_active argo; then
          d="$(wait_try_domain || true)"
          if [ -n "$d" ]; then
            WIZ_ARGO_DOMAIN="$d"; save_install_env
            printf -v line '%s %s' "$(tr_text argo_domain_is)" "$d"; c_bold "$line"
            msg_ok "$(tr_text argo_try_ok)"
          else
            msg_warn "$(tr_text argo_try_failed)"; WIZ_ARGO_DOMAIN=""; save_install_env
          fi
          ok=1
        fi
      fi
      ;;
  esac
  if [ "$ok" != "1" ]; then
    # Tunnel setup did not complete: do not leave a half-configured
    # type behind, so the prompt appears again on the next menu
    # open and the user can retry. The subscription is still
    # regenerated below so the local subscription works.
    msg_warn "$(tr_text argo_start_failed)"
    WIZ_ARGO="no"; WIZ_ARGO_DOMAIN=""; save_install_env
  fi
  # Regenerate the subscription + nginx config and reload nginx,
  # so the subscription is fetchable at once. This also repairs
  # the missing-nginx-config case (CC, 2026-11-28).
  ensure_sub_serving || true
  return 0
}
# Add / remove protocols after install (cj -r).
# Original flow: list installed protocols with per-list letters and
# pick removals, list uninstalled protocols with per-list letters and
# pick additions, show keep/add lists and confirm, and when nothing
# is kept ask the start port and node name like a fresh install.
change_protocols_menu() {
  load_install_env || { msg_err "$(tr_text not_installed)"; return 1; }
  local keep=() add=() i line
  local list_letters=(a b c d e f g h i j k l m n o p q r s t)
  # --- remove: letters are relative to the installed list ---
  if [ "${#SELECTED_IDX[@]}" -gt 0 ]; then
    printf -v line '%s (%s)' "$(tr_text installed_protocols)" "${#SELECTED_IDX[@]}"; printf '\n'; c_green "$line"
    for i in "${!SELECTED_IDX[@]}"; do
      printf -v line ' %s. %s' "${list_letters[$i]}" "${PROTO_NAMES[${SELECTED_IDX[$i]}]}"; c_yellow "$line"
    done
    local rem=""
    ask_prompt "$(tr_text remove_protocols_prompt)" rem
    # v1.0.13: one-click removal of all installed protocols. Only the
    # whole word "all" (case-insensitive) means "all"; a single "a" is
    # still just the first protocol in the installed list, as before
    # (parse_list_letters would otherwise read "all" as letters
    # a+l+l). Symmetric with the v1.0.8 "all" handling on the add
    # side below. Nothing is deleted yet: the confirm step still
    # shows keep (empty) + add and [n] cancels.
    local rem_norm="${rem,,}"
    rem_norm="${rem_norm//[[:space:],]/}"
    if [ "$rem_norm" = "all" ]; then
      keep=()
    else
      parse_list_letters "$rem" "${#SELECTED_IDX[@]}"
      local drop pos
      for i in "${!SELECTED_IDX[@]}"; do
        drop=0
        for pos in "${PARSED_POS[@]}"; do [ "$pos" = "$i" ] && drop=1; done
        [ "$drop" = "0" ] && keep+=("${SELECTED_IDX[$i]}")
      done
    fi
  fi
  # --- add: letters are relative to the uninstalled list ---
  local not_inst=() idx
  for idx in "${!PROTO_NAMES[@]}"; do
    local found=0 k
    for k in "${SELECTED_IDX[@]}"; do [ "$k" = "$idx" ] && found=1; done
    [ "$found" = "0" ] && not_inst+=("$idx")
  done
  if [ "${#not_inst[@]}" -gt 0 ]; then
    printf -v line '%s (%s)' "$(tr_text uninstalled_protocols)" "${#not_inst[@]}"; printf '\n'; c_green "$line"
    for i in "${!not_inst[@]}"; do
      printf -v line ' %s. %s' "${list_letters[$i]}" "${PROTO_NAMES[${not_inst[$i]}]}"; c_yellow "$line"
    done
    local addans=""
    ask_prompt "$(tr_text add_protocols_prompt)" addans
    # v1.0.8: one-click install of all uninstalled protocols. Only the
    # whole word "all" (case-insensitive) means "all"; a single "a" is
    # still just the first protocol in the uninstalled list, as before
    # (parse_list_letters would otherwise read "all" as letters a+l+l).
    local addans_norm="${addans,,}"
    addans_norm="${addans_norm//[[:space:],]/}"
    if [ "$addans_norm" = "all" ]; then
      add=("${not_inst[@]}")
    else
      parse_list_letters "$addans" "${#not_inst[@]}"
      for pos in "${PARSED_POS[@]}"; do add+=("${not_inst[$pos]}"); done
    fi
  fi
  # --- confirm: keep + add lists, [n] aborts ---
  local reinstall=("${keep[@]}" "${add[@]}")
  printf -v line '%s (%s)' "$(tr_text confirm_reinstall)" "${#reinstall[@]}"; printf '\n'; c_green "$line"
  if [ "${#keep[@]}" -gt 0 ]; then
    printf -v line '%s (%s)' "$(tr_text keep_protocols)" "${#keep[@]}"; printf '\n'; c_green "$line"
    for i in "${!keep[@]}"; do printf -v line ' %s. %s' "$((i + 1))" "${PROTO_NAMES[${keep[$i]}]}"; c_yellow "$line"; done
  fi
  if [ "${#add[@]}" -gt 0 ]; then
    printf -v line '%s (%s)' "$(tr_text add_protocols_label)" "${#add[@]}"; printf '\n'; c_green "$line"
    for i in "${!add[@]}"; do printf -v line ' %s. %s' "$((i + 1))" "${PROTO_NAMES[${add[$i]}]}"; c_yellow "$line"; done
  fi
  local confirm=""
  ask_prompt "$(tr_text confirm_continue)" confirm
  [ "${confirm,,}" = "n" ] && { msg_info "$(tr_text no_change)"; return 0; }
  # No protocol kept: ask the start port, UUID and node name like a
  # fresh install, then assign ports in the new 19-protocol order.
  # v1.0.25: the UUID is asked here too — with the saved UUID
  # cleared first, ask_wizard_uuid offers a fresh random UUID as
  # the default, so pressing Enter generates a new UUID and the old
  # one stops working. Without this, the UUID loaded from
  # install.env would be reused and nodes deleted with the
  # protocols would come back to life when re-added.
  # v1.0.26: first ask whether to reuse the previous credentials or
  # generate new ones. Option 1 keeps the saved UUID, passwords and
  # Reality keys (old nodes keep working); option 2 (the default)
  # clears them so fresh ones are generated (old nodes die).
  # Passwords are regenerated too: ensure_empty_install_env only runs
  # on a fresh install (it returns early when install.env exists),
  # so the reuse-or-generate block never runs here - fresh values are
  # assigned directly with the same generators. Reality keys likewise:
  # clear the variables and drop the saved key files so a fresh
  # keypair is generated instead of restoring the old one.
  if [ "${#reinstall[@]}" -gt 0 ] && [ "${#keep[@]}" -eq 0 ]; then
    c_yellow "已删除全部协议，正在重新生成节点。"
    printf '\n'
    c_yellow "请选择凭证方式："
    c_yellow "  1) 沿用上一次的 UUID 和密码（旧节点继续可用）"
    c_yellow "  2) 重新生成新的 UUID 和密码（旧节点全部失效）"
    printf '\n'
    local cred_choice=""
    ask_prompt "请输入选项 [1-2] (默认 2):" cred_choice
    WIZ_START_PORT=""; WIZ_NODE_NAME=""
    if [ "$cred_choice" != "1" ]; then
      WIZ_UUID=""
      HY2_SECRET="$(make_password 16)"; SS_PASSWORD="$(make_ss_key)"
      SS256_PASSWORD="$(make_ss_key_256)"; SS2022_PASSWORD="$(make_ss_key)"
      TROJAN_PASSWORD="$(make_password 16)"; TUIC_PASSWORD="$(make_password 16)"
      SS_PASSWORD="$(make_ss_key)"
      SS2022_PASSWORD="$(make_ss_key)"
      TUIC_PASSWORD="$(make_password)"
      WIZ_REALITY_PRIV=""; REALITY_PRIV_KEY=""; REALITY_PUB_KEY=""
      rm -f "${SB_HOME}/reality_private.key" "${SB_HOME}/reality_public.key"
    fi
    ask_wizard_start_port
    ask_wizard_uuid
    ask_wizard_node_name
  fi
  # Keep the new 19-protocol order (numeric sort by protocol index).
  SELECTED_IDX=($(printf '%s\n' "${reinstall[@]}" | sort -n))
  assign_ports "${WIZ_START_PORT:-$DEFAULT_START_PORT}"
  # Show the selected protocols and their ports, as in the original.
  printf '\n'; c_green "$(tr_text selected_order)"
  for i in "${!SELECTED_IDX[@]}"; do printf -v line ' %s. %s %s' "$((i + 1))" "${PROTO_NAMES[${SELECTED_IDX[$i]}]}" "${PORT_FOR[${SELECTED_IDX[$i]}]}"; c_yellow "$line"; done
  # v1.0.4: menu 8 runs in a fresh process, so the Reality private
  # key is not in memory (load_install_env only restores
  # REALITY_PUB_KEY). Restore it from the saved file, or generate it
  # once if this is a core-only machine that never had one;
  # otherwise Reality inbounds would be written with an empty
  # private key and `sing-box check` would fail.
  if [ -z "$REALITY_PRIV_KEY" ] && [ -s "${SB_HOME}/reality_private.key" ]; then
    REALITY_PRIV_KEY="$(cat "${SB_HOME}/reality_private.key")"
  fi
  if [ -z "$REALITY_PRIV_KEY" ]; then
    local need_reality=0 idx2
    for idx2 in "${SELECTED_IDX[@]}"; do
      case "$idx2" in 1|2|12|14|16|17|18) need_reality=1 ;; esac
    done
    if [ "$need_reality" = "1" ]; then
      generate_reality_keys
      WIZ_REALITY_PRIV="$REALITY_PRIV_KEY"
    fi
  fi
  # A core-only machine has no conf dir / cert yet; create the
  # protocol-independent base files before writing inbounds.
  [ -s "${SB_CONF_DIR}/00_base.json" ] || write_base_config
  make_self_signed_cert
  # Delete inbound files for removed protocols, write new ones.
  local tag
  for tag in "${PROTO_TAGS[@]}"; do
    rm -f "${SB_CONF_DIR}/01_${tag}_inbounds.json"
  done
  for idx in "${SELECTED_IDX[@]}"; do
    write_inbound "$idx" "${PORT_FOR[$idx]}" "$WIZ_UUID" "$WIZ_NODE_NAME"
  done
  save_install_env
  if check_config; then
    # v1.0.5: a bare `svc restart sing-box` silently did nothing on
    # machines where the service was never enabled, so nodes printed
    # fine but never listened (user report: Sing-box: stopped after
    # adding protocols in menu 8). Make sure the service file exists,
    # enable it, restart it, and verify it is actually running.
    [ -s /etc/systemd/system/sing-box.service ] || [ -x /etc/init.d/sing-box ] || write_services
    svc enable sing-box
    svc restart sing-box
    if ! svc_is_active sing-box; then sleep 2; svc start sing-box; sleep 2; fi
    if ! svc_is_active sing-box; then
      msg_err "$(tr_text sb_start_failed)"
    fi
    # v1.0.5: the subscription link printed by export_list is served
    # by nginx, but a core-only machine defaults to WIZ_SUBSCRIBE=no
    # and menu 8 never wrote the nginx config or started nginx, so
    # the /sub link did not open. When protocols were added, enable
    # the subscription automatically: install nginx if missing, write
    # the config (it reverse-proxies the WS / HTTP inbounds), and
    # enable + start nginx.
    if [ "${#SELECTED_IDX[@]}" -gt 0 ]; then
      if [ "${WIZ_SUBSCRIBE:-no}" = "no" ]; then
        WIZ_SUBSCRIBE="yes"
        save_install_env
      fi
      if ! command -v nginx >/dev/null 2>&1; then install_deps nginx; fi
      write_nginx_conf
      if [ "${WIZ_SUBSCRIBE}" = "dynamic" ]; then write_dynamic_render; fi
      # v1.0.6: use the safe starter — a stale nginx master outside
      # systemd (old pid listening on 8080 with the old config) would
      # make a plain `systemctl start` fail on bind. The safe starter
      # reloads that master instead, and prints the real error when
      # it still cannot start.
      start_nginx_safe || true
    fi
    # v1.0.6: CF inbounds listen on 127.0.0.1 behind nginx; without
    # an Argo tunnel they cannot be reached from outside. Ask which
    # tunnel to use and start it before exporting the links, so the
    # CF links are matched to the tunnel domain.
    local _port_before="${WIZ_NGINX_PORT:-8080}"
    prompt_argo_for_cf || true
    # v1.0.30: setting up Argo here may have moved the nginx port
    # (try -> random); the config above was written with the old
    # port, so rewrite + reload it before exporting.
    sync_nginx_port_after_argo "$_port_before"
    sync_firewall; export_list
    # v1.0.24 (H-16): same service gate as run_install after an
    # add/remove. On failure report clearly and return non-zero;
    # the services are left running (they predate this change).
    if verify_install_services; then
      msg_ok "$(tr_text config_saved)"
    else
      msg_err "$(tr_text sb_start_failed)"
      return 1
    fi
  else
    msg_err "$(tr_text config_check_bad)"
  fi
}
change_argo_menu() {
  load_install_env || { msg_err "$(tr_text not_installed)"; return 1; }
  local cur_type cur_domain
  if [ -n "${WIZ_ARGO_AUTH:-}" ]; then cur_type="Token"; else cur_type="Try"; fi
  cur_domain="${WIZ_ARGO_DOMAIN:-$(cat "${SB_HOME}/argo_domain" 2>/dev/null)}"
  local argo_is="" argo_dom=""
  printf -v argo_is "$(tr_text argo_tunnel_is)" "$cur_type"
  printf -v argo_dom "$(tr_text argo_domain_line)" "${cur_domain:-}"
  printf '\n'; c_bold "$argo_is"; c_bold " $argo_dom"
  local tunnel_label=""
  tunnel_label="$(argo_tunnel_label)"
  [ -n "$tunnel_label" ] && c_bold " $tunnel_label"
  c_green "$(tr_text choose_argo_type):"
  local line
  printf -v line '  %s' "$(tr_text argo_try)"; c_yellow "$line"
  printf -v line '  %s' "$(tr_text argo_token)"; c_yellow "$line"
  local ans=""
  ask_choice ans
  # v1.0.30: remember the tunnel type and nginx port before the
  # switch, so the port rule can be applied after setup_argo.
  local _prev_argo="${WIZ_ARGO:-no}" _port_before="${WIZ_NGINX_PORT:-8080}"
  case "$ans" in
    1) WIZ_ARGO="try"; WIZ_ARGO_AUTH="" ;;
    2)
      c_bold "$(tr_text argo_guide)"
      WIZ_ARGO="token"
      # v1.0.24 (Batch B, H-8/H-9): validated prompt; an API token
      # creates the tunnel via the API. A failed prompt leaves the
      # previous tunnel untouched.
      if ! prompt_argo_auth; then
        msg_info "$(tr_text no_change)"; return 0
      fi
      if [ "${ARGO_AUTH_KIND:-}" = "api" ] && ! argo_api_create_flow "$WIZ_ARGO_AUTH"; then
        msg_info "$(tr_text no_change)"; return 0
      fi
      ;;
    *) msg_info "$(tr_text no_change)"; return 0 ;;
  esac
  # v1.0.30: switching from a try tunnel (random nginx port) to a
  # fixed tunnel resets the nginx listener to 8080.
  if [ "$WIZ_ARGO" = "token" ] && [ "$_prev_argo" = "try" ]; then
    WIZ_NGINX_PORT="8080"
  fi
  save_install_env
  setup_argo
  svc restart argo
  sleep 2
  if [ "$WIZ_ARGO" = "try" ]; then
    # v1.0.24 (Batch B, P0-9): wait for the try domain instead of
    # a single parse after sleep 2.
    local d=""; d="$(wait_try_domain || true)"
    if [ -n "$d" ]; then WIZ_ARGO_DOMAIN="$d"; save_install_env; else msg_warn "$(tr_text argo_try_failed)"; WIZ_ARGO_DOMAIN=""; save_install_env; fi
  else
    # v1.0.19: token tunnel — detect its hostname from the argo log
    # (one token = one tunnel = one hostname; never hardcoded).
    resolve_fixed_domain || true
  fi
  # v1.0.30: the port may have moved (try -> random, try -> fixed
  # 8080). Rewrite the nginx config and reload so the tunnel
  # forward URL and the listener match.
  sync_nginx_port_after_argo "$_port_before"
  export_list
}
show_version() {
  # v1.0.24 (H-5): show the INSTALLED script version (from
  # installer.sh), not the running $MY_VERSION — same pattern as
  # print_header. Warn when it cannot be read, and when the
  # installed version is newer than the running copy (downgrade-run).
  local installed_script_ver="" shown_script_ver="$MY_VERSION"
  installed_script_ver="$(grep -m1 '^MY_VERSION=' "${SB_HOME}/installer.sh" 2>/dev/null | cut -d'"' -f2)"
  if [ -n "$installed_script_ver" ]; then
    shown_script_ver="$installed_script_ver"
    if [ "${installed_script_ver%% *}" != "${MY_VERSION%% *}" ]; then
      local hi_ver=""
      hi_ver="$(printf '%s\n%s\n' "${installed_script_ver%% *}" "${MY_VERSION%% *}" | LC_ALL=C sort -V 2>/dev/null | tail -n1)"
      if [ "$hi_ver" = "${installed_script_ver%% *}" ]; then
        local newer_line=""
        printf -v newer_line "$(tr_text installed_newer_warn)" "$installed_script_ver" "$MY_VERSION"
        msg_warn "$newer_line"
      fi
    fi
  else
    local unk_line=""
    printf -v unk_line "$(tr_text installed_ver_unknown)" "$MY_VERSION"
    msg_warn "$unk_line"
  fi
  printf -v line '%s: %s' "$(tr_text script_version)" "$shown_script_ver"; c_green "$line"
  refresh_status
  printf -v line 'sing-box: %s' "${SB_VERSION_INSTALLED:-$(tr_text not_installed)}"; c_bold "$line"
  printf -v line 'Argo: %s' "${ARGO_VERSION_INSTALLED:-$(tr_text not_installed)}"; c_bold "$line"
  printf -v line 'Nginx: %s' "${NGINX_VERSION_INSTALLED:-$(tr_text not_installed)}"; c_bold "$line"
  # Ask about both upgrades first (Argo first, then sing-box), then
  # upgrade in the same order — as in the original.
  local update_argo="" update_sb="" did_upgrade=0
  local argo_installed argo_latest argo_body argo_tag argo_dl_url argo_asset
  argo_installed="$(cloudflared --version 2>/dev/null | awk '{print $3}' | head -1)"
  if command -v cloudflared >/dev/null 2>&1 || [ -x "$SB_ARGO_BIN" ]; then
    argo_body="$(fetch_text "https://api.github.com/repos/cloudflare/cloudflared/releases/latest" || true)"
    # v1.0.18: the release tag has NO "v" prefix (tag_name is
    # "2026.11.2", not "v2026.11.2"). The old code stripped the
    # "v" for comparison but then re-added it when building the
    # download URL, so the URL was .../download/v2026.11.2/...
    # and GitHub answered 404 ("下载失败"). Keep the raw tag for
    # the URL and the display; strip the "v" only for the version
    # comparison. Prefer the asset's browser_download_url from
    # the API (the exact URL GitHub gives for this release).
    argo_tag="$(printf '%s' "$argo_body" | grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' | head -1 | cut -d'"' -f4)"
    argo_latest="${argo_tag#v}"
    case "$ARCH_SB" in
      amd64) argo_asset="cloudflared-linux-amd64" ;;
      arm64) argo_asset="cloudflared-linux-arm64" ;;
      *) argo_asset="" ;;
    esac
    argo_dl_url=""
    if [ -n "$argo_asset" ] && [ -n "$argo_body" ]; then
      argo_dl_url="$(printf '%s' "$argo_body" | grep -oE "\"browser_download_url\"[[:space:]]*:[[:space:]]*\"[^\"]*${argo_asset}\"" | head -1 | cut -d'"' -f4)"
    fi
    if [ -z "$argo_latest" ]; then
      msg_warn "$(tr_text argo_check_failed)"
    elif [ "$argo_latest" != "$argo_installed" ]; then
      local ver_line=""
      printf -v ver_line "$(tr_text argo_version_newest)" "${argo_installed:-none}" "$argo_tag"
      printf '\n'; c_bold "$ver_line"
      ask_prompt "$(tr_text whether_upgrade)" update_argo
    else
      printf -v line 'Argo: %s' "$(tr_text no_upgrade)"; c_bold "$line"
    fi
  else
    printf -v line 'Argo: %s' "$(tr_text not_installed)"; c_bold "$line"
  fi
  local latest installed
  # v1.0.24 (H-7): latest_sb_tag returns empty when the probe fails
  # — never compare an empty/fallback value as "latest", and never
  # offer an upgrade to it.
  latest="$(latest_sb_tag || true)"
  installed="$(installed_sb_tag)"
  if [ -z "$latest" ]; then
    msg_warn "$(tr_text sb_latest_check_failed)"
  elif [ "$installed" = "none" ]; then
    printf -v line 'sing-box: %s' "$(tr_text not_installed)"; c_bold "$line"
  elif ! ver_is_at_least "$installed" "$latest"; then
    # v1.0.33: compare versions, not strings — an installed
    # 1.15.0-alpha.13 is NEWER than the latest stable 1.14.6, so a
    # plain "!=" would wrongly try to "upgrade" (downgrade) to it.
    local ver_line=""
    printf -v ver_line "$(tr_text sb_version_newest)" "$installed" "$latest"
    printf '\n'; c_bold "$ver_line"
      ask_prompt "$(tr_text whether_upgrade)" update_sb
  else
    printf -v line 'Sing-box: %s' "$(tr_text no_upgrade)"; c_bold "$line"
  fi
  # Upgrade Argo.
  if [[ "${update_argo,,}" =~ ^y(es)?$ ]]; then
    did_upgrade=1
    # v1.0.18: prefer the asset's browser_download_url from the
    # API; fall back to the raw tag (no added "v" — the tag has
    # none, and adding one made GitHub return 404).
    local argo_url="${argo_dl_url:-}"
    if [ -z "$argo_url" ]; then
      case "$ARCH_SB" in
        amd64) argo_url="https://github.com/cloudflare/cloudflared/releases/download/${argo_tag}/cloudflared-linux-amd64" ;;
        arm64) argo_url="https://github.com/cloudflare/cloudflared/releases/download/${argo_tag}/cloudflared-linux-arm64" ;;
        *) msg_warn "Unsupported architecture for Argo update." ;;
      esac
    fi
    if [ -n "$argo_url" ]; then
      # v1.0.24 (P0-10): download + smoke-verify FIRST; the service
      # is only stopped after the new binary is known good. The old
      # order stopped Argo before downloading, so a failed download
      # left the tunnel down with no restore, and a bad binary was
      # moved into place with no backup and no verification.
      local argo_tmp="${SB_TMP}/cloudflared.new.$$" argo_bak="${SB_BACKUP_DIR}/cloudflared.bak" argo_ok=0
      local argo_had_old=0 argo_was_active=0
      mkdir -p "$SB_TMP" "$SB_HOME" 2>/dev/null || true
      if fetch_file "$argo_url" "$argo_tmp" && [ -s "$argo_tmp" ]; then
        chmod +x "$argo_tmp" 2>/dev/null || true
        if "$argo_tmp" --version >/dev/null 2>&1; then
          argo_ok=1
        else
          rm -f "$argo_tmp" 2>/dev/null || true
          msg_warn "$(tr_text argo_verify_failed)"
        fi
      else
        rm -f "$argo_tmp" 2>/dev/null || true
        msg_warn "$(tr_text download_failed)"
      fi
      if [ "$argo_ok" = "1" ]; then
        # Back up the old binary BEFORE stopping the service, so a
        # backup failure aborts with the tunnel still running.
        # v1.0.30: the backup is kept in ${SB_HOME}/backup/ after a
        # successful upgrade (one rollback), never deleted silently.
        ensure_backup_dir
        if [ -x "$SB_ARGO_BIN" ]; then
          argo_had_old=1
          if ! cp "$SB_ARGO_BIN" "$argo_bak" 2>/dev/null; then
            rm -f "$argo_tmp" 2>/dev/null || true
            msg_err "$(tr_text argo_backup_failed)"
            argo_ok=0
          else
            printf '%s\n' "${argo_installed:-unknown}" > "${SB_BACKUP_DIR}/cloudflared.bak.version" 2>/dev/null || true
          fi
        fi
      fi
      if [ "$argo_ok" = "1" ]; then
        svc_is_active argo && argo_was_active=1
        svc stop argo 2>/dev/null || true
        if mv "$argo_tmp" "$SB_ARGO_BIN" 2>/dev/null; then
          chmod +x "$SB_ARGO_BIN" 2>/dev/null || true
          svc start argo 2>/dev/null || true
          sleep 1
          if [ "$argo_was_active" = "1" ] && ! svc_is_active argo; then
            # New binary does not stay up: roll back and restart old.
            if [ "$argo_had_old" = "1" ]; then
              mv -f "$argo_bak" "$SB_ARGO_BIN" 2>/dev/null || true
              chmod +x "$SB_ARGO_BIN" 2>/dev/null || true
            fi
            svc start argo 2>/dev/null || true
            msg_warn "$(tr_text argo_update_failed)"
          else
            # v1.0.30: keep the backup in ${SB_HOME}/backup/ for a
            # manual rollback (do not delete it on success).
            msg_ok "$(tr_text install_done)"
          fi
        else
          # Replace failed: the old binary is still in place.
          rm -f "$argo_tmp" 2>/dev/null || true
          svc start argo 2>/dev/null || true
          msg_warn "$(tr_text argo_update_failed)"
        fi
      fi
    fi
  fi
  # Upgrade sing-box, with a backup and a rollback if the new binary
  # cannot run the current configuration.
  if [[ "${update_sb,,}" =~ ^y(es)?$ ]]; then
    did_upgrade=1
    # v1.0.24 (P0-10): same safe order as the Argo branch — download
    # and smoke-verify the new binary FIRST, while the old service
    # keeps running. The old order stopped sing-box before
    # downloading, and install_singbox_binary() exits the whole
    # script (die) on a download failure, leaving sing-box stopped.
    # install_singbox_binary_safe() returns 1 instead of dying, and
    # only copies the new binary into place after a successful
    # download + extract + `$SB_BIN version` smoke run.
    local sb_had_old=0 sb_backup_ok=1
    # v1.0.30: backups live in ${SB_HOME}/backup/ and are kept after
    # a successful upgrade (one rollback), never deleted silently.
    ensure_backup_dir
    if [ -x "$SB_BIN" ]; then
      sb_had_old=1
      cp "$SB_BIN" "${SB_BACKUP_DIR}/sing-box.bak" 2>/dev/null || sb_backup_ok=0
      if [ -f "${SB_HOME}/release_tag" ]; then cp "${SB_HOME}/release_tag" "${SB_BACKUP_DIR}/release_tag.bak" 2>/dev/null || sb_backup_ok=0; fi  # v1.0.31: no release_tag (e.g. installed by another script) is not a backup failure
      printf '%s\n' "$installed" > "${SB_BACKUP_DIR}/sing-box.bak.version" 2>/dev/null || true
    fi
    if [ "$sb_backup_ok" = "0" ]; then
      msg_err "$(tr_text sb_backup_failed)"
    elif ! install_singbox_binary_safe; then
      # Download / extract / smoke run failed. The safe installer
      # may already have replaced $SB_BIN, so restore the backup
      # before anything else; the service was never stopped.
      if [ "$sb_had_old" = "1" ]; then
        mv -f "${SB_BACKUP_DIR}/sing-box.bak" "$SB_BIN" 2>/dev/null || true
        if [ -f "${SB_BACKUP_DIR}/release_tag.bak" ]; then mv -f "${SB_BACKUP_DIR}/release_tag.bak" "${SB_HOME}/release_tag" 2>/dev/null || true; else rm -f "${SB_HOME}/release_tag" 2>/dev/null || true; fi  # v1.0.33: no original tag to restore — drop the tag the failed install wrote
      fi
      msg_warn "$(tr_text download_failed)"
    else
      svc stop sing-box 2>/dev/null || true
      if check_config; then
        svc start sing-box
        printf -v line 'New version %s is running successfully, backup kept in %s.' "$latest" "${SB_BACKUP_DIR}/sing-box.bak"; c_bold "$line"
      else
        printf -v line 'New version %s failed to run, restoring old version %s ...' "$latest" "$installed"; c_bold "$line"
        mv -f "${SB_BACKUP_DIR}/sing-box.bak" "$SB_BIN" 2>/dev/null || true
        if [ -f "${SB_BACKUP_DIR}/release_tag.bak" ]; then mv -f "${SB_BACKUP_DIR}/release_tag.bak" "${SB_HOME}/release_tag" 2>/dev/null || true; else rm -f "${SB_HOME}/release_tag" 2>/dev/null || true; fi  # v1.0.33: no original tag to restore — drop the tag the failed install wrote
        svc start sing-box
        if svc_is_active sing-box; then printf -v line 'Successfully restored old version %s.' "$installed"; c_bold "$line"; else msg_err "Failed to restore old version $installed, please check manually."; fi
      fi
    fi
  fi
  # A fresh Argo binary with a temporary tunnel gets a new domain.
  if [[ "${update_argo,,}" =~ ^y(es)?$ ]] && [ "${WIZ_ARGO:-no}" = "try" ]; then
    resolve_try_domain || true
    export_list >/dev/null
  fi
  # v1.0.16: make sure the 5-minute Argo sync timer is installed
  # (existing installs get it on upgrade, not just fresh installs).
  install_argo_sync_timer
  # v1.0.24 (H-16): after upgrading either binary, verify the
  # services are actually alive — never report success on a dead
  # service. verify_install_services() is defined by Batch E.
  if [ "$did_upgrade" = "1" ]; then
    if ! verify_install_services; then
      msg_err "$(tr_text verify_services_failed)"
    fi
  fi
}
# v1.0.23: regenerate config + subscriptions with the NEW script.
# update_script() runs this as `bash installer.sh --post-update`
# AFTER installer.sh was replaced, so every function called here is
# the new version's code. Regenerating in-process (v1.0.20/21) used
# the OLD definitions bash had already parsed into memory — the new
# script's format changes (v1.0.21: subscription multiplex) came out
# in the old format until the user ran `cj -n` once.
# Exit codes: 0 = regenerated, 1 = a step failed (a warning names
# the step), 2 = no installed configuration to regenerate.
# Unlike v1.0.22, failures are never swallowed: every step is
# checked, check_config gates the reload, and any failure returns
# non-zero so update_script() can roll back instead of printing
# success. The Reality private key is restored first (same pattern
# as change_config_menu): this is a fresh process, so the parent's
# in-memory key is not inherited — without it, Reality inbounds
# would be written with an empty private key and check_config
# would fail on every Reality machine.
post_update_regen() {
  # Nothing to regenerate without stored install state.
  if ! load_install_env >/dev/null 2>&1 || [ "${#SELECTED_IDX[@]}" -eq 0 ]; then
    return 2
  fi
  if [ -z "$REALITY_PRIV_KEY" ] && [ -s "${SB_HOME}/reality_private.key" ]; then
    REALITY_PRIV_KEY="$(cat "${SB_HOME}/reality_private.key")"
  fi
  if [ -z "$REALITY_PRIV_KEY" ]; then
    local need_reality=0 idx2
    for idx2 in "${SELECTED_IDX[@]}"; do
      case "$idx2" in 1|2|12|14|16|17|18) need_reality=1 ;; esac
    done
    if [ "$need_reality" = "1" ]; then
      generate_reality_keys
      WIZ_REALITY_PRIV="$REALITY_PRIV_KEY"
    fi
  fi
  # write_inbound appends one tag=port line per call; save_install_env
  # AFTER the loop truncates ports.env and rewrites it clean (the
  # same order as menu 8's regeneration — saving first would leave
  # the appended lines duplicated).
  mkdir -p "$SB_CONF_DIR" 2>/dev/null || true
  # v1.0.24 (H-4): refresh the base configuration with the new
  # script's version, so base-config fixes reach installed machines.
  # write_base_config is no-arg and idempotent (Batch C).
  if ! write_base_config >/dev/null 2>&1; then
    printf -v line "$(tr_text regen_step_failed)" "write_base_config"; msg_warn "$line"
    return 1
  fi
  local idx
  for idx in "${SELECTED_IDX[@]}"; do
    if ! write_inbound "$idx" "${PORT_FOR[$idx]}" "$WIZ_UUID" "$WIZ_NODE_NAME" >/dev/null 2>&1; then
      printf -v line "$(tr_text regen_step_failed)" "write_inbound:$idx"; msg_warn "$line"
      return 1
    fi
  done
  if ! write_nginx_conf >/dev/null 2>&1; then
    printf -v line "$(tr_text regen_step_failed)" "write_nginx_conf"; msg_warn "$line"
    return 1
  fi
  if ! save_install_env >/dev/null 2>&1; then
    printf -v line "$(tr_text regen_step_failed)" "save_install_env"; msg_warn "$line"
    return 1
  fi
  # v1.0.24 (H-12): rewrite the Argo daemon wrapper with the new
  # script's version, and reconcile dual credential files, so daemon
  # and credential fixes reach installed machines on upgrade.
  # write_argo_daemon is no-arg; reconcile_argo_credentials is
  # defined by Batch B (no args). Both are checked steps: a failure
  # here fails the regen so update_script() rolls back instead of
  # printing success.
  if ! write_argo_daemon >/dev/null 2>&1; then
    printf -v line "$(tr_text regen_step_failed)" "write_argo_daemon"; msg_warn "$line"
    return 1
  fi
  if ! reconcile_argo_credentials >/dev/null 2>&1; then
    printf -v line "$(tr_text regen_step_failed)" "reconcile_argo_credentials"; msg_warn "$line"
    return 1
  fi
  # Never reload a config that fails validation — a bad config
  # would take the running proxy down.
  if ! check_config; then
    # v1.0.24 (H-4): ONE rebuild attempt before giving up — the new
    # script's base config may be what the new binary needs. Back up
    # the current conf dir first; if the rebuild still fails, restore
    # the backup and fail with a clear message. Non-interactive: no
    # prompts here.
    local conf_bak="" conf_bak_ok=0 rebuilt_ok=0
    conf_bak="$(mktemp -d /tmp/sing-box-conf-rebuild.XXXXXX 2>/dev/null || echo "")"
    if [ -n "$conf_bak" ] && [ -d "$conf_bak" ] && [ -d "$SB_CONF_DIR" ]; then
      cp -a "${SB_CONF_DIR}/." "$conf_bak/" 2>/dev/null && conf_bak_ok=1 || conf_bak_ok=0
    fi
    if write_base_config >/dev/null 2>&1 && check_config; then
      rebuilt_ok=1
    fi
    if [ "$rebuilt_ok" = "1" ]; then
      [ -n "$conf_bak" ] && rm -rf "$conf_bak" 2>/dev/null || true
    else
      if [ "$conf_bak_ok" = "1" ]; then
        rm -rf "$SB_CONF_DIR" 2>/dev/null || true
        mkdir -p "$SB_CONF_DIR" 2>/dev/null || true
        cp -a "${conf_bak}/." "$SB_CONF_DIR/" 2>/dev/null || true
      fi
      [ -n "$conf_bak" ] && rm -rf "$conf_bak" 2>/dev/null || true
      printf -v line "$(tr_text regen_step_failed)" "check_config"; msg_warn "$line"
      msg_warn "$(tr_text config_rebuild_failed)"
      return 1
    fi
  fi
  if ! svc reload sing-box 2>/dev/null && ! svc restart sing-box 2>/dev/null; then
    printf -v line "$(tr_text regen_step_failed)" "reload sing-box"; msg_warn "$line"
    return 1
  fi
  # nginx reload stays best-effort (v1.0.21 behaviour): if nginx is
  # stopped, the new conf is picked up at the next start.
  svc reload nginx 2>/dev/null || true
  # Regenerate the subscription files with the stored config, so the
  # new script's export format applies at once.
  if ! export_list >/dev/null 2>&1; then
    printf -v line "$(tr_text regen_step_failed)" "export_list"; msg_warn "$line"
    return 1
  fi
  # v1.0.44: the regen rewrote install.env and conf/*.json; make
  # sure they are 600 even if an older step wrote them otherwise.
  harden_credential_files
  return 0
}
# Upgrade the SCRIPT itself to the latest version from the repo
# (v1.0.18, menu 13 / `cj --update-script`). Menu 6 (show_version)
# only upgrades the sing-box and Argo BINARIES — it never touches
# the script — so the installed script version never changed
# through the menu. This is a separate item that does only the
# script: download the latest sing-box.sh, verify it (bash -n +
# MY_VERSION differs), back up the current installer.sh, replace
# it, and re-export so the subscriptions regenerate. It reads
# install.env / selected.env / ports.env and never resets them,
# so the UUID, ports, node name and tunnel are preserved. Config
# and subscriptions are regenerated by the NEW script itself
# (post_update_regen, run as `bash installer.sh --post-update`);
# if regeneration fails, the backup is restored and the upgrade
# is rolled back. The new script takes effect the next time `cj`
# runs (this process is already running the old copy).
update_script() {
  local url="${SB_INSTALLER_URL:-$INSTALLER_URL}"
  local installer="${SB_HOME}/installer.sh"
  local tmp_new="${installer}.tmp.$$"
  # v1.0.24 (H-5): show the INSTALLED script version (from
  # installer.sh), not the running $MY_VERSION — same pattern as
  # print_header. Warn when it cannot be read, and when the
  # installed version is newer than the running copy (downgrade-run).
  # v1.0.20: compare against the INSTALLED script's version, not the
  # running one. The one-liner runs the latest script from GitHub, so
  # $MY_VERSION is already the new version — comparing against it
  # always said "up to date" and never upgraded the install (the
  # installed installer.sh stayed on the old version with the old
  # config). Read the installed version from installer.sh; if that
  # file is missing or unreadable, fall back to $MY_VERSION.
  local installed_ver=""
  installed_ver="$(grep -m1 '^MY_VERSION=' "$installer" 2>/dev/null | cut -d'"' -f2)"
  if [ -n "$installed_ver" ]; then
    if [ "${installed_ver%% *}" != "${MY_VERSION%% *}" ]; then
      local hi_ver=""
      hi_ver="$(printf '%s\n%s\n' "${installed_ver%% *}" "${MY_VERSION%% *}" | LC_ALL=C sort -V 2>/dev/null | tail -n1)"
      if [ "$hi_ver" = "${installed_ver%% *}" ]; then
        local newer_line=""
        printf -v newer_line "$(tr_text installed_newer_warn)" "$installed_ver" "$MY_VERSION"
        msg_warn "$newer_line"
      fi
    fi
  else
    installed_ver="$MY_VERSION"
    local unk_line=""
    printf -v unk_line "$(tr_text installed_ver_unknown)" "$MY_VERSION"
    msg_warn "$unk_line"
  fi
  printf -v line '%s: %s' "$(tr_text script_version)" "$installed_ver"; c_green "$line"
  rm -f "$tmp_new" 2>/dev/null || true
  if ! fetch_file "$url" "$tmp_new" || [ ! -s "$tmp_new" ]; then
    rm -f "$tmp_new" 2>/dev/null || true
    msg_warn "$(tr_text download_failed)"
    return 1
  fi
  local new_ver="" new_sz=0
  new_sz="$(wc -c < "$tmp_new" 2>/dev/null || echo 0)"
  new_ver="$(grep -m1 '^MY_VERSION=' "$tmp_new" 2>/dev/null | cut -d'"' -f2)"
  if [ "${new_sz:-0}" -le 10240 ] || ! bash -n "$tmp_new" 2>/dev/null || [ -z "$new_ver" ]; then
    rm -f "$tmp_new" 2>/dev/null || true
    msg_warn "$(tr_text script_verify_failed)"
    return 1
  fi
  # v1.0.24 (H-3): smoke-run the downloaded script before replacing
  # the installed one. `bash -n` only proves syntax; --help actually
  # executes the new script's top level and argument dispatch and
  # exits 0 with no side effects (no root, no network, no writes),
  # so a script that parses but dies at startup is caught here.
  if ! bash "$tmp_new" --help >/dev/null 2>&1; then
    rm -f "$tmp_new" 2>/dev/null || true
    msg_warn "$(tr_text script_verify_failed)"
    return 1
  fi
  # v1.0.44: verify the downloaded script against the published
  # SHA256 (sing-box.sha256 next to sing-box.sh in the repo).
  # A mismatch is refused outright. When the checksum file is not
  # in the repo yet (older release zips did not include it) the
  # upgrade proceeds as before, with a warning -- a missing
  # checksum must never break an upgrade.
  local _sha_url="" _sha_file="" _want_sha=""
  _sha_url="$(installer_sha256_url 2>/dev/null || true)"
  if [ -n "$_sha_url" ]; then
    _sha_file="${SB_TMP}/sing-box.sha256.$$"
    if fetch_file "$_sha_url" "$_sha_file" && [ -s "$_sha_file" ]; then
      _want_sha="$(awk '{print $1}' "$_sha_file" 2>/dev/null | head -1)"
      case "$_want_sha" in
        *[!0-9a-fA-F]*|"") _want_sha="" ;;
        *) [ "${#_want_sha}" -eq 64 ] || _want_sha="" ;;
      esac
    fi
    if [ -n "$_want_sha" ]; then
      if ! verify_sha256_file "$tmp_new" "$_want_sha"; then
        rm -f "$tmp_new" "$_sha_file" 2>/dev/null || true
        msg_err "$(tr_text script_sha_mismatch)"
        return 1
      fi
    else
      msg_warn "$(tr_text script_sha_missing)"
    fi
    rm -f "$_sha_file" 2>/dev/null || true
  fi
  if [ "$new_ver" = "$installed_ver" ]; then
    rm -f "$tmp_new" 2>/dev/null || true
    msg_ok "$(tr_text script_up_to_date)"
    return 0
  fi
  # v1.0.24 (H-6): refuse a downgrade. The old code only checked
  # equality, so a repo rollback silently downgraded every machine
  # to the older version. Compare with sort -V, the same as
  # print_header.
  if [ "${new_ver%% *}" != "${installed_ver%% *}" ]; then
    local hi_ver2=""
    hi_ver2="$(printf '%s\n%s\n' "${new_ver%% *}" "${installed_ver%% *}" | LC_ALL=C sort -V 2>/dev/null | tail -n1)"
    if [ "$hi_ver2" = "${installed_ver%% *}" ]; then
      rm -f "$tmp_new" 2>/dev/null || true
      local dg_line=""
      printf -v dg_line "$(tr_text script_downgrade_refused)" "$installed_ver" "$new_ver"
      msg_err "$dg_line"
      return 1
    fi
  fi
  # Back up the current script, then replace it. The backup keeps
  # the INSTALLED version in its name so an old copy can be restored.
  # The backup must succeed when an installed script exists: the
  # regen rollback below restores from it, so a silent failure here
  # would leave no way back.
  local bak="${installer}.bak-${installed_ver%% *}"
  if [ -f "$installer" ] && ! cp "$installer" "$bak" 2>/dev/null; then
    rm -f "$tmp_new" 2>/dev/null || true
    msg_err "$(tr_text script_backup_failed)"
    return 1
  fi
  # v1.0.42: keep only the most recent previous-version backup, so
  # menu 16 (restore) always restores the version right before this
  # one. Older installer.sh.bak-* files are removed. A manual upgrade
  # (copying a new sing-box.sh over installer.sh) should save the
  # same installer.sh.bak-<ver> file before overwriting it, so the
  # restore works for manual upgrades too.
  local _old_bak=""
  for _old_bak in "${installer}".bak-*; do
    [ "$_old_bak" = "$bak" ] && continue
    [ -f "$_old_bak" ] && rm -f "$_old_bak" 2>/dev/null || true
  done
  # v1.0.24 (H-3): an mv failure is a replace failure, not a
  # verification failure — say so, and clean up the temp file.
  mv "$tmp_new" "$installer" 2>/dev/null || { rm -f "$tmp_new" 2>/dev/null || true; msg_err "$(tr_text script_replace_failed)"; return 1; }
  chmod +x "$installer" 2>/dev/null || true
  # v1.0.23: regenerate with the NEW script (post_update_regen),
  # not in-process — the old in-process regeneration silently used
  # the old code (see the comment on post_update_regen). The child
  # runs the replaced installer.sh, so its functions are the new
  # version's. Its output goes to a log that is shown only on
  # failure, so a failed regen is never silent.
  local regen_bak="" regen_log="" regen_rc=0 _f=""
  regen_bak="$(mktemp -d /tmp/sing-box-regen.XXXXXX 2>/dev/null || echo "")"
  if [ -n "$regen_bak" ] && [ -d "$regen_bak" ]; then
    regen_log="${regen_bak}/regen.log"
    # Snapshot everything the regen step rewrites, so a failure can
    # put the old config back (the script itself is restored from $bak).
    mkdir -p "${regen_bak}/conf" "${regen_bak}/subscribe" 2>/dev/null || true
    [ -d "$SB_CONF_DIR" ] && cp -a "${SB_CONF_DIR}/." "${regen_bak}/conf/" 2>/dev/null || true
    [ -d "${SB_HOME}/subscribe" ] && cp -a "${SB_HOME}/subscribe/." "${regen_bak}/subscribe/" 2>/dev/null || true
    for _f in install.env selected.env ports.env; do
      [ -f "${SB_HOME}/${_f}" ] && cp -a "${SB_HOME}/${_f}" "${regen_bak}/${_f}" 2>/dev/null || true
    done
    [ -f /etc/nginx/conf.d/sing-box-sub.conf ] && cp -a /etc/nginx/conf.d/sing-box-sub.conf "${regen_bak}/sing-box-sub.conf" 2>/dev/null || true
  else
    regen_bak=""
    regen_log="/tmp/sing-box-regen.$$.log"
  fi
  # NOTE: capture $? on its own line right after the call. Do NOT
  # write `if ! bash ...; then regen_rc=$?; fi` — inside that branch
  # $? is the status of the `!` test itself (0), not the child's
  # exit code, so every failure would look like success.
  bash "$installer" --post-update >"$regen_log" 2>&1
  regen_rc=$?
  if [ "$regen_rc" -eq 2 ]; then
    # No installed configuration to regenerate (no protocols).
    # The script itself is upgraded; nothing to roll back.
    [ -n "$regen_bak" ] && rm -rf "$regen_bak" 2>/dev/null || true
    [ -z "$regen_bak" ] && rm -f "$regen_log" 2>/dev/null || true
    local done_line=""
    printf -v done_line "$(tr_text script_updated_no_state)" "$new_ver"
    msg_ok "$done_line"
    return 0
  fi
  if [ "$regen_rc" -ne 0 ]; then
    # Show why it failed — never swallow the reason.
    if [ -s "$regen_log" ]; then
      tail -20 "$regen_log"
    fi
    # Put the old config back first, then the old script, then
    # reload so the running services match the restored files.
    if [ -n "$regen_bak" ] && [ -d "$regen_bak" ] && [ -n "$SB_CONF_DIR" ] && [ -n "$SB_HOME" ]; then
      rm -rf "$SB_CONF_DIR" "${SB_HOME}/subscribe" 2>/dev/null || true
      mkdir -p "$SB_CONF_DIR" "${SB_HOME}/subscribe" 2>/dev/null || true
      cp -a "${regen_bak}/conf/." "$SB_CONF_DIR/" 2>/dev/null || true
      cp -a "${regen_bak}/subscribe/." "${SB_HOME}/subscribe/" 2>/dev/null || true
      for _f in install.env selected.env ports.env; do
        if [ -f "${regen_bak}/${_f}" ]; then
          cp -a "${regen_bak}/${_f}" "${SB_HOME}/${_f}" 2>/dev/null || true
        else
          rm -f "${SB_HOME}/${_f}" 2>/dev/null || true
        fi
      done
      if [ -f "${regen_bak}/sing-box-sub.conf" ]; then
        cp -a "${regen_bak}/sing-box-sub.conf" /etc/nginx/conf.d/sing-box-sub.conf 2>/dev/null || true
      else
        rm -f /etc/nginx/conf.d/sing-box-sub.conf 2>/dev/null || true
      fi
    fi
    if [ -f "$bak" ]; then
      cp -a "$bak" "$installer" 2>/dev/null || true
      chmod +x "$installer" 2>/dev/null || true
    fi
    svc reload sing-box 2>/dev/null || svc restart sing-box 2>/dev/null || true
    svc reload nginx 2>/dev/null || true
    msg_warn "$(tr_text regen_rolled_back)"
    [ -n "$regen_bak" ] && rm -rf "$regen_bak" 2>/dev/null || true
    [ -z "$regen_bak" ] && rm -f "$regen_log" 2>/dev/null || true
    return 1
  fi
  [ -n "$regen_bak" ] && rm -rf "$regen_bak" 2>/dev/null || true
  local done_line=""
  printf -v done_line "$(tr_text script_updated)" "$new_ver"
  msg_ok "$done_line"
}
# v1.0.42 (new): restore the previous script version from the local
# backup (menu 16). Local-only: it never downloads anything and never
# contacts the repo, so it works offline. The backup is the
# installer.sh.bak-<ver> file that update_script() saves before
# replacing installer.sh (a manual upgrade should save the same file
# before overwriting installer.sh). Only the most recent previous
# version is kept, so there is nothing to choose — one confirm and
# it restores. If the regen fails, the current script and config are
# put back (same snapshot pattern as update_script).
restore_prev_version() {
  local installer="${SB_HOME}/installer.sh"
  local bak="" bak_ver="" _b=""
  # Only one backup is kept by update_script, but tolerate leftovers
  # from older versions: pick the newest by modification time.
  for _b in "${installer}".bak-*; do
    [ -f "$_b" ] || continue
    if [ -z "$bak" ] || [ "$_b" -nt "$bak" ]; then
      bak="$_b"
    fi
  done
  if [ -z "$bak" ]; then
    msg_warn "$(tr_text restore_no_backup)"
    return 0
  fi
  bak_ver="$(grep -m1 '^MY_VERSION=' "$bak" 2>/dev/null | cut -d'"' -f2)"
  [ -z "$bak_ver" ] && bak_ver="$(basename "$bak" | sed 's/.*\.bak-//')"
  local cur_ver=""
  cur_ver="$(grep -m1 '^MY_VERSION=' "$installer" 2>/dev/null | cut -d'"' -f2)"
  [ -z "$cur_ver" ] && cur_ver="$MY_VERSION"
  if [ "$bak_ver" = "$cur_ver" ]; then
    msg_warn "$(tr_text restore_no_backup)"
    return 0
  fi
  local confirm_line=""
  printf -v confirm_line "$(tr_text restore_confirm)" "$bak_ver"
  if ! ask_yes_no "$confirm_line" n; then
    return 0
  fi
  # Snapshot the current script and everything the regen rewrites,
  # so a failed regen can put it all back (same pattern as
  # update_script).
  local tmpdir="" regen_log="" regen_rc=0 _f=""
  tmpdir="$(mktemp -d /tmp/sing-box-restore.XXXXXX 2>/dev/null || echo "")"
  if [ -z "$tmpdir" ] || [ ! -d "$tmpdir" ]; then
    msg_err "$(tr_text restore_failed)"
    return 1
  fi
  regen_log="${tmpdir}/regen.log"
  if ! cp -a "$installer" "${tmpdir}/installer.sh" 2>/dev/null; then
    rm -rf "$tmpdir" 2>/dev/null || true
    msg_err "$(tr_text restore_failed)"
    return 1
  fi
  mkdir -p "${tmpdir}/conf" "${tmpdir}/subscribe" 2>/dev/null || true
  [ -d "$SB_CONF_DIR" ] && cp -a "${SB_CONF_DIR}/." "${tmpdir}/conf/" 2>/dev/null || true
  [ -d "${SB_HOME}/subscribe" ] && cp -a "${SB_HOME}/subscribe/." "${tmpdir}/subscribe/" 2>/dev/null || true
  for _f in install.env selected.env ports.env; do
    [ -f "${SB_HOME}/${_f}" ] && cp -a "${SB_HOME}/${_f}" "${tmpdir}/${_f}" 2>/dev/null || true
  done
  [ -f /etc/nginx/conf.d/sing-box-sub.conf ] && cp -a /etc/nginx/conf.d/sing-box-sub.conf "${tmpdir}/sing-box-sub.conf" 2>/dev/null || true
  local run_line=""
  printf -v run_line "$(tr_text restore_running)" "$bak_ver"
  c_green "$run_line"
  if ! cp "$bak" "$installer" 2>/dev/null; then
    rm -rf "$tmpdir" 2>/dev/null || true
    msg_err "$(tr_text restore_failed)"
    return 1
  fi
  chmod +x "$installer" 2>/dev/null || true
  bash "$installer" --post-update >"$regen_log" 2>&1
  regen_rc=$?
  if [ "$regen_rc" -ne 0 ] && [ "$regen_rc" -ne 2 ]; then
    if [ -s "$regen_log" ]; then
      tail -20 "$regen_log"
    fi
    # Put the old config back first, then the current script, then
    # reload so the running services match the restored files.
    if [ -n "$SB_CONF_DIR" ] && [ -n "$SB_HOME" ]; then
      rm -rf "$SB_CONF_DIR" "${SB_HOME}/subscribe" 2>/dev/null || true
      mkdir -p "$SB_CONF_DIR" "${SB_HOME}/subscribe" 2>/dev/null || true
      cp -a "${tmpdir}/conf/." "$SB_CONF_DIR/" 2>/dev/null || true
      cp -a "${tmpdir}/subscribe/." "${SB_HOME}/subscribe/" 2>/dev/null || true
      for _f in install.env selected.env ports.env; do
        if [ -f "${tmpdir}/${_f}" ]; then
          cp -a "${tmpdir}/${_f}" "${SB_HOME}/${_f}" 2>/dev/null || true
        else
          rm -f "${SB_HOME}/${_f}" 2>/dev/null || true
        fi
      done
      if [ -f "${tmpdir}/sing-box-sub.conf" ]; then
        cp -a "${tmpdir}/sing-box-sub.conf" /etc/nginx/conf.d/sing-box-sub.conf 2>/dev/null || true
      else
        rm -f /etc/nginx/conf.d/sing-box-sub.conf 2>/dev/null || true
      fi
    fi
    cp -a "${tmpdir}/installer.sh" "$installer" 2>/dev/null || true
    chmod +x "$installer" 2>/dev/null || true
    svc reload sing-box 2>/dev/null || svc restart sing-box 2>/dev/null || true
    svc reload nginx 2>/dev/null || true
    rm -rf "$tmpdir" 2>/dev/null || true
    msg_err "$(tr_text restore_failed)"
    return 1
  fi
  rm -rf "$tmpdir" 2>/dev/null || true
  local done_line=""
  printf -v done_line "$(tr_text restore_done)" "$bak_ver"
  msg_ok "$done_line"
  return 0
}
# ---------------------------------------------------------------------------
# v1.0.41 (new): manual tunnel test (menu 14). On-demand
# only — it never runs on menu open and never changes anything
# (no restart, no config change, no domain or port change). It
# fetches the admin subscription through the tunnel domain
# (HTTP 200 = alive); on failure it also checks the argo journal
# (last 24h) for "Tunnel not found" as a secondary signal. It
# only reports the result; if the tunnel is dead the user
# reconfigures it manually from menu 5.
test_try_tunnel() {
  local domain="${WIZ_ARGO_DOMAIN:-}"
  local kind="${WIZ_ARGO:-no}"
  if { [ "$kind" != "try" ] && [ "$kind" != "token" ]; } || [ -z "$domain" ]; then
    msg_warn "$(tr_text try_tunnel_not_enabled)"
    return 0
  fi
  local url="https://${domain}/sub"
  [ -n "${WIZ_UUID:-}" ] && url="https://${domain}/${WIZ_UUID}/sub"
  local code="000"
  if command -v curl >/dev/null 2>&1; then
    code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$url" 2>/dev/null || echo 000)"
  fi
  local line=""
  if [ "$code" = "200" ]; then
    if [ "$kind" = "try" ]; then
      printf -v line "$(tr_text try_tunnel_alive_try)" "$domain"
    else
      printf -v line "$(tr_text try_tunnel_alive_fixed)" "$domain"
    fi
    msg_ok "$line"
    return 0
  fi
  # Fetch failed: secondary signal from the argo journal.
  local log_dead=0
  if command -v journalctl >/dev/null 2>&1 && journalctl -u argo --since "24 hours ago" --no-pager 2>/dev/null | grep -q "Tunnel not found"; then
    log_dead=1
  fi
  if [ "$kind" = "try" ]; then
    printf -v line "$(tr_text try_tunnel_dead_try)" "$domain"
  else
    printf -v line "$(tr_text try_tunnel_dead_fixed)" "$domain"
  fi
  msg_err "$line"
  [ "$log_dead" = "1" ] && msg_warn "$(tr_text try_tunnel_log_dead)"
  msg_warn "$(tr_text try_tunnel_goto_menu5)"
  return 0
}
# ---------------------------------------------------------------------------
# 18. Uninstall
# ---------------------------------------------------------------------------
run_uninstall() {
  refresh_status
  if [ "$IS_INSTALLED" = "0" ] && [ ! -d "$SB_HOME" ]; then
    msg_err "$(tr_text not_installed)"
    return 1
  fi
  svc stop sing-box 2>/dev/null || true
  svc stop argo 2>/dev/null || true
  svc disable sing-box 2>/dev/null || true
  svc disable argo 2>/dev/null || true
  remove_hopping_nat
  # v1.0.24 (H-17): remove firewall rules from the state file first
  # (single ports and hopping ranges), then the legacy per-port list
  # as fallback, and persist the removal.
  firewall_purge_state 2>/dev/null || true
  if [ -s "$SB_FIREWALL_PORTS_FILE" ]; then
    while IFS='/' read -r p pr; do [ -n "$p" ] && remove_port_rule "$p" "${pr:-tcp}"; done < "$SB_FIREWALL_PORTS_FILE"
  fi
  firewall_persist 2>/dev/null || true
  # Original behaviour: no "are you sure" prompt for the uninstall
  # itself. Instead it asks whether to also remove the nginx package
  # and fcgiwrap / spawn-fcgi (both default to keep). The package
  # removal runs in the background, as in the original.
  if [ "$QUIET_INSTALL" -eq 0 ]; then
    local pkgs=()
    if command -v nginx >/dev/null 2>&1 && [ -s /etc/nginx/conf.d/sing-box-sub.conf ]; then
      local rm_nginx=""
      ask_prompt "$(tr_text remove_nginx)" rm_nginx
      case "${rm_nginx,,}" in y|yes) pkgs+=(nginx) ;; esac
    fi
    if command -v fcgiwrap >/dev/null 2>&1 || command -v spawn-fcgi >/dev/null 2>&1; then
      local rm_fcgi=""
      ask_prompt "$(tr_text remove_fcgi)" rm_fcgi
      case "${rm_fcgi,,}" in y|yes) pkgs+=(fcgiwrap spawn-fcgi) ;; esac
    fi
    if [ "${#pkgs[@]}" -gt 0 ]; then
      local log="/tmp/sing-box-uninstall.log"
      : > "$log"
      nohup sh -c 'if command -v apt-get >/dev/null 2>&1; then apt-get remove -y "$@"; elif command -v dnf >/dev/null 2>&1; then dnf remove -y "$@"; elif command -v yum >/dev/null 2>&1; then yum remove -y "$@"; elif command -v apk >/dev/null 2>&1; then apk del "$@"; elif command -v pacman >/dev/null 2>&1; then pacman -Rns --noconfirm "$@"; fi' sh "${pkgs[@]}" >"$log" 2>&1 </dev/null &
    fi
  fi
  # v1.0.24 (P0-8): remove the Argo sync timer too, or it keeps
  # firing every 5 minutes against the deleted installer.sh.
  if command -v systemctl >/dev/null 2>&1; then
    systemctl disable --now sb-sync-argo.timer 2>/dev/null || true
    systemctl disable --now sb-sync-argo.service 2>/dev/null || true
  fi
  rm -f "${SB_SYNC_TIMER_DIR:-/etc/systemd/system}/sb-sync-argo.service" "${SB_SYNC_TIMER_DIR:-/etc/systemd/system}/sb-sync-argo.timer"
  # OpenRC has no equivalent timer (install_argo_sync_timer is
  # systemd-only); clean up only if one somehow exists.
  if [ -e /etc/init.d/sb-sync-argo ]; then
    rc-update del sb-sync-argo default 2>/dev/null || true
    rm -f /etc/init.d/sb-sync-argo
  fi
  rm -f /etc/systemd/system/sing-box.service /etc/systemd/system/argo.service
  rm -f /etc/init.d/sing-box /etc/init.d/argo
  command -v systemctl >/dev/null 2>&1 && systemctl daemon-reload 2>/dev/null || true
  rm -f /etc/nginx/conf.d/sing-box-sub.conf
  svc reload nginx 2>/dev/null || true
  # v1.0.24 (P0-8): remove the helper binaries this installer
  # downloaded too — cloudflared (Argo) and wgcf (WARP). The timer
  # above is already gone, so nothing will try to use them again.
  # Note: if ArgoX / sba use the same /usr/local/bin/cloudflared
  # path, reinstall them after this uninstall.
  rm -f /usr/local/bin/cloudflared /usr/local/bin/wgcf
  rm -rf "$SB_HOME" /usr/local/bin/sb /usr/local/bin/cj
  msg_ok "$(tr_text uninstall_done)"
}
# ---------------------------------------------------------------------------
# 19. Toggle helpers for -s / -a
# ---------------------------------------------------------------------------
toggle_service() {
  local name="$1" label="$2"
  refresh_status
  if svc_is_active "$name"; then
    svc stop "$name"; svc disable "$name"
    sleep 1
    svc_is_active "$name" && msg_err "$label $(tr_text service_failed)" || msg_ok "$label $(tr_text service_stopped)"
  else
    svc enable "$name"; svc start "$name"
    sleep 2
    if svc_is_active "$name"; then
      msg_ok "$label $(tr_text service_started)"
      if [ "$name" = "argo" ] && load_install_env 2>/dev/null; then
        # v1.0.24 (Batch B, P0-9): enabling Argo must refresh the
        # tunnel domain and re-export, not leave it to the
        # 5-minute timer. Try tunnels get a new domain on every
        # restart; fixed tunnels re-detect theirs from the log.
        if [ "${WIZ_ARGO:-}" = "try" ]; then
          local d=""; d="$(wait_try_domain || true)"
          if [ -n "$d" ]; then WIZ_ARGO_DOMAIN="$d"; save_install_env; else msg_warn "$(tr_text argo_try_failed)"; WIZ_ARGO_DOMAIN=""; save_install_env; fi
        elif [ "${WIZ_ARGO:-}" = "token" ]; then
          resolve_fixed_domain >/dev/null || true
          save_install_env
        fi
        export_list >/dev/null 2>&1 || true
      fi
    else
      msg_err "$label $(tr_text service_failed)"
    fi
  fi
}
run_speed_test() {
  # Original behaviour: run the tcpx.sh helper directly. Kernel upgrade,
  # BBR install, DD script and speed test all live in that script.
  # v1.0.44: no longer download-and-execute in one step with the
  # certificate check disabled. Download with certificate
  # verification, syntax-check the file first, then run it.
  local _tcpx="${SB_TMP}/tcpx.sh" _rc=0
  if ! fetch_file "https://raw.githubusercontent.com/ylx2016/Linux-NetSpeed/master/tcpx.sh" "$_tcpx" || [ ! -s "$_tcpx" ] || ! bash -n "$_tcpx" 2>/dev/null; then
    rm -f "$_tcpx" 2>/dev/null || true
    msg_warn "$(tr_text download_failed)"
    return 1
  fi
  # Keep the helper's exit code: the cleanup below must not
  # overwrite it (the old one-liner returned the helper's status).
  bash "$_tcpx" || _rc=$?
  rm -f "$_tcpx" 2>/dev/null || true
  return "$_rc"
}

# ---------------------------------------------------------------------------
# 20. Menus
# ---------------------------------------------------------------------------
# Traffic counters from the clash_api, best effort. Returns "↓ X ↑ Y"
# or an empty string when the API is not reachable.
traffic_summary() {
  local port stats down up
  port="$(cat "${SB_HOME}/clash_api_port" 2>/dev/null || echo 9090)"
  stats="$(curl -fsSL --max-time 3 "http://127.0.0.1:${port}/traffic" 2>/dev/null || true)"
  [ -n "$stats" ] || return 0
  # The clash_api /traffic endpoint returns {"up": N, "down": N};
  # older drafts used downloadTotal / uploadTotal, so accept both.
  down="$(printf '%s' "$stats" | grep -oE '"(down|downloadTotal)"[[:space:]]*:[[:space:]]*[0-9]+' | grep -oE '[0-9]+$' | head -1)"
  up="$(printf '%s' "$stats" | grep -oE '"(up|uploadTotal)"[[:space:]]*:[[:space:]]*[0-9]+' | grep -oE '[0-9]+$' | head -1)"
  if [ -n "$down" ] || [ -n "$up" ]; then
    printf '  ↓%s ↑%s' "$(human_bytes "${down:-0}")" "$(human_bytes "${up:-0}")"
  fi
}
# v1.0.16: tunnel type label for the Argo status line, e.g.
# "(固定隧道 tunnel.example.com)" or "(临时隧道 xxx.trycloudflare.com)".
# Reads the live WIZ_ARGO / WIZ_ARGO_DOMAIN from install.env (never
# a hardcoded string). Empty when Argo is off or has no domain.
argo_tunnel_label() {
  local argo="" domain=""
  if [ -s "${SB_HOME}/install.env" ]; then
    argo="$(grep '^WIZ_ARGO=' "${SB_HOME}/install.env" 2>/dev/null | cut -d"'" -f2)"
    domain="$(grep '^WIZ_ARGO_DOMAIN=' "${SB_HOME}/install.env" 2>/dev/null | cut -d"'" -f2)"
  fi
  [ -n "$argo" ] || argo="${WIZ_ARGO:-}"
  [ -n "$domain" ] || domain="${WIZ_ARGO_DOMAIN:-}"
  case "$argo" in
    token) [ -n "$domain" ] && printf '(%s %s)' "$(tr_text tunnel_fixed)" "$domain" ;;
    try) [ -n "$domain" ] && printf '(%s %s)' "$(tr_text tunnel_try)" "$domain" ;;
  esac
}
print_header() {
  clear
  printf '================================================================================\n'
  # v1.0.21: show the INSTALLED script version, not the running
  # one. The one-liner runs the latest script from GitHub, so
  # $MY_VERSION is always the newest — showing it made an old
  # install look upgraded (menu 13 bug #2: "没更新成功怎么能显示
  # 新版本号呢"). Read the installed version from installer.sh;
  # only a fresh install (no installer.sh yet) falls back to
  # $MY_VERSION. When the running copy is newer than the
  # installed one, say so plainly instead of pretending the
  # upgrade already happened.
  local shown_ver="$MY_VERSION" installed_ver="" running_newer=0
  if [ -r "${SB_HOME}/installer.sh" ]; then
    installed_ver="$(grep -m1 '^MY_VERSION=' "${SB_HOME}/installer.sh" 2>/dev/null | cut -d'"' -f2)"
  fi
  if [ -n "$installed_ver" ]; then
    shown_ver="$installed_ver"
    if [ "$installed_ver" != "$MY_VERSION" ]; then
      local hi_ver=""
      hi_ver="$(printf '%s\n%s\n' "${installed_ver%% *}" "${MY_VERSION%% *}" | LC_ALL=C sort -V 2>/dev/null | tail -n1)"
      [ "$hi_ver" = "${MY_VERSION%% *}" ] && running_newer=1
    fi
  fi
  c_green " $(tr_text script_version): $shown_ver"
  if [ "$running_newer" = "1" ]; then
    local upd_line=""
    printf -v upd_line "$(tr_text script_update_available)" "$MY_VERSION"
    c_yellow " $upd_line"
  fi
  c_green " $(tr_text new_features): $(tr_text new_features_list)"
  c_green " $(tr_text system_info):"
  printf -v line '\t%s: %s' "$(tr_text os_label)" "$SYS_PRETTY"; c_green "$line"
  printf '\n'
  printf -v line '\t%s: %s' "$(tr_text kernel_label)" "$(uname -r)"; c_green "$line"
  printf '\n'
  printf -v line '\t%s: %s' "$(tr_text arch_label)" "$ARCH_RAW"; c_green "$line"
  printf '\n'
  printf -v line '\t%s: %s' "$(tr_text virt_label)" "$VIRT_KIND"; c_green "$line"
  printf '\n'
  # v1.0.20: provider_for_ip prints provider and country on two
  # lines. The IPv4 line is column-aligned (IP, country,
  # (provider)); IPv6 keeps the v1.0.19 "(provider country)" shape.
  local provider="" country="" ip6_extra="" provider_info=""
  provider_info="$(provider_for_ip "$WAN4")"
  provider="$(printf '%s' "$provider_info" | sed -n '1p' 2>/dev/null)"
  country="$(printf '%s' "$provider_info" | sed -n '2p' 2>/dev/null)"
  if [ -n "$provider" ]; then
    [ -n "$WAN6" ] && ip6_extra=" ($provider${country:+ $country})"
  fi
  if [ -n "$WAN4" ] && [ -n "$provider" ] && [ -n "$country" ]; then
    printf -v line '\tIPv4: %-20s %-15s (%s) %s' "$WAN4" "$country" "$provider" "$WARP4"
  elif [ -n "$provider" ]; then
    printf -v line '\tIPv4: %s (%s) %s' "$WAN4" "$provider" "$WARP4"
  else
    printf -v line '\tIPv4: %s %s' "$WAN4" "$WARP4"
  fi
  c_green "$line"
  printf '\n'
  printf -v line '\tIPv6: %s%s %s' "$WAN6" "$ip6_extra" "$WARP6"; c_green "$line"
  printf '\n'
  local sb_mem argo_mem nginx_mem traffic line
  sb_mem="$(svc_memory sing-box)"
  argo_mem="$(svc_memory argo)"
  nginx_mem="$(svc_memory nginx)"
  # v1.0.30: label the memory figure as "内存占用" after the version
  # number (display only; the value and the measurement are
  # unchanged). The version column is padded so the label — and the
  # MB value after it — starts at the same column on all three
  # lines. No label when there is no figure (service stopped /
  # not installed).
  local sb_mem_label="" argo_mem_label="" nginx_mem_label=""
  [ -n "$sb_mem" ] && sb_mem_label="内存占用 "
  [ -n "$argo_mem" ] && argo_mem_label="内存占用 "
  [ -n "$nginx_mem" ] && nginx_mem_label="内存占用 "
  traffic="$(traffic_summary)"
  printf -v line '\tSing-box: %-11s %-18s %s%s%s' "$(status_word "$SB_RUNNING")" "${SB_VERSION_INSTALLED:-$(tr_text status_not_installed)}" "$sb_mem_label" "$sb_mem" "$traffic"; c_green "$line"
  printf '\n'
  local tunnel_label="" argo_extra=""
  tunnel_label="$(argo_tunnel_label)"
  [ -n "$tunnel_label" ] && argo_extra=" $tunnel_label"
  printf -v line '\tArgo:     %-11s %-18s %s%s%s' "$(status_word "$ARGO_RUNNING")" "${ARGO_VERSION_INSTALLED:-$(tr_text status_not_installed)}" "$argo_mem_label" "$argo_mem" "$argo_extra"; c_green "$line"
  printf '\n'
  printf -v line '\tNginx:    %-11s %-18s %s%s' "$(status_word "$NGINX_RUNNING")" "${NGINX_VERSION_INSTALLED:-$(tr_text status_not_installed)}" "$nginx_mem_label" "$nginx_mem"; c_green "$line"
  printf '================================================================================\n\n'
}
# Display word for a service state (running / stopped /
# not-installed). Only the display is translated; the
# SB_RUNNING / ARGO_RUNNING / NGINX_RUNNING variables keep their
# English values because other code compares them to "running".
status_word() {
  case "$1" in
    running) tr_text status_running ;;
    stopped) tr_text status_stopped ;;
    not-installed) tr_text status_not_installed ;;
    *) printf '%s' "$1" ;;
  esac
}
# Dynamic open/close label for the installed menu: running services
# show "Close ...", stopped ones show "Open ...".
toggle_label() {
  local svc_name="$1"
  if [ "$svc_name" = "sing-box" ]; then
    if [ "$SB_RUNNING" = "running" ]; then tr_text close_sb; else tr_text open_sb; fi
  else
    if [ "$ARGO_RUNNING" = "running" ]; then tr_text close_argo; else tr_text open_argo; fi
  fi
}
# Cumulative run counter, like the reference script (v1.0.15): one
# count per interactive main-menu display. Single-action flags
# (cj -n, cj -s, ...) exit in parse_args and never reach main_menu,
# so they are not counted. The file is data under $SB_HOME, so it
# survives script updates. A missing or damaged file starts at 1;
# an unwritable file is skipped silently and never breaks the menu.
bump_run_count() {
  local f="${SB_HOME}/run_count" cur=0
  RUN_COUNT=1
  if [ -s "$f" ]; then
    cur="$(cat "$f" 2>/dev/null || echo 0)"
    [[ "$cur" =~ ^[0-9]+$ ]] || cur=0
  fi
  RUN_COUNT=$((cur + 1))
  printf '%s\n' "$RUN_COUNT" > "$f" 2>/dev/null || true
}
# Print the counter right-aligned on its own line (terminal width,
# fallback 80 when the width cannot be determined).
print_run_count() {
  [ -n "${RUN_COUNT:-}" ] || return 0
  local text width nbytes nchars wide pad
  printf -v text "$(tr_text run_count_total)" "$RUN_COUNT"
  width="$(tput cols 2>/dev/null || echo 80)"
  [[ "$width" =~ ^[0-9]+$ ]] || width=80
  # Display width: a CJK char is 3 bytes but 1 char and 2 columns.
  # (bytes-chars)/2 counts them; in a non-UTF-8 locale bytes==chars
  # and this degrades to plain byte alignment.
  nbytes="$(printf '%s' "$text" | wc -c)"
  nchars="$(printf '%s' "$text" | wc -m)"
  wide=$(( (nbytes - nchars) / 2 ))
  pad=$((width - nchars - wide))
  [ "$pad" -lt 0 ] && pad=0
  printf '%*s%s\n' "$pad" "" "$text"
}
# ---------------------------------------------------------------------------
# 15c. Customer node management submenu (v1.0.27, menu item 14)
# ---------------------------------------------------------------------------
# List customers with their status. Enabled = （启用） in green,
# disabled = （已停用） in red, both in full-width parentheses.
# The labels and colors are user-specified; do not change them.
customer_list_status() {
  load_customers
  local i
  for i in "${!CUST_NAMES[@]}"; do
    if [ "${CUST_ENABLED[$i]:-1}" = "1" ]; then
      printf '\033[33m\033[01m  %s) %s\033[0m\033[32m\033[01m%s\033[0m\n' "$((i + 1))" "${CUST_NAMES[$i]}" "（启用）"
    else
      printf '\033[33m\033[01m  %s) %s\033[0m\033[31m\033[01m%s\033[0m\n' "$((i + 1))" "${CUST_NAMES[$i]}" "（已停用）"
    fi
  done
}
# Pick a customer by number (1-based). Sets PICKED_IDX (0-based) on
# success; returns 1 when there are no customers or the pick is bad.
# The index is passed via the global (not stdout) so the printed
# customer list and prompt do not pollute a command substitution.
customer_pick() {
  load_customers
  if [ "${#CUST_NAMES[@]}" -eq 0 ]; then
    msg_warn "暂无客户，请先添加客户。"
    return 1
  fi
  customer_list_status
  local pick=""
  ask_prompt "请选择客户 [1-${#CUST_NAMES[@]}]:" pick
  if [[ "$pick" =~ ^[0-9]+$ ]] && [ "$pick" -ge 1 ] && [ "$pick" -le "${#CUST_NAMES[@]}" ]; then
    PICKED_IDX=$((pick - 1))
    return 0
  fi
  msg_warn "$(tr_text invalid_choice)"
  return 1
}
# Installed protocol names, comma-separated (for display).
# With a customer index given (v1.0.37), only the protocols that
# customer gets; without it, all installed protocols. v1.0.39:
# all 19 protocol types, not just CF.
customer_cf_names() {
  local ci="${1:-}"
  local -a names=()
  local idx
  for idx in "${SELECTED_IDX[@]}"; do
    [ -n "$ci" ] && ! cust_has_proto "$ci" "${PROTO_TAGS[$idx]}" && continue
    names+=("${PROTO_NAMES[$idx]}")
  done
  printf '%s' "$(IFS='、'; printf '%s' "${names[*]}")"
}
# v1.0.37: let the user pick which protocols a customer gets.
# v1.0.39: all 19 protocol types, installed or not — uninstalled
# ones are marked "（未安装）" and installed on the server first
# when picked (see cust_install_protocols, called by customer_add
# / customer_modify_nodes). Prints the numbered list and reads
# numbers separated by spaces; empty input = all installed.
# Sets PICKED_PROTOS (comma-separated PROTO_TAGs, or "" for all)
# and PICKED_NEW_IDX (space-separated indices of picked protocols
# not yet installed, "" when none). Returns 0 on success.
cust_pick_protos() {
  local -a all_idx=()
  local idx
  for idx in "${!PROTO_NAMES[@]}"; do all_idx+=("$idx"); done
  c_yellow "$(tr_text cust_pick_protos)"
  local n
  for n in "${!all_idx[@]}"; do
    if proto_selected "${all_idx[$n]}"; then
      c_yellow "  $((n + 1))) ${PROTO_NAMES[${all_idx[$n]}]}"
    else
      c_yellow "  $((n + 1))) ${PROTO_NAMES[${all_idx[$n]}]}$(tr_text cust_not_installed)"
    fi
  done
  local ans=""
  while true; do
    ask_prompt "$(tr_text cust_pick_protos_hint)" ans
    ans="$(printf '%s' "$ans" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    if [ -z "$ans" ]; then
      PICKED_PROTOS=""
      PICKED_NEW_IDX=""
      return 0
    fi
    local ok=1 seen="" tag
    local -a picked_tags=() picked_new=()
    local tok
    for tok in $ans; do
      if [[ "$tok" =~ ^[0-9]+$ ]] && [ "$tok" -ge 1 ] && [ "$tok" -le "${#all_idx[@]}" ]; then
        idx="${all_idx[$((tok - 1))]}"
        tag="${PROTO_TAGS[$idx]}"
        case ",$seen," in
          *",$tag,"*) ;;
          *) picked_tags+=("$tag"); seen="${seen:+$seen,}$tag"
             proto_selected "$idx" || picked_new+=("$idx") ;;
        esac
      else
        ok=0; break
      fi
    done
    if [ "$ok" = "1" ] && [ "${#picked_tags[@]}" -gt 0 ]; then
      PICKED_PROTOS="$(IFS=','; printf '%s' "${picked_tags[*]}")"
      PICKED_NEW_IDX="${picked_new[*]}"
      return 0
    fi
    msg_warn "$(tr_text cust_invalid_numbers)"
    note_bad_input
  done
}
# Subscription URL for a customer UUID (direct + tunnel when set).
# v1.0.43: look up a customer's display name by UUID from the
# loaded customer arrays (used when the name was not passed in).
# Prints nothing and returns 1 when not found.
cust_name_for_uuid() {
  local _u="$1" _j
  [ -n "${CUST_UUIDS[*]:-}" ] || return 1
  for _j in "${!CUST_UUIDS[@]}"; do
    if [ "${CUST_UUIDS[$_j]}" = "$_u" ]; then printf '%s' "${CUST_NAMES[$_j]}"; return 0; fi
  done
  return 1
}
customer_sub_url() {
  local cuuid="$1" _cname="${2:-}"
  # v1.0.43: the fragment is "#<server-name>-<customer-name>".
  if [ -z "$_cname" ]; then _cname="$(cust_name_for_uuid "$cuuid" 2>/dev/null || true)"; fi
  local server="$WIZ_SERVER_ADDR" port="${WIZ_NGINX_PORT:-8080}"
  local _frag
  _frag="$(customer_sub_fragment "$_cname")"
  if [ -n "${WIZ_ARGO_DOMAIN:-}" ]; then
    printf 'https://%s/%s/sub%s' "$WIZ_ARGO_DOMAIN" "$cuuid" "$_frag"
  else
    printf 'http://%s:%s/%s/sub%s' "$server" "$port" "$cuuid" "$_frag"
  fi
}
# v1.0.43: direct (non-tunnel) form of a customer's subscription
# URL, with the same "#<server-name>-<customer-name>" fragment.
customer_sub_url_direct() {
  local cuuid="$1" _cname="${2:-}"
  if [ -z "$_cname" ]; then _cname="$(cust_name_for_uuid "$cuuid" 2>/dev/null || true)"; fi
  local server="$WIZ_SERVER_ADDR" port="${WIZ_NGINX_PORT:-8080}"
  printf 'http://%s:%s/%s/sub%s' "$server" "$port" "$cuuid" "$(customer_sub_fragment "$_cname")"
}
# Print a compact terminal QR code of a customer's subscription URL
# (v1.0.27). Same idea as the admin's Subscription QR in export_list,
# but smaller: lowest error correction (L) and a 1-module margin keep
# the version-3 code to ~31x15 terminal cells for a ~62-char URL.
# The QR encodes the subscription URL itself (tunnel URL when set),
# so any client that scans subscription QRs (Shadowrocket, Clash,
# V2RayNG, Sing-box, ...) can import the customer's nodes. The label
# line is yellow + bold (menu text); the QR block itself is
# monochrome qrencode output, left as-is. Skipped with a short note
# if qrencode is missing (never fails the flow).
print_customer_qr() {
  local cuuid="$1" url
  url="$(customer_sub_url "$cuuid" "${2:-}")"
  [ -n "$url" ] || return 0
  if command -v qrencode >/dev/null 2>&1; then
    c_yellow '  订阅二维码：'
    qrencode -t ANSIUTF8 -l L -m 1 "$url" 2>/dev/null || true
  else
    c_yellow '  （订阅二维码需安装 qrencode，当前未安装。）'
  fi
}
customer_add() {
  # v1.0.27: customer names are display labels only. They support
  # Chinese and common symbols (parentheses （）()【】, - _ 、，。！？ ...).
  # Only the file delimiter |, newlines and control characters are
  # rejected. Names are limited to 20 CHARACTERS (not bytes, so 20
  # Chinese characters are allowed). On invalid input show a clear
  # error and prompt again (never truncate silently). The name is
  # never used in a URL, filename or JSON key (the subscription URL
  # uses the customer's UUID), so non-ASCII names cannot break
  # parsing, the menu or subscription generation.
  local name="" i dup
  while true; do
    ask_line "请输入客户名称 (如 A，最多 20 个字符)：" name
    name="$(printf '%s' "$name" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    if [ -z "$name" ]; then
      msg_warn "客户名称不能为空，请重新输入。"
      note_bad_input
      continue
    fi
    local _nlen
    _nlen="$(utf8_len "$name")"
    if [ "$_nlen" -gt 20 ]; then
      msg_warn "客户名称不能超过 20 个字符（当前 ${_nlen} 个），请重新输入。"
      note_bad_input
      continue
    fi
    if [[ "$name" == *"|"* ]]; then
      msg_warn "客户名称不能包含 | ，请重新输入。"
      note_bad_input
      continue
    fi
    if [[ "$name" =~ [[:cntrl:]] ]]; then
      msg_warn "客户名称不能包含控制字符，请重新输入。"
      note_bad_input
      continue
    fi
    load_customers
    dup=0
    for i in "${!CUST_NAMES[@]}"; do
      if [ "${CUST_NAMES[$i]}" = "$name" ]; then dup=1; break; fi
    done
    if [ "$dup" = "1" ]; then
      msg_warn "客户 $name 已存在，请换一个名称重新输入。"
      note_bad_input
      continue
    fi
    break
  done
  c_yellow "正在为客户 $name 生成凭证..."
  # v1.0.37: pick which protocols this customer gets (Enter = all).
  # v1.0.39: all 19 protocol types; a picked type not installed on
  # the server is installed first (menu 9 install path) before the
  # record is saved. The pick happens before the record is saved.
  local cprotos=""
  if ! cust_pick_protos; then
    return 1
  fi
  cprotos="$PICKED_PROTOS"
  if [ -n "${PICKED_NEW_IDX:-}" ]; then
    local -a _new_idx=(${PICKED_NEW_IDX})
    if ! cust_install_protocols "${_new_idx[@]}"; then
      return 1
    fi
  fi
  local cuuid ctp chy2 ctuic css css2022 css256
  cuuid="$(make_uuid)"
  ctp="$(make_password 16)"
  # v1.0.39: per-customer passwords for the direct protocols
  # (Hy2/TUIC via make_password; Shadowsocks keys via the SS key
  # generators — never make_password for SS keys, it produces
  # invalid Shadowsocks 2022 keys, see v1.0.26).
  chy2="$(make_password 16)"
  ctuic="$(make_password 12)"
  css="$(make_ss_key)"
  css2022="$(make_ss_key)"
  css256="$(make_ss_key_256)"
  CUST_NAMES+=("$name"); CUST_UUIDS+=("$cuuid"); CUST_TROJAN_PWS+=("$ctp"); CUST_ENABLED+=("1"); CUST_PROTOS+=("$cprotos")
  CUST_HY2_PWS+=("$chy2"); CUST_TUIC_PWS+=("$ctuic"); CUST_SS_PWS+=("$css"); CUST_SS2022_PWS+=("$css2022"); CUST_SS256_PWS+=("$css256")
  save_customers
  if ! regen_customer_configs; then
    msg_err "客户 $name 已保存，但配置重新生成失败，请检查服务状态。"
    return 1
  fi
  # A newly installed protocol also belongs in the admin
  # subscription (same as customer_modify_nodes); keep it quiet.
  if [ -n "${PICKED_NEW_IDX:-}" ]; then
    export_list >/dev/null 2>&1 || true
  fi
  c_yellow "客户 $name 已添加："
  c_yellow "  UUID：$cuuid"
  c_yellow "  Trojan 密码：$ctp"
  c_yellow "  节点：$(customer_cf_names "$(( ${#CUST_NAMES[@]} - 1 ))")"
  c_green "  订阅链接：$(customer_sub_url "$cuuid" "$name")"
  if [ -n "${WIZ_ARGO_DOMAIN:-}" ]; then
    c_green "  订阅链接（直连）：$(customer_sub_url_direct "$cuuid" "$name")"
  fi
  print_customer_qr "$cuuid" "$name"
}
customer_toggle() {
  customer_pick || return 1
  local idx="$PICKED_IDX"
  local name="${CUST_NAMES[$idx]}"
  if [ "${CUST_ENABLED[$idx]:-1}" = "1" ]; then
    CUST_ENABLED[$idx]="0"
    save_customers
    if ! regen_customer_configs; then msg_err "配置重新生成失败。"; return 1; fi
    c_yellow "客户 $name 已停用，其节点已超时。"
  else
    CUST_ENABLED[$idx]="1"
    save_customers
    if ! regen_customer_configs; then msg_err "配置重新生成失败。"; return 1; fi
    c_yellow "客户 $name 已启用，其节点恢复正常（凭证不变）。"
  fi
}
customer_delete() {
  customer_pick || return 1
  local idx="$PICKED_IDX"
  local name="${CUST_NAMES[$idx]}" cuuid="${CUST_UUIDS[$idx]}"
  local confirm=""
  ask_prompt "确认删除客户 $name 吗？删除后 $name 的节点立即失效 (y/n，默认 n)：" confirm
  if [ "${confirm,,}" != "y" ] && [ "${confirm,,}" != "yes" ]; then
    msg_info "已取消，未删除。"
    return 0
  fi
  unset 'CUST_NAMES[idx]' 'CUST_UUIDS[idx]' 'CUST_TROJAN_PWS[idx]' 'CUST_ENABLED[idx]' 'CUST_PROTOS[idx]'
  unset 'CUST_HY2_PWS[idx]' 'CUST_TUIC_PWS[idx]' 'CUST_SS_PWS[idx]' 'CUST_SS2022_PWS[idx]' 'CUST_SS256_PWS[idx]'
  CUST_NAMES=("${CUST_NAMES[@]}"); CUST_UUIDS=("${CUST_UUIDS[@]}")
  CUST_TROJAN_PWS=("${CUST_TROJAN_PWS[@]}"); CUST_ENABLED=("${CUST_ENABLED[@]}"); CUST_PROTOS=("${CUST_PROTOS[@]}")
  CUST_HY2_PWS=("${CUST_HY2_PWS[@]}"); CUST_TUIC_PWS=("${CUST_TUIC_PWS[@]}")
  CUST_SS_PWS=("${CUST_SS_PWS[@]}"); CUST_SS2022_PWS=("${CUST_SS2022_PWS[@]}"); CUST_SS256_PWS=("${CUST_SS256_PWS[@]}")
  save_customers
  rm -rf "${SB_HOME}/subscribe/customers/$cuuid"
  if ! regen_customer_configs; then msg_err "配置重新生成失败。"; return 1; fi
  c_yellow "客户 $name 已删除，其节点已失效。"
}
customer_view() {
  customer_pick || return 1
  local idx="$PICKED_IDX"
  local name="${CUST_NAMES[$idx]}" cuuid="${CUST_UUIDS[$idx]}" ctp="${CUST_TROJAN_PWS[$idx]}"
  c_yellow "客户 $name："
  c_green "  订阅链接：$(customer_sub_url "$cuuid" "$name")"
  if [ -n "${WIZ_ARGO_DOMAIN:-}" ]; then
    c_green "  订阅链接（直连）：$(customer_sub_url_direct "$cuuid" "$name")"
  fi
  print_customer_qr "$cuuid" "$name"
  c_yellow '  节点：'
  local admin_uuid="$WIZ_UUID" admin_tp="$TROJAN_PASSWORD"
  local admin_hy2="$HY2_SECRET" admin_tuic="$TUIC_PASSWORD"
  local admin_ss="$SS_PASSWORD" admin_ss2022="$SS2022_PASSWORD" admin_ss256="$SS256_PASSWORD"
  local idx2 port
  # Customer env overrides: show links with this customer's
  # credentials, then restore the admin's (v1.0.39: all five
  # per-customer passwords as well as UUID/Trojan password).
  WIZ_UUID="$cuuid"; TROJAN_PASSWORD="$ctp"
  HY2_SECRET="${CUST_HY2_PWS[$idx]:-}"; TUIC_PASSWORD="${CUST_TUIC_PWS[$idx]:-}"
  SS_PASSWORD="${CUST_SS_PWS[$idx]:-}"; SS2022_PASSWORD="${CUST_SS2022_PWS[$idx]:-}"
  SS256_PASSWORD="${CUST_SS256_PWS[$idx]:-}"
  for idx2 in "${SELECTED_IDX[@]}"; do
    cust_has_proto "$idx" "${PROTO_TAGS[$idx2]}" || continue
    port="$(grep "^${PROTO_TAGS[$idx2]}=" "${SB_HOME}/ports.env" 2>/dev/null | cut -d= -f2)"
    [ -n "$port" ] || continue
    c_green "  $(build_link_for "$idx2" "$port" "$WIZ_SERVER_ADDR" "$WIZ_NODE_NAME")"
  done
  WIZ_UUID="$admin_uuid"; TROJAN_PASSWORD="$admin_tp"
  HY2_SECRET="$admin_hy2"; TUIC_PASSWORD="$admin_tuic"
  SS_PASSWORD="$admin_ss"; SS2022_PASSWORD="$admin_ss2022"
  SS256_PASSWORD="$admin_ss256"
}
# Install protocols $1... (indices) on the server (menu 9 install
# path: extend SELECTED_IDX, assign_ports, rewrite all inbounds,
# save_install_env, check_config, restart sing-box,
# write_nginx_conf). On failure roll back everything (SELECTED_IDX,
# PORT_FOR, selected.env, ports.env, inbound files) and return 1.
# Used by customer_add and customer_modify_nodes when a picked
# protocol is not installed on the server yet (factored out of
# customer_modify_nodes in v1.0.39; the code is unchanged).
cust_install_protocols() {
  local -a _new=("$@")
  local -a _old_selected=("${SELECTED_IDX[@]}")
  local _old_selected_env="" _old_ports_env=""
  [ -s "${SB_HOME}/selected.env" ] && _old_selected_env="$(cat "${SB_HOME}/selected.env")"
  [ -s "${SB_HOME}/ports.env" ] && _old_ports_env="$(cat "${SB_HOME}/ports.env")"
  local -a _old_port_idx=() _old_port_val=()
  local _pi
  for _pi in "${!PORT_FOR[@]}"; do _old_port_idx+=("$_pi"); _old_port_val+=("${PORT_FOR[$_pi]}"); done
  local _bakdir="${SB_TMP}/cust-install-bak-$$"
  mkdir -p "$_bakdir"
  cp "${SB_CONF_DIR}"/01_*_inbounds.json "$_bakdir/" 2>/dev/null || true
  local install_ok=1
  # v1.0.40: menu 2 runs in a fresh process, so the Reality private
  # key is not in memory (load_install_env only restores
  # REALITY_PUB_KEY). Restore it from the saved file, or generate
  # it once if this machine never had one; otherwise Reality
  # inbounds would be written with an empty private key and
  # `sing-box check` would fail — that was the "新协议安装失败，
  # 客户未做任何修改。" on adding Reality protocols (same pattern
  # as change_protocols_menu / post_update_regen).
  if [ -z "$REALITY_PRIV_KEY" ] && [ -s "${SB_HOME}/reality_private.key" ]; then
    REALITY_PRIV_KEY="$(cat "${SB_HOME}/reality_private.key")"
  fi
  if [ -z "$REALITY_PRIV_KEY" ]; then
    local need_reality=0 _idx
    # v1.0.40 fix: check BOTH the already-installed protocols AND the
    # ones being added now ("${_new[@]}"). Checking only the old list
    # is wrong on a server that never had Reality (e.g. DD): the old
    # SELECTED_IDX has no Reality entry, so no keys were generated,
    # and the new Reality inbounds were written with an empty private
    # key -> check_config failed -> install aborted.
    for _idx in "${SELECTED_IDX[@]}" "${_new[@]}"; do
      case "$_idx" in 1|2|12|14|16|17|18) need_reality=1 ;; esac
    done
    if [ "$need_reality" = "1" ]; then
      generate_reality_keys
      WIZ_REALITY_PRIV="$REALITY_PRIV_KEY"
    fi
  fi
  SELECTED_IDX=($(printf '%s\n' "${SELECTED_IDX[@]}" "${_new[@]}" | sort -n))
  assign_ports "${WIZ_START_PORT:-$DEFAULT_START_PORT}"
  local _nj
  for _nj in "${SELECTED_IDX[@]}"; do
    write_inbound "$_nj" "${PORT_FOR[$_nj]}" "$WIZ_UUID" "$WIZ_NODE_NAME" || install_ok=0
  done
  [ "$install_ok" = "1" ] && save_install_env
  if [ "$install_ok" = "1" ]; then
    if check_config; then
      [ -s /etc/systemd/system/sing-box.service ] || [ -x /etc/init.d/sing-box ] || write_services
      svc enable sing-box
      svc restart sing-box
      if ! svc_is_active sing-box; then sleep 2; svc start sing-box; sleep 2; fi
      if ! svc_is_active sing-box; then install_ok=0; fi
    else
      install_ok=0
    fi
  fi
  if [ "$install_ok" = "1" ]; then
    write_nginx_conf
    start_nginx_safe || true
  fi
  if [ "$install_ok" = "0" ]; then
    rm -f "${SB_CONF_DIR}"/01_*_inbounds.json
    cp "$_bakdir"/01_*_inbounds.json "${SB_CONF_DIR}/" 2>/dev/null || true
    rm -rf "$_bakdir"
    SELECTED_IDX=("${_old_selected[@]}")
    PORT_FOR=()
    for _pi in "${!_old_port_idx[@]}"; do PORT_FOR[${_old_port_idx[$_pi]}]="${_old_port_val[$_pi]}"; done
    printf '%s\n' "$_old_selected_env" > "${SB_HOME}/selected.env"
    printf '%s\n' "$_old_ports_env" > "${SB_HOME}/ports.env"
    msg_err "$(tr_text cust_install_failed)"
    return 1
  fi
  rm -rf "$_bakdir"
  return 0
}
# v1.0.37: change which nodes a customer gets. Two steps (like
# menu 9): first remove some of the customer's current nodes, then
# add some they do not have yet. Either step may be skipped (Enter).
# A confirmation summary is shown before anything is saved; on
# confirm the protocol list is saved and the inbounds +
# subscriptions are regenerated (regen_customer_configs).
# v1.0.39: both steps cover all 19 protocol types, not just CF.
customer_modify_nodes() {
  customer_pick || return 1
  local idx="$PICKED_IDX"
  local name="${CUST_NAMES[$idx]}"
  # The customer's current protocols, as protocol indices.
  # v1.0.39: all installed protocols, not just CF.
  local -a cur_idx=()
  local j
  for j in "${SELECTED_IDX[@]}"; do
    cust_has_proto "$idx" "${PROTO_TAGS[$j]}" && cur_idx+=("$j")
  done
  c_yellow "$(printf "$(tr_text cust_current_protos)" "$name")"
  local n
  for n in "${!cur_idx[@]}"; do
    c_yellow "  $((n + 1))) ${PROTO_NAMES[${cur_idx[$n]}]}"
  done
  # --- Step 1: remove ---
  local -a remove_idx=()
  local ans=""
  while true; do
    ask_prompt "$(tr_text cust_remove_prompt)" ans
    ans="$(printf '%s' "$ans" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    if [ -z "$ans" ]; then
      break
    fi
    # v1.0.40: the whole word "all" (case-insensitive) removes
    # every current node; a single "a" is not "all".
    local ans_norm="${ans,,}"
    ans_norm="${ans_norm//[[:space:],]/}"
    if [ "$ans_norm" = "all" ]; then
      remove_idx=("${cur_idx[@]}")
      break
    fi
    local ok=1
    local -a picked=()
    local tok
    for tok in $ans; do
      if [[ "$tok" =~ ^[0-9]+$ ]] && [ "$tok" -ge 1 ] && [ "$tok" -le "${#cur_idx[@]}" ]; then
        picked+=("${cur_idx[$((tok - 1))]}")
      else
        ok=0; break
      fi
    done
    if [ "$ok" = "1" ]; then
      remove_idx=("${picked[@]}")
      break
    fi
    msg_warn "$(tr_text cust_invalid_numbers)"
    note_bad_input
  done
  # Working set after the removal above: the protocols the customer
  # keeps. The addable list is built from THIS set (not the saved
  # one), so a protocol removed in step 1 can be added back in
  # step 2 in the same run.
  local -a work_idx=()
  local keep r
  for j in "${cur_idx[@]}"; do
    keep=1
    for r in "${remove_idx[@]}"; do
      [ "$j" = "$r" ] && keep=0
    done
    [ "$keep" = "1" ] && work_idx+=("$j")
  done
  # --- Step 2: add (protocols not in the working set) ---
  # v1.0.38: all 4 CF types are offered, installed or not. v1.0.39:
  # all 19 types are offered. A type not installed on this server
  # is marked （未安装）; if chosen, it is installed on the server
  # first (menu 9 install path) before the customer change is saved.
  local -a addable_idx=()
  local -a addable_new=()
  local in_work w
  for j in "${!PROTO_NAMES[@]}"; do
    in_work=0
    for w in "${work_idx[@]}"; do [ "$j" = "$w" ] && in_work=1; done
    [ "$in_work" = "1" ] && continue
    addable_idx+=("$j")
    if proto_selected "$j"; then addable_new+=(0); else addable_new+=(1); fi
  done
  local -a add_idx=()
  if [ "${#addable_idx[@]}" -eq 0 ]; then
    c_yellow "$(tr_text cust_no_addable)"
  else
    c_yellow "$(tr_text cust_addable_protos)"
    for n in "${!addable_idx[@]}"; do
      if [ "${addable_new[$n]}" = "1" ]; then
        c_yellow "  $((n + 1))) ${PROTO_NAMES[${addable_idx[$n]}]}$(tr_text cust_not_installed)"
      else
        c_yellow "  $((n + 1))) ${PROTO_NAMES[${addable_idx[$n]}]}"
      fi
    done
    while true; do
      ask_prompt "$(tr_text cust_add_prompt)" ans
      ans="$(printf '%s' "$ans" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
      if [ -z "$ans" ]; then
        break
      fi
      # v1.0.40: the whole word "all" (case-insensitive) adds
      # every addable node, including not-yet-installed ones
      # (installed first, same as picking them by number).
      local ans_norm="${ans,,}"
      ans_norm="${ans_norm//[[:space:],]/}"
      if [ "$ans_norm" = "all" ]; then
        add_idx=("${addable_idx[@]}")
        break
      fi
      local ok=1
      local -a picked=()
      local tok
      for tok in $ans; do
        if [[ "$tok" =~ ^[0-9]+$ ]] && [ "$tok" -ge 1 ] && [ "$tok" -le "${#addable_idx[@]}" ]; then
          picked+=("${addable_idx[$((tok - 1))]}")
        else
          ok=0; break
        fi
      done
      if [ "$ok" = "1" ]; then
        add_idx=("${picked[@]}")
        break
      fi
      msg_warn "$(tr_text cust_invalid_numbers)"
      note_bad_input
    done
  fi
  # Newly-installed protocols among the added ones (not on the
  # server yet); they are installed before the customer is saved.
  local -a new_install_idx=()
  local a
  for a in "${add_idx[@]}"; do
    proto_selected "$a" || new_install_idx+=("$a")
  done
  # Nothing to do?
  if [ "${#remove_idx[@]}" -eq 0 ] && [ "${#add_idx[@]}" -eq 0 ]; then
    msg_info "$(tr_text cust_no_change)"
    return 0
  fi
  # Final protocol set: working set (current minus removed) plus added.
  local -a final_idx=("${work_idx[@]}" "${add_idx[@]}")
  # --- Confirm ---
  c_yellow "$(printf "$(tr_text cust_confirm_modify)" "$name")"
  if [ "${#remove_idx[@]}" -gt 0 ]; then
    local -a rn=()
    for r in "${remove_idx[@]}"; do rn+=("${PROTO_NAMES[$r]}"); done
    c_yellow "  $(tr_text cust_modify_remove) $(IFS='、'; printf '%s' "${rn[*]}")"
  fi
  if [ "${#add_idx[@]}" -gt 0 ]; then
    local -a an=()
    for a in "${add_idx[@]}"; do
      if proto_selected "$a"; then an+=("${PROTO_NAMES[$a]}"); else an+=("${PROTO_NAMES[$a]}$(tr_text cust_newly_installed)"); fi
    done
    c_yellow "  $(tr_text cust_modify_add) $(IFS='、'; printf '%s' "${an[*]}")"
  fi
  local -a fn=()
  for j in "${final_idx[@]}"; do fn+=("${PROTO_NAMES[$j]}"); done
  c_yellow "  $(tr_text cust_modify_final) $(IFS='、'; printf '%s' "${fn[*]}")"
  local confirm=""
  ask_prompt "$(tr_text cust_confirm_prompt)：" confirm
  if [ "${confirm,,}" != "y" ]; then
    msg_info "$(tr_text cust_modify_cancel)"
    return 0
  fi
  # Install any newly-selected protocols on the server first
  # (menu 9 install path, via cust_install_protocols). On failure
  # roll back and abort the whole modify without saving the
  # customer change.
  if [ "${#new_install_idx[@]}" -gt 0 ]; then
    if ! cust_install_protocols "${new_install_idx[@]}"; then
      return 1
    fi
  fi
  # Save: empty string when the final set is ALL installed
  # protocols (keeps the file clean and old clients compatible).
  # v1.0.39: "all" now means all installed protocols, not just CF.
  local -a all_inst=("${SELECTED_IDX[@]}")
  local is_all=1
  [ "${#final_idx[@]}" -eq "${#all_inst[@]}" ] || is_all=0
  if [ "$is_all" = "1" ]; then
    for j in "${all_inst[@]}"; do
      local found=0
      for a in "${final_idx[@]}"; do [ "$j" = "$a" ] && found=1; done
      [ "$found" = "1" ] || is_all=0
    done
  fi
  if [ "${#final_idx[@]}" -eq 0 ]; then
    # v1.0.40: the customer keeps NO nodes. Store the "none"
    # sentinel: an empty string would mean "all installed
    # protocols" (cust_has_proto), so deleting everything must
    # NOT be stored as "".
    CUST_PROTOS[$idx]="none"
  elif [ "$is_all" = "1" ]; then
    CUST_PROTOS[$idx]=""
  else
    local -a ftags=()
    for j in "${final_idx[@]}"; do ftags+=("${PROTO_TAGS[$j]}"); done
    CUST_PROTOS[$idx]="$(IFS=','; printf '%s' "${ftags[*]}")"
  fi
  # v1.0.39: the final set may include Hy2/TUIC/SS protocols for
  # the first time for this customer; generate any missing
  # per-customer passwords now so the regen writes real ones.
  cust_ensure_passwords "$idx"
  save_customers
  if ! regen_customer_configs; then
    msg_err "配置重新生成失败。"
    return 1
  fi
  # A newly installed protocol also belongs in the admin
  # subscription (menu 9 regenerates it the same way); keep it
  # quiet so the modify output stays clean.
  if [ "${#new_install_idx[@]}" -gt 0 ]; then
    export_list >/dev/null 2>&1 || true
  fi
  c_yellow "$(printf "$(tr_text cust_modify_done)" "$name")"
  c_yellow "  节点：$(IFS='、'; printf '%s' "${fn[*]}")"
}

customer_menu() {
  load_install_env || { msg_err "$(tr_text not_installed)"; return 1; }
  while true; do
    c_yellow '========================================'
    c_yellow '  客户节点管理'
    c_yellow '========================================'
    load_customers
    c_yellow "现有客户（${#CUST_NAMES[@]}）："
    customer_list_status
    printf '\n'
    c_yellow '  1) 添加客户'
    c_yellow '  2) 停用 / 启用客户'
    c_yellow '  3) 删除客户'
    c_yellow '  4) 查看客户订阅'
    c_yellow "  5) $(tr_text cust_modify_nodes)"
    c_yellow '  0) 返回主菜单'
    local choice=""
    ask_prompt "请输入选项 [0-5]:" choice
    case "$choice" in
      0) return 0 ;;
      1) customer_add; pause ;;
      2) customer_toggle; pause ;;
      3) customer_delete; pause ;;
      4) customer_view; pause ;;
      5) customer_modify_nodes; pause ;;
      *) msg_warn "$(tr_text invalid_choice)" ;;
    esac
  done
}
# The two menus share one loop; the option list depends on install state.
main_menu() {
  while true; do
    refresh_status
    print_header
    bump_run_count
    local -a options=() actions=()
    if [ "$IS_INSTALLED" = "1" ]; then
      # Installed menu (v1.0.27: customer menu moved to 2, the rest
      # shift down by one; the cj subcommands are unchanged):
      # 1. 查看节点信息 (cj -n)  2. 客户节点管理
      # 3. 关闭 Sing-box (cj -s)  4. 关闭 Argo (cj -a)
      # 5. 更换 Argo 隧道 (cj -t)  6. 修改节点配置 (cj -d)
      # 7. 同步 Sing-box 和 Argo 至最新版本 (cj -v)
      # 8. 升级内核、安装BBR、DD脚本 (cj -b)  9. 增加 / 删除协议 (cj -r)
      # 10. 卸载 (cj -u)  11. 安装 ArgoX 脚本  12. 安装 sba 脚本
      # 13. 安装 TCP brutal  14. 隧道运行状况测试 (manual only: tests
      #     the Argo tunnel and reports alive/dead; never auto-fixes,
      #     never runs on menu open — if dead the user reconfigures
      #     from menu 5).
      # 15. 升级脚本至最新版本 (cj --update-script) — menu 15 is
      #     separate from menu 7 (menu 7 only upgrades the sing-box /
      #     Argo binaries).  16. 恢复上个版本 (local only: restores the
      #     previous script version from installer.sh.bak-<ver>;
      #     no repo, no network).
      options=(
        "1. $(tr_text view_nodes) (cj -n)"
        "2. $(tr_text customer_menu)"
        "3. $(toggle_label sing-box) (cj -s)"
        "4. $(toggle_label argo) (cj -a)"
        "5. $(tr_text change_argo) (cj -t)"
        "6. $(tr_text change_config) (cj -d)"
        "7. $(tr_text check_update) (cj -v)"
        "8. $(tr_text kernel_bbr) (cj -b)"
        "9. $(tr_text change_protocols) (cj -r)"
        "10. $(tr_text uninstall) (cj -u)"
        "11. $(tr_text argo_tool)"
        "12. $(tr_text subscribe_tool)"
        "13. $(tr_text hy2_tool)"
        "14. $(tr_text test_try_tunnel)"
        "15. $(tr_text update_script) (cj --update-script)"
        "16. $(tr_text restore_prev_version)"
        "0. $(tr_text exit_menu)"
      )
      actions=(show_nodes customer_menu toggle_sb toggle_argo change_argo change_config show_version speed change_proto uninstall argo_tool sub_tool hy2_tool test_try_tunnel update_script restore_prev_version)
    else
      options=(
        "1. $(tr_text fast_install)"
        "2. $(tr_text install_with_sub_argo)"
        "3. $(tr_text install_with_argo)"
        "4. $(tr_text install_with_sub)"
        "5. $(tr_text custom_install)"
        "6. $(tr_text speed_test)"
        "7. $(tr_text argo_tool)"
        "8. $(tr_text subscribe_tool)"
        "9. $(tr_text hy2_tool)"
        "0. $(tr_text exit_menu)"
      )
      actions=(fast_install install_sub_argo install_argo install_sub custom_install speed argo_tool sub_tool hy2_tool)
    fi
    local opt
    for opt in "${options[@]}"; do c_yellow " $opt"; done
    print_run_count
    printf '\n'
    local choice=""
    ask_choice choice
    case "$choice" in
      0) exit 0 ;;
      *)
        if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "${#actions[@]}" ]; then
          local fn="${actions[$((choice - 1))]}"
          case "$fn" in
            quit) exit 0 ;;
            show_nodes) export_list; pause ;;
            toggle_sb) toggle_service sing-box "Sing-box" ;;
            toggle_argo) toggle_service argo "Argo" ;;
            change_argo) change_argo_menu ;;
            change_config) change_config_menu ;;
            show_version) show_version; pause ;;
            test_try_tunnel) test_try_tunnel; pause ;;
            update_script) update_script; pause ;;
            restore_prev_version) restore_prev_version; pause ;;
            customer_menu) customer_menu ;;
            speed) run_speed_test; pause ;;
            change_proto) change_protocols_menu ;;
            uninstall) run_uninstall; exit 0 ;;
            argo_tool) upgrade_argox_native ;;
            sub_tool) upgrade_sba_native ;;
            hy2_tool) brutal_menu ;;
            fast_install) FAST_INSTALL=1; apply_quiet_defaults; WIZ_SUBSCRIBE="yes"; WIZ_ARGO="try"; run_install; exit 0 ;;
            install_sub_argo) WIZ_SUBSCRIBE="yes"; WIZ_ARGO="try"; run_install; exit 0 ;;
            install_argo) WIZ_SUBSCRIBE="no"; WIZ_ARGO="try"; run_install; exit 0 ;;
            install_sub) WIZ_SUBSCRIBE="yes"; WIZ_ARGO="no"; run_install; exit 0 ;;
            custom_install) run_install; exit 0 ;;
          esac
        else
          msg_warn "$(tr_text option_out_of_range) [0-$(( ${#actions[@]} ))]"
          sleep 1
        fi
        ;;
    esac
  done
}
pause() {
  local dummy=""
  # "Press Enter to continue" stays white, just bold (not yellow).
  printf '\033[01m%s\033[0m ' "$(tr_text press_enter)"
  IFS= read -r dummy || dummy=""
}
# ---------------------------------------------------------------------------
# v1.0.30: native component upgrades (menus 11/12/13). BOSS J downloads
# the components from their official releases and installs them
# itself — it never downloads or runs another project's installer
# script. Every upgrade is atomic: the current binary is backed up
# first, the new one is downloaded to a temp file and verified
# before it touches the live path, and a failed post-install check
# restores the backup. Backups are kept in ${SB_HOME}/backup/ (one
# per component) so a manual rollback is always possible. Each
# function ends with pause() and returns to the BOSS J menu.
# ---------------------------------------------------------------------------
ensure_backup_dir() { mkdir -p "$SB_BACKUP_DIR" 2>/dev/null || true; }

# Compare two versions (leading "v" ignored). Returns 0 when $1 >= $2.
ver_is_at_least() {
  local a="${1#v}" b="${2#v}"
  [ "$a" = "$(printf '%s\n%s\n' "$a" "$b" | LC_ALL=C sort -V 2>/dev/null | tail -n1)" ]
}

# Upgrade the cloudflared binary at the resolved path to the latest
# official Cloudflare release. Returns 0 on success or already
# latest; 1 on failure (old binary untouched).
upgrade_cloudflared_native() {
  local bin="" installed="" latest="" body="" tag="" url="" tmp="" bak="" ver_file="" new_ver="" was_active=0 line="" ap=""
  [ -n "${CLOUDFLARED_BIN:-}" ] || resolve_cloudflared
  bin="${CLOUDFLARED_BIN:-$SB_ARGO_BIN}"
  installed="$("$bin" --version 2>/dev/null | awk '{print $3}' | head -1)"
  body="$(fetch_text "https://api.github.com/repos/cloudflare/cloudflared/releases/latest" || true)"
  tag="$(printf '%s' "$body" | grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' | head -1 | cut -d'"' -f4)"
  latest="${tag#v}"
  if [ -n "$latest" ]; then
    url="https://github.com/cloudflare/cloudflared/releases/download/${tag}/cloudflared-linux-${ARCH_SB}"
  else
    # The "latest" download URL needs no tag.
    url="https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-${ARCH_SB}"
  fi
  if [ -n "$installed" ] && [ -n "$latest" ] && [ "$installed" = "$latest" ]; then
    printf -v line "$(tr_text already_latest)" "cloudflared" "$installed"
    msg_ok "$line"
    return 0
  fi
  ensure_backup_dir
  tmp="${SB_TMP}/cloudflared.new.$$"
  bak="${SB_BACKUP_DIR}/cloudflared.bak"
  ver_file="${SB_BACKUP_DIR}/cloudflared.bak.version"
  mkdir -p "$SB_TMP" 2>/dev/null || true
  if ! fetch_file "$url" "$tmp" || [ ! -s "$tmp" ]; then
    rm -f "$tmp" 2>/dev/null || true
    printf -v line "$(tr_text dl_failed_keep)" "cloudflared" "${installed:-none}"
    msg_warn "$line"
    return 1
  fi
  chmod +x "$tmp" 2>/dev/null || true
  new_ver="$("$tmp" --version 2>/dev/null | awk '{print $3}' | head -1)"
  if [ -z "$new_ver" ]; then
    rm -f "$tmp" 2>/dev/null || true
    printf -v line "$(tr_text verify_failed_keep)" "cloudflared" "${installed:-none}"
    msg_warn "$line"
    return 1
  fi
  if [ -x "$bin" ]; then
    if ! cp "$bin" "$bak" 2>/dev/null; then
      rm -f "$tmp" 2>/dev/null || true
      printf -v line "$(tr_text backup_failed_abort)" "cloudflared"
      msg_warn "$line"
      return 1
    fi
    printf '%s\n' "${installed:-unknown}" > "$ver_file" 2>/dev/null || true
  fi
  svc_is_active argo && was_active=1
  svc stop argo 2>/dev/null || true
  if mv "$tmp" "$bin" 2>/dev/null; then
    chmod +x "$bin" 2>/dev/null || true
    # Keep an ArgoX-owned copy in sync (regular file only; never
    # overwrite a symlink).
    for ap in "$ARGOX_WORK_DIR/cloudflared" "$ARGOX_TEMP_DIR/cloudflared"; do
      if [ -f "$ap" ] && [ ! -L "$ap" ] && [ "$ap" != "$bin" ]; then
        cp -f "$bin" "$ap" 2>/dev/null || true
      fi
    done
    [ "$was_active" = "1" ] && svc start argo 2>/dev/null || true
    sleep 1
    if [ "$was_active" = "1" ] && ! svc_is_active argo; then
      [ -f "$bak" ] && mv -f "$bak" "$bin" 2>/dev/null || true
      chmod +x "$bin" 2>/dev/null || true
      svc start argo 2>/dev/null || true
      printf -v line "$(tr_text rollback_to)" "cloudflared" "${installed:-the previous version}"
      msg_warn "$line"
      return 1
    fi
    printf -v line "$(tr_text upgraded_kept_backup)" "cloudflared" "${installed:-none}" "$new_ver" "$bak"
    msg_ok "$line"
    return 0
  fi
  rm -f "$tmp" 2>/dev/null || true
  [ "$was_active" = "1" ] && svc start argo 2>/dev/null || true
  printf -v line "$(tr_text dl_failed_keep)" "cloudflared" "${installed:-none}"
  msg_warn "$line"
  return 1
}

# Menu 11 (ArgoX / argo + xray): upgrade Xray (official XTLS
# releases) + cloudflared (official Cloudflare releases) in place,
# then return to the BOSS J menu.
upgrade_argox_native() {
  local x_installed="" x_latest="" x_ok=0 c_ok=0 line="" x_was_active=0 x_new=""
  if [ -x "$ARGOX_WORK_DIR/xray" ]; then
    x_installed="$("$ARGOX_WORK_DIR/xray" version 2>/dev/null | awk '{print $2}' | head -1)"
  fi
  x_latest="$(get_xray_latest_version)"
  svc_is_active xray && x_was_active=1
  if [ -n "$x_installed" ] && [ "$x_installed" = "$x_latest" ]; then
    printf -v line "$(tr_text already_latest)" "Xray" "$x_installed"
    msg_ok "$line"
    x_ok=1
  else
    ensure_backup_dir
    if [ -x "$ARGOX_WORK_DIR/xray" ]; then
      cp "$ARGOX_WORK_DIR/xray" "${SB_BACKUP_DIR}/xray.bak" 2>/dev/null || true
      printf '%s\n' "${x_installed:-unknown}" > "${SB_BACKUP_DIR}/xray.bak.version" 2>/dev/null || true
    fi
    if install_xray_auto; then
      x_new="$("$ARGOX_WORK_DIR/xray" version 2>/dev/null | awk '{print $2}' | head -1)"
      if [ -n "$x_new" ]; then
        if [ "$x_was_active" = "1" ]; then
          svc restart xray 2>/dev/null || true
          svc_is_active xray || msg_warn "Xray upgraded but the service did not restart; check 'systemctl status xray'."
        fi
        printf -v line "$(tr_text upgraded_kept_backup)" "Xray" "${x_installed:-none}" "$x_new" "${SB_BACKUP_DIR}/xray.bak"
        msg_ok "$line"
        x_ok=1
      else
        if [ -f "${SB_BACKUP_DIR}/xray.bak" ]; then
          cp -f "${SB_BACKUP_DIR}/xray.bak" "$ARGOX_WORK_DIR/xray" 2>/dev/null || true
          chmod +x "$ARGOX_WORK_DIR/xray" 2>/dev/null || true
        fi
        printf -v line "$(tr_text rollback_to)" "Xray" "${x_installed:-the previous version}"
        msg_warn "$line"
      fi
    else
      printf -v line "$(tr_text dl_failed_keep)" "Xray" "${x_installed:-none}"
      msg_warn "$line"
    fi
  fi
  if upgrade_cloudflared_native; then c_ok=1; fi
  pause
  [ "$x_ok" = "1" ] && [ "$c_ok" = "1" ] && return 0
  return 1
}

# Menu 12 (sba / argo + sing-box): upgrade sing-box (official
# SagerNet releases) + cloudflared (official Cloudflare releases)
# in place, then return to the BOSS J menu.
upgrade_sba_native() {
  local latest="" installed="" sb_ok=0 c_ok=0 line="" sb_had_old=0 sb_backup_ok=1
  latest="$(latest_sb_tag || true)"
  installed="$(installed_sb_tag)"
  if [ -z "$latest" ]; then
    msg_warn "$(tr_text sb_latest_check_failed)"
  elif [ "$installed" != "none" ] && ver_is_at_least "$installed" "$latest"; then
    # v1.0.33: version compare, not string equality — see menu 7.
    printf -v line "$(tr_text already_latest)" "sing-box" "$installed"
    msg_ok "$line"
    sb_ok=1
  else
    ensure_backup_dir
    if [ -x "$SB_BIN" ]; then
      sb_had_old=1
      cp "$SB_BIN" "${SB_BACKUP_DIR}/sing-box.bak" 2>/dev/null || sb_backup_ok=0
      if [ -f "${SB_HOME}/release_tag" ]; then cp "${SB_HOME}/release_tag" "${SB_BACKUP_DIR}/release_tag.bak" 2>/dev/null || sb_backup_ok=0; fi  # v1.0.31: no release_tag (e.g. installed by another script) is not a backup failure
      printf '%s\n' "$installed" > "${SB_BACKUP_DIR}/sing-box.bak.version" 2>/dev/null || true
    fi
    if [ "$sb_backup_ok" = "0" ]; then
      printf -v line "$(tr_text backup_failed_abort)" "sing-box"
      msg_warn "$line"
    elif ! install_singbox_binary_safe; then
      if [ "$sb_had_old" = "1" ]; then
        mv -f "${SB_BACKUP_DIR}/sing-box.bak" "$SB_BIN" 2>/dev/null || true
        if [ -f "${SB_BACKUP_DIR}/release_tag.bak" ]; then mv -f "${SB_BACKUP_DIR}/release_tag.bak" "${SB_HOME}/release_tag" 2>/dev/null || true; else rm -f "${SB_HOME}/release_tag" 2>/dev/null || true; fi  # v1.0.33: no original tag to restore — drop the tag the failed install wrote
      fi
      printf -v line "$(tr_text dl_failed_keep)" "sing-box" "$installed"
      msg_warn "$line"
    else
      svc stop sing-box 2>/dev/null || true
      if check_config; then
        svc start sing-box 2>/dev/null || true
        printf -v line "$(tr_text upgraded_kept_backup)" "sing-box" "$installed" "$latest" "${SB_BACKUP_DIR}/sing-box.bak"
        msg_ok "$line"
        sb_ok=1
      else
        mv -f "${SB_BACKUP_DIR}/sing-box.bak" "$SB_BIN" 2>/dev/null || true
        if [ -f "${SB_BACKUP_DIR}/release_tag.bak" ]; then mv -f "${SB_BACKUP_DIR}/release_tag.bak" "${SB_HOME}/release_tag" 2>/dev/null || true; else rm -f "${SB_HOME}/release_tag" 2>/dev/null || true; fi  # v1.0.33: no original tag to restore — drop the tag the failed install wrote
        svc start sing-box 2>/dev/null || true
        printf -v line "$(tr_text rollback_to)" "sing-box" "$installed"
        msg_warn "$line"
      fi
    fi
  fi
  if upgrade_cloudflared_native; then c_ok=1; fi
  pause
  [ "$sb_ok" = "1" ] && [ "$c_ok" = "1" ] && return 0
  return 1
}

# --- Menu 13 (TCP Brutal): native DKMS install ---------------------------
# The TCP Brutal kernel module, from the official HyNetworks /
# tcp-brutal GitHub releases. The old remote installer script
# is never fetched or executed. Atomic: the current DKMS source
# and autoload config are backed up before anything is removed,
# the tarball is downloaded + verified first, and a failed install
# restores the old version.
BRUTAL_REPO="HyNetworks/tcp-brutal"
BRUTAL_V1_LAST="v1.0.3"
BRUTAL_V2_MIN_KERNEL="5.10"

# Latest tcp-brutal tag (e.g. v2.0.1). GitHub API first; the
# Hysteria update API (what the old installer used) as fallback.
brutal_latest_version() {
  local body="" tag=""
  body="$(fetch_text "https://api.github.com/repos/${BRUTAL_REPO}/releases/latest" || true)"
  tag="$(printf '%s' "$body" | grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' | head -1 | cut -d'"' -f4)"
  if [ -n "$tag" ]; then printf '%s' "$tag"; return 0; fi
  body="$(fetch_text "https://api.hy2.io/v1/update?cver=installscript&arch=generic&plat=linux&chan=tcp-brutal" || true)"
  tag="$(printf '%s' "$body" | grep -oE '"lver"[[:space:]]*:[[:space:]]*"[^"]+"' | head -1 | cut -d'"' -f4)"
  if [ -n "$tag" ]; then printf '%s' "$tag"; return 0; fi
  return 1
}

# Installed tcp-brutal DKMS version (e.g. v2.0.1), or nothing.
brutal_installed_version() {
  local vers=""
  if [ -d /var/lib/dkms/tcp-brutal ]; then
    vers="$(ls /var/lib/dkms/tcp-brutal/ 2>/dev/null | grep -E '^[0-9]+\.[0-9]+' | sort -V | tail -1)"
  fi
  [ -n "$vers" ] && printf 'v%s' "$vers" && return 0
  return 1
}

brutal_is_loaded() {
  command -v lsmod >/dev/null 2>&1 && lsmod 2>/dev/null | grep -q 'brutal'
}

# Build brutalctl (user-space tool) from the installed DKMS source.
# The kernel module is unaffected when this fails.
brutalctl_install_native() {
  local ver="" src="" cc=""
  ver="$(brutal_installed_version || true)"
  [ -n "$ver" ] || return 0
  src="/usr/src/tcp-brutal-${ver#v}/tools/brutalctl.c"
  [ -f "$src" ] || return 0
  for cc in cc gcc clang; do
    if command -v "$cc" >/dev/null 2>&1; then break; fi
    cc=""
  done
  if [ -z "$cc" ]; then
    install_deps gcc 2>/dev/null || true
    command -v gcc >/dev/null 2>&1 && cc="gcc"
  fi
  if [ -z "$cc" ]; then
    msg_warn "No C compiler found; brutalctl was not installed (the kernel module is unaffected)."
    return 0
  fi
  # libc headers: install them when a test compile cannot find them.
  if ! printf '#include <stdio.h>\nint main(){return 0;}\n' | "$cc" -E -x c - >/dev/null 2>&1; then
    case "$SYS_ID" in
      debian|ubuntu|armbian) install_deps libc6-dev 2>/dev/null || true ;;
      centos|fedora) install_deps glibc-devel 2>/dev/null || true ;;
    esac
  fi
  if "$cc" -O2 -Wall -o /usr/local/bin/brutalctl "$src" 2>/dev/null; then
    msg_ok "brutalctl installed to /usr/local/bin/brutalctl."
  else
    msg_warn "Failed to build brutalctl (the kernel module is unaffected)."
  fi
  return 0
}

# Menu 13 (v1.0.36): TCP Brutal management submenu — install or
# uninstall, then return to the BOSS J menu.
brutal_menu() {
  local installed="" line="" choice=""
  while true; do
    installed="$(brutal_installed_version || true)"
    if [ -n "$installed" ]; then
      if brutal_is_loaded; then
        printf -v line "$(tr_text brutal_already)" "$installed"
      else
        printf -v line "$(tr_text brutal_status_installed)" "$installed"
      fi
    else
      line="$(tr_text brutal_status_none)"
    fi
    c_yellow '========================================'
    c_yellow "  $(tr_text brutal_menu_title)"
    c_yellow '========================================'
    c_yellow "  $line"
    printf '\n'
    c_yellow "  1) $(tr_text brutal_menu_install)"
    c_yellow "  2) $(tr_text brutal_menu_uninstall)"
    c_yellow "  0) $(tr_text back_main)"
    choice=""
    ask_prompt "请输入选项 [0-2]:" choice
    case "$choice" in
      0) return 0 ;;
      1) install_brutal_native; pause ;;
      2) uninstall_brutal_native; pause ;;
      *) msg_warn "$(tr_text invalid_choice)" ;;
    esac
  done
}

# Menu 13: install / upgrade TCP Brutal natively, then return to
# the BOSS J menu.
install_brutal_native() {
  local line="" installed="" latest="" kver="" tarball="" tmpdir="" pkg_name="" pkg_ver="" old_src="" old_ver_nov="" dkms_ok=1
  load_install_env 2>/dev/null || true
  if [ "$(uname)" != "Linux" ]; then
    msg_warn "TCP Brutal needs Linux."
    pause; return 1
  fi
  # 1. Prerequisites: dkms + kernel headers (build tools).
  # v1.0.35: retry each prerequisite up to 3 times. A stale apt list
  # or a transient network failure used to abort the whole install
  # (DD 2026-11-29: dkms "not available" until apt-get update was
  # re-run by hand). Each attempt re-runs apt-get update via
  # install_deps; a persistent failure still reports clearly instead
  # of looping forever.
  local dep_try=0
  while [ "$dep_try" -lt 3 ]; do
    install_deps dkms 2>/dev/null || true
    command -v dkms >/dev/null 2>&1 && break
    dep_try=$((dep_try + 1))
    [ "$dep_try" -lt 3 ] && { msg_info "dkms install failed (attempt $dep_try/3); retrying in 3s..."; sleep 3; }
  done
  if ! command -v dkms >/dev/null 2>&1; then
    msg_warn "dkms is not available after 3 attempts; install it manually and retry."
    pause; return 1
  fi
  if [ ! -d "/lib/modules/$(uname -r)/build" ]; then
    msg_info "Installing linux-headers for $(uname -r)..."
    dep_try=0
    while [ "$dep_try" -lt 3 ] && [ ! -d "/lib/modules/$(uname -r)/build" ]; do
      case "$SYS_ID" in
        debian|ubuntu|armbian) install_deps "linux-headers-$(uname -r)" 2>/dev/null || true ;;
        centos|fedora) install_deps "kernel-devel-$(uname -r)" 2>/dev/null || true ;;
        arch) install_deps "linux-headers" 2>/dev/null || true ;;
      esac
      dep_try=$((dep_try + 1))
      [ "$dep_try" -lt 3 ] && [ ! -d "/lib/modules/$(uname -r)/build" ] && { msg_info "linux-headers install failed (attempt $dep_try/3); retrying in 3s..."; sleep 3; }
    done
  fi
  if [ ! -d "/lib/modules/$(uname -r)/build" ]; then
    msg_warn "$(tr_text brutal_no_headers)"
    pause; return 1
  fi
  # 2. Versions.
  installed="$(brutal_installed_version || true)"
  local ver_try=0
  latest=""
  while [ "$ver_try" -lt 3 ] && [ -z "$latest" ]; do
    latest="$(brutal_latest_version || true)"
    [ -n "$latest" ] && break
    ver_try=$((ver_try + 1))
    [ "$ver_try" -lt 3 ] && { msg_info "Could not fetch the latest TCP Brutal version (attempt $ver_try/3); retrying in 3s..."; sleep 3; }
  done
  if [ -z "$latest" ]; then
    msg_warn "$(tr_text brutal_no_version)"
    pause; return 1
  fi
  kver="$(uname -r | grep -oE '^[0-9]+\.[0-9]+(\.[0-9]+)?')"
  if ver_is_at_least "$latest" "v2.0.0" && ! ver_is_at_least "$kver" "$BRUTAL_V2_MIN_KERNEL"; then
    latest="$BRUTAL_V1_LAST"
    msg_warn "Kernel $kver is older than $BRUTAL_V2_MIN_KERNEL; using the last v1 release $latest."
  fi
  # 3. Already the latest? Make sure it is loaded + autoloaded.
  if [ -n "$installed" ] && [ "$installed" = "$latest" ]; then
    printf 'brutal\n' > /etc/modules-load.d/brutal.conf 2>/dev/null || true
    brutal_is_loaded || modprobe brutal 2>/dev/null || true
    check_brutal
    if brutal_is_loaded; then
      printf -v line "$(tr_text brutal_already)" "$installed"
      msg_ok "$line"
    else
      # v1.0.34: do NOT print the "installed and loaded" ok line here —
      # the module did not load, so that line contradicted the warning
      # below (CC showed both "已安装并加载" and "did not load").
      msg_warn "TCP Brutal $installed is installed but the module did not load (a reboot may be needed)."
    fi
    pause; return 0
  fi
  # 4. Back up the current DKMS source + autoload config BEFORE
  # removing anything, so a failed install can roll back.
  ensure_backup_dir
  if [ -n "$installed" ]; then
    old_ver_nov="${installed#v}"
    old_src="/usr/src/tcp-brutal-${old_ver_nov}"
    if [ -d "$old_src" ]; then
      rm -rf "${SB_BACKUP_DIR}/tcp-brutal-${old_ver_nov}" 2>/dev/null || true
      cp -a "$old_src" "${SB_BACKUP_DIR}/tcp-brutal-${old_ver_nov}" 2>/dev/null || true
    fi
  fi
  if [ -f /etc/modules-load.d/brutal.conf ]; then
    cp -f /etc/modules-load.d/brutal.conf "${SB_BACKUP_DIR}/brutal.conf.bak" 2>/dev/null || true
  fi
  # 5. Download the DKMS tarball from the official GitHub release
  # (the same asset the old installer fetched) and verify it.
  tarball="${SB_TMP}/tcp-brutal.dkms.tar.gz"
  mkdir -p "$SB_TMP" 2>/dev/null || true
  local dl_try=0 dl_ok=0
  while [ "$dl_try" -lt 3 ]; do
    rm -f "$tarball" 2>/dev/null || true
    if fetch_file "https://github.com/${BRUTAL_REPO}/releases/download/${latest}/tcp-brutal.dkms.tar.gz" "$tarball" && [ -s "$tarball" ] && tar tzf "$tarball" >/dev/null 2>&1; then
      dl_ok=1; break
    fi
    dl_try=$((dl_try + 1))
    [ "$dl_try" -lt 3 ] && { msg_info "TCP Brutal download failed (attempt $dl_try/3); retrying in 3s..."; sleep 3; }
  done
  if [ "$dl_ok" = "0" ]; then
    rm -f "$tarball" 2>/dev/null || true
    printf -v line "$(tr_text dl_failed_keep)" "TCP Brutal" "${installed:-none}"
    msg_warn "$line"
    pause; return 1
  fi
  # 6. Extract, read the DKMS package name/version, remove the old
  # DKMS versions, then add + build + install the new one.
  tmpdir="${SB_TMP}/brutal-new.$$"
  rm -rf "$tmpdir" 2>/dev/null || true
  mkdir -p "$tmpdir" 2>/dev/null || { rm -f "$tarball" 2>/dev/null || true; msg_warn "Could not create a temp dir for TCP Brutal."; pause; return 1; }
  if ! tar xzf "$tarball" -C "$tmpdir" 2>/dev/null; then
    rm -rf "$tmpdir" "$tarball" 2>/dev/null || true
    printf -v line "$(tr_text verify_failed_keep)" "TCP Brutal" "${installed:-none}"
    msg_warn "$line"
    pause; return 1
  fi
  if [ -f "$tmpdir/dkms_source_tree/dkms.conf" ]; then
    pkg_name="$(grep -E '^PACKAGE_NAME=' "$tmpdir/dkms_source_tree/dkms.conf" 2>/dev/null | cut -d'"' -f2)"
    pkg_ver="$(grep -E '^PACKAGE_VERSION=' "$tmpdir/dkms_source_tree/dkms.conf" 2>/dev/null | cut -d'"' -f2)"
  fi
  if [ -z "$pkg_name" ] || [ -z "$pkg_ver" ]; then
    rm -rf "$tmpdir" "$tarball" 2>/dev/null || true
    printf -v line "$(tr_text verify_failed_keep)" "TCP Brutal" "${installed:-none}"
    msg_warn "$line"
    pause; return 1
  fi
  if [ -n "$installed" ]; then
    dkms remove "tcp-brutal/${installed#v}" --all >/dev/null 2>&1 || true
  fi
  # v1.0.35: retry the DKMS add + build up to 3 times. Each attempt
  # starts from a clean source dir (a half-added entry would make the
  # next `dkms add` fail), so a transient build failure no longer
  # aborts the install. Only after all retries fail do we roll back
  # to the previous version below.
  local build_try=0
  dkms_ok=0
  while [ "$build_try" -lt 3 ]; do
    dkms remove "${pkg_name}/${pkg_ver}" --all >/dev/null 2>&1 || true
    rm -rf "/usr/src/${pkg_name}-${pkg_ver}" 2>/dev/null || true
    if mkdir -p "/usr/src/${pkg_name}-${pkg_ver}" 2>/dev/null && cp -a "$tmpdir/dkms_source_tree/." "/usr/src/${pkg_name}-${pkg_ver}/" 2>/dev/null && dkms add "${pkg_name}/${pkg_ver}" >/dev/null 2>&1 && dkms autoinstall >/dev/null 2>&1; then
      dkms_ok=1; break
    fi
    build_try=$((build_try + 1))
    [ "$build_try" -lt 3 ] && { msg_info "DKMS build failed (attempt $build_try/3); retrying in 3s..."; sleep 3; }
  done
  rm -rf "$tmpdir" "$tarball" 2>/dev/null || true
  if [ "$dkms_ok" = "0" ]; then
    # Roll back: re-add the old DKMS source from the backup.
    if [ -n "$old_src" ] && [ -d "${SB_BACKUP_DIR}/tcp-brutal-${old_ver_nov}" ]; then
      rm -rf "$old_src" 2>/dev/null || true
      cp -a "${SB_BACKUP_DIR}/tcp-brutal-${old_ver_nov}" "$old_src" 2>/dev/null || true
      dkms add "tcp-brutal/${old_ver_nov}" >/dev/null 2>&1 || true
      dkms autoinstall >/dev/null 2>&1 || true
    fi
    msg_warn "$(tr_text brutal_failed)"
    pause; return 1
  fi
  # 7. brutalctl (user-space tool; the kernel module is unaffected
  # if this fails).
  brutalctl_install_native || true
  # 8. Autoload + load + verify.
  printf 'brutal\n' > /etc/modules-load.d/brutal.conf 2>/dev/null || true
  if brutal_is_loaded; then
    rmmod brutal 2>/dev/null || true
  fi
  if ! modprobe brutal 2>/dev/null || ! brutal_is_loaded; then
    msg_warn "TCP Brutal $latest installed but the module failed to load (a reboot may be needed)."
    pause; return 1
  fi
  # 9. Let Hysteria2 use it: regenerate its inbound if installed
  # (guarded by a config check; the old inbound is restored on
  # failure).
  check_brutal
  if [ "${IS_BRUTAL:-false}" = "true" ] && proto_selected 0; then
    if [ -f "${SB_CONF_DIR}/01_hysteria2_inbounds.json" ]; then
      cp -f "${SB_CONF_DIR}/01_hysteria2_inbounds.json" "${SB_BACKUP_DIR}/01_hysteria2_inbounds.json.bak" 2>/dev/null || true
    fi
    make_self_signed_cert 2>/dev/null || true
    write_inbound 0 "${PORT_FOR[0]:-$DEFAULT_START_PORT}" "$WIZ_UUID" "$WIZ_NODE_NAME"
    save_install_env
    if check_config; then
      svc restart sing-box 2>/dev/null || true
      msg_ok "Hysteria2 inbound regenerated with TCP Brutal enabled."
    else
      if [ -f "${SB_BACKUP_DIR}/01_hysteria2_inbounds.json.bak" ]; then
        cp -f "${SB_BACKUP_DIR}/01_hysteria2_inbounds.json.bak" "${SB_CONF_DIR}/01_hysteria2_inbounds.json" 2>/dev/null || true
      fi
      msg_warn "Hysteria2 config regeneration failed; kept the previous config."
    fi
  fi
  printf -v line "$(tr_text brutal_installed)" "$latest"
  msg_ok "$line"
  pause; return 0
}

# Menu 13 (v1.0.36): uninstall TCP Brutal natively — remove the kernel
# module, the DKMS record, the source tree, brutalctl and the autoload
# config, then regenerate the Hysteria2 inbound + subscriptions so the
# Brutal flag flips off. Hysteria2 falls back to the system congestion
# control (BBR) afterwards; no other protocol is affected.
uninstall_brutal_native() {
  local installed="" ver_nov=""
  load_install_env 2>/dev/null || true
  installed="$(brutal_installed_version || true)"
  if [ -z "$installed" ] && ! brutal_is_loaded; then
    msg_warn "$(tr_text brutal_not_installed)"
    pause; return 0
  fi
  if ! ask_yes_no "$(tr_text brutal_uninstall_confirm)" "n"; then
    msg_warn "$(tr_text brutal_uninstall_aborted)"
    pause; return 0
  fi
  # 1. Unload the module.
  if brutal_is_loaded; then
    rmmod brutal 2>/dev/null || modprobe -r brutal 2>/dev/null || true
  fi
  # 2. Remove the DKMS record + source tree.
  if [ -n "$installed" ]; then
    ver_nov="${installed#v}"
    dkms remove "tcp-brutal/${ver_nov}" --all >/dev/null 2>&1 || true
    rm -rf "/usr/src/tcp-brutal-${ver_nov}" 2>/dev/null || true
  fi
  # 3. Remove brutalctl + the autoload config.
  rm -f /usr/local/bin/brutalctl 2>/dev/null || true
  rm -f /etc/modules-load.d/brutal.conf 2>/dev/null || true
  # 4. Let Hysteria2 fall back: regenerate its inbound if installed
  # (guarded by a config check; the old inbound is restored on
  # failure), then regenerate the subscriptions so the Brutal flag
  # flips off.
  check_brutal
  if proto_selected 0; then
    if [ -f "${SB_CONF_DIR}/01_hysteria2_inbounds.json" ]; then
      cp -f "${SB_CONF_DIR}/01_hysteria2_inbounds.json" "${SB_BACKUP_DIR}/01_hysteria2_inbounds.json.bak" 2>/dev/null || true
    fi
    make_self_signed_cert 2>/dev/null || true
    write_inbound 0 "${PORT_FOR[0]:-$DEFAULT_START_PORT}" "$WIZ_UUID" "$WIZ_NODE_NAME"
    save_install_env
    if check_config; then
      svc restart sing-box 2>/dev/null || true
    else
      if [ -f "${SB_BACKUP_DIR}/01_hysteria2_inbounds.json.bak" ]; then
        cp -f "${SB_BACKUP_DIR}/01_hysteria2_inbounds.json.bak" "${SB_CONF_DIR}/01_hysteria2_inbounds.json" 2>/dev/null || true
      fi
      msg_warn "$(tr_text brutal_uninstall_failed)"
      pause; return 1
    fi
  fi
  export_list >/dev/null 2>&1 || true
  msg_ok "$(tr_text brutal_uninstalled)"
  pause; return 0
}
# ---------------------------------------------------------------------------
# 21. Config file (-f) and command line parsing
# ---------------------------------------------------------------------------
# A config file is a simple KEY=VALUE file, one per line. Keys are the
# WIZ_* names without the prefix, e.g. START_PORT=8881, UUID=..., or
# the long option names in upper case.
load_config_file() {
  local file="$1" key val
  [ -s "$file" ] || return 1
  while IFS='=' read -r key val; do
    key="$(printf '%s' "$key" | tr -d ' \r')"
    val="$(printf '%s' "$val" | tr -d '\r' | sed -e 's/^"//' -e 's/"$//' -e "s/^'//" -e "s/'$//")"
    case "$key" in
      ''|\#*) continue ;;
      CHOOSE_PROTOCOLS) WIZ_PROTOCOLS="$val" ;;
      START_PORT) WIZ_START_PORT="$val" ;;
      PORT_NGINX) WIZ_NGINX_PORT="$val" ;;
      SERVER_IP) WIZ_SERVER_ADDR="$val" ;;
      CDN) WIZ_CDN="$val" ;;
      UUID|UUID_CONFIRM) WIZ_UUID="$val" ;;
      NODE_NAME|NODE_NAME_CONFIRM) WIZ_NODE_NAME="$val" ;;
      SUBSCRIBE) parse_subscribe_value "$val" ;;
      ARGO) case "${val,,}" in true|y|yes|1) WIZ_ARGO="try" ;; false|n|no|0) WIZ_ARGO="no" ;; esac ;;
      ARGO_DOMAIN) WIZ_ARGO_DOMAIN="$val" ;;
      ARGO_AUTH) WIZ_ARGO_AUTH="$val" ;;
      HY2_PORT_HOPPING_RANGE) WIZ_HY2_HOP="${val//-/:}" ;;
      HY2_REALM|REALM) case "${val,,}" in true|1|y|yes) WIZ_HY2_REALM="yes" ;; *) WIZ_HY2_REALM="no" ;; esac ;;
      BIND_INTERFACE) WIZ_BIND_IFACE="$val" ;;
      REALITY_PRIVATE) WIZ_REALITY_PRIV="$val" ;;
      LANGUAGE) case "${val^^}" in C*) LANG_CODE="C" ;; *) LANG_CODE="E" ;; esac; LANG_PRESET=1 ;;
    esac
  done < "$file"
  QUIET_INSTALL=1
}
parse_subscribe_value() {
  case "${1,,}" in
    dynamic) WIZ_SUBSCRIBE="dynamic" ;;
    true|y|yes|1) WIZ_SUBSCRIBE="yes" ;;
    false|n|no|0) WIZ_SUBSCRIBE="no" ;;
    *) WIZ_SUBSCRIBE="yes" ;;
  esac
}
show_help() {
  cat <<'EOF'
Usage: sing-box.sh [options]

`cj` is the shortcut: it opens the menu, and takes the same
arguments (`cj -n`, `cj -d`, `cj -s`, ...).

Interactive:
  (no options)        Open the menu (language, install or manage)
                      v1.0.5: on first run, if the sing-box core is
                      missing it is auto-installed (core + cloudflared
                      only, no protocols), and an empty install state
                      is created, then the installed menu (1-12) is
                      shown; add protocols from menu 8. Menu 8 now
                      enables + starts sing-box after saving, and
                      auto-enables the nginx subscription, so added
                      nodes listen and the /sub link opens.
                      v1.0.6: menu 8 asks for an Argo tunnel when CF
                      protocols are added (try / token / none); a try
                      tunnel's domain is resolved and matched to the
                      CF node links (tunnel domain on 443). nginx is
                      started safely (a stale master on 8080 is
                      reloaded first). `cj` remembers the last
                      language and go straight to the menu.
                      v1.0.8: menu 8 can install all protocols at
                      once — type 'all' at the add-protocols step to
                      add every uninstalled protocol (already
                      installed ones are kept); a single 'a' still
                      means only the first uninstalled protocol.
                      v1.0.9: CF node links fixed (Trojan/VMess gRPC
                      now use the Argo tunnel domain on 443 like the
                      other CF protocols; Shadowsocks 2022 is
                      direct-only); nginx now reverse-proxies
                      HTTPUpgrade and gRPC too, and a running nginx
                      is always reloaded after the config is written
                      so /sub opens. `cj` is created before
                      the language prompt, default to Chinese and go
                      straight to the menu; a failed re-download
                      prints a clear error instead of silently
                      doing nothing.
                      v1.0.10: Shadowsocks 2022 AES-256 drops the
                      (CF) label and moves after the CF group (now
                      no. 20, direct-only); VLESS / VMess / Trojan
                      + HTTP move up to 17 / 18 / 19. Machines
                      upgraded from an older version must re-pick
                      protocols in menu 8, because the saved
                      protocol numbers 16-19 have shifted.
                      v1.0.11: firewall UDP allow list fixed
                      (was 1|3|5|15, all TCP-only; now
                      0|4|7|9|19|23: Hysteria2, TUIC,
                      Shadowsocks, Snell v6, Shadowsocks 2022
                      AES-256, Shadowsocks 2022). Re-sync the
                      firewall after upgrading.
                      v1.0.13: the `http2` flag is removed from the
                      nginx listen sockets on 8080 (a v1.0.9
                      regression). An http2-only socket made plain
                      HTTP/1.1 requests to /sub come back as
                      "HTTP/0.9", so clients could not sync the
                      subscription at all. gRPC still goes through
                      `grpc_pass grpcs://` to the inbound.
                      Menu 8 can now remove all installed protocols
                      at once: type `all` at the remove step
                      (a single `a` still removes only the first
                      one); the confirm step still applies.
                      v1.0.14: 8 protocols are removed (19 left):
                      ShadowTLS, Naive, Snell v6, VLESS +
                      HTTPUpgrade, Trojan + gRPC, VMess + gRPC,
                      VLESS + HTTP, VMess + HTTP — all timed out
                      in user tests (CF gRPC is officially
                      unsupported over a public tunnel hostname;
                      CF HTTP transport is fragile; ShadowTLS
                      handshake fails; Naive needs a client that
                      skips cert verification; Snell v6 needs a
                      v6 client). CF links now use the CDN
                      preferred domain as the server address with
                      SNI / Host = Argo tunnel domain, and
                      VLESS + TCP + TLS carries allowInsecure=1.
                      Machines upgraded from an older version
                      must re-pick protocols in menu 8, because
                      the saved protocol numbers have shifted.

Short options:
  -s                  Toggle sing-box service
  -a                  Toggle Argo service
  -t                  Change Argo settings
  -d                  Change configuration
  -u                  Uninstall
  -n                  Show node links
  -v                  Sync Sing-box and Argo to the latest version
  --update-script       Upgrade the script itself to the latest version
  -b                  Upgrade kernel, install BBR, DD script
  -r                  Add / remove protocols
  --sync-argo           Sync the Argo tunnel domain and re-export
                        the subscription (used by the 5-minute timer)
  -E                  English messages
  -C                  Chinese messages (简体中文)
  -K                  Quick install (all protocols, defaults)
  -L                  Quick install, Chinese messages
  -f FILE             Load answers from a KEY=VALUE config file
  -F FILE             Same as -f
  -h, --help          Show this help

Long options (non-interactive install):
  --LANGUAGE en|zh
  --CHOOSE_PROTOCOLS a|b c ...
  --START_PORT 8881
  --PORT_NGINX 8080
  --SERVER_IP 1.2.3.4
  --CDN skk.moe
  --UUID_CONFIRM <uuid>
  --NODE_NAME_CONFIRM <name>
  --SUBSCRIBE yes|no|dynamic
  --ARGO true|false
  --ARGO_DOMAIN example.com
  --ARGO_AUTH <token or json>
  --HY2_PORT_HOPPING_RANGE 20000:21000
  --HY2_REALM true|false
  --BIND_INTERFACE eth0
  --REALITY_PRIVATE <private key>

Examples:
  One-liner install (menu, choose yourself):
    bash <(wget -qO- https://raw.githubusercontent.com/caoj8898-tech/jiaoben/main/sing-box.sh)
  One-liner quick install, English (all protocols, defaults):
    bash <(wget -qO- https://raw.githubusercontent.com/caoj8898-tech/jiaoben/main/sing-box.sh) -K
  One-liner quick install, Chinese:
    bash <(wget -qO- https://raw.githubusercontent.com/caoj8898-tech/jiaoben/main/sing-box.sh) -L
  (The repo must be public for the link above to work; a private repo returns 404.)
  bash sing-box.sh -K
  bash sing-box.sh --CHOOSE_PROTOCOLS b --START_PORT 8881 --SERVER_IP 1.2.3.4
  bash sing-box.sh -f /root/install.conf
EOF
}
# Parse arguments. Sets globals and, for action flags, runs the action
# and exits. Install flags fall through to the menu / install logic.
parse_args() {
  local i=0
  while [ $# -gt 0 ]; do
    case "$1" in
      -h|--help) show_help; exit 0 ;;
      -E) LANG_CODE="E"; LANG_PRESET=1 ;;
      -C|-B) LANG_CODE="C"; LANG_PRESET=1 ;;
      -L) LANG_CODE="C"; LANG_PRESET=1; FAST_INSTALL=1 ;;
      -K) FAST_INSTALL=1 ;;
      -s) refresh_status; toggle_service sing-box "Sing-box"; exit 0 ;;
      -a) refresh_status; toggle_service argo "Argo"; exit 0 ;;
      -t) change_argo_menu; exit 0 ;;
      -d) change_config_menu; exit 0 ;;
      -u) QUIET_INSTALL=1; run_uninstall; exit 0 ;;
      -n) export_list; exit 0 ;;
      -v) show_version; exit 0 ;;
      --update-script) update_script; exit 0 ;;
      --post-update) local rc=0; post_update_regen; rc=$?; exit "$rc" ;;
      -b) run_speed_test; exit 0 ;;
      -r) change_protocols_menu; exit 0 ;;
      --sync-argo) sync_argo_domain; exit 0 ;;
      -f|-F) shift; CONFIG_FILE="${1:-}"; [ -n "$CONFIG_FILE" ] && load_config_file "$CONFIG_FILE" ;;
      --LANGUAGE) shift; case "${1^^}" in C*) LANG_CODE="C" ;; *) LANG_CODE="E" ;; esac; LANG_PRESET=1 ;;
      --LANGUAGE=*) case "${1#*=}" in C*|c*) LANG_CODE="C" ;; *) LANG_CODE="E" ;; esac; LANG_PRESET=1 ;;
      --CHOOSE_PROTOCOLS) shift; WIZ_PROTOCOLS="$1"; QUIET_INSTALL=1 ;;
      --CHOOSE_PROTOCOLS=*) WIZ_PROTOCOLS="${1#*=}"; QUIET_INSTALL=1 ;;
      --START_PORT) shift; WIZ_START_PORT="$1" ;;
      --START_PORT=*) WIZ_START_PORT="${1#*=}" ;;
      --PORT_NGINX) shift; WIZ_NGINX_PORT="$1" ;;
      --PORT_NGINX=*) WIZ_NGINX_PORT="${1#*=}" ;;
      --SERVER_IP) shift; WIZ_SERVER_ADDR="$1" ;;
      --SERVER_IP=*) WIZ_SERVER_ADDR="${1#*=}" ;;
      --VMESS_HOST_DOMAIN|--VLESS_HOST_DOMAIN) shift; WIZ_CDN="$1" ;;
      --CDN) shift; WIZ_CDN="$1" ;;
      --CDN=*) WIZ_CDN="${1#*=}" ;;
      --UUID_CONFIRM) shift; WIZ_UUID="$1" ;;
      --UUID_CONFIRM=*) WIZ_UUID="${1#*=}" ;;
      --NODE_NAME_CONFIRM)
        shift
        local names=()
        while [ $# -gt 0 ] && [[ "$1" != -* ]]; do names+=("$1"); shift; done
        WIZ_NODE_NAME="${names[*]}"
        # The while loop stopped on the next flag (or end of args).
        # Continue without the outer shift so that flag is processed
        # normally on the next iteration.
        continue
        ;;
      --SUBSCRIBE) shift; parse_subscribe_value "$1" ;;
      --SUBSCRIBE=*) parse_subscribe_value "${1#*=}" ;;
      --ARGO) shift; case "${1,,}" in true|y|yes|1) WIZ_ARGO="try" ;; false|n|no|0) WIZ_ARGO="no" ;; esac ;;
      --ARGO=*) case "${1#*=}" in true|y|yes|1) WIZ_ARGO="try" ;; *) WIZ_ARGO="no" ;; esac ;;
      --ARGO_DOMAIN) shift; WIZ_ARGO_DOMAIN="$1" ;;
      --ARGO_DOMAIN=*) WIZ_ARGO_DOMAIN="${1#*=}" ;;
      --ARGO_AUTH) shift; WIZ_ARGO_AUTH="$1" ;;
      --ARGO_AUTH=*) WIZ_ARGO_AUTH="${1#*=}" ;;
      --HY2_PORT_HOPPING_RANGE) shift; WIZ_HY2_HOP="${1//-/:}" ;;
      --HY2_PORT_HOPPING_RANGE=*) WIZ_HY2_HOP="${1#*=}"; WIZ_HY2_HOP="${WIZ_HY2_HOP//-/:}" ;;
      --HY2_REALM|--REALM) shift; case "${1,,}" in true|1|y|yes) WIZ_HY2_REALM="yes" ;; *) WIZ_HY2_REALM="no" ;; esac ;;
      --HY2_REALM=*|--REALM=*) case "${1#*=}" in true|1|y|yes) WIZ_HY2_REALM="yes" ;; *) WIZ_HY2_REALM="no" ;; esac ;;
      --BIND_INTERFACE) shift; WIZ_BIND_IFACE="$1"; [ "${WIZ_BIND_IFACE,,}" = "default" ] && WIZ_BIND_IFACE="" ;;
      --BIND_INTERFACE=*) WIZ_BIND_IFACE="${1#*=}" ;;
      --REALITY_PRIVATE) shift; WIZ_REALITY_PRIV="$1" ;;
      --REALITY_PRIVATE=*) WIZ_REALITY_PRIV="${1#*=}" ;;
      -U|--uninstall) QUIET_INSTALL=1; run_uninstall; exit 0 ;;
      *) msg_warn "Unknown option: $1 (use --help)"; ;;
    esac
    shift
    i=$((i + 1))
    [ "$i" -gt 200 ] && break
  done
}
# ---------------------------------------------------------------------------
# 22. Entry point
# ---------------------------------------------------------------------------
main() {
  # -U anywhere means uninstall, even before language selection.
  case " $* " in
    *" -U "*|*" -u "*) : ;;
  esac
  # v1.0.6: `cj` remembers the last language, so it goes
  # straight to the menu instead of asking again. A saved language
  # is only a default: -E / -C / --LANGUAGE in parse_args still
  # override it, and single-action flags (cj -n, cj -d, ...) use it too.
  if [ -s "${SB_HOME}/lang" ]; then
    local _saved_lang=""
    _saved_lang="$(cat "${SB_HOME}/lang" 2>/dev/null || true)"
    case "$_saved_lang" in E|C) LANG_CODE="$_saved_lang"; LANG_PRESET=1 ;; esac
  fi
  # v1.0.9: invoked via `cj` with no saved language and no
  # explicit flag: default to Chinese and go straight to the menu.
  # The old behaviour asked for a language on every first run, so
  # `cj` looked like it did nothing -- it was sitting at a language
  # prompt the user did not expect. Explicit -E / -C / --LANGUAGE
  # in parse_args() still override this default.
  if [ "${SB_VIA_SHORTCUT:-0}" = "1" ] && [ "${LANG_PRESET:-0}" != "1" ]; then
    LANG_CODE="C"; LANG_PRESET=1
  fi
  parse_args "$@"
  require_root
  detect_os
  detect_arch
  # v1.0.44: fix the permissions of credential files written by
  # older versions (644) on every run, including the 5-minute
  # timer runs -- cheap (a few chmod calls) and self-healing.
  harden_credential_files
  # v1.0.19: make sure qrencode exists so the subscription QR code
  # shows on a fresh server without a manual install. Best-effort;
  # a failed install never aborts the script.
  ensure_qrencode || true
  # v1.0.9: create cj BEFORE the language prompt. The old code
  # only created them right before main_menu(), so if the user
  # exited at the language prompt (or the script died earlier),
  # `cj` never existed at all. Creating them here costs nothing
  # (create_shortcut is idempotent) and guarantees they exist
  # after even a single interrupted one-liner run.
  create_shortcut
  pick_language
  # Remember the language for the next `cj` run.
  mkdir -p "$SB_HOME" 2>/dev/null || true
  printf '%s\n' "$LANG_CODE" > "${SB_HOME}/lang" 2>/dev/null || true
  msg_info "$(tr_text checking_system)"
  detect_public_ip
  refresh_status
  # Non-interactive install: --CHOOSE_PROTOCOLS or a config file.
  if [ "$QUIET_INSTALL" = "1" ] && [ -n "$WIZ_PROTOCOLS" ]; then
    apply_quiet_defaults
    run_install
    exit 0
  fi
  if [ "$FAST_INSTALL" = "1" ]; then
    apply_quiet_defaults
    WIZ_SUBSCRIBE="yes"
    WIZ_ARGO="try"
    run_install
    exit 0
  fi
  # v1.0.3: first-run core auto-install (sing-box binary +
  # cloudflared only, no protocols). Runs once on the interactive
  # menu path; quick installs and single-action flags have already
  # exited above. Failure only warns / stays in the uninstalled menu.
  ensure_core_installed || true
  # v1.0.28: Xray auto-install for ArgoX (binary + service only).
  # Runs once on the interactive menu path; failure only warns.
  ensure_xray || true
  # v1.0.29: one-click self-healing (cloudflared path repair +
  # start installed-but-stopped services). Interactive menu path
  # only; silent when fine, failure only warns.
  ensure_self_heal || true
  # v1.0.30: auto-Argo prompt — CF protocols installed but no
  # Argo tunnel configured yet: ask try (default) or token, set
  # it up, regenerate the subscription + nginx config. Interactive
  # menu path only; silent when Argo is already configured or no
  # CF protocol is installed, failure only warns.
  ensure_argo_for_cf || true
  refresh_status
  # v1.0.2: create cj before showing the menu, whether installed
  # or not. Previously create_shortcut() only ran inside run_install(),
  # so `cj` did not exist at all on a fresh machine.
  create_shortcut
  main_menu
}
main "$@"
