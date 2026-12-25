# OpenClash 订阅更新分流

三个内置配置提供手动策略 `Subscription`，首次使用选择 `DIRECT`。也可选现有 `Proxy` 策略或单个节点。Mihomo 使用原有的选择持久化设置。

- 管理的是内置配置所用的 `Subscribe` 更新任务。首次启动尚无核心时可以直连取回订阅。URL 仍在 OpenClash 的订阅设置中填写，切换 URL 后可以直接更新。
- 直连更新使用独立的 DNSPod DoH，校验 DNS 和订阅站点的 TLS 证书。只有该次下载使用 OpenClash 已有的路由器输出豁免。订阅服务器地址随 DNS 查询获取。
- 选节点时，下载器通过绑定在 `127.0.0.1:17914` 的 SOCKS 入口进入 `Subscription`。域名随 SOCKS 请求交给 Mihomo，失败会保留现有配置并报告错误。需要恢复订阅时，可以在面板把 `Subscription` 切回 `DIRECT`。
- OpenClash 继续处理原有请求头、ETag、下载校验和文件替换。成功保存后热刷新运行中的文件 provider。此更新任务的日志省略订阅地址和自定义请求头。

已升级的设备如果仍使用旧的运行配置，在 OpenClash 应用一次内置配置即可加载该策略。随后在面板选择 `Subscription → DIRECT`，到配置订阅中更新 `Subscribe`，再确认节点重新出现。
