// 客记 · Supabase Edge Function：创建 Stripe Checkout 支付链接
// 部署：supabase functions deploy create-checkout
// 需要配置的 Secrets：
//   STRIPE_SECRET_KEY、STRIPE_PRICE_MONTHLY、STRIPE_PRICE_YEARLY、STRIPE_PRICE_LIFETIME、APP_URL
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const PLAN_PRICE_ENV: Record<string, string> = {
  monthly: "STRIPE_PRICE_MONTHLY",
  yearly: "STRIPE_PRICE_YEARLY",
  lifetime: "STRIPE_PRICE_LIFETIME",
};

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  try {
    const authHeader = req.headers.get("Authorization") || "";
    if (!authHeader.startsWith("Bearer ")) return json({ error: "请先登录邮箱账号" }, 401);

    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const supabase = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
    });

    const { data: userData, error: userError } = await supabase.auth.getUser();
    const user = userData?.user;
    if (userError || !user) return json({ error: "登录已过期，请重新登录" }, 401);

    const body = await req.json().catch(() => ({}));
    const plan = String(body.plan || "");
    if (!PLAN_PRICE_ENV[plan]) return json({ error: "无效的会员套餐" }, 400);

    const priceId = Deno.env.get(PLAN_PRICE_ENV[plan]);
    if (!priceId) {
      return json({ error: `缺少环境变量 ${PLAN_PRICE_ENV[plan]}，请先在 Supabase Secrets 配置 Stripe 价格 ID` }, 500);
    }

    const stripeKey = Deno.env.get("STRIPE_SECRET_KEY");
    if (!stripeKey) return json({ error: "缺少 STRIPE_SECRET_KEY，请先在 Supabase Secrets 配置" }, 500);

    const appUrl = String(body.app_url || Deno.env.get("APP_URL") || "").replace(/\/+$/, "");
    if (!appUrl) return json({ error: "缺少 APP_URL（你的应用 HTTPS 网址）" }, 500);

    const params = new URLSearchParams();
    params.set("mode", "payment");
    params.set("line_items[0][price]", priceId);
    params.set("line_items[0][quantity]", "1");
    params.set("success_url", `${appUrl}?paid=1&session_id={CHECKOUT_SESSION_ID}`);
    params.set("cancel_url", `${appUrl}?paid=0`);
    params.set("client_reference_id", user.id);
    if (user.email) params.set("customer_email", user.email);
    params.set("metadata[user_id]", user.id);
    params.set("metadata[plan]", plan);

    const stripeRes = await fetch("https://api.stripe.com/v1/checkout/sessions", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${stripeKey}`,
        "Content-Type": "application/x-www-form-urlencoded",
      },
      body: params,
    });
    const session = await stripeRes.json();
    if (!stripeRes.ok) {
      return json({ error: session?.error?.message || `Stripe 创建订单失败（${stripeRes.status}）` }, 502);
    }

    return json({ id: session.id, url: session.url });
  } catch (e) {
    return json({ error: (e as Error)?.message || "服务器内部错误" }, 500);
  }
});
