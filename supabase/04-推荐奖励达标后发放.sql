-- 客记 · 推荐奖励达标后发放（Supabase）
-- 运行顺序：01-会员权限.sql → 02-试用与推荐奖励.sql → 03-账号数据云同步.sql → 本文件。
--
-- 规则变更（覆盖 02 中“绑定成功立即发奖励”的逻辑）：
-- 1. 好友绑定推荐码后，推荐关系状态为 pending（待达标），此时推荐人不会立刻获得会员；
-- 2. App 每天打开/登录时自动调用 record_daily_activity() 记录当天为“签到/使用 1 天”；
-- 3. 被推荐人累计使用满 7 个不同日期（累计 7 天，不要求连续）后，自动给推荐人 +30 天专业版会员，
--    推荐关系状态改为 rewarded（或推荐人已是终身会员时记为 referrer_lifetime）；
-- 4. 若绑定推荐码时被推荐人已经累计使用满 7 天，会立即结算发放；
-- 5. 其余限制不变：不能绑定自己的推荐码、每个账号只能绑定一次、仅新注册 7 天内的账号可绑定。

alter table public.referrals add column if not exists rewarded_at timestamptz;

-- 每日活跃 / 签到记录表
create table if not exists public.user_activity_days (
  user_id uuid not null references auth.users(id) on delete cascade,
  day date not null,
  created_at timestamptz not null default now(),
  primary key (user_id, day)
);

alter table public.user_activity_days enable row level security;

drop policy if exists "user_activity_select_own" on public.user_activity_days;
create policy "user_activity_select_own" on public.user_activity_days
  for select to authenticated
  using (auth.uid() = user_id);

grant select on public.user_activity_days to authenticated;
-- 只允许通过下面的 security definer 函数写入活跃日期，登录用户不能直接伪造

-- ============================================================
-- 内部结算函数：被推荐人累计活跃满 7 天后，给推荐人加 30 天
-- ============================================================
create or replace function public.settle_referral_if_qualified(p_referred uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_ref public.referrals%rowtype;
  v_days int := 0;
  v_referrer uuid;
  v_mem public.memberships%rowtype;
  v_base timestamptz;
  v_status text;
begin
  select * into v_ref
  from public.referrals
  where referred_id = p_referred and status = 'pending'
  for update;

  if not found then
    return jsonb_build_object('settled', false, 'active_days', 0);
  end if;

  select count(distinct day) into v_days
  from public.user_activity_days
  where user_id = p_referred;

  if v_days < 7 then
    return jsonb_build_object('settled', false, 'active_days', v_days);
  end if;

  v_referrer := v_ref.referrer_id;

  select * into v_mem from public.memberships where user_id = v_referrer for update;
  if not found then
    insert into public.memberships (user_id, plan, status, expires_at, provider, updated_at)
    values (v_referrer, 'monthly', 'active', now() + interval '30 days', 'referral', now());
    v_status := 'rewarded';
  elsif v_mem.status = 'active' and (v_mem.plan = 'lifetime' or v_mem.expires_at is null) then
    v_status := 'referrer_lifetime';
  else
    v_base := greatest(
      now(),
      case when v_mem.status = 'active' and v_mem.expires_at is not null then v_mem.expires_at else now() end
    );
    update public.memberships
    set plan = case when v_mem.status = 'active' and v_mem.plan in ('monthly', 'yearly') then v_mem.plan else 'monthly' end,
        status = 'active',
        expires_at = v_base + interval '30 days',
        provider = case when v_mem.provider = 'trial' then 'referral' else coalesce(v_mem.provider, 'referral') end,
        updated_at = now()
    where user_id = v_referrer;
    v_status := 'rewarded';
  end if;

  update public.referrals set status = v_status, rewarded_at = now() where id = v_ref.id;

  return jsonb_build_object('settled', true, 'status', v_status, 'active_days', v_days);
end;
$$;
revoke all on function public.settle_referral_if_qualified(uuid) from public, anon, authenticated;

-- ============================================================
-- 绑定推荐码：只登记 pending，不立即发奖励
-- ============================================================
create or replace function public.apply_referral_code(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_code text := upper(regexp_replace(coalesce(p_code, ''), '\s+', '', 'g'));
  v_referrer uuid;
  v_created timestamptz;
  v_settle jsonb;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'message', '请先登录账号');
  end if;
  if v_code = '' then
    return jsonb_build_object('ok', false, 'message', '请输入推荐码');
  end if;

  select user_id into v_referrer from public.referral_codes where code = v_code;
  if v_referrer is null then
    return jsonb_build_object('ok', false, 'message', '推荐码无效，请检查是否输入正确');
  end if;
  if v_referrer = v_uid then
    return jsonb_build_object('ok', false, 'message', '不能使用自己的推荐码');
  end if;
  if exists (select 1 from public.referrals where referred_id = v_uid) then
    return jsonb_build_object('ok', false, 'message', '你已经使用过推荐码');
  end if;

  select created_at into v_created from auth.users where id = v_uid;
  if v_created is not null and v_created < now() - interval '7 days' then
    return jsonb_build_object('ok', false, 'message', '仅新注册 7 天内的账号可以使用推荐码');
  end if;

  insert into public.referrals (referrer_id, referred_id, code, status)
  values (v_referrer, v_uid, v_code, 'pending');

  -- 如果绑定前已经累计使用满 7 天，则立即结算
  v_settle := public.settle_referral_if_qualified(v_uid);
  if coalesce((v_settle->>'settled')::boolean, false) then
    return jsonb_build_object(
      'ok', true,
      'message', case when v_settle->>'status' = 'referrer_lifetime'
        then '推荐码已绑定，推荐人已是终身会员'
        else '推荐码已绑定，你已累计使用满 7 天，推荐人获得 30 天专业版会员' end
    );
  end if;

  return jsonb_build_object('ok', true, 'message', '推荐码已绑定，累计使用 App 满 7 天后推荐人获得 30 天专业版会员');
exception
  when unique_violation then
    return jsonb_build_object('ok', false, 'message', '你已经使用过推荐码');
end;
$$;
revoke all on function public.apply_referral_code(text) from public, anon;
grant execute on function public.apply_referral_code(text) to authenticated;

-- ============================================================
-- 每日签到 / 活跃记录（App 每天打开登录自动调用）
-- ============================================================
create or replace function public.record_daily_activity()
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_days int := 0;
  v_settle jsonb;
  v_msg text := '';
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'message', '请先登录');
  end if;

  insert into public.user_activity_days (user_id, day)
  values (v_uid, (now() at time zone 'utc')::date)
  on conflict (user_id, day) do nothing;

  select count(distinct day) into v_days from public.user_activity_days where user_id = v_uid;

  v_settle := public.settle_referral_if_qualified(v_uid);
  if coalesce((v_settle->>'settled')::boolean, false) then
    v_msg := case when v_settle->>'status' = 'referrer_lifetime'
      then '你已累计使用满 7 天，推荐人已是终身会员'
      else '你已累计使用满 7 天，推荐人获得 30 天专业版会员' end;
  end if;

  return jsonb_build_object(
    'ok', true,
    'active_days', v_days,
    'referral_rewarded', coalesce((v_settle->>'settled')::boolean, false),
    'message', v_msg
  );
end;
$$;
revoke all on function public.record_daily_activity() from public, anon;
grant execute on function public.record_daily_activity() to authenticated;
