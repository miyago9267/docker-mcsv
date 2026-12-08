#!/usr/bin/env bash
# mcsv entrypoint：解析版本、挑 Java、安裝 loader / modpack、最後 exec java。
# 所有邏輯都在這支，host 端的 mcsv.sh / mcsv.bat 只是 docker compose 的薄包裝。
set -euo pipefail

DATA=/data
STATE=$DATA/.mcsv
DEFAULTS=/opt/mcsv/defaults
JAVA_ROOT=/opt/java
UA="mcsv-launcher (docker)"

log() { echo "[mcsv] $*" >&2; }
die() { log "ERROR: $*"; exit 1; }

[ -w "$DATA" ] || die "$DATA is not writable by uid $(id -u). chown the host data dir to that uid:gid (or set UID/GID in .env)."
export HOME=$STATE/home
mkdir -p "$STATE" "$HOME" "$STATE/cache"
cd "$DATA"

# ---------------------------------------------------------------- helpers

fetch() { # url dest
    curl -fsSL --retry 3 --retry-delay 2 -A "$UA" -o "$2" "$1" || die "download failed: $1"
}
jget() { # url -> stdout (json)
    curl -fsSL --retry 3 --retry-delay 2 -A "$UA" "$1" || die "request failed: $1"
}
url_ok() { curl -fsSL -A "$UA" -o /dev/null -r 0-0 "$1" 2>/dev/null; }

check_hash() { # file algo(sha1|sha256|sha512) expected
    local actual
    actual=$("${2}sum" "$1" | cut -d' ' -f1)
    [ "$actual" = "$3" ]
}

