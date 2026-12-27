-- ─────────────────────────────────────────────────────────────
-- 모델 뷰어 · 코멘트  — 수파베이스 세팅 (비공개 업무용)
-- 수파베이스 대시보드 → SQL Editor → New query → 전체 붙여넣기 → Run
-- 이미 한 번 돌렸어도 다시 실행해도 됩니다 (컬럼·표·버킷·정책을 다시 맞춥니다).
--
-- [비공개 전환 메모 — 공개(수업용) 버전에서 올라오는 경우]
-- 1. 이전 버전은 anon 키로 누구나 모든 표를 읽고 쓰고, Storage 버킷이 public 이었습니다.
--    이 파일을 다시 실행하면:
--      · 버킷 models / photos / drawings 가 public = false 로 바뀝니다.
--      · 열려 있던 RLS 정책(using (true) 등)을 모두 지우고, 허용 사용자(public.is_allowed_user())
--        만 읽고 쓸 수 있는 정책으로 바꿉니다. anon(비로그인)은 아무것도 못 합니다.
--      · delete_project / update_comment / delete_comment 실행 권한을 anon 에서 회수하고
--        authenticated 중 허용 사용자만 실행할 수 있게 바꿉니다(함수 안에서도 다시 확인).
--      · 새 표 public.allowed_users (허용 이메일 목록)가 생깁니다.
--    예전에 getPublicUrl 로 공유된 공개 주소는 버킷이 비공개가 된 뒤로 열리지 않습니다.
--    앱은 이제 createSignedUrl(1시간)로 받은 서명 주소로 파일을 엽니다.
-- 2. 허용 사용자 추가 (Supabase Auth 에서 만든 사용자의 이메일):
--      insert into public.allowed_users (email, note) values ('name@office.com', '홍길동')
--        on conflict (email) do update set note = excluded.note;
--    지우려면: delete from public.allowed_users where email = 'name@office.com';
-- 3. Supabase 대시보드 → Authentication → Sign In / Providers (또는 User Signups)에서
--    "Allow new users to sign up" 을 끕니다. (화면에 가입 버튼은 없지만, 밖에서 API로
--    가입하지 못하게 막아야 합니다. 사용자는 Authentication → Users → Add user 로 만듭니다.)
-- 4. 표에 직접 쓰지 말고(anon/authenticated 표 권한은 RLS 로 막혀 있음) 허용 목록은
--    대시보드 SQL Editor 또는 service_role 로만 관리합니다.
--
-- 확인: Table Editor에 allowed_users / projects / models / comments / drawings / events,
--       projects.name (프로젝트 이름),
--       models.project_id / comments.project_id (어느 프로젝트 것인지. project 텍스트 칸은 옛 행 호환용),
--       comments.kind = model | pdf | dwg, drawing_id / page (PDF 핀, pos_x·pos_y는 0–1),
--       events.type = file_add | file_replace | comment | done,
--       Storage에 models / photos / drawings (모두 private).
-- ─────────────────────────────────────────────────────────────

-- 1. 표
--    프로젝트가 기준입니다. 모델·코멘트는 전부 어느 프로젝트에 속합니다.
create table if not exists public.projects (
  id          uuid primary key default gen_random_uuid(),
  name        text not null unique,
  owner       text,
  created_at  timestamptz not null default now()
);

create table if not exists public.models (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  path        text not null,
  kind        text not null check (kind in ('ifc','dxf','dwg','glb','dae','3dm')),
  owner       text,
  project     text,
  project_id  uuid references public.projects(id) on delete set null,
  created_at  timestamptz not null default now()
);

-- 이미 돌아가던 프로젝트: 모델에 프로젝트 칸만 덧붙임. 최신/이전은 created_at + 같은 파일 이름으로 가릅니다.
alter table public.models add column if not exists project text;
alter table public.models add column if not exists project_id uuid references public.projects(id) on delete set null;

