# MCSERVER-Launcher-By-Docker

一個用 Docker Compose 跑 Minecraft server 的小型啟動器，比 itzg/minecraft-server 輕，設定少，邏輯看得完。

## 為什麼不用 itzg

| 項目 | 本專案 | itzg/minecraft-server |
| --- | --- | --- |
| Image 大小 | 712 MB，一個 image 內建 Java 8 / 17 / 21 / 25 | 單一 Java 版本的 tag：java8 747 MB、java17 770 MB、java21 841 MB、java25 868 MB、latest 813 MB（本機實測） |
| 設定變數 | 約 15 個 | 數百個 |
| 啟動邏輯 | 一支 `entrypoint.sh`（約 600 行 bash） | 功能多，程式碼量大很多 |
| 整合包 | Modrinth `.mrpack`、CurseForge server pack zip | 更多來源（含 CurseForge API client manifest） |

需要這些就用 itzg：

- Paper / Spigot / Purpur 等 plugin server
- CurseForge API 下載（client manifest）
- RCON 相關工具
- autopause 等進階功能

## 30 秒上手

1. 下載專案並進入目錄

```bash
git clone https://github.com/miyago9267/docker-mcsv.git
cd docker-mcsv
```

2. 第一次執行會建立 `.env`（從 `.env.example` 複製）然後結束

```bash
./mcsv.sh up
```

3. 編輯 `.env`，至少改這幾行

```env
EULA=true
MC_VERSION=1.21.4
LOADER=fabric
```

4. 再執行一次，啟動後追蹤 log

```bash
./mcsv.sh up
./mcsv.sh logs
```

看到 `Done (` 就能連線，位址是 `主機IP:25565`（`PORT` 可改）。

Windows 用 `mcsv.bat`：

```bat
git clone https://github.com/miyago9267/docker-mcsv.git
cd docker-mcsv
mcsv.bat up
rem 編輯 .env 後
mcsv.bat up
mcsv.bat logs
```

## 常見情境

以下只列 `.env` 要改的部分，其他維持預設。

### 原版最新

```env
EULA=true
MC_VERSION=latest
```

### Fabric + 自己丟 mods

```env
EULA=true
MC_VERSION=1.21.4
LOADER=fabric
```

把 mod jar 放進 `data/mods/`，再執行 `./mcsv.sh restart`。（`.env` 沒改就只要 restart。）

### Forge 1.20.1

```env
EULA=true
MC_VERSION=1.20.1
LOADER=forge
LOADER_VERSION=47.4.29
```

### NeoForge 1.21.4

```env
EULA=true
MC_VERSION=1.21.4
LOADER=neoforge
```

`LOADER_VERSION` 留空就是最新穩定版。

### Modrinth 整合包（.mrpack，用 URL）

```env
EULA=true
MODPACK=https://cdn.modrinth.com/data/xxx/versions/yyy/pack.mrpack
```

MC 版本與 loader 都從 pack 讀，`MC_VERSION` / `LOADER` 留空。

### CurseForge server pack（本機 zip）

先把 zip 放到 `data/packs/`，路徑寫相對於 `/data`：

```env
EULA=true
MODPACK=packs/MyPack-server-1.0.zip
```

### 搬現有的世界

把 `DATA_DIR` 指到現有伺服器資料夾，版本要跟它一致：

```env
EULA=true
DATA_DIR=/path/to/existing/server
MC_VERSION=1.21.4
LOADER=vanilla
```

### 升級版本

`latest` 會在第一次安裝時被固定成當時的版本，之後不會自動升。要升級就把 `MC_VERSION` 改成精確版本，然後執行 `./mcsv.sh up`（改 `.env` 要用 `up`，`restart` 不會重讀 `.env`）。

如果是同一版本但想重裝一次，設 `FORCE_REINSTALL=true`，啟動一次後改回 `false`。

### 調記憶體

```env
MEMORY=6G
```

改完執行 `./mcsv.sh up`。

## 日常指令

| 指令 | mcsv.sh | mcsv.bat | 說明 |
| --- | --- | --- | --- |
| 建立並背景啟動 | `./mcsv.sh up` | `mcsv.bat up` | build 並背景啟動；改 `.env` 後也用這個 |
| 停止 | `./mcsv.sh down` | `mcsv.bat down` | 停止並移除容器，資料保留 |
| 重新啟動 | `./mcsv.sh restart` | `mcsv.bat restart` | 不重讀 `.env` |
| 看 log | `./mcsv.sh logs` | `mcsv.bat logs` | 追蹤 log |
| 接上 console | `./mcsv.sh console` | `mcsv.bat console` | 離開按 `Ctrl-P` 再按 `Ctrl-Q`，不要按 `Ctrl-C` |
| 容器狀態 | `./mcsv.sh status` | `mcsv.bat status` | 顯示 `docker compose ps` |

## 變數

寫在 `.env`，完整註解見 `.env.example`。

### 常用

| 變數 | 預設 | 說明 |
| --- | --- | --- |
| `EULA` | `false` | 必須是 `true` 才會啟動 |
| `MC_VERSION` | 空 = `latest` | `latest`、`latest-snapshot` 或精確版本 |
| `LOADER` | 空 = `vanilla` | `vanilla` `forge` `neoforge` `fabric` `quilt` |
| `LOADER_VERSION` | 空 = `latest` | `latest`、`recommended`（Forge 才有 promotions）或精確版本 |
| `MODPACK` | 空 | `/data` 底下的路徑或 http(s) URL，`.mrpack` 或 CurseForge server pack zip |
| `MEMORY` | `4G` | 同時設 `-Xms` `-Xmx`；留空則看 `user_jvm_args.txt` |
| `PORT` | `25565` | 對外 port |
| `DATA_DIR` | `./data` | 伺服器資料夾 |

