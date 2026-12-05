# Cloud Mail Android 原生重写实现计划

> **面向 AI 代理的工作者：** 必需子技能：使用 superpowers:subagent-driven-development（推荐）或 superpowers:executing-plans 逐任务实现此计划。步骤使用复选框（`- [ ]`）语法来跟踪进度。

**目标：** 用 Kotlin + Jetpack Compose 重写 Cloud Mail Android 客户端，功能 1:1 对齐 Flutter 版并新增官方 API，Release APK 控制在 10MB 内。

**架构：** 单模块 `native/app`，手动 DI（`AppContainer`），OkHttp + kotlinx.serialization 访问 `/api/*`，SharedPreferences 沿用旧 key，Compose Material3 双风格（Google/Apple），WebView 渲染邮件正文。按 M1–M5 阶段交付，每阶段本地 `assembleRelease` 验证。

**技术栈：** Kotlin 2.0.21、AGP 8.7.3、Gradle 8.9、Compose BOM 2024.10.01、OkHttp 4.12、kotlinx.serialization 1.7、Coil 2.7、Navigation Compose 2.8、JDK 17、compileSdk 35 / minSdk 24。

**环境：**
```bash
export JAVA_HOME=/root/.local/share/mise/installs/java/17.0.20+101
export ANDROID_HOME=/opt/android-sdk
export PATH="$ANDROID_HOME/platform-tools:$PATH"
```

---

## 文件结构

| 路径 | 职责 |
|---|---|
| `native/settings.gradle.kts` | 仓库与模块声明 |
| `native/build.gradle.kts` | 插件版本 |
| `native/gradle.properties` | AndroidX、R8、内存 |
| `native/app/build.gradle.kts` | 签名、R8、ABI 拆分、依赖 |
| `native/app/src/main/AndroidManifest.xml` | 权限、Activity、FileProvider |
| `.../core/Prefs.kt` | SharedPreferences 全部 key |
| `.../core/Errors.kt` | 15 条随机文案 + 异常映射 |
| `.../core/Net.kt` | OkHttpClient 单例 |
| `.../core/Di.kt` | AppContainer |
| `.../core/Theme.kt` | 双风格 tokens、动态取色 |
| `.../data/model/*.kt` | Email/Attachment/Account/Contact/… |
| `.../data/api/CloudMailApi.kt` | 全部 `/api/*` 调用 |
| `.../data/api/AiApi.kt` | `/models`、`/chat/completions` |
| `.../data/api/TranslateApi.kt` | uapis.cn 翻译 |
| `.../data/api/WebDavApi.kt` | PROPFIND/MKCOL/PUT/GET |
| `.../data/api/UpdateApi.kt` | GitHub Releases + 镜像 |
| `.../feature/*` | 每页 ViewModel + Screen |

---

## 任务 0：Gradle 工程骨架

**文件：**
- 创建：`native/settings.gradle.kts`、`native/build.gradle.kts`、`native/gradle.properties`
- 创建：`native/app/build.gradle.kts`、`native/app/proguard-rules.pro`
- 创建：`native/app/src/main/AndroidManifest.xml`
- 创建：`native/app/src/main/java/com/cloudmail/app/App.kt`、`MainActivity.kt`

- [ ] **步骤 1：写根构建文件**

```kotlin
// native/settings.gradle.kts
pluginManagement {
    repositories { google(); mavenCentral(); gradlePluginPortal() }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories { google(); mavenCentral() }
}
rootProject.name = "CloudMail"
include(":app")
```

```kotlin
// native/build.gradle.kts
plugins {
    id("com.android.application") version "8.7.3" apply false
    id("org.jetbrains.kotlin.android") version "2.0.21" apply false
    id("org.jetbrains.kotlin.plugin.compose") version "2.0.21" apply false
    id("org.jetbrains.kotlin.plugin.serialization") version "2.0.21" apply false
}
```

- [ ] **步骤 2：写 app 构建文件**

