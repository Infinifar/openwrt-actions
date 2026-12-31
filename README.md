2026-11-05: [US-AI includes all San Jose names](docs/openclash-us-ai-all-san-jose.md); no numeric restriction; manual and stored selections preserved.

2026-11-01: [Dedicated GitHub / MCP routing](docs/openclash-github-routing.md) in all three profiles; Proxy default, ghcr.io remains Docker; no IPv6 or stored-selection changes.

2026-10-25: [Tailscale LuCI upstream #81 integration](docs/tailscale-upstream-81.md); refresh master before each build, without restoring the old UI/worker overlay.

# OpenWrt / LEDE 公开配置模板

这是经过脱敏的构建模板，不是任何生产路由器的恢复包。它保留可复用的构建、DNS、策略组及校验代码；私有部署仓库与设备不受本仓库更新影响。

## 保留的功能

- OpenClash / Mihomo、独立更新的 Zashboard，以及 AI、US-AI、Google、Docker 策略和规则。
- AdGuard Home 规则磁盘持久化、每天更新，MosDNS 同源 hosts 同步与缓存优化。
- 基于 alecthw 修改版的 MosDNS，补充 stats_api；源码固定引用公开的 [Infinifar/mosdns](https://github.com/Infinifar/mosdns)。
- Tailscale nftables 默认选项、connmark 依赖、LuCI 应用与防火墙重载兼容补丁。
- Beszel Agent 安装支持，Argon 主题依赖及安装完整性校验。两个目标均排除 ZeroTier。
- Net-SNMP 5.9.4-r3 和 udpxy 1.0-25.2 由源码构建。
- x86 的 QEMU Guest Agent；ShadowSocksR Plus 保持禁用。

`Proxy` 保持手动选择，默认现有美国国家组，并新增可选 `US-AI`；其他选项、AI/Google 默认和国家组 Auto/Manual 行为不变。已有选择缓存不会因排序变化而迁移，详见 [Proxy 默认与选择持久化](docs/openclash-proxy-defaults.md)。公开模板仍无节点，须自行导入后使用。

`Others` 只列出当前模板各地区组都未匹配的订阅节点，供手动选择。两份 APP 模板排除香港、新加坡、日本、美国、台湾、英国、韩国和印度组已匹配的节点。Only_CN 只排除前四组。筛选沿用各组的节点名称规则，剩余列表为空时使用 `REJECT`。Zashboard 将 `AI` 和 `Others` 放入策略组，`US-AI` 保留在节点组。

Antigravity 与 Gemini（包括 Gemini 规则集）统一使用 `Google`，不再进入 `AI`；OpenAI、Claude、Copilot 保持原分流。现有 QUIC 限制及节点选择不变，详见 [Google 服务分流](docs/openclash-google-routing.md)。

## 本公开版刻意不包含

代理订阅和节点、账号密码及密码哈希、VPN 登录状态和私钥、ZeroTier 网络身份、Beszel 授权、私人域名及未授权的 IP/MAC、生产防火墙和其他网络拓扑、个人壁纸、原始备份与私有 GitLab 提交历史。下述明确保留的 LAN 地址和网关是例外。

- 订阅文件只有 `proxies: []`，三个配置保留禁用的 Subscribe4AI HTTP 订阅示例。
- Tailscale 不通告子网/出口，不启用中继，也没有登录状态；Beszel 由用户自行配置 Hub 后连接。
- OpenClash、AdGuard、VPN、监控服务默认不自动启用。AdGuard 管理地址及配置中的 Mihomo 外控仅监听回环地址。
- 按明确要求保留 LAN 地址 `192.168.11.4`、网关 `192.168.11.1`；首次初始化时删除逻辑 WAN/WAN6 接口，并关闭 LAN 的 IPv4 DHCP 服务（dhcp.lan.ignore=1）。不存在的 WAN 接口不导致初始化失败。
- 保留 LAN6 DHCPv6 客户端：绑定 LAN（兼容 device/ifname），尝试获取上游 IPv6 地址/前缀，不接受上游 DNS；不使用本机 LAN ip6assign。首个防火墙区域确为 lan 时将 lan6 加入其中。
- 保留 dnsmasq 的 DNS 监听3553、关闭自身缓存及 DNS 重定向，上游转发127.0.0.1:5335（MosDNS），53端口留给 AdGuard。重复执行不会重复添加这些上游/接口列表项。
- 不恢复私人 MAC、SSH 或设备身份。RA/DHCPv6服务端设置不在本次恢复范围；LAN6客户端不等于启用代理IPv6。
- Argon 使用无个人内容、无元数据的纯色占位图，仍校验主题真实安装与依赖。

不要把本模板视为“刷入即可复原”的个人固件。首次部署必须自行设置密码、导入节点、配置网络和服务，然后再启用对应服务。不要将填写后的文件推回公开仓库。

## 获取与校验

```sh
git clone --recurse-submodules https://github.com/Infinifar/openwrt-actions.git
cd openwrt-actions
python3 -B scripts/validate-public-config.py
bash scripts/validate-personal-config.sh
```

需要 Python 3 + PyYAML、Ruby 和 Node.js。兼容入口 validate-personal-config.sh 在公开版校验的是“无账号、无设备身份、无生产重写”的安全模板，同时保留功能回归；不是要求导入个人配置。

GitHub Actions 中的 x86 / N1 构建均只接受手动触发；普通 push 不自动编译。公开版依赖不需要任何私有源码部署令牌。构建和发布使用 GitHub 提供的 GITHUB_TOKEN，不要求填写个人访问令牌。此次公开同步没有编译固件。

本地编译入口为 localbuild.sh，请先查看其用法并提供足够磁盘空间。公开模板未作为完整固件重新编译或刷机验收，不能将离线校验当作硬件兼容证明。

## 自行部署时

1. 设置路由器管理密码，确认 LAN/DHCP/防火墙符合自己的拓扑。
2. 配置 AdGuard 的本地账号、监听地址和需要的精确重写；默认重写列表为空。DNS 链路涉及 OpenClash 7874 / MosDNS 5335，先配置完整链路再启用 AdGuard。
3. 在本地导入订阅，并设置 Mihomo 外控密钥和允许访问范围；US-AI 需要名称匹配的节点，空组按原规则拒绝回退。
4. 按需登录 Tailscale 或填写 Beszel hub/key/token；不要复用别人的设备状态文件。
5. 同源 DNS 示例默认使用 example.com 域名范围，部署时将同步脚本里的示例范围替换成自己的域名；不要另做相互循环的 DNS 转发。

代码和外部组件的来源见 [CREDITS.md](CREDITS.md)，脱敏范围及检查边界见 [PUBLICATION.md](PUBLICATION.md)。原构建项目的 MIT 许可证保留，各子项目遵循自己的许可证；MosDNS 为 GPL-3.0。
