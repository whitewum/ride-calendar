# 骑行日历 · Ride Calendar

一个用 SwiftUI 和 AppKit 写的 macOS 桌面骑行日历。它从你自己的 Strava 账号读取活动，在桌面显示每周骑行次数、骑行天数和运动分钟数。如果你用 Zwift 骑台，只要那次骑行已经同步到 Strava，日历就能读到它。

<p align="center">
  <img src="docs/screenshots/desktop-calendar.png" width="354" alt="Mac 桌面上的红橙色骑行日历，显示示例骑行次数、运动分钟和按周排列的训练圆点">
</p>

桌面日历预览（示例数据）。

- 默认显示最近 12 周。滚动可查看更早的周，菜单栏可切换到 4、26、52 周或全部历史。
- 深红色圆点代表室内骑行，橙色圆点代表其他骑行。圆点里的数字是当天的运动分钟数。
- 拖动卡片右下角可以调整大小，菜单栏也提供固定比例。可以在设置里让日历浮在其他窗口上方。
- 点周统计或某一天，会弹出打开 Strava 训练日志的确认窗。

## 快速开始

- 想让 AI 帮你安装和配置，可以跳到[交给 AI 配置](#交给-ai-配置)。
- 想自己动手，从下面的构建步骤开始。首次启动可以先看示例，不需要先建 Strava API 应用。

## 构建和运行

需要 macOS 14 或更新版本，以及带 Swift 6 的 Xcode 16 或 Command Line Tools。脚本会为当前 Mac 的处理器架构构建并进行本地签名，无需安装第三方依赖。

```sh
xcode-select --install
```

安装完命令行工具后，在项目目录里执行下面两行。已经装好 Xcode 或 Command Line Tools 的话，可以直接执行。

```sh
./build.sh
open "build/骑行日历.app"
```

打开后，桌面会显示示例数据，菜单栏会出现自行车图标。可以先试滚动和缩放，再决定是否连接 Strava。

## 连接你自己的 Strava

1. 打开 [Strava API 设置](https://www.strava.com/settings/api)，用自己的账号创建 API 应用。Strava 目前要求创建者拥有有效订阅。应用名称可以填「骑行日历」，网站可填 `https://www.strava.com`，授权回调域填 `127.0.0.1`。如果提示先上传应用图标，可以选本项目的 [自行车图标](RideCalendar-icon.png)。
2. 点 Mac 菜单栏的自行车图标，进入「连接 Strava 与设置」。填写 API 设置页面上的「客户 ID」，再在「客户端密钥」那一行点「显示」，复制并粘贴到 App。页面上的访问令牌和刷新令牌可以跳过。
3. 点 App 里的「打开浏览器授权」，在 Strava 网页确认后回到日历。首次同步默认读取最近 12 周。桌面角标从「示例数据」变为「STRAVA」，底部会显示「上次同步」，就可以对照 Strava 检查最近的一次运动。

每个人都用自己的 Strava API 应用和账号。新建的 API 应用默认允许创建者本人授权。如果 Zwift 活动在 Strava 里还没出现，请先检查 Zwift 的 Strava 连接。此 App 只连接 Strava。[Strava 开发入门](https://developers.strava.com/docs/getting-started/)

<details>
<summary>查看 Strava 配置截图</summary>

**创建 API 应用。** 在表单靠下的位置填写「网站」和「授权回调域」。回调域填 `127.0.0.1`。

<img src="docs/screenshots/strava-api-form.png" width="400" alt="Strava 创建 API 应用表单的网站、应用说明和授权回调域字段">

**找到客户 ID 和客户端密钥。** 创建应用并上传图标后，配置页会出现这两行。点「客户端密钥」旁的「显示」即可复制密钥。

<img src="docs/screenshots/strava-api-credentials.png" width="650" alt="Strava API 设置中的客户 ID 和客户端密钥字段，客户 ID 已遮蔽">

**查看原版训练日志。** 骑行日历里的「打开训练日志」会带你回到 Strava 的周视图。

<img src="docs/screenshots/strava-training-log.png" width="750" alt="Strava 训练日志表头，按周一到周日排列">

</details>

## 交给 AI 配置

把这个仓库的地址或本地文件夹交给能操作你 Mac 的 AI 助手，再复制下面这段：

> 帮我在这台 Mac 上安装并配置 Ride Calendar。先读仓库的 README，检查 macOS 和 Swift 工具链，构建并打开 App，确认桌面出现示例日历。然后打开 Strava API 设置和 App 的「连接 Strava 与设置」，按 README 带我完成需要我亲自操作的步骤。Client Secret 由我自己从 Strava 粘贴到本机 App，网页上的授权也由我确认。完成后帮我验证同步结果，让我看到已有的 Strava 骑行记录。

### 给 AI 助手的操作说明

1. 在项目目录用 `sw_vers` 和 `xcrun swiftc --version` 检查环境。工具链可用后运行 `./build.sh`，再运行 `open "build/骑行日历.app" --args --settings`，打开 App 和配置窗口。如果 App 已经在运行，可以从菜单栏的自行车图标打开设置。
2. 可以打开 [Strava API 设置](https://www.strava.com/settings/api) 并告诉使用者要填哪些值。需要登录、同意 API 协议、复制客户端密钥或在浏览器授权时，把这些步骤交给使用者。密钥和令牌留在本机 App 和钥匙串；聊天、命令参数、源码、日志和截图都无需包含它们。
3. 使用者完成授权后，检查日历角标和同步时间。若 App 报错，优先核对回调域 `127.0.0.1`、客户 ID 和客户端密钥是否来自同一个 API 应用，再看 App 显示的错误文字。排查过程只需要错误文字。若同步成功但缺一条 Zwift 骑行，请先确认那条骑行已出现在 Strava。

## 本地数据

应用通过 Strava OAuth 请求活动读取权限 `activity:read_all`，以便读取你设为仅自己可见的活动。OAuth 回调只监听本机。客户端密钥和令牌保存在 macOS 钥匙串，活动摘要缓存在 `~/Library/Application Support/RideCalendar/`。项目没有后台服务器。

「移除本机连接」会清除本机凭据和活动缓存。如要撤销 Strava 端的授权，可以到 [Strava 我的应用程序](https://www.strava.com/settings/apps) 操作。重新构建本地签名的 App 后，macOS 可能会再次询问钥匙串访问权限。

## 源码

- `Sources/RideApp.swift` 管理桌面窗口、菜单栏和训练日志确认窗。
- `Sources/RideViews.swift` 定义日历界面和设置。
- `Sources/RideStore.swift` 管理 Strava 同步与本地缓存。
- `Sources/Strava.swift` 实现 OAuth、钥匙串和 Strava API 调用。
- `Sources/Training.swift` 处理活动分类和周历汇总。

## 许可证

本项目使用 [MIT 许可证](LICENSE)。
