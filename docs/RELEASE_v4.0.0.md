# P4CAN Companion · No-Reboot Edition v4.0.0

- 版本：**4.0.0 (400)**
- 最低系统：iOS / iPadOS 17.0
- 架构：arm64（`iphoneos` Release）
- 状态：**未签名 IPA**（`codesign` 报告 “code object is not signed at all”）
- 文件：`P4CANCompanion-v4.0.0-unsigned.ipa`
- SHA-256：`a4b244b0dee865fd5be59bca7f1a4a8308cbc099f1097e81f44c60ec96430b22`

## 安装

未签名 IPA 不能在未越狱的 iPhone 上直接安装，需要用自己的 Apple ID 重签：

1. 下载 IPA（GitHub Release 资产或随交付的 `P4CANCompanion-v4.0.0-unsigned.ipa`）。
2. 使用 AltStore、Sideloadly 或 zsign 等工具重签。
3. **主 App 与 `P4CANWidgetExtension` 必须用同一个 Team / 证书签名**，否则锁屏 / 灵动岛实时活动不可用。
4. 重签安装后首次连接：加入 P4-CAN 热点（默认 `192.168.4.1`），在总览里确认在线，再进入「免重启」。

> 本项目与 Tesla, Inc. 无关联。只应在驻车或封闭场地使用 CAN 注入 / TLSSC 恢复功能。未在实车验证；使用风险自负。

## 构建记录

```bash
xcodebuild -project P4CANCompanion.xcodeproj -scheme P4CANCompanion \
  -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath /tmp/p4can-nr-ipa \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build

mkdir -p /tmp/ipa-stage/Payload
cp -R /tmp/p4can-nr-ipa/Build/Products/Release-iphoneos/P4CANCompanion.app /tmp/ipa-stage/Payload/
cd /tmp/ipa-stage && zip -qry P4CANCompanion-v4.0.0-unsigned.ipa Payload
```

结果：

- Release 设备构建 **BUILD SUCCEEDED**；arm64 主程序与 Widget 扩展都存在。构建有 1 条上游既有的 iPhone 方向警告（`All interface orientations must be supported unless the app requires full screen`），不影响产物。
- IPA 含 `Payload/P4CANCompanion.app` 与 `PlugIns/P4CANWidgetExtension.appex`；`Info.plist` 中版本 **4.0.0 (400)**、`MinimumOSVersion` 17.0。
- 校验：`shasum -a 256` 见上；`unzip -tq` 无错误。

## Release 资产

- 仓库：`https://github.com/Xingheee/p4can-companion-no-reboot`
- Release：`https://github.com/Xingheee/p4can-companion-no-reboot/releases/tag/v4.0.0`
- 资产：`P4CANCompanion-v4.0.0-unsigned.ipa`、`P4CANCompanion-v4.0.0-unsigned.ipa.sha256`

这是纯未签名包，不包含任何个人 Apple 证书或描述文件。需要 ad-hoc 证书签名的包本次没有提供：本机和 GitHub 上传流程均未获得用户的签名身份。
