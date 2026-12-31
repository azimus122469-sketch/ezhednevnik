-- Ежедневник: схема базы для нового проекта Supabase.
-- Запусти целиком в Supabase: SQL Editor -> New query -> вставить -> Run.
-- Скрипт можно запускать повторно: уже созданное не пересоздаётся.

create extension if not exists pgcrypto with schema extensions;

/* ---------- таблицы ---------- */

create table if not exists public.entries (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null default auth.uid() references auth.users(id),
  date       date not null,
  col        text not null check (col in ('in','gift','alloc','real','byt','lich','auto','cout','cin','self','fam','famin')),
  amount     numeric not null check (amount >= 0),
  cur        text not null default 'UZS' check (cur in ('UZS','USD')),
  note       text default '',
  created_at timestamptz not null default now(),
  wallet     text not null default 'cash_uzs' check (wallet in ('cash_uzs','card_uzs','cash_usd','card_usd')),
  source     text not null default 'user' check (source in ('user','ai')),
  updated_at timestamptz not null default now(),
  conv_id    uuid,
  rate       numeric,
  book_rate  numeric check (book_rate is null or book_rate > 0)
);
comment on column public.entries.book_rate is 'Учётный курс (сум за $1) на момент обмена; нужен для курсовой разницы.';

create table if not exists public.settings (
  user_id        uuid primary key default auth.uid() references auth.users(id),
  start_amount   numeric not null default 0,
  start_cur      text not null default 'USD',
  base_cur       text not null default 'USD',
  rate           numeric not null default 12600,
  checks         jsonb not null default '{}'::jsonb,
  starts         jsonb not null default '{}'::jsonb,
  notify_time    text not null default '21:00',
  rate_source    text not null default 'cbu',
  pay_pct        numeric not null default 10,
  pay_base       text not null default 'all' check (pay_base in ('all','real')),
  ai_model       text not null default 'luna' check (ai_model in ('luna','terra')),
  ai_daily_limit numeric not null default 1 check (ai_daily_limit >= 0)
);

