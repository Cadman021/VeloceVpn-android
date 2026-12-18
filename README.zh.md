# Veloce VPN — Android

[English](README.md) | [فارسی](README.fa.md) | [Français](README.fr.md) | **中文** | [Русский](README.ru.md)

<p align="center">
  <img src="assets/images/logo.png" width="112" alt="Veloce VPN 图标">
</p>

Veloce 是一款轻量的 Android VPN 客户端，基于 **Flutter** 与 **Xray-core** 原生库（通过 `libXray`）构建。应用从 Veloce 后端下载经过健康检查的服务器列表，也可以导入你自己的 VLESS/VMess/Trojan/Shadowsocks 服务器；通过本地 TUN 接口连接，提供按应用分流、域名/IP 排除、去广告配置以及快捷设置磁贴。

> **状态：** 仅限 Android，版本 1.2.1。iOS、Web、Windows、Linux 和 macOS 文件夹是 Flutter 模板的遗留内容，不受支持。

## 截图

以下截图取自实体 Android 设备上的开发版，使用英文界面与深色主题，已裁去个人系统状态栏。

| 主页（未连接） | 主页（已连接） | 节点列表 |
| --- | --- | --- |
| <img src="docs/images/home-en-dark.png" width="220" alt="未连接的主页"> | <img src="docs/images/home-connected-en-dark.png" width="220" alt="已连接的主页"> | <img src="docs/images/locations-en-dark.png" width="220" alt="国家与服务器选择"> |

| 设置 | 分流隧道 | IP 与主机名排除 | 我的服务器 |
| --- | --- | --- | --- |
| <img src="docs/images/settings-en-dark.png" width="200" alt="设置"> | <img src="docs/images/split-tunneling-en-dark.png" width="200" alt="分流隧道"> | <img src="docs/images/ip-exclusions-en-dark.png" width="200" alt="IP 与主机名排除"> | <img src="docs/images/my-servers-en-dark.png" width="200" alt="我的服务器空状态"> |

