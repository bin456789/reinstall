#!/usr/bin/env sh
# shellcheck shell=bash
# shellcheck disable=SC2086

# nixos 默认的配置不会生成 /bin/bash，因此需要用 /usr/bin/env
# alpine 默认没有 bash，因此 shebang 用 sh，再 exec 切换到 bash

set -eE
confhome=https://raw.githubusercontent.com/bin456789/reinstall/main
confhome_cn=https://cnb.cool/bin456789/reinstall/-/git/raw/main
# confhome_cn=https://www.ghproxy.cc/https://raw.githubusercontent.com/bin456789/reinstall/main

# 国内软件源镜像主机，可用 --mirror 覆盖
cn_mirror=mirror.nju.edu.cn
mirror_custom=

# Windows 安装后沿用安装时的网络配置（DHCP 拿到的地址也写成静态）
# 可用 --no-keep-netconf 关闭
keep_netconf=1

# 用于判断 reinstall.sh 和 trans.sh 是否兼容
SCRIPT_VERSION=9A3D5C71-2B48-4E6F-8D93-6C1F4B7A2E50

# --install-now：不写引导项、不 reboot，用 kexec 直接进入中间系统
# 只能在 live / rescue 系统里用（此时目标盘没有被占用）
install_now=false

# 记录要用到的 windows 程序，运行时输出删除 \r
WINDOWS_EXES='cmd powershell wmic reg diskpart netsh bcdedit mountvol'

BOOT_ENTEY_START_MARK='### BEGIN reinstall.sh ###'
BOOT_ENTEY_END_MARK='### END reinstall.sh ###'

# 临时目录
# 不用 /tmp，因为 /tmp 挂载在内存的话，可能不够空间
tmp=/reinstall-tmp

# 强制 linux 程序输出英文，防止 grep 不到想要的内容
# https://www.gnu.org/software/gettext/manual/html_node/The-LANGUAGE-variable.html
export LC_ALL=C

# 处理部分用户用 su 切换成 root 导致环境变量没 sbin 目录
# 也能处理 cygwin bash 没有添加 -l 运行 reinstall.sh
# 不要漏了最后的 $PATH，否则会找不到 windows 系统程序例如 diskpart
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH

# 如果不是 bash 的话，继续执行会有语法错误，因此在这里判断是否 bash
if [ -z "$BASH" ] ||
    # el 的 sh 是 bash 运行在 posix 模式，依然有 $BASH 和 $BASH_VERSION
    { [ -n "$BASH" ] && [ -n "$POSIXLY_CORRECT" ]; }; then
    if ! command -v bash >/dev/null; then
        if [ -f /etc/alpine-release ]; then
            if ! apk add bash; then
                echo "Error while install bash." >&2
                exit 1
            fi
        else
            echo "Please run this script with bash." >&2
            exit 1
        fi
    fi
    exec bash "$0" "$@"
fi

# 好像跟 trap SIGINT 有冲突
# 记录日志，过滤含有 password 的行
# exec > >(tee >(grep -iv password >>/reinstall.log)) 2>&1
THIS_SCRIPT=$(readlink -f "$0")
trap 'trap_err $LINENO $?' ERR

trap_err() {
    line_no=$1
    ret_no=$2

    error "Line $line_no return $ret_no"
    sed -n "$line_no"p "$THIS_SCRIPT"
}

is_in_windows() {
    [ "$(uname -o)" = Cygwin ] || [ "$(uname -o)" = Msys ]
}

if is_in_windows; then
    reinstall_____='.\reinstall.bat'
else
    reinstall_____='sh reinstall.sh'
fi

usage_and_exit() {
    # kali 官网的 202x.x iso 安装后，apt 源是 kali-rolling
    # 微软商店的 wsl kali，apt 源是 kali-last-snapshot
    cat <<EOF
Usage: $reinstall_____ anolis      7|8|23
                       opencloudos 8|9|23
                       rocky       8|9|10
                       oracle      8|9|10
                       almalinux   8|9|10
                       centos      9|10
                       fnos        1
                       fygoos      1
                       nixos       26.11
                       fedora      44|45
                       debian      9|10|11|12|13
                       alpine      3.22|3.23|3.24|3.25
                       opensuse    16.0|16.1|tumbleweed
                       kali        last-snapshot|rolling
                       openeuler   20.03|22.03|24.03|26.09
                       ubuntu      18.04|20.04|22.04|24.04|26.04|26.10 [--minimal]
                       arch
                       gentoo
                       aosc
                       redhat      --img="http://access.cdn.redhat.com/xxx.qcow2"
                       dd          --img="http://xxx.com/yyy.zzz" (raw image stores in raw/vhd/tar/gz/xz/zst)
                       windows     --image-name="windows xxx yyy" --lang=xx-yy
                       windows     --image-name="windows xxx yyy" --iso="http://xxx.com/xxx.iso"
                       netboot.xyz
                       talos
                       reset

       Options:        For Linux/Windows:
                       [--username    USERNAME]
                       [--password    PASSWORD]
                       [--ssh-key     KEY]
                       [--ssh-port    PORT]
                       [--web-port    PORT]
                       [--frpc-config PATH]
                       [--install-now]            (live/rescue only, kexec into install env, no bootloader, no reboot)

                       For Windows Only:
                       [--allow-ping]
                       [--rdp-port    PORT]
                       [--add-driver  INF_OR_DIR]  (only for iso installation)
                       [--no-auto-drivers]         (only for iso installation)
                       [--no-keep-netconf]         (Windows keeps DHCP instead of the current static address)

                       For Linux Only:
                       [--hostname    HOSTNAME]
                       [--dns         DNS]        (comma or space separated, applies to install env and final system)
                       [--mirror      HOST]       (china mirror host, always used, e.g. mirrors.sjtug.sjtu.edu.cn)
                       [--no-cloud-kernel]         (only for Debian/Ubuntu/Alpine/openSUSE)

       Manual:         https://github.com/bin456789/reinstall

EOF
    exit 1
}

info() {
    local msg
    if [ "$1" = false ]; then
        shift
        msg=$*
    else
        msg="***** $(to_upper <<<"$*") *****"
    fi
    echo_color_text '\e[32m' "$msg" >&2
}

warn() {
    local msg
    if [ "$1" = false ]; then
        shift
        msg=$*
    else
        msg="Warning: $*"
    fi
    echo_color_text '\e[33m' "$msg" >&2
}

error() {
    echo_color_text '\e[31m' "***** ERROR *****" >&2
    echo_color_text '\e[31m' "$*" >&2
}

echo_color_text() {
    color="$1"
    shift
    plain="\e[0m"
    echo -e "$color$*$plain"
}

error_and_exit() {
    error "$@"
    exit 1
}

show_dd_tips() {
    warn false '********** 提醒 Info **********'
    warn false '用户名/密码/公钥仅用于安装时登录 SSH 查看日志/救砖，不会应用到新系统。'
    warn false '镜像的用户名/密码/公钥不会被修改。'
    warn false
    warn false 'The Username/Password/Public Key is only for SSH login to view logs or rescue the system during installation, it will not be applied to the new system.'
    warn false 'The Username/Password/Public Key inside the image will NOT be modified.'
    warn false '**********************************'
}

show_fnos_tips() {
    warn false '********** 提醒 Info **********'
    warn false '用户名/密码/公钥仅用于安装时登录 SSH 查看日志/救砖，不会应用到新系统。'
    warn false '安装完成后，你需要尽快到 http://IP:5666 配置账号密码。'
    warn false '安装完成后，SSH 服务不会开启，你需要到 http://IP:5666 自行开启。'
    warn false
    warn false 'The Username/Password/Public Key is only for SSH login to view logs or rescue the system during installation, it will not be applied to the new system.'
    warn false 'After installation, you need to config the username and password on http://IP:5666 as soon as possible.'
    warn false 'After installation, SSH Service is disabled. You need to enable it from http://IP:5666.'
    warn false '**********************************'
}

show_url_in_args() {
    while [ $# -gt 0 ]; do
        case "$1" in
        [Hh][Tt][Tt][Pp][Ss]://* | [Hh][Tt][Tt][Pp]://* | [Mm][Aa][Gg][Nn][Ee][Tt]:*) echo "$1" ;;
        esac
        shift
    done
}

curl() {
    is_have_cmd curl || install_pkg curl

    # 显示 url
    show_url_in_args "$@" >&2

    # 添加 -f, --fail，不然 404 退出码也为0
    # 32位 cygwin 已停止更新，证书可能有问题，先添加 --insecure
    # centos 7 curl 不支持 --retry-connrefused --retry-all-errors
    # 因此手动 retry
    for i in $(seq 5); do
        if command curl --insecure --connect-timeout 10 -f "$@"; then
            return
        else
            ret=$?
            # 403 404 错误，或者达到重试次数
            if [ $ret -eq 22 ] || [ $i -eq 5 ]; then
                return $ret
            fi
            sleep 1
        fi
    done
}

mask2cidr() {
    local x=${1##*255.}
    set -- 0^^^128^192^224^240^248^252^254^ $(((${#1} - ${#x}) * 2)) ${x%%.*}
    x=${1%%"$3"*}
    echo $(($2 + (${#x} / 4)))
}

is_in_china() {
    [ "$force_cn" = 1 ] && return 0

    if [ -z "$_loc" ]; then
        # www.cloudflare.com/dash.cloudflare.com 国内访问的是美国服务器，而且部分地区被墙
        # 以下这些都是用 cf cdn 且开通了国内 cdn 节点
        # www.visa.com.cn
        # www.garmin.com.cn
        # www.prologis.cn
        # www.autodesk.com.cn
        # www.keysight.com.cn
        if ! _loc=$(curl -L http://www.qualcomm.cn/cdn-cgi/trace | grep '^loc=' | cut -d= -f2 | grep .); then
            error_and_exit "Can not get location."
        fi
        echo "Location: $_loc" >&2
    fi
    [ "$_loc" = CN ]
}

is_in_windows() {
    [ "$(uname -o)" = Cygwin ] || [ "$(uname -o)" = Msys ]
}

is_in_alpine() {
    [ -f /etc/alpine-release ]
}

# live / rescue 系统（GRML、Debian live、SystemRescue、Alpine live）的 / 是内存盘
# 或者只读镜像（overlay/squashfs），重启后写入 / 的文件会消失
is_live_os() {
    local fstype

    fstype=$(findmnt -n -o FSTYPE / 2>/dev/null | head -1)

    case "$fstype" in
    tmpfs | ramfs | overlay | squashfs | aufs) return 0 ;;
    esac

    # 兜底：live / rescue 系统的典型标记目录
    if [ -d /run/live ] || [ -d /lib/live/mount ] || [ -d /run/initramfs/live ] ||
        [ -e /etc/grml_version ] || [ -e /run/live/medium ]; then
        return 0
    fi

    return 1
}

# --install-now：把下载好的内核/initrd 加载进内存
# 随后 kexec -e 直接切换过去，不需要写引导项、不需要 efi 分区、也不需要 reboot
kexec_load_nextos() {
    info "install-now: kexec load"

    if ! is_have_cmd kexec; then
        (install_pkg kexec-tools) >&2 || true
    fi

    if ! is_have_cmd kexec; then
        warn "kexec not found"
        return 1
    fi

    if [ ! -f /reinstall-vmlinuz ]; then
        warn "/reinstall-vmlinuz not found"
        return 1
    fi

    if [ -f /reinstall-initrd ]; then
        kexec -l /reinstall-vmlinuz --initrd=/reinstall-initrd --command-line="$cmdline"
    else
        kexec -l /reinstall-vmlinuz --command-line="$cmdline"
    fi
}

is_use_cloud_image() {
    [ -n "$cloud_image" ] && [ "$cloud_image" = 1 ]
}

is_force_use_installer() {
    [ -n "$installer" ] && [ "$installer" = 1 ]
}

is_use_dd() {
    [ "$distro" = dd ]
}

cp_boot_files_to_dir() {
    local dir=$1

    cp -f /reinstall-vmlinuz "$dir"

    if is_have_initrd; then
        cp -f /reinstall-initrd "$dir"
    fi

    if is_use_firmware; then
        cp -f /reinstall-firmware "$dir"
    fi
}

is_boot_in_separate_partition() {
    # 只有用到本地引导时才会用到此函数
    if is_efi || is_in_windows; then
        error_and_exit 'Should not be here'
    fi

    if false; then
        mount | grep -q ' on /boot type ' ||
            mount | grep -q ' on /limine type ' ||
            mount | grep -q ' on /boot/limine type '
    else
        local mount_point
        mount_point=$(get_root_of_mount_point_for_path "$target_cfg")
        if [ -z "$mount_point" ]; then
            error_and_exit "Mount point not found for $target_cfg"
        fi
        [ "$mount_point" != / ]
    fi
}

is_os_in_btrfs() {
    mount | grep -q ' on / type btrfs '
}

is_os_in_subvol() {
    subvol=$(awk '($2=="/") { print $i }' /proc/mounts | grep -o 'subvol=[^ ]*' | cut -d= -f2)
    [ "$subvol" != / ]
}

get_os_part() {
    awk '($2=="/") { print $1 }' /proc/mounts
}

umount_all() {
    # windows defender 打开时，cygwin 运行 mount 很慢，但 cat /proc/mounts 很快
    if mount_lists=$(mount | grep -w "on $1" | awk '{print $3}' | grep .); then
        # alpine 没有 -R
        if umount --help 2>&1 | grep -wq -- '-R'; then
            umount -R "$1"
        else
            echo "$mount_lists" | tac | xargs -n1 umount
        fi
    fi
}

cp_boot_files_to_btrfs_root() {
    mount_dir=$tmp/reinstall-btrfs-root
    if ! grep -q $mount_dir /proc/mounts; then
        mkdir -p $mount_dir
        mount "$(get_os_part)" $mount_dir -t btrfs -o subvol=/
    fi
    cp_boot_files_to_dir "$mount_dir"
}

is_host_has_ipv4_and_ipv6() {
    host=$1

    install_pkg dig
    # dig会显示cname结果，cname结果以.结尾，grep -v '\.$' 用于去除 cname 结果
    res=$(dig +short $host A $host AAAA | grep -v '\.$')
    # 有.表示有ipv4地址，有:表示有ipv6地址
    grep -q \. <<<$res && grep -q : <<<$res
}

is_netboot_xyz() {
    [ "$distro" = netboot.xyz ]
}

is_alpine_live() {
    [ "$distro" = alpine ] && [ "$hold" = 1 ]
}

is_have_initrd() {
    ! is_netboot_xyz
}

is_use_firmware() {
    # shellcheck disable=SC2154
    [ "$nextos_distro" = debian ] && ! is_virt
}

is_digit() {
    [[ "$1" =~ ^[0-9]+$ ]]
}

is_port_valid() {
    is_digit "$1" && [ "$1" -ge 1 ] && [ "$1" -le 65535 ]
}

# RFC 1123：每段 1-63 字符，字母数字开头结尾，中间可连字符
# Linux 主机名上限为 HOST_NAME_MAX=64 字节，超长会设置失败
is_hostname_valid() {
    [[ "$1" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*$ ]] &&
        [ "${#1}" -le 64 ]
}

is_dns_valid() {
    # IPv4
    if [[ "$1" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]]; then
        local n
        for n in ${1//./ }; do
            if [ "$n" -gt 255 ] || [[ "$n" == 0[0-9]* ]]; then
                return 1
            fi
        done
        return 0
    fi
    # IPv6（宽松：只允许十六进制和冒号，至多一个 ::，每段 1-4 位十六进制，总段数 ≤8/9）
    if [[ "$1" =~ ^[0-9a-fA-F:]{2,45}$ ]] && [[ "$1" != *::*::* ]] && [[ "$1" != *:::* ]]; then
        local IFS=:
        local -a segs
        local seg
        local has_colon2=false
        [[ "$1" == *::* ]] && has_colon2=true
        # 无 :: 时首尾不允许出现冒号
        if ! $has_colon2 && [[ "$1" == :* || "$1" == *: ]]; then
            return 1
        fi
        read -ra segs <<<"$1"
        local empties=0
        for seg in "${segs[@]}"; do
            if [ -z "$seg" ]; then
                empties=$((empties + 1))
                continue
            fi
            [[ "$seg" =~ ^[0-9a-fA-F]{1,4}$ ]] || return 1
        done
        # bash read 的空段行为：中间 :: 产生 1 个空段，开头 :: 产生 2 个，结尾 :: 被丢弃
        if $has_colon2; then
            case "$1" in
            ::*)
                # 开头 ::
                [ "$empties" -eq 1 ] || [ "$empties" -eq 2 ] && [ "${#segs[@]}" -le 9 ] && return 0
                ;;
            *::)
                # 结尾 ::（read 保留一个尾部空段）
                { [ "$empties" -eq 0 ] || [ "$empties" -eq 1 ]; } && [ "${#segs[@]}" -le 9 ] && return 0
                ;;
            *)
                # 中间 ::
                [ "$empties" -eq 1 ] && [ "${#segs[@]}" -le 9 ] && return 0
                ;;
            esac
        else
            # 无 :: 时必须恰好 8 段
            [ "$empties" -eq 0 ] && [ "${#segs[@]}" -eq 8 ] && return 0
        fi
    fi
    return 1
}

# DNS 可用性探测：优先真实查询，退回 TCP 53 连接（所有 DNS 服务器必须支持 TCP）
# 不用 nslookup：部分平台失败时退出码为 0，会误判
is_dns_alive() {
    local server=$1
    if is_have_cmd dig; then
        timeout 8 dig +time=3 +tries=1 "@$server" qq.com A +short >/dev/null 2>&1 && return 0
    fi
    timeout 8 bash -c "exec 3<>/dev/tcp/$server/53" 2>/dev/null
}

# 镜像主机校验：只允许主机名，不允许协议、路径、端口
# 每段 1-63 字符，字母数字开头结尾，至少两段
is_mirror_valid() {
    [[ "$1" =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$ ]]
}

# 自定义镜像目录探测，仅用于 --mirror，失败不报错
# 用 range GET 而不是 HEAD，HEAD 在部分镜像被禁用
is_url_alive() {
    command curl --insecure -fsL --connect-timeout 8 --max-time 20 -r 0-0 -o /dev/null "$1" >/dev/null 2>&1
}

get_host_by_url() {
    cut -d/ -f3 <<<$1
}

get_scheme_and_host_by_url() {
    cut -d/ -f1-3 <<<$1
}

get_function() {
    declare -f "$1"
}

get_function_content() {
    declare -f "$1" | sed '1d;2d;$d'
}

insert_into_file() {
    local file=$1
    local location=$2
    if [ "$location" = head ]; then
        # shift 3 会报错
        shift 2
    else
        local regex_to_find=$3
        shift 3
    fi

    if ! [ -f "$file" ]; then
        error_and_exit "File not found: $file"
    fi

    # 默认 grep -E
    if [ $# -eq 0 ]; then
        set -- -E
    fi

    if [ "$location" = head ]; then
        local bak
        bak=$(mktemp)
        if ! { cp "$file" "$bak" && cat - "$bak" >"$file"; }; then
            error_and_exit "Failed to insert into file: $file"
        fi
        rm -f "$bak"
    else
        line_num=$(grep "$@" -n "$regex_to_find" "$file" | cut -d: -f1)

        found_count=$(echo "$line_num" | wc -l)
        if [ ! "$found_count" -eq 1 ]; then
            return 1
        fi

        case "$location" in
        before) line_num=$((line_num - 1)) ;;
        replace)
            sed -i "${line_num}d" "$file"
            line_num=$((line_num - 1))
            ;;
        after) ;;
        *) return 1 ;;
        esac

        sed -i "${line_num}r /dev/stdin" "$file"
    fi
}

test_url() {
    test_url_real false "$@"
}

test_url_grace() {
    test_url_real true "$@"
}

test_url_real() {
    grace=$1
    url=$2
    expect_types=$3
    var_to_eval=$4
    info test url

    failed() {
        $grace && return 1
        error_and_exit "$@"
    }

    tmp_file=$tmp/img-test

    # TODO: 好像无法识别 nixos 官方源的跳转
    # 有的服务器不支持 range，curl会下载整个文件
    # 所以用 head 限制 1M
    # 过滤 curl 23 错误（head 限制了大小）
    # 也可用 ulimit -f 但好像 cygwin 不支持
    # ${PIPESTATUS[n]} 表示第n个管道的返回值
    echo $url
    for i in $(seq 5 -1 0); do
        if command curl --insecure --connect-timeout 10 -Lfr 0-1048575 "$url" \
            1> >(exec head -c 1048576 >$tmp_file) \
            2> >(exec grep -v 'curl: (23)' >&2); then
            break
        else
            ret=$?
            msg="$url not accessible"
            case $ret in
            22)
                # 403 404
                # 这里的 failed 虽然返回 1，但是不会中断脚本，因此要手动 return
                failed "$msg"
                return "$ret"
                ;;
            23)
                # 限制了空间
                break
                ;;
            *)
                # 其他错误
                if [ $i -eq 0 ]; then
                    failed "$msg"
                    return "$ret"
                fi
                ;;
            esac
            sleep 1
        fi
    done

    # 如果要检查文件类型
    if [ -n "$expect_types" ]; then
        install_pkg file
        real_type=$(file_enhanced $tmp_file)
        echo "File type: $real_type"

        # debian 9 ubuntu 16.04-20.04 可能会将 iso 识别成 raw
        for type in $expect_types $([ "$expect_types" = iso ] && echo raw); do
            if [[ ."$real_type" = *."$type" ]]; then
                # 如果要设置变量
                if [ -n "$var_to_eval" ]; then
                    IFS=. read -r "${var_to_eval?}" "${var_to_eval}_warp" <<<"$real_type"
                fi
                return
            fi
        done

        failed "$url
Expected type: $expect_types
Actually type: $real_type"
    fi
}

fix_file_type() {
    # gzip的mime有很多种写法
    # centos7中显示为 x-gzip，在其他系统中显示为 gzip，可能还有其他
    # 所以不用mime判断
    # https://www.digipres.org/formats/sources/tika/formats/#application/gzip

    # centos 7 上的 file 显示 qcow2 的 mime 为 application/octet-stream
    # file debian-12-genericcloud-amd64.qcow2
    # debian-12-genericcloud-amd64.qcow2: QEMU QCOW Image (v3), 2147483648 bytes
    # file --mime debian-12-genericcloud-amd64.qcow2
    # debian-12-genericcloud-amd64.qcow2: application/octet-stream; charset=binary

    # --extension 不靠谱
    # file -b /reinstall-tmp/img-test --mime-type
    # application/x-qemu-disk
    # file -b /reinstall-tmp/img-test --extension
    # ???

    # 1. 删除,;#
    # DOS/MBR boot sector; partition 1: ...
    # gzip compressed data, was ...
    # # ISO 9660 CD-ROM filesystem data... (有些 file 版本开头输出有井号)

    # 2. 删除开头的空格

    # 3. 删除无意义的单词 POSIX, Unicode, UTF-8, ASCII
    # POSIX tar archive (GNU)
    # Unicode text, UTF-8 text
    # UTF-8 Unicode text, with very long lines
    # ASCII text

    # 4. 下面两种都是 raw
    # DOS/MBR boot sector
    # x86 boot sector; partition 1: ...
    sed -E \
        -e 's/[,;#]//g' \
        -e 's/^[[:space:]]*//' \
        -e 's/(POSIX|Unicode|UTF-8|ASCII)//gi' \
        -e 's/^DOS\/MBR boot sector/raw/i' \
        -e 's/^x86 boot sector/raw/i' \
        -e 's/^Zstandard/zstd/i' \
        -e 's/^UDF/iso/i' \
        -e 's/^Windows imaging \(WIM\) image/wim/i' |
        awk '{print $1}' | to_lower
}

# 不用 file -z，因为
# 1. file -z 只能看透一层
# 2. alpine file -z 无法看透部分镜像（前1M），例如：
# guajibao-win10-ent-ltsc-2021-x64-cn-efi.vhd.gz
# guajibao-win7-sp1-ent-x64-cn-efi.vhd.gz
# win7-ent-sp1-x64-cn-efi.vhd.gz
# 还要注意 centos 7 没有 -Z 只有 -z
file_enhanced() {
    file=$1

    full_type=
    while true; do
        type="$(file -b $file | fix_file_type)"
        full_type="$type.$full_type"
        case "$type" in
        xz | gzip | zstd)
            install_pkg "$type"
            $type -dc <"$file" | head -c 1048576 >"$file.inside"
            mv -f "$file.inside" "$file"
            ;;
        tar)
            install_pkg "$type"
            # 隐藏 gzip: unexpected end of file 提醒
            tar xf "$file" -O 2>/dev/null | head -c 1048576 >"$file.inside"
            mv -f "$file.inside" "$file"
            ;;
        *)
            break
            ;;
        esac
    done
    # shellcheck disable=SC2001
    echo "$full_type" | sed 's/\.$//'
}

# trans.sh 有相同方法
add_community_repo_for_alpine() {
    local ver mirror

    # 先检查原来的 repo 是不是 edge 或者 latest-stable
    if grep -q "^http.*/edge/main$" /etc/apk/repositories; then
        ver=edge
    elif grep -q "^http.*/latest-stable/main$" /etc/apk/repositories; then
        ver=latest-stable
    else
        ver=v$(cut -d. -f1,2 </etc/alpine-release)
    fi

    if ! grep -q "^http.*/$ver/community$" /etc/apk/repositories; then
        mirror=$(grep '^http.*/main$' /etc/apk/repositories | sed 's,/[^/]*/main$,,' | head -1)
        echo $mirror/$ver/community >>/etc/apk/repositories
    fi
}

is_in_container() {
    { is_have_cmd systemd-detect-virt && systemd-detect-virt -qc; } ||
        [ -d /proc/vz ] ||
        { [ -f /proc/1/environ ] && grep -q container=lxc /proc/1/environ; }
}

# 使用 | del_br ，但返回 del_br 之前返回值
run_with_del_cr() {
    if false; then
        # ash 不支持 PIPESTATUS[n]
        res=$("$@") && ret=0 || ret=$?
        echo "$res" | del_cr
        return $ret
    else
        "$@" | del_cr
        return ${PIPESTATUS[0]}
    fi
}

run_with_del_cr_template() {
    if get_function _$exe >/dev/null; then
        run_with_del_cr _$exe "$@"
    else
        run_with_del_cr command $exe "$@"
    fi
}

wmic() {
    if is_have_cmd wmic; then
        # 如果参数没有 GET，添加 GET，防止以下报错
        # wmic memorychip /format:list
        # 此级别的开关异常。
        has_get=false
        for i in "$@"; do
            # 如果参数有 GET
            if [ "$(to_upper <<<"$i")" = GET ]; then
                has_get=true
                break
            fi
        done

        # 输出为 /format:list 格式
        if $has_get; then
            command wmic "$@" /format:list
        else
            command wmic "$@" get /format:list
        fi
        return
    fi

    # powershell wmi 默认参数
    local namespace='root\cimv2'
    local class=
    local filter=
    local props=

    # namespace
    if [[ "$(to_upper <<<"$1")" = /NAMESPACE* ]]; then
        # 删除引号，删除 \\
        namespace=$(cut -d: -f2 <<<"$1" | sed -e "s/[\"']//g" -e 's/\\\\//g')
        shift
    fi

    # class
    if [[ "$(to_upper <<<"$1")" = PATH ]]; then
        class=$2
        shift 2
    else
        # wmic alias list brief
        case "$(to_lower <<<"$1")" in
        nicconfig) class=Win32_NetworkAdapterConfiguration ;;
        memorychip) class=Win32_PhysicalMemory ;;
        *) class=Win32_$1 ;;
        esac
        shift
    fi

    # filter
    if [[ "$(to_upper <<<"$1")" = WHERE ]]; then
        filter=$2
        shift 2
    fi

    # props
    if [[ "$(to_upper <<<"$1")" = GET ]]; then
        props=$2
        shift 2
    fi

    if ! [ -f "$tmp/wmic.ps1" ]; then
        curl -Lo "$tmp/wmic.ps1" "$confhome/wmic.ps1"
    fi

    powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass \
        -File "$(cygpath -w "$tmp/wmic.ps1")" \
        -Namespace "$namespace" \
        -Class "$class" \
        ${filter:+"-Filter"} ${filter:+"$filter"} \
        ${props:+"-Properties"} ${props:+"$props"}
}

is_virt() {
    if [ -z "$_is_virt" ]; then
        if is_in_windows; then
            # https://github.com/systemd/systemd/blob/main/src/basic/virt.c
            # https://sources.debian.org/src/hw-detect/1.159/hw-detect.finish-install.d/08hw-detect/
            vmstr='VMware|VirtualBox|VMW|Hyper-V|Bochs|QEMU|KVM|OpenStack|KubeVirt|innotek|Xen|HVM|Parallels|BHYVE|OVMF'
            vmstr+='|virt|Virtual|Virtualization'
            for name in ComputerSystem BIOS BaseBoard; do
                if wmic $name | grep -Eiw $vmstr; then
                    _is_virt=true
                    break
                fi
            done

            # 用运行 windows ，肯定够内存运行 alpine lts netboot
            # 何况还能停止 modloop

            # 没有风扇和温度信息，大概是虚拟机
            # 阿里云 倚天710 arm 有温度传感器
            # ovh KS-LE-3 没有风扇和温度信息？
            if false && [ -z "$_is_virt" ] &&
                ! wmic /namespace:'\\root\cimv2' PATH Win32_Fan 2>/dev/null | grep -q ^Name &&
                ! wmic /namespace:'\\root\wmi' PATH MSAcpi_ThermalZoneTemperature 2>/dev/null | grep -q ^Name; then
                _is_virt=true
            fi
        else
            # aws t4g debian 11
            # systemd-detect-virt: 为 none，即使装了dmidecode
            # virt-what: 未装 deidecode时结果为空，装了deidecode后结果为aws
            # 所以综合两个命令的结果来判断
            if is_have_cmd systemd-detect-virt && systemd-detect-virt -v; then
                _is_virt=true
            fi

            if [ -z "$_is_virt" ]; then
                # debian 安装 virt-what 不会自动安装 dmidecode，因此结果有误
                install_pkg dmidecode virt-what
                # virt-what 返回值始终是0，所以用是否有输出作为判断
                if [ -n "$(virt-what)" ]; then
                    _is_virt=true
                fi
            fi
        fi

        if [ -z "$_is_virt" ]; then
            _is_virt=false
        fi
        echo "VM: $_is_virt"
    fi
    $_is_virt
}

is_cpu_supports_x86_64_v3() {
    # 用 ld.so/cpuid/coreinfo.exe 更准确
    # centos 7 /usr/lib64/ld-linux-x86-64.so.2 没有 --help
    # alpine gcompat /lib/ld-linux-x86-64.so.2 没有 --help

    # https://en.wikipedia.org/wiki/X86-64#Microarchitecture_levels
    # https://learn.microsoft.com/sysinternals/downloads/coreinfo

    # abm = popcnt + lzcnt
    # /proc/cpuinfo 不显示 lzcnt, 可用 abm 代替，但 cygwin 也不显示 abm
    # /proc/cpuinfo 不显示 osxsave, 故用 xsave 代替

    # https://github.com/HenrikBengtsson/x86-64-level/blob/develop/x86-64-level

    # 在 32 位 cygwin 上也能正常识别
    need_flags="avx avx2 bmi1 bmi2 f16c fma movbe xsave"
    had_flags=$(grep -m 1 ^flags /proc/cpuinfo | awk -F': ' '{print $2}')

    for flag in $need_flags; do
        if ! grep -qw $flag <<<"$had_flags"; then
            return 1
        fi
    done
}

assert_cpu_supports_x86_64_v3() {
    if ! is_cpu_supports_x86_64_v3; then
        error_and_exit "Could not install $distro $releasever because the CPU does not support x86-64-v3."
    fi
}

get_http_log_url() {
    echo "http://IP$([ "${web_port:-80}" = 80 ] || echo :$web_port)$web_path"
}

