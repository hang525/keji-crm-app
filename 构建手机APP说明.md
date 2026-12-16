# 客记 · 手机 APP 打包说明（Android APK + iPhone）

现在 `FAFU` 里的应用代码已经可以直接用 **Capacitor** 打包成独立手机 APP：

- Android：生成可安装的 APK（应用名“客记”，包名 `com.keji.crm`），装在手机上独立运行，不显示浏览器地址栏。
- iPhone：同一套 Capacitor 工程可以生成 iOS 工程，但必须在 macOS + Xcode 上构建、签名并安装（Windows 无法直接打 iOS 包）。

> 说明：当前我使用的执行环境没有可用的命令行 / Android SDK，所以还没能直接产出 `app-debug.apk`。下面提供三种拿到 APK 的方式：Windows 一键脚本、本机 Android Studio 命令行/界面构建、或 GitHub Actions 云端自动构建。

## 一、Android APK 构建方法

### 方式 A0：Windows 一键打包（最快）

1. 先安装 **Node.js 20+** 和 **Android Studio**（首次打开 Android Studio 让它自动装好 Android SDK）。
2. 如果要启用登录/云同步/支付，先在 `FAFU\config.js` 填好运营者的 `supabaseUrl`、`supabaseAnonKey`、`publicAppUrl`；不填也能打包，但只能在手机上本机使用。
3. 双击 `FAFU\一键打包APK.bat`，等待自动安装依赖、添加 Android 工程并构建。
4. 构建成功后 APK 会放在 `FAFU\客记-客户跟进助手-v2.10.0-debug.apk`，发到 Android 手机安装即可。

（脚本源码在 `scripts\build-android.ps1`，会自动检测 Node、Android Studio 自带 JDK 和 Android SDK，并执行 `prepare:www`、`cap add android`、`configure-native.js`、`cap sync`、`gradlew assembleDebug`。）

### 方式 A：在自己电脑上构建（需要 Node.js + Android Studio）

1. 安装 **Node.js 20+**、**JDK 21**、**Android Studio**（首次打开 Android Studio 让它自动装好 Android SDK）。
2. 在 `C:\Users\HUAWEI\Desktop\FAFU` 打开 PowerShell / 终端，依次执行：

```powershell
cd C:\Users\HUAWEI\Desktop\FAFU
npm install
npm run prepare:www
npx cap add android
npx cap sync android
npx cap open android
```

3. Android Studio 打开后等待 Gradle 同步完成，菜单选择：
   **Build → Build Bundle(s) / APK(s) → Build APK(s)**
4. 构建完成后点击右下角提示的 **locate**，APK 一般在：
   `android\app\build\outputs\apk\debug\app-debug.apk`
5. 把这个 APK 发到 Android 手机安装即可；也可以直接命令行构建：

```powershell
npm run build:android
```

（正式发布可改用 `assembleRelease`，并在 Android Studio 里配置签名 keystore。）

### 方式 B：GitHub Actions 云端自动构建 APK（不用本地装 Android SDK）

项目里已放好工作流 `.github/workflows/android-build.yml`：

1. 在 GitHub 新建一个仓库，把 `FAFU` 文件夹里的内容提交并推送上去（`git init`、`git add .`、`git commit`、`git push`）。
2. 打开仓库的 **Actions** 页面，等待 **Build Android APK** 运行结束。
3. 进入这次运行记录，在 **Artifacts** 下载 `keji-android-debug-apk`，解压后就是 `app-debug.apk`。
4. 手机上允许“安装未知来源应用”后安装即可。

## 二、iPhone 构建方法

iOS 包必须在 **macOS + Xcode** 上构建：

```bash
cd FAFU
npm install
npm run prepare:www
npx cap add ios
npx cap sync ios
npm run open:ios
```

1. 在 Xcode 中选择 `App` 工程 → Signing & Capabilities → 选择你的 Apple 开发者 Team（没有付费开发者账号时可用个人 Apple ID 做 7 天有效期的真机调试）。
2. 连接 iPhone，选择设备后点击运行即可安装到手机。
3. 需要长期分发 / TestFlight / App Store，需要 Apple Developer Program 账号，并在 App Store Connect 创建应用、归档上传。

## 三、手机 APP 打包前必须由运营者完成的配置

云端是**应用的云端**，由运营者统一配置一次，所有用户共用；普通用户在 App 里不需要填写任何 Supabase 配置，只需登录账号。请打开 `FAFU/config.js` 填写：

