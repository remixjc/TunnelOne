<p align="center">
  <img src="website/assets/icon.svg" width="88" alt="TunnelOne">
</p>
<h1 align="center">TunnelOne · 隧行</h1>
<p align="center">一次连接，让 WireGuard 与代理各就其位。</p>
<p align="center">
  <a href="https://remixjc.github.io/TunnelOne/">项目官网</a> ·
  <a href="https://remixjc.github.io/TunnelOne/prototype.html">交互原型</a> ·
  <a href="https://github.com/remixjc/TunnelOne/releases/latest">下载正式版</a> ·
  <a href="docs/windows.md">Windows 指南</a> ·
  <a href="docs/signing.md">macOS 签名与发布</a>
</p>
<p align="center">
  <a href="https://github.com/remixjc/TunnelOne/actions/workflows/build.yml"><img src="https://github.com/remixjc/TunnelOne/actions/workflows/build.yml/badge.svg" alt="macOS and Windows build"></a>
  <a href="https://github.com/remixjc/TunnelOne/actions/workflows/pages.yml"><img src="https://github.com/remixjc/TunnelOne/actions/workflows/pages.yml/badge.svg" alt="Pages"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-153c36" alt="macOS 13 or newer">
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011-465fff" alt="Windows 10 and 11">
  <img src="https://img.shields.io/badge/license-GPL--3.0-b7f7c1" alt="GPL-3.0">
</p>

TunnelOne 是面向 **macOS 和 Windows** 的 WireGuard 客户端，为每个隧道提供「连接时沿用系统代理」设置。用户在任意代理客户端开启系统代理后，TunnelOne 沿用当前规则。连接时不启动代理客户端，不读取客户端私有配置，也不要求固定端口。

**当前正式版 v1.0.2（macOS build 16）。** macOS 提供 Developer ID 签名和 Apple 公证的通用版。Windows 支持 Windows 10 2004+ / Windows 11 的 x64 与 ARM64 原生应用、安装 EXE 与便携 ZIP。Windows 安装包带官方 WireGuard MSI 和 .NET 运行时；未配置 Windows 签名证书时，TunnelOne EXE 未签名。详见 [Windows 使用、构建与边界](docs/windows.md)。

macOS 支持独立的 HTTP / HTTPS / SOCKS 地址和端口、PAC 与绕过规则。没有系统代理时仅连接 WireGuard；已配置但无法访问时明确报错。连接期间监听来源网络服务的代理变化并更新本次隧道。新导入隧道默认启用自动沿用；保留已有隧道的开关设置和历史内置配置。实现与边界见[系统代理继承方案](docs/design/system-proxy-inheritance.md)，实际验收见[验收记录](docs/acceptance.md)。

发布流水线提供 Apple Silicon / Intel 通用应用、Developer ID 签名、Apple 公证、staple、DMG 和 ZIP。请选择 Release 中的 `-signed` 安装包；`-preview` 仅供开发。

English: A macOS and Windows WireGuard client that uses the user's existing system proxy. macOS uses a signed, notarized System Extension; Windows uses the official WireGuard service, DPAPI storage and system proxy verification. Windows x64 / ARM64 installers and self-contained portable ZIPs are built by GitHub Actions. See [Windows documentation](docs/windows.md) for platform differences and validation limits.

## 平台支持

| | macOS | Windows |
| --- | --- | --- |
| 系统 / 架构 | macOS 13+，Apple Silicon + Intel universal | Windows 10 2004+ / 11，x64 / ARM64 |
| 隧道后端 | Network / System Extension | 官方 WireGuard for Windows 服务与驱动 |
| 配置与统计 | `.conf` / ZIP、新建、编辑、导出、握手与流量 | `.conf` / ZIP、新建、编辑、导出、握手与流量 |
| 代理 | 快照同步到隧道临时网络设置 | 沿用现有用户系统代理，不修改全局设置 |
| 检查 / 回滚 | 连接前后与来源设置变化检查，失败断开 | 连接前后与每 4 秒设置变化检查，失败移除本次服务 |
| 凭据存储 | 用户钥匙串 | 用户 DPAPI；服务配置使用机器 DPAPI 与受限 ACL |
| 桌面集成 | 菜单栏、按需连接、关闭窗口后保持连接 | 系统托盘；关闭窗口断开，启动清理遗留服务 |
| 分发 | Developer ID + 公证 ZIP / DMG | 自包含 ZIP / 安装 EXE；可选 Authenticode |

Windows 尚无按需连接、macOS 历史内置 Mihomo 模式和应用内自动更新。ARM64 已交叉编译，ARM64 实机及真实远端 VPN / 代理组合验收尚待完成；服务运行不代表已完成握手。