# 判断语言字符是否合法，允许全名和缩写
is_valid_lang_chars() {
    [[ "$1" =~ ^[A-Za-z_-]+$ ]]
}

lang_convert() {
    local out_format=$1
    local in=$lang

    if ! is_valid_lang_chars "$in"; then
        return
    fi

    # 如果是 fallback_ 开头的，先得到 fallback 后的 cc-cc
    if [[ "$out_format" = fallback_* ]]; then
        in=$(lang_convert_inner "$in" fallback_cc-cc)
        # 如果要输出 fallback_cc-cc ，直接输出
        if [ "$out_format" = fallback_cc-cc ]; then
            printf '%s' "$in"
            return
        fi
        # 去除 fallback_ 前缀
        out_format=${out_format#fallback_}
    fi

    # 尝试转换成目标格式
    local out
    out=$(lang_convert_inner "$in" "$out_format")

    # 如果转换成功，则表示输入的语言在列表里面
    if [ -n "$out" ]; then
        printf '%s' "$out"
    else
        # 如果没有，则手动截取
        case "$out_format" in
        cc) cut -d- -f1 <<<"$in" ;;
        cc-cc) cut -d- -f1-2 <<<"$in" ;;
        cc-cc-cc) cut -d- -f1-3 <<<"$in" ;;
        esac
    fi
}

lang_convert_inner() {
    local in=$1
    local out_format=$2

    if ! is_valid_lang_chars "$in"; then
        return
    fi

    # 可能得到 / ，用 is_valid_lang_chars 过滤掉
    local out
    if out=$(
        lang_table_with_head | sed 1d | to_lower | awk \
            -v val="$in" \
            -v c1="$(get_col_number cc)" \
            -v c2="$(get_col_number cc-cc)" \
            -v c3="$(get_col_number cc-cc-cc)" \
            -v c4="$(get_col_number full_language)" \
            -v cout="$(get_col_number "$out_format")" \
            '$c1 == val || $c2 == val || $c3 == val || $c4 == val { print $cout }'
    ) && is_valid_lang_chars "$out"; then
        printf '%s' "$out"
    fi
}

get_col_number() {
    local col_name=$1

    # 找出第一行，用 xargs -n 1 转成列，然后用 grep 找到行号，再用 cut 取出行号
    lang_table_with_head | head -1 | xargs -n 1 | grep -Fxn "$col_name" | cut -d: -f1
}

lang_table_with_head() {
    # 没有 gb mx 开头的镜像，列出它们作用是，用户输入时识别成 en-gb es-mx
    # ca 并非对应 fr-ca
    # pt 对应 pt-br，而不是 pt-pt
    # uk 对应乌克兰语而不是英国，如果用户输入 uk ，要识别成乌克兰
    # 第 5 列是可回落的语言
    cat <<EOF
cc  cc-cc    cc-cc-cc    full_language     fallback_cc-cc
ar  ar-sa        /       Arabic
bg  bg-bg        /       Bulgarian
cs  cs-cz        /       Czech
da  da-dk        /       Danish
de  de-de        /       German
el  el-gr        /       Greek
gb  en-gb        /       Eng_Intl           en-us
en  en-us        /       English
es  es-es        /       Spanish
mx  es-mx        /       Spanish_Latam
et  et-ee        /       Estonian
fi  fi-fi        /       Finnish
/   fr-ca        /       FrenchCanadian     fr-fr
fr  fr-fr        /       French
he  he-il        /       Hebrew
hr  hr-hr        /       Croatian
hu  hu-hu        /       Hungarian
it  it-it        /       Italian
ja  ja-jp        /       Japanese
ko  ko-kr        /       Korean
lt  lt-lt        /       Lithuanian
lv  lv-lv        /       Latvian
no  nb-no        /       Norwegian
nl  nl-nl        /       Dutch
pl  pl-pl        /       Polish
pp  pt-pt        /       Portuguese
pt  pt-br        /       Brazilian          pt-pt
ro  ro-ro        /       Romanian
ru  ru-ru        /       Russian
sk  sk-sk        /       Slovak
sl  sl-si        /       Slovenian
sr  sr-latn  sr-latn-rs  Serbian_Latin
sv  sv-se        /       Swedish
th  th-th        /       Thai
tr  tr-tr        /       Turkish
uk  uk-ua        /       Ukrainian
cn  zh-cn        /       ChnSimp
tw  zh-tw        /       ChnTrad
hk  zh-hk        /       ChnTrad_Hong_Kong  zh-tw
EOF
}

parse_windows_image_name() {
    # 将名称改成内部名称
    # home basic 改为 homebasic
    # home premium 改为 homepremium
    # windows server 2008 server 改为 windows longhorn server
    # 注意 windows server 2008 r2 serverdatacenter 不用改
    image_name=$(
        <<<"$image_name" sed \
            -e 's/^windows server 2008 server/windows longhorn server/' \
            -e 's/home basic$/homebasic/' \
            -e 's/home premium$/homepremium/'
    )

    set -- $image_name

    if ! [ "$1" = windows ]; then
        return 1
    fi
    shift

    if [ "$1" = server ]; then
        server=server
        shift
    fi

    version=$1
    shift

    if [ "$1" = r2 ]; then
        version+=" r2"
        shift
    fi

    edition=
    while [ $# -gt 0 ]; do
        case "$1" in
        # windows 10 enterprise n ltsc 2021
        k | n | kn) ;;
        *)
            if [ -n "$edition" ]; then
                edition+=" "
            fi
            edition+="$1"
            ;;
        esac
        shift
    done

    # longhorn 改成 server 2008 用于 iso 查找
    if [ "$version" = longhorn ] && [[ "$edition" = server* ]]; then
        server=server
        version=2008
    fi
}

is_have_arm64_version() {
    case "$version" in
    # win8.x 有 arm32 版本，但是我们不支持 arm32
    10)
        case "$edition" in
        home | 'home single language' | pro | education | enterprise | 'pro education' | 'pro for workstations') return ;;
        'iot enterprise') return ;;
        # arm ltsc 只有 2021 有 iso
        'enterprise ltsc 2021' | 'iot enterprise ltsc 2021') return ;;
        esac
        ;;
    11)
        return
        ;;
    esac
    return 1
}

is_have_32_bit_version() {
    case "$version" in
    2008)
        return
        ;;
    vista | 7 | 8 | 8.1)
        return
        ;;
    10)
        # iot enterprise 曾经有 32 位版本
        # en_windows_10_iot_enterprise_version_1909_x86_dvd_b62f9c12.iso
        case "$edition" in
        'iot enterprise ltsc 2021') return 1 ;;
        *) return ;;
        esac
        ;;
    esac
    return 1
}

find_windows_iso() {
    parse_windows_image_name || error_and_exit "--image-name wrong: $image_name"
    if ! { [ "$version" = 8 ] || [ "$version" = 8.1 ]; } && [ -z "$edition" ]; then
        error_and_exit "Windows Edition is not specified."
    fi

    if [ -z "$lang" ]; then
        lang=en-us
    fi

    # 用户输入的语言最优先
    langs=$lang
    langs+=" $(lang_convert cc-cc-cc)          $(lang_convert cc-cc)          $(lang_convert cc)"
    langs+=" $(lang_convert fallback_cc-cc-cc) $(lang_convert fallback_cc-cc) $(lang_convert fallback_cc)"
    langs=$(xargs -n 1 <<<"$langs" | awk '!seen[$0]++' | xargs)

    full_langs="$(lang_convert full_language) $(lang_convert fallback_full_language)"
    full_langs=$(xargs -n 1 <<<"$full_langs" | awk '!seen[$0]++' | xargs)

    # 默认 64 位，除非指定了 32 位
    iso_arch_to_find=$basearch
    if [ "$bit" = 32 ]; then
        iso_arch_to_find=x86
    fi

    case "$iso_arch_to_find" in
    x86)
        arch_win=x86
        arch_win_vlsc='32-?bit'
        ;;
    x86_64)
        arch_win=x64
        arch_win_vlsc='64-?bit'
        ;;
    aarch64)
        arch_win=arm64
        arch_win_vlsc=arm64
        ;;
    esac

    get_windows_iso_link
}

get_windows_iso_link() {
    get_label_msdn() {
        case "$version" in
        vista)
            case "$edition" in
            starter)
                case "$arch_win" in
                x86) echo _ ;;
                esac
                ;;
            homebasic | homepremium | ultimate)
                echo _
                ;;
            business | enterprise)
                # ntriver 的 iso 是 vlsc 的
                ;;
            esac
            ;;
        7)
            case "$edition" in
            starter)
                case "$arch_win" in
                x86) echo starter ;;
                esac
                ;;
            homebasic)
                case "$arch_win" in
                # ntriver 没有单独的 win7 homebasic x64 iso
                # 可从 homepremium iso 获取
                x86) echo "home basic" ;;
                x64) echo "home premium" ;;
                esac
                ;;
            homepremium)
                echo "home premium"
                ;;
            professional | enterprise | ultimate)
                echo "$edition"
                ;;
            esac
            ;;
        8 | 8.1)
            case "$edition" in
            '') # windows 8.x core
                echo _
                ;;
            pro | enterprise)
                echo "$edition"
                ;;
            esac
            ;;
        10)
            case "$edition" in
            home | 'home single language')
                echo 'consumer editions'
                ;;
            pro | enterprise)
                echo 'business editions'
                ;;
            education | 'pro education' | 'pro for workstations')
                case "$arch_win" in
                arm64) echo 'consumer editions' ;;     # 只能从 consumer 获取
                x86 | x64) echo 'business editions' ;; # iso 更小
                esac
                ;;
            # iot
            'iot enterprise')
                echo 'iot enterprise'
                ;;
            # ltsc
            'enterprise 2015 ltsb' | 'enterprise 2016 ltsb' | 'enterprise ltsc 2019' | 'enterprise ltsc 2021')
                case "$arch_win" in
                arm64) echo "iot $edition" ;; # 只能从 iot ltsc iso 获取
                x86 | x64) echo "$edition" ;;
                esac
                ;;
            # iot ltsc
            'iot enterprise 2015 ltsb' | 'iot enterprise 2016 ltsb' | 'iot enterprise ltsc 2019' | 'iot enterprise ltsc 2021')
                echo "$edition"
                ;;
            esac
            ;;
        11)
            case "$edition" in
            home | 'home single language')
                echo 'consumer editions'
                ;;
            pro | enterprise)
                echo 'business editions'
                ;;
            education | 'pro education' | 'pro for workstations')
                # arm business iso 都没有 education, pro education, pro for workstations
                # 即使它的名字包含 EDU
                # SW_DVD9_Win_Pro_10_22H2.31_Arm64_English_Pro_Ent_EDU_N_MLF_X24-05074.ISO
                # en-us_windows_11_business_editions_version_25h2_arm64_dvd_8afc9b39.iso
                case "$arch_win" in
                arm64) echo 'consumer editions' ;; # 只能从 consumer 获取
                x64) echo 'business editions' ;;   # iso 更小
                esac
                ;;
            # iot
            'iot enterprise' | 'iot enterprise subscription')
                echo 'iot enterprise'
                ;;
            # ltsc
            'enterprise ltsc 2024')
                case "$arch_win" in
                arm64) echo "iot $edition" ;; # 只能从 iot ltsc iso 获取
                x64) echo "$edition" ;;
                esac
                ;;
            # iot ltsc
            'iot enterprise ltsc 2024' | 'iot enterprise subscription ltsc 2024')
                echo 'iot enterprise ltsc 2024'
                ;;
            esac
            ;;
        2008 | '2008 r2')
            case "$edition" in
            serverweb | serverwebcore) echo _ ;;
            serverstandard | serverstandardcore) echo _ ;;
            serverenterprise | serverenterprisecore) echo _ ;;
            serverdatacenter | serverdatacentercore) echo _ ;;
            esac
            ;;
        2012 | '2012 r2' | 2016 | 2019 | 2022 | 2025)
            case "$edition" in
            serverstandard | serverstandardcore) echo _ ;;
            serverdatacenter | serverdatacentercore) echo _ ;;
            esac
            ;;
        esac
    }

    get_label_vlsc() {
        case "$version" in
        # SW_DVD9_Win_Pro_11_25H2_Arm64_Arabic_Pro_Ent_EDU_N_MLF_X24-13113.iso

        # SW_DVD5_WIN_ENT_LTSB_10_2015_64BIT_Arabic_MLF_X20-26578.ISO
        # SW_DVD5_WIN_ENT_LTSB_2016_64BIT_Arabic_MLF_X21-07425.ISO
        # SW_DVD5_WIN_ENT_LTSC_2019_64-bit_Arabic_MLF_X21-96407.ISO
        # SW_DVD9_WIN_ENT_LTSC_2021_64BIT_ChnSimp_MLF_X22-84402.ISO
        # SW_DVD9_WIN_ENT_LTSC_2024_64-bit_Arabic_MLF_X23-70037.ISO

        # SW_DVD5_Win_10_IOT_Enterprise_2015_LTSB_64Bit_EMB_English_OEM_X20-20063.IMG
        # SW_DVD5_Win10_IoT_Enterprise_LTSB_1607_64-bit_EMB_English_OEM_X21-05293.IMG
        # SW_DVD9_Win_11_IoT_Enterprise_LTSC_24H2_64-Bit_English_X23-70076.ISO
        vista)
            case "$edition" in
            business | enterprise) echo "$edition" ;;
            esac
            ;;
        10)
            case "$edition" in
            pro | education | enterprise | 'pro education' | 'pro for workstations') echo pro ;;
            'enterprise 2015 ltsb') echo 'ent ltsb 10 2015' ;;
            'enterprise 2016 ltsb') echo 'ent ltsb 2016' ;;
            'enterprise ltsc 2019') echo 'ent ltsc 2019' ;;
            'enterprise ltsc 2021') echo 'ent ltsc 2021' ;;
            'iot enterprise 2015 ltsb') echo 'iot enterprise 2015 ltsb' ;; # √
            'iot enterprise 2016 ltsb') echo 'iot enterprise ltsb 1607' ;; # √
            'iot enterprise ltsc 2019') echo 'iot enterprise ltsc 2019' ;; # 没找到
            'iot enterprise ltsc 2021') echo 'iot enterprise ltsc 2021' ;; # 没找到
            esac
            ;;
        11)
            case "$edition" in
            pro | education | enterprise | 'pro education' | 'pro for workstations') echo pro ;;
            'enterprise ltsc 2024') echo 'ent ltsc 2024' ;;
            'iot enterprise ltsc 2024' | 'iot enterprise subscription ltsc 2024') echo 'iot enterprise ltsc 24h2' ;; # √
            esac
            ;;
        esac
    }

    # msdl 没有每月发布的 iso
    # msdl 只有 consumer 版本，因此里面的 pro 版本不是 vl 版
    # 8.1 没有每月发布的 iso，因此优先从 msdl 下载
    # win10 22h2 arm 有每月发布的 iso，因此不从 msdl 下载
    # win10/11 ltsc 没有每月发布的 iso，但是 msdl 没有 ltsc 版本
    get_label_msdl() {
        :
    }

    get_page_url() {
        if [ "$server" = 'server' ]; then
            echo https://ntriver.org/download-windows-server-${version/ /-}
        elif is_ltsc; then
            echo https://ntriver.org/download-windows-ltsc
        else
            echo https://ntriver.org/download-windows-$version
        fi
    }

    is_ltsc() {
        grep -Ewq 'ltsb|ltsc' <<<"$edition"
    }

    # 部分 bash 例如 ubuntu 22.04 不支持 $() 里面嵌套case，所以定义成函数
    label_msdn=$(get_label_msdn)
    label_msdl=$(get_label_msdl)
    label_vlsc=$(get_label_vlsc)
    page_url=$(get_page_url)

    info "Find windows iso"
    echo "Version:    $version"
    echo "Edition:    $edition"
    echo "Label msdn: $label_msdn"
    echo "Label msdl: $label_msdl"
    echo "Label vlsc: $label_vlsc"
    echo "Page:       $page_url"
    echo "Languages:  $langs $full_langs"
    echo "Arch:       $arch_win"
    echo

    # 先判断是否能自动查找该版本
    # 再判断是否支持 arm
    # 这样可以在输入错误 Edition 时例如 windows 11 enterprise ltsc 2021
    # 显示名称错误，而不是显示该版本不支持 arm

    if [ -z "$page_url" ] || { [ -z "$label_msdn" ] && [ -z "$label_msdl" ] && [ -z "$label_vlsc" ]; }; then
        error_and_exit "Not support find this iso. Check if --image-name is wrong. Or set --iso manually."
    fi

    if [ "$arch_win" = arm64 ] && ! is_have_arm64_version; then
        error_and_exit "No ARM64 iso for this Windows Version or Edition."
    fi

    if [ "$arch_win" = x86 ] && ! is_have_32_bit_version; then
        error_and_exit "No 32-bit iso for this Windows Version or Edition."
    fi

    if [ -n "$label_msdl" ]; then
        iso=$(curl -L "$page_url" | grep -ioP 'https://[^ ]+?#[0-9]+' | head -1 | grep .)
    else
        http_to_host=$(get_scheme_and_host_by_url "$page_url")
        http_to_current_dir=$(dirname "$page_url")

        curl -L "$page_url" | tr -d '\n' | # 合成一行
            if [[ "$page_url" =~ massgrave.dev ]]; then
                sed -e 's,<a ,\n<a ,g' -e 's,</a>,</a>\n,g' |         # 使每个 <a></a> 占一行
                    grep -Ei '\.(iso|img)</a>$' |                     # 找出是 iso 或 img 的行
                    sed -E 's,<a href="?([^" ]+)"?.+>(.+)</a>,\2 \1,' # 提取文件名和链接
            else
                sed -e 's,<td><strong>,\n<td><strong>,g' -e 's,</a>,</a>\n,g' |   # 使每个镜像占一行
                    grep -Ei '\.(iso|img)</strong>' |                             # 找出是 iso 或 img 的行
                    sed -E 's,<td><strong>([^<]+).+<a href="?([^" ]+)"?.+,\1 \2,' # 提取文件名和链接
            fi |

            # 如果链接是 / 开头，则补全域名
            # 如果链接非 https:// 开头，则补全域名和目录
            sed -E "s, (/), $http_to_host\1," |
            awk '{if ($2 !~ /^https?:\/\//) $2 = "'$http_to_current_dir/'" $2; print}' |

            # 如果不是 ltsc ，应该先去除 ltsc 链接，否则最终链接有 ltsc 的
            # 例如查找 windows 10 iot enterprise，会得到
            # en-us_windows_10_iot_enterprise_ltsc_2021_arm64_dvd_e8d4fc46.iso
            # en-us_windows_10_iot_enterprise_version_22h2_arm64_dvd_39566b6b.iso
            if is_ltsc; then
                grep -Ei '_lts[bc]_'
            else
                grep -Ei -v '_lts[bc]_'
            fi >$tmp/win.list

        get_windows_iso_link_inner
    fi
}

get_shortest_line() {
    awk '(NR == 1 || length($0) < length(shortest)) { shortest = $0 } END { print shortest }'
}

get_shortest_line_by_field() {
    local field=$1
    awk "(NR == 1 || length(\$$field) < length(field)) { line = \$0; field = \$$field } END { print line }"
}

month_to_mm() {
    local month="${1,,}"     # 转小写
    local mon="${month:0:3}" # 取前三个字母
    local i=0
    for _mon in jan feb mar apr may jun jul aug sep oct nov dec; do
        i=$((i + 1))
        if [ "$mon" = "$_mon" ]; then
            printf "%02d\n" "$i"
            return
        fi
    done
    return 1
}

get_best_windows_iso_line() {
    local lines
    lines=$(cat)

    # 注意
    # zh-cn_windows_server_2019_x64_dvd_19d65722.iso                    2022-11-15
    # cn_windows_server_2019_updated_april_2021_x64_dvd_a6dae187.iso    2021-04-20
    # zh-cn 这种命名比 cn 新，可以通过此判断
    # 我们已经在前面是先查找 cc-cc 格式，没找到才查找 cc 格式，因此在这里它们不会同时存在，无需处理

    # 排除 debug 版
    lines=$(echo "$lines" | grep -Ei -v '_(symbols|debug|debugging|checked)_')

    # 先选择 win10/11 大版本更新的 (version 26h1) 或者有 sp 版本的 (sp1, windows_8.1_with_update_)
    if grep_lines=$(grep -Ei "_(version_[0-9h]{4}|sp[1-9]|service_pack|with_update)_" <<<"$lines"); then
        lines=$grep_lines
    fi

    # 从 _version_26h1_ 字符串中选出最新的版本号
    local latest_version=
    if latest_version=$(awk '{print $1}' <<<"$lines" | grep -Eio "_version_[0-9h]{4}_" |
        cut -d_ -f3 | sort -r | head -1 | grep .); then
        info "ISO Latest version"
        echo "$latest_version" >&2
        lines=$(grep -Fi "_version_${latest_version}_" <<<"$lines")
    fi

    # 从 _updated_sep_2026_ 字符串中选出最新的日期
    local latest_yyyymm=
    local latest_updated_keyword=
    if updated_keywords=$(awk '{print $1}' <<<"$lines" | grep -Eio '_updated_[a-z]+_[0-9]{4}_'); then
        for _updated_xxx_20xx_ in $updated_keywords; do
            IFS=_ read -r _ _ month yyyy <<<"$_updated_xxx_20xx_"
            # alpine 不支持这种写法
            # yymm=$(date -d "$month 1 $year" "+%y%m")
            yyyymm="${yyyy}$(month_to_mm "$month")"
            if [ -z "$latest_yyyymm" ] || [ "$yyyymm" -gt "$latest_yyyymm" ]; then
                latest_yyyymm=$yyyymm
                latest_updated_keyword=$_updated_xxx_20xx_
            fi
        done
        info "ISO Latest date"
        echo "${latest_yyyymm:0:4}-${latest_yyyymm:4:2}" >&2
        lines=$(grep -Fi "$latest_updated_keyword" <<<"$lines")
    fi

    # 优先使用 vl
    if grep_lines=$(grep -Fi "_vl_" <<<"$lines"); then
        lines=$grep_lines
    fi

    # 最后按版本号倒序，选出第一行
    echo "$lines" | sort -Vr | head -1
}

get_windows_iso_link_inner() {
    regexs=()

    # msdn
    if [ -n "$label_msdn" ]; then
        if [ "$label_msdn" = _ ]; then
            label_msdn=
        fi
        for lang in $langs; do
            # en_windows_vista_sp2_x64_dvd_342267.iso
            # cn_windows_vista_with_sp2_x64_dvd_x15-36322.iso
            # en_windows_8_x64_dvd_915440.iso
            # en_windows_8.1_pro_vl_with_update_x64_dvd_6050880.iso
            # en_windows_8.1_with_update_x64_dvd_6051480.iso
            # en_windows_8.1_n_with_update_x64_dvd_6051677.iso
            # en-us_windows_10_iot_enterprise_version_22h2_arm64_dvd_39566b6b.iso
            # en-us_windows_11_consumer_editions_version_26h1_updated_july_2026_x64_dvd_f69a9a1e.iso
            # en-us_windows_server_2025_updated_july_2026_x64_dvd_4e6f5a42.iso
            local prefix=
            for i in ${lang} windows ${server} ${version} ${label_msdn}; do
                if [ -n "$i" ]; then
                    prefix+="${i}_"
                fi
            done

            # 用于准确匹配，例如防止 2012 匹配到 2012 r2
            # 首先匹配 label 后面紧接着这些关键字的
            # 然后匹配 label 后面紧接着 x64/arm64 的
            # 最后模糊匹配
            regexs+=("${prefix}(version|vl|with|updated|sp[0-9])_.*${arch_win}.*\.(iso|img)")
            regexs+=("${prefix}${arch_win}.*\.(iso|img)")
            regexs+=("${prefix}.*${arch_win}.*\.(iso|img)")
        done
    fi

    # vlsc
    # SW_DVD5_Windows_Vista_Business_64BIT_Arabic_Full_Int_SP2_MLF_X15-40038.ISO
    # SW_DVD5_SA_Win_Vista_Enterprise_64BIT_Arabic_Full_Int_SP2_MLF_X15-40408.ISO
    # SW_DVD5_Win_10_IOT_Enterprise_2015_LTSB_64Bit_EMB_English_OEM_X20-20063.IMG
    # SW_DVD9_Win_Pro_10_22H2.15_Arm64_English_Pro_Ent_EDU_N_MLF_X23-67223.ISO
    # SWDVD9_WinSrvSTDCORE2025_24H2.16_64Bit_English_DC_STD_MLF_RTMUpdJan26_X24-26760.iso

    # 先判断 full_lang 是否为空
    # 因为假如用户输入的 lang 不正确，full_lang 就为空，正则表达式就无法只匹配当前语言
    for full_lang in $full_langs; do
        if [ -n "$label_vlsc" ] && [ -n "$full_lang" ]; then
            regexs+=("sw_?dvd[59]_(SA_)?win(dows)?_?${label_vlsc}_?${version}_.*${arch_win_vlsc}.*_${full_lang}.*\.(iso|img)")
            regexs+=("sw_?dvd[59]_(SA_)?win_?(dows)?${version}_${label_vlsc}_?.*${arch_win_vlsc}.*_${full_lang}.*\.(iso|img)")
            # LTSC 没有 windows 主版本号
            # SW_DVD5_WIN_ENT_LTSB_10_2015_64BIT_Arabic_MLF_X20-26578.ISO # 将 ENT_LTSB_10_2015 视为 label
            # SW_DVD5_WIN_ENT_LTSB_2016_64BIT_Arabic_MLF_X21-07425.ISO    # 将 ENT_LTSB_2016    视为 label
            if is_ltsc; then
                regexs+=("sw_?dvd[59]_(SA_)?win(dows)?_?${label_vlsc}_?.*${arch_win_vlsc}.*_${full_lang}.*\.(iso|img)")
            fi
        fi
    done

    # 查找
    for regex in "${regexs[@]}"; do
        regex=${regex// /_}

        echo "looking for: $regex" >&2
        local matched_lines
        if matched_lines=$(grep -Ei "^$regex " "$tmp/win.list"); then
            info "ISO Matched"
            cat -n <<<"$matched_lines" >&2
            if line=$(echo "$matched_lines" | get_best_windows_iso_line | grep .) &&
                iso=$(awk '{print $2}' <<<"$line" | grep .); then
                info "ISO Selected"
                echo "        $line" >&2
                return
            fi
        fi
    done

    error_and_exit "Could not find iso for this windows edition or language."
}

set_var() {
    # eval 不安全

    # 仅 bash 可用
    printf -v "$1" "%s" "$2"

    # 或者
    # IFS= read -r "$1" <<<"$2"
}

get_daocloud_url() {
    local url=$1
    echo "https://files.m.daocloud.io/$(echo "$url" | sed -E 's,^https?://,,i')"
}

setos() {
    local step=$1
    local distro=$2
    local releasever=$3
    info set $step $distro $releasever

    set_osvar() {
        set_var "${step}_$1" "$2"
    }

    setos_netboot.xyz() {
        if is_efi; then
            if [ "$basearch" = aarch64 ]; then
                set_osvar efi https://boot.netboot.xyz/ipxe/netboot.xyz-arm64.efi
            else
                set_osvar efi https://boot.netboot.xyz/ipxe/netboot.xyz.efi
            fi
        else
            set_osvar vmlinuz https://boot.netboot.xyz/ipxe/netboot.xyz.lkrn
        fi
    }

    setos_talos() {
        # 全部网址都没有 ipv6
        # https://factory.talos.dev/versions
        # https://api.github.com/repos/siderolabs/talos/releases/latest # 有速率限制
        # https://github.com/siderolabs/talos/releases/latest
        # https://github.com/siderolabs/talos/releases/latest/download/sha256sum.txt

        latest_tag=$(curl -i https://github.com/siderolabs/talos/releases/latest |
            grep '^location:' | awk -F/ '{print $NF}' | tr -d '\r' | grep .)

        # 无论是 github 还是 daocloud 都不支持 ipv6
        local baseurl=https://github.com/siderolabs/talos/releases/download/$latest_tag
        if is_in_china; then
            baseurl=$(get_daocloud_url "$baseurl")
        fi

        set_osvar vmlinuz "$baseurl/vmlinuz-$basearch_alt"
        set_osvar initrd "$baseurl/initramfs-$basearch_alt.xz"
    }

    setos_alpine() {
        is_virt && flavour=virt || flavour=lts

        # 不要用https 因为甲骨文云arm initramfs阶段不会从硬件同步时钟，导致访问https出错
        if is_in_china; then
            # 引导文件固定用南京：modloop 由 busybox wget 下载，UA 是 Wget，
            # 中科大等站点会以 403 拦截，且 initramfs 内无法修改 UA
            boot_mirror=http://mirror.nju.edu.cn/alpine/v$releasever
            # 最终系统是 alpine 时，软件源仍用用户指定镜像；镜像没有 alpine 源则回退南京
            if [ "$distro" = alpine ]; then
                mirror=http://$cn_mirror/alpine/v$releasever
                if [ -n "$mirror_custom" ] &&
                    ! is_url_alive "$mirror/main/$basearch/APKINDEX.tar.gz"; then
                    warn false "镜像 $cn_mirror 未收录 alpine 源，改用南京镜像"
                    mirror=http://mirror.nju.edu.cn/alpine/v$releasever
                fi
            else
                mirror=$boot_mirror
            fi
        else
            boot_mirror=http://dl-cdn.alpinelinux.org/alpine/v$releasever
            mirror=$boot_mirror
        fi
        set_osvar vmlinuz "$boot_mirror/releases/$basearch/netboot/vmlinuz-$flavour"
        set_osvar initrd "$boot_mirror/releases/$basearch/netboot/initramfs-$flavour"
        set_osvar modloop "$boot_mirror/releases/$basearch/netboot/modloop-$flavour"
        set_osvar repo "$mirror/main"
    }

    setos_debian() {
        is_debian_elts() {
            [ "$releasever" -le 11 ]
        }

        if [ "$releasever" -le 9 ] && [ "$basearch" = aarch64 ]; then
            error_and_exit "Debian $releasever ELTS does not support aarch64."
        fi

        # 用此标记要是否 elts, 用于安装后修改 elts/etls-cn 源
        # shellcheck disable=SC2034
        is_debian_elts && elts=1 || elts=0

        case "$releasever" in
        9) codename=stretch ;;
        10) codename=buster ;;
        11) codename=bullseye ;;
        12) codename=bookworm ;;
        13) codename=trixie ;;
        14) codename=forky ;;
        15) codename=duke ;;
        esac

        if ! is_use_cloud_image && is_debian_elts && is_in_china; then
            warn "
Due to the lack of Debian Freexian ELTS instaler mirrors in China, the installation time may be longer.
Continue?