# 路徑必須是相對路徑、不含 ..、反斜線，且解析後仍在 /data 底下
safe_rel() {
    case "$1" in
        "" | /* | *\\* | .. | ../* | */.. | */../*) return 1 ;;
    esac
    [[ $1 != *$'\n'* ]] || return 1
    [[ $(realpath -m -- "$DATA/$1") == "$DATA"/* ]]
}

# 讀 args 檔：略過 # 整行註解，以空白切成 token，一行一個
read_args() { # file
    grep -vE '^[[:space:]]*#' "$1" | tr -s '[:space:]' '\n' | grep -v '^$' || true
}

# ---------------------------------------------------------------- Java

pick_java() { # wanted major -> prints major of the installed runtime to use
    local want=$1 v best=""
    for v in $(command ls "$JAVA_ROOT" | sort -n); do
        [ -x "$JAVA_ROOT/$v/bin/java" ] || continue
        best=$v
        if [ "$v" -ge "$want" ]; then
            echo "$v"
            return
        fi
    done
    [ -n "$best" ] || die "no Java runtime found in $JAVA_ROOT"
    log "WARN: Java $want required but only up to $best installed; using $best"
    echo "$best"
}

java_bin() { echo "$JAVA_ROOT/$1/bin/java"; }

# ---------------------------------------------------------------- Mojang

MANIFEST=""
manifest() {
    [ -n "$MANIFEST" ] || MANIFEST=$(jget https://piston-meta.mojang.com/mc/game/version_manifest_v2.json)
    printf '%s' "$MANIFEST"
}

release_ids() { manifest | jq -r '.versions[] | select(.type=="release") | .id'; }

mojang_version_json() { # exact id
    local url
    url=$(manifest | jq -r --arg v "$1" '.versions[] | select(.id==$v) | .url')
    [ -n "$url" ] || die "unknown Minecraft version: $1"
    jget "$url"
}

# ---------------------------------------------------------------- loader version resolvers
# 每個 resolver 成功時印出解析後的 loader version，失敗時回傳非 0（不 die，方便 latest 往回找）

FORGE_PROMOS=""
forge_resolve() { # mc lv_req
    local mc=$1 req=$2 v=""
    [ -n "$FORGE_PROMOS" ] || FORGE_PROMOS=$(jget https://files.minecraftforge.net/net/minecraftforge/forge/promotions_slim.json)
    case "$req" in
        latest) v=$(jq -r --arg k "$mc-latest" '.promos[$k] // empty' <<<"$FORGE_PROMOS") ;;
        recommended | "")
            v=$(jq -r --arg k "$mc-recommended" '.promos[$k] // empty' <<<"$FORGE_PROMOS")
            [ -n "$v" ] || v=$(jq -r --arg k "$mc-latest" '.promos[$k] // empty' <<<"$FORGE_PROMOS")
            ;;
        *) v=${req#"$mc"-} ;;
    esac
    [ -n "$v" ] || return 1
    echo "$v"
}

NEO_VERSIONS=""
neoforge_prefix() { # mc -> version prefix (e.g. 1.21.4 -> 21.4.)
    local mc=$1 a b c
    IFS=. read -r a b c <<<"$mc"
    c=${c:-0}
    if [ "$a" = 1 ]; then
        echo "$b.$c."
    else # 年份制版本 (26.1 / 26.1.2 ...)
        echo "$a.$b.$c."
    fi
}

neoforge_resolve() { # mc lv_req
    local mc=$1 req=$2 prefix list v
    if [ "$mc" = 1.20.1 ]; then # 1.20.1 的 NeoForge 還在舊的 net/neoforged/forge
        case "$req" in
            latest | recommended | "") ;;
            *) echo "${req#1.20.1-}"; return 0 ;;
        esac
        list=$(jget https://maven.neoforged.net/api/maven/versions/releases/net/neoforged/forge | jq -r '.versions[]' | grep '^1\.20\.1-' | sed 's/^1\.20\.1-//')
    else
        case "$req" in
            latest | recommended | "") ;;
            *) echo "$req"; return 0 ;;
        esac
        [ -n "$NEO_VERSIONS" ] || NEO_VERSIONS=$(jget https://maven.neoforged.net/api/maven/versions/releases/net/neoforged/neoforge | jq -r '.versions[]')
        prefix=$(neoforge_prefix "$mc")
        list=$(grep -F -- "$prefix" <<<"$NEO_VERSIONS" | grep "^${prefix//./\\.}" || true)
    fi
    [ -n "$list" ] || return 1
    v=$(grep -v -- '-' <<<"$list" | tail -n1 || true) # 優先穩定版
    [ -n "$v" ] || v=$(tail -n1 <<<"$list")
    echo "$v"
}

FABRIC_GAMES=""
QUILT_GAMES=""

# 解析 MC 版本：latest / latest-snapshot / 精確 id。loader 不同，"latest" 的意義也不同
resolve_mc() { # mc_req loader lv_req
    local req=$1 loader=$2 lvreq=$3 id
    case "$req" in
        latest-snapshot)
            manifest | jq -r '.latest.snapshot'
            ;;
        latest | "")
            case "$loader" in
                vanilla) manifest | jq -r '.latest.release' ;;
                fabric)
                    [ -n "$FABRIC_GAMES" ] || FABRIC_GAMES=$(jget https://meta.fabricmc.net/v2/versions/game)
                    jq -r '[.[] | select(.stable)][0].version' <<<"$FABRIC_GAMES"
                    ;;
                quilt)
                    [ -n "$QUILT_GAMES" ] || QUILT_GAMES=$(jget https://meta.quiltmc.org/v3/versions/game)
                    jq -r '[.[] | select(.stable)][0].version' <<<"$QUILT_GAMES"
                    ;;
                forge | neoforge)
                    for id in $(release_ids); do
                        if "${loader}_resolve" "$id" "$lvreq" >/dev/null 2>&1; then
                            echo "$id"
                            return
                        fi
                    done
                    die "no $loader build found for any release"
                    ;;
            esac
            ;;
        *) echo "$req" ;;
    esac
}

# ---------------------------------------------------------------- loader installers

clean_loader_files() {
    rm -f "$DATA/server.jar" "$DATA/fabric-server-launch.jar" "$DATA/quilt-server-launch.jar"
}

install_vanilla() { # mc
    local vj url sha
    vj=$(mojang_version_json "$1")
    url=$(jq -r '.downloads.server.url // empty' <<<"$vj")
    sha=$(jq -r '.downloads.server.sha1 // empty' <<<"$vj")
    [ -n "$url" ] || die "Minecraft $1 has no server download"
    log "downloading vanilla server $1"
    fetch "$url" "$DATA/server.jar.tmp"
    check_hash "$DATA/server.jar.tmp" sha1 "$sha" || die "sha1 mismatch for vanilla server.jar"
    mv "$DATA/server.jar.tmp" "$DATA/server.jar"
}

install_fabric() { # mc lv
    local inst
    inst=$(jget https://meta.fabricmc.net/v2/versions/installer | jq -r '[.[] | select(.stable)][0].version')
    log "downloading fabric server launcher (mc $1, loader $2, installer $inst)"
    fetch "https://meta.fabricmc.net/v2/versions/loader/$1/$2/$inst/server/jar" "$DATA/fabric-server-launch.jar"
}

install_quilt() { # mc lv java
    local inst jar
    inst=$(jget https://meta.quiltmc.org/v3/versions/installer | jq -r '.[0].url')
    jar=$STATE/cache/quilt-installer.jar
    fetch "$inst" "$jar"
    log "running quilt installer (mc $1, loader $2)"
    "$(java_bin "$3")" -jar "$jar" install server "$1" "$2" --download-server --install-dir="$DATA" \
        >"$STATE/installer.log" 2>&1 || { tail -n 40 "$STATE/installer.log" >&2; die "quilt installer failed"; }
}

# forge / neoforge 共用：下載 installer、執行 --installServer
run_forge_installer() { # url java
    local jar=$STATE/cache/loader-installer.jar j
    j=$(java_bin "$2")
    fetch "$1" "$jar"
    log "running installer (this downloads libraries, may take a few minutes)"
    if ! "$j" -jar "$jar" --installServer >"$STATE/installer.log" 2>&1; then
        "$j" -jar "$jar" --install-server >"$STATE/installer.log" 2>&1 \
            || { tail -n 40 "$STATE/installer.log" >&2; die "installer failed"; }
    fi
    rm -f "$DATA"/installer.log "$DATA"/*-installer.jar.log
}

install_forge() { # mc lv java
    local base=https://maven.minecraftforge.net/net/minecraftforge/forge n
    for n in "$1-$2" "$1-$2-$1"; do # 舊版 maven 命名為 {mc}-{ver}-{mc}
        if url_ok "$base/$n/forge-$n-installer.jar"; then
            run_forge_installer "$base/$n/forge-$n-installer.jar" "$3"
            return
        fi
    done
    die "forge installer not found for $1-$2"
}

install_neoforge() { # mc lv java
    local url
    if [ "$1" = 1.20.1 ]; then
        url=https://maven.neoforged.net/releases/net/neoforged/forge/1.20.1-$2/forge-1.20.1-$2-installer.jar
    else
        url=https://maven.neoforged.net/releases/net/neoforged/neoforge/$2/neoforge-$2-installer.jar
    fi
    url_ok "$url" || die "neoforge installer not found: $url"
    run_forge_installer "$url" "$3"
}

# ---------------------------------------------------------------- modpacks

PACK_FILE=""
PACK_KIND=""
PACK_ROOT=""
PACK_MC=""
PACK_LOADER=""
PACK_LV=""
STAGE=$STATE/stage

# 保護清單：這些檔案已存在就不被 pack 覆蓋
protect_existing() { # staging root
    local root=$1 f
    for f in "$root"/server.properties "$root"/eula.txt "$root"/user_jvm_args.txt "$root"/ops.json \
        "$root"/whitelist.json "$root"/banned-*.json "$root"/usercache.json "$root"/world "$root"/world_*; do
        [ -e "$f" ] || [ -L "$f" ] || continue
        if [ -e "$DATA/${f#"$root"/}" ]; then rm -rf -- "$f"; fi
    done
}

# 把 staging 目錄的內容複製進 /data（先刪 symlink，並套用保護清單）
apply_tree() { # dir
    [ -d "$1" ] || return 0
    find "$1" -type l -delete
    protect_existing "$1"
    cp -a --no-preserve=ownership "$1/." "$DATA/"
}

loader_from_id() { # "forge-47.2.0" -> sets PACK_LOADER / PACK_LV
    case "$1" in
        forge-*) PACK_LOADER=forge; PACK_LV=${1#forge-} ;;
        neoforge-*) PACK_LOADER=neoforge; PACK_LV=${1#neoforge-} ;;
        fabric-*) PACK_LOADER=fabric; PACK_LV=${1#fabric-} ;;
        quilt-*) PACK_LOADER=quilt; PACK_LV=${1#quilt-} ;;
    esac
}

neoforge_to_mc() { # 21.1.172 -> 1.21.1 ; 21.0.5 -> 1.21 ; 26.1.2.130 -> 26.1.2
    local a b c
    IFS=. read -r a b c _ <<<"$1"
    if [ "$a" -lt 26 ] 2>/dev/null; then
        [ "${b:-0}" = 0 ] && echo "1.$a" || echo "1.$a.$b"
    else
        [ "${c:-0}" = 0 ] && echo "$a.$b" || echo "$a.$b.$c"
    fi
}

detect_cf_pack() { # root：從 manifest.json / variables.txt / 檔名猜 MC 與 loader
    local root=$1 f id k v name
    if [ -f "$root/manifest.json" ]; then
        PACK_MC=$(jq -r '.minecraft.version // empty' "$root/manifest.json" 2>/dev/null || true)
        id=$(jq -r '(.minecraft.modLoaders // []) | (map(select(.primary)) + .)[0].id // empty' "$root/manifest.json" 2>/dev/null || true)
        [ -z "$id" ] || loader_from_id "$id"
    fi
    if [ -z "$PACK_LOADER" ] && [ -f "$root/variables.txt" ]; then # 例如 ATM 系列的 server pack
        while IFS='=' read -r k v; do
            v=${v//\"/}
            v=${v%$'\r'}
            case "$k" in
                MINECRAFT_VERSION) PACK_MC=$v ;;
                MODLOADER) PACK_LOADER=${v,,} ;;
                MODLOADER_VERSION | FORGE_VERSION | NEOFORGE_VERSION | FABRIC_VERSION) PACK_LV=$v ;;
            esac
        done <"$root/variables.txt"
        [ "$PACK_LOADER" != "neo_forge" ] || PACK_LOADER=neoforge
    fi
    if [ -z "$PACK_LOADER" ]; then
        for f in "$root"/*.jar; do
            [ -e "$f" ] || continue
            name=$(basename "$f")
            if [[ $name =~ ^forge-([0-9][^-]*)-([0-9][0-9.]*)(-[0-9.]+)?(-installer|-universal|-shim)?\.jar$ ]]; then
                PACK_LOADER=forge; PACK_MC=${PACK_MC:-${BASH_REMATCH[1]}}; PACK_LV=${BASH_REMATCH[2]}
            elif [[ $name =~ ^neoforge-([0-9][0-9.]*)(-[A-Za-z0-9.+]+)?(-installer|-universal|-shim)?\.jar$ ]]; then
                PACK_LOADER=neoforge; PACK_LV=${BASH_REMATCH[1]}
            fi
        done
    fi
    if [ -z "$PACK_LOADER" ]; then
        f=$(find "$root/libraries/net/minecraftforge/forge" -maxdepth 1 -mindepth 1 -type d 2>/dev/null | head -n1 || true)
        if [ -n "$f" ]; then
            name=$(basename "$f"); PACK_LOADER=forge; PACK_MC=${PACK_MC:-${name%%-*}}; PACK_LV=${name#*-}
        fi
        f=$(find "$root/libraries/net/neoforged/neoforge" -maxdepth 1 -mindepth 1 -type d 2>/dev/null | head -n1 || true)
        if [ -n "$f" ]; then PACK_LOADER=neoforge; PACK_LV=$(basename "$f"); fi
    fi
    if [ -z "$PACK_LOADER" ] && [ -f "$root/fabric-server-launch.jar" ]; then PACK_LOADER=fabric; fi
    if [ -z "$PACK_LOADER" ] && [ -f "$root/quilt-server-launch.jar" ]; then PACK_LOADER=quilt; fi
    if [ "$PACK_LOADER" = neoforge ] && [ -z "$PACK_MC" ] && [ -n "$PACK_LV" ]; then
        PACK_MC=$(neoforge_to_mc "$PACK_LV")
    fi
}

# 取得 pack 檔、判斷類型、解壓到 staging，並設定 PACK_*。URL 的 pack 只在需要安裝時才下載
prepare_pack() {
    rm -rf "$STAGE"
    mkdir -p "$STAGE/x"
    case "$MODPACK" in
        http://* | https://*)
            PACK_FILE=$STATE/cache/pack.download
            log "downloading modpack $MODPACK"
            fetch "$MODPACK" "$PACK_FILE"
            ;;
        *) PACK_FILE=$PACK_LOCAL ;;
    esac
    unzip -q -o "$PACK_FILE" -d "$STAGE/x" || die "cannot unzip modpack"
    find "$STAGE/x" -type l -delete
    PACK_ROOT=$STAGE/x
    if [ -f "$PACK_ROOT/modrinth.index.json" ]; then
        PACK_KIND=mrpack
        PACK_MC=$(jq -r '.dependencies.minecraft // empty' "$PACK_ROOT/modrinth.index.json")
        local k
        for k in forge neoforge fabric-loader quilt-loader; do
            PACK_LV=$(jq -r --arg k "$k" '.dependencies[$k] // empty' "$PACK_ROOT/modrinth.index.json")
            if [ -n "$PACK_LV" ]; then PACK_LOADER=${k%-loader}; break; fi
        done
        [ -n "$PACK_LOADER" ] || PACK_LOADER=vanilla
    else
        PACK_KIND=curseforge-server
        # 單一巢狀頂層資料夾就往下一層
        local entries
        entries=$(find "$PACK_ROOT" -mindepth 1 -maxdepth 1 | wc -l)
        if [ "$entries" = 1 ] && [ -d "$(find "$PACK_ROOT" -mindepth 1 -maxdepth 1)" ]; then
            PACK_ROOT=$(find "$PACK_ROOT" -mindepth 1 -maxdepth 1)
        fi
        detect_cf_pack "$PACK_ROOT"
    fi
    log "modpack type=$PACK_KIND mc=${PACK_MC:-?} loader=${PACK_LOADER:-?} loader_version=${PACK_LV:-?}"
}

apply_mrpack() {
    local idx=$PACK_ROOT/modrinth.index.json path urls sha1 sha512 url ok tmp f
    # 移除上一版 pack 下載的檔案
    if [ -f "$STATE/pack-files.txt" ]; then
        while IFS= read -r f; do
            if safe_rel "$f"; then rm -f -- "$DATA/$f"; fi
        done <"$STATE/pack-files.txt"
    fi
    : >"$STATE/pack-files.txt.new"
    local total
    total=$(jq '[.files[] | select((.env.server // "required") != "unsupported")] | length' "$idx")
    log "downloading $total pack files"
    while IFS=$'\t' read -r path urls sha1 sha512; do
        safe_rel "$path" || die "unsafe path in modpack: $path"
        mkdir -p "$(dirname "$DATA/$path")"
        tmp=$DATA/$path.mcsv-tmp
        ok=""
        IFS='|' read -ra ulist <<<"$urls"
        for url in "${ulist[@]}"; do
            if curl -fsSL --retry 3 --retry-delay 2 -A "$UA" -o "$tmp" "$url" 2>/dev/null; then
                if [ "$sha512" != "-" ] && check_hash "$tmp" sha512 "$sha512"; then ok=1; break; fi
                if [ "$sha512" = "-" ] && [ "$sha1" != "-" ] && check_hash "$tmp" sha1 "$sha1"; then ok=1; break; fi
                log "WARN: hash mismatch from $url"
            fi
        done
        [ -n "$ok" ] || { rm -f "$tmp"; die "failed to download or verify $path"; }
        # sha1 也一併檢查
        if [ "$sha1" != "-" ] && ! check_hash "$tmp" sha1 "$sha1"; then rm -f "$tmp"; die "sha1 mismatch: $path"; fi
        mv "$tmp" "$DATA/$path"
        echo "$path" >>"$STATE/pack-files.txt.new"
    done < <(jq -r '.files[] | select((.env.server // "required") != "unsupported")
        | [.path, (.downloads | join("|")), (.hashes.sha1 // "-"), (.hashes.sha512 // "-")] | @tsv' "$idx")
    mv "$STATE/pack-files.txt.new" "$STATE/pack-files.txt"
    # overrides 先、server-overrides 後（後者蓋前者）
    apply_tree "$PACK_ROOT/overrides"
    apply_tree "$PACK_ROOT/server-overrides"
}

apply_cf_pack() {
    # 若 zip 同時含 client 風格 overrides，一併套用
    apply_tree "$PACK_ROOT/overrides"
    rm -rf "$PACK_ROOT/overrides"
    apply_tree "$PACK_ROOT"
}

# ---------------------------------------------------------------- main

: "${EULA:=false}"
: "${MC_VERSION:=}"
: "${LOADER:=}"
: "${LOADER_VERSION:=}"
: "${MODPACK:=}"
: "${MEMORY:=}"
: "${JVM_OPTS:=}"
: "${JAVA_VERSION:=}"
: "${CUSTOM_LAUNCH:=}"
: "${FORCE_REINSTALL:=false}"

[ "${EULA,,}" = true ] || die "EULA is not accepted. Set EULA=true (https://aka.ms/MinecraftEULA)."
LOADER=${LOADER,,}
case "$LOADER" in
    "" | vanilla | forge | neoforge | fabric | quilt) ;;
    *) die "unsupported LOADER '$LOADER' (vanilla|forge|neoforge|fabric|quilt)" ;;
esac

# modpack 的識別：本機檔用 sha256，URL 直接用 URL 字串（要更新請換 URL 或設 FORCE_REINSTALL=true）
PACK_ID=""
PACK_LOCAL=""
if [ -n "$MODPACK" ]; then
    case "$MODPACK" in
        http://* | https://*) PACK_ID="url:$MODPACK" ;;
        *)
            case "$MODPACK" in /*) PACK_LOCAL=$MODPACK ;; *) PACK_LOCAL=$DATA/$MODPACK ;; esac
            [ -f "$PACK_LOCAL" ] || die "MODPACK file not found: $PACK_LOCAL"
            PACK_ID="sha256:$(sha256sum "$PACK_LOCAL" | cut -d' ' -f1)"
            ;;
    esac
fi

REQ_KEY="$MC_VERSION|$LOADER|$LOADER_VERSION|$PACK_ID"
MARKER=$STATE/install.json

if [ "${FORCE_REINSTALL,,}" != true ] && [ -f "$MARKER" ] && [ "$(jq -r '.req' "$MARKER")" = "$REQ_KEY" ]; then
    MC=$(jq -r '.mc' "$MARKER")
    LOADER_EFF=$(jq -r '.loader' "$MARKER")
    LV=$(jq -r '.loader_version' "$MARKER")
    JAVA_MAJOR=$(jq -r '.java' "$MARKER")
    log "install marker matches (mc=$MC loader=$LOADER_EFF $LV); skipping install"
else
    log "installing (requested: mc=${MC_VERSION:-auto} loader=${LOADER:-auto} loader_version=${LOADER_VERSION:-auto} modpack=${MODPACK:-none})"
    if [ -n "$MODPACK" ]; then prepare_pack; fi

    # 優先序：env 明確指定 > pack 偵測 > 預設
    MC_REQ=${MC_VERSION:-$PACK_MC}
    LOADER_EFF=${LOADER:-$PACK_LOADER}
    LV_REQ=${LOADER_VERSION:-$PACK_LV}
    if [ -n "$MODPACK" ]; then
        [ -z "$MC_VERSION" ] || [ -z "$PACK_MC" ] || [ "$MC_VERSION" = "$PACK_MC" ] || log "WARN: MC_VERSION=$MC_VERSION overrides pack's $PACK_MC"
        [ -z "$LOADER" ] || [ -z "$PACK_LOADER" ] || [ "$LOADER" = "$PACK_LOADER" ] || log "WARN: LOADER=$LOADER overrides pack's $PACK_LOADER"
    fi
    SKIP_LOADER=""
    if [ -z "$LOADER_EFF" ]; then
        if [ -n "$CUSTOM_LAUNCH" ] && [ -z "$MC_REQ" ]; then
            SKIP_LOADER=1 # 純自訂啟動：不裝任何 loader
            LOADER_EFF=custom
        else
            LOADER_EFF=vanilla
        fi
    fi
    LV=""
    MC=""
    if [ -z "$SKIP_LOADER" ]; then
        MC_REQ=${MC_REQ:-latest}
        LV_REQ=${LV_REQ:-latest}
        MC=$(resolve_mc "$MC_REQ" "$LOADER_EFF" "$LV_REQ")
        [ -n "$MC" ] && [ "$MC" != null ] || die "cannot resolve Minecraft version '$MC_REQ'"
        case "$LOADER_EFF" in
            vanilla) LV=- ;;
            fabric)
                if [ "$LV_REQ" = latest ] || [ "$LV_REQ" = recommended ]; then
                    LV=$(jget https://meta.fabricmc.net/v2/versions/loader | jq -r '[.[] | select(.stable)][0].version')
                else LV=$LV_REQ; fi
                ;;
            quilt)
                if [ "$LV_REQ" = latest ] || [ "$LV_REQ" = recommended ]; then
                    LV=$(jget https://meta.quiltmc.org/v3/versions/loader | jq -r '([.[] | select(.version | test("-") | not)][0] // .[0]).version')
                else LV=$LV_REQ; fi
                ;;
            forge | neoforge) LV=$("${LOADER_EFF}_resolve" "$MC" "$LV_REQ") || die "no $LOADER_EFF version for Minecraft $MC ($LV_REQ)" ;;
        esac
        log "resolved: mc=$MC loader=$LOADER_EFF loader_version=$LV"
        want_java=8
        if [ -n "$JAVA_VERSION" ]; then
            want_java=$JAVA_VERSION
        else
            want_java=$(mojang_version_json "$MC" | jq -r '.javaVersion.majorVersion // 8')
        fi
    else
        want_java=${JAVA_VERSION:-21}
    fi
    JAVA_MAJOR=$(pick_java "$want_java")
    log "Java $JAVA_MAJOR selected (wanted $want_java)"

    # 套用 pack 內容
    if [ -n "$MODPACK" ]; then
        case "$PACK_KIND" in
            mrpack) apply_mrpack ;;
            *) apply_cf_pack ;;
        esac
        rm -rf "$STAGE"
    fi

    # 安裝 loader
    if [ -z "$SKIP_LOADER" ]; then
        clean_loader_files
        case "$LOADER_EFF" in
            vanilla) install_vanilla "$MC" ;;
            fabric) install_fabric "$MC" "$LV" ;;
            quilt) install_quilt "$MC" "$LV" "$(pick_java "$(( JAVA_MAJOR < 17 ? 17 : JAVA_MAJOR ))")" ;;
            forge) install_forge "$MC" "$LV" "$JAVA_MAJOR" ;;
            neoforge) install_neoforge "$MC" "$LV" "$JAVA_MAJOR" ;;
        esac
    fi

    jq -n --arg req "$REQ_KEY" --arg mc "$MC" --arg loader "$LOADER_EFF" --arg lv "$LV" \
        --arg pack "$PACK_ID" --arg java "$JAVA_MAJOR" \
        '{req:$req, mc:$mc, loader:$loader, loader_version:$lv, pack:$pack, java:($java|tonumber)}' >"$MARKER"
    log "install complete"
fi

# 預設檔：只在不存在時補上；eula 每次依 env 寫入
[ -e "$DATA/server.properties" ] || cp "$DEFAULTS/server.properties" "$DATA/server.properties"
[ -e "$DATA/user_jvm_args.txt" ] || cp "$DEFAULTS/user_jvm_args.txt" "$DATA/user_jvm_args.txt"
printf '# https://aka.ms/MinecraftEULA\neula=true\n' >"$DATA/eula.txt"

# ---------------------------------------------------------------- launch

[ -z "$JAVA_VERSION" ] || JAVA_MAJOR=$(pick_java "$JAVA_VERSION")
JAVA=$(java_bin "$JAVA_MAJOR")
export JAVA_HOME=$JAVA_ROOT/$JAVA_MAJOR
export PATH=$JAVA_HOME/bin:$PATH

# uid 沒有 passwd 項目時 JVM 的 user.home 會變成 "?"，明確指定
JVM=("-Duser.home=$HOME")
if [ -f "$DATA/user_jvm_args.txt" ]; then mapfile -t -O 1 JVM < <(read_args "$DATA/user_jvm_args.txt"); fi
if [ -n "$MEMORY" ]; then
    JVM+=("-Xms$MEMORY" "-Xmx$MEMORY")
elif [[ " ${JVM[*]:-} " != *" -Xmx"* ]]; then
    JVM+=("-Xms4G" "-Xmx4G")
fi
if [ -n "$JVM_OPTS" ]; then
    read -ra extra <<<"$JVM_OPTS"
    JVM+=("${extra[@]}")
fi

if [ -n "$CUSTOM_LAUNCH" ]; then
    export MCSV_JVM_ARGS="${JVM[*]}"
    log "CUSTOM_LAUNCH: $CUSTOM_LAUNCH"
    exec bash -c "$CUSTOM_LAUNCH"
fi

LAUNCH=()
case "$LOADER_EFF" in
    vanilla) LAUNCH=(-jar server.jar) ;;
    fabric) LAUNCH=(-jar fabric-server-launch.jar) ;;
    quilt) LAUNCH=(-jar quilt-server-launch.jar) ;;
    forge | neoforge)
        args_file=$(find libraries -name unix_args.txt 2>/dev/null | grep -F -- "$LV" | head -n1 || true)
        if [ -z "$args_file" ]; then
            args_file=$(find libraries -path '*net/minecraftforge/*' -name unix_args.txt -o -path '*net/neoforged/*' -name unix_args.txt 2>/dev/null | head -n1 || true)
        fi
        if [ -n "$args_file" ]; then
            mapfile -t ARGS < <(read_args "$args_file") # Java 8 不支援 @argfile，所以自己展開
            LAUNCH=("${ARGS[@]}")
        else
            jar=$(find . -maxdepth 1 \( -name 'forge-*.jar' -o -name 'neoforge-*.jar' \) ! -name '*installer*' | grep -F -- "$LV" | head -n1 || true)
            [ -n "$jar" ] || jar=$(find . -maxdepth 1 \( -name 'forge-*.jar' -o -name 'neoforge-*.jar' \) ! -name '*installer*' | head -n1 || true)
            if [ -z "$jar" ] && [ -f server.jar ]; then jar=./server.jar; fi
            [ -n "$jar" ] || die "cannot find a launchable $LOADER_EFF server (no unix_args.txt or jar). Set CUSTOM_LAUNCH."
            LAUNCH=(-jar "$jar")
        fi
        ;;
    *) die "nothing to launch for loader '$LOADER_EFF'; set CUSTOM_LAUNCH" ;;
esac

log "starting: java ${JVM[*]} ${LAUNCH[*]:0:6} ... nogui"
exec "$JAVA" "${JVM[@]}" "${LAUNCH[@]}" nogui
