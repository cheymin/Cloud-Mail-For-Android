# Cloud Mail Android 原生重写设计（Kotlin + Compose）

日期：2026-12-05
状态：已批准（方案 A：Compose + OkHttp + 手动 DI）

## 1. 背景与目标

现有客户端基于 Flutter（22 个 Dart 文件、约 1.16 万行），Release 通用 APK 超过 20MB。目标是整体切换为原生 Android 实现：

1. 框架：Kotlin + Jetpack Compose，单模块。
2. 体积：APK 控制在 10MB 以内（主推 arm64 通用包 5–7MB）。
3. 接口：按 `maillab/cloud-mail` 官方后端源码适配更多用户向 API。
4. 界面：保留 Google / Apple 双风格，重做视觉细节与深色模式。

非目标：iOS、桌面端；后台管理类接口（role/user/regKey 等）不在客户端范围。

## 2. 关键决策

| 决策 | 结论 |
|---|---|
| 工程位置 | 新建 `native/` 自包含 Gradle 工程，现有 Flutter 代码保留作回退 |
| applicationId | `com.cloudmail.app`，沿用现有签名，覆盖升级 |
| 配置存储 | SharedPreferences，沿用旧 key，保证升级后登录态/设置不丢 |
| 网络 | OkHttp + kotlinx.serialization |
| 图片 | Coil（OkHttp 集成） |
| 依赖注入 | 手动 DI（`AppContainer`），不引 Hilt |
| 邮件正文 | 系统 WebView + 注入 CSS |
| 版本 | 5.0.0 (25)，minSdk 24，compile/target SDK 35，JDK 17 |

## 3. 工程结构

```
native/
├── settings.gradle.kts
├── build.gradle.kts
├── gradle.properties
├── gradle/wrapper/...
└── app/
    ├── build.gradle.kts
    ├── proguard-rules.pro
    └── src/
        ├── main/AndroidManifest.xml
        ├── main/java/com/cloudmail/app/
        │   ├── App.kt
        │   ├── MainActivity.kt
        │   ├── core/
        │   │   ├── Di.kt              AppContainer
        │   │   ├── Prefs.kt           SharedPreferences 封装
        │   │   ├── Errors.kt          随机错误文案
        │   │   ├── Theme.kt           Google/Apple 双风格、动态取色
        │   │   └── Net.kt             OkHttp 单例、超时、UA
        │   ├── data/
        │   │   ├── model/             Email、Attachment、Account、Contact、ApiResponse...
        │   │   ├── api/CloudMailApi.kt
        │   │   ├── api/AiApi.kt / TranslateApi.kt / WebDavApi.kt / UpdateApi.kt
        │   │   └── repo/              各页面仓库（缓存、API 组合）
        │   └── feature/
        │       ├── login/ mailbox/ detail/ compose/
        │       ├── accounts/ settings/ ai/ contacts/ update/
        └── test/java/...              单元测试
```

## 4. 数据层

### 4.1 模型

与现有 JSON 字段一一对应，全部字段带默认值，未知字段忽略。

- `Email`：emailId, sendEmail, sendName, subject, toEmail, toName, createTime, type, content, text, isDel, isStar, status, messageId, attList。
  - 派生：isReceived(type==0), isSent(type==1), isStarred, isDeleted(isDel==1||2), isRead(status==1)。
- `Attachment`：attId, fileName, fileSize, contentType, contentId, url。
- `Account`：accountId, email, name, userId, isTop, allReceive。
- `Contact`：id, name, email, phone, note, company, createdAt, updatedAt。
- `ApiResponse`：兼容 `code` 与 `success`；`message` 兼容 `msg`。
- 新增：`UserInfo`、`WebsiteConfig`、`AnalysisData`。

### 4.2 API 客户端

- `baseUrl` 去尾斜杠；路径不以 `/api` 开头时自动补 `/api`。
- 请求头：`Content-Type: application/json`；登录后 `Authorization: <token>`（**不带 Bearer**，与现版一致）。
- 响应解析：先按 JSON 对象解析；非 JSON 时返回 HTTP 状态 + 前 200 字符，避免直接崩溃。

### 4.3 接口清单

现有（12）：