由于没有 Debian Freexian ELTS 国内安装源，安装时间可能会比较长。
继续安装?
"
            read -r -p '[y/N]: '
            if ! [[ "$REPLY" = [Yy] ]]; then
                exit
            fi
        fi

        # udeb_mirror 安装时的源
        # deb_mirror 安装后要修改成的源
        if is_debian_elts; then
            if is_in_china; then
                # https://github.com/tuna/issues/issues/1999
                # nju 也没同步
                # debian-elts 和 debian-archive 只有少数站点同步，这里固定用 nju，不跟随 --mirror
                udeb_mirror=deb.freexian.com/extended-lts
                deb_mirror=mirror.nju.edu.cn/debian-elts
                initrd_mirror=mirror.nju.edu.cn/debian-archive/debian
            else
                # 按道理不应该用官方源，但找不到其他源
                udeb_mirror=deb.freexian.com/extended-lts
                deb_mirror=deb.freexian.com/extended-lts
                initrd_mirror=archive.debian.org/debian
            fi
        else
            if is_in_china; then
                # ftp.cn.debian.org 不在国内还严重丢包
                # https://www.itdog.cn/ping/ftp.cn.debian.org
                mirror=$cn_mirror/debian
            else
                mirror=deb.debian.org/debian # fastly
            fi
            udeb_mirror=$mirror
            deb_mirror=$mirror
            initrd_mirror=$mirror
        fi

        # 云镜像和 firmware 下载源
        if is_in_china; then
            cdimage_mirror=https://$cn_mirror/debian-cdimage
            # 云镜像必须从 cdimage 下载
            # 传统安装的 firmware 是可选项，不在 setos 阶段拦截
        else
            cdimage_mirror=https://cdimage.debian.org/images # 在瑞典，不是 cdn
            # cloud.debian.org 同样在瑞典，不是 cdn
        fi

        # kernel
        if [ "$no_cloud_kernel" = 1 ]; then
            flavour=
        else
            is_virt && flavour=-cloud || flavour=

            # debian 10 云内核 vultr efi vnc 没有显示
            # 现在改成手动 --no-cloud-kernel 规避
            # [ "$releasever" -le 10 ] && flavour=

            # 甲骨文 arm64 cloud 内核 vnc 没有显示
            [ "$basearch_alt" = arm64 ] && flavour=
        fi

        if is_use_cloud_image; then
            # cloud image
            if [ -z "$img" ]; then
                # https://salsa.debian.org/cloud-team/debian-cloud-images/-/tree/master/config_space/bookworm/files/etc/default/grub.d
                # cloud 包括各种奇怪的优化，例如不显示 grub 菜单
                # 因此使用 nocloud
                if false; then
                    is_virt && ci_type=genericcloud || ci_type=generic
                else
                    ci_type=nocloud
                fi
                img=$cdimage_mirror/cloud/$codename/latest/debian-$releasever-$ci_type-$basearch_alt.qcow2
                # 探测镜像文件本身，避免镜像站禁用目录浏览时误判
                if [ -n "$mirror_custom" ] && ! is_url_alive "$img"; then
                    error_and_exit "镜像 $cn_mirror 未收录 debian 云镜像，请换一个镜像或去掉 --mirror"
                fi
            fi
            set_osvar img "$img"
        else
            # 传统安装
            initrd_dir=dists/$codename/main/installer-$basearch_alt/current/images/netboot/debian-installer/$basearch_alt

            set_osvar udeb_mirror "$udeb_mirror"
            set_osvar vmlinuz "https://$initrd_mirror/$initrd_dir/linux"
            set_osvar initrd "https://$initrd_mirror/$initrd_dir/initrd.gz"
            set_osvar ks "$confhome/debian.cfg"
            set_osvar firmware "$cdimage_mirror/unofficial/non-free/firmware/$codename/current/firmware.cpio.gz"
            set_osvar codename "$codename"
        fi

        # 官方安装和云镜像都会用到的
        set_osvar deb_mirror "$deb_mirror"
        set_osvar kernel "linux-image$flavour-$basearch_alt"
    }

    setos_kali() {
        if is_use_cloud_image; then
            :
        else
            # 传统安装
            # 变量名不能叫 hostname，会覆盖用户 --hostname 参数
            if is_in_china; then
                kali_hostname=$cn_mirror
            else
                # http.kali.org (geoip 重定向) 到 kali.download (cf) 或最近的站点
                # 文档还说 which is guaranteed to be up-to-date
                # 但是目测有可能重定义到一个拉黑了部分 IP 的服务器
                # 因此这里用 kali.download (cf)
                # https://www.kali.org/docs/community/kali-linux-mirrors/
                # https://www.kali.org/docs/general-use/kali-apt-sources/
                kali_hostname=kali.download
            fi
            codename=kali-$releasever
            mirror=http://$kali_hostname/kali/dists/$codename/main/installer-$basearch_alt/current/images/netboot/debian-installer/$basearch_alt

            is_virt && flavour=-cloud || flavour=

            set_osvar vmlinuz "$mirror/linux"
            set_osvar initrd "$mirror/initrd.gz"
            set_osvar ks "$confhome/debian.cfg"
            set_osvar deb_mirror "$kali_hostname/kali"
            set_osvar udeb_mirror "$kali_hostname/kali"
            set_osvar codename "$codename"
            set_osvar kernel "linux-image$flavour-$basearch_alt"
            # 缺少 firmware 下载
        fi
    }

    setos_ubuntu() {
        case "$releasever" in
        18.04) codename=bionic ;;
        20.04) codename=focal ;;
        22.04) codename=jammy ;;
        24.04) codename=noble ;;
        26.04) codename=resolute ;;
        26.10) codename=stonking ;;
        esac

        if is_use_cloud_image; then
            # cloud image
            if [ -z "$img" ]; then
                if is_in_china; then
                    # 有的源没有 releases 镜像
                    # https://mirrors.tuna.tsinghua.edu.cn/ubuntu-cloud-images/releases/
                    #   https://unicom.mirrors.ustc.edu.cn/ubuntu-cloud-images/releases/
                    #            https://mirror.nju.edu.cn/ubuntu-cloud-images/releases/

                    ci_mirror=https://$cn_mirror/ubuntu-cloud-images
                else
                    ci_mirror=https://cloud-images.ubuntu.com
                fi

                # 以下版本有 minimal 镜像
                # amd64 所有
                # arm64 24.04 和以上
                is_have_minimal_image() {
                    [ "$basearch_alt" = amd64 ] || [ "${releasever%.*}" -ge 24 ]
                }

                basearch_img=$basearch_alt
                if [ "$basearch_alt" = amd64 ] && [ "${releasever%.*}" -ge 26 ] && is_cpu_supports_x86_64_v3; then
                    basearch_img=amd64v3
                fi

                if [ "$minimal" = 1 ]; then
                    if ! is_have_minimal_image; then
                        error_and_exit "Minimal cloud image is not available for $releasever $basearch_alt."
                    fi
                    img=$ci_mirror/minimal/releases/$codename/release/ubuntu-$releasever-minimal-cloudimg-$basearch_img.img
                else
                    # 用 codename 而不是 releasever，可减少一次跳转
                    img=$ci_mirror/releases/$codename/release/ubuntu-$releasever-server-cloudimg-$basearch_img.img
                fi

                # 自定义镜像可能使用旧目录结构 <codename>/<日期>/，先探测，找不到直接报错
                if [ -n "$mirror_custom" ] && [ "$ci_mirror" = "https://$cn_mirror/ubuntu-cloud-images" ] &&
                    ! is_url_alive "$img"; then
                    latest=$(command curl -sL --insecure --connect-timeout 10 --max-time 30 \
                        "$ci_mirror/$codename/" 2>/dev/null | grep -oE '[0-9]{8}/' | sort -u | tail -1)
                    alt=
                    if [ -n "$latest" ]; then
                        if [ "$minimal" = 1 ]; then
                            alt=$ci_mirror/$codename/${latest}${codename}-minimal-cloudimg-$basearch_img.img
                        else
                            alt=$ci_mirror/$codename/${latest}${codename}-server-cloudimg-$basearch_img.img
                        fi
                    fi
                    if [ -n "$alt" ] && is_url_alive "$alt"; then
                        img=$alt
                    else
                        error_and_exit "镜像 $cn_mirror 未收录该 ubuntu 云镜像，请换一个镜像或去掉 --mirror"
                    fi
                fi
            fi
            set_osvar img "$img"
        else
            # 传统安装
            if is_in_china; then
                case "$basearch" in
                "x86_64") mirror=https://$cn_mirror/ubuntu-releases/$releasever ;;
                "aarch64") mirror=https://$cn_mirror/ubuntu-cdimage/releases/$releasever/release ;;
                esac
                # 自定义镜像可能没有对应目录，直接报错而不是悄悄换源
                if [ -n "$mirror_custom" ] && ! is_url_alive "$mirror/"; then
                    error_and_exit "镜像 $cn_mirror 未收录 ubuntu 安装镜像目录，请换一个镜像或去掉 --mirror"
                fi
            else
                case "$basearch" in
                "x86_64") mirror=https://releases.ubuntu.com/$releasever ;;
                "aarch64") mirror=https://cdimage.ubuntu.com/releases/$releasever/release ;;
                esac
            fi

            # iso
            filename=$(curl -L $mirror/ | grep -oP "ubuntu-$releasever.*?-live-server-$basearch_alt.iso" |
                sort -uV | tail -1 | grep .)
            iso=$mirror/$filename
            # 在 ubuntu 20.04 上，file 命令检测 ubuntu 22.04 iso 结果是 DOS/MBR boot sector
            test_url "$iso" iso
            set_osvar iso "$iso"

            # ks
            set_osvar ks "$confhome/deprecated/ubuntu.yaml"
            set_osvar minimal "$minimal"
        fi
    }

    setos_arch() {
        if [ "$basearch" = "x86_64" ]; then
            if is_in_china; then
                mirror=https://$cn_mirror/archlinux
            else
                # https://archlinux.org/mirrorlist/all/   # 镜像源列表
                # mirror=https://geo.mirror.pkgbuild.com  # geoip
                mirror=https://fastly.mirror.pkgbuild.com # cdn
            fi
        else
            if is_in_china; then
                mirror=https://$cn_mirror/archlinuxarm
            else
                # https 证书有问题
                mirror=http://mirror.archlinuxarm.org # geoip
            fi
        fi

        if is_use_cloud_image; then
            # cloud image
            if [ -z "$img" ]; then
                img=$mirror/images/latest/Arch-Linux-x86_64-cloudimg.qcow2
            fi
            set_osvar img "$img"
        else
            # 传统安装
            case "$basearch" in
            x86_64) dir="core/os/$basearch" ;;
            aarch64) dir="$basearch/core" ;;
            esac
            test_url $mirror/$dir/core.db gzip
            set_osvar mirror "$mirror"
        fi
    }

    setos_nixos() {
        if is_in_china; then
            mirror=https://$cn_mirror/nix-channels
        else
            # https://nixos.org/channels 没有 ipv6
            # 且跳转到 https://channels.nixos.org
            mirror=https://channels.nixos.org
        fi

        if is_use_cloud_image; then
            :
        else
            # 传统安装
            # 该服务器文件缓存 miss 时会响应 206 + Location 头
            # 但 curl 这种情况不会重定向，所以添加 text 类型让它不要报错
            test_url $mirror/nixos-$releasever/store-paths.xz 'xz text'
            set_osvar mirror "$mirror"
        fi
    }

    setos_gentoo() {
        if is_in_china; then
            mirror=https://$cn_mirror/gentoo
        else
            mirror=https://distfiles.gentoo.org # cdn77
        fi

        dir=releases/$basearch_alt/autobuilds

        if is_use_cloud_image; then
            if [ -z "$img" ]; then
                # 使用 systemd 且没有 cloud-init
                prefix=di-$basearch_alt-console
                filename=$(curl -L $mirror/$dir/latest-$prefix.txt | grep '.qcow2' | awk '{print $1}' | grep .)
                img=$mirror/$dir/$filename
            fi
            test_url "$img" 'qemu'
        else
            if [ -z "$img" ]; then
                prefix=stage3-$basearch_alt-systemd
                filename=$(curl -L $mirror/$dir/latest-$prefix.txt | grep '.tar.xz' | awk '{print $1}' | grep .)
                img=$mirror/$dir/$filename
                test_url "$img" 'tar.xz'
            fi
        fi
        set_osvar img "$img"
    }

    setos_opensuse() {
        # https://download.opensuse.org/
        # curl 会跳转到最近的镜像源，但可能会被镜像源 block
        # aria2 会跳转使用 metalink

        # https://downloadcontent.opensuse.org    # 德国
        # https://downloadcontentcdn.opensuse.org # fastly cdn

        # 很多国内源缺少 aarch64 tumbleweed appliances
        #                 https://download.opensuse.org/ports/aarch64/tumbleweed/appliances/
        #          https://mirrors.ustc.edu.cn/opensuse/ports/aarch64/tumbleweed/appliances/
        # https://mirrors.tuna.tsinghua.edu.cn/opensuse/ports/aarch64/tumbleweed/appliances/

        if [ -z "$img" ]; then
            if is_in_china; then
                mirror=https://$cn_mirror/opensuse
            else
                mirror=https://downloadcontentcdn.opensuse.org
            fi

            if [ "$releasever" = tumbleweed ]; then
                # tumbleweed
                if [ "$basearch" = aarch64 ]; then
                    dir=ports/aarch64/tumbleweed/appliances
                else
                    dir=tumbleweed/appliances
                fi
                file=openSUSE-Tumbleweed-Minimal-VM.$basearch-Cloud.qcow2
            else
                # leap
                dir=distribution/leap/$releasever/appliances
                file=Leap-$releasever-Minimal-VM.$basearch-Cloud.qcow2
                # file=Leap-$releasever-Minimal-VM.$basearch-kvm$(if [ "$basearch" = x86_64 ]; then echo '-and-xen'; fi).qcow2

                # kvm 镜像里面没有 cloud-init
                # 但不够 Cloud 镜像通用?
                # https://src.opensuse.org/pool/kiwi-templates-Minimal/src/branch/factory/Minimal.kiwi
                # https://build.opensuse.org/projects/Virtualization:Appliances:Images:openSUSE-Tumbleweed/packages/kiwi-templates-Minimal/files/Minimal.kiwi
            fi
            img=$mirror/$dir/$file
        fi
        set_osvar img "$img"
    }

    setos_windows() {
        auto_find_iso=false
        if [ -z "$iso" ]; then
            auto_find_iso=true
            echo "iso url is not set. Attempting to find it automatically."
            find_windows_iso
        fi

        if [[ "$iso" = magnet:* ]]; then
            : # 不测试磁力链接
        else
            local iso_is_tested=false
            local iso_is_direct_link=false
            if $auto_find_iso; then
                # 目前自动获取 iso 肯定不是直连，因此先关闭直连测试
                if false && test_url_grace "$iso" iso 2>/dev/null; then
                    iso_is_tested=true
                    iso_is_direct_link=true
                elif [[ $(echo "$iso" | to_lower) =~ ^https://ntriver.org/drive\?.*\.(iso|img)$ ]]; then
                    info "get direct link"
                    local iso_name=${iso##*\?}
                    local direct_link
                    if direct_link=$(curl -L "https://ntriver.org/api/drive/generate-link?filename=$iso_name" |
                        grep -oE '"url":"[^"]+"' | cut -d: -f2- | tr -d '"' | grep .); then
                        echo "Direct link: $direct_link" >&2
                        iso="$direct_link"
                        iso_is_direct_link=true
                    else
                        warn false "Failed to get direct link for $iso"
                    fi
                fi

                # 需要用户输入直链的情况
                if ! $iso_is_direct_link; then
                    info "Set Direct link"
                    # MobaXterm 不支持
                    # printf '\e]8;;http://example.com\e\\This is a link\e]8;;\e\\\n'

                    # MobaXterm 不显示为超链接
                    # info false "请在浏览器中打开 $iso 获取直链并粘贴到这里。"
                    # info false "Please open $iso in browser to get the direct link and paste it here."

                    echo "请在浏览器中打开 $iso 获取直链并粘贴到这里。"
                    echo "Please open $iso in browser to get the direct link and paste it here."
                    IFS= read -r -p "Direct Link: " iso
                    if [ -z "$iso" ]; then
                        error_and_exit "ISO Link is empty."
                    elif ! grep -Eiq '^https?://' <<<"$iso"; then
                        error_and_exit "ISO Link is invalid."
                    fi
                fi
            fi

            if ! $iso_is_tested; then
                test_url "$iso" iso
            fi

            # 判断 iso 架构是否兼容
            # https://gitlab.com/libosinfo/osinfo-db/-/tree/main/data/os/microsoft.com?ref_type=heads
            # uupdump linux 下合成的标签是 ARM64，windows下合成的标签是 A64
            if file -b "$tmp/img-test" | grep -Eq '_(A64|ARM64)'; then
                iso_arch=arm64
            else
                iso_arch=x86_or_x64
            fi

            if ! {
                { [ "$basearch" = x86_64 ] && [ "$iso_arch" = x86_or_x64 ]; } ||
                    { [ "$basearch" = aarch64 ] && [ "$iso_arch" = arm64 ]; }
            }; then
                warn "
The current machine is $basearch, but it seems the ISO is for $iso_arch. Continue?
当前机器是 $basearch，但 ISO 似乎是 $iso_arch。继续安装?"
                read -r -p '[y/N]: '
                if ! [[ "$REPLY" = [Yy] ]]; then
                    exit
                fi
            fi
        fi

        [ -n "$boot_wim" ] && test_url "$boot_wim" 'wim'

        set_osvar iso "$iso"
        set_osvar boot_wim "$boot_wim"
        set_osvar image_name "$image_name"
    }

    # shellcheck disable=SC2154
    setos_dd() {
        # raw 包含 vhd
        test_url $img 'raw raw.gzip raw.xz raw.zstd raw.tar.gzip raw.tar.xz raw.tar.zstd qemu' img_type

        if is_efi; then
            install_pkg hexdump

            # openwrt 镜像 efi part type 不是 esp
            # 因此改成检测 fat?
            # https://downloads.openwrt.org/releases/23.05.3/targets/x86/64/openwrt-23.05.3-x86-64-generic-ext4-combined-efi.img.gz

            # od 在 coreutils 里面，好像要配合 tr 才能删除空格
            # hexdump 在 util-linux / bsdmainutils 里面
            # xxd 要单独安装，el 在 vim-common 里面
            # xxd -l $((34 * 4096)) -ps -c 128

            # 仅打印前34个扇区 * 4096字节（按最大的算）
            # 每行128字节
            hexdump -n $((34 * 4096)) -e '128/1 "%02x" "\n"' -v "$tmp/img-test" >$tmp/img-test-hex
            if grep -q '^28732ac11ff8d211ba4b00a0c93ec93b' $tmp/img-test-hex; then
                echo 'DD: Image is EFI.'
            else
                echo 'DD: Image is not EFI.'
                warn '
The current machine uses EFI boot, but the DD image seems not an EFI image.
Continue with DD?
当前机器使用 EFI 引导，但 DD 镜像可能不是 EFI 镜像。
继续 DD?'
                read -r -p '[y/N]: '
                if [[ "$REPLY" = [Yy] ]]; then
                    set_osvar confirmed_no_efi 1
                else
                    exit
                fi
            fi
        fi
        set_osvar img "$img"
        set_osvar img_type "$img_type"
        set_osvar img_type_warp "$img_type_warp"
    }

    setos_fnos() {
        # 系统盘大小
        min=10
        default=64
        echo "请输入系统分区大小，最小 $min GB，但可能无法更新系统。建议 $default GB。"
        echo "Please input System Partition Size. Minimal is $min GB but may not be able to do system updates. Recommended is $default GB."
        while true; do
            IFS= read -r -p "Size in GB [$default]: " input
            input=${input:-$default}
            if ! { is_digit "$input" && [ "$input" -ge "$min" ]; }; then
                error "Invalid Size. Please Try again."
            else
                set_osvar fnos_part_size "${input}G"
                break
            fi
        done

        if [ -z "$iso" ]; then
            local download_page sign_page
            if [ "$FLYGOOS" = 1 ]; then
                download_page=https://fygonas.com/download
                # sign_page=https://fygonas.com/asset/download-sign
            else
                download_page=https://fnnas.com/download$([ "$basearch" = aarch64 ] && echo -arm || true)
                sign_page=https://fnnas.com/asset/download-sign
            fi

            # fnos_Mainland-PE_x86_1.2.0203_2149.iso
            # fnos_Mainland-PE_arm_1.1.31_armsr_1366.iso
            # fygoos_PE_x86_1.2.0203_2150.iso
            # fygoos_PE_arm_1.2.0007_armsr_1837.iso

            # 对于同一行有多个成功匹配，grep -m1 无效
            iso=$(curl -L "$download_page" | grep -o 'https://[^"]*\.iso' |
                grep "$([ "$basearch" = aarch64 ] && echo _armsr_ || echo _x86_)" |
                head -1 | grep .)

            if [ -n "$sign_page" ]; then
                # curl 7.82.0+
                # curl -L --json '{"url":"'$iso'"}' https://fnnas.com/asset/download-sign

                iso=$(curl -L \
                    -d '{"url":"'$iso'"}' \
                    -H 'Content-Type: application/json' \
                    "$sign_page" |
                    grep -o 'https://[^"]*')
            fi
        fi

        test_url "$iso" iso
        set_osvar iso "$iso"
    }

    setos_aosc() {
        if [ -z "$img" ]; then
            if is_in_china; then
                mirror=https://$cn_mirror/anthon/aosc-os
            else
                # 服务器在香港
                mirror=https://releases.aosc.io
            fi

            dir=os-$basearch_alt/base
            file=$(curl -L $mirror/$dir/ | grep -oP 'aosc-os_base_.*?\.tar.xz' |
                sort -uV | tail -1 | grep .)
            img=$mirror/$dir/$file
        fi
        test_url "$img" 'tar.xz'
        set_osvar img "$img"
    }

    setos_centos_almalinux_rocky_fedora() {
        # el 10 需要 x86-64-v3，除了 almalinux
        if [ "$basearch" = x86_64 ] &&
            { [ "$distro" = centos ] || [ "$distro" = rocky ]; } &&
            [ "$releasever" -ge 10 ]; then
            assert_cpu_supports_x86_64_v3
        fi

        elarch=$basearch
        if [ "$basearch" = x86_64 ] &&
            [ "$distro" = almalinux ] && [ "$releasever" -ge 10 ] &&
            ! is_cpu_supports_x86_64_v3; then
            elarch=x86_64_v2
        fi

        if is_use_cloud_image; then
            # ci
            if [ -z "$img" ]; then
                if is_in_china; then
                    case $distro in
                    centos) ci_mirror="https://$cn_mirror/centos-cloud/centos" ;;
                    almalinux) ci_mirror="https://$cn_mirror/almalinux/$releasever/cloud/$elarch/images" ;;
                    rocky) ci_mirror="https://$cn_mirror/rocky/$releasever/images/$elarch" ;;
                    fedora) ci_mirror="https://$cn_mirror/fedora/releases/$releasever/Cloud/$elarch/images" ;;
                    esac
                    # fedora 需要列目录找文件名，保留目录探测
                    # 其他发行版探测镜像文件本身，避免镜像站禁用目录浏览时误判
                    if [ -n "$mirror_custom" ] && [ "$distro" = fedora ] &&
                        ! is_url_alive "$ci_mirror/"; then
                        error_and_exit "镜像 $cn_mirror 未收录 $distro 云镜像目录，请换一个镜像或去掉 --mirror"
                    fi
                else
                    case $distro in
                    centos) ci_mirror="https://cloud.centos.org/centos" ;;
                    almalinux) ci_mirror="https://repo.almalinux.org/almalinux/$releasever/cloud/$elarch/images" ;;
                    rocky) ci_mirror="https://download.rockylinux.org/pub/rocky/$releasever/images/$elarch" ;;
                    fedora) ci_mirror="https://d2lzkl7pfhq30w.cloudfront.net/pub/fedora/linux/releases/$releasever/Cloud/$elarch/images" ;;
                    esac
                fi
                case $distro in
                centos)
                    case $releasever in
                    7)
                        # CentOS-7-aarch64-GenericCloud.qcow2c 是旧版本
                        ver=-2211
                        img=$ci_mirror/$releasever/images/CentOS-$releasever-$elarch-GenericCloud$ver.qcow2c
                        ;;
                    *)
                        img=$ci_mirror/$releasever-stream/$elarch/images/CentOS-Stream-GenericCloud-$releasever-latest.$elarch.qcow2
                        ;;
                    esac
                    ;;
                almalinux) img=$ci_mirror/AlmaLinux-$releasever-GenericCloud-latest.$elarch.qcow2 ;;
                rocky) img=$ci_mirror/Rocky-$releasever-GenericCloud-Base.latest.$elarch.qcow2 ;;
                fedora)
                    # 不加 / 会跳转到 https://dl.fedoraproject.org，纯 ipv6 无法访问
                    # curl -L -6 https://d2lzkl7pfhq30w.cloudfront.net/pub/fedora/linux/releases/42/Cloud/x86_64/images
                    # curl -L -6 https://d2lzkl7pfhq30w.cloudfront.net/pub/fedora/linux/releases/42/Cloud/x86_64/images/
                    filename=$(curl -L $ci_mirror/ | grep -oP "Fedora-Cloud-Base-Generic.*?.qcow2" |
                        sort -uV | tail -1 | grep .)
                    img=$ci_mirror/$filename
                    ;;
                esac
                if [ -n "$mirror_custom" ] && [ "$distro" != fedora ] && ! is_url_alive "$img"; then
                    error_and_exit "镜像 $cn_mirror 未收录 $distro 云镜像，请换一个镜像或去掉 --mirror"
                fi
            fi
            set_osvar img "$img"
        else
            # 传统安装
            case $distro in
            centos) mirrorlist="https://mirrors.centos.org/mirrorlist?repo=centos-baseos-$releasever-stream&arch=$elarch" ;;
            almalinux) mirrorlist="https://mirrors.almalinux.org/mirrorlist/$releasever/baseos" ;;
            rocky) mirrorlist="https://mirrors.rockylinux.org/mirrorlist?arch=$elarch&repo=BaseOS-$releasever" ;;
            fedora) mirrorlist="https://mirrors.fedoraproject.org/mirrorlist?arch=$elarch&repo=fedora-$releasever" ;;
            esac

            # rocky/centos9 需要删除第一行注释， almalinux 需要替换链接里面的 $basearch
            for cur_mirror in $(curl -L $mirrorlist | sed "/^#/d" | sed "s,\$basearch,$elarch,"); do
                host=$(get_host_by_url $cur_mirror)
                if is_host_has_ipv4_and_ipv6 $host &&
                    test_url_grace ${cur_mirror}images/pxeboot/vmlinuz; then
                    mirror=$cur_mirror
                    break
                fi
            done

            if [ -z "$mirror" ]; then
                error_and_exit "All mirror failed."
            fi

            set_osvar mirrorlist "$mirrorlist"

            set_osvar ks "$confhome/deprecated/redhat.cfg"
            set_osvar vmlinuz "${mirror}images/pxeboot/vmlinuz"
            set_osvar initrd "${mirror}images/pxeboot/initrd.img"
            set_osvar squashfs "${mirror}images/install.img"
            test_url ${mirror}images/install.img 'squashfs'
        fi
    }

    setos_oracle() {
        # el 10 需要 x86-64-v3
        if [ "$basearch" = x86_64 ] && [ "$releasever" -ge 10 ]; then
            assert_cpu_supports_x86_64_v3
        fi

        if is_use_cloud_image; then
            # ci
            if [ -z "$img" ]; then
                install_pkg jq
                mirror=https://yum.oracle.com

                [ "$basearch" = aarch64 ] &&
                    template_prefix=ol${releasever}_${basearch}-cloud ||
                    template_prefix=ol${releasever}
                curl -Lo $tmp/oracle.json $mirror/templates/OracleLinux/$template_prefix-template.json
                dir=$(jq -r .base_url $tmp/oracle.json)
                file=$(jq -r .kvm.image $tmp/oracle.json)
                img=$mirror$dir/$file
            fi
            set_osvar img "$img"
        else
            :
        fi
    }

    setos_redhat() {
        if is_use_cloud_image; then
            # el 10 需要 x86-64-v3
            if [ "$basearch" = x86_64 ] && [[ "$img" = *rhel-10* ]]; then
                assert_cpu_supports_x86_64_v3
            fi
            set_osvar img "$img"
        else
            :
        fi
    }

    setos_opencloudos() {
        # https://mirrors.opencloudos.tech 不支持 ipv6

        # mirrors.cloud.tencent.com 为公网与内网统一域名
        # https://cloud.tencent.com/document/product/213/8623
        if [ "$releasever" -ge 23 ]; then
            mirror=https://mirrors.cloud.tencent.com/opencloudos-stream/releases
        else
            mirror=https://mirrors.cloud.tencent.com/opencloudos
        fi

        if is_use_cloud_image; then
            # ci
            # https://opencloudos.org/api/v1/iso-releases/published
            if [ -z "$img" ]; then
                if [ "$releasever" -eq 9 ]; then
                    dir=$releasever/images/qcow2/$basearch
                else
                    dir=$releasever/images/$basearch
                fi

                # 新版镜像移入版本号子目录，如 20260804.2/OpenCloudOS-*.qcow2
                version=$(curl -L $mirror/$dir/ | grep -oP '\d+\.\d+(?=/")' |
                    sort -uV | tail -1)
                if [ -n "$version" ]; then
                    dir=$dir/$version
                fi

                file=$(curl -L $mirror/$dir/ | grep -oP 'OpenCloudOS.*?\.qcow2' |
                    sort -uV | tail -1 | grep .)
                img=$mirror/$dir/$file
            fi
            set_osvar img "$img"
        else
            :
        fi
    }

    setos_anolis() {
        mirror=https://mirrors.openanolis.cn/anolis
        if is_use_cloud_image; then
            # ci
            if [ -z "$img" ]; then
                dir=$releasever/isos/GA/$basearch
                [ "$releasever" -ge 23 ] &&
                    filename='AnolisOS.*?\.qcow2' ||
                    filename='AnolisOS.*?-ANCK\.qcow2'
                file=$(curl -L $mirror/$dir/ | grep -oP "$filename" |
                    sort -uV | tail -1 | grep .)
                img=$mirror/$dir/$file
            fi
            set_osvar img "$img"
        else
            :
        fi
    }

    setos_openeuler() {
        if is_in_china; then
            mirror=https://repo.openeuler.openatom.cn
        else
            mirror=https://repo.openeuler.org
        fi
        if is_use_cloud_image; then
            # ci
            if [ -z "$img" ]; then
                name=$(curl -L "$mirror/" | grep -oE "openEuler-$releasever(-LTS)?(-SP[0-9])?" |
                    sort -uV | tail -1 | grep .)
                img=$mirror/$name/virtual_machine_img/$basearch/$name-$basearch.qcow2.xz
            fi
            set_osvar img "$img"
        else
            :
        fi
    }

    set_osvar distro "$distro"
    set_osvar releasever "$releasever"

    case "$distro" in
    centos | almalinux | rocky | fedora) setos_centos_almalinux_rocky_fedora ;;
    *) setos_$distro ;;
    esac

    # debian/kali <=256M 必须使用云内核，否则不够内存
    if is_distro_like_debian && ! is_in_windows && [ "$ram_size" -le 256 ]; then
        exit_if_cant_use_cloud_kernel
    fi

    # 集中测试云镜像格式
    if is_use_cloud_image && [ "$step" = finalos ]; then
        # shellcheck disable=SC2154
        test_url $finalos_img 'qemu qemu.gzip qemu.xz qemu.zstd raw.xz' finalos_img_type
    fi
}

is_distro_like_redhat() {
    if [ -n "$1" ]; then
        _distro=$1
    else
        _distro=$distro
    fi
    [ "$_distro" = redhat ] || [ "$_distro" = centos ] || [ "$_distro" = almalinux ] || [ "$_distro" = rocky ] || [ "$_distro" = fedora ] || [ "$_distro" = oracle ]
}

is_distro_like_debian() {
    if [ -n "$1" ]; then
        _distro=$1
    else
        _distro=$distro
    fi
    [ "$_distro" = debian ] || [ "$_distro" = kali ]
}

get_latest_distro_releasever() {
    get_function_content verify_os_name |
        grep -wo "$1 [^'\"]*" | awk -F'|' '{print $NF}'
}