波斯语 RTL 截图见[波斯语 README](README.fa.md#تصاویر-برنامه)。所有截图位于 [`docs/images/`](docs/images/)。

---

## 功能

- 按国家分组的服务器列表，支持搜索、收藏与最近连接
- 自带服务器：导入 VLESS、VMess、Trojan 或 Shadowsocks 分享链接，或订阅 URL，在**我的服务器**中管理
- 可选：打开应用时自动连接，以及设备重启后自动连接
- 单个或全部服务器延迟测试，并提供“最佳节点”快捷入口
- Xray TUN 模式，支持 TCP/UDP、DNS 拦截与前台服务通知
- 可选去广告配置（后端 `*.adblock.json`）
- 分流隧道：让所选应用绕过 VPN（*排除模式*），或仅让所选应用走 VPN（*包含模式*）
- IP / 主机名排除，直接绕过隧道
- 快捷设置磁贴，无需打开应用即可连接/断开
- 深色/浅色主题，界面支持英语、波斯语、法语、中文和俄语，波斯语为真正的 RTL 布局
- IPv4 与 IPv6 均通过隧道
- 使用 Android Keystore 加密缓存上次配置，并禁用 Android 备份
- 离线服务器列表缓存与重试
- 来自 Xray 回环指标的隧道专属实时速率
- 网络切换、服务器掉线或健康探测失败后的有界指数退避自动重连
- 通过 GitHub Releases 的应用内更新检查（每天一次，不发送任何标识符）
- 供支持使用的脱敏诊断报告

---

## 安装

1. 打开 [Releases](https://github.com/Cadman021/VeloceVpn-android/releases) 页面。
2. 下载与你的设备匹配的 APK：
   - `app-arm64-v8a-release.apk` — 2017 年左右起几乎所有的 Android 手机
   - `app-armeabi-v7a-release.apk` — 较旧的 32 位设备
   - `app-release.apk` — 通用 APK，包含所有架构（arm64、arm32 与 x86_64 模拟器）的单文件版本
3. 将 SHA-256 与同一版本的 `SHA256SUMS.txt` 对比。
4. 允许从浏览器/文件管理器安装，安装后打开应用。
5. 按提示授予 Android VPN 权限。Android 13 及以上还需允许通知，才能看到 VPN 状态通知。

**要求：** Android 7.0（API 24）或更高。包名：`com.cadman.veloce`。Xray 原生库已随 `arm64-v8a`、`armeabi-v7a` 与 `x86_64`（模拟器）打包。

Veloce 未在 Google Play 发布。侧载意味着你需要自行验证下载来源与哈希。

---

## 首次使用

1. 点击位置卡片选择国家/城市，或点击闪电图标测试延迟。要使用自己的服务器，请打开**我的服务器**（服务器图标）并粘贴分享链接或订阅 URL。
2. 点击电源按钮。首次连接会请求系统 VPN 权限。
3. 通知与快捷设置磁贴会显示隧道状态。
4. 在**设置 → 分流隧道**中选择绕过隧道的应用，在**IP 与主机名排除**中添加必须留在隧道外的域名/IP 范围。

连接状态下切换位置会自动切换隧道。修改分流或 IP 排除会显示“重新连接以应用”提示；连接状态下开关 AdBlock 会自动重连。

---

## 隐私与安全

- 应用内不包含任何分析、广告或崩溃上报 SDK。
- 应用从 `https://api.honeyface.ir` 请求候选列表和 Xray 配置；与任何 HTTPS 请求一样，该服务器会看到你的 IP 地址和标准请求元数据。
- 更新检查器每天最多请求一次公共 GitHub Releases API。GitHub 会看到用户 IP 与通用 User-Agent；不发送账号、设备 ID 或分析标识符。
- VPN 流量经由第三方服务器。Veloce 并非运营列表中的全部服务器，无法保证运营方的日志策略。
- 服务器配置包含连接凭据。上次配置与自定义服务器使用 Android Keystore 加密存储，临时 Xray 配置文件位于 `noBackupFilesDir` 并在隧道停止时删除，Android 云备份/设备间传输已禁用。
- 订阅 URL 直接向你输入的地址获取，而不是通过 Veloce 后端。该提供商会看到你的 IP 与请求元数据，并受其条款约束。
- 国旗在本地以 Unicode emoji 渲染，应用不会从外部 CDN 请求旗帜图片。

阅读[隐私政策](docs/privacy-policy.md)与[服务条款](docs/terms-of-service.md)，并按你分发应用所在司法辖区进行审核；它们也通过 `docs/` 目录发布到 GitHub Pages。

---

## 从源码构建

### 前置条件

- Flutter **3.47.0** stable（Dart 3.13+）— 使用 `.metadata` 中固定的版本
- JDK **21** 或更高（AGP 9.3 的 lint 使用 JDK 21 API）
- 与 `compileSdk` 匹配的 Android SDK（当前为 API 36）
- `android/app/libs/libXray.aar` 文件（已在仓库中）

### 调试 / 本地发布

```bash
flutter pub get
flutter analyze
flutter test
flutter run                     # 在已连接设备上调试
flutter build apk --debug
```

没有签名材料的本地发布构建会回退到 Android 调试密钥：

```bash
flutter build apk --release --split-per-abi
```

### 签名发布

1. **一次性**生成密钥库并保存在仓库之外：

   ```bash
   keytool -genkeypair -v \
     -keystore veloce-release.jks \
     -alias veloce \
     -keyalg RSA -keysize 4096 -validity 10000
   ```

2. 复制 `android/key.properties.example` 为 `android/key.properties` 并填写路径与密码。
3. 将 `.jks` 放到 `storeFile` 指向的位置（相对 `android/app/`）。
4. 构建：

   ```bash
   flutter build apk --release --split-per-abi \
     --obfuscate --split-debug-info=build/symbols
   ```

`android/key.properties`、`*.jks` 和 `*.keystore` 已被 git 忽略，切勿提交。

### CI 与自动发布

- `.github/workflows/android-ci.yml` 在 push/PR 时运行 `flutter analyze`、`flutter test` 与调试 APK 构建。
- `.github/workflows/android-release.yml` 在 `v*` 标签上运行，校验标签与 `pubspec.yaml` 一致，要求以下四个签名密钥，验证来自主后端的正常与去广告配置签名，构建按 ABI 的发布 APK 以及通用 `app-release.apk`，写入 `SHA256SUMS.txt`，上传 Dart 符号为私有工件，并发布 GitHub Release。
- 打标签前先部署后端签名更改。发布门槛使用 `tool/verify_live_signatures.dart`；若后端仍提供未签名配置或缺少 `.sig` 文件，工作流会在构建前失败。

打标签前配置以下仓库密钥：

| Secret | 值 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | `base64 -w0 veloce-release.jks`（Windows PowerShell：`[Convert]::ToBase64String([IO.File]::ReadAllBytes("veloce-release.jks"))`） |
| `ANDROID_KEYSTORE_PASSWORD` | 密钥库密码 |
| `ANDROID_KEY_ALIAS` | `veloce`（或你的别名） |
| `ANDROID_KEY_PASSWORD` | 密钥密码 |

然后更新 `pubspec.yaml` 中的 `version:`，提交并推送匹配的标签：

```bash
git tag v1.2.1
git push origin v1.2.1
```

---

## 架构

```
lib/
  main.dart                     启动引导、providers、MaterialApp
  controllers/
    vpn_controller.dart         连接状态、API 调用、偏好设置
    split_tunneling_controller.dart
    update_controller.dart      GitHub release 检查与关闭状态
  screens/                      启动页、主页、节点、我的服务器、设置、分流隧道
  services/                     API 客户端、分享链接解析、服务器模型、版本服务
  theme/                        颜色、Material 主题、i18n
  widgets/                      国旗、图标、设计系统组件
android/app/src/main/kotlin/com/cadman/veloce/
  MainActivity.kt               MethodChannel 桥、VPN 权限、ping、速率
  VeloceVpnService.kt           VpnService + Xray TUN 生命周期、重连、健康/指标
  XrayConfigBuilder.kt          清洗下载的配置、添加安全监听并展开 geosite 规则
  VeloceTileService.kt          快捷设置磁贴
  VpnStarter.kt                 磁贴与开机共享的启动路径
  BootReceiver.kt               可选的开机自动连接
  SecureConfigStore.kt          使用 Keystore 加密配置与自定义服务器存储
```

客户端使用的后端契约：

- `GET /api/v1/candidates.json` → `{ "data": [{ "id", "city", "country", "country_code" }, ...] }`
- `GET /api/v1/xray/{configId}.json` → `{ "xray_config": { ... } }`
- `GET /api/v1/xray/{configId}.adblock.json` → 相同结构，去广告变体
- `GET /api/v1/xray/{configId}[.adblock].json.sig` → 针对响应原始字节的分离式 Ed25519 签名信封

API 客户端接受有序的基础 URL 列表（`lib/services/api_service.dart` 中的 `kCentralApiBases`）。1.2.1 只配置了主主机。

---

## 已知限制（1.2.1）

- 速率读取自 Xray 的回环监听器提供的隧道计数器。在第一个样本到达之前（连接后约一秒），或当 Xray 不提供计数器时，指示器显示 `n/a`，而不是数字。
- 自动重连限定为六次指数退避尝试；之后隧道停止，需要用户手动重连；激进的 OEM 电池管理也可能停止服务。
- 中心下发的配置必须携带 `lib/services/config_signing.dart` 中固定公钥之一的有效 Ed25519 签名。缺失、过期或无效的签名会被拒绝。加固会从白名单重建 Xray 根配置：仅保留一个受支持的代理与经过验证的拦截规则。`geosite:`（去广告列表）规则会从内置的 `geosite.dat` 在本地展开。用户导入的自定义服务器和订阅不在该签名范围内。
- 健康探测通过回环 SOCKS 连接公共 IP（`1.1.1.1:443` / `8.8.8.8:53`）；若服务器同时阻断这两个目标，即使其他流量正常也可能显示不健康。
- 分流是按应用而非按 UID/配置文件；工作资料与次要用户的行为可能因设备而异。
- 在激进的 OEM 电池管理下，Android 可能停止前台服务。可在 Android 设置中启用“始终开启的 VPN”获得更强保证。
- iPhone/iPad、Web 和桌面文件夹尚未实现，不要作为受支持目标发布。

---

## 参与贡献

欢迎提交 issue 和 pull request。请附上 Android 版本、设备型号、应用版本，遇到连接问题时提供脱敏的 logcat 片段。切勿在 issue 中粘贴完整的 Xray 配置或服务器凭据。

安全问题请按 [SECURITY.md](SECURITY.md) 私下报告，而不要公开 issue。

---

## 许可证

Veloce VPN 采用 **GNU Affero General Public License v3.0**（AGPL-3.0）许可。详见 [LICENSE](LICENSE)。

由于应用以 AGPL-3.0 分发，如果你修改后通过网络向用户提供服务，必须向这些用户提供你修改版本的对应源代码。内置的 `libXray`/`Xray-core` 原生库仍受其上游许可与声明约束；详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 及上游项目。

## 免责声明

Veloce 是网络工具，不保证匿名。请仅在遵守适用法律且获得服务器使用授权的前提下使用。维护者不对第三方服务器的运营或应用的滥用负责。
