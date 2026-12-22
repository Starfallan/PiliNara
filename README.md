<div align="center">
    <img width="200" height="200" src="assets/images/logo/logo.png">
</div>



<div align="center">
    <h1>PiliNara</h1>
<div align="center">

</div>
</div>
    <p>基于PiliPlus做了一些自用修改</p>
    
<img src="assets/screenshots/510shots_so.png" width="32%" alt="home" />
<img src="assets/screenshots/174shots_so.png" width="32%" alt="home" />
<img src="assets/screenshots/850shots_so.png" width="32%" alt="home" />
<br/>
<img src="assets/screenshots/main_screen.png" width="96%" alt="home" />
<br/>
</div>


<br/>

## 项目说明
- 本项目PiliNara是基于[PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus)进行修改的,做了一些自用的改动.
- 本仓库保留了PiliPlus的所有功能,并在此基础上进行了部分自用的优化和调整.支持导入PiliPlus的设置和数据，也应该支持了导出设置和数据到PiliPlus.
- 本项目会定期同步PiliPlus的更新,并在此基础上进行修改和优化.
- 本项目仅供个人学习和测试使用，Releases 目前提供 Android、iOS、Windows (x64)、Linux (x64) 及 macOS 构建产物，如有其他平台需求请自行 Fork 后编译或参考下方社区衍生版本。
- 有啥需要的功能或者想法欢迎提issue或者PR,我会尽量抽时间进行开发和完善.
- 本人开发水平有限，可能存在一些bug和不完善的地方，欢迎提交issue和PR.

在此致敬原作者和上游作者的无私奉献。如有侵权请联系删除。

## Fork 特有功能

> 以下仅汇总 PiliNara 相对上游 PiliPlus 的主要差异化功能与重要修改（截至 `2.2.1`），已被上游原生吸收的特性与常规问题修复不再列出；完整版本记录请查阅 [CHANGELOG.md](CHANGELOG.md)。

### 核心亮点

- **应用内小窗**：独立于系统画中画的应用内悬浮播窗，支持收起/展开动画、记忆位置与缩放、捏合/滚轮连续缩放、SponsorBlock 跳过与直播小窗自救控制栏，退后台可自动无缝转入系统画中画。
- **播放器深度可控**：支持全屏播放器可视化布局编辑、宽屏双栏比例拖拽、视频画面五项参数与音频延迟调节、画面自由旋转与直角吸附、后台自动只听音频、倍速上滑锁定与半/全屏独立画质。
- **AI 视频助手**：基于视频字幕的多轮 AI 对话与分析（兼容任意 OpenAI 格式 API），支持展示思考过程与调节思考强度、时间戳点击跳转、模板预设、中途停止与后台继续生成。
- **双语字幕 & 增强弹幕**：支持主/副双语字幕与副字幕独立样式；提供智能防挡（人像防挡）、类 Pakku 合并弹幕、高斯核本地弹幕密度高能进度条，以及即时生效的可视化屏蔽规则。
- **离线缓存与精细过滤**：缓存页支持「全部视频 / 文件夹」双视图、手动排序、合集按原序归类与本地弹幕密度进度条；推荐/动态/评论/搜索提供多维度精细过滤、逐行独立正则、共享白名单与 UP 主豁免。
- **个性化与系统集成**：支持 UP 主本地备注及全局替换昵称、统一字体池（多字体/ttc/应用与弹幕共用）、Windows 系统媒体控制（SMTC）与 MD3E 风格视觉重构。

---

### 播放、小窗与画面控制

