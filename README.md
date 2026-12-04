# working PM

个人工作 / 项目管理工具，iPhone + Mac 双端，通过 iCloud（CloudKit 私有库）同步。

- **今日**：正在做的任务、下一次会议、逾期与今日计划、今日已完成
- **本周**：按天汇总任务和会议，待安排任务一键「安排到」某天
- **项目**：进度、里程碑、任务、关联会议、进展日志
- **会议**：下一次会议卡片、议题与纪要，纪要中的 `- [ ] xxx` 一键生成行动项
- **收件箱**：先记下来，稍后分配项目或日期
- **快速添加**：`明天下午3点 和张三对齐需求 #项目 !高` 自动识别时间、项目、优先级和类型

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

模拟器命令行构建需要签名（App Group 权限缺失时 SwiftData 会直接崩溃），可用 ad-hoc 签名：

```bash
xcodebuild -scheme WorkingPM -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build
```

Debug 构建支持启动参数：`-seedSampleData YES`（空库时填充示例数据）、`-initialTab week|projects|meetings|inbox`、
`-debugScreen project|meeting|taskEditor|meetingEditor|projectEditor`。

## CloudKit 模型约束

所有属性可选或有默认值；不用 `@Attribute(.unique)`；关系全部可选，排序用 `sortIndex`；上线后 schema 只做增量修改。