## 为什么做 TunnelOne

WireGuard 可以承担底层上网路由，但连接后生效的隧道网络设置不一定包含已有的系统代理。反复切换两个客户端、手动补代理并不适合作为日常流程。

TunnelOne 为每个隧道保存代理偏好。macOS 由 Network Extension 随隧道应用，菜单栏、按需连接和主窗口共用设置，关闭主窗口后扩展仍管理连接。Windows 使用官方隧道服务与用户现有系统代理，窗口和托盘共用连接状态，退出时断开。

## macOS 功能与实现范围

| 功能 | v1.0.2 macOS 实现 |
| --- | --- |
| WireGuard 隧道管理 | 基于官方 macOS 客户端：新建、导入 `.conf` / ZIP、编辑、启停、删除、导出 |
| 多对端与运行信息 | 公钥、地址、DNS、MTU、AllowedIPs、Endpoint、保活、握手与收发统计 |
| macOS 集成 | 原生 AppKit、菜单栏、Wi-Fi / 以太网按需连接、日志、用户钥匙串、系统扩展安装与移除 |
| 进程与配置隔离 | XPC 每条消息校验签名，系统配置按 UID 隔离；Mihomo 以普通用户身份运行 |
| 每隧道代理开关 | 新隧道默认自动沿用；保留已有偏好；与标准 `.conf` 分开保存 |
| 默认代理入口 | 读取当前生效的系统代理，兼容标准系统代理客户端，不启动指定软件 |
| 安全启动 | 连接前验证代理；系统 Connected 后同步临时代理并验证实际系统请求；失败回滚本次连接 |
| 历史内置配置 | 保留旧配置的内置核心运行支持；主窗口不再引导导入 YAML 或选择新节点 |
| 官网与原型 | 响应式静态官网、可交互模拟、独立设计原型、GitHub Pages 自动部署 |
| 构建与发布 | Apple Silicon + Intel universal；ZIP、DMG、SHA-256；tag 触发签名、公证及发布 |

当前**没有**实现订阅 URL 管理、节点可视化选择、测速、应用内自动更新和独立的全应用 TUN 代理。节点、规则和订阅继续由用户选择的代理客户端管理。原型内的数据与连接为模拟；应用窗口读取实际隧道状态、统计和扩展检查报告，不使用模拟结果。

## macOS 工作原理

1. 连接前读取当前生效的系统代理，分别保存 HTTP、HTTPS、SOCKS、PAC 和绕过规则。通过系统网络栈验证快照对应的访问规则。
2. 启动用户选择的 WireGuard 隧道，优先通过 NEProxySettings 设置 HTTP / HTTPS / PAC。等待系统 Connected 与一秒稳定期后，定位属于本次接口的临时网络服务，将完整代理字典（含 SOCKS）同步到其 State。
3. 核对实际生效的代理与快照一致，再通过默认系统代理规则请求 Google。全 IPv4 隧道还会通过本次接口直连百度。macOS 15 及以上若 350 毫秒内未通过，会并行尝试通过同一隧道访问 `https://1.12.12.12/`。备用 IP 通过只说明隧道能直连该地址，连通性检查会标注「未验证 DNS」。仅内网隧道跳过公网直连检查。
4. 监听物理网络服务的代理变化，更新本次隧道并重新验证；不把自身写入的 VPN 配置作为新来源。失败时断开本次 WireGuard，保留用户的来源代理。
5. 断开时由系统撤销该隧道的临时网络设置，不向物理网络或永久 Setup 写回旧快照。

系统代理仅影响遵循它的应用，不保证 UDP 或忽略系统代理的程序经过代理。代理客户端的节点出站仍受其自身接口绑定和 WireGuard AllowedIPs 影响，不保证所有节点连接都强制从 WireGuard 出口发出。仅 TUN / 其他 VPN、WPAD 和额外认证代理属于单独的兼容范围。

历史内置 Mihomo 模式继续保留，使用其独立的 YAML、端口和接口绑定设置；自动沿用系统代理不使用这些字段。

## 使用方法

**Windows：** 下载对应架构的 `-setup.exe`，安装后以自己的管理员账户启动，导入 WireGuard 配置，在代理客户端启用系统代理，然后连接。便携版先安装包内 `Dependencies/wireguard.msi`。最小化后可从托盘恢复；关闭窗口会断开连接。完整步骤及数据位置见 [Windows 指南](docs/windows.md)。

**macOS：**

以下连接步骤针对已完成正确签名的构建。使用预览前请先阅读[签名指南](docs/signing.md)。

