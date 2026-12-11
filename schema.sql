-- 점심식사 초대장: Supabase SQL Editor에 통째로 붙여넣고 Run 하세요.

-- 1) 좌석 테이블: 좌석 번호(1~4)가 PK라서 한 자리에 두 명이 앉을 수 없음
create table if not exists public.seats (
  seat       int primary key check (seat between 1 and 4),
  name       text not null check (char_length(btrim(name)) between 1 and 10),
  created_at timestamptz not null default now()
);
create unique index if not exists seats_name_key on public.seats (name);

-- 2) RLS: 누구나 읽기만 가능. 직접 insert/update/delete는 막고 아래 함수로만 등록
alter table public.seats enable row level security;
grant usage on schema public to anon, authenticated;
grant select on public.seats to anon, authenticated;
drop policy if exists "seats are readable" on public.seats;
create policy "seats are readable" on public.seats for select using (true);

-- 3) 자리 잡기: 빈 자리 중 가장 앞 번호를 원자적으로 차지
--    같은 이름으로 다시 등록하면 원래 자리 번호를 돌려줌. 꽉 차면 0.
create or replace function public.claim_seat(p_name text)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text := btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
  s int;
begin
  if char_length(v_name) < 1 or char_length(v_name) > 10 then
    raise exception 'invalid name';
  end if;

  select seat into s from seats where name = v_name;
  if found then return s; end if;

  for s in 1..4 loop
    begin
      insert into seats (seat, name) values (s, v_name);
      return s;
    exception when unique_violation then
      -- 동시에 같은 이름이 들어온 경우 그 자리 반환, 아니면 다음 자리 시도
      if exists (select 1 from seats where name = v_name) then
        return (select seat from seats where name = v_name);
      end if;
    end;
  end loop;

  return 0;
end;
$$;

revoke all on function public.claim_seat(text) from public;
grant execute on function public.claim_seat(text) to anon, authenticated;

-- 4) 실시간 구독 켜기 (다른 사람이 앉으면 바로 화면에 반영)
do $$ begin
  alter publication supabase_realtime add table public.seats;
exception when duplicate_object then null;
end $$;

-- 자리 초기화가 필요할 때 (주최자만, SQL Editor에서):
-- truncate public.seats;
