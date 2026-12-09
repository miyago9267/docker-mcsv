# MCSERVER-Launcher-By-Docker

一個用 Docker Compose 跑 Minecraft server 的小型啟動器，比 itzg/minecraft-server 輕，設定少，邏輯看得完。

## 怎麼用：在伺服器資料夾放一個 compose.yaml

以前要把整個 repo 複製進模組包資料夾，現在只要放一個 compose.yaml。

1. `cd` 進你的伺服器或模組包資料夾（就是有 `mods/`、`config/`、`world/` 的那個）。也可以是一個空的新資料夾。

2. 在這個資料夾建立 `compose.yaml`：

   ```yaml
   services:
     mc:
       image: ghcr.io/miyago9267/docker-mcsv:latest
       restart: unless-stopped
       stdin_open: true
       tty: true
       stop_grace_period: 120s
       ports:
         - "25565:25565"
       volumes:
         - ./:/data          # 這個資料夾本身就是伺服器
       environment:
         EULA: "true"        # 同意 https://aka.ms/MinecraftEULA
         MC_VERSION: "1.21.4"
         LOADER: "vanilla"   # vanilla / forge / neoforge / fabric / quilt / paper / purpur
         MEMORY: "4G"
   ```

   > [!NOTE]
   > 容器會自動用這個資料夾擁有者的 uid:gid 執行，不用設定。想強制指定就在 `environment:` 加上：
   >
   > ```yaml
   > UID: "1000"
   > GID: "1000"
   > ```

3. 啟動並看 log：

   ```bash
   docker compose up -d
   docker compose logs -f
   ```

   看到 `Done (` 就代表開好了，用 `主機IP:25565` 連線。

### 模組包資料夾（Forge / NeoForge）

只要改 `environment:` 的這幾行，其他照上面：

```yaml
environment:
  EULA: "true"
  MC_VERSION: "1.20.1"
  LOADER: "forge"
  LOADER_VERSION: "47.4.29"
```

`LOADER_VERSION` 怎麼找：模組包資料夾要先跑過一次（底下有 `libraries/`），然後看這個目錄下的資料夾名稱：

```bash
ls libraries/net/minecraftforge/forge/    # Forge，資料夾名像 1.20.1-47.4.29，- 後面那段就是版本
ls libraries/net/neoforged/neoforge/      # NeoForge，資料夾名就是版本
```

- 原本的 `mods/`、`config/`、`world/`、`server.properties` 不會被動，只會補裝 loader 本體，並多一個 `.mcsv/` 資料夾。
- 舊的 `docker_run.sh`、`start_server.sh`、`Dockerfile` 用不到，可以刪。
- 日常指令：

  ```bash
  docker compose logs -f                  # 看 log
  docker compose exec mc mcsv-cmd list    # 下 Minecraft 指令，不用 attach
  docker compose attach mc                # 接上 console，離開按 Ctrl-P 再 Ctrl-Q，不要按 Ctrl-C
  docker compose down                     # 停止並移除容器，資料保留
  ```

## 開一台全新的伺服器

不用 clone、不用 `.env`、不用任何腳本。新建一個資料夾，放進這個 `compose.yaml`：

```yaml
services:
  mc:
    image: ghcr.io/miyago9267/docker-mcsv:latest
    restart: unless-stopped
    stdin_open: true
    tty: true
    stop_grace_period: 120s
    ports:
      - "25565:25565"
    volumes:
      - ./data:/data
    environment:
      EULA: "true" # 代表你同意 https://aka.ms/MinecraftEULA
      MC_VERSION: "1.21.4"
      LOADER: "fabric"
```

啟動：

```bash
docker compose up -d
```

看到 `Done (` 就能連線，位址是 `主機IP:25565`。

> image 是 GitHub Actions 發佈的（`.github/workflows/publish.yml`）。這個 repo 的 workflow 在 GitHub 上跑過一次之後，`ghcr.io/miyago9267/docker-mcsv` 才會出現；還沒跑之前，請 clone 專案用 `docker compose build` 自己 build（見下方「自己 build」）。

日常指令的其他部分（`logs`、`exec`、`attach`、`down`）見上面「怎麼用」一節：

```bash
docker compose exec mc mcsv-cmd say hello
docker compose ps                   # 狀態，STATUS 會顯示 (healthy)
docker compose restart              # 重啟（不重讀 compose 的改動）
docker compose up -d                # 改了 compose 之後用這個套用
docker compose stop                 # 停止，會等 server 存完世界
```