# 检查是否为正确的系统名
verify_os_name() {
    if [ -z "$*" ]; then
        usage_and_exit
    fi

    # 不要删除 centos 7
    for os in \
        'centos      7|9|10' \
        'anolis      7|8|23' \
        'opencloudos 8|9|23' \
        'almalinux   8|9|10' \
        'rocky       8|9|10' \
        'oracle      8|9|10' \
        'fnos        1' \
        'fygoos      1' \
        'fedora      44|45' \
        'nixos       26.11' \
        'debian      9|10|11|12|13' \
        'opensuse    16.0|16.1|tumbleweed' \
        'alpine      3.22|3.23|3.24|3.25' \
        'openeuler   20.03|22.03|24.03|26.09' \
        'ubuntu      18.04|20.04|22.04|24.04|26.04|26.10' \
        'kali        last-snapshot|rolling' \
        'redhat' \
        'arch' \
        'gentoo' \
        'aosc' \
        'windows' \
        'dd' \
        'netboot.xyz' \
        'talos' \
        'reset'; do
        read -r ds vers <<<"$os"
        vers_=${vers//\./\\\.}
        finalos=$(echo "$@" | to_lower | sed -n -E "s,^($ds)[ :-]?(|$vers_)$,\1 \2,p")
        if [ -n "$finalos" ]; then
            read -r distro releasever <<<"$finalos"
            # fygoos to fnos
            if [ "$distro" = fygoos ]; then
                distro=fnos
                FLYGOOS=1
            fi
            # 默认版本号
            if [ -z "$releasever" ] && [ -n "$vers" ]; then
                releasever=$(awk -F '|' '{print $NF}' <<<"|$vers")
            fi
            return
        fi
    done

    error "Please specify a proper os"
    usage_and_exit
}

verify_os_args() {
    # 必备参数
    case "$distro" in
    dd) [ -n "$img" ] || error_and_exit "dd need --img." ;;
    redhat) [ -n "$img" ] || error_and_exit "redhat need --img." ;;
    windows) [ -n "$image_name" ] || error_and_exit "Install Windows need --image-name." ;;
    esac

    # 不能同时使用证书和密码
    if [ -n "$password" ] && [ -n "$ssh_keys" ]; then
        error_and_exit "Cannot set both password and ssh key."
    fi
}

get_cmd_path() {
    # arch 云镜像不带 which
    # command -v 包括脚本里面的方法
    # ash 无效
    type -f -p $1
}

is_have_cmd() {
    get_cmd_path $1 >/dev/null 2>&1
}

install_pkg() {
    is_in_windows && return

    find_pkg_mgr() {
        [ -n "$pkg_mgr" ] && return

        # 查找方法1: 通过 ID / ID_LIKE
        # 因为可能装了多种包管理器
        if [ -f /etc/os-release ]; then
            # shellcheck source=/dev/null
            for id in $({ . /etc/os-release && echo $ID $ID_LIKE; }); do
                # https://github.com/chef/os_release
                case "$id" in
                fedora | centos | rhel) is_have_cmd dnf && pkg_mgr=dnf || pkg_mgr=yum ;;
                debian | ubuntu) pkg_mgr=apt-get ;;
                opensuse | suse) pkg_mgr=zypper ;;
                alpine) pkg_mgr=apk ;;
                arch) pkg_mgr=pacman ;;
                gentoo) pkg_mgr=emerge ;;
                nixos) pkg_mgr=nix-env ;;
                esac
                [ -n "$pkg_mgr" ] && return
            done
        fi

        # 查找方法 2
        for mgr in dnf yum apt-get pacman zypper emerge apk nix-env; do
            is_have_cmd $mgr && pkg_mgr=$mgr && return
        done

        return 1
    }

    cmd_to_pkg() {
        unset USE
        case $cmd in
        ar)
            case "$pkg_mgr" in
            *) pkg="binutils" ;;
            esac
            ;;
        xz)
            case "$pkg_mgr" in
            apt-get) pkg="xz-utils" ;;
            *) pkg="xz" ;;
            esac
            ;;
        lsblk | findmnt)
            case "$pkg_mgr" in
            apk) pkg="$cmd" ;;
            *) pkg="util-linux" ;;
            esac
            ;;
        lsmem)
            case "$pkg_mgr" in
            apk) pkg="util-linux-misc" ;;
            *) pkg="util-linux" ;;
            esac
            ;;
        fdisk)
            case "$pkg_mgr" in
            apt-get) pkg="fdisk" ;;
            apk) pkg="util-linux-misc" ;;
            *) pkg="util-linux" ;;
            esac
            ;;
        sfdisk)
            case "$pkg_mgr" in
            apt-get) pkg="fdisk" ;;
            apk) pkg="util-linux-misc" ;;
            *) pkg="util-linux" ;;
            esac
            ;;
        mkfs.fat | mkfs.vfat)
            pkg="dosfstools"
            ;;
        hexdump)
            case "$pkg_mgr" in
            apt-get) pkg="bsdmainutils" ;;
            *) pkg="util-linux" ;;
            esac
            ;;
        unsquashfs)
            case "$pkg_mgr" in
            zypper) pkg="squashfs" ;;
            emerge) pkg="squashfs-tools" && export USE="lzma" ;;
            *) pkg="squashfs-tools" ;;
            esac
            ;;
        nslookup | dig)
            case "$pkg_mgr" in
            apt-get) pkg="dnsutils" ;;
            pacman) pkg="bind" ;;
            apk | emerge) pkg="bind-tools" ;;
            yum | dnf | zypper) pkg="bind-utils" ;;
            esac
            ;;
        iconv)
            case "$pkg_mgr" in
            apk) pkg="musl-utils" ;;
            *) error_and_exit "Which GNU/Linux do not have iconv built-in?" ;;
            esac
            ;;
        *) pkg=$cmd ;;
        esac
    }

    # 系统                       package名称                                    repo名称
    # centos/alma/rocky/fedora   epel-release                                   epel
    # oracle linux               oracle-epel-release                            ol9_developer_EPEL
    # opencloudos                epol-release                                   EPOL
    # alibaba cloud linux 3      epel-release/epel-aliyuncs-release(qcow2自带)  epel
    # anolis 23                  anolis-epao-release                            EPAO

    # anolis 8
    # [root@localhost ~]# yum search *ep*-release | grep -v next
    # ========================== Name Matched: *ep*-release ==========================
    # anolis-epao-release.noarch : EPAO Packages for Anolis OS 8 repository configuration
    # epel-aliyuncs-release.noarch : Extra Packages for Enterprise Linux repository configuration
    # epel-release.noarch : Extra Packages for Enterprise Linux repository configuration (qcow2自带)

    check_is_need_epel() {
        is_need_epel() {
            case "$pkg" in
            dpkg) true ;;
            jq) is_have_cmd yum && ! is_have_cmd dnf ;; # el7/ol7 的 jq 在 epel 仓库
            *) false ;;
            esac
        }

        get_epel_repo_name() {
            # el7 不支持 yum repolist --all，要使用 yum repolist all
            # el7 yum repolist 第一栏有 /x86_64 后缀，因此要去掉。而 el9 没有
            $pkg_mgr repolist all | awk '{print $1}' | awk -F/ '{print $1}' | grep -Ei 'ep(el|ol|ao)$'
        }

        get_epel_pkg_name() {
            # el7 不支持 yum list --available，要使用 yum list available
            $pkg_mgr list available | grep -E '(.*-)?ep(el|ol|ao)-(.*-)?release' |
                awk '{print $1}' | cut -d. -f1 | grep -v next | head -1
        }

        if is_need_epel; then
            if ! epel=$(get_epel_repo_name); then
                $pkg_mgr install -y "$(get_epel_pkg_name)"
                epel=$(get_epel_repo_name)
            fi
            enable_epel="--enablerepo=$epel"
        else
            enable_epel=
        fi
    }

    install_pkg_real() {
        text="$pkg"
        if [ "$pkg" != "$cmd" ]; then
            text+=" ($cmd)"
        fi
        echo "Installing package '$text'..."

        case $pkg_mgr in
        dnf)
            check_is_need_epel
            dnf install $enable_epel -y --setopt=install_weak_deps=False $pkg
            ;;
        yum)
            check_is_need_epel
            yum install $enable_epel -y $pkg
            ;;
        emerge) emerge --oneshot $pkg ;;
        pacman) pacman -Syu --noconfirm --needed $pkg ;;
        zypper) zypper install -y $pkg ;;
        apk)
            add_community_repo_for_alpine
            apk add $pkg
            ;;
        apt-get)
            [ -z "$apt_updated" ] && apt-get update && apt_updated=1
            DEBIAN_FRONTEND=noninteractive apt-get install -y $pkg
            ;;
        nix-env)
            # 不指定 channel 会很慢，而且很占内存
            [ -z "$nix_updated" ] && nix-channel --update && nix_updated=1
            nix-env -iA nixos.$pkg
            ;;
        esac
    }

    is_need_reinstall() {
        local cmd=$1

        # gentoo 默认编译的 unsquashfs 不支持 xz
        if [ "$cmd" = unsquashfs ] && is_have_cmd emerge && ! "$cmd" |& grep -wq xz; then
            echo "unsquashfs not supported xz. rebuilding."
            return 0
        fi

        # busybox grep  不支持 -oP
        # busybox lsblk 不支持 -r -n --inverse
        # busybox fdisk 无法显示 mbr 分区表的 id
        if { [ "$cmd" = grep ] || [ "$cmd" = lsblk ] || [ "$cmd" = fdisk ]; } &&
            is_have_cmd apk && "$cmd" --help |& grep -wq BusyBox; then
            return 0
        fi

        return 1
    }

    for cmd in "$@"; do
        if ! is_have_cmd $cmd || is_need_reinstall $cmd; then
            if ! find_pkg_mgr; then
                error_and_exit "Can't find compatible package manager. Please manually install $cmd."
            fi
            cmd_to_pkg
            install_pkg_real
        fi
    done >&2
}

is_valid_ram_size() {
    is_digit "$1" && [ "$1" -gt 0 ]
}

check_ram() {
    ram_standard=$(
        case "$distro" in
        netboot.xyz | talos) echo 0 ;;
        alpine | debian | kali | dd) echo 256 ;;
        arch | gentoo | aosc | nixos | windows) echo 512 ;;
        redhat | centos | almalinux | rocky | fedora | oracle | ubuntu | anolis | opencloudos | openeuler) echo 1024 ;;
        opensuse | fnos) echo -1 ;; # 没有安装模式
        esac
    )

    # 不用检查内存的情况
    if [ "$ram_standard" -eq 0 ]; then
        return
    fi

    # 未测试
    ram_cloud_image=256

    has_cloud_image=$(
        case "$distro" in
        redhat | centos | almalinux | rocky | oracle | fedora | debian | ubuntu | opensuse | anolis | openeuler) echo true ;;
        netboot.xyz | alpine | dd | arch | gentoo | nixos | kali | windows) echo false ;;
        esac
    )

    if is_in_windows; then
        ram_size=$(wmic memorychip get capacity | awk -F= '{sum+=$2} END {if(sum>0) print sum/1024/1024}')
    else
        # lsmem 最准确但 centos7 arm 和 archlinux arm 不能用，debian 9 util-linux 没有 lsmem
        # arm 24g dmidecode 显示少了128m
        # arm 24g lshw 显示 23GiB?
        # ec2 t4g arm alpine 用 lsmem 和 dmidecode 都无效，要用 lshw，但结果和free -m一致，其他平台则没问题
        install_pkg lsmem
        ram_size=$(lsmem -b 2>/dev/null | grep 'Total online memory:' | awk '{ print $NF/1024/1024 }')

        if ! is_valid_ram_size "$ram_size"; then
            install_pkg dmidecode
            # centos 7 是 GB
            # alpine 是 GiB
            ram_size=$(dmidecode -t memory | grep -E "Size.*[GB|GiB|MiB|MB]" |
                awk '{if ($3=="GB" || $3=="GiB") s+=$2*1024; else s+=$2} END {if(s>0) print s}')
        fi

        if ! is_valid_ram_size "$ram_size"; then
            install_pkg lshw
            # 不能忽略 -i，alpine 显示的是 System memory
            ram_str=$(lshw -c memory -short | grep -i 'System Memory' | awk '{print $3}')
            ram_size=$(grep <<<$ram_str -o '[0-9]*')
            grep <<<$ram_str GiB && ram_size=$((ram_size * 1024))
        fi
    fi

    # 用于兜底，不太准确
    # cygwin 要装 procps-ng 才有 free 命令
    if ! is_valid_ram_size "$ram_size"; then
        ram_size_k=$(grep '^MemTotal:' /proc/meminfo | awk '{print $2}')
        ram_size=$((ram_size_k / 1024 + 64 + 4))
    fi

    if ! is_valid_ram_size "$ram_size"; then
        error_and_exit "Could not detect RAM size."
    fi

    # ram 足够就用普通方法安装，否则如果内存大于512就用 cloud image
    # TODO: 测试 256 384 内存
    if ! is_use_cloud_image && [ $ram_size -lt $ram_standard ]; then
        if $has_cloud_image; then
            info "RAM < $ram_standard MB. Fallback to cloud image mode"
            cloud_image=1
        else
            error_and_exit "Could not install $distro: RAM < $ram_standard MB."
        fi
    fi

    if is_use_cloud_image && [ $ram_size -lt $ram_cloud_image ]; then
        error_and_exit "Could not install $distro using cloud image: RAM < $ram_cloud_image MB."
    fi
}

is_efi() {
    if is_in_windows; then
        # bcdedit | grep -qi '^path.*\.efi'
        mountvol | grep -q -a 'EFI'
    else
        [ -d /sys/firmware/efi ]
    fi
}

is_grub_dir_linked() {
    # cloudcone 重装前/重装后(方法1)
    [ "$(readlink -f /boot/grub/grub.cfg)" = /boot/grub2/grub.cfg ] ||
        [ "$(readlink -f /boot/grub2/grub.cfg)" = /boot/grub/grub.cfg ] ||
        # cloudcone 重装后(方法2)
        { [ -f /boot/grub2/grub.cfg ] && [ "$(cat /boot/grub2/grub.cfg)" = 'chainloader (hd0)+1' ]; }
}

is_secure_boot_enabled() {
    if is_efi; then
        if is_in_windows; then
            reg query 'HKLM\SYSTEM\CurrentControlSet\Control\SecureBoot\State' /v UEFISecureBootEnabled 2>/dev/null | grep 0x1
        else
            if dmesg | grep -i 'Secure boot enabled'; then
                return 0
            fi
            install_pkg mokutil
            mokutil --sb-state 2>&1 | grep -i 'SecureBoot enabled'
        fi
    else
        return 1
    fi
}

is_need_boot_vmlinuz() {
    ! { is_netboot_xyz && is_efi; }
}

get_local_bootloader_type() {
    if [ -z "$_bootloader_type" ]; then
        find_main_disk

        # 各发行版不一定自带 strings hexdump xxd od 命令

        # 先装 limine 后装 grub，mbr 前部分依然有 LIMINE 标记
        # 因此改成判断 mbr 尾部
        # debian/ubuntu 的 GRUB 标记在偏移 384/392，rhel 系在 378，所以尾部范围要足够大
        if { is_have_cmd grub-mkconfig || is_have_cmd grub2-mkconfig; } &&
            head -c 446 /dev/$xda | tail -c 128 | grep -a -Fq GRUB; then
            _bootloader_type="grub"

        elif is_have_cmd limine &&
            head -c 446 /dev/$xda | grep -a -Fq LIMINE; then
            _bootloader_type="limine"

        elif is_have_cmd extlinux || is_have_cmd syslinux; then
            _bootloader_type="extlinux"

        else
            error_and_exit "Unknown bootloader type."
        fi
    fi
    echo "$_bootloader_type"
}

# 只有 linux bios 是用本机的 grub/extlinux
is_use_local_bootloader() {
    is_need_boot_vmlinuz && ! is_in_windows && ! is_efi
}

is_use_local_grub() {
    is_use_local_bootloader && [ "$local_bootloader_type" = "grub" ]
}

is_use_local_limine() {
    is_use_local_bootloader && [ "$local_bootloader_type" = "limine" ]
}

is_use_local_extlinux() {
    is_use_local_bootloader && [ "$local_bootloader_type" = "extlinux" ]
}

# 软 raid 时 xda 可能不是引导盘，以后再修正

to_upper() {
    tr '[:lower:]' '[:upper:]'
}

to_lower() {
    tr '[:upper:]' '[:lower:]'
}

del_cr() {
    # wmic/reg 换行符是 \r\r\n
    # wmic nicconfig where InterfaceIndex=$id get MACAddress,IPAddress,IPSubnet,DefaultIPGateway | hexdump -c
    sed -E 's/\r+$//'
}

del_empty_lines() {
    sed '/^[[:space:]]*$/d'
}

del_comment_lines() {
    sed '/^[[:space:]]*#/d'
}

trim() {
    # sed -E -e 's/^[[:space:]]+//' -e 's/[[:space:]]+$//'
    sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//'
}

assert_username_valid() {
    # https://learn.microsoft.com/windows-hardware/customize/desktop/unattend/microsoft-windows-shell-setup-useraccounts-localaccounts-localaccount-name
    # 不能为 none [ ] / \ : | < > + = ; , ? * % @

    # 账号为空
    if [ -z "$username" ]; then
        error_and_exit "Username: Can not be empty."
    fi

    # 账号为 none
    if [ "$(to_lower <<<"$username")" = none ]; then
        error_and_exit "Username: Can not be 'none'."
    fi

    # 账号包含非法字符
    if grep -q '[][/\:|<>+=;,?*%@]' <<<"$username"; then
        error_and_exit "Username: Do not use any of the following characters: / \ [ ] : | < > + = ; , ? * % @"
    fi
}

# trans.sh 有同名方法
is_administrator_username() {
    username_in_lower=$(to_lower <<<"$1")

    # 如果输入以下用户名则忽略，并使用系统内置的 Administrator 账号
    # 防止系统有两个不同语言的 Administrator 账号而造成困扰
    for builtin_username in \
        administrator \
        administrador \
        administrateur \
        administratör \
        администратор \
        järjestelmänvalvoja \
        rendszergazda; do
        if [ "$username_in_lower" = "$builtin_username" ]; then
            return 0
        fi
    done

    return 1
}

prompt_username() {
    echo >&2
    info "prompt username"

    if [ "$distro" = windows ]; then
        default_username=Administrator
    else
        default_username=root
    fi

    warn false "设置用户名，不填写则使用 $default_username"
    warn false "Set username, leave blank will use $default_username"

    IFS= read -r -p "Username: " username
    username="$(printf "%s" "$username" | trim)"

    if [ -z "$username" ]; then
        username=$default_username
    fi
    assert_username_valid
}

prompt_password() {
    echo >&2
    info "prompt password"

    warn false "设置密码，不填写则使用随机密码"
    warn false "Set password, leave blank will use a random password"

    while true; do
        IFS= read -r -p "Password: " password
        if [ -n "$password" ]; then
            IFS= read -r -p "Retype password: " password_confirm
            if [ "$password" = "$password_confirm" ]; then
                break
            else
                error "Passwords don't match. Try again."
            fi
        else
            # 特殊字符列表
            # https://learn.microsoft.com/previous-versions/windows/it-pro/windows-server-2012-r2-and-2012/hh994562(v=ws.11)
            # 有的机器运行 centos 7 ，用 /dev/random 产生 16 位密码，开启了 rngd 也要 5 秒，关闭了 rngd 则长期阻塞
            chars=\''A-Za-z0-9~!@#$%^&*_=+`|(){}[]:;"<>,.?/-'
            password=$(tr -dc "$chars" </dev/urandom | head -c16)
            break
        fi
    done
}

save_password() {
    dir=$1

    # mkpasswd 有三个
    # expect 里的 mkpasswd 是用来生成随机密码的
    # whois 里的 mkpasswd 才是我们想要的，可能不支持 yescrypt，alpine 的 mkpasswd 是独立的包
    # busybox 里的 mkpasswd 也是我们想要的，但多数不支持 yescrypt

    # alpine 这两个包有冲突
    # apk add expect mkpasswd

    # 不要用 echo "$password" 保存密码，原因：
    # password="-n"
    # echo "$password"  # 空白

    # 明文密码
    # 假如用户运行 alpine live 直接打包硬盘镜像，如果保存了明文密码，则会暴露明文密码，因为 netboot initrd 在里面
    # 通过 --password 传入密码，history 有记录，也会暴露明文密码
    # /reinstall.log 也会暴露明文密码（已处理）
    if false; then
        printf '%s' "$password" >>"$dir/password-plaintext"
    fi

    # sha512
    # 以下系统均支持 sha512 密码，但是生成密码需要不同的工具
    # 兼容性     openssl   mkpasswd          busybox  python
    # centos 7     ×      只有expect的       需要编译    √
    # centos 8     √      只有expect的
    # debian 9     ×         √
    # ubuntu 16    ×         √
    # alpine       √      可能系统装了expect     √
    # cygwin       √
    # others       √

    # alpine
    if is_have_cmd busybox && busybox mkpasswd --help 2>&1 | grep -wq sha512; then
        crypted=$(printf '%s' "$password" | busybox mkpasswd -m sha512)
    # others
    elif install_pkg openssl && openssl passwd --help 2>&1 | grep -wq '\-6'; then
        crypted=$(printf '%s' "$password" | openssl passwd -6 -stdin)
    # debian 9 / ubuntu 16
    elif is_have_cmd apt-get && install_pkg whois && mkpasswd -m help | grep -wq sha-512; then
        crypted=$(printf '%s' "$password" | mkpasswd -m sha-512 --stdin)
    # centos 7
    # crypt.mksalt 是 python3 的
    # 红帽把它 backport 到了 centos7 的 python2 上
    # 在其它发行版的 python2 上运行会出错
    elif is_have_cmd yum && is_have_cmd python2; then
        crypted=$(python2 -c "import crypt, sys; print(crypt.crypt(sys.argv[1], crypt.mksalt(crypt.METHOD_SHA512)))" "$password")
    else
        error_and_exit "Could not generate sha512 password."
    fi
    echo "$crypted" >"$dir/password-linux-sha512"

    # yescrypt
    # 旧系统不支持，先不管
    if false; then
        if mkpasswd -m help | grep -wq yescrypt; then
            crypted=$(printf '%s' "$password" | mkpasswd -m yescrypt --stdin)
            echo "$crypted" >"$dir/password-linux-yescrypt"
        fi
    fi

    # windows
    if [ "$distro" = windows ]; then
        install_pkg iconv

        # 要分两行写，因为 echo "$(xxx)" 返回值始终为 0，出错也不会中断脚本
        # grep . 为了保证脚本没有出错
        base64=$(printf '%s' "${password}Password" | iconv -f UTF-8 -t UTF-16LE | base64 -w 0 | grep .)
        echo "$base64" >"$dir/password-windows-user-base64"

        base64=$(printf '%s' "${password}AdministratorPassword" | iconv -f UTF-8 -t UTF-16LE | base64 -w 0 | grep .)
        echo "$base64" >"$dir/password-windows-administrator-base64"
    fi
}

# 记录主硬盘
find_main_disk() {
    if [ -n "$main_disk" ]; then
        return
    fi

    if is_in_windows; then
        # TODO:
        # 已测试 vista
        # 测试 软raid
        # 测试 动态磁盘

        # diskpart 命令结果
        # 磁盘 ID: E5FDE61C
        # 磁盘 ID: {92CF6564-9B2E-4348-A3BD-D84E3507EBD7}
        main_disk=$(printf "%s\n%s" "select volume $c" "uniqueid disk" | diskpart |
            tail -1 | awk '{print $NF}' | sed 's,[{}],,g')
    else
        if [ -z "$xda" ] && is_live_os; then
            # live / rescue 系统的 / 不是块设备（overlay/squashfs），无法按 / 推断主硬盘
            # 优先用 efi 分区所在的磁盘，保证引导文件和安装目标在同一块盘
            if [ -n "${efi_dir:-}" ] && [ -d "$efi_dir" ]; then
                xda=$(lsblk -rno PKNAME "$(findmnt -T "$efi_dir" -no SOURCE)" 2>/dev/null | head -1) || true
            fi
            # 否则按磁盘类型和容量挑选：nvme > virtio/xen > sata/scsi/iscsi > sdcard
            [ -n "$xda" ] || xda=$(select_install_disk) || true
        fi

        if [ -z "$xda" ]; then
            # centos7下测试     lsblk --inverse $mapper | grep -w disk     grub2-probe -t disk /
            # 跨硬盘btrfs       只显示第一个硬盘                            显示两个硬盘
            # 跨硬盘lvm         显示两个硬盘                                显示/dev/mapper/centos-root
            # 跨硬盘软raid      显示两个硬盘                                显示/dev/md127

            # 还有 findmnt

            # 理论上 /boot/efi /efi /boot 可以不在主硬盘上
            # 因此只查找 / 分区

            install_pkg lsblk
            # lvm 显示的是 /dev/mapper/xxx-yyy，再用第二条命令得到sda
            mapper=$(mount | awk '$3=="/" {print $1}' | grep .)
            xdas=$(lsblk -rn --inverse $mapper | grep -w disk | awk '{print $1}' | sort -u | grep .)

            # 注意 wc -l 的坑
            # wc -l <<<"" 输出 1

            # 检测主硬盘是否横跨多个磁盘
            if [ "$(wc -l <<<"$xdas")" -eq 1 ]; then
                xda=$xdas
            else
                # vultr 官网新建数据盘时有写，部分地区的实例，不能从数据盘启动
                # 实测 nvram 可写入数据盘的条目但不生效，手动安装 debian 到此硬盘，nvram 也不生效
                # 从 bios 手动选择数据盘的 efi 文件才能启动
                # 但是 nvram BootNext 数据盘的条目却可以生效

                # vultr 从软 raid 0 debian 下用本脚本安装 debian ，进入 grub efi 时，无法识别系统分区 md1 的文件系统，也少了 hd1
                # 但是从 bios 手动选择 reinstall 的 grub efi 时却可以识别
                # 后期应该将 vmlinux/initrd 放到 efi/boot 分区

                # Gemini 说:
                # 使用 efibootmgr 的 BootNext 时，固件走的是“快速路径”：
                # 它只初始化存放 EFI 引导文件（grubx64.efi）的那块硬盘（hd0），然后直接把控制权交给 GRUB。
                # 因为 hd1 还没“醒”，GRUB 自然无法拼凑出完整的 md1 阵列，导致无法识别文件系统。

                # 使用 nativedisk 可以强制 grub 识别所有硬盘?
                info false "Multiple disks found for root partition:"
                echo '-----'
                printf "%s\n" "$xdas"
                echo '-----'
                read -r -p "Select a disk to install: " xda
                if ! grep -Fqx "$xda" <<<"$xdas"; then
                    error_and_exit "Invalid Input."
                fi
            fi
        fi

        info "Main disk: $xda"

        # 可以用 dd 找出 guid?

        # centos7 blkid lsblk 不显示 PTUUID
        # centos7 sfdisk 不显示 Disk identifier
        # alpine blkid 不显示 gpt 分区表的 PTUUID
        # 因此用 fdisk

        # Disk identifier: 0x36778223                                  # gnu fdisk + mbr
        # Disk identifier: D6B17C1A-FA1E-40A1-BDCB-0278A3ED9CFC        # gnu fdisk + gpt
        # Disk identifier (GUID): d6b17c1a-fa1e-40a1-bdcb-0278a3ed9cfc # busybox fdisk + gpt
        # 不显示 Disk identifier                                        # busybox fdisk + mbr

        # 获取 xda 的 id
        install_pkg fdisk
        main_disk=$(fdisk -l /dev/$xda | grep 'Disk identifier' | awk '{print $NF}' | sed 's/0x//')
    fi

    # 检查 id 格式是否正确
    if ! grep -Eix '[0-9a-f]{8}' <<<"$main_disk" &&
        ! grep -Eix '[0-9a-f-]{36}' <<<"$main_disk"; then
        error_and_exit "Disk ID is invalid: $main_disk"
    fi
} >&2

is_found_ipv4_netconf() {
    [ -n "$ipv4_mac" ] && [ -n "$ipv4_addr" ] && [ -n "$ipv4_gateway" ]
}

is_found_ipv6_netconf() {
    [ -n "$ipv6_mac" ] && [ -n "$ipv6_addr" ] && [ -n "$ipv6_gateway" ]
}

