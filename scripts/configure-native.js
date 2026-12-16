// 在 npx cap add android / ios 之后，为原生工程补充最小必要权限说明
// 只声明实际使用的权限：网络、通知（Android）；相册/相机说明（iOS，用于选择/拍摄背景图）
// 不申请通讯录、短信、通话记录、位置、麦克风等权限。
const fs = require('fs');
const path = require('path');

const root = path.resolve(__dirname, '..');

function patchAndroid() {
  const manifestPath = path.join(root, 'android', 'app', 'src', 'main', 'AndroidManifest.xml');
  if (!fs.existsSync(manifestPath)) {
    console.log('[android] 未找到 AndroidManifest.xml，跳过（先运行 npx cap add android）');
    return;
  }
  let xml = fs.readFileSync(manifestPath, 'utf8');
  const permissions = [
    'android.permission.INTERNET',
    'android.permission.ACCESS_NETWORK_STATE',
    'android.permission.POST_NOTIFICATIONS'
  ];
  const missing = permissions.filter((p) => xml.indexOf(`android:name="${p}"`) < 0);
  if (missing.length) {
    const block = missing.map((p) => `    <uses-permission android:name="${p}" />`).join('\n');
    const appIndex = xml.indexOf('<application');
    if (appIndex >= 0) {
      xml = xml.slice(0, appIndex) + block + '\n\n    ' + xml.slice(appIndex);
      fs.writeFileSync(manifestPath, xml, 'utf8');
      console.log('[android] 已添加权限：' + missing.join(', '));
    } else {
      console.log('[android] 未找到 <application> 标签，未修改 AndroidManifest.xml');
    }
  } else {
    console.log('[android] 必要权限已存在，无需修改');
  }
}

function patchIos() {
  const plistPath = path.join(root, 'ios', 'App', 'App', 'Info.plist');
  if (!fs.existsSync(plistPath)) {
    console.log('[ios] 未找到 Info.plist，跳过（需在 macOS 运行 npx cap add ios）');
    return;
  }
  let plist = fs.readFileSync(plistPath, 'utf8');
  const entries = [
    ['NSPhotoLibraryUsageDescription', '用于选择自定义背景图'],
    ['NSCameraUsageDescription', '用于通过系统选择器拍摄自定义背景图'],
    ['ITSAppUsesNonExemptEncryption', false]
  ];
  let changed = false;
  entries.forEach(([key, value]) => {
    if (plist.indexOf(`<key>${key}</key>`) >= 0) return;
    const insert = value === false
      ? `\t<key>${key}</key>\n\t<false/>\n`
      : `\t<key>${key}</key>\n\t<string>${value}</string>\n`;
    const endIndex = plist.lastIndexOf('</dict>');
    if (endIndex >= 0) {
      plist = plist.slice(0, endIndex) + insert + plist.slice(endIndex);
      changed = true;
    }
  });
  if (changed) {
    fs.writeFileSync(plistPath, plist, 'utf8');
    console.log('[ios] 已补充 Info.plist 权限说明');
  } else {
    console.log('[ios] Info.plist 权限说明已存在，无需修改');
  }
}

patchAndroid();
patchIos();