```kotlin
// native/app/build.gradle.kts
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
}

android {
    namespace = "com.cloudmail.app"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.cloudmail.app"
        minSdk = 24
        targetSdk = 35
        versionCode = 25
        versionName = "5.0.0"
        vectorDrawables.useSupportLibrary = true
        resourceConfigurations += listOf("zh", "en")
    }
    signingConfigs {
        create("release") {
            val store = System.getenv("SIGNING_KEYSTORE_FILE")
            if (store != null && file(store).exists()) {
                storeFile = file(store)
                storePassword = System.getenv("SIGNING_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("SIGNING_KEY_ALIAS")
                keyPassword = System.getenv("SIGNING_KEY_PASSWORD")
            }
        }
    }
    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            val store = System.getenv("SIGNING_KEYSTORE_FILE")
            if (store != null && file(store).exists()) signingConfig = signingConfigs.getByName("release")
        }
    }
    splits {
        abi {
            isEnable = true
            reset()
            include("arm64-v8a", "armeabi-v7a")
            isUniversalApk = true
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures { compose = true; buildConfig = true }
    packaging { resources.excludes += setOf("/META-INF/{AL2.0,LGPL2.1}") }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2024.10.01"))
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-core")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    implementation("androidx.navigation:navigation-compose:2.8.4")
    implementation("androidx.webkit:webkit:1.12.1")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation("io.coil-kt:coil-compose:2.7.0")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.9.0")
}
```

- [ ] **步骤 3：写 Manifest 与入口**

Manifest 需含：`INTERNET`、`REQUEST_INSTALL_PACKAGES`、`POST_NOTIFICATIONS`（可选）、`android:usesCleartextTraffic="true"`、`MainActivity`（exported、launchMode singleTop、theme `@style/Theme.CloudMail`）、`FileProvider`（authority `${applicationId}.fileprovider`）、`DownloadManager` 无需权限。

`App.kt` 持有 `lateinit var container: AppContainer`；`MainActivity` 用 `enableEdgeToEdge()` + `setContent { CloudMailApp(container) }`。

- [ ] **步骤 4：生成 wrapper 并验证**

```bash
cd /workspace/native
gradle wrapper --gradle-version 8.9
./gradlew :app:assembleDebug
```
预期：BUILD SUCCESSFUL，生成 `app/build/outputs/apk/debug/app-debug.apk`。

- [ ] **步骤 5：Commit**

```bash
git add native && git commit -m "feat(native): 初始化 Kotlin + Compose 工程骨架"
```

---

## 任务 1：核心层（Prefs / Errors / Net / DI / Theme）

**文件：**
- 创建：`core/Prefs.kt`、`core/Errors.kt`、`core/Net.kt`、`core/Di.kt`、`core/Theme.kt`
- 测试：`app/src/test/java/com/cloudmail/app/core/ErrorsTest.kt`

- [ ] **步骤 1：Prefs 覆盖全部旧 key**

`Prefs` 构造函数接收 `SharedPreferences`，提供与 Flutter `StorageService` 同名的属性：`token`、`email`、`baseUrl`、`currentAccountId`、`themeMode`（默认 `system`）、`uiStyle`（默认 `google`）、`rememberLogin`（true）、`showSenderAvatar`（true）、`autoLoadImages`（true）、`swipeActionsEnabled`（true）、`openaiApiKey/openaiBaseUrl/openaiModel`、`customPrimaryColor`（Int?）、`customFontFamily/customFontPath/customBackgroundImage`、`webdavConfig`（JSON）、`chatHistory`、`updateMirrors`、`lastCheckUpdateTime`，以及 `mailCache(folder, accountId)` 读写与 `clearAllMailCache()`。

- [ ] **步骤 2：Errors 迁移 15 条文案**

`Errors.connection/timeout/auth/server/unknown()` 随机返回；`from(Throwable, fallback: String?)` 按 connection/socket/timeout/401/403/500 分类，未知返回 `unknown + "\n\n" + message`。

- [ ] **步骤 3：写失败测试**

```kotlin
@Test fun `timeout 映射为超时文案`() {
    val msg = Errors.from(java.net.SocketTimeoutException("timed out"), null)
    assertTrue(Errors.timeoutTexts.any { msg == it })
}
@Test fun `401 映射为认证文案`() {
    val msg = Errors.from(RuntimeException("HTTP 401 Unauthorized"), null)
    assertTrue(Errors.authTexts.any { msg == it })
}
```

运行：`cd native && ./gradlew :app:testDebugUnitTest --tests '*ErrorsTest*'`，预期 FAIL（类未实现）→ 实现后 PASS。