### 進階

| 變數 | 預設 | 說明 |
| --- | --- | --- |
| `JVM_OPTS` | 空 | 額外 JVM 參數 |
| `JAVA_VERSION` | 空 | 強制指定 Java 大版本 |
| `CUSTOM_LAUNCH` | 空 | 自訂啟動指令，給特殊的 server pack |
| `FORCE_REINSTALL` | `false` | `true` 會忽略安裝標記重裝一次 |
| `CONTAINER_NAME` / `COMPOSE_PROJECT_NAME` / `IMAGE_NAME` | `mcsv` / `mcsv` / `mcsv:latest` | 名稱 |
| `UID` / `GID` | 目前使用者 | `mcsv.sh` 會自動帶入；Windows 用 1000 |

## 運作方式

```mermaid
flowchart TD
    A["讀 .env 與環境變數，檢查 EULA"] --> B["解析 MC_VERSION / LOADER / LOADER_VERSION"]
    B --> C["挑 Java 大版本"]
    C --> D{"install.json 標記有變？"}
    D -- 有 --> E["安裝 loader / 整合包"]
    D -- 沒有 --> F
    E --> F["寫 eula.txt，補上預設檔"]
    F --> G["exec java"]
```

- 安裝結果記在 `DATA_DIR/.mcsv/install.json`。`MC_VERSION` / `LOADER` / `LOADER_VERSION` / `MODPACK` 沒變就完全跳過安裝，也不會連網。重啟不會重裝，也不會動到世界與設定。
- `server.properties` 與 `user_jvm_args.txt` 只在不存在時才從 image 內的預設值複製進去。`eula.txt` 每次依 `EULA` 寫入。
- Java 讀 Mojang 該版本 JSON 的 `javaVersion.majorVersion`（舊版沒有這個欄位就當 8），選剛好的版本；沒有就選下一個比較新的，不會直接用最新的。Image 內建 8 / 17 / 21 / 25（`eclipse-temurin:*-jre`）。
- Java 8 不支援 `@argfile`，所以 `user_jvm_args.txt` 和 Forge 的 `unix_args.txt` 都由 entrypoint 展開成參數。

## 疑難排解

**啟動就結束，log 寫 `EULA is not accepted`**
`.env` 的 `EULA` 還是 `false`。改成 `EULA=true` 後執行 `./mcsv.sh up`。

**`is not writable by uid`（資料夾權限）**
容器內以 `UID:GID` 執行，`DATA_DIR` 必須是這個使用者可寫的。`mcsv.sh` 會先用目前使用者建立 `data/`，如果是你手動用 root 建的，改成自己的擁有者：

```bash
sudo chown -R "$(id -u):$(id -g)" ./data
```

**Port 已被佔用**
Docker 會報 port 已被佔用。改 `.env` 的 `PORT`（例如 `PORT=25566`），再執行 `./mcsv.sh up`。

**連不進去（防火牆）**
腳本不會呼叫 sudo，防火牆要自己開。ufw：

```bash
sudo ufw allow 25565/tcp
```

如果用 ufw-docker：

```bash
sudo ufw-docker allow mcsv 25565/tcp
```

**console 怎麼離開**
按 `Ctrl-P` 再按 `Ctrl-Q`。不要按 `Ctrl-C`。

**停止時會不會掉存檔**
不會。`down` 會送 SIGTERM，compose 最多等 120 秒讓 server 存完世界才結束。

## 限制

- 不支援用 CurseForge 的 client manifest 去下載 mods（需要 CurseForge API key）。請用 pack 作者提供的 **server pack** zip。
- 很舊的 Forge（1.6 以前）只做 best-effort，沒有測試。
- Forge / NeoForge 沒有 snapshot 版；`latest` 會往前找第一個有對應 loader 的正式版。
- 不支援 Paper / Spigot / Purpur 等 plugin server。
- `mcsv.bat` 還沒有在 Windows 實際跑過。

## 已測試

- vanilla（最新 26.3 與 1.12.2）
- Fabric 1.21.4
- Quilt 1.20.4
- Forge 1.12.2 / 1.20.1
- NeoForge 1.21.4
- `.mrpack`（Modrinth 的 SkyBlock Plus）
- 以 Forge 1.20.1 組出來的 server pack zip

## 整合包規則

- **.mrpack**：讀 `modrinth.index.json` 的 `dependencies` 決定 MC 與 loader，下載 `files[]` 中 `env.server` 不是 `unsupported` 的檔案並驗 sha1/sha512，再複製 `overrides/` 與 `server-overrides/`。路徑若跳出資料夾（`..`、絕對路徑）會直接拒絕。換版時會先刪掉上一版下載的檔案。
- **CurseForge server pack**：解壓（只有單一頂層資料夾會自動往下一層），用 `manifest.json`、`variables.txt` 或檔名判斷 MC 與 loader，然後用本專案自己的方式裝 loader，不跑 pack 內附的安裝腳本。判斷不出來時用 `MC_VERSION` / `LOADER` / `LOADER_VERSION` 明確指定，或用 `CUSTOM_LAUNCH` 自己決定怎麼啟動。
- env 明確指定的值優先於 pack 內容。
- pack 套用時 `server.properties`、`eula.txt`、`user_jvm_args.txt`、`ops.json`、`whitelist.json`、`banned-*.json`、`world*` 如果已存在就不會被覆蓋。
- URL 形式的 pack 用「URL 字串」判斷有沒有變；要更新同一個 URL 的內容請設 `FORCE_REINSTALL=true` 重啟一次再改回 `false`。本機檔案則用 sha256 判斷。

## Special Thanks

[@kiki-kanri](https://github.com/kiki-kanri)
