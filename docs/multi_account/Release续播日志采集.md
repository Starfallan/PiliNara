# Android Release 续播诊断日志

诊断分支：`debug/multi-account-progress-20261203`。本分支默认启用 `[ProgressTrace]`，正式 `Build` 工作流生成的 Release APK 也会输出，不需要打开应用内日志设置。`trace.start` 包含构建 SHA、版本及 `releaseMode`。这是诊断版本，原有续播和历史上报逻辑仍保留。

## 采集步骤

1. 安装该分支的 Android Release APK，用其他客户端为测试视频建立一段明确的历史进度，退出其他客户端的播放页面。记录取流账号、记录观看账号是否不同。
2. 手机连接电脑并允许 USB 调试。进入视频前，在 PowerShell 中启动以下命令（`adb` 不在 PATH 时替换为实际路径）：

   ```powershell
   adb logcat -v threadtime 'flutter:I' '*:S' > progress-release.log
   ```

3. 进入视频，等待“已跳转”提示。显示进度条确认实际位置，等约 15 秒后返回上一页；保持日志采集再等 10 秒，以记录退出时上报和异步响应。若只在自动全屏、切换画质、进入后台等操作后出现，按原来的方式复现。
4. 按 `Ctrl+C` 停止采集，提供 `progress-release.log` 和实际操作顺序。请保留从进入视频前到退出后的整段日志。只提供“已跳转”附近几行会缺失历史覆盖的证据。

测试过程仍可能覆盖该视频的历史进度。下一次复现前，需要重新建立历史；接口已返回零时无法验证恢复旧位置的过程。无需为了本次测试开启额外的 HTTP 抓包。

## 日志内容与关联

| 事件 | 用途 |
| --- | --- |
| `http.request/response/error` | 实际绑定账号、视频标识、响应业务状态、历史进度、心跳实际请求秒数；`request` 关联请求及重试 |
| `playUrl.*` / `playInfo.*` | 播放地址与播放信息返回、起点选择、是否满足续播条件；`info` 关联 WBI/V2 请求与页面处理 |
| `page.playerInit.*` / `quality.*` | 页面初始化、显式起点、画质/全屏引发的重新初始化 |
| `media.open.*` | 每次打开媒体的原因、起点、选项、调用来源；`open` 关联媒体打开过程 |
| `seek.*` / `resume.*` | 请求跳转、Future 返回、提示出现的时刻 |
| `native.*` / `stream.*` | mpv 加载/卸载 hook、原生日志与只读属性、真实位置、时长、缓冲和播放状态 |
| `page.playedTime` / `page.positionIgnored` | 页面进度回写以及因视频源不匹配而忽略的位置 |
| `heartbeat.*` | 发送/跳过的原因、手动上报标记、上报秒数、此前的心跳基线；`heartbeat` 关联 HTTP 请求 |
| `page.*` / `player.dispose*` | 页面前后台、退出、小窗、播放器保留或销毁 |

同一进程以 `session`、`seq` 排序；`elapsedMs` 为单调时间。`player`、`nativePlayer`、`page` 区分控制器实例。一般位置和时长使用毫秒，`progressSec`、`played_time`、`heartBaselineSec` 使用秒。`baselineBeforeSec` 是本次心跳判断前的基线；`progressSec=-1` 表示看完。

每次打开媒体/seek 后观察 15 秒，每 250ms 读取一次原生属性，仅在内容变化时输出。位置日志限频，大幅变化和回零立即记录。若等待加载超过观察窗口，后续状态和位置事件仍继续记录。

`source.appLoaded` 是应用状态，`native.onLoadHook` 是加载开始 hook；两者都不等于 mpv 的 `file-loaded`。`seek.return` 只说明调用返回，`resume.toastShown` 只说明提示已显示，是否成功需要结合原生位置与后续位置事件判断。

日志中的媒体 URL 会被隐藏，只保留主机名；不记录 Cookie、CSRF、access_key、完整响应或签名参数。过长的事件输出为多条 `trace.chunk`：按同一 `session`/`seq` 的 `part` 排序，拼接 `data` 后可还原原始 JSON。请保留所有分段。

## 构建和关闭

使用 `.github/workflows/build.yml`，仅勾选 Android，`tag` 留空，下载 `Android_arm64-v8a` 等对应架构的 artifact。不要使用 `debug_build.yml` 或 `debug_android.yml`，它们生成 Debug 模式安装包。

如需关闭诊断，构建时传入 `--dart-define=pili.progressTrace=false`。本分支的默认开启设置只用于本次排查；合并诊断改动到日常发布分支前，应关闭默认开关或移除诊断代码。