1. **supabaseUrl** 和 **supabaseAnonKey**：应用 Supabase 项目地址和 anon public key，用于账号登录、账号数据云同步、支付。
2. **publicAppUrl**：手机 APP 的页面地址是 `https://localhost`，不是公开网址，所以请填写一个你部署好的 HTTPS 网址（例如 `https://你的域名/`），用于：
   - 生成推荐二维码和推荐链接（`https://你的域名/?ref=推荐码`）；
   - Stripe 支付完成后的回跳页面。
   不填的话，账号登录与数据云同步仍然可用，但推荐二维码/支付回跳会提示缺少公开网址。
3. Supabase SQL 请按顺序运行：
   - `01-会员权限.sql`
   - `02-试用与推荐奖励.sql`
   - `03-账号数据云同步.sql`
   - `04-推荐奖励达标后发放.sql`
   - `05-用户反馈.sql`（用户反馈窗口提交到云端所需）
   - 如果还要用旧版同步码同步，可再运行 `云同步建表.sql`（新版本已改为账号云同步，一般不需要）。
4. Supabase 的 Edge Functions（`create-checkout`、`stripe-webhook`、`delete-account`）需按 `会员支付部署说明.md` 部署。
5. `npm run prepare:www` 会自动把 `config.js` 一起复制到 `www`；修改 `config.js` 后需重新运行 `npm run cap:sync` 并重新打包 APK/iPhone 包。

## 四、账号数据如何跟账号走

- 登录账号后：客户、沟通记录、待办、回收站、来源/来源账号、回访规则等会自动上传到该账号的 `public.user_data` 云端记录（RLS 只允许本人读写）。
- 换设备：新手机安装 APP → 登录同一账号 → 自动拉取云端数据并恢复，无需手动导出/导入。
- 新账号：自动获得 30 天专业版体验，但云端和本机账号空间都是空的，**看不到之前账号的数据**；不同账号本机缓存按 `user_id` 分开存储。
- 退出登录：自动切回本机游客空间；原账号数据保留在云端和本机账号缓存里，不会被下一个账号看到。
- 游客（未登录）数据：独立保存；登录新账号不会自动带入游客数据。
- 本地 JSON 备份：下载（导出）和上传（导入）仅对付费会员开放；体验会员、推荐奖励会员可正常使用本机/云端账号数据，但不能下载/上传备份文件。

## 五、原生权限与上架文件

- 运行 `npm run cap:add:android` / `npm run cap:sync` 时会自动执行 `scripts/configure-native.js`：
  - Android `AndroidManifest.xml` 只添加 `INTERNET`、`ACCESS_NETWORK_STATE`、`POST_NOTIFICATIONS`；不申请通讯录、短信、通话记录、位置、麦克风、相机；
  - iOS `Info.plist` 只补充 `NSPhotoLibraryUsageDescription`、`NSCameraUsageDescription`、`ITSAppUsesNonExemptEncryption=false`。
- 应用内“我的 → 手机权限管理”列出 6 项手机能力用途与状态；“我的 → 帮助与法律”包含使用说明、隐私政策、用户协议、会员服务协议、权限说明、第三方清单、账号注销说明与注销账号按钮。
- 上线用文档模板与上架清单在 `legal/` 目录；上线前请替换 `legal/` 与 `index.html` 中 `LEGAL_CONFIG` 的【运营者名称】【联系邮箱】【联系地址】等占位信息。
- 账号注销 Edge Function：`supabase functions deploy delete-account`（使用方式见 `会员支付部署说明.md`）。

## 六、Capacitor 打包后的注意事项

1. **文件下载**：付费会员的“导出数据备份”使用浏览器 Blob 下载，在 Capacitor WebView 中部分手机可能不会弹出保存；后续可加 `@capacitor/filesystem` + `@capacitor/share` 插件把 JSON 保存/分享到手机文件或微信。
2. **后台通知**：当前提醒是 App 打开时检查 + .ics 系统日历；如果想在 APP 关闭时也有系统级定时通知，建议加 `@capacitor/local-notifications` 插件，在登记待办/跟进时注册本地通知。
3. **微信登录**：当前是网页 OAuth 跳转，在 Capacitor WebView 中可能受微信限制；正式上架/长期使用建议接入微信开放平台“移动应用”+ 原生插件或深链回调，iOS/Android 分别配置 AppID。
4. **支付**：Stripe Checkout 在 APP 内跳转外链支付，需填好 APP_PUBLIC_URL 回跳；若上架 Google Play / App Store 卖数字会员，需遵守平台内购（IAP）规则，或先以 APK 侧载方式分发。
5. **拨打电话**：手机 APP 中 `tel:` 链接通常由系统 WebView 唤起拨号；若个别机型拦截，可用 Capacitor 原生拨号插件增强。
6. **更新**：修改 `index.html` 后，在 FAFU 运行 `npm run cap:sync` 再重新构建 APK 即可；`scripts/prepare-www.js` 会自动把最新网页文件复制到 `www`。
