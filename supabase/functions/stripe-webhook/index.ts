// 客记 · Supabase Edge Function：Stripe 支付成功回调，自动写入会员权限
// 部署（必须关闭 JWT 校验，因为 Stripe 不会带 Supabase JWT）：
//   supabase functions deploy stripe-webhook --no-verify-jwt
// 需要配置的 Secrets：
//   STRIPE_SECRET_KEY、STRIPE_WEBHOOK_SECRET
//   （SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY 为 Supabase Edge Function 默认提供）
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import Stripe from "npm:stripe@17";

const stripe = new Stripe(Deno.env.get("STRIPE_SECRET_KEY")!, {
  apiVersion: "2024-06-20" as any,
  httpClient: Stripe.createFetchHttpClient(),
});
const cryptoProvider = Stripe.createSubtleCryptoProvider();

const PLAN_DAYS: Record<string, number | null> = {
  monthly: 30,
  yearly: 365,
  lifetime: null,
};
const DAY_MS = 86400000;

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

serve(async (req) => {
  if (req.method !== "POST") return new Response("Method not allowed", { status: 405 });

  const signature = req.headers.get("stripe-signature");
  const webhookSecret = Deno.env.get("STRIPE_WEBHOOK_SECRET");
  if (!signature || !webhookSecret) return new Response("Missing Stripe signature or webhook secret", { status: 400 });

  const bodyText = await req.text();
  let event: Stripe.Event;
  try {
    event = await stripe.webhooks.constructEventAsync(bodyText, signature, webhookSecret, undefined, cryptoProvider);
  } catch (err) {
    console.error("Stripe signature verification failed:", (err as Error).message);
    return new Response(`Invalid signature: ${(err as Error).message}`, { status: 400 });
  }

  try {
    if (event.type === "checkout.session.completed" || event.type === "checkout.session.async_payment_succeeded") {
      const session = event.data.object as Stripe.Checkout.Session;
      if (session.payment_status !== "paid") return json({ received: true, ignored: "unpaid" });

      const userId = session.metadata?.user_id || (typeof session.client_reference_id === "string" ? session.client_reference_id : "");
      const plan = session.metadata?.plan || "";
      if (!userId || !(plan in PLAN_DAYS)) {
        console.warn("Missing user_id or plan in session metadata", session.id);
        return json({ received: true, ignored: "missing metadata" });
      }

      const supabaseAdmin = createClient(
        Deno.env.get("SUPABASE_URL")!,
        Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
      );

      const { data: existing } = await supabaseAdmin
        .from("memberships")
        .select("plan,status,expires_at")
        .eq("user_id", userId)
        .maybeSingle();

      const now = new Date();
      const existingActive = !!existing && existing.status === "active" && (
        existing.plan === "lifetime" ||
        !existing.expires_at ||
        new Date(existing.expires_at).getTime() > now.getTime()
      );

      if (existingActive && existing?.plan === "lifetime") {
        return json({ received: true, note: "already lifetime" });
      }

      const days = PLAN_DAYS[plan];
      let expiresAt: string | null = null;
      if (days !== null) {
        const baseMs = existingActive && existing?.expires_at
          ? Math.max(now.getTime(), new Date(existing.expires_at).getTime())
          : now.getTime();
        expiresAt = new Date(baseMs + days * DAY_MS).toISOString();
      }

      const customerId = typeof session.customer === "string" ? session.customer : session.customer?.id || null;
      const { error } = await supabaseAdmin.from("memberships").upsert({
        user_id: userId,
        plan,
        status: "active",
        expires_at: expiresAt,
        provider: "stripe",
        provider_customer_id: customerId,
        updated_at: now.toISOString(),
      }, { onConflict: "user_id" });

      if (error) {
        console.error("membership upsert failed:", error);
        return new Response("db error", { status: 500 });
      }
    }

    return json({ received: true });
  } catch (e) {
    console.error("stripe webhook handler error:", e);
    return new Response("webhook error", { status: 500 });
  }
});
