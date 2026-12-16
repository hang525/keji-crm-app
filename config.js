/*
 * 客记 · 应用运营者配置（仅运营者填写一次，所有用户共用）
 * ------------------------------------------------------------
 * 这是“应用的云端”，不是用户自己的云服务：
 *  1. 运营者把自己的 Supabase 项目地址、anon public key、应用公开网址填在下面；
 *  2. 重新构建/部署 App（Capacitor 运行 npm run cap:sync 后重新打包；网页版重新上传 config.js）；
 *  3. 所有用户安装 App 后直接登录账号即可，界面里不会出现这些配置项。
 *
 * 注意：这里只能填 anon public key（公开密钥），绝对不要填写 service_role key、
 *      Stripe Secret Key、数据库密码等任何服务端密钥。
 */
window.KEJI_APP_CONFIG = {
  // 应用自己的 Supabase 项目地址，例如：https://abcdefgh.supabase.co
  supabaseUrl: '',

  // 应用自己的 Supabase anon public key（Project Settings → API 里的 anon key）
  supabaseAnonKey: '',

  // 应用的 HTTPS 公开网址，例如：https://your-domain.com/
  // 用于推荐二维码/推荐链接和 Stripe 支付完成后的回跳；网页版可留空自动使用当前网址
  publicAppUrl: ''
};