| 方法 | 路径 | 用途 |
|---|---|---|
| POST | /api/login | 登录，返回 token |
| GET | /api/email/list | 邮件列表（type/accountId/size/emailId/timeSort/allReceive/isDel） |
| GET | /api/email/latest | 最新邮件 |
| DELETE | /api/email/delete | 删除（emailIds） |
| POST | /api/email/send | 发送/回复 |
| GET | /api/email/attList | 附件列表 |
| POST | /api/star/add | 加星 |
| DELETE | /api/star/cancel | 取消星标 |
| GET | /api/star/list | 星标列表 |
| GET | /api/account/list | 账号列表 |
| POST | /api/account/add | 新增账号 |
| DELETE | /api/account/delete | 删除账号 |
| PUT | /api/account/setName | 改名 |
| PUT | /api/account/setAsTop | 置顶 |
| DELETE | /api/logout | 退出 |

新增（按官方源码 `mail-worker/src/api/*`）：

| 方法 | 路径 | 用途 | 备注 |
|---|---|---|---|
| PUT | /api/email/read | 标记已读 | body `{emailIds: [int]}` |
| GET | /api/my/loginUserInfo | 用户信息/权限/额度 | 首次进入时刷新 |
| PUT | /api/my/resetPassword | 修改密码 | body 按 user-service.resetPassword |
| GET | /api/setting/websiteConfig | 站点标题/注册开关/发送开关等 | 登录页与设置页使用 |
| POST | /api/register | 注册 | 受 siteConfig.register 控制 |
| GET | /api/allEmail/list | 全部邮件（管理员/多账号） | 有权限才展示入口 |
| GET | /api/allEmail/latest | 全部最新邮件 | 同上 |
| PUT | /api/account/setAllReceive | 账号是否接收全部 | 账号管理页补充 |
| GET | /api/analysis/echarts | 收发统计 | 设置页或统计页展示 |

兼容策略：新接口失败（404/403）只隐藏入口或提示，不影响核心收发。

### 4.4 本地存储

沿用旧 key：`token`、`email`、`baseUrl`、`currentAccountId`、`themeMode`、`uiStyle`、`rememberLogin`、`showSenderAvatar`、`autoLoadImages`、`swipeActionsEnabled`、`openaiApiKey`、`openaiBaseUrl`、`openaiModel`、`customPrimaryColor`、`customFontFamily`、`customFontPath`、`customBackgroundImage`、`webdavConfig`、`chatHistory`、`contacts`、`mailCache:<folder>:<accountId>`、`updateMirrors`、`lastCheckUpdateTime`。

- 邮件列表缓存：首屏读缓存，随后请求网络替换。
- 联系人、AI 会话、WebDAV 配置保持 JSON 结构不变，保证跨版本可迁移。

### 4.5 错误处理

- 完整迁移 15 条随机错误文案（连接/超时/认证/服务器/未知）。
- 统一 `ErrorMapper.from(Throwable)`，按 connection/socket/timeout/401/403/500 分类。
- 所有页面 Snackbar 统一走该映射；业务失败展示服务端 message。

## 5. 界面

### 5.1 双风格

`UiStyle { GOOGLE, APPLE }`，通过 `ThemeTokens` 控制：

| 项 | Google | Apple |
|---|---|---|
| 主色 | Android 12+ 动态取色，可被自定义主色覆盖 | 固定中性灰 + 系统蓝点缀 |
| 列表密度 | 密集、双行、pill 按钮 | 留白大、大标题、圆形头像 |
| 圆角 | 大圆角（16–24dp） | 中圆角（10–12dp） |
| 导航 | 抽屉 + 顶部搜索 | 抽屉 + 大标题搜索 |
| 头像 | 方形圆角 | 圆形 |

### 5.2 页面

