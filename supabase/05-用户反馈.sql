-- 客记 · 用户反馈表（Supabase）
-- 在 01-会员权限.sql 之后运行即可（与 02/03/04 无依赖）；建议按顺序运行 01 → 02 → 03 → 04 → 05。
--
-- 说明：
-- 1. 允许未登录（anon）和已登录（authenticated）用户提交反馈，方便登录前遇到问题也能反馈；
-- 2. 不开放 SELECT / UPDATE / DELETE 给客户端，避免用户读取其他人的反馈；
-- 3. 运营者在 Supabase Dashboard → Table Editor → feedback 查看、筛选和处理反馈。

create table if not exists public.feedback (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete set null,
  type text not null default 'issue' check (type in ('issue', 'feature', 'other')),
  content text not null check (char_length(content) between 1 and 2000),
  contact text,
  page text,
  app_version text,
  device_info text,
  status text not null default 'new' check (status in ('new', 'reviewing', 'resolved', 'closed')),
  created_at timestamptz not null default now()
);

create index if not exists feedback_created_idx on public.feedback (created_at desc);
create index if not exists feedback_status_idx on public.feedback (status);

alter table public.feedback enable row level security;

drop policy if exists "feedback_insert_public" on public.feedback;
create policy "feedback_insert_public" on public.feedback
  for insert to anon, authenticated
  with check (true);

grant insert on public.feedback to anon, authenticated;
-- 注意：只授予 INSERT 权限，不创建 SELECT/UPDATE/DELETE 策略；
-- 运营者可在 Supabase 后台（service_role）查看和处理反馈。

-- 可选：按类型/状态统计反馈数量（在 SQL Editor 中运行查看）
-- select type, status, count(*) from public.feedback group by type, status order by count(*) desc;
