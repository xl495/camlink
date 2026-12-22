# CamLink 双机实时取景 (iOS × Android 跨平台无线监视器与帮拍神器)

把你的**第二台手机变成主力拍照手机的无线超低延迟监视器 + 远程遥控器 + 构图指导屏**，支持 **iPhone 与 Android 跨平台户外免流量直连**。

## 核心特性

1. **同一应用，双角色一键切换**
   - **📸 我要拍摄（主机）**：单源驱动系统多摄原生相机（`AVCaptureSession` / `CameraX`），支持 12MP/48MP 真全像素拍照、高清录像、物理光学焦段切换（`0.5x / 1x / 2x / 3x`）、点按对焦测光与闪光灯控制。
   - **📱 我要监看（副机）**：低延迟实时画面监看（`720p` / `540p` 可切，同时支持离线 **WebRTC H.264 硬件推流 + 双向实时语音对讲** 模式）。
2. **户外无路由器免流量一码直连**
   - **Android 做主机**：应用内一键调用系统 `WifiManager.startLocalOnlyHotspot()` 开启纯本地免流量热点，iPhone 扫码触发 `NEHotspotConfigurationManager` 一键自动连入。
   - **iPhone 做主机**：开启系统个人热点并在配对抽屉填入热点信息生成二维码，Android 扫码通过 `WifiNetworkSpecifier` 自动连入并调用 `bindProcessToNetwork` 锁定离线网卡路由。
   - **室内同 Wi-Fi**：内置 `_camlink._tcp` mDNS 广播，无需扫码即可自动发现附近主机秒连。
3. **帮拍构图指导与防穿帮快门**
   - 副机可在画面上直接**框选绿色「理想人物站位框」**或**手绘黄色方向箭头**，毫秒级实时投射到主机取景框上。
   - 内置快捷机位提示胶囊（`⬇️ 蹲低一点仰拍`、`⬅️ 往左移一点`、`🔍 靠近一点拍` 等），点击即在主机屏幕醒目弹出并震动提示。
   - 支持 **`0s / 2s / 3s / 5s` 防穿帮倒计时快门**，按下快门后从容把副机收进口袋不入镜。
   - **两级成片同步**：拍完 `< 0.3s` 预览图秒回传副机供双指放大检查表情，支持一键或自动拉取无损原片写入系统相册。

---

## 真机编译与联调指南

> 相机采集与 Wi-Fi 热点直连能力需在两台真实手机（iPhone / Android）上运行体验。

### 1. 环境要求
- Flutter `>= 3.24`（已验证 Flutter `3.50` / Dart `3.14`）
- Android Studio（Android SDK 29+）
- macOS + Xcode 15+（用于编译安装至 iPhone 真机）

### 2. 安装依赖与运行测试
```bash
flutter pub get
flutter analyze
flutter test
```

### 3. 安装到 Android 手机
```bash
# 连接 Android 手机开启 USB 调试后直接运行，或打包 APK：
flutter run -d <android-device-id>
# 或构建正式安装包：
flutter build apk --release
```

### 4. 安装到 iPhone 真机
1. 在 macOS 上用 Xcode 打开 `ios/Runner.xcworkspace`；
2. 在 **Signing & Capabilities** 中选择你的 Apple Developer Team；
   - *可选增强*：若拥有付费 Apple Developer 账号，可在 `+ Capability` 中添加 `Hotspot Configuration`（允许 iPhone 扫码免粘贴弹窗直连 Android 本地热点；使用免费个人 Apple ID 签名时则会自动回退为「自动复制热点密码到剪贴板」引导，同样畅通可用）；
3. 运行：
```bash
flutter run -d <iphone-device-id> --release
```
