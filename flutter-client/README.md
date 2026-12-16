# Agents Anywhere Flutter 移动端

这是 Agents Anywhere 的统一移动端试点，用一套 Flutter 界面同时覆盖 iOS 和 Android，并为后续两端统一样式提供实现基础。当前版本是并行客户端，不替换 `ios/` 下的 SwiftUI 客户端，也不替换 `android/` 下的 Compose 客户端。

## 当前能力

- 使用邮箱密码登录自部署 Server，默认地址为 `https://aa.xmfind.cn`。
- 登录凭据保存在 iOS Keychain 或 Android Keystore。
- 查看设备、项目、会话和 Agent Runtime，并接收 Dashboard 实时快照。
- 查看会话 Timeline、Markdown、代码块、内联图片、工具调用和推理摘要。
- 接管会话、发送消息、执行 `/` 指令、停止任务和新建会话。
- 用户消息在气泡左侧显示发送中或发送失败；发送成功后隐藏状态，不在气泡底部重复显示文字。
- Agent 执行任务时显示实时用时。
- 支持浅色、深色主题和小屏/键盘弹出布局。

## 开发

需要 Flutter 3.35 或更新版本、Dart 3.9 或更新版本。初始化前先确认本机 SDK：

```bash
flutter --version
flutter doctor
```

安装依赖并运行：

```bash
cd flutter-client
flutter pub get
flutter run
```

启动页可以修改服务器地址。默认服务器常量在 `lib/core/config.dart`，不会从 `.env` 读取，也不会写入账号密码。

## 检查

```bash
cd flutter-client
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

平台构建：

```bash
flutter build ios --release --no-codesign
flutter build apk --debug
```

iOS 真机或归档需要 Xcode、Apple 开发者签名和对应 Provisioning Profile。Android release 目前仍使用 Flutter 模板的调试签名，正式分发前必须切换到项目的 release 签名配置。

## 尚未接入

- 文件上传、附件发送和完整文件管理。
- 审批、计划审阅、排队消息管理、会话重命名和归档的全部交互。
- Flutter 版本的 TestFlight、App Store、Google Play 或应用内更新发布流程。
- 现有 iOS/Android 客户端的设置迁移、推送通知和深度链接。

这些能力完成并通过真实设备验证前，现有 iOS 和 Android 客户端继续作为正式客户端维护。
