# 自部署 TestFlight 构建

此流程负责 iOS 构建上传，并在正式发布时自动加入外部测试组；当前版本线尚无已审核
构建时提交 Beta App Review，已有已审核构建时先移除同版本仍在审核中的旧构建，再提交新构建并等待 Apple 快速放行。
最低系统要求保持 iOS 26.5，本机 Xcode 16.4 无法编译；工作流使用
macOS 26 和 Xcode 26.6，运行时输出实际工具链版本。

## 版本线

`ios/testflight-version.json` 固定当前 iOS 产品版本线在 TestFlight 中使用的
`MARKETING_VERSION`。当前 `2.2.0` 线固定为已审核的 `2.2.10016`；`2.2.0.N` 产品版本仍通过
`AA_PRODUCT_VERSION` 注入，并在应用「关于」页显示，发布归档使用的兼容版本仍为
`2.2.(10000+N)`。

同一产品版本线的后续构建只递增构建号，复用已完成 Beta App Review 的 TestFlight
预发布版本，不再为每个补丁创建新的 iOS 版本并重新排队审核。开始新的产品版本线时，
需要同时修改配置中的 `release_line` 和 `marketing_version`；两者不匹配时构建会回退到
归档兼容版本，避免错误复用旧版本线。

同一版本线已有已审核构建时，脚本会先移除该版本仍在 `WAITING_FOR_REVIEW` 或 `IN_REVIEW`
的旧构建，避免占用审核名额；然后加入外部测试组并提交新构建。Apple 对同一版本线的后续
构建通常无需完整审核，脚本会等待其自动放行，出现批准记录或 `IN_BETA_TESTING` 状态后
完成外测发布；等待超时会失败，避免静默留下待审核构建。

## 配置

在仓库 Actions Variables 设置：

| 变量 | 用途 |
| --- | --- |
| `CLOUD_SERVER_URL` | 自部署 HTTPS 源地址，不能包含 `/api/v2` |
| `IOS_TEAM_ID` | Apple Developer 团队 ID |
| `IOS_BUNDLE_ID` | 已注册且与 App Store Connect 应用一致的 Bundle ID |
| `TESTFLIGHT_EXTERNAL_GROUP` | 可选，外部测试组名称或 App Store Connect ID；应用只有一个外部测试组时可留空 |

在 Actions Secrets 设置，禁止提交到源码：

| Secret | 内容 |
| --- | --- |
| `IOS_CERTIFICATE_P12` | 含私钥的 Apple Distribution P12，使用 base64 编码 |
| `IOS_CERTIFICATE_PASSWORD` | P12 密码 |
| `IOS_PROFILE` | 对应应用的 App Store Connect 分发描述文件，使用 base64 编码 |
| `ASC_PRIVATE_KEY` | App Store Connect API 的 P8 私钥原文 |
| `ASC_KEY_ID` | API Key ID |
| `ASC_ISSUER_ID` | API Issuer ID |

仅编译模式只需要 `CLOUD_SERVER_URL`。本机 Xcode 构建可传入
`CLOUD_SERVER_URL=https://your-server.example.com` 构建设置；应用从 Info.plist
读取，未配置时保留上游默认地址。该地址会进入安装包，不是秘密；
访问令牌、密码和签名私钥不能放在这个设置里。

## 执行

1. 审查、验证并推送本次发布源码，确认远程提交；不从脏工作区发布。
2. 向 `self-hosted-2.2.0` 推送包含 `ios/**` 或工作流本身的提交时，CI 会自动编译、运行 Swift 测试、签名并上传 TestFlight，不需要手动运行工作流；这类分支构建不会自动加入外测组。
3. 自动上传使用 `server/pyproject.toml` 当前产品版本；上传前查询 App Store Connect 中同一 TestFlight 版本已有构建，取最大主构建号加一（例如 `29.1` 之后使用 `30.1`）。非上传编译仍使用工作流运行序号和重跑序号。
4. 正式发布标签（`v*` 调用本工作流）、`ios-testflight-v*` 标签，或带 `release_tag` 的手动上传成功后，CI 会等待 Apple 处理完成，移除同版本仍在审核中的旧构建，将构建加入外部测试组并提交；当前版本线尚无已审核构建时进入 Beta App Review，已审核版本线通常会自动放行，确认 `IN_BETA_TESTING` 后完成外测。默认最多等待 90 分钟；超时会失败，可单独重跑失败的 `external` 作业，不会重新上传构建。
5. 安装包已声明不使用非豁免加密，无需重复填写出口合规。上传和提交成功不等于外部测试已开放，仍需等待 Apple 审核通过。
6. 审核通过后，将外部测试组的公开邀请链接填入 Web 的 `NEXT_PUBLIC_IOS_TESTFLIGHT_URL` 并重新构建发布 Web。

其他分支 push 和 `v*` 版本标签不会触发本工作流。需要只编译时，可手动运行
并保持 `upload=false`，或推送 `ios-check-*` 标签。`ios-testflight-*`
标签仍会签名上传；其中 `ios-testflight-v<产品版本>` 会从标签名注入指定产品版本，
例如 `ios-testflight-v2.2.0.5` 注入产品版本 `2.2.0.5`，TestFlight 版本仍按
`ios/testflight-version.json` 使用当前版本线的 `2.2.10016`。
上传构建号按同一 TestFlight 版本已有构建自动递增，不依赖工作流运行编号。同一产品版本需要替换构建时，
在手动运行中填写 `release_tag`（例如 `v2.2.0.5`）并设置 `upload=true`。
构建产物附带提交号、工具链和构建编号，签名临时文件在结束时清理。
上传成功不等于审核通过，也不等于邀请链接已经可以安装。