- [ ] **步骤 4：Net 与 DI**

```kotlin
val client = OkHttpClient.Builder()
    .connectTimeout(20, TimeUnit.SECONDS)
    .readTimeout(30, TimeUnit.SECONDS)
    .build()
```
`AppContainer(context)` 暴露 `prefs`、`client`、`cloudApi`、`aiApi`、`translateApi`、`webDavApi`、`updateApi`、`imageLoader`。

- [ ] **步骤 5：Theme 双风格**

`ThemeTokens(style, dark, primary, fontFamily, background)`：Google 圆角 20dp/密集行高；Apple 圆角 12dp/大留白。`dynamicColor` 仅 Google + Android 12+ + 未自定义主色时启用。`CloudMailTheme(tokens) { MaterialTheme(...) }`。

- [ ] **步骤 6：Commit**

```bash
git add native/app/src/main/java/com/cloudmail/app/core native/app/src/test
git commit -m "feat(native): 核心层（偏好/错误/网络/DI/主题）"
```

---

## 任务 2：数据模型与 CloudMailApi

**文件：**
- 创建：`data/model/Models.kt`（Email、Attachment、Account、Contact、ApiResponse、EmailListResult、UserInfo、WebsiteConfig、ReleaseInfo）
- 创建：`data/api/CloudMailApi.kt`
- 测试：`app/src/test/java/com/cloudmail/app/data/ApiTest.kt`

- [ ] **步骤 1：模型**

`@Serializable data class Email(...)` 字段与 Flutter 版一致；`isStar` 回退 `starId != null`；`subject` 缺省 `(无主题)`；派生属性同规格 4.1。`ApiResponse<T>` 兼容 `code/success/msg`。

- [ ] **步骤 2：URL 拼接与请求**

```kotlin
private fun url(path: String, query: Map<String, String?> = emptyMap()): HttpUrl {
    val base = HttpUrl.parse(baseUrl.trimEnd('/')) ?: error("服务器地址无效")
    val p = if (path.startsWith("/api")) path else "/api$path"
    return base.newBuilder().addPathSegments(p.removePrefix("/")).apply {
        query.forEach { (k, v) -> if (v != null) addQueryParameter(k, v) }
    }.build()
}
private val auth get() = token?.let { "Authorization" to it }
```

- [ ] **步骤 3：实现接口**

现有接口：`login`、`emailList(accountId,type,size,emailId,timeSort,allReceive,isDel,page)`、`latestEmail`、`deleteEmails`、`sendEmail`、`attList`、`starAdd/starCancel/starList`、`accountList/add/delete/setName/setAsTop`、`logout`。
新增接口：`markRead(emailIds)` → `PUT /api/email/read` body `{"emailIds":[...]}`；`loginUserInfo()`；`resetPassword(body)`；`websiteConfig()`；`register(body)`；`allEmailList(query)`；`setAllReceive(accountId, allReceive)`；`analysis()`。

- [ ] **步骤 4：测试**

`ApiTest` 覆盖：baseUrl 带/不带斜杠、路径已含 `/api`、query 编码、`Email.fromJson` 缺字段、`isStar` 回退。运行 `./gradlew :app:testDebugUnitTest --tests '*ApiTest*'`。

- [ ] **步骤 5：Commit**

```bash
git add native/app/src/main/java/com/cloudmail/app/data native/app/src/test
git commit -m "feat(native): 数据模型与 Cloud Mail API 客户端"
```

---

## 任务 3：登录 + 站点配置

**文件：** 创建 `feature/login/LoginViewModel.kt`、`feature/login/LoginScreen.kt`；修改 `MainActivity.kt` 路由入口。

- [ ] **步骤 1：启动分流**

`token != null && baseUrl != null` → Mailbox；否则 Login。401 任意请求 → 清 token 并回 Login。

- [ ] **步骤 2：登录页**

字段：服务器地址（默认上次值）、邮箱、密码、记住登录开关；按钮登录；错误 Snackbar 用 `Errors`；成功后写 `token/email/baseUrl/currentAccountId` 并进入列表。`websiteConfig` 成功后显示站点标题，`register==true` 时显示注册入口（任务 12 实现）。

- [ ] **步骤 3：验证**

