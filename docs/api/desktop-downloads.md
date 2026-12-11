# 桌面安装包下载

## 下载页面

Web 提供无需登录的 `/downloads/` 页面，支持 `?platform=mac`、`ios`、`windows`、`android`，未指定时自动选择当前设备平台。「连接手机」的下载入口使用当前服务的页面，Desktop 使用已连接服务器的地址。

Mac、Windows 和 Android 统一使用下述 `/download/<platform>/latest` 接口，自部署流水线会同步本次正式 Release 的安装包，由自己的服务器直接提供下载。Android 无需单独配置下载地址。iPhone / iPad 只通过 TestFlight 分发，不跳转 App Store，其入口在 Web 构建时配置，示例见 `web-next/.env.example`：

- `NEXT_PUBLIC_IOS_TESTFLIGHT_URL`：自己的 `https://testflight.apple.com/join/<邀请码>` 链接。

TestFlight 未配置或链接格式无效时，页面显示该渠道暂未开放，不使用上游地址。需要先在 App Store Connect 为自己的应用开放 TestFlight 公开邀请，页面本身不会创建或上传测试包。

Docker 构建用同名 `--build-arg` 注入；自动部署读取 GitHub `self-hosted` 环境的同名 Variables。变更后需重新构建 Web，仅修改容器运行环境不会改变静态页面。

```sh
docker build -f docker/Dockerfile \
  --build-arg NEXT_PUBLIC_IOS_TESTFLIGHT_URL=https://testflight.apple.com/join/你的邀请码 \
  -t agents-anywhere .
```

## 安装包接口

下载入口独立于 `/api/v2`，不需要登录。配置本地下载目录后，GET 返回安装包，HEAD 返回文件信息，均不跳转 GitHub；支持 Range（206）、无效范围（416）、ETag 和 If-Range，便于断点续传。版本切换后，客户端应使用 If-Range 避免混合不同版本的内容。

| GET / HEAD 请求 | 最新正式 Release 中的固定附件名 |
| --- | --- |
| `/download/mac/latest` | `Agents-Anywhere-latest.dmg` |
| `/download/windows/latest` | `Agents-Anywhere-Setup-latest.exe` |
| `/download/android/latest` | `Agents-Anywhere-latest.apk` |

响应使用 `Cache-Control: no-store`，`from=update` 等查询参数不能改变文件或目标地址。文件路径固定，拒绝通过符号链接访问下载目录之外的文件。

本地目录缺少安装包时返回 503，不回退 GitHub。不支持的平台及其他下载路径返回 404，不回退 Web 页面。未配置本地目录时兼容原有 GitHub 302 跳转模式；本地目录与仓库均未配置时返回 404。

## 配置

```sh
export AGENT_SERVER_DOWNLOAD_RELEASE_REPO=Valiant-Cat/Agents-Anywhere
export AGENT_SERVER_DOWNLOAD_DIR=/opt/agents-anywhere/downloads
```

`AGENT_SERVER_DOWNLOAD_DIR` 下的 `latest` 指向版本目录，目录内为上表三个固定文件。仓库变量仅用于未配置本地目录时的兼容跳转，格式必须为 `owner/repo`，格式无效时启动报错。修改变量需重启服务。

```text
downloads/
  latest -> releases/<提交号>
  releases/<提交号>/
    Agents-Anywhere-latest.dmg
    Agents-Anywhere-Setup-latest.exe
    Agents-Anywhere-latest.apk
    <每个安装包对应的 .sha256 文件>
```

Docker Compose 可叠加：

```sh
docker compose -f docker/docker-compose.postgres.yml -f docker/docker-compose.downloads.yml up -d --build
```

Compose 默认只读挂载宿主机 `/opt/agents-anywhere/downloads`，可用 `AGENT_SERVER_DOWNLOAD_HOST_DIR` 覆盖。容器内目录为 `/downloads`，须保证容器用户可读。反向代理必须把 `/download/` 原样转发给 Server，并保留 Range、If-Range 等请求头，不能落入前端静态页面。

## 发布安装包

1. 在公开 GitHub 仓库创建正式 Release，确认它被设置为 Latest；草稿和预发布不作为下载源。
2. 上传上表三个固定名称的附件。macOS 入口不区分架构，应使用 universal 安装包；Android 应提供已签名且兼容目标设备的 APK；发布者应完成签名、校验和试装。
3. 为每个安装包上传同名 `.sha256`（格式为 SHA-256、两个空格、固定附件名），由部署流水线获取、校验并上传到服务器；服务端再次校验后原子切换 `latest`，下载检查失败则恢复旧入口。

先将待发布文件命名为上表的固定名称，再上传，例如：

```sh
gh release upload v2.2.2 "/path/to/Agents-Anywhere-latest.dmg" \
  "/path/to/Agents-Anywhere-Setup-latest.exe" \
  "/path/to/Agents-Anywhere-latest.apk" \
  --repo Valiant-Cat/Agents-Anywhere
```

配置好[发布流水线变量](../self-hosted-deployment.md#桌面流水线配置)后，推送正式版本标签会自动构建两个桌面平台和 Android、上传 iOS 到 TestFlight；全部成功后发布 Release，随后同步安装包并部署 Web 和 Server。构建失败不会发布正式 Release 或触发本次自动部署，已上传的 TestFlight 构建不会撤回。每个用于部署的正式 Release 都必须附带上述安装包和校验文件。GitHub Release 继续保留，客户端下载只需访问自有服务器。历史安装包目录保留用于在途下载和回滚，管理员应定期清理非当前、非回滚版本，并避开正在下载的时段。

Desktop 原来的 `.env` 下载入口无需更改：

```dotenv
DESKTOP_UPDATE_MAC_URL=https://your-server.example.com/download/mac/latest?from=update
DESKTOP_UPDATE_WINDOWS_URL=https://your-server.example.com/download/windows/latest?from=update
```

验证示例：

```sh
curl -I https://your-server.example.com/download/mac/latest
curl -f --range 0-15 -D - -o /dev/null https://your-server.example.com/download/mac/latest
```

本地模式下第一条应返回 200、文件大小和 ETag，不含 `Location`；第二条应返回 206 和 `Content-Range`。版本检查仍基于 `/api/v2/health`，部署使用同一标签的镜像和安装包。
