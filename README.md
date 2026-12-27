# Dice!Next Docker

Dice!Next 的独立 Docker 镜像项目。工作流每 6 小时检查一次 `DiceZone/Dice-Next` 的最新 Release；只有发现新标签时才构建镜像。也可手动触发，立即重建最新或指定标签。

同一次多架构构建会同时发布到 GitHub Container Registry 与 Docker Hub：

```text
ghcr.io/dicezone/dice-next:latest
ghcr.io/dicezone/dice-next:beta
ghcr.io/dicezone/dice-next:v3.0.0-beta.NNN

shiaworkshop/dice-next:latest
shiaworkshop/dice-next:beta
shiaworkshop/dice-next:v3.0.0-beta.NNN
```

每个标签都是同时支持 `linux/amd64` 与 `linux/arm64` 的多架构镜像。镜像构建时只下载对应 Dice!Next Release 的 Linux 包。

## 运行

```bash
docker run -d --name dice-next --restart unless-stopped \
  -p 18088:18088 \
  -v "$(pwd)/config:/app/config" \
  -v "$(pwd)/data:/app/data" \
  ghcr.io/dicezone/dice-next:latest
```

默认 Compose 会同时启动 Dice!Next 与 NapCat：

- Dice!Next WebUI：`http://localhost:18088`
- NapCat WebUI：`http://localhost:6099/webui`

首次启动后在 NapCat WebUI 登录 QQ。Dice!Next 的 QQ OneBot 适配器已预设为反向 WebSocket `3002`，NapCat 已预设为连接同一 Compose 网络内的 `ws://dice-next:3002`。`config`、`data`、`napcat/QQ_DATA` 和 `qrcode` 都保存在 Compose 文件所在目录；升级镜像时请保留这些目录。镜像会在首次启动时把内置规则、帮助和示例资源初始化到空的 `./data` 中。

也可使用本项目的 `docker-compose.yml`：

```bash
docker compose up -d
```

## 更新容器

官方镜像通过 `DICENEXT_CONTAINER=1` 明确标记容器环境；Dice!Next 也会以
`/.dockerenv`、`/run/.containerenv`、Kubernetes 环境变量和 cgroup 信息作为
兜底。容器内仍会检查 GitHub Release 并通知新版本，但不会下载或安装程序
更新，避免修改一次性容器层或绕过镜像编排。

使用 Compose 时拉取新镜像并重新创建服务：

```bash
docker compose pull dice-next
docker compose up -d --force-recreate dice-next
```

直接使用 `docker run` 时，请拉取新镜像，再按原参数重新创建容器。挂载的
`config` 与 `data` 目录不随容器删除；重新创建前仍建议备份重要数据。

## NapCat 反向 WebSocket 模式

默认 Compose 已启用与旧 Docker 项目相同的 `MODE=napcat` 行为，会在启动时自动整理 Dice!Next 的 QQ / OneBot 配置：

```bash
docker compose up -d
```

该模式会把 QQ OneBot 适配器设为 **反向 WebSocket**，监听容器内 `3002` 端口。首次运行会创建 `config` 目录下的各个配置文件；已有安装只更新 `config/adapters.json`，原文件保留为 `adapters.json.pre-napcat`。由于一个反向监听端口只能对应一个 QQ OneBot 适配器，此模式会保留一个 QQ 适配器，其余平台适配器不受影响。

`napcat/config/onebot11.json` 是 NapCat 的默认 OneBot 网络配置，不存在时由启动脚本创建，内含连接 `ws://dice-next:3002` 的反向 WS 客户端；NapCat 登录账号时以它为模板。若改用外部 NapCat，请在其网络配置中新建“WebSocket 客户端”，填写 Dice!Next 可访问地址；`3002` 默认不暴露给宿主机。

使用 `docker run` 时追加 `-e MODE=napcat` 即可启用相同逻辑。

## BDC 公寓托管模式

`MODE=diceflats` 专供 Better Dice Control 的受管实例使用。此模式只开放容器回环地址可访问的托管引导接口；节点 daemon 取得该实例自动生成的 `X-API-Key` 后，通过 Dice!Next 正式 API 配置 OneBot 适配器、骰主、BDC 骰娘 Key 与旧版数据导入。

业务密钥、临时会话和配置脚本不会写入 Compose。普通自托管用户无需启用此模式，也无法从宿主机或外部网络调用托管引导接口。

## 构建触发

- 自动检查：每 6 小时一次；新 Release 才会构建。
- 手动检查：GitHub Actions → **Build Dice!Next Docker Image** → **Run workflow**。留空标签即重建最新 Release；填写标签可重建指定版本。

在 `DiceZone/Dice-Next-Docker` 设置以下机密：

- `DOCKERHUB_USERNAME`：Docker Hub 用户名或组织名。
- `DOCKERHUB_TOKEN`：Docker Hub access token，不要使用账户密码。

默认 Docker Hub 仓库是 `shiaworkshop/dice-next`。如需改名，在 Docker 项目的 GitHub Actions Variables 中创建 `DOCKERHUB_REPOSITORY`，例如 `dicezone/dice-next`。若 Dice!Next 主项目以后改为私有，还需在 Docker 项目设置可读取主项目 Release 的 `DICE_NEXT_READ_TOKEN`。