資料夾權限不用自己處理：容器以 root 啟動，決定執行身分後降權。順序是：環境變數 `UID` / `GID`（非空）優先；沒設就沿用 `/data` 現有擁有者的 uid:gid（不會 chown 資料夾，只修正裡面 root 擁有的檔案）；資料夾是 root 擁有（例如 Docker 自動建立的、或 named volume）就用 `1000:1000` 並 chown。`UID` 和 `GID` 可以各自設定，只設一個時另一個照同樣規則判斷。啟動時會印一行 `running as uid:gid` 說明選了誰、為什麼。已有檔案的資料夾不會每次遞迴 chown，大世界不會讓啟動變慢。如果 compose 自己設了 `user:`，這整段會跳過，資料夾就要自己準備好。

## 為什麼不用 itzg

| 項目 | 本專案 | itzg/minecraft-server |
| --- | --- | --- |
| Image 大小 | 712 MB，一個 image 內建 Java 8 / 17 / 21 / 25 | 單一 Java 版本的 tag：java8 747 MB、java17 770 MB、java21 841 MB、java25 868 MB、latest 813 MB（本機實測） |
| 設定變數 | 約 15 個，外加 `PROP_*` | 數百個 |
| 啟動邏輯 | 一支 `entrypoint.sh`（約 800 行 bash）加兩支小 script | 功能多，程式碼量大很多 |
| Loader | vanilla / Forge / NeoForge / Fabric / Quilt / Paper / Purpur | 更多（Spigot、Bukkit、Magma 等） |
| 整合包 | Modrinth `.mrpack`、CurseForge server pack zip | 更多來源（含 CurseForge API client manifest） |
| server.properties | `PROP_*` 環境變數 | 專用變數 + 自動轉換 |
| 下指令、健康檢查 | 內建 RCON client（`mcsv-cmd`）與 healthcheck，純 bash | 內建 rcon-cli、mc-health |

還沒做、需要的話請用 itzg：

- CurseForge API 下載（client manifest 自動抓 mods，要 API key）
- autopause（沒人時暫停）、自動停機等進階功能
- 自動備份
- Spigot / Bukkit 等其他 server 實作

## 兩種設定方式

1. 直接改 `compose.yaml` 的 `environment:`（上面那種，itzg 的用法）。
2. clone 這個 repo，用 `.env`（從 `.env.example` 複製）搭配 repo 附的 `compose.yaml` 與 `mcsv.sh` / `mcsv.bat`。見最後的「選用：mcsv.sh / mcsv.bat」。

兩種的變數名稱完全一樣，下面都以 `NAME: value` 的寫法說明。

## 常見情境

以下只列 `environment:` 要改的部分，其他維持預設。

### 原版最新

```yaml
EULA: "true"
MC_VERSION: "latest"
```

### Fabric + 自己丟 mods

```yaml
EULA: "true"
MC_VERSION: "1.21.4"
LOADER: "fabric"
```

把 mod jar 放進 `data/mods/`，再執行 `docker compose restart`。

### Forge 1.20.1

```yaml
EULA: "true"
MC_VERSION: "1.20.1"
LOADER: "forge"
LOADER_VERSION: "47.4.29"
```

### NeoForge 1.21.4

```yaml
EULA: "true"
MC_VERSION: "1.21.4"
LOADER: "neoforge"
```

`LOADER_VERSION` 留空就是最新穩定版。

### Paper / Purpur（plugin server）

```yaml
EULA: "true"
MC_VERSION: "1.21.4"
LOADER: "paper" # 或 purpur
```

plugin jar 放進 `data/plugins/`，再 `docker compose restart`。`LOADER_VERSION` 填 build 編號（例如 Paper `232`、Purpur `2416`），留空 = 最新 build。

- Paper 從官方的 `fill.papermc.io`（v3 API）下載，驗 sha256；`latest` 只挑 STABLE channel 的 build。
- Purpur 從 `api.purpurmc.org` 下載，驗 md5（API 只提供 md5）。
- `MC_VERSION: latest` 會挑「Mojang 最新正式版當中，Paper / Purpur 有 build 的第一個」。
- Java 版本跟其他 loader 一樣，讀 Mojang 該版本 JSON 的 `javaVersion`。
- 整合包（`.mrpack` / server pack）不受影響，仍然只用 Forge / NeoForge / Fabric / Quilt。

### Modrinth 整合包（.mrpack，用 URL）

