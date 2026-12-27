# Phiedit 2573 — iOS 移植

把 [Phiedit-2573](https://github.com/Chengxuxiaoyuan-2573/Phiedit-2573)（Vue 3 + Electron 的 Phigros 谱面编辑器）
移植到 iOS：用 `WKWebView` 承载原 Web 版编辑器，原生层只负责文件系统与系统 UI。

## 架构

```
App/Sources/
  PhieditApp.swift        SwiftUI 入口
  EditorWebView.swift     WKWebView 宿主（注入 phi 消息通道）
  PhiBridge.swift         原生桥：文件读写 / 文件选择 / 导出分享
App/Assets.xcassets/      应用图标（取自上游 Electron 图标，放大至 1024x1024）
Resources/
  web/                    上游 Web 构建产物（index.html + js/css + 字体）
  shaders/                着色器
  DefaultResourcePackage.zip  默认资源包
  tips.txt                提示语
```

Web 端通过 `window.webkit.messageHandlers.phi` 调用原生方法，方法清单见
`PhiBridge.swift` 的 `userContentController(_:didReceive:)`。

## 构建

CI 在 `macos-15` runner 上构建（`.github/workflows/build-ipa.yml`），产物是
未签名 IPA（`Phiedit2573-unsigned.ipa`），需要自行用 TrollStore / Sideloadly /
Xcode 签名安装。

本地构建（macOS + Xcode + XcodeGen）：

```bash
brew install xcodegen
Scripts/build-ipa.sh
```

## 与原版的差异

- 不支持离线视频渲染（`startVideoRendering` 会抛出错误）。
- 导出谱面会弹出系统分享面板，而不是直接写入用户指定文件夹。
- 自动更新在 iOS 上不可用。

## 许可

上游为 MIT 许可，见 [LICENSE](LICENSE)。