create table if not exists public.comments (
  id            uuid primary key default gen_random_uuid(),
  model_id      uuid not null references public.models(id) on delete cascade,
  project_id    uuid references public.projects(id) on delete set null,
  author        text,
  body          text not null,
  pos_x         double precision,
  pos_y         double precision,
  pos_z         double precision,
  element_id    bigint,
  element_name  text,
  status        text not null default 'open',
  photo_path    text,
  created_at    timestamptz not null default now()
);

-- 이미 돌아가던 프로젝트: 코멘트에 상태·사진·프로젝트 칸만 덧붙임
alter table public.comments add column if not exists status text not null default 'open';
alter table public.comments add column if not exists photo_path text;
alter table public.comments add column if not exists project_id uuid references public.projects(id) on delete set null;
create index if not exists comments_project_id_idx on public.comments(project_id);
create index if not exists models_project_id_idx on public.models(project_id);

create table if not exists public.drawings (
  id          uuid primary key default gen_random_uuid(),
  model_id    uuid not null references public.models(id) on delete cascade,
  name        text not null,
  path        text not null,
  created_at  timestamptz not null default now()
);

-- 도면 핀은 comments에 같이 둡니다. kind='pdf', pos_x/pos_y는 페이지 정규화 좌표.
alter table public.comments add column if not exists kind text not null default 'model';
alter table public.comments add column if not exists drawing_id uuid references public.drawings(id) on delete cascade;
alter table public.comments add column if not exists page integer;

-- kind: model(3D 객체) · pdf(도면 PDF 페이지) · dwg(DWG/DXF 2D 좌표)
alter table public.comments drop constraint if exists comments_kind_check;
alter table public.comments add constraint comments_kind_check check (kind in ('model', 'pdf', 'dwg'));

-- 활동. 표가 없어도 뷰어는 파일·코멘트에서 목록을 만듭니다.
create table if not exists public.events (
  id          uuid primary key default gen_random_uuid(),
  project     text,
  model_id    uuid references public.models(id) on delete set null,
  type        text not null check (type in ('file_add', 'file_replace', 'comment', 'done')),
  author      text,
  ref         text,
  created_at  timestamptz not null default now()
);

-- 1-1. 옛 행 채우기: models.project 이름으로 projects 행을 만들고, 모델·코멘트에 project_id를 넣습니다.
insert into public.projects (name)
select distinct project from public.models
where project is not null and btrim(project) <> ''
on conflict (name) do nothing;

update public.models m
set project_id = p.id
from public.projects p
where m.project_id is null and m.project = p.name;

update public.comments c
set project_id = m.project_id
from public.models m
where c.project_id is null and c.model_id = m.id and m.project_id is not null;

-- 1-2. 허용 사용자 목록 (비공개 모드)
--    Supabase Auth(이메일+비밀번호)로 로그인한 사람 중, 이 표에 이메일이 있는 사람만
--    앱의 모든 표와 Storage 파일을 읽고 쓸 수 있습니다.
--    이메일 비교는 대소문자를 무시합니다(소문자로 넣는 것을 권장).
create table if not exists public.allowed_users (
  email       text primary key,
  note        text,
  created_at  timestamptz not null default now()
);

alter table public.allowed_users drop constraint if exists allowed_users_email_not_blank;
alter table public.allowed_users add constraint allowed_users_email_not_blank check (btrim(email) <> '');

--    예) 팀원 추가:
--      insert into public.allowed_users (email, note) values ('name@office.com', '홍길동');
--    예) 권한 회수:
--      delete from public.allowed_users where email = 'name@office.com';
--    allowed_users 는 표에 직접 쓰지 못합니다(아래 RLS: 읽기만 자기 행). SQL Editor / service_role 로 관리합니다.

-- 2. 누가 뭘 할 수 있나 (RLS)
--    요청한 사람이 "로그인(authenticated)했고 allowed_users 에 이메일이 있는 사람"인지 확인하는 함수.
--    security definer 라서 안쪽 쿼리는 함수 소유자 권한으로 돕니다(허용 목록 자체는 아무에게도 안 보임).
create or replace function public.is_allowed_user()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(auth.role(), '') = 'authenticated'
     and exists (
       select 1
       from public.allowed_users u
       where lower(u.email) = lower(nullif(auth.jwt() ->> 'email', ''))
     );
