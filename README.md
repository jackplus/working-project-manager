# working PM

个人工作 / 项目管理工具，支持 iPhone 和 Mac。当前版本将数据保存在各设备上，iCloud 同步待真机验证后启用。

- **今日**：正在做的任务、下一次会议、逾期与今日计划、今日已完成
- **本周**：按天汇总任务和会议，待安排任务一键「安排到」某天
- **项目**：进度、里程碑、任务、关联会议、进展日志
- **会议**：下一次会议卡片、议题与纪要，纪要中的 `- [ ] xxx` 一键生成行动项
- **收件箱**：先记下来，稍后分配项目或日期
- **快速添加**：`明天下午3点 和张三对齐需求 #项目 !高` 自动识别时间、项目、优先级和类型，可在添加前修改

## 技术栈

SwiftUI（iOS 26 / macOS 26 多平台单 target）· SwiftData · CloudKit · XcodeGen

```
project.yml            # XcodeGen 工程定义（改完运行 xcodegen generate）
App/                   # SwiftUI App（Features/Today, Week, Projects, Meetings, Inbox, Search, Shared）
Packages/PMCore/       # 模型 + 业务逻辑（App 与未来的小组件/扩展共用）
```

## 开发

```bash
brew install xcodegen
xcodegen generate
open WorkingPM.xcodeproj                    # 用自己的开发者账号签名运行
swift test --package-path Packages/PMCore   # 核心逻辑单元测试
```

模拟器命令行构建需要签名，以便访问 App Group 数据库。可用 ad-hoc 签名：

```bash
xcodebuild -scheme WorkingPM -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build
```

Debug 构建支持启动参数：`-seedSampleData YES`（空库时填充示例数据）、`-initialTab week|projects|meetings|inbox`、
`-debugScreen project|meeting|taskEditor|meetingEditor|projectEditor`。

## CloudKit 模型约束

所有属性可选或有默认值；不用 `@Attribute(.unique)`；关系全部可选，排序用 `sortIndex`；上线后 schema 只做增量修改。

## iCloud 同步（阶段 3）

同步默认开启：SwiftData 通过 CloudKit **私有数据库**（`iCloud.com.tedji.workingpm`）在同一 Apple ID 的设备间同步。
设置页（iPhone：今日页右上角云朵图标；Mac：⌘,）显示 iCloud 账户状态、同步状态和同步记录，并可导出 JSON 备份 / Markdown 报告。

### 首次签名与配置（只需一次）

1. Xcode → Settings → Accounts 添加开发者账号（Team `Y382F52F3K`）。
2. 打开 `WorkingPM.xcodeproj` → target WorkingPM → Signing & Capabilities，确认 Team 已选中、iCloud（CloudKit，容器 `iCloud.com.tedji.workingpm`）和 App Groups 无红色报错；首次构建时 Xcode 会自动在开发者后台注册 App ID、App Group 和 iCloud 容器。
   - App Group：iOS 用 `group.com.tedji.workingpm`；macOS 用带 Team 前缀的 `Y382F52F3K.com.tedji.workingpm`（entitlements 里写作 `$(TeamIdentifierPrefix)com.tedji.workingpm`），因为 macOS 会拒绝开发签名的 App 访问 `group.` 前缀的容器（日志：*Group containers identifiers should be prefixed by requestor's team ID*）。两端各自存本地库、通过 iCloud 同步，所以 ID 不同不影响同步。
   - 如果 Mac 描述文件是在 App Group 登记之前生成的（缺 `application-groups`），删掉 `~/Library/Developer/Xcode/UserData/Provisioning Profiles/` 里对应的 `.provisionprofile`，在 Xcode 里对 My Mac 重新构建一次即可。
   - 命令行 `xcodebuild -allowProvisioningUpdates` 可能报 "No Accounts"（读不到 Xcode 登录的账号）；先在 Xcode 界面里构建一次生成描述文件，之后命令行构建直接复用。
3. 在 Scheme → Run → Arguments 临时加 `-initCloudKitSchema YES`，在 Mac 上运行一次，把完整 schema 推送到 CloudKit **开发环境**，之后去掉该参数。
4. 分别运行到「My Mac」和 iPhone（两台设备登录同一 iCloud 账户，iPhone 需开启开发者模式）。

