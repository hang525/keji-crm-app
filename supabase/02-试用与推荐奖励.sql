-- 客记 · 新用户 30 天免费体验 + 推荐码/二维码奖励（Supabase）
-- 使用方法：在 Supabase SQL Editor 中，先运行 01-会员权限.sql，再粘贴本文件全部内容并 Run。
--
-- 功能说明：
-- 1. 新用户注册（auth.users 新增）时，自动写入 30 天专业版体验会员（provider = trial）；
-- 2. 每个登录用户可以通过 RPC 获取自己的唯一推荐码；
-- 3. 新注册 7 天内的账号可以绑定一次好友的推荐码（不能绑定自己的、不能重复绑定）；
-- 4. 绑定成功后，推荐人的会员有效期 +30 天（终身会员不重复叠加，只记录推荐关系）；
-- 5. 客户端在会员中心展示推荐码/二维码、邀请人数和累计奖励月数。

-- ============================================================
-- 1. 推荐码与推荐关系表
-- ============================================================
create table if not exists public.referral_codes (
  user_id uuid primary key references auth.users(id) on delete cascade,
  code text unique not null,
  created_at timestamptz not null default now()
);

create table if not exists public.referrals (
  id uuid primary key default gen_random_uuid(),
  referrer_id uuid not null references auth.users(id) on delete cascade,
  referred_id uuid not null unique references auth.users(id) on delete cascade,
  code text not null,
  status text not null default 'rewarded',
  created_at timestamptz not null default now()
);

create index if not exists referrals_referrer_idx on public.referrals (referrer_id);

alter table public.referral_codes enable row level security;
alter table public.referrals enable row level security;

drop policy if exists "referral_codes_select_own" on public.referral_codes;
create policy "referral_codes_select_own" on public.referral_codes
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "referrals_select_involved" on public.referrals;
create policy "referrals_select_involved" on public.referrals
  for select to authenticated using (auth.uid() = referrer_id or auth.uid() = referred_id);

grant select on public.referral_codes, public.referrals to authenticated;
-- 注意：只开放 SELECT；写入只通过下面的 security definer 函数，避免用户伪造推荐关系或刷会员。

-- ============================================================
-- 2. 新用户注册自动开通 30 天专业版体验
-- ============================================================
create or replace function public.handle_new_user_membership()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.memberships (user_id, plan, status, expires_at, provider, updated_at)
  values (new.id, 'monthly', 'active', now() + interval '30 days', 'trial', now())
  on conflict (user_id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_membership on auth.users;
create trigger on_auth_user_created_membership
  after insert on auth.users
  for each row execute function public.handle_new_user_membership();

-- 客户端兜底：如果某个账号没有会员记录，调用一次补发 30 天体验（已有记录不会改动）
create or replace function public.ensure_trial_membership()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'message', '请先登录');
  end if;
  insert into public.memberships (user_id, plan, status, expires_at, provider, updated_at)
  values (v_uid, 'monthly', 'active', now() + interval '30 days', 'trial', now())
  on conflict (user_id) do nothing;
  return jsonb_build_object('ok', true);
end;
$$;
revoke all on function public.ensure_trial_membership() from public, anon;
grant execute on function public.ensure_trial_membership() to authenticated;

-- ============================================================
-- 3. 获取 / 创建我的推荐码
-- ============================================================
create or replace function public.get_or_create_referral_code()
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_code text;
  v_try int := 0;
begin
  if v_uid is null then
    return jsonb_build_object('error', '请先登录');
  end if;

  select code into v_code from public.referral_codes where user_id = v_uid;
  if v_code is null then
    loop
      v_try := v_try + 1;
      v_code := 'KJ' || upper(substr(md5(v_uid::text || ':' || v_try::text || ':' || clock_timestamp()::text), 1, 6));
      begin
        insert into public.referral_codes (user_id, code) values (v_uid, v_code);
        exit;
      exception when unique_violation then
        if v_try >= 10 then
          raise;
        end if;
      end;
    end loop;
    select code into v_code from public.referral_codes where user_id = v_uid;
  end if;

  return jsonb_build_object('code', v_code);
end;
$$;
revoke all on function public.get_or_create_referral_code() from public, anon;
grant execute on function public.get_or_create_referral_code() to authenticated;

-- ============================================================
-- 4. 绑定推荐码，并给推荐人 +30 天专业版会员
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
  v_ref public.memberships%rowtype;
  v_base timestamptz;
  v_status text := 'rewarded';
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

  -- 仅新注册 7 天内的账号可以绑定推荐码，防止老账号事后补绑刷奖励
  select created_at into v_created from auth.users where id = v_uid;
  if v_created is not null and v_created < now() - interval '7 days' then
    return jsonb_build_object('ok', false, 'message', '仅新注册 7 天内的账号可以使用推荐码');
  end if;

  -- 给推荐人加 30 天会员（已过期/未开通则从现在起算；有效月卡/年卡在原到期时间上顺延；终身会员不叠加）
  select * into v_ref from public.memberships where user_id = v_referrer for update;
  if not found then
    insert into public.memberships (user_id, plan, status, expires_at, provider, updated_at)
    values (v_referrer, 'monthly', 'active', now() + interval '30 days', 'referral', now());
    v_status := 'rewarded';
  elsif v_ref.status = 'active' and (v_ref.plan = 'lifetime' or v_ref.expires_at is null) then
    v_status := 'referrer_lifetime';
  else
    v_base := greatest(
      now(),
      case when v_ref.status = 'active' and v_ref.expires_at is not null then v_ref.expires_at else now() end
    );
    update public.memberships
    set plan = case when v_ref.status = 'active' and v_ref.plan in ('monthly', 'yearly') then v_ref.plan else 'monthly' end,
        status = 'active',
        expires_at = v_base + interval '30 days',
        provider = case when v_ref.provider = 'trial' then 'referral' else coalesce(v_ref.provider, 'referral') end,
        updated_at = now()
    where user_id = v_referrer;
    v_status := 'rewarded';
  end if;

  insert into public.referrals (referrer_id, referred_id, code, status)
  values (v_referrer, v_uid, v_code, v_status);

  return jsonb_build_object(
    'ok', true,
    'message', case when v_status = 'referrer_lifetime'
      then '推荐码已绑定，推荐人已是终身会员'
      else '推荐码已绑定，推荐人获得 30 天专业版会员' end
  );
exception
  when unique_violation then
    return jsonb_build_object('ok', false, 'message', '你已经使用过推荐码');
end;
$$;
revoke all on function public.apply_referral_code(text) from public, anon;
grant execute on function public.apply_referral_code(text) to authenticated;

-- ============================================================
-- 5. 给运行本脚本前已存在、但还没有会员记录的账号补发一次 30 天体验
-- ============================================================
insert into public.memberships (user_id, plan, status, expires_at, provider, updated_at)
select u.id, 'monthly', 'active', now() + interval '30 days', 'trial', now()
from auth.users u
left join public.memberships m on m.user_id = u.id
where m.user_id is null
on conflict (user_id) do nothing;