- **应用内小窗**：参考 [Pilipro](https://github.com/naaammme/pilipro) 实现（感谢原作者 naaammme），支持收起/展开过渡动画、自由拖动、双击切档、移动端双指捏合与桌面端滚轮连续缩放、横竖屏比例自适应及记忆位置/缩放；视频与直播三点菜单均提供手动入口（全屏亦可直达）；支持 SponsorBlock 跳过与退后台自动进入系统画中画；直播小窗内置底部控制栏（播放/暂停/刷新），卡死时可在小窗内直接恢复。

  ![应用内小窗演示](https://r2.170529.xyz/PicList/2026/02/IMG_20260222_194923.avif)

- **全屏播放器布局编辑**：视频全屏三点菜单新增「编辑布局」，可拖拽调整顶部栏、操作栏、底部控制栏与左右侧栏（锁定/截图支持左右互换）的控件顺序，点击切换控件及时间、电量、观看人数、分 P 弹幕数的显隐，并支持恢复默认。
- **播放页双栏比例调节**：平板与桌面端横屏双栏布局下，播放器三点菜单新增「页面比例」，可拖拽分隔线调整左右栏宽度比例并持久化。
- **视频参数调节面板**：播放器三点菜单提供亮度、对比度、饱和度、伽马、色相五项实时画面参数调节，以及音频延迟调节（±1000 ms，步进 10 ms，用于补偿蓝牙耳机等设备音画不同步）。
- **画面自由旋转与直角吸附**：双指缩放期间支持自由旋转画面，松手自动吸附至最近的 90° 倍数。
- **后台自动只听音频**：进入后台或息屏 10 秒后自动断开视频流仅保留音频，回到前台按当前进度自动恢复画面。
- **画质与倍速控制**：
  - 支持半屏与全屏独立选择默认画质，按场景写回且进入全屏「只升不降」，减少重载闪屏。
  - 长按倍速支持上滑越线锁定（阈值按播放器高度自适应，亦可在设置中关闭上滑锁定）；倍速纳入单视频临时设置，切换视频自动重置为默认倍速。
- **音量与音频焦点**：支持与其他应用同时播放音频（焦点处理统一走底层播放路径）；提供应用内独立音量控制，并支持经限幅器增强至 200%。
- **自定义视频 CDN 与节点测速**：视频设置新增 CDN 节点选择器，可自定义视频 CDN 域名、按区域挑选节点并测速对比延迟。
- **播放列表与实用控制**：收藏夹/分 P/合集支持顺序、倒序、随机三态播放（随机播完不循环）；支持仅 WiFi 自动播放、全屏锁定后禁止重力感应旋转、全屏锁定按钮置右、全屏顶栏显示当前分 P 弹幕数与电池充电状态、手动切集后保留播放控件、听视频评论时间戳跳转。
- **SponsorBlock 增强**：新增「快进到片段中间时跳过」开关，手动拖动进度落入片段内部时也可自动跳过。

### 弹幕、字幕与 AI 视频助手

- **智能防挡（人像防挡）**：利用 B 站下发的视频蒙版使弹幕自动避开画面人物（基于上游 PR #2948 独立重做并拆分至 `canvas_danmaku`）。
- **增强合并弹幕**：参考 [Pakku.js](https://github.com/xmcp/pakku.js) 实现，重复弹幕字号随数量增大（提供总开关及放大阈值/速度配置），支持「代表性时间点」百分位设置，并经多轮性能优化（Protobuf 序列化、词频预计算与有界预取）。

  ![合并弹幕演示](https://r2.170529.xyz/PicList/2026/02/Pakku_Life.avif)

- **弹幕屏蔽增强与即时生效**：以列表式可视化菜单替代原 `|` 拼接正则；新增「个人屏蔽规则」总开关，开关规则、增删词条或调整云屏蔽等级后当前画面已加载弹幕即时隐去或恢复；直播弹幕屏蔽统一复用视频侧规则与用户列表。
- **本地弹幕密度高能进度条**：改用高斯核算法依据弹幕分布本地计算高能曲线，弥补官方数据缺失，并支持离线缓存视频基于本地弹幕生成高能进度条。
- **双语字幕与副字幕样式**：多字幕视频自动切换为主/副双栏选择器，支持主副字幕同时显示；副字幕可独立调节字号、全屏字号、字重、描边、背景不透明度与主副间距。
- **AI 视频助手**：支持自定义 OpenAI 兼容 API 与模型，提供视频分析与通用问答双模式，支持展示模型**思考过程**与调节**思考强度**、流式生成**中途停止**与关闭面板**后台继续**、时间戳点击跳转、模板预设与对话持久化；无字幕时柔性降级，界面支持滚动自动收起控制栏及小屏紧凑布局。

### 推荐、动态、评论与搜索

- **推荐流多来源与分批加载**：支持 App / Web / PC 推荐来源按勾选顺序多选并交错取数；支持设置单次加载视频上限并按批次展示；App 端推荐卡片新增充电专属角标，并可开关推荐理由显示。
- **全链路精细过滤与共享白名单**：
  - **推荐流**：支持标题/UP 名称/分区关键词、屏蔽用户、时长、播放量、点赞率、已关注 UP 豁免及屏蔽无权查看视频，并可扩展应用至相关视频、热门、分区与搜索结果。
  - **动态流**：支持关键词、屏蔽用户、带货动态、无权查看/充电专属及「动态视频」屏蔽，支持 UP 主本人及置顶评论豁免。
  - **评论区**：支持内容关键词、**评论用户名正则过滤**（匹配原始昵称）、屏蔽用户、低等级用户与带货评论屏蔽，支持 UP 主点赞/参与回复评论豁免及点赞/点踩按钮位置互换。
  - **规则管理**：推荐与动态共用白名单，支持视频菜单与作者面板一键加白；所有关键词过滤改为**逐行独立正则编译**（防行间串扰，错误行标红拦截）；评论与动态过滤项按作用域整理归拢。
- **搜索增强**：新增客户端本地关键词过滤，支持包含/排除关键词及以 `#` 开头按视频标签筛选；支持输入 `b23.tv` 短链直达视频；已点击结果标题自动变灰区分。
- **UP 主备注与替换昵称**：支持为 UP 主添加本地备注，并提供全局「备注显示方式」开关——可追加在原昵称旁，或以备注首行直接替换原昵称（覆盖视频卡片、评论、动态、关注列表、播放页等 13 处名字位，搜索/主页/拉黑等身份核对与外发场景严格保留原昵称）。
- **社区小增强**：专栏支持投币；投币页显示当天已获取经验数与经验上限。

### 离线缓存管理

- **文件夹双视图与排序**：下载页提供「全部视频 / 文件夹」双视图，支持多对多归类、手动排序与按当前文件夹顺序连播；缓存合集时自动建夹并默认按合集原顺序排列（支持恢复原序）。
- **导出、续播与清理**：支持单个或批量多选导出缓存视频至公共 `Download` 目录（Android，带字节级进度与差异检测跳过）；支持在下载页一键继续播放上次播放的缓存视频；支持单条或整合集缓存删除并展示占用大小。

### 直播增强

- **未开播直播间聊天室**：主播未开播或轮播时仍可进房查看封面、收发弹幕。
- **直播间快捷佩戴粉丝勋章**：直播输入面板内置 MD3E 风格粉丝勋章面板，无需离开直播间即可分页查看并佩戴/取消佩戴。
- **直播间 DLNA 投屏**：直播页提供 DLNA 投屏入口，优先选用 HLS 播放源以提升兼容性。

### 外观、字体与系统集成

- **MD3E 界面与布局增强**：大量页面、弹窗、菜单、悬浮底栏与下载页升级至 Material 3 Expressive 风格；支持首页背景渐变、自动侧边栏切换（可配置触发宽度）及简介缓存按钮显隐开关。
- **统一字体池重构**：应用字体与弹幕字体共用同一导入池，支持多套字体管理与按内容哈希自动去重；改用 `dart:ui` `loadFontFromList` 支持 `ttc` 字体集合，自动解析字体内部名称（支持中文名/字重区分），删除在用字体时立即安全回落。
- **应用共存与更新优化**：应用标识与各平台包名独立替换为 `PiliNara` / `pilinara`，可与上游 PiliPlus 共存；更新检测支持预发布版本开关、按版本号跳过提醒，Android 端自动匹配设备架构 APK。
- **跨平台系统集成**：
  - **Windows 系统媒体控制（SMTC）**：接入 Windows 系统媒体传输控制，支持播放/暂停、上下集与快进/快退，封面本地加载优先。
  - **通知栏动态切集**：系统媒体控制根据当前是否为多 P/合集/播放列表动态显示上一集/下一集按钮。
  - **澎湃 OS 小窗适配**：修复 Flutter 在澎湃 OS（含 HyperOS 4）小窗模式下的显示与异常 padding 问题（参考 Flutter [#161086](https://github.com/flutter/flutter/issues/161086) 与 [venera#467](https://github.com/venera-app/venera/pull/467)，采用相对阈值独立检测顶/底部异常）。
  - **键鼠、手势与剪贴板**：支持 ESC 全平台返回与视频页方向键/PgUp/PgDn 连续滚动；Android 支持预测性返回动画；图片长按/右键菜单支持直接复制图片。

## 适配平台
- [x] Android
- [x] iOS
- [x] Pad
- [x] Windows
- [x] macOS
- [x] Linux

[![Packaging status](https://repology.org/badge/vertical-allrepos/pilinara.svg)](https://repology.org/project/pilinara/versions)

## refactor

- [ ] gRPC [wip]
- [x] 用户界面
- [x] 其他


## feat
- [x] 编辑动态
- [x] DLNA 投屏
- [x] 离线缓存/播放
- [x] 移动端支持点击弹幕悬停，点赞、复制、举报 by [@My-Responsitories](https://github.com/My-Responsitories)
- [x] 播放音频
- [x] 跳过番剧片头/片尾
- [x] 安卓端 `loudnorm` 适配 by [@My-Responsitories](https://github.com/My-Responsitories)
- [x] Win/Mac 支持极验、短信登录 by [@My-Responsitories](https://github.com/My-Responsitories)
- [x] 视频截取动图 by [@My-Responsitories](https://github.com/My-Responsitories)
- [x] AI 原声翻译
- [x] SuperChat
- [x] 播放课堂视频
- [x] 发起投票
- [x] 发布动态/评论支持`富文本编辑`/`表情显示`/`@用户`
- [x] 修改消息设置
- [x] 修改聊天设置
- [x] 展示折叠消息
- [x] 查看用户图文
- [x] 动态话题
- [x] 直播分区
- [x] 分享`视频`/`番剧`/`动态`/`专栏`/`直播`至消息
- [x] 创建/修改/删除关注分组
- [x] 移除粉丝
- [x] 直播弹幕发送表情
- [x] 收藏夹排序
- [x] 稍后再看 ~~`未看`~~ / `未看完` / ~~`已看完`~~ 分类
- [x] WebDAV 备份/恢复设置
- [x] 保存评论/动态
- [x] 高级弹幕 by [@My-Responsitories](https://github.com/My-Responsitories)
- [x] 取消/置顶评论
- [x] 记笔记
- [x] 多账号支持 by [@My-Responsitories](https://github.com/My-Responsitories)
- [x] 屏蔽带货动态/评论
- [x] 互动视频
- [x] 发评/动态反诈
- [x] 高能进度条
- [x] 滑动跳转预览视频缩略图
- [x] Live Photo
- [x] 复制/移动/排序收藏夹/稍后再看视频
- [x] 超分辨率
- [x] 会员彩色弹幕
- [x] 播放全部/继续播放/倒序播放
- [x] Cookie登录
- [x] 显示视频分段信息
- [x] 调节字幕大小
- [x] 调节全屏弹幕大小
- [x] 收藏夹/稍后再看多选删除
- [x] 搜索用户动态
- [x] 直播弹幕
- [x] 修改头像/用户名/签名/性别/生日
- [x] 创建/编辑/删除收藏夹
- [x] 评论楼中楼查看对话
- [x] 评论楼中楼定位点击查看的评论
- [x] 评论楼中楼按热度/时间排序
- [x] 评论点踩
- [x] 私信发图
- [x] 投币动画
- [x] 取消/追番，更新追番状态
- [x] 取消/订阅合集
- [x] SponsorBlock
- [x] 显示视频完整合集
- [x] 三连动画
- [x] 番剧三连
- [x] 带图评论
- [x] 视频TAG
- [x] 筛选搜索
- [x] 转发动态
- [x] 合集图片
- [x] 删除/置顶/撤回私信
- [x] 举报用户/评论/视频/动态
- [x] 删除/发布/置顶文本/图片动态
- [x] 其他

## opt

- [x] 专栏界面
- [x] 私信界面
- [x] 收藏面板
- [x] PIP
- [x] 视频封面
- [x] 回复界面
- [x] 系统通知
- [x] 评论显示
- [x] 亮度调节
- [x] 视频播放
- [x] 视频staff
- [x] 防止bottomsheet遮挡全屏视频
- [x] 其他

## fix

- [x] 番剧分集点赞/投币/收藏
- [x] bugs

<br/>

## 功能

- [x] 推荐视频列表(app端)
- [x] 最热视频列表
- [x] 热门直播
- [x] 番剧列表
- [x] 屏蔽黑名单内用户视频
- [x] 无痕模式（播放视为未登录）
- [x] 游客模式（推荐视为未登录）

- [x] 用户相关
  - [x] 粉丝、关注用户、拉黑用户查看
  - [x] 用户主页查看
  - [x] 关注/取关用户
  - [x] 离线缓存
  - [x] 稍后再看
  - [x] 观看记录
  - [x] 我的收藏
  - [x] 站内私信
  
- [x] 动态相关
  - [x] 全部、投稿、番剧分类查看
  - [x] 动态评论查看
  - [x] 动态评论回复功能

- [x] 视频播放相关
  - [x] 双击快进/快退
  - [x] 双击播放/暂停
  - [x] 垂直方向调节亮度/音量
  - [x] 垂直方向上滑全屏、下滑退出全屏
  - [x] 水平方向手势快进/快退
  - [x] 全屏方向设置
  - [x] 倍速选择/长按2倍速
  - [x] 硬件加速（视机型而定）
  - [x] 画质选择（高清画质未解锁）
  - [x] 音质选择（视视频而定）
  - [x] 解码格式选择（视视频而定）
  - [x] 弹幕
  - [x] 字幕
  - [x] 记忆播放
  - [x] 视频比例：高度/宽度适应、填充、包含等
     
- [x] 搜索相关
  - [x] 热搜
  - [x] 搜索历史
  - [x] 默认搜索词
  - [x] 投稿、番剧、直播间、用户搜索
  - [x] 视频搜索排序、按时长筛选
    
- [x] 视频详情页相关
  - [x] 视频选集(分p)切换
  - [x] 点赞、投币、收藏/取消收藏
  - [x] 相关视频查看
  - [x] 评论用户身份标识
  - [x] 评论(排序)查看、二楼评论查看
  - [x] 主楼、二楼评论回复功能
  - [x] 评论点赞
  - [x] 评论笔记图片查看、保存

- [x] 设置相关
  - [x] 画质、音质、解码方式预设      
  - [x] 图片质量设定
  - [x] 主题模式：亮色/暗色/跟随系统
  - [x] 震动反馈(可选)
  - [x] 高帧率
  - [x] 自动全屏
  - [x] 横屏适配
- [ ] 等等

<br/>

## 下载

可以从 [Releases](https://github.com/Starfallan/PiliNara/releases) 下载，或克隆仓库拉取代码后在本地编译。

### Arch Linux

感谢 [@nlsdt](https://github.com/nlsdt) 的打包

#### 推荐：Arch Linux CN 软件源

若还未配置 Arch Linux CN 软件源， [前往 wiki](https://wiki.archlinuxcn.org/zh/Arch_Linux_%E4%B8%AD%E6%96%87%E7%A4%BE%E5%8C%BA%E4%BB%93%E5%BA%93) 进行配置
若已配置，可直接安装：

```bash
sudo pacman -S pilinara
```

#### AUR 安装

- `pilinara`（源码构建）
- `pilinara-bin`（ Release 预编译二进制）

```bash
# 使用 paru 安装
paru -S pilinara-bin
```
```bash
# 使用 yay 安装
yay -S pilinara-bin
```

### 第三方社区衍生版本

主仓库目前不提供以下平台的官方构建与维护，有需求的用户可参考由社区独立维护的衍生仓库：

- **HarmonyOS（鸿蒙）**：[dev4harmony/PiliNara](https://github.com/dev4harmony/PiliNara)（由 [@dev4harmony](https://github.com/dev4harmony) 独立维护的鸿蒙适配版本）
- **Linux ARM64**：[Pili++](https://github.com/xiaquwan1001/PiliPlusPlus)（由 [@xiaquwan1001](https://github.com/xiaquwan1001) 独立维护的衍生分支，面向 Linux ARM64 桌面/平板环境）

> **免责声明**：上述链接指向的项目均由第三方独立开发、构建与维护，与本仓库无官方关联或背书关系。本仓库未对其代码及发行产物进行审查，不对相关版本的安全性、稳定性、可用性及后续维护承担任何责任，也不提供技术支持。请自行评估使用风险，使用过程中遇到的任何问题请直接前往对应仓库反馈。

<br/>

## 声明

此项目（PiliNara）是个人为了兴趣而开发，仅用于学习和测试，请于下载后24小时内删除。
所用API皆从官方网站收集，不提供任何破解内容。
在此致敬原作者：[guozhigq/pilipala](https://github.com/guozhigq/pilipala)
在此致敬上游作者：[orz12/PiliPalaX](https://github.com/orz12/PiliPalaX)
在此致敬上游作者：[bggRGjQaUbCoE/PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus)
本仓库做了一些自用修改，感谢原作者的开源精神。

感谢使用


<br/>

## 致谢

- [bilibili-API-collect](https://github.com/SocialSisterYi/bilibili-API-collect)
- [flutter_meedu_videoplayer](https://github.com/zezo357/flutter_meedu_videoplayer)
- [media-kit](https://github.com/media-kit/media-kit)
- [dio](https://pub.dev/packages/dio)
- 等等

<br/>
<br/>
<br/>


## Star History

<a href="https://www.star-history.com/?repos=starfallan%2Fpilinara&type=date&legend=bottom-right">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=starfallan/pilinara&type=date&theme=dark&legend=top-left" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=starfallan/pilinara&type=date&legend=top-left" />
   <img alt="Star History Chart" src="https://api.star-history.com/chart?repos=starfallan/pilinara&type=date&legend=top-left" />
 </picture>
</a>