$$;

revoke all on function public.is_allowed_user() from public;
grant execute on function public.is_allowed_user() to anon, authenticated, service_role;

alter table public.projects      enable row level security;
alter table public.models        enable row level security;
alter table public.comments      enable row level security;
alter table public.drawings      enable row level security;
alter table public.events        enable row level security;
alter table public.allowed_users enable row level security;

--    예전에 열려 있던 정책(using (true), with check (true))을 포함해 이 표들의 기존 정책을
--    전부 지우고 아래에서 비공개 정책만 다시 만듭니다. (다시 실행해도 안전)
do $$
declare pol record;
begin
  for pol in
    select policyname, schemaname, tablename
    from pg_policies
    where schemaname = 'public'
      and tablename in ('projects', 'models', 'comments', 'drawings', 'events', 'allowed_users')
  loop
    execute format('drop policy if exists %I on %I.%I', pol.policyname, pol.schemaname, pol.tablename);
  end loop;
end $$;

--    허용 사용자만 읽고 쓰기. 지우기(delete)는 직접 열지 않습니다(삭제는 아래 DB 함수로만).
--    authenticated 이면서 is_allowed_user() 인 경우에만 통과합니다. anon 은 어떤 정책도 없습니다.
create policy "projects_read"   on public.projects for select to authenticated using ((select public.is_allowed_user()));
create policy "projects_insert" on public.projects for insert to authenticated with check ((select public.is_allowed_user()));

create policy "models_read"     on public.models   for select to authenticated using ((select public.is_allowed_user()));
create policy "models_insert"   on public.models   for insert to authenticated with check ((select public.is_allowed_user()));
create policy "models_update"   on public.models   for update to authenticated using ((select public.is_allowed_user())) with check ((select public.is_allowed_user()));

create policy "comments_read"   on public.comments for select to authenticated using ((select public.is_allowed_user()));
create policy "comments_insert" on public.comments for insert to authenticated with check ((select public.is_allowed_user()));
create policy "comments_update" on public.comments for update to authenticated using ((select public.is_allowed_user())) with check ((select public.is_allowed_user()));

create policy "drawings_read"   on public.drawings for select to authenticated using ((select public.is_allowed_user()));
create policy "drawings_insert" on public.drawings for insert to authenticated with check ((select public.is_allowed_user()));

create policy "events_read"     on public.events   for select to authenticated using ((select public.is_allowed_user()));
create policy "events_insert"   on public.events   for insert to authenticated with check ((select public.is_allowed_user()));

--    allowed_users: 로그인한 본인 이메일 행만 읽을 수 있습니다(수정·추가·삭제 정책 없음).
--    (함수 is_allowed_user 안쪽에서도 이 정책이 그대로 읽히도록 역할 제한을 두지 않습니다.)
create policy "allowed_users_read_own" on public.allowed_users
  for select
  using (
    coalesce(auth.role(), '') = 'authenticated'
    and lower(email) = lower(nullif(auth.jwt() ->> 'email', ''))
  );

-- 3. 파일 저장소 (비공개 버킷)
--    models / photos / drawings 모두 public = false. 예전에 public 이던 버킷도 다시 비공개로 돌립니다.
insert into storage.buckets (id, name, public)
values
  ('models',   'models',   false),
  ('photos',   'photos',   false),
  ('drawings', 'drawings', false)
on conflict (id) do update set public = false;

--    이 버킷들에 붙어 있던 예전 정책(누구나 읽기/올리기)을 지우고 비공개 정책만 다시 만듭니다.
do $$
declare pol record;
begin
  for pol in
    select policyname
    from pg_policies
    where schemaname = 'storage'
      and tablename = 'objects'
      and (
        policyname in (
          'models_bucket_read', 'models_bucket_upload',
          'photos_bucket_read', 'photos_bucket_upload',
          'drawings_bucket_read', 'drawings_bucket_upload',
          'app_storage_read', 'app_storage_insert'
        )
        or coalesce(qual, '') ~* 'bucket_id\s*=\s*''(models|photos|drawings)'''
        or coalesce(with_check, '') ~* 'bucket_id\s*=\s*''(models|photos|drawings)'''
        or coalesce(qual, '') ~ '''(models|photos|drawings)''::text'
        or coalesce(with_check, '') ~ '''(models|photos|drawings)''::text'
      )
  loop
    execute format('drop policy if exists %I on storage.objects', pol.policyname);
  end loop;