```yaml
EULA: "true"
MODPACK: "https://cdn.modrinth.com/data/xxx/versions/yyy/pack.mrpack"
```

MC 版本與 loader 都從 pack 讀，`MC_VERSION` / `LOADER` 不要設。

### CurseForge server pack（本機 zip）

先把 zip 放到 `data/packs/`，路徑寫相對於 `/data`：

```yaml
EULA: "true"
MODPACK: "packs/MyPack-server-1.0.zip"
```

### 搬現有的世界

看上面的「怎麼用」一節：把 compose.yaml 放進現有伺服器資料夾就好，不用再把 volume 指到別的路徑。版本要跟它一致。`UID` / `GID` 不用設，容器會自動沿用資料夾擁有者。

### 升級版本

`latest` 會在第一次安裝時被固定成當時的版本，之後不會自動升。要升級就把 `MC_VERSION` 改成精確版本，然後 `docker compose up -d`（改 compose 要用 `up -d`，`restart` 不會套用）。

如果是同一版本但想重裝一次，設 `FORCE_REINSTALL: "true"`，啟動一次後改回 `false`。

### 調記憶體

```yaml
MEMORY: "6G"
```

改完 `docker compose up -d`。

## 用環境變數改 server.properties（PROP_*）

每次啟動都會把 `PROP_` 開頭的環境變數寫進 `server.properties`，只改你列出來的 key，其他 key 不動；檔案不存在就先用預設值建立。

轉換規則：去掉 `PROP_`、轉小寫、`__` 換成 `.`、`_` 換成 `-`。

```yaml
environment:
  PROP_MOTD: "我的伺服器"       # motd=
  PROP_DIFFICULTY: "hard"       # difficulty=hard
  PROP_MAX_PLAYERS: "20"        # max-players=20
  PROP_VIEW_DISTANCE: "10"      # view-distance=10
  PROP_RCON__PORT: "25575"      # rcon.port=25575
```

- 值會依 `.properties` 規則跳脫：`\`、`:`、`=` 會加反斜線，換行寫成 `\n`。非 ASCII（中文、emoji）寫成 `\uXXXX`，因為舊版 Minecraft（例如 1.12.2）用 ISO-8859-1 讀檔，只有 `\u` 寫法在所有版本都不會變亂碼。想看原文請直接看 server 的 MOTD，不是看檔案。
- MOTD 要換行：YAML 用雙引號 `"第一行\n第二行"`（`.env` 也一樣用雙引號）。
- 用 `.env` 時，字面的 `$` 要寫成 `$$`，值有 `#` 要加引號。
- 這些是「每次啟動覆蓋」：在遊戲裡或手動改了同一個 key，下次啟動會被環境變數蓋回去。不想被蓋就把那個 `PROP_` 拿掉。

## 下指令：mcsv-cmd（RCON）

```bash
docker compose exec mc mcsv-cmd list
docker compose exec mc mcsv-cmd say 大家好
docker compose exec mc mcsv-cmd op Steve
```

`mcsv-cmd` 是 image 內的純 bash RCON client（`/dev/tcp`），不需要 attach。自動處理：

- `ENABLE_RCON` 預設 `true`：啟動時確保 `enable-rcon=true`、`rcon.port`（預設 25575），並在 `rcon.password` 是空的時候產生隨機密碼，同時存在 `data/.mcsv/rcon.password`（權限 600）。
- RCON port 只在容器內，compose **不會** publish。不要自己把 25575 開到外網。
- 想自己指定密碼：`PROP_RCON__PASSWORD: "..."`，優先於自動產生的。
- 不要 RCON：`ENABLE_RCON: "false"`（mcsv 就不碰 RCON 設定，`mcsv-cmd` 不能用）。
- 回應裡的 `§` 顏色碼會被去掉。

## Healthcheck

image 內建 healthcheck（`HEALTHCHECK`，repo 的 compose 也有同樣設定）：每 30 秒用 `mcsv-health` 對 `127.0.0.1:25565` 送一個 legacy Server List Ping（`0xFE 0x01`，新舊版 server 都回應），啟動後前 10 分鐘（`start_period`）失敗不計，因為大型 modpack 載入要好幾分鐘。

```bash
docker compose ps
```

`STATUS` 會顯示 `(health: starting)`、`(healthy)` 或 `(unhealthy)`。

## 變數

### 常用