1. 把 signed 应用放到 `/Applications`，打开 TunnelOne，按系统提示允许网络扩展。
2. 导入 WireGuard `.conf` 或 ZIP；首次连接允许系统添加 VPN 配置。
3. 在自己的代理客户端中启用系统代理并确认可以访问网络，使用其已有端口、节点与规则。
4. 选中隧道，保留「连接时沿用系统代理」，然后点击「开启」。没有系统代理时会明确显示本次仅连接 WireGuard。
5. 若代理已配置但不可用，应用显示实际失败原因；不要将连接失败当成代理已生效。

修改代理开关前需断开隧道并关闭按需连接；新导入隧道默认自动沿用，旧隧道保留原开关状态。标准 WireGuard 导出不包含代理偏好。历史内置模式可继续使用，关闭再开启主窗口开关会改为自动沿用。按需连接同样执行扩展内检查，依赖已有代理服务可用。

`examples/proxy.yaml` 是不含节点凭据的 DIRECT 示例，只用于理解格式，不提供网络服务。代理 YAML 首先做 UTF-8 与大小检查，连接时再由 YAML 解析器和 Mihomo 校验。

## 手动检查更新

macOS 可从应用菜单或「设置 → 关于隧行」选择「检查更新」，Windows 可从侧栏或托盘菜单进入。只在点击时查询 GitHub Releases，包含预发布版。macOS 筛选带签名版通用 DMG 的发布，Windows 按正在运行的程序架构匹配安装包。

版本查询优先直连 GitHub，超时、限流或没有可用数据时自动尝试第三方节点 gh-proxy.com。节点数据可能有延迟。发现新版后单独用 HEAD 请求检查安装包的可达性，直连异常时再检查加速线路。两条下载线路都未能确认时，优先显示 GitHub 发布页。检查不下载完整安装包，也不发送隧道配置、密钥或日志。

可自行选择 GitHub 直连、gh-proxy.com 加速或查看发布页。确认后交给浏览器下载，客户端不会自动安装。加速节点可以看到访问 IP 和所请求的公开资源路径。使用第三方下载时，安装前请与 GitHub 官方发布页独立核对 SHA-256。

如果 macOS 显示连接前检查失败且错误码为 -1200，表示与检测网站建立 TLS 连接失败。先在代理客户端检查节点能否访问 https://www.google.com/generate_204 （正常返回 204，页面为空），必要时更换节点并重新连接。此阶段 WireGuard 尚未启动。

## 开发与构建

Windows 开发使用 .NET 10 SDK、PowerShell 和 Inno Setup 6，可在 Windows 机器交叉生成两个架构：

```powershell
dotnet run --project Windows/TunnelOne.Tests -c Release
./scripts/build-windows.ps1 -Architecture x64
./scripts/build-windows.ps1 -Architecture arm64
```