end $$;

--    허용 사용자만: 읽기(서명 URL 발급에 필요) · 올리기. 덮어쓰기(update)·지우기(delete)는 열지 않습니다
--    (앱은 upsert: false 로만 올립니다).
create policy "app_storage_read" on storage.objects
  for select to authenticated
  using (bucket_id in ('models', 'photos', 'drawings') and (select public.is_allowed_user()));

create policy "app_storage_insert" on storage.objects
  for insert to authenticated
  with check (bucket_id in ('models', 'photos', 'drawings') and (select public.is_allowed_user()));

-- 4. 남의 화면에도 바로 뜨게 (실시간)
--    프로젝트: 새로 만든 프로젝트
--    코멘트: 새로 남긴 글 + 열림/완료·사진 변경
--    도면: 새 PDF
--    활동: 파일·코멘트·완료
--    postgres_changes 는 구독자의 JWT 로 RLS 를 다시 확인하므로, 비로그인·비허용 사용자에게는 전달되지 않습니다.
--    커서(presence)·브로드캐스트 채널은 데이터가 아니라 이름·위치뿐인 표시용입니다.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'projects'
  ) then
    alter publication supabase_realtime add table public.projects;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'comments'
  ) then
    alter publication supabase_realtime add table public.comments;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'drawings'
  ) then
    alter publication supabase_realtime add table public.drawings;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'events'
  ) then
    alter publication supabase_realtime add table public.events;
  end if;
end $$;

-- 5. 프로젝트 삭제 (로그인한 허용 사용자 + 삭제 코드 필요)
--    표를 직접 지우는 정책은 없습니다. 이 함수가 허용 사용자·코드를 확인하고 지웁니다.
--    코드는 해시로만 저장합니다. 기본 코드는 1234. 바꾸려면:
--      update public.app_settings set value = encode(extensions.digest('새코드', 'sha256'), 'hex') where key = 'delete_code_sha256';
--    Storage의 실제 파일은 남습니다(대시보드 Storage에서 지웁니다). 함수가 그 경로 목록을 돌려줍니다.
create extension if not exists pgcrypto with schema extensions;

create table if not exists public.app_settings (
  key    text primary key,
  value  text not null
);
alter table public.app_settings enable row level security;   -- 정책 없음 = anon·authenticated 모두 읽지도 쓰지도 못함
revoke all on public.app_settings from anon, authenticated;  -- 표 권한도 회수(정책 없음과 이중으로 막음)

insert into public.app_settings (key, value)
values ('delete_code_sha256', encode(extensions.digest('1234', 'sha256'), 'hex'))
on conflict (key) do nothing;

