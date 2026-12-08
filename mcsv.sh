#!/usr/bin/env bash
# mcsv.sh：docker compose 的薄包裝。所有邏輯在 entrypoint.sh。
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

# 讓 server 以目前使用者身分執行（entrypoint 會把 /data chown 成這個 uid:gid 再降權）
# bash 的 UID 是唯讀變數，只能 export；GID 要自己取
GID=$(id -g)
export UID GID

if [ ! -f .env ]; then
    cp .env.example .env
    echo "已建立 .env（從 .env.example 複製），請先編輯後再執行：EULA、MC_VERSION、LOADER ..." >&2
    exit 0
fi

# 資料夾要先由自己建立，否則 Docker 會以 root 建立，容器內的非 root 使用者就無法寫入
data_dir=${DATA_DIR:-$(sed -n 's/^DATA_DIR=//p' .env | tail -n1)}
mkdir -p "${data_dir:-./data}"

usage() {
    cat <<USAGE
用法: $0 <指令>
  up       在背景啟動（預設用 GHCR 預建 image，本機沒有就拉）
  build    在本機 build image（之後 up 會用本機的）
  pull     更新 GHCR 上的 image
  down     停止並移除容器（資料保留）
  restart  重新啟動
  logs     追蹤 log (-f)
  console  接上 server console（離開請按 Ctrl-P Ctrl-Q，不要按 Ctrl-C）
  cmd ...  對 server 下 Minecraft 指令（RCON），例：$0 cmd say hello
  status   顯示容器狀態與 health
USAGE
}

case "${1:-}" in
    up) docker compose up -d ;;
    build) docker compose build ;;
    pull) docker compose pull ;;
    down) docker compose down ;;
    restart) docker compose restart ;;
    logs) docker compose logs -f --tail=200 ;;
    console)
        echo "離開 console：Ctrl-P 然後 Ctrl-Q（Ctrl-C 不會停止 server）" >&2
        docker compose attach --sig-proxy=false mc
        ;;
    cmd)
        shift
        docker compose exec -T mc mcsv-cmd "$@"
        ;;
    status) docker compose ps ;;
    *) usage; exit 1 ;;
esac