create table if not exists public.goals (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null default auth.uid() references auth.users(id),
  title      text not null,
  due        date,
  done       boolean not null default false,
  notify     boolean not null default true,
  source     text not null default 'user',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.debts (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null default auth.uid() references auth.users(id),
  kind       text not null check (kind in ('owe','owed')),
  person     text not null,
  amount     numeric not null check (amount > 0),
  cur        text not null default 'UZS' check (cur in ('UZS','USD')),
  paid       numeric not null default 0 check (paid >= 0),
  due        date,
  note       text not null default '',
  source     text not null default 'user',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.goal_steps (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null default auth.uid() references auth.users(id),
  goal_id    uuid references public.goals(id),
  debt_id    uuid references public.debts(id),
  title      text not null,
  amount     numeric check (amount is null or amount >= 0),
  cur        text check (cur is null or cur in ('UZS','USD')),
  due        date,
  done       boolean not null default false,
  done_at    timestamptz,
  pos        integer not null default 0,
  source     text not null default 'user',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.ai_tokens (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references auth.users(id),
  name         text not null default 'Помощник',
  token_hash   text not null unique,
  created_at   timestamptz not null default now(),
  last_used_at timestamptz,
  revoked_at   timestamptz
);

create table if not exists public.ai_actions (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references auth.users(id),
  token_id   uuid references public.ai_tokens(id),
  summary    text not null,
  ops        jsonb not null,
  status     text not null default 'pending' check (status in ('pending','approved','rejected','failed')),
  error      text,
  created_at timestamptz not null default now(),
  decided_at timestamptz
);

create table if not exists public.ai_chat (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null default auth.uid() references auth.users(id),
  role       text not null check (role in ('user','assistant')),
  content    text not null check (length(content) between 1 and 8000),
  action_id  uuid references public.ai_actions(id),
  created_at timestamptz not null default now()
);

create table if not exists public.ai_usage (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null references auth.users(id),
  created_at       timestamptz not null default now(),
  model            text not null,
  input_tokens     integer,
  cached_tokens    integer,
  output_tokens    integer,
  reasoning_tokens integer,
  calls            integer not null default 1,
  cost_usd         numeric
);

/* ---------- индексы ---------- */
create index if not exists entries_user_date      on public.entries (user_id, date);
create index if not exists entries_conv           on public.entries (conv_id) where conv_id is not null;
create index if not exists goals_user_due         on public.goals (user_id, due);
create index if not exists debts_user             on public.debts (user_id, created_at);
create index if not exists goal_steps_goal        on public.goal_steps (goal_id, pos);
create index if not exists goal_steps_debt_id_idx on public.goal_steps (debt_id);
create index if not exists ai_actions_user_status on public.ai_actions (user_id, status, created_at desc);
create index if not exists ai_chat_user_time      on public.ai_chat (user_id, created_at desc);
create index if not exists ai_usage_user_time     on public.ai_usage (user_id, created_at desc);

/* ---------- защита строк: каждый видит только своё ---------- */
alter table public.entries     enable row level security;
alter table public.settings    enable row level security;
alter table public.goals       enable row level security;
alter table public.debts       enable row level security;
alter table public.goal_steps  enable row level security;
alter table public.ai_tokens   enable row level security;
alter table public.ai_actions  enable row level security;
alter table public.ai_chat     enable row level security;
alter table public.ai_usage    enable row level security;

do $$
declare t text;
begin
  foreach t in array array['entries','settings','goals','debts','goal_steps'] loop
    if not exists (select 1 from pg_policies where schemaname='public' and tablename=t and policyname='own '||t) then
      execute format('create policy %I on public.%I for all to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id)', 'own '||t, t);
    end if;
  end loop;
end $$;

-- ИИ-таблицы: владелец только читает; записи создаёт сервер (ключ service_role) и функции ниже.
drop policy if exists "own ai actions read" on public.ai_actions;
create policy "own ai actions read" on public.ai_actions for select to authenticated using (auth.uid() = user_id);
drop policy if exists "own ai tokens read" on public.ai_tokens;
create policy "own ai tokens read" on public.ai_tokens for select to authenticated using (auth.uid() = user_id);
drop policy if exists "ai_usage_select_own" on public.ai_usage;
create policy "ai_usage_select_own" on public.ai_usage for select to authenticated using (auth.uid() = user_id);
drop policy if exists "own chat read" on public.ai_chat;
create policy "own chat read" on public.ai_chat for select to authenticated using (auth.uid() = user_id);
drop policy if exists "own chat user insert" on public.ai_chat;
create policy "own chat user insert" on public.ai_chat for insert to authenticated with check (auth.uid() = user_id and role = 'user');

/* ---------- функции ---------- */

-- записи, внесённые помощником, получают точное время создания (для порядка в ленте)
create or replace function public.ai_entry_clock() returns trigger
language plpgsql set search_path to '' as $$
begin
  if new.source = 'ai' then new.created_at := clock_timestamp(); end if;
  return new;
end $$;
drop trigger if exists ai_entry_clock on public.entries;
create trigger ai_entry_clock before insert on public.entries for each row execute function public.ai_entry_clock();

create or replace function public.ai_create_token(p_name text default 'Помощник') returns text
language plpgsql security definer set search_path to 'public', 'extensions' as $$
declare t text;
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  t := 'ezh_' || encode(gen_random_bytes(24), 'hex');
  insert into public.ai_tokens(user_id, name, token_hash)
  values (auth.uid(), coalesce(nullif(trim(p_name), ''), 'Помощник'), encode(digest(t, 'sha256'), 'hex'));
  return t;
end $$;

create or replace function public.ai_revoke_token(p_id uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  update public.ai_tokens set revoked_at = now()
  where id = p_id and user_id = auth.uid() and revoked_at is null;
end $$;

-- владелец одобряет или отклоняет предложение помощника; выполняется только от его имени
create or replace function public.ai_decide(p_id uuid, p_approve boolean) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare
  v_uid uuid := auth.uid();
  a public.ai_actions%rowtype;
  o jsonb; r jsonb; n int := 0; c int;
  v_t timestamptz := clock_timestamp();
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  select * into a from public.ai_actions
   where id = p_id and user_id = v_uid and status = 'pending' for update;
  if not found then raise exception 'предложение не найдено или уже обработано'; end if;

  if not p_approve then
    update public.ai_actions set status = 'rejected', decided_at = now() where id = p_id;
    return jsonb_build_object('status', 'rejected');
  end if;

  begin
    for o in select * from jsonb_array_elements(a.ops) loop
      r := coalesce(o->'row', '{}'::jsonb);
      if o->>'table' = 'entries' and o->>'op' = 'insert' then
        insert into public.entries(id, user_id, date, col, amount, cur, wallet, note, source, conv_id, rate, book_rate, created_at, updated_at)
        values (coalesce(nullif(o->>'id','')::uuid, gen_random_uuid()), v_uid,
                (r->>'date')::date, r->>'col', (r->>'amount')::numeric,
                coalesce(r->>'cur','UZS'), coalesce(r->>'wallet','cash_uzs'), coalesce(r->>'note',''),
                'ai', nullif(r->>'conv_id','')::uuid, nullif(r->>'rate','')::numeric, nullif(r->>'book_rate','')::numeric,
                v_t + make_interval(secs => n / 1000.0), v_t + make_interval(secs => n / 1000.0));
      elsif o->>'table' = 'entries' and o->>'op' = 'update' then
        update public.entries set
          date = case when r ? 'date' then (r->>'date')::date else date end,
          col = case when r ? 'col' then r->>'col' else col end,
          amount = case when r ? 'amount' then (r->>'amount')::numeric else amount end,
          cur = case when r ? 'cur' then r->>'cur' else cur end,
          wallet = case when r ? 'wallet' then r->>'wallet' else wallet end,
          note = case when r ? 'note' then r->>'note' else note end,
          rate = case when r ? 'rate' then nullif(r->>'rate','')::numeric else rate end,
          book_rate = case when r ? 'book_rate' then nullif(r->>'book_rate','')::numeric else book_rate end,
          source = 'ai', updated_at = now()
        where id = (o->>'id')::uuid and user_id = v_uid;
        get diagnostics c = row_count;
        if c = 0 then raise exception 'запись % не найдена', o->>'id'; end if;
      elsif o->>'table' = 'entries' and o->>'op' = 'delete' then
        delete from public.entries where id = (o->>'id')::uuid and user_id = v_uid;
        get diagnostics c = row_count;
        if c = 0 then raise exception 'запись % не найдена', o->>'id'; end if;
      elsif o->>'table' = 'goals' and o->>'op' = 'insert' then
        insert into public.goals(id, user_id, title, due, done, notify, source)
        values (coalesce(nullif(o->>'id','')::uuid, gen_random_uuid()), v_uid, r->>'title',
                nullif(r->>'due','')::date, coalesce((r->>'done')::boolean, false),
                coalesce((r->>'notify')::boolean, true), 'ai');
      elsif o->>'table' = 'goals' and o->>'op' = 'update' then
        update public.goals set
          title = case when r ? 'title' then r->>'title' else title end,
          due = case when r ? 'due' then nullif(r->>'due','')::date else due end,
          done = case when r ? 'done' then (r->>'done')::boolean else done end,
          notify = case when r ? 'notify' then (r->>'notify')::boolean else notify end,
          source = 'ai', updated_at = now()
        where id = (o->>'id')::uuid and user_id = v_uid;
        get diagnostics c = row_count;
        if c = 0 then raise exception 'цель % не найдена', o->>'id'; end if;
      elsif o->>'table' = 'goals' and o->>'op' = 'delete' then
        delete from public.goals where id = (o->>'id')::uuid and user_id = v_uid;
        get diagnostics c = row_count;
        if c = 0 then raise exception 'цель % не найдена', o->>'id'; end if;
      elsif o->>'table' = 'settings' and o->>'op' = 'update' then
        update public.settings set
          starts = case when r ? 'starts' then r->'starts' else starts end,
          base_cur = case when r ? 'base_cur' then r->>'base_cur' else base_cur end,
          rate = case when r ? 'rate' then (r->>'rate')::numeric else rate end,
          rate_source = case when r ? 'rate_source' then r->>'rate_source' else rate_source end,
          notify_time = case when r ? 'notify_time' then r->>'notify_time' else notify_time end,
          pay_pct = case when r ? 'pay_pct' then (r->>'pay_pct')::numeric else pay_pct end,
          pay_base = case when r ? 'pay_base' then r->>'pay_base' else pay_base end
        where user_id = v_uid;
        get diagnostics c = row_count;
        if c = 0 then raise exception 'настройки не найдены'; end if;
      else
        raise exception 'неизвестная операция: % %', o->>'op', o->>'table';
      end if;
      n := n + 1;
    end loop;
  exception when others then
    update public.ai_actions set status = 'failed', error = sqlerrm, decided_at = now() where id = p_id;
    return jsonb_build_object('status', 'failed', 'error', sqlerrm);
  end;

  update public.ai_actions set status = 'approved', decided_at = now() where id = p_id;
  return jsonb_build_object('status', 'approved', 'ops', n);
end $$;

-- вызывать функции может только вошедший пользователь
revoke execute on function public.ai_create_token(text) from public, anon;
revoke execute on function public.ai_revoke_token(uuid) from public, anon;
revoke execute on function public.ai_decide(uuid, boolean) from public, anon;
grant  execute on function public.ai_create_token(text) to authenticated;
grant  execute on function public.ai_revoke_token(uuid) to authenticated;
grant  execute on function public.ai_decide(uuid, boolean) to authenticated;

/* ---------- журнал заправок ----------
   payer: me — связан с расходом «Машина» в entries; other и kassa деньги владельца не трогают */
create table if not exists public.fuel (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null default auth.uid() references auth.users(id),
  date       date not null,
  amount     numeric not null check (amount > 0),
  cur        text not null default 'UZS' check (cur in ('UZS','USD')),
  payer      text not null default 'me' check (payer in ('me','other','kassa')),
  wallet     text check (wallet is null or wallet in ('cash_uzs','card_uzs','cash_usd','card_usd')),
  liters     numeric check (liters is null or liters > 0),
  odometer   numeric check (odometer is null or odometer > 0),
  note       text not null default '',
  entry_id   uuid references public.entries(id) on delete set null,
  source     text not null default 'user',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists fuel_user_date on public.fuel (user_id, date);
create index if not exists fuel_entry on public.fuel (entry_id) where entry_id is not null;
alter table public.fuel enable row level security;
drop policy if exists "own fuel" on public.fuel;
create policy "own fuel" on public.fuel for all to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

/* ---------- лимиты по статьям и регулярные платежи ---------- */
alter table public.settings add column if not exists budgets jsonb not null default '{}'::jsonb;
create table if not exists public.recurring (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null default auth.uid() references auth.users(id),
  title      text not null check (length(title) between 1 and 200),
  col        text not null check (col in ('in','real','byt','lich','auto')),
  amount     numeric not null check (amount > 0),
  cur        text not null default 'UZS' check (cur in ('UZS','USD')),
  wallet     text not null default 'cash_uzs' check (wallet in ('cash_uzs','card_uzs','cash_usd','card_usd')),
  day        integer not null check (day between 1 and 31),
  note       text not null default '',
  active     boolean not null default true,
  paid       jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists recurring_user on public.recurring (user_id, day);
alter table public.recurring enable row level security;
drop policy if exists "own recurring" on public.recurring;
create policy "own recurring" on public.recurring for all to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

/* ---------- имя владельца для ИИ-помощника ---------- */
alter table public.settings add column if not exists owner_name text not null default '';

-- Виды прихода: gift = подарок, alloc = «выделено мне» (в прибыль не входят). Для баз, созданных раньше.
alter table public.entries drop constraint if exists entries_col_check;
alter table public.entries add constraint entries_col_check
  check (col in ('in','gift','alloc','real','byt','lich','auto','cout','cin','self','fam','famin'));
-- Кто именно заплатил за заправку (payer = other)
alter table public.fuel add column if not exists who text not null default '';

-- ===================== Уведомления банка =====================
-- Сервер (ezh-mcp/bank) кладёт сюда текст SMS/push. В тетрадь попадает только после «Записать» в приложении.
create table if not exists public.bank_inbox (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users(id) on delete cascade,
  received_at timestamptz not null default now(),
  source      text not null default 'push' check (source in ('sms','push','manual')),
  raw         text not null,
  hash        text not null,
  parsed      jsonb not null default '{}'::jsonb,
  status      text not null default 'pending' check (status in ('pending','approved','rejected','duplicate')),
  entry_id    uuid,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create unique index if not exists bank_inbox_hash on public.bank_inbox (user_id, hash);
create index if not exists bank_inbox_user_time on public.bank_inbox (user_id, received_at desc);
alter table public.bank_inbox enable row level security;
drop policy if exists "own bank read" on public.bank_inbox;
create policy "own bank read" on public.bank_inbox for select to authenticated using (auth.uid() = user_id);
drop policy if exists "own bank decide" on public.bank_inbox;
create policy "own bank decide" on public.bank_inbox for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
drop policy if exists "own bank delete" on public.bank_inbox;
create policy "own bank delete" on public.bank_inbox for delete to authenticated using (auth.uid() = user_id);
-- вставляет только сервер (service role): политики на insert для пользователей нет

-- ===================== Семья =====================
-- Главный (владелец семьи) видит все записи участников: их приходы и расходы приходят ему в ленту.
-- Участник видит только своё. Цели, долги, платежи, настройки и прочее главного участникам не видны:
-- таблицы goals, debts, recurring, settings, fuel по-прежнему «каждый видит только своё».
-- Передача денег внутри семьи — пара записей: у отдавшего fam, у получившего famin (общий conv_id),
-- в смете семьи это не приход и не расход.
alter table public.entries add column if not exists cat  text not null default '';  -- семейная статья (у участников)
alter table public.entries add column if not exists peer uuid;                      -- кому / от кого при передаче в семье

create table if not exists public.families (
  id          uuid primary key default gen_random_uuid(),
  name        text not null default 'Наша семья',
  owner_id    uuid not null references auth.users(id),
  cats        jsonb not null default '["Продукты","Быт","Коммуналка","Транспорт","Такси","Машина","Подписки","Дети","Здоровье","Одежда","Кафе","Другое"]'::jsonb,
  created_at  timestamptz not null default now()
);
create table if not exists public.family_members (
  family_id uuid not null references public.families(id) on delete cascade,
  user_id   uuid not null references auth.users(id) on delete cascade,
  name      text not null,
  role      text not null default 'member' check (role in ('owner','member')),
  color     text not null default '#3B5BDB',
  ai_limit  numeric not null default 0.3 check (ai_limit >= 0 and ai_limit <= 5),  -- $ в день на ИИ-ввод участника
  joined_at timestamptz not null default now(),
  primary key (family_id, user_id)
);
create unique index if not exists family_members_one on public.family_members (user_id); -- человек состоит в одной семье
create table if not exists public.family_invites (
  code       text primary key,
  family_id  uuid not null references public.families(id) on delete cascade,
  email      text not null,
  created_by uuid not null references auth.users(id),
  expires_at timestamptz not null,
  used_by    uuid references auth.users(id),
  used_at    timestamptz
);
create index if not exists family_invites_email on public.family_invites (lower(email));

create or replace function public.my_family() returns uuid
language sql stable security definer set search_path to 'public' as $$
  select family_id from public.family_members where user_id = auth.uid() $$;
create or replace function public.my_family_role() returns text
language sql stable security definer set search_path to 'public' as $$
  select role from public.family_members where user_id = auth.uid() $$;
-- true, если вошедший — главный семьи, в которой состоит p_user (и это не он сам)
create or replace function public.is_family_owner_of(p_user uuid) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from public.family_members m join public.families f on f.id = m.family_id
                 where m.user_id = p_user and f.owner_id = auth.uid() and p_user <> auth.uid()) $$;
create or replace function public.auth_email() returns text
language sql stable security definer set search_path to 'public' as $$
  select lower(email) from auth.users where id = auth.uid() $$;

alter table public.families enable row level security;
alter table public.family_members enable row level security;
alter table public.family_invites enable row level security;
drop policy if exists "family read" on public.families;
create policy "family read" on public.families for select to authenticated using (id = public.my_family());
drop policy if exists "members read" on public.family_members;
create policy "members read" on public.family_members for select to authenticated using (family_id = public.my_family());
drop policy if exists "invites owner" on public.family_invites;
create policy "invites owner" on public.family_invites for select to authenticated
  using (family_id = public.my_family() and public.my_family_role() = 'owner');
-- главный читает записи участников (только читает: менять их может лишь сам участник)
drop policy if exists "family owner reads members" on public.entries;
create policy "family owner reads members" on public.entries for select to authenticated using (public.is_family_owner_of(user_id));

create or replace function public.family_create(p_name text, p_me text) returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare f uuid;
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  if public.my_family() is not null then raise exception 'Вы уже состоите в семье'; end if;
  insert into public.families(name, owner_id) values (coalesce(nullif(trim(p_name), ''), 'Наша семья'), auth.uid()) returning id into f;
  insert into public.family_members(family_id, user_id, name, role, color)
  values (f, auth.uid(), coalesce(nullif(trim(p_me), ''), 'Я'), 'owner', '#3B5BDB');
  return f;
end $$;

-- приглашение по почте: только на эту почту можно зарегистрироваться и вступить, 7 дней
create or replace function public.family_invite(p_email text) returns text
language plpgsql security definer set search_path to 'public', 'extensions' as $$
declare c text; e text := lower(trim(coalesce(p_email, '')));
begin
  if public.my_family_role() is distinct from 'owner' then raise exception 'Приглашать может только главный'; end if;
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Впишите почту человека'; end if;
  if (select count(*) from public.family_invites where family_id = public.my_family() and used_by is null and expires_at > now()) >= 10 then
    raise exception 'Слишком много открытых приглашений'; end if;
  c := upper(substr(translate(encode(gen_random_bytes(8), 'base64'), '+/=0O1Il', ''), 1, 6));
  insert into public.family_invites(code, family_id, email, created_by, expires_at)
  values (c, public.my_family(), e, auth.uid(), now() + interval '7 days');
  return c;
end $$;

-- для экрана вступления: название семьи и имя главного по приглашению на мою почту
create or replace function public.family_pending() returns table (code text, family_name text, owner_name text)
language sql stable security definer set search_path to 'public' as $$
  select i.code, f.name, m.name from public.family_invites i join public.families f on f.id = i.family_id
  join public.family_members m on m.family_id = f.id and m.role = 'owner'
  where lower(i.email) = public.auth_email() and i.used_by is null and i.expires_at > now()
  order by i.expires_at desc limit 1 $$;

create or replace function public.family_join(p_code text, p_me text) returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare i public.family_invites%rowtype; colors text[] := array['#B4478B','#0E9384','#B7791F','#7048C6','#D64545'];
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  if public.my_family() is not null then raise exception 'Вы уже состоите в семье'; end if;
  if nullif(trim(coalesce(p_code, '')), '') is null then
    select * into i from public.family_invites where lower(email) = public.auth_email() and used_by is null and expires_at > now()
      order by expires_at desc limit 1 for update;
  else
    select * into i from public.family_invites where code = upper(replace(trim(p_code), '-', '')) for update;
  end if;
  if not found or i.used_by is not null or i.expires_at < now() then raise exception 'Приглашение не найдено или устарело'; end if;
  if lower(i.email) is distinct from public.auth_email() then raise exception 'Это приглашение для другой почты'; end if;
  update public.family_invites set used_by = auth.uid(), used_at = now() where code = i.code;
  insert into public.family_members(family_id, user_id, name, role, color)
  values (i.family_id, auth.uid(), coalesce(nullif(trim(p_me), ''), 'Участник'), 'member',
          colors[1 + (select count(*) from public.family_members where family_id = i.family_id) % 5]);
  return i.family_id;
end $$;

create or replace function public.family_leave() returns void
language plpgsql security definer set search_path to 'public' as $$
declare f uuid := public.my_family();
begin
  if f is null then return; end if;
  if public.my_family_role() = 'owner' then
    if exists (select 1 from public.family_members where family_id = f and user_id <> auth.uid()) then
      raise exception 'Сначала уберите участников: главный выходит последним';
    end if;
    delete from public.families where id = f;
  else
    delete from public.family_members where family_id = f and user_id = auth.uid();
  end if;
end $$;

create or replace function public.family_remove(p_user uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if public.my_family_role() is distinct from 'owner' then raise exception 'Убирать может только главный'; end if;
  if p_user = auth.uid() then raise exception 'Себя убрать нельзя'; end if;
  delete from public.family_members where family_id = public.my_family() and user_id = p_user;
end $$;

create or replace function public.family_set(p_name text default null, p_cats jsonb default null) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if public.my_family_role() is distinct from 'owner' then raise exception 'Менять настройки семьи может только главный'; end if;
  update public.families set
    name = coalesce(nullif(trim(p_name), ''), name),
    cats = case when p_cats is not null and jsonb_typeof(p_cats) = 'array' and jsonb_array_length(p_cats) between 1 and 30 then p_cats else cats end
  where id = public.my_family();
end $$;

create or replace function public.family_set_member(p_user uuid, p_name text default null, p_ai_limit numeric default null) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if public.my_family_role() is distinct from 'owner' then raise exception 'Менять участников может только главный'; end if;
  update public.family_members set
    name = coalesce(nullif(trim(p_name), ''), name),
    ai_limit = case when p_ai_limit is null then ai_limit else least(greatest(p_ai_limit, 0), 5) end
  where family_id = public.my_family() and user_id = p_user;
end $$;

-- передача денег члену семьи: запись «Отдано» у меня и «Получено» у него, одним действием
create or replace function public.family_transfer(p_to uuid, p_amount numeric, p_wallet text, p_date date, p_note text default '') returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare f uuid := public.my_family(); c text; k uuid := gen_random_uuid(); me_name text; to_name text; e uuid := gen_random_uuid();
begin
  if f is null then raise exception 'Вы не в семье'; end if;
  if p_to = auth.uid() or not exists (select 1 from public.family_members where family_id = f and user_id = p_to) then
    raise exception 'Получатель не из вашей семьи'; end if;
  if not (p_amount > 0) then raise exception 'Сумма должна быть больше нуля'; end if;
  if p_wallet not in ('cash_uzs','card_uzs','cash_usd','card_usd') then raise exception 'Неизвестный кошелёк'; end if;
  c := case when p_wallet like '%usd' then 'USD' else 'UZS' end;
  select name into me_name from public.family_members where user_id = auth.uid();
  select name into to_name from public.family_members where user_id = p_to;
  insert into public.entries(id, user_id, date, col, amount, cur, wallet, note, source, conv_id, peer)
  values (e, auth.uid(), coalesce(p_date, current_date), 'fam', p_amount, c, p_wallet,
          left('Передано: ' || to_name || case when coalesce(p_note,'') <> '' then ' · ' || p_note else '' end, 300), 'user', k, p_to);
  insert into public.entries(user_id, date, col, amount, cur, wallet, note, source, conv_id, peer)
  values (p_to, coalesce(p_date, current_date), 'famin', p_amount, c, case when c = 'USD' then 'cash_usd' else 'cash_uzs' end,
          left('Получено от: ' || me_name || case when coalesce(p_note,'') <> '' then ' · ' || p_note else '' end, 300), 'user', k, auth.uid());
  return e;
end $$;
-- отменить передачу: удаляются обе записи пары (может любой из двоих)
create or replace function public.family_transfer_delete(p_conv uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not exists (select 1 from public.entries where conv_id = p_conv and user_id = auth.uid() and col in ('fam','famin')) then
    raise exception 'Передача не найдена'; end if;
  delete from public.entries where conv_id = p_conv and col in ('fam','famin');
end $$;

-- для участника: курс главного (курс задаёт только главный)
create or replace function public.family_owner_rate() returns table (rate numeric, rate_source text)
language sql stable security definer set search_path to 'public' as $$
  select s.rate, s.rate_source from public.settings s join public.families f on f.owner_id = s.user_id
  where f.id = public.my_family() $$;
-- для участника: сколько семья потратила за месяц (только сумма, без разбивки по людям)
create or replace function public.family_spent(p_ym text) returns table (uzs numeric, usd numeric)
language sql stable security definer set search_path to 'public' as $$
  select coalesce(sum(e.amount) filter (where e.cur = 'UZS'), 0), coalesce(sum(e.amount) filter (where e.cur = 'USD'), 0)
  from public.entries e join public.family_members m on m.user_id = e.user_id and m.family_id = public.my_family()
  where to_char(e.date, 'YYYY-MM') = p_ym and e.col in ('real','byt','lich','auto') $$;

-- регистрация закрыта, кроме почт, которые главный пригласил в семью
create or replace function public.block_new_signups() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  if exists (select 1 from public.family_invites i where lower(i.email) = lower(new.email) and i.used_by is null and i.expires_at > now()) then
    return new;
  end if;
  raise exception 'Регистрация закрыта';
end $$;
drop trigger if exists block_new_signups on auth.users;
create trigger block_new_signups before insert on auth.users for each row execute function public.block_new_signups();

revoke execute on function public.my_family(), public.my_family_role(), public.is_family_owner_of(uuid), public.auth_email(),
  public.family_create(text,text), public.family_invite(text), public.family_pending(), public.family_join(text,text),
  public.family_leave(), public.family_remove(uuid), public.family_set(text,jsonb), public.family_set_member(uuid,text,numeric),
  public.family_transfer(uuid,numeric,text,date,text), public.family_transfer_delete(uuid), public.family_owner_rate(),
  public.family_spent(text), public.block_new_signups() from public, anon;
grant execute on function public.my_family(), public.my_family_role(), public.is_family_owner_of(uuid), public.auth_email(),
  public.family_create(text,text), public.family_invite(text), public.family_pending(), public.family_join(text,text),
  public.family_leave(), public.family_remove(uuid), public.family_set(text,jsonb), public.family_set_member(uuid,text,numeric),
  public.family_transfer(uuid,numeric,text,date,text), public.family_transfer_delete(uuid), public.family_owner_rate(),
  public.family_spent(text) to authenticated;

-- ---------- Общая касса семьи (в рабочей базе с 20.12.2026, миграция family_kassa) ----------
-- Одна общая касса на семью: кто сколько положил, кто сколько взял и на что, пересчёт.
-- Видят все члены семьи. Записывают все члены семьи (через функции ниже); пересчёт — только главный.
-- Удалить запись может тот, кто её внёс, или главный. С личными тетрадями касса не связана.
create table if not exists public.family_kassa (
  id         uuid primary key default gen_random_uuid(),
  family_id  uuid not null references public.families(id) on delete cascade,
  date       date not null default current_date,
  kind       text not null check (kind in ('in','out','fix')),
  amount     numeric not null check (amount <> 0 and abs(amount) <= 1e13 and (kind = 'fix' or amount > 0)),
  cur        text not null check (cur in ('UZS','USD')),
  who_user   uuid references auth.users(id) on delete set null,
  who_name   text not null default '' check (length(who_name) <= 60),
  cat        text not null default '' check (length(cat) <= 40),
  note       text not null default '' check (length(note) <= 300),
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now()
);
create index if not exists family_kassa_fam_date on public.family_kassa (family_id, date desc, created_at desc);
alter table public.family_kassa enable row level security;
drop policy if exists "kassa read" on public.family_kassa;
create policy "kassa read" on public.family_kassa for select to authenticated using (family_id = public.my_family());

create or replace function public.family_kassa_add(p_kind text, p_amount numeric, p_cur text, p_date date,
  p_who_user uuid default null, p_who_name text default '', p_cat text default '', p_note text default '') returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare f uuid := public.my_family(); nm text; k uuid := gen_random_uuid();
begin
  if f is null then raise exception 'Вы не в семье'; end if;
  if p_kind not in ('in','out','fix') then raise exception 'Неизвестный вид записи'; end if;
  if p_cur not in ('UZS','USD') then raise exception 'Валюта: сум или доллар'; end if;
  if p_kind = 'fix' then
    if public.my_family_role() is distinct from 'owner' then raise exception 'Пересчитывать кассу может только главный'; end if;
    if p_amount is null or p_amount = 0 then raise exception 'Разница пересчёта не может быть нулём'; end if;
  elsif not (p_amount > 0) then raise exception 'Сумма должна быть больше нуля';
  end if;
  if p_who_user is not null then
    select name into nm from public.family_members where family_id = f and user_id = p_who_user;
    if nm is null then raise exception 'Этого человека нет в семье'; end if;
  else
    nm := left(trim(coalesce(p_who_name, '')), 60);
    if p_kind <> 'fix' and nm = '' then raise exception 'Укажите, кто положил или взял'; end if;
  end if;
  if p_kind = 'out' and trim(coalesce(p_cat, '')) = '' then raise exception 'Выберите, на что ушли деньги'; end if;
  insert into public.family_kassa(id, family_id, date, kind, amount, cur, who_user, who_name, cat, note, created_by)
  values (k, f, coalesce(p_date, current_date), p_kind, p_amount, p_cur, p_who_user, nm,
          case when p_kind = 'out' then left(trim(p_cat), 40) else '' end, left(trim(coalesce(p_note, '')), 300), auth.uid());
  return k;
end $$;

create or replace function public.family_kassa_delete(p_id uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  delete from public.family_kassa
  where id = p_id and family_id = public.my_family()
    and (created_by = auth.uid() or public.my_family_role() = 'owner');
  if not found then raise exception 'Запись не найдена или удалить её может только тот, кто внёс, или главный'; end if;
end $$;

revoke execute on function public.family_kassa_add(text,numeric,text,date,uuid,text,text,text), public.family_kassa_delete(uuid) from public, anon;
grant execute on function public.family_kassa_add(text,numeric,text,date,uuid,text,text,text), public.family_kassa_delete(uuid) to authenticated;

-- ---------- Общая касса семьи v2 (песочница; в рабочую базу ещё не выложено) ----------
-- Касса — сумма остатков кошельков, которые каждый член семьи сам решил показывать.
-- kassa_wallets: null — по умолчанию (у главного ничего, у участника все кошельки); массив — свой выбор.
alter table public.settings add column if not exists kassa_wallets jsonb
  check (kassa_wallets is null or jsonb_typeof(kassa_wallets) = 'array');

-- Остатки показанных кошельков всех членов моей семьи. Только остатки: записи чужих людей не отдаются.
create or replace function public.family_balances()
returns table(user_id uuid, wallet text, balance numeric)
language sql stable security definer set search_path to 'public' as $$
  with fm as (
    select m.user_id, m.role from public.family_members m
    where m.family_id = public.my_family() and public.my_family() is not null
  ), shown as (
    select fm.user_id, w.wallet, coalesce((s.starts ->> w.wallet)::numeric, 0) as start
    from fm
    left join public.settings s on s.user_id = fm.user_id
    cross join (values ('cash_uzs'),('card_uzs'),('cash_usd'),('card_usd')) as w(wallet)
    where case when s.kassa_wallets is null then fm.role <> 'owner'
               else s.kassa_wallets ? w.wallet end
  )
  select sh.user_id, sh.wallet,
         sh.start + coalesce((select sum(case when e.col in ('in','gift','alloc','cin','famin') then e.amount else -e.amount end)
                              from public.entries e where e.user_id = sh.user_id and e.wallet = sh.wallet), 0)
  from shown sh
$$;
revoke execute on function public.family_balances() from public, anon;
grant execute on function public.family_balances() to authenticated;

-- ---------- Голосовой помощник (31.12; в рабочую базу ещё не выложено, только по «Выкатить») ----------
-- Ключи ИИ пользователя. Клиент их не читает: пишет через ai_key_set, видит только хвост через ai_key_list.
-- Читает ключ только сервер (функция ezh-mcp, сервисная роль).
create table if not exists public.ai_keys (
  user_id uuid not null references auth.users(id) on delete cascade,
  provider text not null check (provider in ('gemini','groq','openrouter','mistral','cerebras','openai')),
  secret text not null check (length(secret) between 10 and 400),
  hint text not null default '',
  updated_at timestamptz not null default now(),
  primary key (user_id, provider)
);
alter table public.ai_keys enable row level security;
-- политик нет: ни anon, ни authenticated строки не видят и не меняют напрямую
revoke all on table public.ai_keys from public, anon, authenticated;

create or replace function public.ai_key_set(p_provider text, p_key text)
returns void language plpgsql security definer set search_path to 'public' as $$
declare k text := btrim(coalesce(p_key, ''));
begin
  if auth.uid() is null then raise exception 'Нужен вход'; end if;
  if p_provider not in ('gemini','groq','openrouter','mistral','cerebras','openai') then raise exception 'Неизвестный поставщик'; end if;
  if k = '' then delete from public.ai_keys where user_id = auth.uid() and provider = p_provider; return; end if;
  if length(k) < 10 or length(k) > 400 or k ~ '\s' then raise exception 'Ключ не похож на настоящий'; end if;
  insert into public.ai_keys(user_id, provider, secret, hint, updated_at)
  values (auth.uid(), p_provider, k, '…' || right(k, 4), now())
  on conflict (user_id, provider) do update set secret = excluded.secret, hint = excluded.hint, updated_at = now();
end $$;

create or replace function public.ai_key_list()
returns table(provider text, hint text, updated_at timestamptz)
language sql stable security definer set search_path to 'public' as $$
  select k.provider, k.hint, k.updated_at from public.ai_keys k where k.user_id = auth.uid()
$$;
revoke execute on function public.ai_key_set(text,text), public.ai_key_list() from public, anon;
grant execute on function public.ai_key_set(text,text), public.ai_key_list() to authenticated;

-- манера общения (промпт пользователя) и голос помощника
alter table public.settings add column if not exists ai_style text not null default '' check (length(ai_style) <= 1500);
alter table public.settings add column if not exists ai_voice text not null default 'young' check (ai_voice in ('young','ring','soft'));
alter table public.settings add column if not exists ai_paid boolean not null default true;
