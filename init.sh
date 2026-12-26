#!/usr/bin/env bash
# 求生之路 2 多实例管理器 | Debian / Ubuntu amd64
set -Eeu -o pipefail
umask 022
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
base=/var/lib/l4d2-manager
image=l4d2-manager:bookworm
export DOCKER_HOST=unix:///var/run/docker.sock
unset DOCKER_CONTEXT
fail(){ echo "错误：$*" >&2; exit 1; }
ask(){ read -r -p "$1" "$2" || exit 1; }
backend(){
    ask '1. Docker（缺少时自动安装）  2. 本机  请选择：' b
    case $b in
        1) kind=docker ;;
        2) kind=local ;;
        *) fail 请选择1或2 ;;
    esac
}
mirror=
quick=no
read_source(){
    mirror=
    if [[ -f $base/$kind.source ]]; then read -r mirror < "$base/$kind.source"; fi
    case $mirror in mirrors.tencent.com|mirrors.tencentyun.com|'') ;; *) fail 镜像配置异常 ;; esac
}
save_source(){ echo "$mirror" > "$base/$kind.source"; }
local_source(){
    local file backup=$base/apt-original tmp changed=no
    install -d -m 700 "$backup"
    tmp=$(mktemp -d)
    for file in /etc/apt/sources.list /etc/apt/sources.list.d/*.{list,sources}; do
        [[ -f $file && ! -L $file ]] || continue
        if [[ -z $mirror ]]; then
            [[ -f $backup$file ]] || continue
        else
            grep -Eq 'https?://([a-zA-Z0-9.-]+\.)?(debian\.org|ubuntu\.com|tencent\.com|tencentyun\.com|aliyun\.com|tuna\.tsinghua\.edu\.cn|ustc\.edu\.cn|huaweicloud\.com)/(ubuntu|debian|debian-security)(/|[[:space:]]|$)' "$file" || continue
        fi
        cp -a --parents "$file" "$tmp/"
        if [[ ! -f $backup$file ]]; then cp -a --parents "$file" "$backup/"; fi
        if [[ -z $mirror ]]; then
            cp -a "$backup$file" "$file"
        else
            sed -Ei "s@https?://([a-zA-Z0-9.-]+\.)?(debian\.org|ubuntu\.com|tencent\.com|tencentyun\.com|aliyun\.com|tuna\.tsinghua\.edu\.cn|ustc\.edu\.cn|huaweicloud\.com)/(ubuntu|debian-security|debian)(/|[[:space:]]|$)@http://$mirror/\3\4@g" "$file"
        fi
        changed=yes
    done
    if [[ $changed == yes ]]; then
        if ! apt-get -o APT::Update::Error-Mode=any update; then
            cp -a "$tmp/etc/apt/." /etc/apt/
            echo '更新失败，已还原本次改动。'
            rm -rf -- "$tmp"
            return 1
        fi
        echo "系统源已持久修改。原始备份：$backup"
    elif [[ -n $mirror ]]; then
        fail '未识别可修改的标准 Debian/Ubuntu 源，请选择 3 保留原配置'
    fi
    rm -rf -- "$tmp"
}
choose_sources(){
    local m
    read_source
    echo "当前 $kind 依赖源：${mirror:-原有源}。本机换源会持续影响系统 APT，Docker 换源仅影响游戏镜像。"
    ask '1. 腾讯云公网  2. 腾讯云内网（仅 CVM）  3. 恢复原源  回车沿用：' m
    case $m in
        1) mirror=mirrors.tencent.com ;;
        2) mirror=mirrors.tencentyun.com ;;
        3) mirror= ;;
        '') return 0 ;;
        *) fail 无效镜像选项 ;;
    esac
    if [[ $kind == local ]]; then local_source; save_source; fi
}
choose_quick(){
    local q
    ask '使用原 init.sh 的第三方 GitHub 代理和 SteamCMD 快速包？仅在信任来源时开启 [y/N]：' q
    case $q in y|Y|1) quick=yes ;; *) quick=no ;; esac
}
engine(){
    if ! command -v docker >/dev/null; then
        echo "正在安装 Docker ..."
        apt-get update
        apt-get install -y docker.io
        if ! command -v docker >/dev/null; then apt-get install -y docker-cli; fi
    fi
    if ! docker info >/dev/null 2>&1; then
        systemctl enable --now docker
        docker info >/dev/null || fail "Docker 服务不可用，请检查 systemctl status docker"
    fi
}
deps(){
    if [[ $kind == docker ]]; then
        engine
        local context
        context=$(mktemp -d)
        if [[ ! -s /etc/ssl/certs/ca-certificates.crt ]]; then
            apt-get update
            apt-get install -y ca-certificates
        fi
        cp /etc/ssl/certs/ca-certificates.crt "$context/ca-certificates.crt"
        docker build --build-arg "MIRROR=$mirror" -t "$image" -f - "$context" <<'BUILD'
FROM debian:bookworm-slim
ARG MIRROR
COPY ca-certificates.crt /etc/ssl/certs/ca-certificates.crt
RUN set -e; \
    install_deps() { apt-get -o APT::Update::Error-Mode=any update && apt-get install -y --no-install-recommends ca-certificates curl tar gzip lib32gcc-s1 lib32stdc++6 lib32z1 libc6-i386; }; \
    src=/etc/apt/sources.list.d/debian.sources; \
    if [ -n "$MIRROR" ] && [ -f "$src" ]; then \
        sed -i "s|deb.debian.org|$MIRROR|g; s|security.debian.org|$MIRROR|g" "$src"; \
        install_deps; \
    else install_deps; fi; \
    rm -rf /var/lib/apt/lists/*
WORKDIR /data
BUILD
        rm -f "$context/ca-certificates.crt"
        rmdir "$context"
        save_source
    else
        apt-get update
        apt-get install -y ca-certificates curl tar gzip lib32gcc-s1 lib32stdc++6 lib32z1 libc6-i386
    fi
}
# 每个实例一个可编辑的 Bash 配置文件。只解析固定字段，绝不 source。
home_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
make_config(){
    local file="$home_dir/$id sever.sh"
    if [[ -e $file || -L $file ]]; then echo "文件已存在，未覆盖：$file"; return 1; fi
    (set -C; cat > "$file" <<CFG
#!/usr/bin/env bash
# L4D2-ID=$id
# 保留上面的编号。修改双引号里的值，保存后运行主菜单 init.sh 即可。
# NAME 是菜单和文件名，游戏大厅名称由 server.cfg 中的 hostname 控制。
NAME="$id sever"
PORT="$port"
MAP="c2m1_highway"
MODE="coop"
CFG_FILE="server.cfg"
TICKRATE="30"
# 可选启动参数，用空格分隔，例如 -nobreakpad -noassert
EXTRA="-nobreakpad -noassert"
CFG
    ) || return 1
    echo "已生成 $file"
}
parse_config(){
    local line key val target other oldport=$port
    local -A values=()
    while IFS= read -r line || [[ -n $line ]]; do
        line=${line%$'\r'}
        [[ $line == '#'* || -z $line ]] && continue
        if [[ $line =~ ^(NAME|PORT|MAP|MODE|CFG_FILE|TICKRATE|EXTRA)=\"([^\"]*)\"$ ]]; then
            key=${BASH_REMATCH[1]}; val=${BASH_REMATCH[2]}
            values[$key]=$val
        else echo '请保留 KEY="值" 格式'; return 1; fi
    done < "$1"
    local title=${values[NAME]-} newport=${values[PORT]-} map=${values[MAP]-} mode=${values[MODE]-} cfg=${values[CFG_FILE]-} tick=${values[TICKRATE]-} extra=${values[EXTRA]-}
    [[ -n $title && $title != .* && $title != */* && $title != *\\* && $title != *[[:cntrl:]]* && $title != ' '* && $title != *' ' && ${#title} -le 60 ]] || { echo 名称无效; return 1; }
    [[ $newport =~ ^[1-9][0-9]{3,4}$ ]] && ((newport>=1024 && newport<=65535)) || { echo 端口无效; return 1; }
    [[ $map =~ ^[a-zA-Z0-9_-]+$ && $mode =~ ^[a-zA-Z0-9_-]+$ && $cfg =~ ^[a-zA-Z0-9_-]+\.cfg$ && $tick =~ ^[1-9][0-9]{0,2}$ ]] || { echo 启动配置无效; return 1; }
    [[ $extra =~ ^[a-zA-Z0-9_+.=:,\ -]*$ && ! " $extra " =~ [[:space:]](-port|-game|\+hostport|-ip|\+map|-tickrate|\+servercfgfile|\+mp_gamemode)([[:space:]]|$) ]] || { echo 附加参数无效; return 1; }
    target="$home_dir/$title.sh"
    if [[ $1 != "$target" && ( -e $target || -L $target ) ]]; then echo "重名，未覆盖 $target"; return 1; fi
    if [[ $newport != "$oldport" ]]; then
        for other in "$base"/*/meta; do
            if [[ $other != "$dir/meta" ]] && grep -q " $newport$" "$other"; then echo "端口 $newport 已分配"; return 1; fi
        done
        if ss -H -lntu | awk '{print $5}' | grep -E ":$newport$" >/dev/null; then echo 端口已占用; return 1; fi
    fi
    if [[ $1 != "$target" ]]; then
        mv -n -- "$1" "$target" && [[ ! -e $1 ]] || return 1
        echo "已改名：$title.sh"
    fi
    printf '%s\n' "$title" "$map" "$mode" "$cfg" "$tick" "$extra" > "$dir/next" || return 1
    if ! cmp -s "$dir/next" "$dir/settings" || [[ $oldport != "$newport" ]]; then
        touch "$dir/changed" || return 1
        echo "$kind $newport" > "$dir/meta" || return 1
        mv "$dir/next" "$dir/settings" || return 1
        echo "$title 已同步，端口 $newport，启动参数下次启动生效。"
    else rm -f "$dir/next"; fi
}
sync_configs(){
    local f t file header marker
    local -A paths=()
    for file in "$home_dir"/*.sh; do
        [[ -f $file && ! -L $file ]] || continue
        { IFS= read -r header && IFS= read -r marker; } < "$file" || continue
        [[ ${marker%$'\r'} =~ ^#\ L4D2-ID=([1-9][0-9]*)$ ]] || continue
        t=${BASH_REMATCH[1]}
        if [[ -n ${paths[$t]-} ]]; then paths[$t]=duplicate; else paths[$t]=$file; fi
    done
    for f in "$base"/*/meta; do
        [[ -f $f ]] || continue
        t=${f%/*}
        load "${t##*/}"
        file=${paths[$id]-}
        if [[ $file == duplicate ]]; then echo "实例 $id 的配置重复，已跳过"; continue; fi
        if [[ -z $file ]]; then
            if [[ -f $dir/settings ]]; then echo "未找到 $label 的脚本，沿用上次配置"; continue; fi
            make_config || continue
            file="$home_dir/$id sever.sh"
        fi
        parse_config "$file" || echo "$file 配置未应用，沿用原设置"
    done
}


load(){
    id=$1
    dir=$base/$id
    read -r kind port < "$dir/meta"
    user=l4g$id
    name=l4d2-$id
    data=$dir/data
    if [[ -f $dir/location ]]; then read -r data < "$dir/location"; fi
    unit=$name.service
    local settings=("$id sever" c2m1_highway coop server.cfg 30 "-nobreakpad -noassert")
    if [[ -f $dir/settings ]]; then mapfile -t settings < "$dir/settings"; fi
    label=${settings[0]}
    args=(-game left4dead2 -console -norestart -strictportbind -ip 0.0.0.0 -port "$port" +map "${settings[1]}" +mp_gamemode "${settings[2]}" +servercfgfile "${settings[3]}" -tickrate "${settings[4]}")
    local more=()
    read -ra more <<< "${settings[5]}"
    args+=("${more[@]}")
}
choose_location(){
    i=1
    while [[ -e $base/$i ]] || getent passwd "l4g$i" >/dev/null || [[ -e /etc/systemd/system/l4d2-$i.service ]]; do ((i+=1)); done
    local parent
    while :; do
        ask "安装到哪个新目录？输入宿主机绝对路径，如 /srv/l4d2-$i，回车使用 $base/$i/data：" destination
        [[ -n $destination ]] || return 0
        destination=${destination%/}
        if [[ ! $destination =~ ^/[a-zA-Z0-9_./-]+$ || $destination == *//* || /$destination/ == */../* || /$destination/ == */./* ]]; then
            echo '请输入绝对路径，仅使用英文、数字、点、横线或下划线。'; continue
        fi
        if [[ $destination == "$base/$i/data" ]]; then return 0; fi
        if [[ -e $destination || -L $destination || $destination == "$base"/* ]]; then
            echo '请指定一个尚不存在的独立目录，不会覆盖已有文件。'; continue
        fi
        parent=$(dirname -- "$destination")
        while [[ ! -e $parent && ! -L $parent ]]; do parent=$(dirname -- "$parent"); done
        if [[ ! -d $parent || $(realpath -e -- "$parent") != "$parent" ]] || ! runuser -u nobody -- test -x "$parent"; then
            echo '父目录含软链接或普通用户无法进入，请选择其他位置，例如 /srv/l4d2-1。'; continue
        fi
        return 0
    done
}
allocate(){
    port=27015
    while grep -qs " $port$" "$base"/*/meta || ss -H -lntu | awk '{print $5}' | grep -E ":$port$" >/dev/null; do
        ((port+=1))
        ((port<65535)) || fail 端口不足
    done
    local destination=${destination:-$base/$i/data}
    install -d -m 755 "$base/$i"
    mkdir -p -- "$(dirname -- "$destination")"
    mkdir -m 700 -- "$destination" || fail 目录已存在，请重新选择
    useradd -M -d "$destination" -s /usr/sbin/nologin "l4g$i"
    chown "l4g$i" "$destination"
    printf '%s\n' "$destination" > "$base/$i/location"
    echo "$kind $port" > "$base/$i/meta"
    load "$i"
    echo "安装目录：$data，游戏文件：$data/game"
    echo "已创建 $name ($kind)，端口 $port。中断后可用 6 继续下载。"
}
running(){
    if [[ $kind == docker ]]; then
        [[ $(docker inspect -f '{{.State.Running}}' "$name" 2>/dev/null) == true ]]
    else
        systemctl is-active --quiet "$unit"
    fi
}
listing(){
    ids=()
    for f in "$base"/*/meta; do
        [[ -f $f ]] || continue
        t=${f%/*}
        load "${t##*/}"
        ids+=("$id")
        state=已停止
        if [[ $kind == docker ]] && ! docker info >/dev/null 2>&1; then state=Docker不可用
        elif running; then state=运行中
        elif [[ ! -f $dir/ready ]]; then state=下载未完成
        fi
        if [[ $state == 运行中 && -f $dir/changed ]]; then state=运行中，显示新配置，待重启; fi
        printf '%d. %s  [%s]  端口 %s  %s\n' "${#ids[@]}" "$label" "$kind" "$port" "$state"
    done
    if (( ! ${#ids[@]} )); then echo '暂无实例，请先选 0。'; fi
}
pick(){
    listing
    (( ${#ids[@]} )) || exit 0
    ask '选择服务器序号（0 返回）：' n
    [[ $n != 0 ]] || exit 0
    [[ $n =~ ^[1-9][0-9]{0,5}$ ]] && ((n<=${#ids[@]})) || fail 序号无效
    load "${ids[n-1]}"
    if [[ $kind == docker ]]; then engine; fi
    echo "当前服务器：$label，数据目录：$data/game"
}
# 以下操作始终使用实例独立的非 root 用户
download(){
    mkdir -p steamcmd game .steam/sdk32
    local proxy=https://v4.gh-proxy.org/github.com/apples1949/SteamCmdLinuxFile/releases/download/steamcmd-latest
    local china=https://cdn.steamchina.eccdnx.com/client/installer/steamcmd_linux.tar.gz
    local global=https://steamcdn-a.akamaihd.net/client/installer/steamcmd_linux.tar.gz
    local temp url ready=no
    local urls=("$china" "$global")
    if [[ $2 == yes ]]; then urls=("$proxy/steamcmd_linux.tar.gz" "${urls[@]}"); fi
    temp=$(mktemp -d "$PWD/.download.XXXXXXXX")
    if [[ ! -x steamcmd/steamcmd.sh ]]; then
        for url in "${urls[@]}"; do
            echo "正在获取 SteamCMD：$url"
            mkdir "$temp/client"
            if curl -fSL --connect-timeout 10 -m 180 "$url" -o "$temp/client.tar.gz" &&
               tar -xzf "$temp/client.tar.gz" -C "$temp/client" &&
               [[ -x $temp/client/steamcmd.sh && -x $temp/client/linux32/steamcmd ]]; then
                cp -a "$temp/client/." steamcmd/
                ready=yes
                break
            fi
            echo '下载或解包失败，尝试下一来源。'
            rm -rf -- "$temp/client"
        done
        if [[ $ready != yes ]]; then rm -rf -- "$temp"; echo 'SteamCMD 下载失败'; exit 1; fi
    fi
    if [[ $2 == yes ]]; then
        echo '正在获取 SteamCMD 快速更新包 ...'
        mkdir "$temp/package"
        if curl -fSL --connect-timeout 10 -m 300 "$proxy/package.tar.gz" -o "$temp/package.tar.gz" &&
           tar -xzf "$temp/package.tar.gz" -C "$temp/package" &&
           [[ -n $(ls -A "$temp/package") ]]; then
            if [[ -e steamcmd/package ]]; then mv steamcmd/package "$temp/previous"; fi
            if mv "$temp/package" steamcmd/package; then
                echo '快速更新包已经就绪。'
            else
                if [[ -d $temp/previous ]]; then mv "$temp/previous" steamcmd/package; fi
                echo '无法应用快速包，继续常规更新。'
            fi
        else
            echo '快速包不可用，保留已有缓存并继续常规更新。'
        fi
    fi
    rm -rf -- "$temp"
    local login=anonymous extra=()
    [[ -x game/srcds_run ]] || extra=(validate)
    while :; do
        if ./steamcmd/steamcmd.sh +force_install_dir "$PWD/game" +login "$login" +app_update 222860 "${extra[@]}" +quit 2>&1 | tee steam-result.log &&
           grep -Eq "Success! App '222860' (fully installed|already up to date)" steam-result.log &&
           [[ -x game/srcds_run && -f game/srcds_linux && -d game/left4dead2 ]]; then break; fi
        read -r -p '下载失败。输入 Steam 用户名由 SteamCMD 交互登录，回车取消：' login
        [[ $login =~ ^[A-Za-z0-9_]+$ ]] || exit 1
    done
    ln -sfn "$PWD/steamcmd/linux32/steamclient.so" .steam/sdk32/steamclient.so
    mkdir -p game/left4dead2/cfg
    cfg=game/left4dead2/cfg/server.cfg
    if [[ ! -e $cfg ]]; then printf 'hostname "%s"\nsv_lan 0\n' "$1" > "$cfg"; fi
}
platform(){
    cd game/left4dead2
    for spec in 'https://mms.alliedmods.net/mmsdrop/1.12 mmsource' 'https://sm.alliedmods.net/smdrop/1.12 sourcemod'; do
        read -r url pkg <<< "$spec"
        file=$(curl -fsSL --retry 3 "$url/$pkg-latest-linux")
        [[ $file =~ ^[a-zA-Z0-9._-]+-linux\.tar\.gz$ ]] || exit 1
        curl -fSL --retry 3 "$url/$file" -o "$HOME/$pkg.tar.gz"
        tar xzf "$HOME/$pkg.tar.gz"
    done
    if [[ ! -s addons/metamod.vdf ]]; then
        printf '"Plugin"\n{\n "file" "addons/metamod/bin/server"\n}\n' > addons/metamod.vdf
    fi
}
worker(){
    local code
    code="$(declare -f "$1")"$'\n'"$1 $name $quick"
    if [[ $kind == docker ]]; then
        local tty=(-i)
        if [[ -t 0 && -t 1 ]]; then tty+=(-t); fi
        docker run --rm "${tty[@]}" --name "$name-setup" --user "$(id -u "$user"):$(id -g "$user")" -e HOME=/data -v "$data:/data" "$image" bash -e -o pipefail -c "$code"
    else
        (cd "$data"; runuser -u "$user" -- env HOME="$data" bash -e -o pipefail -c "$code")
    fi
}
prepare_launch(){
    if [[ $kind == local ]]; then
        cat > "/etc/systemd/system/$unit" <<UNIT
[Unit]
Description=Left 4 Dead 2 $name
After=network.target
[Service]
User=$user
Environment=HOME=$data
WorkingDirectory=$data/game
ExecStart=$data/game/srcds_run ${args[*]}
KillSignal=SIGINT
TimeoutStopSec=30
NoNewPrivileges=true
PrivateTmp=true
UNIT
        systemctl daemon-reload
    fi
    if [[ $kind == docker && -f $dir/changed ]] && docker container inspect "$name" >/dev/null 2>&1; then
        [[ $(docker inspect -f '{{index .Config.Labels "l4manager"}}' "$name") == "$dir" ]] || fail 容器名称冲突
        docker image inspect "$image" >/dev/null
        docker rm "$name"
    fi
    if [[ $kind == docker ]] && ! docker container inspect "$name" >/dev/null 2>&1; then
        docker create --init --name "$name" --label "l4manager=$dir" --user "$(id -u "$user"):$(id -g "$user")" -e HOME=/data -v "$data:/data" -w /data/game -p "$port:$port/udp" -p "$port:$port/tcp" "$image" ./srcds_run "${args[@]}"
    fi
    rm -f "$dir/changed"
}
sync_game(){
    worker download
    prepare_launch
    touch "$dir/ready"
    echo "$name 服务端下载或更新完成，端口 $port，配置文件 $data/game/left4dead2/cfg/server.cfg"
}
start_game(){
    [[ -f $dir/ready ]] || fail '下载未完成，请先选 6'
    if running; then echo 已在运行，若修改了设置请选择重启; return; fi
    if [[ -f $dir/changed ]]; then prepare_launch; fi
    if [[ $kind == docker ]]; then
        if docker container inspect "$name" >/dev/null 2>&1; then
            docker start "$name"
        else
            docker run -d --init --name "$name" --label "l4manager=$dir" --user "$(id -u "$user"):$(id -g "$user")" -e HOME=/data -v "$data:/data" -w /data/game -p "$port:$port/udp" -p "$port:$port/tcp" "$image" ./srcds_run "${args[@]}"
        fi
    else
        systemctl start "$unit"
    fi
    sleep 4
    running || fail '进程已退出，请选 11 查看日志'
    echo "$name 进程已启动，端口 $port。请用 11 查看地图加载情况。"
}
stop_game(){
    if running; then
        if [[ $kind == docker ]]; then docker stop -t 30 "$name"; else systemctl stop "$unit"; fi
        echo "$name 已停止"
    else echo 已停止; fi
}
plugin(){
    local p=$data/game/left4dead2/addons/sourcemod/plugins file k
    [[ -d $p ]] || fail '请先安装插件平台'
    if [[ $1 == 7 ]]; then
        ask '输入可信 .smx 插件在宿主机的绝对路径：' file
        [[ $file == /* && -f $file && ${file##*/} =~ ^[a-zA-Z0-9_.-]+\.smx$ ]] || fail 文件无效
        runuser -u "$user" -- bash -ec 'set -C; cat > "$1"' _ "$p/${file##*/}" < "$file"
    else
        local files=("$p"/*.smx)
        [[ -f ${files[0]} ]] || fail 没有插件
        for k in "${!files[@]}"; do printf '%d. %s\n' "$((k+1))" "${files[k]##*/}"; done
        ask '选择移至 disabled 目录的插件：' k
        [[ $k =~ ^[1-9][0-9]{0,5}$ ]] && ((k<=${#files[@]})) || fail 序号无效
        runuser -u "$user" -- mkdir -p "$p/disabled"
        runuser -u "$user" -- mv -- "${files[k-1]}" "$p/disabled/$(date +%s)-${files[k-1]##*/}"
    fi
}
action(){
    case $1 in
        0|1|2)
            backend
            if [[ $1 != 1 ]]; then choose_location; fi
            mirror=mirrors.tencent.com
            echo '默认永久切换至腾讯云公网 APT 源'
            if [[ $kind == local ]]; then local_source; save_source; fi
            if [[ $1 != 1 ]]; then choose_quick; fi
            if [[ $1 != 2 ]]; then deps
            elif [[ $kind == docker ]]; then
                engine
                deps
            fi
            if [[ $1 == 1 ]]; then echo 依赖已准备完成; return; fi
            command -v ss >/dev/null || apt-get install -y iproute2
            allocate
            sync_configs
            load "$i"
            sync_game
            echo '请选择 3 启动。' ;;
        12)
            backend
            choose_sources
            if [[ $kind == docker ]]; then
                deps
                tmp=$(mktemp -d)
                docker run --rm "$image" cat /etc/apt/sources.list.d/debian.sources > "$tmp/debian.sources"
                [[ -s $tmp/debian.sources ]] || fail 无法读取镜像源
                for f in "$base"/*/meta; do
                    [[ -f $f ]] || continue
                    t=${f%/*}
                    load "${t##*/}"
                    [[ $kind == docker ]] || continue
                    if [[ $(docker inspect -f '{{index .Config.Labels "l4manager"}}' "$name" 2>/dev/null || true) == "$dir" ]]; then
                        docker cp "$tmp/debian.sources" "$name:/etc/apt/sources.list.d/debian.sources"
                        echo "$name 已同步软件源"
                    fi
                done
                rm -rf -- "$tmp"
            fi ;;
        10) listing ;;
        3|4|5|6|7|8|9|11)
            pick
            if [[ $kind == docker ]] && docker container inspect "$name" >/dev/null 2>&1; then
                [[ $(docker inspect -f '{{index .Config.Labels "l4manager"}}' "$name") == "$dir" ]] || fail 容器名称冲突
            fi
            case $1 in
                3) start_game ;;
                4) stop_game ;;
                5) stop_game; start_game ;;
                6)
                    choose_quick
                    resume=no
                    if running; then
                        ask '更新需要停服，成功后自动启动。继续？[y/N] ' ok
                        [[ $ok == [yY] ]] || exit 0
                        resume=yes
                        stop_game
                    fi
                    sync_game
                    if [[ $resume == yes ]]; then start_game; fi ;;
                7|8|9)
                    if running; then fail 请先停止该服务器; fi
                    [[ -f $dir/ready ]] || fail 请先完成下载
                    if [[ $1 == 9 ]]; then worker platform; else plugin "$1"; fi
                    echo 操作完成 ;;
                11)
                    if [[ $kind == docker ]]; then docker logs --tail 100 "$name"
                    else journalctl --no-pager -u "$unit" -n 100; fi ;;
            esac ;;
        *) fail 无效选项 ;;
    esac
}
main(){
    [[ $EUID == 0 ]] || fail '请使用 sudo bash init.sh'
    [[ $(uname -m) == x86_64 && -f /etc/debian_version && -d /run/systemd/system ]] || fail '需要使用 systemd 的 Debian / Ubuntu x86_64'
    install -d -m 755 "$base"
    exec 9>"$base/manager.lock"
    flock -n 9 || fail 另一个管理任务正在执行
    sync_configs
    flock -u 9
    while :; do
        printf '\n===== 求生之路 2 · 多服管理 =====\n'
        printf '%s\n' ' 0. 一键安装依赖并下载服务端' ' 1. 仅安装依赖' ' 2. 新建实例并下载服务端' ' 3. 启动服务器' ' 4. 停止服务器' ' 5. 重启服务器' ' 6. 更新或续传服务端' ' 7. 安装 .smx 插件' ' 8. 卸载插件（保留备份）' ' 9. 安装 MetaMod 和 SourceMod' '10. 查看所有服务器' '11. 查看服务器日志' '12. 永久换源或恢复原源' ' q. 退出'
        read -r -p '选择：' op || break
        [[ $op != [qQ] ]] || break
        flock -n 9 || fail 另一个管理任务正在执行
        set +e
        (set -e; action "$op")
        rc=$?
        set -e
        flock -u 9
        if ((rc)); then echo '操作未完成，请检查上方提示。'; fi
    done
}
main
