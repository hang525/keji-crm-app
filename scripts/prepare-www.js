// 把客记网页应用复制到 Capacitor 需要的 www 目录
// 使用方法：在 FAFU 文件夹运行 npm run prepare:www
const fs = require('fs');
const path = require('path');

const root = path.resolve(__dirname, '..');
const out = path.join(root, 'www');

fs.rmSync(out, { recursive: true, force: true });
fs.mkdirSync(path.join(out, 'icons'), { recursive: true });

['index.html', 'manifest.webmanifest', 'sw.js', 'config.js'].forEach((file) => {
  const src = path.join(root, file);
  if (!fs.existsSync(src)) throw new Error('缺少文件：' + file);
  fs.copyFileSync(src, path.join(out, file));
});

const iconsDir = path.join(root, 'icons');
fs.readdirSync(iconsDir).forEach((file) => {
  fs.copyFileSync(path.join(iconsDir, file), path.join(out, 'icons', file));
});

console.log('已生成 www 目录：index.html、config.js、manifest.webmanifest、sw.js、icons/');
console.log('下一步：npx cap add android（首次）→ npx cap sync → npx cap open android');