```bash
cd /workspace/native && ./gradlew :app:assembleDebug
```
预期 BUILD SUCCESSFUL。

- [ ] **步骤 4：Commit**

```bash
git add native/app/src/main/java/com/cloudmail/app/feature/login native/app/src/main/java/com/cloudmail/app/MainActivity.kt
git commit -m "feat(native): 登录页与站点配置"
```

---

## 任务 4：邮箱列表（M1 核心）

**文件：** 创建 `feature/mailbox/MailboxViewModel.kt`、`MailboxScreen.kt`、`MailItem.kt`；复用 `Prefs.mailCache`。

- [ ] **步骤 1：状态与加载**

`MailFolder { INBOX, SENT, STARRED, TRASH }`；参数映射：INBOX/STARRED/TRASH `type=0`，SENT `type=1`；TRASH 用 `isDel=1`；STARRED 走 `starList`。先读缓存渲染，再请求；分页用 `emailId` 游标。

- [ ] **步骤 2：列表交互**

LazyColumn + 下拉刷新（`PullToRefreshBox`）；左滑删除、右滑星标（`swipeActionsEnabled` 控制）；点击进详情并调 `markRead`；长按进入多选，多选 AppBar 支持全选/批量删除；搜索框本地过滤 subject/sender；账号切换抽屉；未读点。

- [ ] **步骤 3：Google/Apple 两种列表项**

Google：方形圆角头像、两行、未读加粗、pill 操作；Apple：圆形头像、留白、大标题、右侧日期。骨架屏用 `rememberInfiniteTransition` 自绘。

- [ ] **步骤 4：验证与 Commit**

```bash
./gradlew :app:assembleDebug
git add native/app/src/main/java/com/cloudmail/app/feature/mailbox
git commit -m "feat(native): 邮箱列表、缓存、搜索、多选与滑动操作"
```

---

## 任务 5：邮件详情

**文件：** 创建 `feature/detail/DetailViewModel.kt`、`DetailScreen.kt`、`HtmlBody.kt`。

- [ ] **步骤 1：操作栏**

返回、标题（文件夹名）、星标、回复、更多菜单（复制、翻译/隐藏翻译、删除）。删除带确认对话框；星标即时更新。

- [ ] **步骤 2：正文 WebView**

`AndroidView(WebView)`：`javaScriptEnabled=false`，`loadDataWithBaseURL`；浅色背景 `surface`；深色注入：

```css
html,body{background:transparent!important;color:#EDEDED!important}
body *{color:#EDEDED!important;background-color:transparent!important}
a{color:#9EC5FF!important}
img{max-width:100%!important;height:auto!important}
```

`autoLoadImages=false` 时 `blockNetworkImage`。

- [ ] **步骤 3：翻译**

先 `TranslateApi.translateToChinese(text)`（POST `https://uapis.cn/api/v1/translate/text`，body `to_lang=zh`、`text` 截断 3000，取 `translate`）；失败回退 `AiApi.translateText`；都失败提示“翻译服务暂不可用，请稍后重试或配置 AI API Key”。

- [ ] **步骤 4：验证与 Commit**

```bash
./gradlew :app:assembleDebug
git add native/app/src/main/java/com/cloudmail/app/feature/detail
git commit -m "feat(native): 邮件详情、深色正文对比度与翻译"
```

---

## 任务 6：写信与附件

**文件：** 创建 `feature/compose/ComposeViewModel.kt`、`ComposeScreen.kt`。

- [ ] **步骤 1：表单**

收件人（逗号/分号/空白分隔）、主题、正文、附件 chips；回复模式预填收件人/主题并带 `sendType=reply`、`emailId`。

- [ ] **步骤 2：附件**

`ActivityResultContracts.GetContent` / `OpenDocument` 读取 `contentResolver`，转 Base64，`{filename, content, contentType}`；单附件超 10MB 提示失败。

- [ ] **步骤 3：发送**

校验收件人非空、账户已选、空主题二次确认；正文转义后包 `<div style="white-space: pre-wrap;">`；成功 pop 并提示“发送成功”。

- [ ] **步骤 4：验证与 Commit**

```bash
./gradlew :app:assembleDebug
git add native/app/src/main/java/com/cloudmail/app/feature/compose
git commit -m "feat(native): 写信、回复与附件"
```