# TODO: 单网卡多IP
collect_netconf() {
    if is_in_windows; then
        convert_net_str_to_array() {
            config=$1
            key=$2
            var=$3
            IFS=',' read -r -a "${var?}" <<<"$(grep "$key=" <<<"$config" | cut -d= -f2 | sed 's/[{}\"]//g')"
        }

        # 部分机器精简了 powershell
        # 所以不要用 powershell 获取网络信息
        # ids=$(wmic nic where "PhysicalAdapter=true and MACAddress is not null and (PNPDeviceID like '%VEN_%&DEV_%' or PNPDeviceID like '%{F8615163-DF3E-46C5-913F-F2D2F965ED0E}%')" get InterfaceIndex | sed '1d')

        # 否        手动        0    0.0.0.0/0                  19  192.168.1.1
        # 否        手动        0    0.0.0.0/0                  59  nekoray-tun

        # wmic nic:
        # 真实网卡
        # AdapterType=以太网 802.3
        # AdapterTypeId=0
        # MACAddress=68:EC:C5:11:11:11
        # PhysicalAdapter=TRUE
        # PNPDeviceID=PCI\VEN_8086&amp;DEV_095A&amp;SUBSYS_94108086&amp;REV_61\4&amp;295A4BD&amp;1&amp;00E0

        # VPN tun 网卡，部分移动云电脑也有
        # AdapterType=
        # AdapterTypeId=
        # MACAddress=
        # PhysicalAdapter=TRUE
        # PNPDeviceID=SWD\WINTUN\{6A460D48-FB76-6C3F-A47D-EF97D3DC6B0E}

        # VMware 网卡
        # AdapterType=以太网 802.3
        # AdapterTypeId=0
        # MACAddress=00:50:56:C0:00:08
        # PhysicalAdapter=TRUE
        # PNPDeviceID=ROOT\VMWARE\0001

        for v in 4 6; do
            if [ "$v" = 4 ]; then
                # 或者 route print
                routes=$(netsh int ipv4 show route | awk '$4 == "0.0.0.0/0"')
            else
                routes=$(netsh int ipv6 show route | awk '$4 == "::/0"')
            fi

            if [ -z "$routes" ]; then
                continue
            fi

            while read -r route; do
                if false; then
                    read -r _ _ _ _ id gateway <<<"$route"
                else
                    id=$(awk '{print $5}' <<<"$route")
                    gateway=$(awk '{print $6}' <<<"$route")
                fi

                config=$(wmic nicconfig where InterfaceIndex=$id get MACAddress,IPAddress,IPSubnet,DefaultIPGateway)
                # 排除 IP/子网/网关/MAC 为空的
                if grep -q '=$' <<<"$config"; then
                    continue
                fi

                mac_addr=$(grep "MACAddress=" <<<"$config" | cut -d= -f2 | to_lower)
                convert_net_str_to_array "$config" IPAddress ips
                convert_net_str_to_array "$config" IPSubnet subnets
                convert_net_str_to_array "$config" DefaultIPGateway gateways

                # IPv4
                # shellcheck disable=SC2154
                if [ "$v" = 4 ]; then
                    for ((i = 0; i < ${#ips[@]}; i++)); do
                        ip=${ips[i]}
                        subnet=${subnets[i]}
                        if [[ "$ip" = *.* ]]; then
                            # ipcalc 依赖 perl，会使 cygwin 增加 ~50M
                            # cidr=$(ipcalc -b "$ip/$subnet" | grep Netmask: | awk '{print $NF}')
                            cidr=$(mask2cidr "$subnet")
                            ipv4_addr="$ip/$cidr"
                            ipv4_gateway="$gateway"
                            ipv4_mac="$mac_addr"
                            # 只取第一个 IP
                            break
                        fi
                    done
                fi

                # IPv6
                if [ "$v" = 6 ]; then
                    ipv6_type_list=$(netsh interface ipv6 show address $id normal)
                    for ((i = 0; i < ${#ips[@]}; i++)); do
                        ip=${ips[i]}
                        cidr=${subnets[i]}
                        if [[ "$ip" = *:* ]]; then
                            ipv6_type=$(grep "$ip" <<<"$ipv6_type_list" | awk '{print $1}')
                            # Public 是 slaac
                            # 还有类型 Temporary，不过有 Temporary 肯定还有 Public，因此不用
                            if [ "$ipv6_type" = Public ] ||
                                [ "$ipv6_type" = Dhcp ] ||
                                [ "$ipv6_type" = Manual ]; then
                                ipv6_addr="$ip/$cidr"
                                ipv6_gateway="$gateway"
                                ipv6_mac="$mac_addr"
                                # 只取第一个 IP
                                break
                            fi
                        fi
                    done
                fi

                # 网关
                # shellcheck disable=SC2154
                if false; then
                    for gateway in "${gateways[@]}"; do
                        if [ -n "$ipv4_addr" ] && [[ "$gateway" = *.* ]]; then
                            ipv4_gateway="$gateway"
                        elif [ -n "$ipv6_addr" ] && [[ "$gateway" = *:* ]]; then
                            ipv6_gateway="$gateway"
                        fi
                    done
                fi

                # 如果通过本条 route 的网卡找到了 IP 则退出 routes 循环
                if is_found_ipv${v}_netconf; then
                    break
                fi
            done < <(echo "$routes")
        done
    else
        # linux
        # 通过默认网关得到默认网卡

        # 多个默认路由下
        # ip -6 route show default dev ens3 完全不显示

        # ip -6 route show default
        # default proto static metric 1024 pref medium
        #         nexthop via 2a01:1111:262:4940::2 dev ens3 weight 1 onlink
        #         nexthop via fe80::5054:ff:fed4:5286 dev ens3 weight 1

        # ip -6 route show default
        # default via 2602:1111:0:80::1 dev eth0 metric 1024 onlink pref medium

        # arch + vultr
        # ip -6 route show default
        # default nhid 4011550343 via fe80::fc00:5ff:fe3d:2714 dev enp1s0 proto ra metric 1024 expires 1504sec pref medium

        for v in 4 6; do
            if via_gateway_dev_ethx=$(ip -$v route show default | grep -Ewo 'via [^ ]+ dev [^ ]+' | head -1 | grep .); then
                read -r _ gateway _ ethx <<<"$via_gateway_dev_ethx"
                set_var ipv${v}_ethx "$ethx" # can_use_cloud_kernel 要用
                set_var ipv${v}_mac "$(ip link show dev $ethx | grep link/ether | head -1 | awk '{print $2}')"
                set_var ipv${v}_gateway "$gateway"

                # 获取所有全局地址
                all_addrs=$(ip -$v -o addr show scope global dev $ethx | grep -v temporary | awk '{print $4}')
                primary_addr=$(echo "$all_addrs" | head -1)

                # IPv6: 用 ip route get 让内核返回正确的源 IP，指定 dev 避免 tun/warp 干扰
                if [ "$v" = 6 ] && [ -n "$primary_addr" ]; then
                    route_src=$(ip -6 route get 2001:4860:4860::8888 dev "$ethx" 2>/dev/null | grep -oP 'src \K[^ ]+')
                    if [ -n "$route_src" ]; then
                        for addr in $all_addrs; do
                            if [ "${addr%/*}" = "$route_src" ]; then
                                primary_addr=$addr
                                break
                            fi
                        done
                    fi
                fi

                set_var ipv${v}_addr "$primary_addr"
                # extra_addrs: 除主地址外的所有地址
                set_var ipv${v}_extra_addrs "$(echo "$all_addrs" | grep -Fxve "$primary_addr" | tr '\n' ',' | sed 's/,$//')"
            fi
        done
    fi

    if ! is_found_ipv4_netconf && ! is_found_ipv6_netconf; then
        error_and_exit "Can not get IP info."
    fi

    info "Network Info"
    echo "IPv4 MAC: $ipv4_mac"
    echo "IPv4 Address: $ipv4_addr"
    echo "IPv4 Gateway: $ipv4_gateway"
    echo "---"
    echo "IPv6 MAC: $ipv6_mac"
    echo "IPv6 Address: $ipv6_addr"
    echo "IPv6 Gateway: $ipv6_gateway"
    echo
}

get_efi_dir_in_windows() {
    # 挂载
    if result=$(find /cygdrive/?/EFI/Microsoft/Boot/bootmgfw.efi 2>/dev/null); then
        # 已经挂载
        x=$(echo $result | cut -d/ -f3)
    else
        # 找到空盘符并挂载
        for x in {a..z}; do
            [ ! -e /cygdrive/$x ] && break
        done
        if ! mountvol $x: /s >&2; then
            error_and_exit "Can't mount efi partition in windows."
        fi
    fi
    echo "/cygdrive/$x"
}

add_efi_entry_in_windows() {
    info "Add efi entry in windows"

    local source=$1

    # 文件夹命名为reinstall而不是grub，因为可能机器已经安装了grub，bcdedit名字同理
    dist_dir="$(get_efi_dir_in_windows)/EFI/reinstall"
    efi_drive=$(echo "$dist_dir" | cut -d/ -f3)
    basename=$(basename $source)
    download_or_copy_file "$source" "$dist_dir/$basename"

    # 如果 {fwbootmgr} displayorder 为空
    # 执行 bcdedit /copy '{bootmgr}' 会报错
    # 例如 azure windows 2016 模板
    # 要先设置默认的 {fwbootmgr} displayorder
    # https://github.com/hakuna-m/wubiuefi/issues/286
    bcdedit /set '{fwbootmgr}' displayorder '{bootmgr}' /addfirst

    # 添加启动项
    id=$(bcdedit /copy '{bootmgr}' /d "$(get_entry_name)" | grep -o '{.*}')
    bcdedit /set $id device partition=$efi_drive:
    bcdedit /set $id path \\EFI\\reinstall\\$basename
    bcdedit /set '{fwbootmgr}' bootsequence $id
}

# 返回分区的文件系统类型（vfat / ntfs / ...）
get_part_fs_type() {
    local part=$1

    if is_have_cmd blkid; then
        blkid -o value -s TYPE "$part" 2>/dev/null | head -1
    elif is_have_cmd lsblk; then
        lsblk -rno FSTYPE "$part" 2>/dev/null | head -1
    fi
}

# 分区表里的类型是不是 EFI System Partition
# GPT: C12A7328-F81F-11D2-BA4B-00A0C93EC93B
# MBR: 0xef
is_efi_part_type() {
    local part=$1
    local type

    if is_have_cmd lsblk; then
        type=$(lsblk -rno PARTTYPE "$part" 2>/dev/null | head -1) || true
        [ "$type" = c12a7328-f81f-11d2-ba4b-00a0c93ec93b ] && return 0
    fi

    if is_have_cmd blkid; then
        type=$(blkid -o udev "$part" 2>/dev/null | grep '^ID_PART_ENTRY_TYPE=' | cut -d= -f2) || true
        case "$type" in
        c12a7328-f81f-11d2-ba4b-00a0c93ec93b | 0xef | 0xEF | ef | EF) return 0 ;;
        esac
    fi

    return 1
}

# 把候选分区挂载到 $2，并确认它确实是 efi 分区
# 判断依据：有 EFI 目录，或者分区表类型是 ESP（新建的空 ESP 没有 EFI 目录）
# 先只读挂载试探，确认后再以可写方式挂载，避免写坏其它 fat 分区
mount_efi_partition() {
    local part=$1
    local mnt=$2
    local out=

    mkdir -p "$mnt"

    if ! out=$(mount -o ro -t vfat "$part" "$mnt" 2>&1); then
        modprobe vfat 2>/dev/null || true
        if ! out=$(mount -o ro -t vfat "$part" "$mnt" 2>&1); then
            # 有些系统没有独立的 vfat 模块，让内核自动识别
            if ! out=$(mount -o ro "$part" "$mnt" 2>&1); then
                warn "can't mount $part: $out"
                return 1
            fi
        fi
    fi

    if [ ! -d "$mnt/EFI" ] && ! is_efi_part_type "$part"; then
        umount "$mnt" 2>/dev/null || true
        return 1
    fi

    umount "$mnt" 2>/dev/null || true

    if ! out=$(mount -t vfat "$part" "$mnt" 2>&1); then
        warn "can't mount $part writable: $out"
        return 1
    fi
}

# 磁盘类型名称，只用于日志
get_disk_type_name() {
    case "$1" in
    nvme*) echo nvme ;;
    vd*) echo virtio ;;
    xvd*) echo xen ;;
    sd*) echo scsi ;;
    mmcblk*) echo sdcard ;;
    dasd*) echo dasd ;;
    *) echo other ;;
    esac
}

# 磁盘优先级：nvme > virtio/xen > sata/scsi/iscsi/usb > sdcard > 其它
get_disk_type_rank() {
    case "$1" in
    nvme*) echo 10 ;;
    vd* | xvd*) echo 20 ;;
    sd*) echo 30 ;;
    mmcblk*) echo 40 ;;
    dasd*) echo 50 ;;
    *) echo 60 ;;
    esac
}

human_size() {
    awk -v b="${1:-0}" 'BEGIN {
        n = split("B KiB MiB GiB TiB PiB", u, " ")
        i = 1
        while (b >= 1024 && i < n) { b /= 1024; i++ }
        if (i == 1) printf "%d%s", b, u[i]; else printf "%.1f%s", b, u[i]
    }'
}

# live / rescue 系统所在的磁盘，绝对不能格式化
get_live_medium_disks() {
    local mp src disk

    for mp in / /run/live/medium /lib/live/mount/medium /run/initramfs/live /live/image /cdrom /media/cdrom; do
        src=$(findmnt -n -o SOURCE "$mp" 2>/dev/null | head -1) || true

        case "$src" in
        /dev/*) ;;
        *) continue ;;
        esac

        disk=$(lsblk -rno PKNAME "$src" 2>/dev/null | head -1) || true
        [ -n "$disk" ] || disk=$(basename "$src")
        echo "$disk"
    done
}

# 选择要安装的磁盘
# 顺序：nvme > virtio/xen > sata/scsi/iscsi > sdcard > 其它
# 同一类型里：容量大的优先，其次是有 ntfs 分区（原 Windows 系统盘）的
select_install_disk() {
    local disk size rank ntfs rm_flag cand best live_disks part fs

    live_disks=" $(get_live_medium_disks | sort -u | tr '\n' ' ') "

    cand=$(
        for disk in $(ls /sys/block/ | grep -Ev '^(loop|ram|zram|sr|nbd|dm-|md|fd)'); do
            [ -f "/sys/block/$disk/size" ] || continue

            # live 介质所在的磁盘
            case "$live_disks" in
            *" $disk "*) continue ;;
            esac

            size=$(cat "/sys/block/$disk/size" 2>/dev/null) || true
            size=${size:-0}

            # 小于 4GiB 的磁盘不考虑
            [ "$size" -ge 8388608 ] || continue

            rank=$(get_disk_type_rank "$disk")

            # 可移动磁盘（live U 盘等）优先级最低
            rm_flag=0
            if [ "$(cat "/sys/block/$disk/removable" 2>/dev/null)" = 1 ]; then
                rm_flag=1
            fi

            ntfs=0
            for part in /sys/block/$disk/$disk*; do
                [ -d "$part/partition" ] || continue
                fs=$(get_part_fs_type "/dev/${part##*/}") || true
                if [ "$fs" = ntfs ]; then
                    ntfs=1
                    break
                fi
            done

            # size 换算成 MiB，避免数字太大
            printf '%s %s %s %s %s\n' "$rank" "$rm_flag" "$((size / 2048))" "$ntfs" "$disk"
        done | sort -k1,1n -k2,2n -k3,3nr -k4,4nr
    )

    best=$(printf '%s\n' "$cand" | head -1 | awk 'NF {print $5}') || true
    [ -n "$best" ] || return 1
    echo "$best"
}

# live / rescue 系统里没有可用的 efi 分区时，把目标磁盘做成 GPT + ESP
# ESP 至少 4GiB（磁盘较小时退让），方便放内核、initrd
create_esp_in_rescue_mode() {
    local disk size_sectors esp_mb part i

    if [ -n "$xda" ]; then
        disk=$xda
    else
        disk=$(select_install_disk) || {
            warn "can't find a disk to install"
            return 1
        }
        xda=$disk
    fi

    if [ ! -b "/dev/$disk" ]; then
        warn "/dev/$disk is not a block device"
        return 1
    fi

    size_sectors=$(cat "/sys/block/$disk/size" 2>/dev/null) || true
    size_sectors=${size_sectors:-0}

    # ESP 大小：默认 4GiB，磁盘太小的时候退让
    if [ "$size_sectors" -ge 41943040 ]; then # >= 20GiB
        esp_mb=4096
    elif [ "$size_sectors" -ge 16777216 ]; then # >= 8GiB
        esp_mb=1024
    else
        esp_mb=512
    fi

    echo >&2
    warn false "rescue mode: /dev/$disk will be formatted"
    echo "  disk:   /dev/$disk ($(get_disk_type_name "$disk"), $(human_size $((size_sectors * 512))))" >&2
    echo "  layout: GPT + ESP ${esp_mb}MiB" >&2
    echo "  press Ctrl+C to abort" >&2
    for i in 5 4 3 2 1; do
        echo "  $i" >&2
        sleep 1
    done

    if ! is_have_cmd sfdisk; then
        (install_pkg fdisk) >&2 || true
    fi
    if ! is_have_cmd sfdisk; then
        warn "sfdisk not found"
        return 1
    fi

    if ! is_have_cmd mkfs.fat && ! is_have_cmd mkfs.vfat; then
        (install_pkg mkfs.fat) >&2 || true
    fi

    # 卸载该磁盘上已挂载的分区
    for part in /sys/block/$disk/$disk*; do
        [ -d "$part/partition" ] || continue
        part=/dev/${part##*/}
        if findmnt -S "$part" >/dev/null 2>&1; then
            umount "$part" 2>/dev/null || umount -l "$part" 2>/dev/null || true
        fi
    done

    wipefs -a "/dev/$disk" >/dev/null 2>&1 || true

    if ! printf 'label: gpt\nstart=1MiB, size=%sMiB, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B\n' "$esp_mb" |
        sfdisk --quiet --wipe always "/dev/$disk"; then
        warn "sfdisk failed on /dev/$disk"
        return 1
    fi

    sync
    if is_have_cmd partprobe; then
        partprobe "/dev/$disk" 2>/dev/null || true
    fi
    udevadm settle 2>/dev/null || sleep 2

    case "$disk" in
    *[0-9]) part=/dev/${disk}p1 ;;
    *) part=/dev/${disk}1 ;;
    esac

    for i in 1 2 3 4 5; do
        [ -b "$part" ] && break
        sleep 1
    done

    if [ ! -b "$part" ]; then
        warn "partition $part did not appear"
        return 1
    fi

    if is_have_cmd mkfs.fat; then
        mkfs.fat -F 32 -n EFI "$part" >&2
    elif is_have_cmd mkfs.vfat; then
        mkfs.vfat -F 32 -n EFI "$part" >&2
    else
        warn "mkfs.fat / mkfs.vfat not found"
        return 1
    fi

    # /efi 可能之前已经挂载了别的 efi 分区（例如 FORCE_CREATE_ESP=1 时）
    if findmnt -M /efi >/dev/null 2>&1; then
        umount /efi 2>/dev/null || umount -l /efi 2>/dev/null || true
    fi

    mkdir -p /efi

    if ! mount -t vfat "$part" /efi 2>/dev/null; then
        warn "can't mount $part to /efi"
        return 1
    fi

    mkdir -p /efi/EFI/reinstall

    info "esp ready: $part -> /efi"
}

# live / rescue 系统（GRML、Debian live、SystemRescue 等）默认不会挂载硬盘上的
# efi 分区，导致 is_efi 为真却找不到 ESP。这里自己从磁盘里找出来并挂载
# 成功时输出挂载点（/efi）
mount_efi_partitions_in_linux() {
    local disk part fs mnt=/efi
    local disks= disks_fallback= has_ntfs

    is_have_cmd blkid || install_pkg lsblk >&2 || true

    for disk in $(ls /sys/block/ | grep -Ev '^(loop|sr|nbd|ram|zram)$'); do
        # 可移动磁盘（live U 盘）放到最后，避免把引导文件写到 U 盘上
        if [ "$(cat /sys/block/$disk/removable 2>/dev/null)" = 1 ]; then
            disks_fallback="$disks_fallback $disk"
            continue
        fi

        # 有 ntfs 分区的磁盘（原来的 Windows 系统盘）最优先
        has_ntfs=false
        for part in /sys/block/$disk/$disk*; do
            [ -d "$part/partition" ] || continue
            if [ "$(get_part_fs_type "/dev/${part##*/}")" = ntfs ]; then
                has_ntfs=true
                break
            fi
        done
        if $has_ntfs; then
            disks="$disk $disks"
        else
            disks="$disks $disk"
        fi
    done

    for disk in $disks $disks_fallback; do
        for part in /sys/block/$disk/$disk*; do
            # 只要分区，不要整盘
            [ -d "$part/partition" ] || continue

            part=/dev/${part##*/}

            # 已经挂载的跳过，由 findmnt 分支处理
            findmnt -S "$part" >/dev/null 2>&1 && continue

            fs=$(get_part_fs_type "$part")
            [ "$fs" = vfat ] || continue

            if mount_efi_partition "$part" "$mnt"; then
                info "mounted efi partition: $part -> $mnt"
                printf '%s\n' "$mnt"
                return 0
            fi
        done
    done

    return 1
}

get_maybe_efi_dirs_in_linux() {
    # 不从 fstab 查找，因为极端情况下可能只用 systemd mount
    # arch云镜像efi分区挂载在/efi，且使用 autofs，mount 命令会有两个 /efi 条目

    install_pkg findmnt >&2

    # 寻找 efi 分区，并输出根目录
    # root_dirs=$(mount | awk '$5=="vfat" || $5=="autofs" {print $3}' | grep -Ex '/efi|/boot/efi|/boot' | sort -u)
    root_dirs=$(findmnt -t fat,vfat -n -o TARGET | grep -Ex '/efi|/boot/efi|/boot' | sort -u)

    efi_dirs=$(
        for dir in $root_dirs; do
            if [ -d "$dir" ]; then
                # /efi 和 /boot/efi 是用户或系统明确挂载的 efi 分区，直接认可
                # /boot 也可能只是普通分区，必须有 efi 文件才算
                # -quit 表示找到第一个 *.efi 就立即退出 find
                if [ -d "$dir/EFI" ]; then
                    printf '%s\n' "$dir"
                elif [ "$dir" != /boot ]; then
                    printf '%s\n' "$dir"
                else
                    find "$dir" -type f -iname "*.efi" -exec printf '%s\n' "$dir" \; -quit
                fi
            fi
        done
    )

    # live / rescue 系统不会自动挂载 efi 分区，需要自己挂载
    if [ -z "$efi_dirs" ]; then
        efi_dirs=$(mount_efi_partitions_in_linux) || efi_dirs=
    fi

    # 找不到时输出空，由调用者决定是否报错
    [ -z "$efi_dirs" ] || echo "$efi_dirs"
}

get_disk_by_part() {
    dev_part=$1
    install_pkg lsblk >&2
    lsblk -rn --inverse "$dev_part" | grep -w disk | awk '{print $1}'
}

get_part_num_by_part() {
    dev_part=$1
    grep -oE '[0-9]*$' <<<"$dev_part"
}

grep_efi_entry() {
    # efibootmgr
    # BootCurrent: 0002
    # Timeout: 1 seconds
    # BootOrder: 0000,0002,0003,0001
    # Boot0000* sles-secureboot
    # Boot0001* CD/DVD Rom
    # Boot0002* Hard Disk
    # Boot0003* sles-secureboot
    # MirroredPercentageAbove4G: 0.00
    # MirrorMemoryBelow4GB: false

    # 根据文档，* 表示 active，也就是说有可能没有*(代表inactive)
    # https://manpages.debian.org/testing/efibootmgr/efibootmgr.8.en.html
    grep -E '^Boot[0-9a-fA-F]{4}'
}

# trans.sh 有同名方法
grep_efi_index() {
    awk '{print $1}' | sed -e 's/Boot//' -e 's/\*//'
}

download_or_copy_file() {
    local source=$1
    local dist=$2

    mkdir -p "$(dirname $dist)"

    if [[ "$source" = http* ]]; then
        curl -Lo "$dist" "$source"
    else
        cp -f "$source" "$dist"
    fi
}

add_efi_entry_in_linux() {
    local source=$1

    info "Add efi entry in linux"

    install_pkg efibootmgr

    # 只取第一个
    # 因为不用关心是否为 efi 分区，只要是 fat/vfat 格式的分区即可添加到引导
    # 注意这里用了管道，管道只返回最后一条命令的状态，因此要自己判断是否为空
    efi_part=$(get_maybe_efi_dirs_in_linux | head -1 | grep .) || true
    if [ -z "$efi_part" ]; then
        error_and_exit "Can't find efi partition.
If you are running this script from a live / rescue system (GRML, Debian live, ...),
mount your EFI system partition to /efi first, for example:
  mkdir -p /efi && mount /dev/nvme0n1p1 /efi"
    fi
    dist_dir=$efi_part/EFI/reinstall
    basename=$(basename $source)
    download_or_copy_file "$source" "$dist_dir/$basename"

    # 原系统可能不是用 grub 引导，因此不一定有 grub-probe
    if false; then
        grub_probe="$(command -v grub-probe grub2-probe | head -1)"
        dev_part="$("$grub_probe" -t device "$dist_dir")"
    else
        install_pkg findmnt
        # arch findmnt 会得到
        # systemd-1
        # /dev/sda2
        dev_part=$(findmnt -T "$dist_dir" -no SOURCE | grep '^/dev/')
    fi

    set -- efibootmgr --create-only \
        --disk "/dev/$(get_disk_by_part $dev_part)" \
        --part "$(get_part_num_by_part $dev_part)" \
        --label "$(get_entry_name)" \
        --loader "\\EFI\\reinstall\\$basename"

    if ! res=$("$@"); then
        echo "Command: $*"
        echo "$res"
        error_and_exit "Could not add efi entry."
    fi

    id=$(echo "$res" | grep_efi_entry | tail -1 | grep_efi_index | grep .)
    efibootmgr --bootnext "$id"
}

get_grub_efi_filename() {
    case "$basearch" in
    x86_64) echo grubx64.efi ;;
    aarch64) echo grubaa64.efi ;;
    esac
}

install_grub_linux_efi() {
    info 'download grub efi'

    # fedora 39 的 efi 无法识别 opensuse tumbleweed 的 xfs
    efi_distro=fedora

    grub_efi=$(get_grub_efi_filename)

    # 不要用 download.opensuse.org 和 download.fedoraproject.org
    # 因为 ipv6 访问有时跳转到 ipv4 地址，造成 ipv6 only 机器无法下载
    # 日韩机器有时得到国内镜像源，但镜像源屏蔽了国外 IP 导致连不上
    # https://mirrors.bfsu.edu.cn/opensuse/ports/aarch64/tumbleweed/repo/oss/EFI/BOOT/grub.efi

    # fcix 经常 404
    # https://mirror.fcix.net/opensuse/tumbleweed/repo/oss/EFI/BOOT/bootx64.efi
    # https://mirror.fcix.net/opensuse/tumbleweed/appliances/openSUSE-Tumbleweed-Minimal-VM.x86_64-Cloud.qcow2

    # dl.fedoraproject.org 不支持 ipv6

    if [ "$efi_distro" = fedora ]; then
        # fedora 43 efi 在 vultr 无法引导 debain 9/10 netboot
        fedora_ver=$(get_latest_distro_releasever fedora)

        if is_in_china; then
            mirror=https://$cn_mirror/fedora
        else
            mirror=https://d2lzkl7pfhq30w.cloudfront.net/pub/fedora/linux
        fi

        curl -Lo $tmp/$grub_efi $mirror/releases/$fedora_ver/Everything/$basearch/os/EFI/BOOT/$grub_efi
    else
        if is_in_china; then
            mirror=https://$cn_mirror/opensuse
        else
            mirror=https://downloadcontentcdn.opensuse.org
        fi

        [ "$basearch" = x86_64 ] && ports='' || ports=/ports/$basearch

        curl -Lo $tmp/$grub_efi $mirror$ports/tumbleweed/repo/oss/EFI/BOOT/grub.efi
    fi

    add_efi_entry_in_linux $tmp/$grub_efi
}

download_and_extract_apk() {
    local alpine_ver=$1
    local package=$2
    local extract_dir=$3

    install_pkg tar xz
    is_in_china && mirror=http://$cn_mirror/alpine || mirror=https://dl-cdn.alpinelinux.org/alpine
    # 自定义镜像可能没有 alpine 源（如北大），回退南京
    if [ -n "$mirror_custom" ] && [ "$mirror" = "http://$cn_mirror/alpine" ] &&
        ! is_url_alive "$mirror/v$alpine_ver/main/$basearch/APKINDEX.tar.gz"; then
        warn false "镜像 $cn_mirror 未收录 alpine 源，改用南京镜像"
        mirror=http://mirror.nju.edu.cn/alpine
    fi
    # 从 APKINDEX 取文件名，不抓 HTML 目录列表：部分镜像（如 ustc）列表分页会漏包
    apk_file=$(curl -sL $mirror/v$alpine_ver/main/$basearch/APKINDEX.tar.gz |
        tar xzO APKINDEX |
        awk -F: -v p="$package" '$1=="P"{name=$2} $1=="V"{if(name==p){print name"-"$2".apk"; exit}}')
    [ -n "$apk_file" ] || error_and_exit "find no apks."
    mkdir -p "$extract_dir"

    # 屏蔽警告
    tar 2>&1 | grep -q BusyBox && tar_args= || tar_args=--warning=no-unknown-keyword
    curl -L "$mirror/v$alpine_ver/main/$basearch/$apk_file" | tar xz $tar_args -C "$extract_dir"
}

install_grub_win() {
    # 下载 grub
    info download grub

    # https://wuyou.net/forum.php?mod=viewthread&tid=449379&extra=page%3D1&page=2

    # 2.14
    # efi  正常
    # bios 报错 ld.gold bug https://lists.gnu.org/archive/html/grub-devel/2026-01/msg00041.html
    #      替换成 alpine/arch 的模块后，出现 ntfs 读取 out of range 错误

    # 2.12
    # efi  报错 __stack_chk_guard https://lists.gnu.org/archive/html/bug-grub/2024-01/msg00002.html
    #      替换成 alpine/arch 的模块后，正常
    # bios 正常

    # 2.06
    # 一切正常

    # 要使用的 grub 版本
    if is_efi; then
        local grub_ver=2.14
    else
        local grub_ver=2.12
    fi

    # grub 对应的 alpine 版本
    case "$grub_ver" in
    2.14) local alpine_ver=3.24 ;;
    2.12) local alpine_ver=3.23 ;;
    2.06) local alpine_ver=3.19 ;;
    esac

    # grub 架构名和对应的 alpine 包名
    if is_efi; then
        local alpine_grub_pkg=grub-efi
        case "$basearch" in
        x86_64) local grub_arch=x86_64-efi ;;
        aarch64) local grub_arch=arm64-efi ;;
        esac
    else
        local alpine_grub_pkg=grub-bios
        local grub_arch=i386-pc
    fi

    # 是否需要从 alpine 获取/替换 grub 模块
    # arm64-efi 要从 alpine 下载 grub 模块
    local need_download_grub_module_from_alpine=false
    if [ "$grub_arch" = arm64-efi ]; then
        need_download_grub_module_from_alpine=true
    fi

    # ftpmirror.gnu.org 是 geoip 重定向，不是 cdn
    # 有可能重定义到一个拉黑了部分 IP 的服务器

    # 换成 ftp.gnu.org?
    is_in_china && grub_url=https://mirror.nju.edu.cn/gnu/grub/grub-$grub_ver-for-windows.zip ||
        grub_url=https://mirrors.kernel.org/gnu/grub/grub-$grub_ver-for-windows.zip
    curl -Lo $tmp/grub.zip $grub_url
    # unzip -qo $tmp/grub.zip
    7z x $tmp/grub.zip -o$tmp -r -y -xr!i386-efi -xr!locale -xr!themes -bso0
    grub_dir=$tmp/grub-$grub_ver-for-windows
    grub=$grub_dir/grub

    # 下载/替换 grub 模块
    if $need_download_grub_module_from_alpine; then
        info 'download grub modules from alpine'
        download_and_extract_apk $alpine_ver $alpine_grub_pkg $tmp/grub-from-alpine
        cp -r $tmp/grub-from-alpine/usr/lib/grub/$grub_arch/ $grub_dir
    fi

    # 设置 grub 包含的模块
    # 原系统是 windows，因此不需要 ext2 lvm xfs btrfs 模块
    # vmlinuz/initramfs 不需要 grub 解压，因此不需要 lzopio xzio gzio zstd 模块
    grub_modules="normal minicmd serial ls echo test cat reboot halt linux chain search all_video configfile"
    grub_modules+=" scsi part_msdos part_gpt fat ntfs ntfscomp"
    if ! is_efi; then
        grub_modules+=" biosdisk linux16"
    fi

    # 设置 grub prefix 为c盘根目录
    # 运行 grub-probe 会改变cmd窗口字体
    local prefix
    prefix=$($grub-probe -t drive $c: | sed 's|.*PhysicalDrive|(hd|' | del_cr)/
    echo $prefix

    # 安装 grub
    if is_efi; then
        # efi
        info install grub for efi

        grub_efi=$(get_grub_efi_filename)
        $grub-mkimage -p $prefix -O $grub_arch -o "$(cygpath -w "$grub_dir/$grub_efi")" $grub_modules
        add_efi_entry_in_windows "$grub_dir/$grub_efi"
    else
        # bios
        info install grub for bios

        # bootmgr 加载 g2ldr 有大小限制
        # 超过大小会报错 0xc000007b
        # 解决方法1 g2ldr.mbr + g2ldr
        # 解决方法2 生成少于64K的 g2ldr + 动态模块
        if false; then
            # g2ldr.mbr
            # 部分国内机无法访问 ftp.cn.debian.org
            is_in_china && host=$cn_mirror || host=deb.debian.org
            curl -LO http://$host/debian/tools/win32-loader/oldstable/win32-loader.exe
            7z x win32-loader.exe 'g2ldr.mbr' -o$tmp/win32-loader -r -y -bso0
            find $tmp/win32-loader -name 'g2ldr.mbr' -exec cp {} /cygdrive/$c/ \;

            # g2ldr
            # 配置文件 c:\grub.cfg
            $grub-mkimage -p "$prefix" -O $grub_arch -o "$(cygpath -w $grub_dir/core.img)" $grub_modules
            cat $grub_dir/$grub_arch/lnxboot.img $grub_dir/core.img >/cygdrive/$c/g2ldr
        else
            # grub-install 无法设置 prefix
            # 配置文件 c:\grub\grub.cfg
            $grub-install $c \
                --target=$grub_arch \
                --boot-directory=$c: \
                --install-modules="$grub_modules" \
                --themes= \
                --fonts= \
                --no-bootsector

            cat $grub_dir/$grub_arch/lnxboot.img /cygdrive/$c/grub/$grub_arch/core.img >/cygdrive/$c/g2ldr
        fi

        # 添加引导
        # 脚本可能不是首次运行，所以先删除原来的
        id='{1c41f649-1637-52f1-aea8-f96bfebeecc8}'
        bcdedit /enum all | grep -a $id && bcdedit /delete $id
        bcdedit /create $id /d "$(get_entry_name)" /application bootsector
        bcdedit /set $id device partition=$c:
        bcdedit /set $id path \\g2ldr
        bcdedit /displayorder $id /addlast
        bcdedit /bootsequence $id /addfirst
    fi
}

get_root_of_mount_point_for_path() {
    local path="$1"

    if ! [ -e "$path" ]; then
        error_and_exit "Path not found: $path"
    fi

    df "$path" | tail -1 | awk '{print $6}' | grep .
}