- 登录：服务器地址、邮箱、密码、记住登录；站点标题/公告来自 `websiteConfig`；可选注册入口。
- 邮箱列表：文件夹收件箱/已发/星标/垃圾箱；搜索；账号切换；下拉刷新；分页；左滑删除/右滑星标（可关）；多选批量删除；未读点；缓存首屏。
- 邮件详情：星标、回复、删除、复制、翻译（uapis.cn → AI 兜底）、附件、WebView 正文；深色模式注入 CSS（文本 `#EDEDED`、链接主题色、背景透明），保证浅色邮件可读。
- 写信：收件人（逗号分隔）、主题、正文、图片/文件附件、回复模式；空主题二次确认；附件通过 `ContentResolver` 读取并以 JSON 提交。
- 账号：列表、新增、删除、改名、置顶、切换、全部接收开关。
- 设置：界面风格、深色/主题模式、发件人头像、主题色、字体导入、背景图、滑动操作、自动加载图片、AI 配置、WebDAV 测试/上传/拉取、检查更新、清空 AI 历史、项目地址、退出登录。
- AI 助手：多会话历史、思考步骤、邮件上下文、5 个工具动作、模型列表拉取。
- 联系人：本地 CRUD、首字母分组、搜索、WebDAV 双向合并、发信。
- 更新：GitHub Releases 列表、版本比较、镜像源、APK 下载（DownloadManager）与安装（FileProvider）。
- 新增：用户信息/额度、站点配置、注册、改密码、统计。

### 5.3 视觉细节

- 列表项骨架屏（shimmer 效果用 Compose 动画自绘）。
- 页面转场：共享轴（SharedAxis）或淡入 + 上滑。
- 深色/浅色切换动画。

## 6. 体积控制

1. R8 full mode + `shrinkResources true`；`resourceConfigurations += ["zh", "en"]`。
2. ABI：`splits.abi` 输出 arm64-v8a、armeabi-v7a，universal 包仅含 arm64。
3. 不引 AppCompat、Hilt、Room、Retrofit、Material Components XML。
4. 图标只用 mipmap 自适应图标，不打包 `assets/icon.png`。
5. 移除未使用权限；`tools:node="remove"` 清理第三方 provider。
6. 验收：`assembleRelease` 产物用 `zipinfo`/`ls -lh` 记录体积，写入构建日志。

## 7. 构建与 CI

- 本地：`JAVA_HOME=<JDK17>`、`ANDROID_HOME=/opt/android-sdk`，`cd native && ./gradlew assembleRelease`。
- CI（替换 `.github/workflows/build.yml`）：
  - setup JDK 17；
  - 还原 keystore secret（沿用现有逻辑）；
  - `./gradlew -p native assembleRelease`；
  - 上传 `app-release.apk`（universal）与 arm64/armv7 分包；
  - tag `v*` 时创建 Release，body 更新为原生版说明。
- 保留旧 Flutter workflow 文件为 `.yml.bak` 或删除（发版前决定）。

## 8. 兼容与迁移

- 同包名 + 同签名 → 覆盖安装，无需卸载。
- SharedPreferences 同 key → 登录态、主题、AI、WebDAV、联系人、缓存全部延续。
- 旧版缓存 JSON 结构与字段保持兼容。
- 首次启动检测到旧 token 直接进列表；401 时跳登录并清理 token。

## 9. 里程碑

1. M1 骨架：Gradle 工程、主题、DI、登录、列表、详情、基础设置 → 本地出可安装包。
2. M2 邮件能力：写信、账号、搜索、多选、缓存、已读、滑动、附件。
3. M3 扩展能力：AI、联系人、WebDAV、更新、翻译。
4. M4 新接口：用户信息、站点配置、注册、改密、统计、全部邮件。
5. M5 精修与发版：UI 动画、双风格细节、瘦身、CI 发版、真机验收。

## 10. 验收标准

- `./gradlew assembleRelease` 成功，`lintRelease` 无 error。
- universal APK ≤ 10MB；arm64 分包 ≤ 8MB。
- 覆盖安装后仍保持登录，设置项完整。
- 列表/详情/写信/星标/删除/搜索/账号切换全部可用。
- 深色模式下正文文字可读（对比度 ≥ 4.5:1 观感达标）。
- 新接口在支持的服务端可用，不支持时优雅降级。
- 单元测试覆盖：JSON 解析、版本比较、URL 拼接、错误映射、WebDAV 路径。

## 11. 风险

- 官方新接口随服务端版本变化：全部做可选解析与降级。
- 沙箱无模拟器：UI 只能真机验收，构建阶段以编译 + 单测 + lint 保证。
- APK 体积受 Compose 版本影响：若 universal 超 10MB，改为只发 arm64 主包并保留分包。
