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
