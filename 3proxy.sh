#!/usr/bin/env bash
# =============================================================================
# 3proxy 一键安装 / 卸载脚本
# 支持系统：Ubuntu
# 用法：
#   安装：sudo bash 3proxy.sh [-I]
#   卸载：sudo bash 3proxy.sh --uninstall
# 幂等性设计：已安装则提示信息并退出，不覆盖原有配置
# =============================================================================

set -euo pipefail

# ─────────────────────────────────────────────
# 可自定义变量
# ─────────────────────────────────────────────
PROXY_VERSION="1.0.3"
ARCH="x86_64"
DEB_FILE="3proxy-${PROXY_VERSION}.${ARCH}.deb"
DOWNLOAD_URL="https://github.com/3proxy/3proxy/releases/download/${PROXY_VERSION}/${DEB_FILE}"
CFG_TEMPLATE_URL="https://raw.githubusercontent.com/syklabs/3proxy-installer/main/3proxy.cfg"

ADD_USER_SCRIPT="/bin/add3proxyuser"
CFG_DIR="/etc/3proxy"
CFG_PATH="${CFG_DIR}/3proxy.cfg"
CFG_SUB_DIR="${CFG_DIR}/conf"
CFG_SUB_USER_PATH="${CFG_SUB_DIR}/passwd"
CFG_SUB_COUNTERS_PATH="${CFG_SUB_DIR}/counters"
CFG_SUB_BANDLIMITERS_PATH="${CFG_SUB_DIR}/bandlimiters"
LOG_DIR="/var/log/3proxy"
DB_DIR="/var/lib/3proxy"

# 代理端口（部署时自动替换 3proxy.cfg 中的端口占位符）
HTTP_PORT=11038
SOCKS_PORT=11080
ADMIN_PORT=3080

# 用户名 & 密码
ADMIN_USER="admin"
ADMIN_PASS=$(tr -dc 'A-Za-z0-9!@#$%^&*_+-' </dev/urandom | head -c 16 || true)
NORMAL_USER="soorush"
NORMAL_PASS=$(tr -dc 'A-Za-z0-9!@#$%^&*_+-' </dev/urandom | head -c 16 || true)

# 是否自动配置了 UFW
UFW_STATUS=0

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
GRAY="\033[0;90m"
ORANGE='\033[38;5;208m'
PINK='\033[38;5;213m'
GOLD='\033[38;5;220m'
SKY='\033[38;5;117m'
BOLD='\033[1m'
NC='\033[0m' # 重置颜色

