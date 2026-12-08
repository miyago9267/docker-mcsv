# MCSERVER-Launcher-By-Docker

自己寫的 Minecraft server Docker Compose 啟動器（不是 itzg/minecraft-server）。

- 任何 Minecraft 版本：release、snapshot、舊版都可以
- Loader：vanilla / forge / neoforge / fabric / quilt
- 整合包：`.mrpack`（Modrinth）與 CurseForge 的 **server pack** zip
- 依 Minecraft 版本自動選 Java（8 / 17 / 21 / 25 都內建）
- 重啟不會重裝，也不會動到世界與設定

## 快速開始

```bash
./mcsv.sh up          # 第一次會從 .env.example 複製出 .env，編輯後再執行一次
```

Windows 用 `mcsv.bat up`。

1. 編輯 `.env`：至少把 `EULA=true`，再設 `MC_VERSION`、`LOADER`、`MEMORY`。
2. `./mcsv.sh up` 會 build image 並在背景啟動，伺服器資料放在 `DATA_DIR`（預設 `./data`）。
3. `./mcsv.sh logs` 看啟動進度，看到 `Done (` 就能連線了。

| 指令 | 說明 |
| --- | --- |
| `up` | build 並背景啟動 |
| `down` | 停止並移除容器（資料保留） |
| `restart` | 重新啟動 |
| `logs` | 追蹤 log |
| `console` | 接上 server console（下指令用）。離開按 `Ctrl-P` 再按 `Ctrl-Q`，不要按 Ctrl-C |
| `status` | 容器狀態 |

停止時 compose 會送 SIGTERM，等 server 存完檔（最多 120 秒）才結束。

防火牆要自己開（這個專案不再呼叫 sudo）。例如 ufw：`sudo ufw allow 25565/tcp`，如果用 ufw-docker 則是 `sudo ufw-docker allow mcsv 25565/tcp`。

## 變數

寫在 `.env`，完整註解見 `.env.example`。

| 變數 | 預設 | 說明 |
| --- | --- | --- |
| `EULA` | `false` | 必須是 `true` 才會啟動 |
| `MC_VERSION` | 空 = `latest` | `latest`、`latest-snapshot` 或精確版本 |
| `LOADER` | 空 = `vanilla` | `vanilla` `forge` `neoforge` `fabric` `quilt` |
| `LOADER_VERSION` | 空 = `latest` | `latest`、`recommended`（Forge 才有 promotions）或精確版本 |
| `MODPACK` | 空 | `/data` 底下的路徑或 http(s) URL，`.mrpack` 或 CurseForge server pack zip |
| `MEMORY` | `4G` | 同時設 `-Xms` `-Xmx`；留空則看 `user_jvm_args.txt` |
| `JVM_OPTS` | 空 | 額外 JVM 參數 |
| `JAVA_VERSION` | 空 | 強制指定 Java 大版本 |
| `CUSTOM_LAUNCH` | 空 | 自訂啟動指令，給特殊的 server pack |
| `FORCE_REINSTALL` | `false` | `true` 會忽略安裝標記重裝一次 |
| `PORT` | `25565` | 對外 port |
| `DATA_DIR` | `./data` | 伺服器資料夾 |
| `CONTAINER_NAME` / `COMPOSE_PROJECT_NAME` / `IMAGE_NAME` | `mcsv` / `mcsv` / `mcsv:latest` | 名稱 |
| `UID` / `GID` | 目前使用者 | `mcsv.sh` 會自動帶入；Windows 用 1000 |

## 範例

```env
# 原版最新
EULA=true
MC_VERSION=latest

# Fabric 1.21.4
LOADER=fabric
MC_VERSION=1.21.4

# Quilt 1.20.4
LOADER=quilt
MC_VERSION=1.20.4

# Forge 1.20.1，指定版本
LOADER=forge
MC_VERSION=1.20.1
LOADER_VERSION=47.4.29

# NeoForge 1.21.4（版本留空 = 最新穩定版）
LOADER=neoforge
MC_VERSION=1.21.4

# Modrinth 整合包（MC、loader、版本都從 pack 讀，env 留空）
MODPACK=https://cdn.modrinth.com/data/xxx/versions/yyy/pack.mrpack

# CurseForge server pack：先把 zip 放到 DATA_DIR/packs/，路徑寫相對於 /data
MODPACK=packs/MyPack-server-1.0.zip
```

