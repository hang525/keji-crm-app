-- 客记 · 会员权限数据表（Supabase）
-- 使用方法：打开 Supabase 项目 → 左侧 SQL Editor → 粘贴全部内容 → Run。
--
-- 说明：
-- 1. 会员状态绑定在 auth.users 的邮箱账号上；
-- 2. 登录用户只能 SELECT 自己的会员记录（RLS），不能自己修改/伪造；
-- 3. 只有 service_role（Stripe webhook Edge Function / SQL Editor）可以写入。

create table if not exists public.memberships (
  user_id uuid primary key references auth.users(id) on delete cascade,
  plan text not null default 'free' check (plan in ('free', 'monthly', 'yearly', 'lifetime')),
  status text not null default 'inactive' check (status in ('active', 'inactive', 'expired', 'canceled')),
  expires_at timestamptz,
  provider text,
  provider_customer_id text,
  updated_at timestamptz not null default now()
);

create index if not exists memberships_status_idx on public.memberships (status);

alter table public.memberships enable row level security;

drop policy if exists "memberships_select_own" on public.memberships;
create policy "memberships_select_own" on public.memberships
  for select to authenticated
  using (auth.uid() = user_id);

-- 注意：这里故意不创建 insert / update / delete 策略，
-- 这样普通登录用户无法直接改自己的会员状态，只能由服务端 webhook 写入。

-- ============================================================
-- 测试用：没有接 Stripe 前，可手动给自己的邮箱开通专业版
-- 把下面的 you@example.com 换成你在 App 里注册登录的邮箱，然后运行。
-- ============================================================
-- insert into public.memberships (user_id, plan, status, expires_at, provider, updated_at)
-- select id, 'yearly', 'active', now() + interval '365 days', 'manual', now()
-- from auth.users where email = 'you@example.com'
-- on conflict (user_id) do update
-- set plan = excluded.plan, status = 'active', expires_at = excluded.expires_at,
--     provider = 'manual', updated_at = now();

-- 给某个邮箱开通终身卡：
-- insert into public.memberships (user_id, plan, status, expires_at, provider, updated_at)
-- select id, 'lifetime', 'active', null, 'manual', now()
-- from auth.users where email = 'you@example.com'
-- on conflict (user_id) do update
-- set plan = 'lifetime', status = 'active', expires_at = null,
--     provider = 'manual', updated_at = now();

-- 取消/降级某邮箱回免费版：
-- update public.memberships set plan = 'free', status = 'inactive', expires_at = null, updated_at = now()
-- where user_id = (select id from auth.users where email = 'you@example.com');