| 變數 | 預設 | 說明 |
| --- | --- | --- |
| `EULA` | `false` | 必須是 `true` 才會啟動 |
| `MC_VERSION` | 空 = `latest` | `latest`、`latest-snapshot` 或精確版本 |
| `LOADER` | 空 = `vanilla` | `vanilla` `forge` `neoforge` `fabric` `quilt` `paper` `purpur` |
| `LOADER_VERSION` | 空 = `latest` | `latest`、`recommended`（Forge 才有 promotions）或精確版本；Paper / Purpur 是 build 編號 |
| `MODPACK` | 空 | `/data` 底下的路徑或 http(s) URL，`.mrpack` 或 CurseForge server pack zip |
| `MEMORY` | `4G` | 同時設 `-Xms` `-Xmx`；留空則看 `user_jvm_args.txt` |
| `PROP_*` | 無 | 寫進 `server.properties`，見上方 |

### 進階

| 變數 | 預設 | 說明 |
| --- | --- | --- |
| `UID` / `GID` | 空（自動） | server 的執行身分。留空 = 沿用 `/data` 擁有者；擁有者是 root 時用 `1000`。可各自設定（容器以 root 啟動才有效） |
| `ENABLE_RCON` | `true` | 自動開 RCON 給 `mcsv-cmd` 用 |
| `JVM_OPTS` | 空 | 額外 JVM 參數 |
| `JAVA_VERSION` | 空 | 強制指定 Java 大版本 |
| `CUSTOM_LAUNCH` | 空 | 自訂啟動指令，給特殊的 server pack |
| `FORCE_REINSTALL` | `false` | `true` 會忽略安裝標記重裝一次 |

所有變數的預設值都寫在 image 的 `entrypoint.sh` 裡，所以最小的 compose 只要 `EULA`、`MC_VERSION`、`LOADER` 就能跑。

## 運作方式

```mermaid
flowchart TD
    A["root 啟動：決定 UID:GID（env / 資料夾擁有者 / 1000），降權"] --> B["讀環境變數，檢查 EULA"]
    B --> C["解析 MC_VERSION / LOADER / LOADER_VERSION"]
    C --> D["挑 Java 大版本"]
    D --> E{"install.json 標記有變？"}
    E -- 有 --> F["安裝 loader / 整合包"]
    E -- 沒有 --> G
    F --> G["寫 eula.txt，補預設檔，套用 PROP_*，確保 RCON"]
    G --> H["exec java"]
```

- 安裝結果記在 `data/.mcsv/install.json`。`MC_VERSION` / `LOADER` / `LOADER_VERSION` / `MODPACK` 沒變就完全跳過安裝，也不會連網。重啟不會重裝，也不會動到世界與設定。
- `server.properties` 與 `user_jvm_args.txt` 只在不存在時才從 image 內的預設值複製進去；之後只有 `PROP_*` 指定的 key 會被改。`eula.txt` 每次依 `EULA` 寫入。
- Java 讀 Mojang 該版本 JSON 的 `javaVersion.majorVersion`（舊版沒有這個欄位就當 8），選剛好的版本；沒有就選下一個比較新的，不會直接用最新的。Image 內建 8 / 17 / 21 / 25（`eclipse-temurin:*-jre`），全部都有 `linux/amd64` 與 `linux/arm64`。
- Java 8 不支援 `@argfile`，所以 `user_jvm_args.txt` 和 Forge 的 `unix_args.txt` 都由 entrypoint 展開成參數。
- 降權用 `setpriv` 然後 `exec`，最後的 `java` 就是容器的 PID 1，`docker compose stop` 的 SIGTERM 會直接送到 JVM，world 會正常存檔。

## 自己 build

clone 專案之後：

```bash
docker compose build
docker compose up -d
```

build 出來的 image 跟預設同名（`ghcr.io/miyago9267/docker-mcsv:latest`），所以 `up` 會直接用本機的，不會去 GHCR 拉。之後想換回線上的：`docker compose pull`。

## 疑難排解

**啟動就結束，log 寫 `EULA is not accepted`**
`EULA` 還是 `false`。改成 `"true"` 後 `docker compose up -d`。

**`is not writable by uid`（資料夾權限）**
只會在 compose 自己設了 `user:` 且資料夾不屬於那個使用者時出現。拿掉 `user:`（讓 entrypoint 處理），或自己把資料夾改成對的擁有者。

**Port 已被佔用**
Docker 會報 port 已被佔用。改 `ports:` 左邊的數字（例如 `"25566:25565"`），再 `docker compose up -d`。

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
按 `Ctrl-P` 再按 `Ctrl-Q`。不要按 `Ctrl-C`。多數時候用 `mcsv-cmd` 就夠了，不用 attach。