create or replace function public.delete_project(p_project_id uuid, p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_hash     text;
  v_name     text;
  v_models   int := 0;
  v_drawings int := 0;
  v_comments int := 0;
  v_events   int := 0;
  v_files    text[] := '{}';
begin
  if not public.is_allowed_user() then
    raise exception 'not allowed' using errcode = '42501';
  end if;

  select value into v_hash from public.app_settings where key = 'delete_code_sha256';
  if v_hash is null or p_code is null or encode(digest(p_code, 'sha256'), 'hex') <> v_hash then
    raise exception 'wrong code' using errcode = '28000';
  end if;

  select name into v_name from public.projects where id = p_project_id;
  if v_name is null then
    raise exception 'no such project' using errcode = 'P0002';
  end if;

  create temp table _victim_models on commit drop as
    select id, path from public.models where project_id = p_project_id or project = v_name;

  select coalesce(array_agg(f.path), '{}') into v_files from (
    select 'models/' || path as path from _victim_models
    union all
    select 'drawings/' || d.path from public.drawings d where d.model_id in (select id from _victim_models)
    union all
    select 'photos/' || c.photo_path from public.comments c
    where c.photo_path is not null and (c.project_id = p_project_id or c.model_id in (select id from _victim_models))
  ) f;

  with d as (
    delete from public.comments where project_id = p_project_id or model_id in (select id from _victim_models) returning 1
  ) select count(*) into v_comments from d;
  with d as (
    delete from public.drawings where model_id in (select id from _victim_models) returning 1
  ) select count(*) into v_drawings from d;
  with d as (
    delete from public.events where project = v_name or model_id in (select id from _victim_models) returning 1
  ) select count(*) into v_events from d;
  with d as (
    delete from public.models where id in (select id from _victim_models) returning 1
  ) select count(*) into v_models from d;
  delete from public.projects where id = p_project_id;

  return jsonb_build_object(
    'name', v_name, 'models', v_models, 'drawings', v_drawings,
    'comments', v_comments, 'events', v_events, 'files', to_jsonb(v_files)
  );
end $$;

--    anon 은 실행 권한을 회수하고, 로그인 사용자(authenticated)에게만 줍니다.
--    (함수 안에서도 is_allowed_user() 를 확인하므로 허용 목록에 없는 로그인 사용자는 실행되지 않습니다.)
revoke all on function public.delete_project(uuid, text) from public, anon, authenticated;
grant execute on function public.delete_project(uuid, text) to authenticated, service_role;

-- 6. 코멘트 수정·삭제 (로그인한 허용 사용자 + 코드 필요)
--    수정 코드와 삭제 코드는 따로입니다. 기본값: 수정 0000, 삭제는 5번의 코드와 같음.
--      update public.app_settings set value = encode(extensions.digest('새코드', 'sha256'), 'hex') where key = 'edit_code_sha256';
insert into public.app_settings (key, value)
values ('edit_code_sha256', encode(extensions.digest('0000', 'sha256'), 'hex'))
on conflict (key) do nothing;

-- 지운 행도 어느 프로젝트 것이었는지 실시간으로 알 수 있게
alter table public.comments replica identity full;

create or replace function public.check_code(p_key text, p_code text)
returns boolean
language sql
security definer
set search_path = public, extensions
as $$
  select exists (
    select 1 from public.app_settings
    where key = p_key and p_code is not null and value = encode(digest(p_code, 'sha256'), 'hex')
  );
$$;
revoke all on function public.check_code(text, text) from public, anon, authenticated;

create or replace function public.update_comment(p_comment_id uuid, p_code text, p_body text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_row public.comments;
begin
  if not public.is_allowed_user() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if not public.check_code('edit_code_sha256', p_code) then
    raise exception 'wrong code' using errcode = '28000';
  end if;
  if p_body is null or btrim(p_body) = '' then
    raise exception 'empty body' using errcode = '22023';
  end if;
  update public.comments set body = btrim(p_body) where id = p_comment_id returning * into v_row;
  if v_row.id is null then
    raise exception 'no such comment' using errcode = 'P0002';
  end if;
  return to_jsonb(v_row);
end $$;

create or replace function public.delete_comment(p_comment_id uuid, p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_row public.comments;
begin
  if not public.is_allowed_user() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if not public.check_code('delete_code_sha256', p_code) then
    raise exception 'wrong code' using errcode = '28000';
  end if;
  delete from public.comments where id = p_comment_id returning * into v_row;
  if v_row.id is null then
    raise exception 'no such comment' using errcode = 'P0002';
  end if;
  delete from public.events where ref = p_comment_id::text and type in ('comment', 'done');
  return jsonb_build_object('id', v_row.id, 'photo_path', v_row.photo_path);
end $$;

revoke all on function public.update_comment(uuid, text, text) from public, anon, authenticated;
revoke all on function public.delete_comment(uuid, text) from public, anon, authenticated;
grant execute on function public.update_comment(uuid, text, text) to authenticated, service_role;
grant execute on function public.delete_comment(uuid, text) to authenticated, service_role;
