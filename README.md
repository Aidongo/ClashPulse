# Clash Pulse

2.0 本机版，面向 macOS Sonoma 和 Clash Verge Rev。原生 WidgetKit 组件已从图库添加到主屏，默认无常驻应用、菜单栏图标或悬浮窗口。系统需要保留宿主包 `~/Applications/ClashPulse.app`。

## 使用

- 在桌面右键进入“编辑小组件”，搜索 **ClashPulse**，选择小、中、大。图库预览标有“示例”。大号显示活跃数、直连与其他连接、采样上下行速度、TCP/UDP 和按连接数排名的前三个进程。系统可能缓存并展示这些进程名，桌面不展示域名、IP 或节点名。
- 时间线每次请求都直接读取本机 Clash 两次，间隔约 1 秒。组件请求 15 分钟后再次更新，实际刷新由 [WidgetKit 调度](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date)。卡片上的时间是采样时间。内核不可用时显示未连接。
- 点击组件查看实时连接。详情按 2 秒采样，支持搜索目标、进程、节点、规则，可按建立时间或流量排序，点击一行查看链路。关闭详情后宿主退出。双击宿主包也可查看详情。

![大号组件示例，使用虚构数据](Docs/大号组件示例.png)

![连接列表，使用虚构数据](Docs/连接列表示例.png)

## 数据与安全

`Sources/Read.c` 只通过 `/tmp/verge/verge-mihomo.sock` 发出 `GET /connections`，禁用代理与重定向，单次超时 1.6 秒，响应上限 16 MiB。扩展使用本机临时签名，沙盒只针对这个 Unix 套接字添加出站许可。无需监听端口或读取密钥，不记录连接明细。2.0 不再读写旧版 summary.json。

数据仅覆盖 Mihomo 报告的连接。速度按内核累计流量差除以实际采样间隔计算，按 1024 进位。节点取 `chains.first`，界面将链路逆序显示为策略到节点，DIRECT 为直连。它表达内核选中的适配器，不验证公网出口。参见 [Mihomo v1.19.19 Chain 定义](https://github.com/MetaCubeX/mihomo/blob/v1.19.19/constant/adapters.go) 和 [策略组追加链路](https://github.com/MetaCubeX/mihomo/blob/v1.19.19/adapter/outboundgroup/selector.go)。

## 构建与验证

需要本机 Swift、macOS 14 SDK、系统 libcurl、iconutil 和 codesign。无需安装第三方依赖。以下命令在源码目录运行。

```sh
./test.sh
./test.sh --live
./test-ui.sh
./build.sh
```

第二项使用本机 Clash 只读接口，第三项检查进程/协议统计和模拟连接列表。构建产物为 `.build/ClashPulse.app`。扩展使用 macOS 的 NSExtensionMain 入口并保留 Swift 的 main。仅执行 pluginkit 无法证明图库已加载，需要在系统图库验证三种尺寸和桌面时间线。使用本机临时签名，未公证，不用于公开分发。

更新时先关闭详情，再替换个人应用程序目录中的包。运行 `open -g -W ~/Applications/ClashPulse.app --args --register-widget` 可在后台请求刷新并自动退出。若要移除，从系统桌面移除小组件后再移除宿主。旧版汇总文件在 `~/Library/Application Support/cn.arbin.ClashPulse/summary.json`，不影响新版运行。