find_local_bootloader_cfg() {
    search_files=$(
        case "$local_bootloader_type" in
        grub)
            echo /boot/grub/grub.cfg
            echo /boot/grub2/grub.cfg
            ;;
        limine)
            echo /boot/limine/limine.conf
            echo /boot/limine.conf
            echo /limine/limine.conf
            echo /limine.conf
            ;;
        extlinux)
            echo /boot/extlinux.conf
            ;;
        *)
            error_and_exit "Unsupported bootloader type: $local_bootloader_type"
            ;;
        esac
    )

    local found_files

    local file
    for file in $search_files; do
        if [ -f "$file" ]; then
            # 有的机器 /boot/grub /boot/grub2 是另一个的链接
            file=$(readlink -f "$file")
            if [ -z "$found_files" ]; then
                found_files="$file"
            else
                found_files+=$'\n'"$file"
            fi
        fi
    done

    found_files=$(echo "$found_files" | sort -u)

    # found_files 为空时 grep -c . 返回值不为 0
    # 因此要加上 || true
    count=$(grep -c . <<<"$found_files" || true)

    if [ "$count" -eq 1 ]; then
        echo "$found_files"
    else
        error_and_exit "Find $count config files for bootloader $local_bootloader_type"
    fi
}

# 空格、&、用户输入的网址要加引号，否则 grub 无法正确识别
is_need_quote() {
    [[ "$1" = *' '* ]] || [[ "$1" = *'&'* ]] || [[ "$1" = http* ]]
}

# 转换 finalos_a=1 为 finalos.a=1 ，排除 finalos_mirrorlist
build_finalos_cmdline() {
    if vars=$(compgen -v finalos_); then
        for key in $vars; do
            value=${!key}
            key=${key#finalos_}
            if [ -n "$value" ] && [ $key != "mirrorlist" ]; then
                is_need_quote "$value" &&
                    finalos_cmdline+=" finalos_$key='$value'" ||
                    finalos_cmdline+=" finalos_$key=$value"
            fi
        done
    fi
}

build_extra_cmdline() {
    # 使用 extra_xxx=yyy 而不是 extra.xxx=yyy
    # 因为 debian installer /lib/debian-installer-startup.d/S02module-params
    # 会将 extra.xxx=yyy 写入新系统的 /etc/modprobe.d/local.conf
    # https://answers.launchpad.net/ubuntu/+question/249456
    # https://salsa.debian.org/installer-team/rootskel/-/blob/master/src/lib/debian-installer-startup.d/S02module-params?ref_type=heads
    for key in confhome hold force_boot_mode force_cn cloud_image no_cloud_kernel main_disk \
        force_old_windows_setup no_auto_drivers no_lockout_threshold \
        keep_netconf \
        elts deb_mirror \
        username ssh_port rdp_port web_port web_path allow_ping hostname dns; do
        value=${!key}
        if [ -n "$value" ]; then
            is_need_quote "$value" &&
                extra_cmdline+=" extra_$key='$value'" ||
                extra_cmdline+=" extra_$key=$value"
        fi
    done

    # 仅用户指定 --mirror 时才传递，默认行为不变
    if [ -n "$mirror_custom" ]; then
        extra_cmdline+=" extra_cn_mirror=$cn_mirror"
    fi

    # 指定最终安装系统的 mirrorlist，链接有&，在grub中是特殊字符，所以要加引号
    if [ -n "$finalos_mirrorlist" ]; then
        extra_cmdline+=" extra_mirrorlist='$finalos_mirrorlist'"
    elif [ -n "$nextos_mirrorlist" ]; then
        extra_cmdline+=" extra_mirrorlist='$nextos_mirrorlist'"
    fi

    # cloudcone 特殊处理
    if is_grub_dir_linked; then
        finalos_cmdline+=" extra_link_grub_dir=1"
    fi
}

echo_tmp_ttys() {
    if false; then
        curl -L $confhome/ttys.sh | sh -s "console="
    else
        case "$basearch" in
        x86_64) echo "console=ttyS0,115200n8 console=tty0" ;;
        aarch64) echo "console=ttyS0,115200n8 console=ttyAMA0,115200n8 console=tty0" ;;
        esac
    fi
}

get_entry_name() {
    printf 'reinstall ('
    printf '%s' "$distro"
    [ -n "$releasever" ] && printf ' %s' "$releasever"
    [ "$distro" = alpine ] && [ "$hold" = 1 ] && printf ' Live OS'
    printf ')'
}

# shellcheck disable=SC2154
build_nextos_cmdline() {
    if [ $nextos_distro = alpine ]; then
        nextos_cmdline="alpine_repo=$nextos_repo modloop=$nextos_modloop"
    elif [ $nextos_distro = talos ]; then
        # https://docs.siderolabs.com/talos/v1.14/platform-specific-installations/bare-metal-platforms/pxe
        nextos_cmdline=$(build_ip_cmdline)
        nextos_cmdline+=" talos.platform=metal"
        nextos_cmdline+=" slab_nomerge"
        nextos_cmdline+=" pti=on"
    elif is_distro_like_debian $nextos_distro; then
        # 我们直接强制 di 优先显示到 串口，因此不需要设置分辨率
        # 设置分辨率为800*600，防止分辨率过高 ssh screen attach 后无法全部显示
        # iso 默认有 vga=788
        # 如果要设置位数: video=800x600-16
        nextos_cmdline="lowmem/low=1 auto=true priority=critical"
        # nextos_cmdline+=" vga=788 video=800x600"
        nextos_cmdline+=" url=$nextos_ks"
        nextos_cmdline+=" mirror/http/hostname=${nextos_udeb_mirror%/*}"
        nextos_cmdline+=" mirror/http/directory=/${nextos_udeb_mirror##*/}"
        nextos_cmdline+=" base-installer/kernel/image=$nextos_kernel"
        # security 源也使用国内镜像
        if [ "$nextos_distro" = debian ] && is_in_china; then
            nextos_cmdline+=" apt-setup/security_host=$cn_mirror"
        fi
        # elts 的 debian 不能用 security 源，否则安装过程会提示无法访问
        if [ "$nextos_distro" = debian ] && is_debian_elts; then
            nextos_cmdline+=" apt-setup/services-select="
        fi
        # kali 安装好后网卡是 eth0 这种格式，但安装时不是
        if [ "$nextos_distro" = kali ]; then
            nextos_cmdline+=" net.ifnames=0"
            nextos_cmdline+=" simple-cdd/profiles=kali"
        fi
    elif is_distro_like_redhat $nextos_distro; then
        # redhat
        nextos_cmdline="root=live:$nextos_squashfs inst.ks=$nextos_ks"
    fi

    if is_distro_like_debian $nextos_distro; then
        if [ "$basearch" = "x86_64" ]; then
            :
        else
            # debian arm 在没有ttyAMA0的机器上（aws t4g），最少要设置一个tty才能启动
            # 只设置tty0也行
            nextos_cmdline+=" $(echo_tmp_ttys)"
        fi
    else
        nextos_cmdline+=" $(echo_tmp_ttys)"
    fi
    # nextos_cmdline+=" mem=256M"
    # nextos_cmdline+=" lowmem=+1"
}

build_cmdline() {
    # nextos
    build_nextos_cmdline

    # finalos
    # trans 需要 finalos_distro 识别是安装 alpine 还是其他系统
    if [ "$distro" = alpine ]; then
        finalos_distro=alpine
    fi
    if [ -n "$finalos_distro" ]; then
        build_finalos_cmdline
    fi

    # extra
    if ! [ "$distro" = talos ]; then
        build_extra_cmdline
    fi

    cmdline="$nextos_cmdline $finalos_cmdline $extra_cmdline"
}

# 脚本可能多次运行，先清理之前的残留
mkdir_clear() {
    local dir=$1

    if [ -z "$dir" ] || [ "$dir" = / ]; then
        return
    fi

    # 再次运行时，有可能 mount 了 btrfs root，因此先要 umount_all
    # 但目前不需要 mount ，因此用不到
    # umount_all "$dir"
    rm -rf "$dir"
    mkdir -p "$dir"
}

mod_inittab_for_screen() {
    # 如果串口不可写
    # true >/dev/ttyS0 正常
    # echo >/dev/ttyS0 报 IO 错误

    # /etc/inittab
    # 主 tty 条目由 /usr/sbin/reopen-console 写入
    # ttyAMA0::respawn:/sbin/debian-installer

    # 我们补充其它 tty 条目，让他们显示 screen 会话
    # tty1::respawn:screen -x root/ -p 1

    # 这里用 tty1
    # 因为直接用 netinst.iso 启动，/etc/inittab 自动创建的是 tty1 而不是 tty0
    for tty in tty1 ttyS0 ttyAMA0; do
        # 防止同时存在 tty0 tty1
        if { [ "$tty" = tty0 ] || [ "$tty" = tty1 ]; } && grep -q "^tty[01]:" /etc/inittab; then
            continue
        fi
        # debian 9-11 没有 stty
        if ! grep -q "^$tty:" /etc/inittab &&
            [ -c "/dev/$tty" ] &&
            { stty -g -F "/dev/$tty" >/dev/null || echo >"/dev/$tty"; } 2>/dev/null; then
            echo "$tty::respawn:screen -x root/ -p 1" >>/etc/inittab
        fi
    done
}

# 通过优先使用串口，强制 di 使用小分辨率
# 防止 tty0 分辨率过大，内容同步到 ttyS0/ttyAMA0 后显示异常/乱码
force_serial_if_exists() {
    # 低版本环境没有 awk，改用 cut

    # 优先使用有 C 标识的 tty
    c_tty=$(cat /proc/consoles | grep -F '(EC' | cut -d' ' -f1)
    if ! { [ "$c_tty" = ttyAMA0 ] || [ "$c_tty" = ttyS0 ]; }; then
        # 如果不是串口，则忽略
        c_tty=
    fi

    for tty in $c_tty ttyAMA0 ttyS0; do
        # shellcheck disable=SC2034
        if [ -c "/dev/$tty" ] &&
            { stty -g -F "/dev/$tty" >/dev/null || echo >"/dev/$tty"; } 2>/dev/null; then
            consoles=$tty
            preferred=$tty
            break
        fi
    done
}

mod_initrd_debian_kali() {
    # hack 1
    # 允许设置 ipv4 onlink 网关
    sed -Ei 's,&&( onlink=),||\1,' etc/udhcpc/default.script

    # hack 2
    # 强制使用 screen
    # shellcheck disable=SC1003,SC2016
    {
        echo 'if false && : \' | insert_into_file lib/debian-installer.d/S70menu before 'if [ -x "$bterm" ]' -F
        echo 'if true  || : \' | insert_into_file lib/debian-installer.d/S70menu before 'if [ -x "$screen_bin" -a' -F
    }
    # debian 9 不在 reopen-console 处理 inittab
    # 暂时不管
    # shellcheck disable=SC2016
    if ! { [ "$distro" = debian ] && [ "$releasever" -le 9 ]; }; then
        get_function_content mod_inittab_for_screen | insert_into_file sbin/reopen-console before 'kill -HUP 1' -F

        # 如果主 tty 是 tty0，S40term-linux 会开启 utf-8，通过 screen 显示在甲骨文云控制台时会出现乱码
        # 如果主 tty 是 ttyS0 ，S40term-linux 不会开启 utf-8
        # https://salsa.debian.org/installer-team/rootskel/-/blob/master/src/usr/lib/debian-installer.d/S40term-linux?ref_type=heads

        # 可用以下方法强制 di 显示在 ttyS0，但 /proc/consoles 还是 tty0，S40term-linux 还是会打开 utf-8
        # 因此还要设置 S40term-linux 或者通过 cmdline 强制 console=ttyS0
        get_function_content force_serial_if_exists | insert_into_file sbin/reopen-console before 'if [ $PRESEEDING = 1 ]; then' -F

        # 在甲骨文 arm 上设置 console=tty0 console=ttyAMA0 console=ttyS0
        # 预期 ttyS0 不存在，会把倒数第二个 tty设为主 tty，但实际上主 tty 是 tty0
        # cat /proc/consoles 可查看哪个是主 tty，有 C 标识的就是主 tty

        # 因此在这里强制 S40term-linux 不使用 utf-8
        # shellcheck disable=SC1003
        echo 'if false && : \' | insert_into_file lib/debian-installer.d/S40term-linux before 'if [ -d /usr/lib/locale/C.UTF-8 ]; then' -F
    fi

    # hack 3
    # 修改 /var/lib/dpkg/info/netcfg.postinst 运行我们的脚本
    netcfg() {
        #!/bin/sh
        # shellcheck source=/dev/null
        . /usr/share/debconf/confmodule
        db_progress START 0 5 debian-installer/netcfg/title

        : get_ip_conf_cmd

        # 运行 trans.sh，保存配置
        db_progress INFO base-installer/progress/netcfg
        # 添加 || exit ，可以在 debian installer 不兼容 /trans.sh 语法时强制报错
        # exit 不带参数，返回值为 || 前面命令的返回值
        sh /trans.sh || exit
        db_progress STEP 1
        db_progress STOP
    }

    postinst=var/lib/dpkg/info/netcfg.postinst
    get_function_content netcfg >$postinst
    get_ip_conf_cmd | insert_into_file $postinst after ": get_ip_conf_cmd"

    # cat $postinst

    # hack 4
    # 修改 udeb 依赖

    # 直接覆盖 net-retriever，方便调试
    # curl -Lo /usr/lib/debian-installer/retriever/net-retriever $confhome/net-retriever

    change_priority() {
        while IFS= read -r line; do
            if [[ "$line" = Package:* ]]; then
                package=$(echo "$line" | cut -d' ' -f2-)

            elif [[ "$line" = Priority:* ]]; then
                # shellcheck disable=SC2154
                if [ "$line" = "Priority: standard" ]; then
                    for p in $disabled_list; do
                        if [ "$package" = "$p" ]; then
                            line="Priority: optional"
                            break
                        fi
                    done
                elif [[ "$package" = ata-modules* ]]; then
                    # 改成强制安装
                    # 因为是 pata-modules sata-modules scsi-modules 的依赖
                    # 但我们没安装它们，也就不会自动安装 ata-modules
                    line="Priority: standard"
                fi
            fi
            echo "$line"
        done
    }

    # shellcheck disable=SC2012
    kver=$(ls -d lib/modules/* | awk -F/ '{print $NF}')

    net_retriever=usr/lib/debian-installer/retriever/net-retriever
    # shellcheck disable=SC2016
    sed -i 's,>> "$1",| change_priority >> "$1",' $net_retriever
    insert_into_file $net_retriever after '#!/bin/sh' <<EOF
disabled_list="
depthcharge-tools-installer
kickseed-common
nobootloader
partman-btrfs
partman-cros
partman-iscsi
partman-jfs
partman-md
partman-xfs
rescue-check
wpasupplicant-udeb
lilo-installer
systemd-boot-installer
nic-modules-$kver-di
nic-pcmcia-modules-$kver-di
nic-usb-modules-$kver-di
nic-wireless-modules-$kver-di
nic-shared-modules-$kver-di
pcmcia-modules-$kver-di
pcmcia-storage-modules-$kver-di
cdrom-core-modules-$kver-di
firewire-core-modules-$kver-di
usb-storage-modules-$kver-di
isofs-modules-$kver-di
jfs-modules-$kver-di
xfs-modules-$kver-di
loop-modules-$kver-di
pata-modules-$kver-di
sata-modules-$kver-di
scsi-modules-$kver-di
"

$(get_function change_priority)
EOF

    # https://github.com/linuxhw/LsPCI?tab=readme-ov-file#storageata-pci
    # https://debian.pkgs.org/12/debian-main-amd64/linux-image-6.1.0-18-cloud-amd64_6.1.76-1_amd64.deb.html
    # https://deb.debian.org/debian/pool/main/l/linux-signed-amd64/
    # https://deb.debian.org/debian/dists/bookworm/main/debian-installer/binary-all/Packages.xz
    # https://deb.debian.org/debian/dists/bookworm/main/debian-installer/binary-amd64/Packages.xz
    # 以下是 debian-installer 有的驱动，这些驱动云内核不一定都有，(+)表示云内核有
    # scsi-core-modules 默认安装（不用修改），是 ata-modules 的依赖
    #                   包含 sd_mod.ko(+) scsi_mod.ko(+) scsi_transport_fc.ko(+) scsi_transport_sas.ko(+) scsi_transport_spi.ko(+)
    # ata-modules       默认可选（改成必装），是下方模块的依赖。只有 ata_generic.ko(+) 和 libata.ko(+) 两个驱动

    # pata-modules      默认安装（改成可选），里面的驱动都是 pata_ 开头，但只有 pata_legacy.ko(+) 在云内核中
    # sata-modules      默认安装（改成可选），里面的驱动大部分是 sata_ 开头的，其他重要的还有 ahci.ko libahci.ko ata_piix.ko(+)
    #                   云内核没有 sata 模块，也没有内嵌，有一个 CONFIG_SATA_HOST=y，libata-$(CONFIG_SATA_HOST) += libata-sata.o
    # scsi-modules      默认安装（改成可选），包含 nvme.ko(+) 和各种虚拟化驱动(+)

    download_and_extract_deb() {
        local type=$1
        local package=$2
        local extract_dir=$3

        # shellcheck disable=SC2154
        case "$type" in
        deb)
            local mirror=$nextos_deb_mirror
            local url=http://$mirror/dists/$nextos_codename/main/binary-$basearch_alt/Packages.gz
            ;;
        udeb)
            local mirror=$nextos_udeb_mirror
            local url=http://$mirror/dists/$nextos_codename/main/debian-installer/binary-$basearch_alt/Packages.gz
            ;;
        esac

        # 获取 deb/udeb 列表
        deb_list=$tmp/${type}_list
        if ! [ -f $deb_list ]; then
            curl -L "$url" | zcat | grep 'Filename:' | awk '{print $2}' >$deb_list
        fi

        # 下载 deb/udeb
        deb_path=$(grep -F "/${package}_" "$deb_list")
        curl -Lo $tmp/tmp.deb http://$mirror/"$deb_path"

        if false; then
            # 使用 dpkg
            # cygwin 没有 dpkg
            install_pkg dpkg
            dpkg -x $tmp/tmp.deb $extract_dir
        else
            # 使用 ar tar xz
            # cygwin 需安装 binutils
            # centos7 ar 不支持 --output
            install_pkg ar tar xz
            (cd $tmp && ar x $tmp/tmp.deb)
            tar xf $tmp/data.tar.xz -C $extract_dir
        fi
    }

    cp_debian_kali_driver() {
        # debian 13 的 linux-image.deb 有 /usr/lib 没有 /lib
        # debian 13 的 scsi-modules.udeb 没有 /usr/lib 有 /lib
        local src_drivers_dir=$1/lib/modules/$kver/kernel/drivers
        if ! [ -d "$src_drivers_dir" ]; then
            local src_drivers_dir=$1/usr/lib/modules/$kver/kernel/drivers
        fi
        local extra_drivers=$2
        # 各个版本的 debian/kali installer initrd 都有 /lib
        local dst_drivers_dir=$initrd_dir/lib/modules/$kver/kernel/drivers

        (
            cd $src_drivers_dir
            for driver in $extra_drivers; do
                # debian 模块没有压缩
                # kali 模块有压缩
                # 因此要有 *
                if ! find $dst_drivers_dir -name "$driver.ko*" | grep -q .; then
                    echo "adding driver: $driver"
                    file=$(find . -name "$driver.ko*" | grep .)
                    cp -fv --parents "$file" "$dst_drivers_dir"
                fi
            done
        )
    }

    # 不用在 windows 判断是哪种硬盘控制器，因为 256M 运行 windows 只可能是 xp，而脚本本来就不支持 xp
    # 在 debian installer 中判断能否用云内核
    create_can_use_cloud_kernel_sh can_use_cloud_kernel.sh

    # 下载 fix-eth-name 脚本
    curl -LO "$confhome/fix-eth-name.sh"
    curl -LO "$confhome/fix-eth-name.service"

    # 有段时间 kali initrd 删除了原版 wget
    # 但 initrd 的 busybox wget 又不支持 https
    # 因此改成在这里下载
    curl -LO "$confhome/get-xda.sh"
    curl -LO "$confhome/ttys.sh"
    if [ -n "$frpc_config" ]; then
        curl -LO "$confhome/get-frpc-url.sh"
        curl -LO "$confhome/frpc.service"
    fi

    # 可以节省一点内存？
    echo 'export DEBCONF_DROP_TRANSLATIONS=1' |
        insert_into_file lib/debian-installer/menu before 'exec debconf'

    # 还原 kali netinst.iso 的 simple-cdd 机制
    # 主要用于调用 kali.postinst 设置 zsh 为默认 shell
    # 但 mini.iso 又没有这种机制
    # https://gitlab.com/kalilinux/build-scripts/kali-installer/-/raw/main/simple-cdd/profiles/kali.postinst?ref_type=heads
    # https://salsa.debian.org/debian/simple-cdd/-/blob/master/debian/14simple-cdd?ref_type=heads
    # https://http.kali.org/pool/main/s/simple-cdd/simple-cdd-profiles_0.6.9_all.udeb
    if [ "$distro" = kali ]; then
        # 但我们没有使用 iso，因此没有 kali.postinst，需要另外下载
        mkdir -p cdrom/simple-cdd
        curl -Lo cdrom/simple-cdd/kali.postinst https://gitlab.com/kalilinux/build-scripts/kali-installer/-/raw/main/simple-cdd/profiles/kali.postinst?ref_type=heads
        chmod a+x cdrom/simple-cdd/kali.postinst

        # kali simple-cdd 阶段将 apt 源改成 deb822 格式
        # 但是写死了 http://http.kali.org/kali/ 和 kali-rolling
        # 因此在这里改回去
        # https://gitlab.com/kalilinux/build-scripts/kali-installer/-/raw/main/simple-cdd/profiles/kali.postinst?ref_type=heads
        sed -E -i \
            -e "s|^URIs: http://http.kali.org/kali/$|URIs: http://$nextos_deb_mirror/|" \
            -e "s|^Suites: kali-rolling$|Suites: $nextos_codename|" \
            cdrom/simple-cdd/kali.postinst
    fi

    # 安装 kali-last-snapshot 时
    # 要将以下几处的 kali-rolling 替换为 kali-last-snapshot
    # 注意系统安装后 /etc/apt/sources.list.d/kali.sources 依然是 kali-rolling
    # kali-linux-202x.x-installer-netinst-amd64.iso 安装后也是 kali-rolling
    # 而微软商店的 kali 的 kali.sources 是 kali-last-snapshot
    if [ "$distro" = kali ] && [ "$releasever" = last-snapshot ]; then
        sed -i "s/kali-rolling/kali-last-snapshot/" \
            preseed.cfg \
            etc/default-release \
            etc/udebs-source
    fi

    if [ "$distro" = debian ] && is_debian_elts; then
        curl -Lo usr/share/keyrings/debian-archive-keyring.gpg https://deb.freexian.com/extended-lts/archive-key.gpg
    fi

    # 提前下载 sshd
    # 以便在配置下载源之前就可以启动 sshd
    mkdir_clear $tmp/sshd
    download_and_extract_deb udeb openssh-server-udeb $tmp/sshd
    cp -r $tmp/sshd/* .

    # 提前下载 fdisk
    # 因为 fdisk-udeb 包含 fdisk 和 sfdisk，提前下载可减少占用
    mkdir_clear $tmp/fdisk
    download_and_extract_deb udeb fdisk-udeb $tmp/fdisk
    cp -f $tmp/fdisk/usr/sbin/fdisk usr/sbin/

    # 下载 websocketd
    # debian 11+ 才有 websocketd
    if [ "$distro" = kali ] ||
        { [ "$distro" = debian ] && [ "$releasever" -ge 11 ]; }; then
        mkdir_clear $tmp/websocketd
        download_and_extract_deb deb websocketd $tmp/websocketd
        cp -f $tmp/websocketd/usr/bin/websocketd usr/bin/
    fi

    # 提前下载 pci-hyperv
    # udeb 没有这个模块 curl https://deb.debian.org/debian/dists/stable/main/Contents-udeb-amd64.gz | zcat | grep pci-hyperv
    # 缺少这个模块 azure 会找不到 nvme 硬盘
    # kali 的 pci-hyperv/pci-hyperv-intf 已嵌入到内核，不需要下载

    # 用到 pci-hyperv 才需要下载，因为
    # 1. azure 普通网卡、scsi 硬盘不需要这个模块
    # 2. 没有这个模块会缺少加速网卡，但还有 hyperv 合成网卡，可以正常上网
    if { is_in_windows && wmic PATH Win32_PnPEntity where "DeviceID like 'VMBUS\\\\{44C4F61D-4444-4400-9D52-802E27EDE19F}\\\\%'" | grep -q . ||
        [ -d /sys/module/pci_hyperv ]; } &&
        # 可能在 host 或 controller 文件夹
        ! ls lib/modules/$kver/kernel/drivers/pci/*/pci-hyperv.ko* >/dev/null 2>&1 &&
        ! grep -Fq /pci-hyperv.ko lib/modules/$kver/modules.builtin; then
        mkdir_clear $tmp/linux-image-$kver
        download_and_extract_deb deb linux-image-$kver $tmp/linux-image-$kver
        cp_debian_kali_driver $tmp/linux-image-$kver pci-hyperv
    fi

    # >256M 或者当前系统是 windows
    if [ $ram_size -gt 256 ] || is_in_windows; then
        sed -i '/^pata-modules/d' $net_retriever
        sed -i '/^sata-modules/d' $net_retriever
        sed -i '/^scsi-modules/d' $net_retriever
    else
        # <=256M 极限优化
        find_main_disk
        extra_drivers=
        for driver in $(get_disk_drivers $xda); do
            echo "using driver: $driver"
            case $driver in
            nvme)
                extra_drivers+=" nvme nvme-core"
                # debian 13+ / kali 有 nvme-auth 模块
                # 添加后才能识别 nvme 硬盘
                if grep -q nvme-auth lib/modules/$kver/modules.order; then
                    extra_drivers+=" nvme-auth"
                fi
                ;;
            # xen 的横杠特别不同
            xen_blkfront) extra_drivers+=" xen-blkfront" ;;
            xen_scsifront) extra_drivers+=" xen-scsifront" ;;
            virtio_blk | virtio_scsi | hv_storvsc | vmw_pvscsi) extra_drivers+=" $driver" ;;
            pata_legacy) sed -i '/^pata-modules/d' $net_retriever ;; # 属于 pata-modules
            ata_piix) sed -i '/^sata-modules/d' $net_retriever ;;    # 属于 sata-modules
            ata_generic) ;;                                          # 属于 ata-modules，不用处理，因为我们设置强制安装了 ata-modules
            esac
        done

        # extra drivers
        # xen 还需要以下两个？
        # kernel/drivers/xen/xen-scsiback.ko
        # kernel/drivers/block/xen-blkback/xen-blkback.ko
        # udeb 没有这个模块 curl https://deb.debian.org/debian/dists/stable/main/Contents-udeb-amd64.gz | zcat | grep xen
        if [ -n "$extra_drivers" ]; then
            mkdir_clear $tmp/scsi
            download_and_extract_deb udeb scsi-modules-$kver-di $tmp/scsi
            cp_debian_kali_driver $tmp/scsi "$extra_drivers"
        fi
    fi

    # amd64)
    #   level1=737 # MT=754108, qemu: -m 780
    #   level2=424 # MT=433340, qemu: -m 460
    #   min=316    # MT=322748, qemu: -m 350

    # 将 use_level 2 9 修改为 use_level 1
    # x86 use_level 2 会出现 No root file system is defined.
    # arm 即使 use_level 1 也会出现 No root file system is defined.
    sed -i 's/use_level=[29]/use_level=1/' lib/debian-installer-startup.d/S15lowmem

    # hack 3
    # 修改 trans.sh
    # 1. 直接调用 create_ifupdown_config
    # shellcheck disable=SC2154
    insert_into_file $initrd_dir/trans.sh after '^: main' <<EOF
        distro=$nextos_distro
        releasever=$nextos_releasever
        create_ifupdown_config /etc/network/interfaces
        exit
EOF
    # 2. 删除 debian busybox 无法识别的语法
    # 3. 删除 apk 语句
    # 4. debian 11/12 initrd 无法识别 > >
    # 5. debian 11/12 initrd 无法识别 < < ，注意可能分两行写
    # 6. debian 11 initrd 无法识别 set -E
    # 7. debian 11 initrd 无法识别 trap ERR
    # 8. debian 9 initrd 无法识别 ${string//find/replace}
    # 9. debian 12 initrd 无法识别 . <(
    # 删除或注释，可能会导致空方法而报错，因此改为替换成'\n: #'
    replace='\n: #'
    sed -Ei \
        -e "s/> >/$replace/" \
        -e "s/< </$replace/" \
        -e "s/\. <\(/$replace/" \
        -e "s/< \\\\/$replace/" \
        -e "s/ <\(/$replace/" \
        -e "s/^[[:space:]]*apk[[:space:]]/$replace/" \
        -e "s/^[[:space:]]*trap[[:space:]]/$replace/" \
        -e "s/\\$\{.*\/\/.*\/.*\}/$replace/" \
        -e "/^[[:space:]]*set[[:space:]]/s/E//" \
        $initrd_dir/trans.sh

    # ubuntu 22.04 不支持这种语法，bash -n 会报错
    # 因此不验证 trans.sh 的语法
    # a=$(
    #     case 1 in
    #     1)
    #         case 1 in
    #         1) echo ;;
    #         2) echo ;;
    #         esac
    #         ;;
    #     2)
    #         case 1 in
    #         1) echo ;;
    #         2) echo ;;
    #         esac
    #         ;;
    #     esac
    # )

    # 测试魔改后的 trans.sh 有没有语法问题
    # bash -n $initrd_dir/trans.sh
}

get_disk_drivers() {
    get_drivers "/sys/block/$1"
}

get_net_drivers() {
    get_drivers "/sys/class/net/$1"
}

# 不用在 windows 判断是哪种硬盘/网络驱动，因为 256M 运行 windows 只可能是 xp，而脚本本来就不支持 xp
# 而且安装过程也有二次判断
# trans.sh 有同名方法
get_drivers() {
    # 有以下结果组合出现
    # sd_mod
    # virtio_blk
    # virtio_scsi
    # virtio_pci
    # pcieport
    # xen_blkfront
    # ahci
    # nvme
    # pci_hyperv
    # mptspi
    # mptsas
    # vmw_pvscsi
    (
        cd "$(readlink -f $1)"
        while ! [ "$(pwd)" = / ]; do
            if [ -d driver ]; then
                if [ -d driver/module ]; then
                    # 显示全名，例如 xen_blkfront sd_mod
                    # 但 ahci 没有这个文件，所以 else 不能省略
                    basename "$(readlink -f driver/module)"
                else
                    # 不显示全名，例如 vbd sd
                    basename "$(readlink -f driver)"
                fi
            fi
            cd ..
        done
    )
}

exit_if_cant_use_cloud_kernel() {
    find_main_disk
    collect_netconf

    # shellcheck disable=SC2154
    if ! can_use_cloud_kernel "$xda" $ipv4_ethx $ipv6_ethx; then
        error_and_exit "Can't use cloud kernel. And not enough RAM to run normal kernel."
    fi
}