## 整合包

- **.mrpack**：讀 `modrinth.index.json` 的 `dependencies` 決定 MC 與 loader，下載 `files[]` 中 `env.server` 不是 `unsupported` 的檔案並驗 sha1/sha512，再複製 `overrides/` 與 `server-overrides/`。路徑若跳出資料夾（`..`、絕對路徑）會直接拒絕。
- **CurseForge server pack**：解壓（只有單一頂層資料夾會自動往下一層），用 `manifest.json`、`variables.txt` 或檔名（`forge-1.20.1-47.4.29-installer.jar`、`libraries/net/minecraftforge/...`）判斷 MC 與 loader，然後用本專案自己的方式裝 loader，不跑 pack 內附的安裝腳本。判斷不出來時用 `MC_VERSION` / `LOADER` / `LOADER_VERSION` 明確指定，或用 `CUSTOM_LAUNCH` 自己決定怎麼啟動。
- env 明確指定的值優先於 pack 內容。
- pack 套用規則：`server.properties`、`eula.txt`、`user_jvm_args.txt`、`ops.json`、`whitelist.json`、`banned-*.json`、`world*` 如果已存在就不會被覆蓋。.mrpack 換版時會先刪掉上一版下載的檔案（避免舊 mod 殘留）。
- URL 形式的 pack 用「URL 字串」判斷有沒有變；要更新同一個 URL 的內容請設 `FORCE_REINSTALL=true` 重啟一次再改回 `false`。本機檔案則用 sha256 判斷。

## 重啟與冪等

安裝結果記在 `DATA_DIR/.mcsv/install.json`。`MC_VERSION` / `LOADER` / `LOADER_VERSION` / `MODPACK` 沒變就完全跳過安裝（也不會連網）。注意 `latest` 會在第一次安裝時被固定成當時的版本；要升級請改成精確版本或設 `FORCE_REINSTALL=true`。

`server.properties` 與 `user_jvm_args.txt` 只在不存在時才從 image 內的預設值複製進去。`eula.txt` 每次依 `EULA` 寫入。

## 搬移現有的世界

把 `DATA_DIR` 指到現有的伺服器資料夾，並讓 `MC_VERSION` / `LOADER` 與該伺服器一致：

```env
DATA_DIR=/path/to/existing/server
MC_VERSION=1.21.4
LOADER=vanilla
```

- 資料夾必須是 `UID:GID` 可寫的（`mcsv.sh` 用目前使用者）。
- 既有的 `server.jar`、`mods/`、`world/`、`server.properties` 都不會被動到（vanilla 會以官方 jar 覆蓋 `server.jar`）。
- 第一次啟動會在裡面多一個 `.mcsv/` 資料夾。

## Java 怎麼選

讀 Mojang 該版本 JSON 的 `javaVersion.majorVersion`（舊版沒有這個欄位就當 8）。選剛好的版本；沒有就選下一個比較新的，不會直接用最新的。Image 內建 8 / 17 / 21 / 25（`eclipse-temurin:*-jre`）。Java 8 不支援 `@argfile`，所以 `user_jvm_args.txt` 和 Forge 的 `unix_args.txt` 都由 entrypoint 展開成參數。

## 限制

- 不支援用 CurseForge 的 client manifest 去下載 mods（需要 CurseForge API key）。請用 pack 作者提供的 **server pack** zip。
- 很舊的 Forge（1.6 以前）只做 best-effort，沒有測試。
- Forge / NeoForge 沒有 snapshot 版；`latest` 會往前找第一個有對應 loader 的正式版。
- 已測試：vanilla（最新與 1.12.2）、Fabric 1.21.4、Quilt 1.20.4、Forge 1.12.2 / 1.20.1、NeoForge 1.21.4、.mrpack（Modrinth 的 SkyBlock Plus）、以 Forge 1.20.1 組出來的 server pack zip。

## Special Thanks

[@kiki-kanri](https://github.com/kiki-kanri)
