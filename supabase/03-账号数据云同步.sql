-- 客记 · 账号数据云同步（Supabase）
-- 在 01-会员权限.sql 之后运行；如果使用新用户体验与推荐奖励，请按顺序运行 01 → 02 → 03 → 04。
--
-- 作用：
-- 1. 每个登录账号（auth.users.id）在 public.user_data 中有一条独立的数据记录；
-- 2. 通过 RLS 限制：登录用户只能读写自己的数据，换账号看不到别人的数据；
-- 3. App 登录后会自动拉取该账号云端数据并合并，之后每次修改会自动防抖上传；
-- 4. 换设备登录同一账号时，会自动从云端恢复客户、沟通记录、待办、回收站、来源/账号等数据。

create table if not exists public.user_data (
  user_id uuid primary key references auth.users(id) on delete cascade,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

alter table public.user_data enable row level security;

drop policy if exists "user_data_select_own" on public.user_data;
create policy "user_data_select_own" on public.user_data
  for select to authenticated
  using (auth.uid() = user_id);

drop policy if exists "user_data_insert_own" on public.user_data;
create policy "user_data_insert_own" on public.user_data
  for insert to authenticated
  with check (auth.uid() = user_id);

drop policy if exists "user_data_update_own" on public.user_data;
create policy "user_data_update_own" on public.user_data
  for update to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "user_data_delete_own" on public.user_data;
create policy "user_data_delete_own" on public.user_data
  for delete to authenticated
  using (auth.uid() = user_id);

grant select, insert, update, delete on public.user_data to authenticated;