can_use_cloud_kernel() {
    # initrd 下也要使用，不要用 <<<

    if [ "$distro" = opensuse ]; then
        # kernel-default-base 缺少 ena gve mlx mana 驱动
        cloud_eth_modules='virtio_net|xen_netfront|hv_netvsc|vmxnet3|e100|e1000|e1000e|8139cp|8139too'
        cloud_blk_modules='ata_generic|ata_piix|ahci|nvme|virtio_blk|virtio_scsi|xen_blkfront|xen_scsifront|hv_storvsc|vmw_pvscsi'
    else
        # debian kali
        cloud_eth_modules='ena|gve|mana|virtio_net|xen_netfront|hv_netvsc|vmxnet3|mlx4_en|mlx4_core|mlx5_core|ixgbevf'
        cloud_blk_modules='ata_generic|ata_piix|pata_legacy|nvme|virtio_blk|virtio_scsi|xen_blkfront|xen_scsifront|hv_storvsc|vmw_pvscsi'
        if { [ "$distro" = debian ] && [ "$releasever" -ge 13 ]; } || [ "$distro" = kali ]; then
            cloud_blk_modules="$cloud_blk_modules|ahci"
        fi
    fi

    # disk
    drivers="$(get_disk_drivers $1)"
    shift
    for driver in $drivers; do
        echo "using disk driver: $driver"
    done
    echo "$drivers" | grep -Ewq "$cloud_blk_modules" || return 1

    # net
    # v4 v6 eth 相同，只检查一次
    if [ "$1" = "$2" ]; then
        shift
    fi
    while [ $# -gt 0 ]; do
        drivers="$(get_net_drivers $1)"
        shift
        for driver in $drivers; do
            echo "using net driver: $driver"
        done
        echo "$drivers" | grep -Ewq "$cloud_eth_modules" || return 1
    done
}

create_can_use_cloud_kernel_sh() {
    cat <<EOF >$1
        $(get_function get_drivers)
        $(get_function get_net_drivers)
        $(get_function get_disk_drivers)
        $(get_function can_use_cloud_kernel)

        distro="$distro"
        releasever="$releasever"
        can_use_cloud_kernel "\$@"
EOF
}

# shellcheck disable=SC2155
build_ip_cmdline() {
    collect_netconf >&2

    if is_in_china; then
        local ipv4_dns1='223.5.5.5'
        local ipv4_dns2='119.29.29.29'
        local ipv6_dns1='2400:3200::1'
        local ipv6_dns2='2402:4e00::'
    else
        local ipv4_dns1='1.1.1.1'
        local ipv4_dns2='8.8.8.8'
        local ipv6_dns1='2606:4700:4700::1111'
        local ipv6_dns2='2001:4860:4860::8888'
    fi

    # 用户指定 DNS
    # 只覆盖用户提供的地址族，避免 IPv4-only 时把 IPv6 默认值清空
    if [ -n "$dns" ]; then
        local dns_v4 dns_v6
        dns_v4=$(for s in $dns; do case "$s" in *:*) ;; *) echo "$s";; esac; done)
        dns_v6=$(for s in $dns; do case "$s" in *:*) echo "$s";; esac; done)
        if [ -n "$dns_v4" ]; then
            ipv4_dns1=$(echo "$dns_v4" | sed -n 1p)
            ipv4_dns2=$(echo "$dns_v4" | sed -n 2p)
        fi
        if [ -n "$dns_v6" ]; then
            ipv6_dns1=$(echo "$dns_v6" | sed -n 1p)
            ipv6_dns2=$(echo "$dns_v6" | sed -n 2p)
        fi
    fi

    # https://docs.siderolabs.com/talos/v1.14/reference/kernel#ip
    # https://www.kernel.org/doc/Documentation/filesystems/nfs/nfsroot.txt
    # 不从 /etc/resolv.conf 获取 DNS，因为它们可能指向 127.0.0.53，例如 networkd

    # ip=<client-ip>:<server-ip>:<gw-ip>:<netmask>:<hostname>:<device>:<autoconf>:<dns0-ip>:<dns1-ip>:<ntp0-ip>
    local ip_cmdline=
    if is_found_ipv4_netconf; then
        local client_ip=$(echo "$ipv4_addr" | cut -d/ -f1)
        local netmask=$(echo "$ipv4_addr" | cut -d/ -f2)
        local device=enx$(echo $ipv4_mac | tr -d ':')
        ip_cmdline+="ip=$client_ip::$ipv4_gateway:$netmask::$device::$ipv4_dns1:$ipv4_dns2:"
    fi
    if is_found_ipv6_netconf; then
        if [ -n "$ip_cmdline" ]; then
            ip_cmdline+=" "
        fi
        local client_ip=$(echo "$ipv6_addr" | cut -d/ -f1)
        local netmask=$(echo "$ipv6_addr" | cut -d/ -f2)
        local device=enx$(echo $ipv6_mac | tr -d ':')
        ip_cmdline+="ip=[$client_ip]::[$ipv6_gateway]:$netmask::$device::[$ipv6_dns1]:[$ipv6_dns2]:"
    fi
    echo "$ip_cmdline"
}

get_ip_conf_cmd() {
    collect_netconf >&2
    is_in_china && is_in_china=true || is_in_china=false

    sh=/initrd-network.sh
    if is_found_ipv4_netconf && is_found_ipv6_netconf && [ "$ipv4_mac" = "$ipv6_mac" ]; then
        echo "'$sh' '$ipv4_mac' '$ipv4_addr' '$ipv4_gateway' '$ipv6_addr' '$ipv6_gateway' '$is_in_china' '$ipv6_extra_addrs' '$dns'"
    else
        if is_found_ipv4_netconf; then
            echo "'$sh' '$ipv4_mac' '$ipv4_addr' '$ipv4_gateway' '' '' '$is_in_china' '' '$dns'"
        fi
        if is_found_ipv6_netconf; then
            echo "'$sh' '$ipv6_mac' '' '' '$ipv6_addr' '$ipv6_gateway' '$is_in_china' '$ipv6_extra_addrs' '$dns'"
        fi
    fi
}

is_need_web_viewer() {
    ! { [ "$distro" = netboot.xyz ] || is_alpine_live; }
}

mod_initrd_alpine() {
    # hack 1 v3.19 和之前的 virt 内核需添加 ipv6 模块
    # 3.25 modules.builtin 没有 ipv6 字样，modules.builtin.modinfo 有
    if virt_dir=$(ls -d $initrd_dir/lib/modules/*-virt 2>/dev/null); then
        ipv6_dir=$virt_dir/kernel/net/ipv6
        if ! [ -f $ipv6_dir/ipv6.ko ] &&
            ! grep -aq ipv6 $initrd_dir/lib/modules/*/modules.builtin &&
            ! grep -aq ipv6 $initrd_dir/lib/modules/*/modules.builtin.modinfo; then
            mkdir -p $ipv6_dir
            modloop_file=$tmp/modloop_file
            modloop_dir=$tmp/modloop_dir
            curl -Lo $modloop_file $nextos_modloop
            if is_in_windows; then
                # cygwin 没有 unsquashfs
                7z e $modloop_file ipv6.ko -r -y -o$ipv6_dir
            else
                install_pkg unsquashfs
                mkdir_clear $modloop_dir
                unsquashfs -f -d $modloop_dir $modloop_file 'modules/*/kernel/net/ipv6/ipv6.ko'
                find $modloop_dir -name ipv6.ko -exec cp {} $ipv6_dir/ \;
            fi
        fi
    fi

    # hack 下载 dhcpcd
    # shellcheck disable=SC2154
    download_and_extract_apk "$nextos_releasever" dhcpcd "$initrd_dir"
    sed -i -e '/^slaac private/s/^/#/' -e '/^#slaac hwaddr/s/^#//' $initrd_dir/etc/dhcpcd.conf

    # hack 2 /usr/share/udhcpc/default.script
    # 脚本被调用的顺序
    # udhcpc:  deconfig
    # udhcpc:  bound
    # udhcpc6: deconfig
    # udhcpc6: bound
    # shellcheck disable=SC2329
    udhcpc() {
        if [ "$1" = deconfig ]; then
            return
        fi
        if [ "$1" = bound ] && [ -n "$ipv6" ]; then
            # shellcheck disable=SC2154
            ip -6 addr add "$ipv6" dev "$interface"
            ip link set dev "$interface" up
            return
        fi
    }

    get_function_content udhcpc |
        insert_into_file usr/share/udhcpc/default.script after 'deconfig\|renew\|bound'

    # 允许设置 ipv4 onlink 网关
    sed -Ei 's,(0\.0\.0\.0\/0),"\1 onlink",' usr/share/udhcpc/default.script

    # hack 3 网络配置
    # alpine 根据 MAC_ADDRESS 判断是否有网络
    # https://github.com/alpinelinux/mkinitfs/blob/c4c0115f9aa5aa8884c923dc795b2638711bdf5c/initramfs-init.in#L914
    insert_into_file init after 'configure_ip\(\)' <<EOF
        depmod
        [ -d /sys/module/ipv6 ] || modprobe ipv6
        $(get_ip_conf_cmd)
        MAC_ADDRESS=1
        return
EOF

    # grep -E -A5 'configure_ip\(\)' init

    # hack 4 运行 trans.start
    # 1. alpine arm initramfs 时间问题 要添加 --no-check-certificate
    # 2. aws t4g arm 如果没设置console=ttyx，在initramfs里面wget https会出现bad header错误，chroot后正常
    # Connecting to raw.githubusercontent.com (185.199.108.133:443)
    # 60C0BB2FFAFF0000:error:0A00009C:SSL routines:ssl3_get_record:http request:ssl/record/ssl3_record.c:345:
    # ssl_client: SSL_connect
    # wget: bad header line: �
    insert_into_file init before '^exec switch_root' <<EOF
        # trans
        # echo "wget --no-check-certificate -O- $confhome/trans.sh | /bin/ash" >\$sysroot/etc/local.d/trans.start
        # wget --no-check-certificate -O \$sysroot/etc/local.d/trans.start $confhome/trans.sh
        cp /trans.sh \$sysroot/etc/local.d/trans.start
        chmod a+x \$sysroot/etc/local.d/trans.start
        ln -s /etc/init.d/local \$sysroot/etc/runlevels/default/

        # 配置 + 自定义驱动
        for dir in /configs /custom_drivers; do
            if [ -d \$dir ]; then
                cp -r \$dir \$sysroot/
                rm -rf \$dir
            fi
        done
EOF

    # 判断云镜像 debain 能否用云内核
    if is_distro_like_debian || [ "$distro" = opensuse ]; then
        create_can_use_cloud_kernel_sh can_use_cloud_kernel.sh
        insert_into_file init before '^exec (/bin/busybox )?switch_root' <<EOF
        cp /can_use_cloud_kernel.sh \$sysroot/
        chmod a+x \$sysroot/can_use_cloud_kernel.sh
EOF
    fi

    # 临时修复 liveos getty 运行在 tty0
    # shellcheck disable=SC2016
    if [ "$nextos_releasever" = 3.24 ] &&
        txt_to_grep='done < "$ROOT"/sys/class/tty/"$1"/active' &&
        grep -qF "$txt_to_grep" init; then
        insert_into_file init replace "$txt_to_grep" -F <<EOF
done < <(cat "\$ROOT"/sys/class/tty/"\$1"/active | xargs -n 1)
EOF
    fi

    # 无法进入 alpine 时显示网络配置
    insert_into_file init after 'Launching initramfs emergency recovery shell' -F <<EOF
(cd /dev/netconf && grep -r . . >&2 || true)
EOF
}

mod_initrd() {
    info "mod $nextos_distro initrd"
    install_pkg gzip cpio

    # 解压
    # 先删除临时文件，避免之前运行中断有残留文件
    initrd_dir=$tmp/initrd
    mkdir_clear $initrd_dir
    cd $initrd_dir

    # cygwin 下处理 debian initrd 时
    # 解压/重新打包/删除 initrd 的 /dev/console /dev/null 都会报错
    # cpio: dev/console: Cannot utime: Invalid argument
    # cpio: ./dev/console: Cannot stat: Bad address
    # 用 windows 文件管理器可删除

    # 但同样运行 zcat /reinstall-initrd | cpio -idm
    # 打开 C:\cygwin\Cygwin.bat ，运行报错
    # 打开桌面的 Cygwin 图标，运行就没问题

    # shellcheck disable=SC2046
    # nonmatching 是精确匹配路径
    zcat /reinstall-initrd | cpio -idm \
        $(is_in_windows && echo --nonmatching 'dev/console' --nonmatching 'dev/null')

    curl -Lo $initrd_dir/trans.sh $confhome/trans.sh
    if ! grep -iq "$SCRIPT_VERSION" $initrd_dir/trans.sh; then
        error_and_exit "
This script is outdated, please download reinstall.sh again.
脚本有更新，请重新下载 reinstall.sh"
    fi

    curl -Lo $initrd_dir/initrd-network.sh $confhome/initrd-network.sh
    chmod a+x $initrd_dir/trans.sh $initrd_dir/initrd-network.sh

    # 用户指定主机名/DNS 由 trans.sh / initrd-network.sh / debian.cfg 原生处理，
    # 这里只通过 extra_* 内核参数传值，不再注入修改上游脚本

    # 保存配置
    mkdir -p $initrd_dir/configs
    if [ -n "$ssh_keys" ]; then
        cat <<<"$ssh_keys" >$initrd_dir/configs/ssh_keys
    else
        save_password $initrd_dir/configs
    fi
    if [ -n "$frpc_config" ]; then
        cat "$frpc_config" >$initrd_dir/configs/frpc.conf
    fi

    # 收集 cloud-data 打包进 initrd
    if [ -n "$cloud_data" ]; then
        mkdir -p $initrd_dir/configs/cloud-data
        if [ -d "$cloud_data" ]; then
            # 本地目录：直接复制
            cp "$cloud_data"/* $initrd_dir/configs/cloud-data/
        else
            # URL：在 host 下载
            for f in user-data meta-data network-config; do
                curl -fsSL "$cloud_data/$f" -o "$initrd_dir/configs/cloud-data/$f" 2>/dev/null || true
            done
        fi
        # 校验：至少要有 user-data
        [ -f $initrd_dir/configs/cloud-data/user-data ] || error_and_exit "--cloud-data must contain user-data"
        cloud_data_files=$(ls $initrd_dir/configs/cloud-data/ | tr '\n' ' ')
    fi

    if is_distro_like_debian $nextos_distro; then
        mod_initrd_debian_kali
    else
        mod_initrd_$nextos_distro
    fi

    # 添加自定义 windows 驱动
    if [ "$distro" = windows ] && [ -n "$custom_infs" ]; then
        # shellcheck disable=SC1090
        . <(curl -L $confhome/windows-driver-utils.sh)
        echo "$custom_infs" | while read -r inf; do
            parse_inf_and_cp_driever "$inf" "$initrd_dir/custom_drivers" "$basearch_alt" true
        done
    fi

    # alpine live 不精简 initrd
    # 因为不知道用户想干什么，可能会用到精简的文件
    if is_virt && ! is_alpine_live; then
        remove_useless_initrd_files
    fi

    if [ "$hold" = 0 ]; then
        info 'hold 0'
        echo "Edit $tmp if needed."
        read -r -p 'Press Enter to continue...'
    fi

    # 重建
    # 注意要用 cpio -H newc 不要用 cpio -c ，不同版本的 -c 作用不一样，很坑
    # -c    Use the old portable (ASCII) archive format
    # -c    Identical to "-H newc", use the new (SVR4)
    #       portable format.If you wish the old portable
    #       (ASCII) archive format, use "-H odc" instead.
    find . | cpio --quiet -o -H newc -R 0:0 | gzip -1 >/reinstall-initrd
    cd - >/dev/null
}

remove_useless_initrd_files() {
    info "slim initrd"

    # 显示精简前的大小
    du -sh .

    # 删除 initrd 里面没用的文件/驱动
    rm -rf bin/brltty
    rm -rf etc/brltty
    rm -rf sbin/wpa_supplicant
    rm -rf usr/lib/libasound.so.*
    rm -rf usr/share/alsa
    (
        cd lib/modules/*/kernel/drivers/net/ethernet/
        for item in *; do
            case "$item" in
            # 甲骨文 arm 用自定义镜像支持设为 mlx5 vf 网卡，且不是 azure 那样显示两个网卡
            # https://debian.pkgs.org/13/debian-main-amd64/linux-image-6.12.43+deb13-cloud-amd64_6.12.43-1_amd64.deb.html
            amazon | google | mellanox | realtek | pensando) ;;
            intel)
                (
                    cd "$item"
                    for sub_item in *; do
                        case "$sub_item" in
                        # 有 e100.ko e1000文件夹 e1000e文件夹
                        e100* | lib* | *vf | idpf) ;;
                        *) rm -rf $sub_item ;;
                        esac
                    done
                )
                ;;
            *) rm -rf $item ;;
            esac
        done
    )
    (
        # 甲骨文 arm64 是 usb 键盘
        # cat /proc/bus/input/devices

        cd lib/modules/*/kernel
        for item in \
            net/mac80211 \
            net/wireless \
            net/bluetooth \
            drivers/mtd \
            drivers/ssb \
            drivers/mfd \
            drivers/bcma \
            drivers/pcmcia \
            drivers/parport \
            drivers/platform \
            drivers/staging \
            drivers/net/usb \
            drivers/net/bonding \
            drivers/net/wireless \
            drivers/input/rmi4 \
            drivers/input/touchscreen \
            drivers/bus/mhi \
            drivers/char/pcmcia \
            drivers/misc/cardreader; do
            rm -rf $item
        done
    )

    # 显示精简后的大小
    du -sh .
}

get_unix_path() {
    if is_in_windows; then
        # 输入的路径是 / 开头也没问题
        cygpath -u "$1"
    else
        printf '%s' "$1"
    fi
}

init_basearch() {
    # 设置 basearch
    if is_in_windows; then
        # x86-based PC
        # x64-based PC
        # ARM-based PC
        # ARM64-based PC

        # 三种方法都不需要管理员运行
        if false; then
            # 如果机器没有 wmic 则需要下载 wmic.ps1，但此时未判断国内外，还是用国外源
            basearch=$(wmic ComputerSystem get SystemType | grep '=' | cut -d= -f2 | cut -d- -f1)
        elif true; then
            basearch=$(reg query "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment" /v PROCESSOR_ARCHITECTURE |
                grep . | tail -1 | awk '{print $NF}')
        else
            # 也可以用
            basearch=$(cmd /c "if defined PROCESSOR_ARCHITEW6432 (echo %PROCESSOR_ARCHITEW6432%) else (echo %PROCESSOR_ARCHITECTURE%)")
        fi
    else
        # archlinux 云镜像没有 arch 命令
        # https://en.wikipedia.org/wiki/Uname
        basearch=$(uname -m)
    fi

    # 统一架构名称，并强制 64 位
    case "$(echo $basearch | to_lower)" in
    i?86 | x64 | x86* | amd64)
        basearch=x86_64
        basearch_alt=amd64
        ;;
    arm* | aarch64)
        basearch=aarch64
        basearch_alt=arm64
        ;;
    *) error_and_exit "Unsupported arch: $basearch" ;;
    esac
}

init_confhome() {
    # 设置 confhome
    # 未测试
    if false && [[ "$confhome" = http*://raw.githubusercontent.com/* ]]; then
        repo=$(echo $confhome | cut -d/ -f4,5)
        branch=$(echo $confhome | cut -d/ -f6)
        # 避免脚本更新时，文件不同步造成错误
        if [ -z "$commit" ]; then
            commit=$(curl -L https://api.github.com/repos/$repo/git/refs/heads/$branch |
                grep '"sha"' | grep -Eo '[0-9a-f]{40}')
        fi
        # shellcheck disable=SC2001
        confhome=$(echo "$confhome" | sed "s/main$/$commit/")
    fi

    # 设置国内代理
    # 要在使用 wmic 前设置，否则国内机器会从国外源下载 wmic.ps1
    # gitee 不支持ipv6
    # jsdelivr 有12小时缓存
    # https://github.com/XIU2/UserScript/blob/master/GithubEnhanced-High-Speed-Download.user.js#L31
    if is_in_china; then
        if [ -n "$confhome_cn" ]; then
            confhome=$confhome_cn
        elif [ -n "$github_proxy" ] && [[ "$confhome" = http*://raw.githubusercontent.com/* ]]; then
            confhome=${confhome/http:\/\//https:\/\/}
            confhome=${confhome/https:\/\/raw.githubusercontent.com/$github_proxy}
        fi
    fi
}

remove_exist_reinstall_efi_dir() {
    info "remove exist reinstall efi dir"

    local dir='' dirs=''
    if is_in_windows; then
        dirs=$(get_efi_dir_in_windows)
    else
        dirs=$(get_maybe_efi_dirs_in_linux) || dirs=
    fi

    # 找不到 efi 分区时直接返回，否则下面的 find 会变成 find . 去搜索当前目录
    if [ -z "$dirs" ]; then
        info "no efi partition, skip"
        return 0
    fi

    # 后期可能会将 reinstall-vmlinuz 和 reinstall-initrd 放到 efi 分区下
    # 因此也删除它们
    for dir in $dirs; do
        rm -f "$dir/reinstall-vmlinuz"
        rm -f "$dir/reinstall-initrd"
    done
    find $dirs -type f \
        \( -ipath '*/EFI/reinstall/grubx64.efi' \
        -o -ipath '*/EFI/reinstall/grubaa64.efi' \
        -o -ipath '*/EFI/reinstall/netboot.xyz.efi' \
        -o -ipath '*/EFI/reinstall/netboot.xyz-arm64.efi' \) |
        while IFS= read -r efi_file; do
            reinstall_dir=$(dirname "$efi_file")
            echo "removing $reinstall_dir"
            rm -rf "$reinstall_dir"
        done
}

#             linux                                      windows
# bios        /boot/grub*/custom.cfg                     /cygdrive/c/grub/grub.cfg
# efi         efi分区的/EFI/reinstall/grub.cfg           /cygdrive/c/grub.cfg
# efi文件夹    efi分区的/EFI/reinstall/                  /cygdrive/a/EFI/reinstall/

init_bootloader_facts() {
    if $install_now; then
        # --install-now：用 kexec 直接进入中间系统
        # 不需要写引导项，也不需要 efi 分区
        info "install-now: skip bootloader detection"
        target_cfg=
        efi_dir=
        return 0
    fi

    if is_in_windows; then
        # windows
        if is_efi; then
            target_cfg=/cygdrive/$c/grub.cfg
        else
            target_cfg=/cygdrive/$c/grub/grub.cfg
        fi
    else
        # linux
        if is_efi; then
            # 注意这里用了管道，管道只返回最后一条命令的状态，因此要自己判断是否为空
            efi_dir=$(get_maybe_efi_dirs_in_linux | head -1)
            if [ "${FORCE_CREATE_ESP:-0}" = 1 ] && is_live_os; then
                # 强制在 live / rescue 环境重建 ESP（会格式化目标磁盘）
                efi_dir=/efi
                need_create_esp=true
                warn "FORCE_CREATE_ESP=1: the install disk will be reformatted"
            elif [ -z "$efi_dir" ] && is_live_os; then
                # live / rescue 系统（GRML 等）找不到可用的 efi 分区
                # 先记下来，等真正要写引导文件时再把目标盘做成 GPT + ESP，
                # 避免还没验证 ISO、还没下载任何东西就把磁盘格式化了
                efi_dir=/efi
                need_create_esp=true
                warn "no efi partition found, will create one on the install disk"
            fi
            if [ -z "$efi_dir" ]; then
                error_and_exit "Can't find efi partition.
If you are running this script from a live / rescue system (GRML, Debian live, ...),
mount your EFI system partition to /efi first, for example:
  mkdir -p /efi && mount /dev/nvme0n1p1 /efi"
            fi
            target_cfg=$efi_dir/EFI/reinstall/grub.cfg
        else
            local_bootloader_type=$(get_local_bootloader_type)
            info "local bootloader: $local_bootloader_type"
            case "$local_bootloader_type" in
            grub)
                if is_have_cmd update-grub; then
                    # alpine debian ubuntu
                    _grub_cfg=$(grep -o '[^ ]*grub.cfg' "$(get_cmd_path update-grub)" | head -1)
                else
                    # 找出主配置文件（含有menuentry|blscfg）
                    # 有没有可能在 efi 目录?
                    _grub_cfg=$(find_local_bootloader_cfg)
                fi
                target_cfg=$(dirname $_grub_cfg)/custom.cfg

                if is_have_cmd grub2-mkconfig; then
                    grub=grub2
                elif is_have_cmd grub-mkconfig; then
                    grub=grub
                else
                    error_and_exit "grub not found"
                fi
                ;;
            limine)
                target_cfg=$(find_local_bootloader_cfg)
                ;;
            extlinux)
                target_cfg=$(find_local_bootloader_cfg)
                ;;
            esac
        fi
    fi
}

# 重新生成 grub.cfg
# 因为有些机子例如hython debian的grub.cfg少了40_custom 41_custom 部分
recreate_grub_or_extlinux_cfg_if_support() {
    # 没用到原机的 grub 和 extlinux
    # 因此不需要重新生成 grub.cfg 或 extlinux.conf
    if is_efi || is_in_windows; then
        return
    fi

    # 我们已经通过标记删除了 reinstall 条目
    # 因此这里重新生成引导条目只是加分项

    case "$local_bootloader_type" in
    grub)
        info "recreate grub.cfg"

        # nixos 手动执行 grub-mkconfig -o /boot/grub/grub.cfg 会丢失系统启动条目
        # 正确的方法是修改 configuration.nix 的 boot.loader.grub.extraEntries
        # 但是修改 configuration.nix 不是很好，因此改成修改 grub.cfg
        if [ -x /nix/var/nix/profiles/system/bin/switch-to-configuration ]; then
            # 生成 grub.cfg
            /nix/var/nix/profiles/system/bin/switch-to-configuration boot
            # 手动启用 41_custom
            nixos_grub_home="$(dirname "$(readlink -f "$(get_cmd_path grub-mkconfig)")")/.."
            $nixos_grub_home/etc/grub.d/41_custom >>"$(dirname "$target_cfg")/grub.cfg"
        elif is_have_cmd update-grub; then
            update-grub
        else
            # target_cfg 是 custom.cfg
            local target_cfg
            target_cfg=$(dirname "$target_cfg")/grub.cfg
            "$grub-mkconfig" -o "$target_cfg"
        fi
        ;;
    extlinux)
        # alpine 才有 update-extlinux
        if is_have_cmd update-extlinux; then
            info "recreate extlinux.conf"
            update-extlinux
        fi
        ;;
    limine)
        # alpine limine 好像没有工具自动生成引导项
        ;;
    esac
}

remove_exist_reinstall_entry_by_mark() {
    local target_cfg=$1

    # 删除 reinstall 条目
    if [ -f "$target_cfg" ]; then
        sed -i "/^$BOOT_ENTEY_START_MARK/,/^$BOOT_ENTEY_END_MARK/d" "$target_cfg"

        # limine 如果设置了 default_entry 且条目不存在
        # 则不会自动回退到可用的条目
        # 因此要删除自己的 default_entry
        sed -i "/^default_entry: reinstall/d" "$target_cfg"
    fi
}

# 删除之前的 reinstall 启动项
remove_exist_reinstall() {
    info "remove exist reinstall"

    rm -f /reinstall-vmlinuz /reinstall-initrd
    rm -f /boot/reinstall-vmlinuz /boot/reinstall-initrd
    rm -f /boot/limine/reinstall-vmlinuz /boot/limine/reinstall-initrd
    rm -f /limine/reinstall-vmlinuz /limine/reinstall-initrd
    if is_in_windows; then
        rm -f /cygdrive/$c/reinstall-vmlinuz /cygdrive/$c/reinstall-initrd
    fi

    # efi 和 windows 环境下，使用外部 grub
    # 可以完全删除 grub.cfg
    if [ -n "$target_cfg" ] && { is_efi || is_in_windows; }; then
        rm -f "$target_cfg"
    fi

    if is_in_windows; then
        if is_efi; then
            # efi
            remove_exist_reinstall_efi_dir

            bcdedit /set '{fwbootmgr}' bootsequence '{bootmgr}'
            bcdedit /enum bootmgr | grep -a -B3 'reinstall' | awk '{print $2}' | grep '{.*}' |
                xargs -I {} cmd /c bcdedit /delete {}
        else
            # bios
            id='{1c41f649-1637-52f1-aea8-f96bfebeecc8}'
            if bcdedit /enum all | grep -a "$id"; then
                bcdedit /delete "$id"
            fi
        fi
    else
        if is_efi && ! $install_now; then
            # efi

            # 题外话
            # 1. 如果用本机的 grub，则 custom.cfg 可能在 efi 分区，也可能在 /boot 分区
            # 2. 有可能没有 /boot 文件夹
            #    如果 nixos 的 efi 挂载到 /efi，则不会生成 /boot 文件夹
            # 3. find 不存在的路径会报错
            remove_exist_reinstall_efi_dir

            install_pkg efibootmgr
            efibootmgr | grep -q 'BootNext:' && efibootmgr --quiet --delete-bootnext
            efibootmgr | grep_efi_entry | grep 'reinstall' | grep_efi_index |
                xargs -I {} efibootmgr --quiet --bootnum {} --delete-bootnum
        else
            # bios

            # 通过标记删除 reinstall 条目
            if [ -f "$target_cfg" ]; then
                remove_exist_reinstall_entry_by_mark "$target_cfg"
            fi

            # 清除 next entry
            if is_use_local_grub; then
                $grub-editenv - unset next_entry
            elif is_use_local_extlinux; then
                extlinux --clear-once "$(dirname "$target_cfg")"
            fi

            # 重新创建 grub.cfg / extlinux.conf，如果系统支持
            recreate_grub_or_extlinux_cfg_if_support
        fi
    fi
}

reset_and_exit() {
    from_ctrl_c=${1:-false}

    # info
    if $from_ctrl_c; then
        info "Caught Ctrl+C, reseting..."
    fi

    # 清除
    remove_exist_reinstall
    rm -rf "$tmp"
    echo "reset done."

    # 退出
    if $from_ctrl_c; then
        exit 1
    else
        exit 0
    fi
}

get_long_opts_generic() {
    cat <<EOF
help
debug
force-cn
commit:
install-now
EOF
}

get_long_opts_linux() {
    local distro=$1

    cat <<EOF
user:|username:
passwd:|password:
ssh-key:|public-key:
hostname:
dns:
mirror:
ssh-port:
web-port:|http-port:
frpc-conf:|frpc-config:
hold:
target-disk:
EOF

    cat <<EOF |
ci                 debian ubuntu centos almalinux rocky fedora redhat oracle anolis opencloudos openeuler opensuse
img:               debian ubuntu centos almalinux rocky fedora redhat oracle anolis opencloudos openeuler opensuse
installer          debian ubuntu centos almalinux rocky fedora kali
no-cloud-kernel    debian ubuntu kali alpine opensuse
minimal            ubuntu
EOF
        if [ -n "$distro" ]; then
            grep -w "$distro"
        else
            cat
        fi | awk '{print $1}'
}

get_long_opts_windows() {
    cat <<EOF
image-name:
lang:
bit:
iso:
user:|username:
passwd:|password:
rdp-port:
ssh-port:
web-port:|http-port:
allow-ping
no-lockout|no-lockout-threshold
add-driver:
no-auto-drivers
frpc-conf:|frpc-config:
hold:
boot-wim:
target-disk:
keep-netconf
no-keep-netconf
force-boot-mode:
force-old-windows-setup:
EOF
}

get_long_opts_dd() {
    cat <<EOF
img:
user:|username:
passwd:|password:
ssh-key:|public-key:
ssh-port:
rdp-port:
web-port:|http-port:
allow-ping
no-lockout|no-lockout-threshold
frpc-conf:|frpc-config:
cloud-data:
hold:
target-disk:
EOF
}

get_long_opts() {
    local distro=$1

    local opt opts opts_str

    opts=$({
        # 通用选项
        get_long_opts_generic

        # 发行版特定选项
        case "$distro" in
        windows)
            get_long_opts_windows
            ;;
        dd)
            get_long_opts_dd
            ;;
        netboot.xyz | talos)
            ;;
        '')
            # 如果未指定发行版，则获取所有
            get_long_opts_linux
            get_long_opts_windows
            get_long_opts_dd
            ;;
        *)
            # 特定 Linux
            get_long_opts_linux "$distro"
            ;;
        esac
    } | tr '|' '\n' | del_empty_lines | sort -u)

    for opt in $opts; do
        if [ -z "$opts_str" ]; then
            opts_str="$opt"
        else
            opts_str+=",$opt"
        fi
    done

    echo "$opts_str"
}

# 脚本入口