**停止時會不會掉存檔**
不會。`stop` / `down` 會送 SIGTERM，compose 最多等 120 秒讓 server 存完世界才結束。

**`mcsv-cmd` 說連不上 RCON**
server 還在啟動，等 `Done (` 之後再試；或是設了 `ENABLE_RCON: "false"`。

**MODPACK 是 CurseForge 整合包，但啟動說「這是 client 整合包」**
從 CurseForge 的「Download file」或 Prism Launcher / CurseForge app 匯出的 zip 是 client 整合包：裡面的 `manifest.json` 只列 `projectID` / `fileID`，沒有任何 mod 檔，要靠 CurseForge API 才能下載，本專案不做這件事（itzg 有做，需要 API key）。解法：到該整合包的 CurseForge 專案頁，Files → 點進想要的版本 → **Server Packs** 下載「Server Pack」zip，再把 `MODPACK` 指向它。Prism Launcher 也是 client 啟動器，一樣有這個限制。沒有提供 Server Pack 的整合包，就只能自己手動挑 mods 放進 `mods/`。

## 限制

- 不支援用 CurseForge 的 client manifest 去下載 mods（需要 CurseForge API key），偵測到時會直接停下來並提示；請用 pack 作者提供的 **server pack** zip。
- 很舊的 Forge（1.6 以前）只做 best-effort，沒有測試。
- Forge / NeoForge 沒有 snapshot 版；`latest` 會往前找第一個有對應 loader 的正式版。
- 沒有 autopause、自動備份。
- `PROP_*` 中的非 ASCII 會寫成 `\uXXXX`；server 之後重寫檔案時（新版）可能改回原文，兩種都能被讀。
- 容器的 locale 是預設 POSIX，所以 console 與 log 裡的中文可能顯示成 `?`（遊戲內與 MOTD 不受影響）。
- `mcsv.bat` 還沒有在 Windows 實際跑過。
- 預建 image 只有在 GitHub Actions 跑過之後才存在；arm64 版本沒有實機測試（只確認 base image 都有 arm64）。

## 已測試

- vanilla（最新 26.3 與 1.12.2 / 1.21.4）
- Paper 26.3、Purpur 1.21.4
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

## 選用：mcsv.sh / mcsv.bat

不想手寫 compose 的話，clone 專案後用這兩個薄包裝（只是 `docker compose` 的捷徑）。第一次執行會建立 `.env`（從 `.env.example` 複製）然後結束，編輯後再執行一次。

```bash
git clone https://github.com/miyago9267/docker-mcsv.git
cd docker-mcsv
./mcsv.sh up      # 第一次：建立 .env
# 編輯 .env：EULA=true、MC_VERSION、LOADER ...
./mcsv.sh up
./mcsv.sh logs
```

Windows：

```bat
git clone https://github.com/miyago9267/docker-mcsv.git
cd docker-mcsv
mcsv.bat up
rem 編輯 .env 後
mcsv.bat up
mcsv.bat logs
```

| 指令 | mcsv.sh | mcsv.bat | 等同 |
| --- | --- | --- | --- |
| 啟動 | `./mcsv.sh up` | `mcsv.bat up` | `docker compose up -d`（沒有本機 image 就拉 GHCR） |
| 本機 build | `./mcsv.sh build` | `mcsv.bat build` | `docker compose build` |
| 更新 image | `./mcsv.sh pull` | `mcsv.bat pull` | `docker compose pull` |
| 停止 | `./mcsv.sh down` | `mcsv.bat down` | `docker compose down` |
| 重新啟動 | `./mcsv.sh restart` | `mcsv.bat restart` | `docker compose restart` |
| 看 log | `./mcsv.sh logs` | `mcsv.bat logs` | `docker compose logs -f` |
| 接上 console | `./mcsv.sh console` | `mcsv.bat console` | `docker compose attach mc` |
| 下指令 | `./mcsv.sh cmd list` | `mcsv.bat cmd list` | `docker compose exec mc mcsv-cmd list` |
| 狀態與 health | `./mcsv.sh status` | `mcsv.bat status` | `docker compose ps` |

`.env` 裡可以寫 `.env.example` 列的所有變數，以及 `PROP_*`（`compose.yaml` 會把 `.env` 整個傳進容器）。

## Special Thanks

[@kiki-kanri](https://github.com/kiki-kanri)