---

## 任务 7：账号管理

**文件：** 创建 `feature/accounts/AccountsScreen.kt`、`AccountsViewModel.kt`。

- [ ] **步骤 1：功能**

列表（置顶优先）、新增（邮箱+密码）、删除确认、改名对话框、置顶、切换（写 `currentAccountId`）、`allReceive` 开关（`PUT /api/account/setAllReceive`）。

- [ ] **步骤 2：验证与 Commit**

```bash
./gradlew :app:assembleDebug
git add native/app/src/main/java/com/cloudmail/app/feature/accounts
git commit -m "feat(native): 账号管理"
```

---

## 任务 8：设置页（主题/AI/WebDAV/更新入口）

**文件：** 创建 `feature/settings/SettingsScreen.kt`、`SettingsViewModel.kt`、`feature/settings/FontPicker.kt`、`feature/settings/BackgroundPicker.kt`。

- [ ] **步骤 1：外观**

界面风格（Google/Apple）、深色模式（跟随/浅/深）、发件人头像、主题色（预设色板 + 取色）、字体（导入 TTF → 复制到 `filesDir/fonts` → 动态 `FontFamily`）、背景图（选图 → 复制到 `filesDir/bg` → 半透明遮罩）、滑动操作、自动加载图片。

- [ ] **步骤 2：AI 配置**

`API Key`、`API 地址`、`拉取模型`（GET `{baseUrl}/models`）→ 底部弹窗选择 → 保存；清空 AI 历史。

- [ ] **步骤 3：WebDAV**

服务器地址、用户名、密码、远程目录；测试连接（PROPFIND 207）；上传配置；拉取配置（二次确认，覆盖本地设置与联系人）。配置 JSON 写 `prefs.webdavConfig`。

- [ ] **步骤 4：其他**

当前登录/服务器地址、版本、检查更新入口、项目地址（浏览器打开）、退出登录（清 token/email/currentAccountId 回登录）。

- [ ] **步骤 5：验证与 Commit**

```bash
./gradlew :app:assembleDebug
git add native/app/src/main/java/com/cloudmail/app/feature/settings
git commit -m "feat(native): 设置页、主题定制与 WebDAV 配置"
```

---

## 任务 9：AI 助手

**文件：** 创建 `feature/ai/AiViewModel.kt`、`AiScreen.kt`。

- [ ] **步骤 1：会话与历史**

`chatHistory` JSON 数组（字段 id/title/createdAt/updatedAt/messages[{role,content}]），按 updatedAt 倒序；新建/切换/删除/清空。

- [ ] **步骤 2：对话**

最多取 10 封邮件构造上下文；`/chat/completions` 请求 `model/messages/max_tokens=2000/temperature=0.7`；显示“正在整理最近的邮件…/正在思考…”；解析 `{"action":...,"params":...}` 执行 reply/forward/delete/star/send 五个动作。

- [ ] **步骤 3：验证与 Commit**

```bash
./gradlew :app:assembleDebug
git add native/app/src/main/java/com/cloudmail/app/feature/ai
git commit -m "feat(native): AI 助手与对话历史"
```

---

## 任务 10：联系人

**文件：** 创建 `feature/contacts/ContactsScreen.kt`、`ContactsViewModel.kt`、`data/repo/ContactStore.kt`。

- [ ] **步骤 1：本地 CRUD**

`contacts` JSON 存储；新增/编辑/删除；首字母分组（非 A-Z 归 `#`）；搜索 name/email/phone/company；点击发信。

- [ ] **步骤 2：WebDAV 同步**

上传 `contacts.json`（PUT）、下载合并（按 id，updatedAt 新者覆盖）、双向同步先下载再上传；提示“已同步 N 条更新”。

- [ ] **步骤 3：验证与 Commit**

```bash
./gradlew :app:assembleDebug
git add native/app/src/main/java/com/cloudmail/app/feature/contacts native/app/src/main/java/com/cloudmail/app/data/repo
git commit -m "feat(native): 联系人与 WebDAV 同步"
```

---

## 任务 11：检查更新

**文件：** 创建 `feature/update/UpdateScreen.kt`、`UpdateViewModel.kt`、`data/api/UpdateApi.kt`。

