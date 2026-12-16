# 客记 · Windows 一键构建 Android Debug APK
# 双击 FAFU\一键打包APK.bat 即可运行
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root
Write-Host "工作目录：$root" -ForegroundColor Cyan

function Fail($msg) {
  Write-Host ""
  Write-Host "[构建失败] $msg" -ForegroundColor Red
  Write-Host "请查看 FAFU\构建手机APP说明.md，或使用 GitHub Actions 云端构建。" -ForegroundColor Yellow
  exit 1
}

# 1. 检查 Node.js
if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
  Fail "未检测到 Node.js。请先安装 Node.js 20 或更高版本：https://nodejs.org/"
}
if (-not (Get-Command npm -ErrorAction SilentlyContinue)) { Fail "未检测到 npm，请重新安装 Node.js。" }
Write-Host "Node: $(node -v), npm: $(npm -v)" -ForegroundColor Green

# 2. 检查/设置 JDK（优先 JAVA_HOME，其次 Android Studio 自带 jbr）
if (-not $env:JAVA_HOME -or -not (Test-Path (Join-Path $env:JAVA_HOME "bin\java.exe"))) {
  $studioJbr = "C:\Program Files\Android\Android Studio\jbr"
  if (Test-Path (Join-Path $studioJbr "bin\java.exe")) {
    $env:JAVA_HOME = $studioJbr
    Write-Host "使用 Android Studio 自带 JDK：$studioJbr" -ForegroundColor Green
  } else {
    Fail "未检测到 JDK。请安装 Android Studio（会自动带 JDK）或 JDK 21，并设置 JAVA_HOME。"
  }
}
if (-not $env:ANDROID_HOME) {
  $defaultSdk = Join-Path $env:LOCALAPPDATA "Android\Sdk"
  if (Test-Path $defaultSdk) { $env:ANDROID_HOME = $defaultSdk } else { $env:ANDROID_HOME = $defaultSdk }
}
if (-not $env:ANDROID_SDK_ROOT) { $env:ANDROID_SDK_ROOT = $env:ANDROID_HOME }
if (-not (Test-Path $env:ANDROID_HOME)) {
  Fail "未检测到 Android SDK。请先安装 Android Studio，首次打开后运行一次让它安装 Android SDK，再重新运行本脚本。"
}
Write-Host "Java: $env:JAVA_HOME" -ForegroundColor Green
Write-Host "Android SDK: $env:ANDROID_HOME" -ForegroundColor Green

# 3. 检查 config.js 云端配置（为空也能打包，但只能在手机本机使用）
$configText = Get-Content (Join-Path $root "config.js") -Raw -Encoding UTF8
if ($configText -match "supabaseUrl:\s*''" -or $configText -match 'supabaseUrl:\s*""') {
  Write-Host "[提醒] config.js 里的 supabaseUrl 还是空值：打出的 APK 可以本地使用，但登录/云同步/支付暂不可用。" -ForegroundColor Yellow
  Write-Host "       上线前请填好 config.js 的 supabaseUrl、supabaseAnonKey、publicAppUrl 后再运行本脚本。" -ForegroundColor Yellow
}

# 4. 安装依赖并准备网页资源
if (-not (Test-Path (Join-Path $root "node_modules"))) {
  Write-Host "正在安装 Capacitor 依赖（首次运行需要几分钟）..." -ForegroundColor Cyan
  npm install
  if ($LASTEXITCODE -ne 0) { Fail "npm install 失败，请检查网络后重试。" }
}
Write-Host "正在准备网页资源..." -ForegroundColor Cyan
npm run prepare:www
if ($LASTEXITCODE -ne 0) { Fail "prepare:www 失败。" }

# 5. 添加/同步 Android 工程
if (-not (Test-Path (Join-Path $root "android"))) {
  Write-Host "首次添加 Android 平台..." -ForegroundColor Cyan
  npx cap add android
  if ($LASTEXITCODE -ne 0) { Fail "npx cap add android 失败。" }
}
node scripts/configure-native.js
npx cap sync android
if ($LASTEXITCODE -ne 0) { Fail "npx cap sync android 失败。" }

# 6. Gradle 构建 Debug APK
Write-Host "开始构建 APK（首次会下载 Gradle 依赖，请耐心等待）..." -ForegroundColor Cyan
Push-Location (Join-Path $root "android")
try {
  if (Test-Path ".\gradlew.bat") { & .\gradlew.bat assembleDebug } else { Fail "未找到 android\gradlew.bat，Android 工程不完整。" }
} finally {
  Pop-Location
}
if ($LASTEXITCODE -ne 0) { Fail "Gradle 构建失败，请查看上方红色错误信息。" }

$apk = Join-Path $root "android\app\build\outputs\apk\debug\app-debug.apk"
if (-not (Test-Path $apk)) { Fail "构建完成但未找到 app-debug.apk。" }
$out = Join-Path $root "客记-客户跟进助手-v2.10.0-debug.apk"
Copy-Item $apk $out -Force
Write-Host ""
Write-Host "构建成功！APK 已生成：" -ForegroundColor Green
Write-Host $out -ForegroundColor Green
Write-Host "把这个 APK 发到 Android 手机，允许“安装未知来源应用”后即可安装。" -ForegroundColor Green