info()    { echo -e "${CYAN}[INFO]${NC}  $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }
success() { echo -e "${GREEN}[ OK ]${NC}    $*"; }
title()  { echo -e "\n${BLUE}========== $1 ==========${NC}"; }

# ─────────────────────────────────────────────
# root 权限检查
# ─────────────────────────────────────────────
check_root() {
    [[ $EUID -eq 0 ]] || error "请使用 root 或 sudo 运行此脚本：sudo bash $0"
}

# ─────────────────────────────────────────────
# 系统检查
# ─────────────────────────────────────────────
check_ubuntu() {
    [[ -f /etc/os-release ]] || error "无法识别操作系统，仅支持 Ubuntu。"
    # shellcheck disable=SC1091
    source /etc/os-release
    [[ "${ID}" == "ubuntu" ]] || error "当前系统为 ${PRETTY_NAME}，本脚本仅支持 Ubuntu。"
    info "操作系统检测通过：${PRETTY_NAME}"
}

# ─────────────────────────────────────────────
# 前置工具检查
# ─────────────────────────────────────────────
check_prerequisites() {
    local missing=()
    for cmd in curl systemctl dpkg apt-get; do
        command -v "${cmd}" &>/dev/null || missing+=("${cmd}")
    done
    if [[ ${#missing[@]} -gt 0 ]]; then
        error "缺少必要工具：${missing[*]}，请先安装后重试。"
    fi
    info "前置工具检查通过。"
}

check_already_installed() {
    if dpkg -s 3proxy 2>/dev/null | grep -q '^Status: install ok installed'; then
        local installed_version
        installed_version=$(dpkg -s 3proxy | grep '^Version' | awk '{print $2}')
        warn "3proxy 已安装（版本：${installed_version}），跳过安装。"
        warn "如需重新安装，请先执行卸载：sudo bash $0 --uninstall"
        exit 0
    fi
}

# ─────────────────────────────────────────────
# 获取公网 IP（依次尝试多个服务，提高可靠性）
# ─────────────────────────────────────────────
get_public_ip() {
    info "正在获取服务器公网 IP..." >&2
    local ip=""
    local services=(
        "https://api.ipify.org"
        "https://ifconfig.me"
        "https://icanhazip.com"
        "https://checkip.amazonaws.com"
    )
    for svc in "${services[@]}"; do
        ip=$(curl -s --max-time 5 "${svc}" 2>/dev/null | tr -d '[:space:]') || true
        if [[ "${ip}" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; then
            echo "${ip}"
            return 0
        fi
    done
    error "无法自动获取公网 IP，请检查网络连接后重试。"
}

# ─────────────────────────────────────────────
# 下载并安装 3proxy
# ─────────────────────────────────────────────
install_3proxy() {
    local tmp_deb="/tmp/${DEB_FILE}"

    info "下载 3proxy ${PROXY_VERSION}..."
    if [[ -f "${tmp_deb}" ]]; then
        warn "检测到已下载的安装包，跳过下载：${tmp_deb}"
    else
        curl -fL --progress-bar -o "${tmp_deb}" "${DOWNLOAD_URL}" \
            || error "下载失败，请检查网络或手动下载：${DOWNLOAD_URL}"
    fi

    info "更新软件包列表..."
    apt-get update -qq

    info "安装 3proxy..."
    # dpkg -i 安装本地 deb；若有依赖缺失，apt-get install -f 自动补全
    if ! dpkg -i "${tmp_deb}"; then
        apt-get install -f -y || error "依赖修复失败，3proxy 安装未完成"
    fi

    rm -f "${tmp_deb}"
    success "3proxy 安装完成。"
}

# ─────────────────────────────────────────────
# 添加代理用户
# ─────────────────────────────────────────────
add_users() {
    info "创建代理用户..."

    local add_user_script="${ADD_USER_SCRIPT}"
    if [[ ! -f "${add_user_script}" ]]; then
        add_user_script="/usr/bin/add3proxyuser.sh"
    fi
    [[ -f "${add_user_script}" ]] \
        || error "未找到用户添加工具 ${ADD_USER_SCRIPT} 或 ${add_user_script}"

    chmod +x "${add_user_script}"
    # 创建两个用户
    bash "${add_user_script}" "${ADMIN_USER}"  "${ADMIN_PASS}"
    bash "${add_user_script}" "${NORMAL_USER}" "${NORMAL_PASS}"
    success "用户 ${ADMIN_USER} / ${NORMAL_USER} 创建完成。"
}

# ─────────────────────────────────────────────
# 部署配置文件
# ─────────────────────────────────────────────
prepare_config_template() {
    local script_path="${BASH_SOURCE[0]:-}"
    if [[ -f "${script_path}" ]]; then
        local script_dir
        script_dir=$(cd -- "$(dirname -- "${script_path}")" && pwd)
        CFG_TEMPLATE="${script_dir}/3proxy.cfg"
        [[ -f "${CFG_TEMPLATE}" ]] \
            || error "未找到配置文件模板：${CFG_TEMPLATE}，请确保 3proxy.cfg 与本脚本在同一目录下。"
        return
    fi

    CFG_TEMPLATE=$(mktemp -t 3proxy-config.XXXXXX)
    trap 'rm -f -- "${CFG_TEMPLATE}"' EXIT
    info "下载 3proxy 配置模板..."
    curl -fsSL --connect-timeout 10 --max-time 30 -o "${CFG_TEMPLATE}" "${CFG_TEMPLATE_URL}" \
        || error "下载配置文件模板失败：${CFG_TEMPLATE_URL}"
    [[ -s "${CFG_TEMPLATE}" ]] || error "下载的配置文件模板为空：${CFG_TEMPLATE_URL}"
}

deploy_config() {
    local public_ip="$1"
    info "部署配置文件..."

    # 确保运行时目录存在（log 目录不会自动创建）
    mkdir -p "${LOG_DIR}"
    mkdir -p "${DB_DIR}"
    mkdir -p "${CFG_SUB_DIR}"

    local proxy_user
    proxy_user=$(grep -i '^User=' /lib/systemd/system/3proxy.service 2>/dev/null \
                 | cut -d= -f2 | tr -d '[:space:]') || true
    proxy_user="${proxy_user:-proxy}"

    chown -R "${proxy_user}:${proxy_user}" "${LOG_DIR}"
    chown -R "${proxy_user}:${proxy_user}" "${DB_DIR}"
    chown -R "${proxy_user}:${proxy_user}" "${CFG_SUB_DIR}"
    chmod 750 "${LOG_DIR}" "${DB_DIR}"

    # 替换公网 IP 占位符后写入目标位置
    sed \
      -e "s|@@PUBLIC_IP@@|${public_ip}|g" \
      -e "s|@@HTTP_PORT@@|${HTTP_PORT}|g" \
      -e "s|@@SOCKS_PORT@@|${SOCKS_PORT}|g" \
      -e "s|@@ADMIN_PORT@@|${ADMIN_PORT}|g" \
      "${CFG_TEMPLATE}" > "${CFG_PATH}"
    chmod 644 "${CFG_PATH}"

    # 创建 include 引用的文件（文件不存在时 3proxy 会拒绝启动）
    touch "${CFG_SUB_USER_PATH}"
    touch "${CFG_SUB_COUNTERS_PATH}"
    touch "${CFG_SUB_BANDLIMITERS_PATH}"

    success "配置文件已写入：${CFG_PATH}"
}

# ─────────────────────────────────────────────
# UFW 防火墙放行
# ─────────────────────────────────────────────
configure_firewall() {
    info "检查 UFW 是否已安装..."
    if command -v ufw &>/dev/null; then
        info "检测到 UFW，正在添加代理端口放行规则..."
        ufw allow "${SOCKS_PORT}/tcp" comment "3proxy SOCKS5"
        ufw allow "${HTTP_PORT}/tcp" comment "3proxy HTTP"
        info "代理端口放行规则已添加。"
        ufw status numbered
        UFW_STATUS=1
    else
        warn "未检测到 UFW，跳过自动配置。"
        UFW_STATUS=0
    fi
}

# ─────────────────────────────────────────────
# 启动服务
# ─────────────────────────────────────────────
start_service() {
    info "启动 3proxy 服务..."
    systemctl daemon-reload
    systemctl enable 3proxy

    if systemctl restart 3proxy; then
        success "3proxy 服务启动成功！"
    else
        # restart 失败时直接拿最近日志辅助排查
        echo ""
        journalctl -u 3proxy -n 20 --no-pager >&2
        error "3proxy 服务启动失败。"
        exit 1
    fi
    echo ""
}

# ─────────────────────────────────────────────
# 卸载
# ─────────────────────────────────────────────
uninstall_3proxy() {
    info "停止并禁用 3proxy 服务..."
    systemctl stop    3proxy 2>/dev/null || true
    systemctl disable 3proxy 2>/dev/null || true

    info "卸载 3proxy 软件包..."
    apt-get purge -y 3proxy || dpkg --purge 3proxy 2>/dev/null || true
    systemctl daemon-reload

    info "清理日志和计数器目录..."
    rm -rf "${LOG_DIR}" "${DB_DIR}"

    # conf 目录含用户密码等数据，单独询问是否删除
    # 非交互环境（管道/CI）下 read 超时 30s，默认保留
    if [[ -d "${CFG_DIR}" ]]; then
        local confirm=""
        read -r -t 30 -p "是否同时删除配置目录 ${CFG_DIR}（含用户密码等数据）？[y/N] " confirm || true
        if [[ "${confirm:-N}" =~ ^[Yy]$ ]]; then
            rm -rf "${CFG_DIR}"
            info "配置目录已删除。"
        else
            info "配置目录已保留：${CFG_DIR}"
        fi
    fi

    # 移除 UFW 规则（若存在）
    if command -v ufw &>/dev/null; then
        info "移除 UFW 规则..."
        ufw delete allow "${HTTP_PORT}/tcp" 2>/dev/null || true
        ufw delete allow "${SOCKS_PORT}/tcp" 2>/dev/null || true
        ufw delete allow "${ADMIN_PORT}/tcp"  2>/dev/null || true
    fi

    success "3proxy 已完全卸载。"
}

# ─────────────────────────────────────────────
# 安装完成摘要
# ─────────────────────────────────────────────
print_summary() {
    systemctl status 3proxy
    echo ""
    local public_ip="$1"
    echo -e "${GREEN}============================================================${NC}"
    echo -e "${GREEN}  3proxy 安装完成！${NC}"
    echo -e "${GREEN}============================================================${NC}"
    echo -e "  公网 IP       : ${CYAN}${public_ip}${NC}"
    echo -e "  Web 管理界面  : ${CYAN}http://${public_ip}:${ADMIN_PORT}${NC} （可选，远程访问按需放行）"
    echo -e "  管理员账号    : ${CYAN}${ADMIN_USER}${NC}"
    echo -e "  管理员密码    : ${CYAN}${ADMIN_PASS}${NC}"
    echo -e "  SOCKS5 代理   : ${CYAN}${public_ip}:${SOCKS_PORT}${NC}"
    echo -e "  代理账号      : ${CYAN}${NORMAL_USER}${NC}"
    echo -e "  代理密码      : ${CYAN}${NORMAL_PASS}${NC}"
    echo ""
    echo -e "  查看服务状态  : systemctl status 3proxy"
    echo -e "  实时日志      : tail -f ${LOG_DIR}/3proxy-*.log"
    echo -e "${GREEN}============================================================${NC}"
    echo ""
    if [[ ${UFW_STATUS} -eq 0 ]]; then
        echo -e "${ORANGE}${BOLD}✔️ 未检测到 UFW，已跳过自动配置，如需使用请手动安装配置：${NC}"
        echo -e "${ORANGE}${BOLD}    apt-get install -y ufw${NC}"
        echo -e "${ORANGE}${BOLD}    ufw allow ${HTTP_PORT}/tcp comment \"3proxy HTTP\"  # 启用 HTTP 代理时使用${NC}"
        echo -e "${ORANGE}${BOLD}    ufw allow ${SOCKS_PORT}/tcp comment \"3proxy SOCKS5\"${NC}"
        echo ""
    fi
    echo -e "${GOLD}${BOLD}✔️ Web 管理端口 (${ADMIN_PORT}) 默认不放行，并无实际用途，若需要请手动放行：${NC}"
    echo -e "${GOLD}${BOLD}    ufw allow ${ADMIN_PORT}/tcp comment \"3proxy Admin\"${NC}"
    echo ""
    echo -e "${SKY}${BOLD}✔️ 如果使用腾讯云、阿里云等云主机，需要在安全组中放行相应端口${NC}"
    echo ""
    # 保存到文件
    cat > /root/3proxy_${public_ip}.txt << SAVEEOF
===== 3proxy 信息 =====
公网 IP       : ${public_ip}
Web 管理界面  : http://${public_ip}:${ADMIN_PORT}
管理员账号    : ${ADMIN_USER}
管理员密码    : ${ADMIN_PASS}
SOCKS5 代理   : ${public_ip}:${SOCKS_PORT}
代理账号      : ${NORMAL_USER}
代理密码      : ${NORMAL_PASS}
SAVEEOF

    chmod 600 /root/3proxy_${public_ip}.txt
    echo -e "${PINK}${BOLD}✔️ 所有信息已保存到 /root/3proxy_${public_ip}.txt（权限已设为仅 root 可读）${NC}"
    echo -e "${PINK}${BOLD}  请妥当存储 3proxy_${public_ip}.txt，一旦丢失密码将无法找回！${NC}"
}

# ─────────────────────────────────────────────
# 主流程
# ─────────────────────────────────────────────
main() {
    case "${1:-}" in
        --uninstall)
            check_root
            check_ubuntu
            uninstall_3proxy
            ;;
        ""|-I)
            check_root
            check_ubuntu
            check_prerequisites
            check_already_installed
            prepare_config_template

            local public_ip
            public_ip=$(get_public_ip)
            success "获取到公网 IP：${public_ip}"

            install_3proxy
            deploy_config "${public_ip}"
            add_users
            configure_firewall
            start_service
            print_summary "${public_ip}"
            ;;
        *)
            echo "用法："
            echo "  安装：sudo bash 3proxy.sh [-I]"
            echo "  卸载：sudo bash 3proxy.sh --uninstall"
            exit 1
            ;;
    esac
}

main "$@"