# windows 环境下的额外初始化
if is_in_windows; then
    # win系统盘
    c=$(echo $SYSTEMDRIVE | cut -c1)

    # 64位系统 + 32位cmd/cygwin，需要添加 PATH，否则找不到64位系统程序，例如bcdedit
    sysnative=$(cygpath -u $WINDIR\\Sysnative)
    if [ -d $sysnative ]; then
        PATH=$PATH:$sysnative
    fi

    # 更改 windows 命令输出语言为英文
    # chcp 会清屏
    mode.com con cp select=437 >/dev/null

    # 为 windows 程序输出删除 cr
    for exe in $WINDOWS_EXES; do
        # 如果我们覆写了 wmic()，则先将 wmic() 重命名为 _wmic()
        if get_function $exe >/dev/null 2>&1; then
            eval "_$(get_function $exe)"
        fi
        # 使用以下方法重新生成 wmic()
        # 调用链：wmic() -> run_with_del_cr(wmic) -> _wmic() -> command wmic
        eval "$exe(){ $(get_function_content run_with_del_cr_template | sed "s/\$exe/$exe/g") }"
    done
fi

# 检查 root
if is_in_windows; then
    # 64位系统 + 32位cmd/cygwin，运行 openfiles 报错：目标系统必须运行 32 位的操作系统
    if ! fltmc >/dev/null 2>&1; then
        error_and_exit "Please run as Administrator."
    fi
else
    if [ "$EUID" -ne 0 ]; then
        error_and_exit "Please run as root."
    fi
fi

# 不支持 Live OS 下运行
if mount | grep -q 'tmpfs on / type tmpfs'; then
    error_and_exit "Can't run this script in Live OS."
fi

# 不支持容器虚拟化
if is_in_container; then
    error_and_exit "Not Supported OS in Container.\nPlease use https://github.com/LloydAsp/OsMutation"
fi

# 不支持安全启动
if is_secure_boot_enabled; then
    error_and_exit "Please disable secure boot first."
fi

# 整理参数

# --install-now 要在 init_bootloader_facts 之前就生效
# 第一遍扫描之后 $@ 已经被清空，因此这里先粗扫一遍原始参数
for arg in "$@"; do
    if [ "$arg" = --install-now ]; then
        install_now=true
    fi
done

# 第一遍扫描
# 验证要安装的系统和版本
# 并处理通用参数
if ! OPTS1_STR=$(getopt -n $0 -o "h,x" --long "$(get_long_opts)" -- "$@"); then
    exit 1
fi

eval set -- "$OPTS1_STR"
OPTS2_ARR=()
while true; do
    case "$1" in
    -h | --help)
        usage_and_exit
        ;;
    -x | --debug)
        set -x
        shift
        ;;
    --force-cn)
        # 仅为了方便测试
        force_cn=1
        shift
        ;;
    --commit)
        commit=$2
        shift 2
        ;;
    --)
        shift
        verify_os_name "$@"
        break
        ;;
    *)
        OPTS2_ARR+=("$1")
        shift
        ;;
    esac
done

# 初始化重要变量
# wmic 随时会用到
# wmic 需要下载 wmic.ps1，需要从 confhome 得到，要先将 confhome 改成国内
# 而 wmic.ps1 又放在 $tmp 目录，因此要先创建临时目录
# 处理 --frpc-config 时会下载文件，因此在处理参数前就创建临时目录
mkdir_clear "$tmp"
init_basearch
init_confhome
init_bootloader_facts

if [ "$distro" = reset ]; then
    reset_and_exit
fi

# 安装必备组件
install_pkg curl grep

# 第二遍扫描
# 根据 distro 处理参数
if ! OPTS2_STR=$(
    getopt -n $0 -o "h,x" --long "$(get_long_opts "$distro")" -- "${OPTS2_ARR[@]}" \
        2> >(sed "s/unrecognized option:/invalid option for $distro:/" >&2)
); then
    exit 1
fi

eval set -- "$OPTS2_STR"
# shellcheck disable=SC2034
while true; do
    case "$1" in
    --ci)
        cloud_image=1
        unset installer
        shift
        ;;
    --installer)
        installer=1
        unset cloud_image
        shift
        ;;
    --minimal)
        minimal=1
        shift
        ;;
    --no-cloud-kernel)
        no_cloud_kernel=1
        shift
        ;;
    --no-auto-drivers)
        no_auto_drivers=1
        shift
        ;;
    --no-lockout | --no-lockout-threshold)
        no_lockout_threshold=1
        shift
        ;;
    --allow-ping)
        allow_ping=1
        shift
        ;;
    --hold)
        if ! { [ "$2" = 0 ] || [ "$2" = 1 ] || [ "$2" = 2 ]; }; then
            error_and_exit "Invalid $1 value: $2"
        fi
        hold=$2
        shift 2
        ;;
    --install-now)
        install_now=true
        shift
        ;;
    --keep-netconf)
        keep_netconf=1
        shift
        ;;
    --no-keep-netconf)
        keep_netconf=0
        shift
        ;;
    --frpc-conf | --frpc-config)
        [ -n "$2" ] || error_and_exit "Need value for $1"

        case "$(to_lower <<<"$2")" in
        http://* | https://*)
            frpc_config_url=$2
            frpc_config=$tmp/frpc.conf
            # 用 file 识别文件类型？
            if ! curl -L "$frpc_config_url" -o "$frpc_config"; then
                error_and_exit "Can't get frpc config from $frpc_config_url"
            fi
            ;;
        *)
            # windows 路径转换
            if ! { frpc_config=$(get_unix_path "$2") && [ -f "$frpc_config" ]; }; then
                error_and_exit "File not exists: $2"
            fi
            ;;
        esac

        # 转为绝对路径
        frpc_config=$(readlink -f "$frpc_config")

        shift 2
        ;;
    --force-boot-mode)
        if ! { [ "$2" = bios ] || [ "$2" = efi ]; }; then
            error_and_exit "Invalid $1 value: $2"
        fi
        force_boot_mode=$2
        shift 2
        ;;
    --user | --username)
        [ -n "$2" ] || error_and_exit "Need value for $1"
        username="$(printf "%s" "$2" | trim)"
        assert_username_valid
        shift 2
        ;;
    --passwd | --password)
        [ -n "$2" ] || error_and_exit "Need value for $1"
        password=$2
        shift 2
        ;;
    --ssh-key | --public-key)
        ssh_key_error_and_exit() {
            error "$1"
            cat <<EOF
Available options:
  --ssh-key "ssh-rsa ..."
  --ssh-key "ssh-ed25519 ..."
  --ssh-key "ecdsa-sha2-nistp256/384/521 ..."
  --ssh-key github:your_username
  --ssh-key gitlab:your_username
  --ssh-key http://path/to/public_key
  --ssh-key https://path/to/public_key
  --ssh-key /path/to/public_key
  --ssh-key C:\path\to\public_key
EOF
            exit 1
        }

        # ssh -Q key
        # https://github.com/alpinelinux/alpine-conf/blob/master/setup-user.in#L31
        # https://man.openbsd.org/sshd#AUTHORIZED_KEYS_FILE_FORMAT
        # 根据官方文档，第一列 options 字段可选
        # Public keys consist of the following space-separated fields: options, keytype, base64-encoded key, comment.
        # The options field is optional.
        is_valid_ssh_key() {
            grep -qE '^([^[:space:]]+[[:space:]]+)?(ecdsa|rsa|ssh|sk-ecdsa|sk-ssh)-' <<<"$1"
        }

        [ -n "$2" ] || ssh_key_error_and_exit "Need value for $1"

        case "$(to_lower <<<"$2")" in
        gh:* | github:* | gl:* | gitlab:* | http://* | https://*)
            if [[ "$(to_lower <<<"$2")" = http* ]]; then
                key_url=$2
            else
                IFS=: read -r site user <<<"$2"
                case "$(to_lower <<<"$site")" in
                gh | github) site=github ;;
                gl | gitlab) site=gitlab ;;
                *) ;;
                esac
                [ -n "$user" ] || ssh_key_error_and_exit "Need a username for $site"
                key_url="https://$site.com/$user.keys"
            fi
            if ! ssh_key=$(curl -L "$key_url"); then
                error_and_exit "Can't get ssh key from $key_url"
            fi
            ;;
        *)
            # 检测值是否为 ssh key
            if is_valid_ssh_key "$2"; then
                ssh_key=$2
            else
                # 视为路径
                # windows 路径转换
                if ! { ssh_key_file=$(get_unix_path "$2") && [ -f "$ssh_key_file" ]; }; then
                    ssh_key_error_and_exit "SSH Key/File/Url \"$2\" is invalid."
                fi
                ssh_key=$(<"$ssh_key_file")
            fi
            ;;
        esac

        # 检查 key 格式
        if ! is_valid_ssh_key "$ssh_key"; then
            ssh_key_error_and_exit "SSH Key/File/Url \"$2\" is invalid."
        fi

        # 保存 key
        # 不用处理注释，可以支持写入 authorized_keys
        # 安装 nixos 时再处理注释/空行，转成数组，再添加到 nix 配置文件中
        if [ -n "$ssh_keys" ]; then
            ssh_keys+=$'\n'
        fi
        ssh_keys+=$ssh_key

        shift 2
        ;;
    --ssh-port)
        is_port_valid $2 || error_and_exit "Invalid $1 value: $2"
        ssh_port=$2
        shift 2
        ;;
    --rdp-port)
        is_port_valid $2 || error_and_exit "Invalid $1 value: $2"
        rdp_port=$2
        shift 2
        ;;
    --web-port | --http-port)
        is_port_valid $2 || error_and_exit "Invalid $1 value: $2"
        web_port=$2
        shift 2
        ;;
    --hostname)
        [ -n "$2" ] || error_and_exit "Need value for $1"
        hostname=$(printf "%s" "$2" | trim)
        is_hostname_valid "$hostname" || error_and_exit "Invalid $1 value: $2"
        shift 2
        ;;
    --dns)
        [ -n "$2" ] || error_and_exit "Need value for $1"
        dns=$(printf "%s" "$2" | tr ',' ' ' | trim)
        [ -n "$dns" ] || error_and_exit "Invalid $1 value: $2"
        for s in $dns; do
            is_dns_valid "$s" || error_and_exit "Invalid $1 value: $2"
        done
        # 探测 DNS 是否真的可用
        for s in $dns; do
            is_dns_alive "$s" ||
                error_and_exit "DNS server not reachable: $s (指定的 DNS 无法连接)"
        done
        shift 2
        ;;
    --mirror)
        [ -n "$2" ] || error_and_exit "Need value for $1"
        mirror_host=$(printf "%s" "$2" | trim)
        mirror_host=${mirror_host#http://}
        mirror_host=${mirror_host#https://}
        mirror_host=${mirror_host%/}
        is_mirror_valid "$mirror_host" ||
            error_and_exit "Invalid $1 value: $2 (只支持镜像主机名，例如 mirrors.sjtug.sjtu.edu.cn)"
        cn_mirror=$mirror_host
        mirror_custom=1
        # 指定镜像时不再按国内外分流，一律使用该镜像
        force_cn=1
        shift 2
        ;;
    --add-driver)
        [ -n "$2" ] || error_and_exit "Need value for $1"

        # windows 路径转换
        inf_or_dir=$(get_unix_path "$2")

        # alpine busybox 不支持 readlink -m
        # readlink -m /asfsafasfsaf/fasf
        # 因此需要先判断路径是否存在

        if ! [ -d "$inf_or_dir" ] &&
            ! { [ -f "$inf_or_dir" ] && [[ "$inf_or_dir" =~ \.[iI][nN][fF]$ ]]; }; then
            error_and_exit "Not a inf or dir: $2"
        fi

        # 转为绝对路径
        inf_or_dir=$(readlink -f "$inf_or_dir")

        info "finding inf in $inf_or_dir"
        # find /tmp -type f -iname '*.inf' 只要 /tmp 存在就会返回 0
        if infs=$(find "$inf_or_dir" -type f -iname '*.inf' | grep .); then
            while IFS= read -r inf; do
                # 防止重复添加
                if ! grep -Fqx "$inf" <<<"$custom_infs"; then
                    echo "inf found: $inf"
                    # 一行一个 inf
                    if [ -n "$custom_infs" ]; then
                        custom_infs+=$'\n'
                    fi
                    custom_infs+=$inf
                fi
            done <<<"$infs"
        else
            error_and_exit "Can't find inf files in $2"
        fi

        shift 2
        ;;
    --force-old-windows-setup)
        force_old_windows_setup=$2
        shift 2
        ;;
    --target-disk)
        xda=${2##*/dev/}
        if ! [ -b "/dev/$xda" ]; then
            error_and_exit "Can't not find Disk $2."
        fi
        shift 2
        ;;
    --img)
        img=$2
        shift 2
        ;;
    --cloud-data)
        cloud_data=$2
        shift 2
        ;;
    --iso)
        iso=$2
        shift 2
        ;;
    --boot-wim)
        boot_wim=$2
        shift 2
        ;;
    --image-name)
        image_name=$(echo "$2" | to_lower)
        shift 2
        ;;
    --lang)
        if ! is_valid_lang_chars "$2"; then
            error_and_exit "Invalid $1 value: $2"
        fi
        lang=$(echo "$2" | to_lower)
        shift 2
        ;;
    --bit)
        if ! { [ "$2" = 32 ] || [ "$2" = 64 ]; }; then
            error_and_exit "Invalid $1 value: $2"
        fi
        bit=$2
        shift 2
        ;;
    --)
        shift
        break
        ;;
    *)
        echo "Unexpected option: $1."
        usage_and_exit
        ;;
    esac
done

# 检查必须的参数
verify_os_args

# --install-now 的限制
if $install_now; then
    if ! is_live_os; then
        error_and_exit "--install-now is only supported on a live / rescue system (GRML, Debian live, ...).
On an installed system the target disk is in use, use the normal mode instead."
    fi
    if is_netboot_xyz || [ "$distro" = talos ]; then
        error_and_exit "--install-now does not support $distro."
    fi
fi

# 用户名密码
if ! { is_netboot_xyz || [ "$distro" = talos ]; }; then
    # 不再询问用户名
    # windows 默认使用内置的 Administrator，其它系统默认 root
    # 需要其它用户名时用 --username 指定
    if [ -z "$username" ]; then
        if [ "$distro" = windows ]; then
            default_username=Administrator
        else
            default_username=root
        fi
        username=$default_username
    fi
    assert_username_valid

    need_prompt_password=false
    if [ -z "$password" ] && [ -z "$ssh_keys" ]; then
        need_prompt_password=true
    fi

    # 提示
    if $need_prompt_password; then
        case "$distro" in
        dd) show_dd_tips ;;
        fnos) show_fnos_tips ;;
        esac
    fi

    # 密码
    if $need_prompt_password; then
        prompt_password
    fi
fi

# 强制忽略/强制添加 --ci 参数
# debian 不强制忽略 ci 留作测试
case "$distro" in
dd | windows | netboot.xyz | kali | alpine | arch | gentoo | aosc | nixos | fnos)
    if is_use_cloud_image; then
        echo "ignored --ci"
        unset cloud_image
    fi
    ;;
oracle | opensuse | anolis | opencloudos | openeuler)
    cloud_image=1
    ;;
redhat | centos | almalinux | rocky | fedora | ubuntu)
    if is_force_use_installer; then
        unset cloud_image
    else
        cloud_image=1
    fi
    ;;
esac

# 中科大镜像对自动化下载随机返回 403，云镜像安装会直接失败，提前拒绝
# （传统安装走 apt 正常，不在限制范围）
if is_use_cloud_image && [ "$cn_mirror" = mirrors.ustc.edu.cn ]; then
    error_and_exit "中科大镜像不支持云镜像下载（随机返回 403），请换一个镜像或去掉 --mirror"
fi

# 检查内存
# 会用到 wmic，因此要在设置国内 confhome 后使用
check_ram

# 以下目标系统不需要两步安装
# alpine
# debian
# el7 x86_64 >=1g
# el7 aarch64 >=1.5g
# el8/9/fedora 任何架构 >=2g
if is_netboot_xyz || [ "$distro" = "talos" ] ||
    { ! is_use_cloud_image && {
        [ "$distro" = "alpine" ] || is_distro_like_debian ||
            { is_distro_like_redhat && [ $releasever -eq 7 ] && [ $ram_size -ge 1024 ] && [ $basearch = "x86_64" ]; } ||
            { is_distro_like_redhat && [ $releasever -eq 7 ] && [ $ram_size -ge 1536 ] && [ $basearch = "aarch64" ]; } ||
            { is_distro_like_redhat && [ $releasever -ge 8 ] && [ $ram_size -ge 2048 ]; }
    }; }; then
    setos nextos $distro $releasever
else
    # alpine 作为中间系统时，使用最新版
    alpine_ver_for_trans=$(get_latest_distro_releasever alpine)
    setos finalos $distro $releasever
    setos nextos alpine $alpine_ver_for_trans
fi

# 有的机器开启了 kexec，例如腾讯云轻量 debian，要禁用
if [ -f /etc/default/kexec ]; then
    sed -i 's/LOAD_KEXEC=true/LOAD_KEXEC=false/' /etc/default/kexec
fi

# 一切就绪，正式下载内核和添加引导项
# 先删除之前的启动项，再设置 trap
# 暂时不用 trap，因为 bat 下无效
remove_exist_reinstall
# trap 'reset_and_exit true' SIGINT

# live / rescue 系统没有可用的 efi 分区时，在这里把目标盘做成 GPT + ESP
# 此时 ISO 已经验证过、内核即将下载，属于"确实要装"的阶段
if [ -n "$need_create_esp" ]; then
    create_esp_in_rescue_mode || error_and_exit "Failed to prepare disk in rescue mode."
fi

# 下载 netboot.xyz / 内核
# shellcheck disable=SC2154
if is_netboot_xyz; then
    if is_efi; then
        if is_in_windows; then
            add_efi_entry_in_windows $nextos_efi
        else
            add_efi_entry_in_linux $nextos_efi
        fi
    else
        curl -Lo /reinstall-vmlinuz $nextos_vmlinuz
    fi
else
    # 下载 nextos 内核
    info download vmlnuz and initrd
    curl -Lo /reinstall-vmlinuz $nextos_vmlinuz
    curl -Lo /reinstall-initrd $nextos_initrd
    if is_use_firmware; then
        curl -Lo /reinstall-firmware $nextos_firmware
    fi
fi

# 修改 alpine debian kali initrd
if [ "$nextos_distro" = alpine ] || is_distro_like_debian "$nextos_distro"; then
    mod_initrd
fi

# web 路径
if is_need_web_viewer; then
    web_path="/$(tr -dc "A-Za-z0-9" </dev/urandom | head -c8)"
fi

# 将内核/netboot.xyz.lkrn 放到正确的位置
if false && is_need_boot_vmlinuz; then
    if is_in_windows; then
        cp_boot_files_to_dir /cygdrive/$c/
    else
        if is_os_in_btrfs && is_os_in_subvol; then
            cp_boot_files_to_btrfs_root
        fi
    fi
fi

# 需要使用 vmlinuz/initrd 引导的情况
if is_need_boot_vmlinuz; then
    # win 使用外部 grub
    if is_in_windows; then
        install_grub_win
    else
        # linux efi 使用外部 grub，因为
        # 1. 原系统 grub 可能没有去除 aarch64 内核 magic number 校验
        # 2. 原系统可能不是用 grub
        if is_efi && [ -n "$target_cfg" ]; then
            install_grub_linux_efi
        fi
    fi

    # 找到 /reinstall-vmlinuz /reinstall-initrd 的绝对路径
    if is_in_windows; then
        # dir=/cygwin/
        dir=$(cygpath -m / | cut -d: -f2-)/
    else
        # extlinux + 单独的 boot 分区
        # 把内核文件放在 extlinux.conf 所在的目录
        if is_use_local_extlinux && is_boot_in_separate_partition; then
            dir=

        # limine + 单独的 boot/limine 分区
        # 把内核文件放在boot/limine 分区根目录
        elif is_use_local_limine && is_boot_in_separate_partition; then
            dir=/

        else
            # 获取当前系统根目录在 btrfs 中的绝对路径
            if is_os_in_btrfs; then
                # btrfs subvolume show /
                # 输出可能是 / 或 root 或 @/.snapshots/1/snapshot
                dir=$(btrfs subvolume show / | head -1)
                if ! [ "$dir" = / ]; then
                    dir="/$dir/"
                fi
            else
                dir=/
            fi
        fi
    fi

    vmlinuz=${dir}reinstall-vmlinuz
    initrd=${dir}reinstall-initrd
    firmware=${dir}reinstall-firmware

    # live / rescue 系统的 / 是内存盘，重启后 /reinstall-vmlinuz 会消失
    # grub 用 search --file 查找 /reinstall-vmlinuz，因此要把它也复制到 efi 分区
    if is_efi && is_live_os && [ -n "${efi_dir:-}" ] && [ -d "$efi_dir" ]; then
        info "copying boot files to $efi_dir"
        cp_boot_files_to_dir "$efi_dir"
    fi

    # 设置 linux initrd 命令
    if is_use_local_extlinux; then
        linux_cmd=LINUX
        initrd_cmd=INITRD
    elif is_use_local_limine; then
        # 用不着
        linux_cmd=
        initrd_cmd=
    else
        if is_netboot_xyz; then
            linux_cmd=linux16
            initrd_cmd=initrd16
        else
            linux_cmd=linux
            initrd_cmd=initrd
        fi
    fi

    # 设置 cmdlind initrds
    if ! is_netboot_xyz; then
        if ! [ "$distro" = talos ]; then
            find_main_disk
        fi
        build_cmdline

        # --install-now：先把内核加载进内存，成功后才跳过写引导项
        if $install_now; then
            if ! kexec_load_nextos; then
                error_and_exit "kexec load failed.
--install-now needs a working kexec (secure boot must be disabled, and the kernel
must support kexec). Run again without --install-now to use the normal bootloader flow."
            fi
        fi

        initrds="$initrd"
        if is_use_firmware; then
            initrds+=" $firmware"
        fi
    fi

    if [ -z "$target_cfg" ]; then
        info "install-now: skip boot entry"
    elif is_use_local_extlinux; then
        info extlinux
        echo "$target_cfg"
        extlinux_dir="$(dirname "$target_cfg")"

        # 不起作用
        # 好像跟 extlinux --once 有冲突
        sed -i "/^MENU HIDDEN/d" "$target_cfg"
        sed -i "/^TIMEOUT /d" "$target_cfg"

        del_empty_lines <<EOF | tee -a "$target_cfg"
$BOOT_ENTEY_START_MARK
TIMEOUT 5
LABEL reinstall
  MENU LABEL $(get_entry_name)
  $linux_cmd $vmlinuz
  $([ -n "$initrds" ] && echo "$initrd_cmd $initrds")
  $([ -n "$cmdline" ] && echo "APPEND $cmdline")
$BOOT_ENTEY_END_MARK
EOF
        # 设置重启引导项
        extlinux --once=reinstall $extlinux_dir

        # 复制文件到 extlinux 工作目录
        if is_boot_in_separate_partition; then
            info "copying files to $extlinux_dir"
            cp_boot_files_to_dir "$extlinux_dir"
        fi

    elif is_use_local_limine; then
        info limine
        echo "$target_cfg"

        # 添加条目
        del_empty_lines <<EOF | tee -a "$target_cfg"
$BOOT_ENTEY_START_MARK
/$(get_entry_name)
    protocol: linux
    path: boot():$vmlinuz
    $([ -n "$cmdline" ] && echo "cmdline: $cmdline")
$(for initrd in $initrds; do echo "    module_path: boot():$initrd"; done)
$BOOT_ENTEY_END_MARK
EOF

        # 设置默认
        sed -i "/^default_entry:/d" "$target_cfg"
        echo "default_entry: $(get_entry_name)" | insert_into_file "$target_cfg" head

        # 复制文件到 boot/limine 分区根目录
        if is_boot_in_separate_partition; then
            root_dir_of_boot_part=$(get_root_of_mount_point_for_path "$target_cfg")
            info "copying files to $root_dir_of_boot_part"
            cp_boot_files_to_dir "$root_dir_of_boot_part"
        fi

    else
        # cloudcone 从光驱的 grub 启动，再加载硬盘的 grub.cfg
        # menuentry "Grub 2" --id grub2 {
        #         set root=(hd0,msdos1)
        #         configfile /boot/grub2/grub.cfg
        # }

        # 加载后 $prefix 依然是光驱的 (hd96)/boot/grub
        # 导致找不到 $prefix 目录的 grubenv，因此读取不到 next_entry
        # 以下方法为 cloudcone 重新加载 grubenv

        # 需查找 2*2 个文件夹
        # 分区：系统 / boot
        # 文件夹：grub / grub2
        # shellcheck disable=SC2121,SC2154
        # cloudcone debian 能用但 ubuntu 模板用不了
        # ubuntu 模板甚至没显示 reinstall menuentry
        load_grubenv_if_not_loaded() {
            if ! [ -s $prefix/grubenv ]; then
                for dir in /boot/grub /boot/grub2 /grub /grub2; do
                    set grubenv="($root)$dir/grubenv"
                    if [ -s $grubenv ]; then
                        load_env --file $grubenv
                        if [ "${next_entry}" ]; then
                            set default="${next_entry}"
                            set next_entry=
                            save_env --file $grubenv next_entry
                        else
                            set default="0"
                        fi
                        return
                    fi
                done
            fi
        }

        # 生成 grub 配置
        # 实测 centos 7 lvm 要手动加载 lvm 模块
        info grub
        echo $target_cfg

        echo '### BEGIN reinstall.sh ###' >$target_cfg

        get_function_content load_grubenv_if_not_loaded >>$target_cfg

        # 原系统为 openeuler 云镜像，需要添加 --unrestricted，否则要输入密码
        del_empty_lines <<EOF | del_comment_lines | tee -a $target_cfg
set timeout_style=menu
set timeout=5
menuentry "$(get_entry_name)" --unrestricted {
    $(! is_in_windows && echo 'insmod lvm')
    $(is_os_in_btrfs && echo 'set btrfs_relative_path=n')
    # fedora efi 没有 load_video
    insmod all_video
    # set gfxmode=800x600
    # set gfxpayload=keep
    # terminal_output gfxterm 在 vultr 上会花屏
    # terminal_output console
    search --no-floppy --file --set=root $vmlinuz
    $linux_cmd $vmlinuz $cmdline
    $([ -n "$initrds" ] && echo "$initrd_cmd $initrds")
}
EOF
        echo '### END reinstall.sh ###' >>$target_cfg

        # 设置重启引导项
        if is_use_local_grub; then
            $grub-reboot "$(get_entry_name)"
        fi
    fi
fi

info 'info'
echo "$distro $releasever"

ssh_port=${ssh_port:-22}
rdp_port=${rdp_port:-3389}
web_port=${web_port:-80}

if $install_now; then
    info "install-now: no reboot needed"
elif [ "$distro" = netboot.xyz ] || [ "$distro" = talos ]; then
    :
elif [ "$distro" = alpine ] && [ "$hold" = 1 ]; then
    info "Alpine Live OS"
    echo "Username: $username"
    if [ -n "$ssh_keys" ]; then
        echo "Public Key: $ssh_keys"
    else
        echo "Password: $password"
    fi
    echo "SSH Port: $ssh_port"

elif [ "$distro" = fnos ]; then
    echo "Username: $username (During installation only)"
    if [ -n "$ssh_keys" ]; then
        echo "Public Key: $ssh_keys (During installation only)"
    else
        echo "Password: $password (During installation only)"
    fi
    echo "SSH Port: $ssh_port (During installation only)"
    echo "WEB: $(get_http_log_url) (During installation only)"

    echo
    show_fnos_tips

elif [ "$distro" = windows ]; then
    if is_administrator_username "$username"; then
        echo "Username: $username (Might vary on Windows, depends on system language)"
    else
        echo "Username: $username"
    fi
    echo "Password: $password"
    echo "RDP Port: $rdp_port"
    echo "SSH Port: $ssh_port (During installation only)"
    echo "WEB: $(get_http_log_url) (During installation only)"
    if [ "$keep_netconf" = 1 ] && is_found_ipv4_netconf; then
        echo "Network: $ipv4_addr via $ipv4_gateway (kept as static in Windows)"
    elif [ "$keep_netconf" = 1 ]; then
        echo "Network: dhcp (no ipv4 info found)"
    else
        echo "Network: dhcp"
    fi

elif [ "$distro" = dd ]; then
    echo "Username: $username (During installation only)"
    if [ -n "$ssh_keys" ]; then
        echo "Public Key: $ssh_keys (During installation only)"
    else
        echo "Password: $password (During installation only)"
    fi
    echo "SSH Port: $ssh_port (During installation only)"
    echo "WEB: $(get_http_log_url) (During installation only)"

    if [ -n "$cloud_data" ]; then
        echo "Cloud Data: $cloud_data"
        echo "Cloud Data Files: $cloud_data_files"
    else
        echo
        show_dd_tips
    fi
else
    # 普通 linux
    echo "Username: $username"
    if [ -n "$ssh_keys" ]; then
        echo "Public Key: $ssh_keys"
    else
        echo "Password: $password"
    fi
    echo "SSH Port: $ssh_port"
    if [ -n "$hostname" ]; then
        echo "Hostname: $hostname"
    fi
    if [ -n "$dns" ]; then
        echo "DNS: $(echo $dns | tr ' ' ',')"
    fi
    if [ -n "$mirror_custom" ]; then
        echo "Mirror: $cn_mirror"
    fi
    echo "WEB: $(get_http_log_url) (During installation only)"
fi

if is_in_windows; then
    echo
    echo 'You can run this command to reboot:'
    echo 'shutdown /r /t 0'
fi

echo
if [ "$distro" = netboot.xyz ]; then
    warn false '********** 警告 Warning **********'
    warn false '重启后会进入 netboot.xyz。'
    warn false "如果要取消进入，请在重启前运行 \"$reinstall_____ reset\"。"
    warn false
    warn false 'Reboot will start netboot.xyz.'
    warn false "If you want to cancel entering, run \"$reinstall_____ reset\" before reboot."
    warn false '**********************************'

elif [ "$distro" = talos ]; then
    warn false '********** 警告 Warning **********'
    warn false '重启后会进入 Talos 维护模式，任何人都可连接，因此你需要尽快使用 "talosctl" 等工具连接并初始化系统'
    warn false "如果要取消进入，请在重启前运行 \"$reinstall_____ reset\"。"
    warn false
    warn false 'Reboot will start Talos Maintenance Mode. Anyone can connect. So you need to connect and initialize the system using tools like "talosctl" as soon as possible.'
    warn false "If you want to cancel entering, run \"$reinstall_____ reset\" before reboot."
    warn false '**********************************'

elif [ "$distro" = alpine ] && [ "$hold" = 1 ]; then
    warn false '********** 警告 Warning **********'
    warn false '重启后会进入 Alpine Live OS。'
    warn false "如果要取消进入，请在重启前运行 \"$reinstall_____ reset\"。"
    warn false
    warn false 'Reboot will start Alpine Live OS.'
    warn false "If you want to cancel entering, run \"$reinstall_____ reset\" before reboot."
    warn false '**********************************'

elif [ "$hold" = 1 ]; then
    warn false '********** 警告 Warning **********'
    warn false '重启后会进入安装环境，不会自动重装。'
    warn false "如果要取消进入，请在重启前运行 \"$reinstall_____ reset\"。"
    warn false
    warn false 'Reboot will start the installation environment, will not automatically reinstall.'
    warn false "If you want to cancel entering, run \"$reinstall_____ reset\" before reboot."
    warn false '**********************************'

else
    warn false '********** 警告 Warning **********'
    warn false '重启后会自动开始重装。'
    warn false '这将清除主硬盘的所有数据，包括所有分区！！！'
    warn false "如果要取消重装，请在重启前运行 \"$reinstall_____ reset\"。"
    warn false
    warn false 'Reboot will start the automatic reinstallation.'
    warn false 'THIS WILL ERASE ALL DATA ON THE MAIN DISK, INCLUDING ALL PARTITIONS!!!'
    warn false "If you want to cancel the reinstallation, run \"$reinstall_____ reset\" before reboot."
    warn false '**********************************'
fi
echo

# --install-now：不 reboot，直接 kexec 进入中间系统
if $install_now; then
    info "install-now: switching to the installation environment"
    kexec -e
    error_and_exit "kexec -e failed, please reboot manually."
fi