产物在 `dist/`。不生成安装包时可加 `-SkipInstaller`。真实隔离服务测试及可选签名见 [Windows 指南](docs/windows.md#开发测试与发布)。以下为 macOS 构建步骤。

需要 macOS 13+、完整 Xcode 15+、Python 3.12+ 和 XcodeGen。已在 Xcode 27.0 上进行本地构建验证；CI 使用 GitHub macOS runner。

```bash
git clone git@github.com:remixjc/TunnelOne.git
cd TunnelOne
brew install xcodegen python@3.12
bash scripts/build.sh
```

构建脚本会：

- 从官方地址获取固定版本依赖并校验 SHA-256。
- 使用隔离的 `.tools/go` 构建 WireGuard Go bridge 与核心启动器；不修改全局 Go 安装。
- 生成 `TunnelOne.xcodeproj`，构建 `arm64` + `x86_64` 应用和扩展，嵌入 universal Mihomo。

产物：`build/DerivedData/Build/Products/Release/TunnelOne.app`。

WireGuard 上游固定的 Go runtime 补丁需要 **Go 1.19.13**；这是构建兼容性约束，不能直接切到新 Go。`scripts/dependencies.lock.json` 与 Go `go.sum` 固定输入。正式版前应完成 WireGuard 后端与工具链升级审计。

下载 Go 模块受限时，可在本次命令中设置自己的 `GOPROXY`，例如：

```bash
GOPROXY=https://goproxy.cn,direct bash scripts/build.sh
```

### 测试与打包

```bash
bash scripts/test.sh
node scripts/client-ui.test.cjs
bash scripts/test_native_ui.sh
bash scripts/package.sh preview

# 网站测试（需 Node.js）
npm ci
npx playwright install chromium
npm run test:site

# 本地预览官网
python3 -m http.server 8080 --directory website
```

测试覆盖代理偏好校验、数据损坏时拒绝启动、配置往返、YAML 中危险路由与监听设置的覆盖，以及官网连接/开关交互与移动端布局。签名后的真实联网验收另见[测试清单](docs/acceptance.md)。

### 签名构建

```bash
cp Config/Signing.xcconfig.example Config/Signing.xcconfig
# 填写自己的 Team、签名身份，配置匹配的 App ID / profiles
bash scripts/build.sh --signed
```

正式直发使用 Developer ID Application、主应用和系统扩展的专属 Developer ID profiles，以及 `packet-tunnel-provider-systemextension` 权限；App Group 必须一致。不要把证书、私钥或 provisioning profiles 提交到仓库。完整流程见[签名与公证](docs/signing.md)。

## 自动化

| 触发 | 工作流 | 结果 |
| --- | --- | --- |
| PR、push 到 main、手动触发 | `build.yml` + `windows.yml` | 编译测试 macOS 与 Windows x64 / ARM64；上传 ZIP / DMG / 安装 EXE 与校验文件 |
| push 到 main（网站更新）、手动触发 | `pages.yml` | 测试官网并部署 `website/` 到 GitHub Pages |
| push `v*` tag | `build.yml` | 检查版本，等待全部平台成功，签名公证 macOS，合并 Windows 安装包与源码到同一个 Release |
| 手动触发 | `windows.yml` | 单独测试与构建两个 Windows 架构，上传 artifact |
| 手动触发（需签名环境） | `signed-build.yml` | 签名开发构建并上传 artifact，不提升正式版 |

发布新版本（签名凭据齐全时自动公证）：

```bash
git tag v1.0.2
git push origin v1.0.2
```

后续版本先更新 `VERSION` 与 `project.yml`，添加 `docs/releases/<版本>.md`，再推送对应 tag。工作流拒绝版本不一致的发布，且不会把未签名预览标成正式版。签名版本默认仍为 Beta；完成真实设备验收后才将仓库变量 `RELEASE_CHANNEL` 改为 `stable`。

## 项目结构

```text
Sources/
  WireGuardApp/               原生 macOS 应用、代理设置与扩展安装
  SystemExtension/           系统扩展入口、认证 XPC、root 配置隔离
  WireGuardNetworkExtension/  WireGuard + 代理生命周期
  WireGuardKit*/              上游 WireGuard 底层组件
  Shared/                    钥匙串、日志、配置与代理文件存储
  TunnelOneShared/           可独立测试的代理偏好模型
CoreLauncher/                YAML 规范化、核心进程与父进程监控
Windows/                     Windows 原生 UI、DPAPI、官方服务桥接与测试
Tests/                       Swift 偏好模型测试
website/                     官网与设计原型
docs/                        签名、架构、验收及发布说明
scripts/                     依赖锁定、构建、测试与打包
.github/workflows/           CI、Pages 和发布
```

保留的 iOS 上游源码不属于当前构建目标；当前桌面构建支持 macOS 与 Windows。

## 数据与隐私

Windows 用户配置在 `%LOCALAPPDATA%\TunnelOne\Profiles` 中由当前用户 DPAPI 加密。服务配置位于 `%ProgramData%\TunnelOne` 的账户隔离目录，采用机器 DPAPI 和 SYSTEM / 管理员 ACL，正常断开删除。导出标准 `.conf` 包含明文私钥。更多信息见 [Windows 存储与恢复](docs/windows.md#存储与恢复)。以下描述适用于 macOS。

WireGuard 私钥继续使用系统钥匙串和上游访问控制。代理 YAML 存在本机 App Group 容器 `ProxyProfiles/<UUID>.yaml`，目录权限 `0700`、文件权限 `0600`；它包含敏感节点信息，当前不额外加密。配置不会上传到项目服务器，应用没有遥测。YAML 中的远程 provider 仍可能按其自身配置访问订阅与规则服务。

运行时派生配置位于对应 profile 的私有缓存目录，正常停止时删除。异常退出可能留下文件。重新导入会创建新 profile；旧 profile 暂不自动清理。清理前请断开隧道并确认配置不再使用。

请勿在 issue 中贴出私钥、预共享密钥、真实订阅 URL 或完整代理 YAML。导出标准 WireGuard 配置会包含私钥。

## 许可证与致谢

新增代码及 TunnelOne 修改采用 **GPL-3.0-or-later**。WireGuard 官方代码保留 MIT 许可证及原始版权声明；独立 Mihomo 二进制采用 GPL-3.0。发布附带相应源码与第三方声明。详情见 [ThirdParty/NOTICE.md](ThirdParty/NOTICE.md) 和[源码获取说明](docs/third-party.md)。

本项目与 WireGuard LLC、MetaCubeX 无隶属关系。感谢 WireGuard Apple、wireguard-go、Mihomo 与 YAML v3 的贡献者。