### 双设备验证清单

- [ ] 两端设置页均显示「iCloud 已登录」，同步记录出现「初始化 / 上传 / 下载」成功条目
- [ ] iPhone 新建任务 → Mac 上几十秒内出现（Mac 在前台时更快）；反向同样
- [ ] 修改、完成、删除任务/会议/项目都能同步；会议行动项与项目关联正确
- [ ] 两端分别「开始做」不同任务后同步，最终只保留一个「正在做」
- [ ] iPhone 开飞行模式修改数据 → 关闭飞行模式后自动上传
- [ ] 导出 JSON 备份与 Markdown 报告可打开

## 快速记录入口（阶段 4）

| 入口 | 位置 | 说明 |
|---|---|---|
| 小组件「正在做 · 下一个会议」 | iPhone 主屏/锁屏、Mac 桌面 | 小号、中号；锁屏有矩形、圆形、单行三种；中号可直接「完成」或「开始」 |
| 小组件「今日任务」 | iPhone 主屏、Mac 桌面 | 中号、大号；点圆圈直接完成任务，右上角「+」打开快速记录 |
| 控制中心「快速记录」 | iPhone 控制中心/锁屏/操作按钮、Mac 控制中心 | 打开 App 并直接进入快速记录 |
| Siri / 快捷指令 / Spotlight | 两端 | 快速记录、查看当前状态、添加任务/会议、记录进展、开始/完成/暂停任务 |
| 菜单栏面板 | Mac | 正在做（完成/暂停）、下一个会议、今日待办（完成/开始）、快速输入 |
| 全局快捷键 | Mac | 默认 ⌃⌥N 弹出快速记录浮窗（Esc 关闭），可在设置里修改；App 内 ⌘K |

Siri 示例：「用 working PM 记一下 明天下午3点 和张三沟通 #官网」「working PM 现在在做什么」「在 working PM 完成当前任务」。

实现要点：
- `Shared/` 同时编进 App 和小组件扩展（`WIDGET_EXTENSION` 编译条件区分）：`SharedStore` 在 App 里用同步容器，在扩展里用同一 App Group 数据库的本地模式；扩展写入的修改由 App 下次运行时上传到 iCloud。
- 小组件内容来自 PMCore 的 `GlanceSnapshot`（有单元测试）；App 每次修改、退到后台、收到 iCloud 下载后都会刷新小组件，另外在会议开始/结束和午夜自动刷新。
- 小组件深链接：`workingpm://today|quickadd|meetings`。
- DEBUG：`-debugScreen widgets` 在 App 内按真实尺寸预览小组件，`-debugScreen quickCapture` 打开快速记录。

### 阶段 4 验证清单

- [ ] iPhone 主屏添加两种小组件；锁屏添加矩形小组件；内容与 App 一致
- [ ] 「今日任务」小组件点圆圈完成任务 → 小组件更新；打开 App 后该任务已完成，并同步到 Mac
- [ ] 控制中心添加「快速记录」→ 点按后打开 App 并弹出输入框
- [ ] 对 Siri 说「working PM 现在在做什么」，以及用快捷指令 App 运行「快速记录」
- [ ] Mac：菜单栏图标面板可完成/开始任务、可快速输入；⌃⌥N 在其他 App 前台时也能弹出浮窗
- [ ] Mac 桌面添加小组件（右键桌面 → 编辑小组件）

## 发布前

CloudKit Console（icloud.developer.apple.com）→ 容器 → Schema → **Deploy Schema Changes to Production**。
TestFlight / App Store 版本只读取生产环境 schema；部署后字段只能新增，不能删除或改类型。

Debug 启动参数补充：`-disableCloudSync YES`（本次运行只用本地数据库；`-seedSampleData` 仅在此模式下生效，避免示例数据同步到 iCloud）、`-initCloudKitSchema YES`、`-debugScreen settings`、`-syncProbe YES`（每 5 秒把本地库的项目/任务/会议数量和最近 5 条任务打印到 stderr，用于在终端核对同步；iPhone 上用 `xcrun devicectl device process launch --console --terminate-existing --device <UDID> com.tedji.workingpm -syncProbe YES` 查看）。