- [ ] **步骤 1：拉取 Releases**

GET `https://api.github.com/repos/cheymin/Cloud-Mail-For-Android/releases?per_page=30`，头 `Accept: application/vnd.github+json`、`User-Agent: Cloud-Mail-App`；404→“仓库暂无任何已发布版本”，403 限流提示。版本比较按数字段。

- [ ] **步骤 2：镜像与下载**

内置镜像 `direct`、`https://ghproxy.com/` 等；选镜像后 `DownloadManager` 下载到 `getExternalFilesDir(DIRECTORY_DOWNLOADS)`，进度轮询；完成后通过 FileProvider 触发安装；失败可重试/取消。

- [ ] **步骤 3：验证与 Commit**

```bash
./gradlew :app:assembleDebug
git add native/app/src/main/java/com/cloudmail/app/feature/update native/app/src/main/java/com/cloudmail/app/data/api/UpdateApi.kt
git commit -m "feat(native): 检查更新、镜像下载与安装"
```

---

## 任务 12：新增 API 页面

**文件：** 修改 `feature/settings/SettingsScreen.kt`、`feature/accounts/AccountsScreen.kt`；创建 `feature/stats/StatsScreen.kt`、`feature/profile/ProfileScreen.kt`。

- [ ] **步骤 1：用户信息与改密**

`loginUserInfo` 展示邮箱/角色/额度；修改密码对话框（旧密码/新密码）调 `PUT /api/my/resetPassword`。

- [ ] **步骤 2：站点配置与注册**

登录页标题/公告来自 `websiteConfig`；`register==true` 时注册页（邮箱/密码/验证码字段按服务端要求），成功即登录。

- [ ] **步骤 3：统计与全部邮件**

`analysis/echarts` 用 Canvas 画收发柱状/折线；`allEmail/list` 仅当用户信息权限包含时显示入口，失败自动隐藏。

- [ ] **步骤 4：验证与 Commit**

```bash
./gradlew :app:assembleDebug
git add native/app/src/main/java/com/cloudmail/app/feature
git commit -m "feat(native): 适配用户信息、注册、改密、统计等新接口"
```

---

## 任务 13：图标、体积与 CI

**文件：** 修改 `native/app/build.gradle.kts`、`native/app/proguard-rules.pro`；创建 `native/app/src/main/res/mipmap-*/ic_launcher.png`；修改 `.github/workflows/build.yml`。

- [ ] **步骤 1：资源**

从 `assets/icon.png` 生成各密度 mipmap 与 adaptive icon；删除无用 res；`resourceConfigurations` 只留 zh/en。

- [ ] **步骤 2：R8 规则**

保留 kotlinx.serialization 生成器：`-keepattributes *Annotation*, InnerClasses`、`-keepclassmembers class **$$serializer { *; }`、`-keep,includedescriptorclasses class com.cloudmail.app.**$$serializer { *; }`；OkHttp 保留可选 TLS。

- [ ] **步骤 3：构建并记录体积**

```bash
cd /workspace/native
./gradlew clean :app:assembleRelease
ls -lh app/build/outputs/apk/release/
# universal 目标 ≤10MB；arm64 目标 ≤8MB
```

- [ ] **步骤 4：切换 CI**

build job：checkout → JDK 17 → 还原 keystore → `./gradlew -p native :app:assembleRelease` → 上传 `app-universal-release.apk`、`app-arm64-v8a-release.apk`、`app-armeabi-v7a-release.apk`；release job 仅在 tag `v*` 发布，body 改为原生版说明。

- [ ] **步骤 5：Commit 与打 tag**

```bash
git add native .github/workflows/build.yml
git commit -m "build(native): 切换 CI 到原生构建并压缩 APK 体积"
git tag v5.0.0
git push origin main --tags
```

---

## 自检

- 规格 4.3 的 9 个新增接口均落到任务 12（已读落在任务 4）。
- 规格 5.2 的 10 个页面均有对应任务。
- 规格 6 的体积策略落在任务 0（splits）与任务 13（R8/资源）。
- 规格 7 的 CI 落在任务 13。
- 规格 8 的兼容策略落在任务 1（Prefs 旧 key）与任务 13（同包名同签名）。
- 无占位符；所有命令均可在 `/workspace/native` 执行。
