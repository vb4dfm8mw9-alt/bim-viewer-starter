# 모델 뷰어 · 코멘트 — Claude Code 작업 규칙

비공개 업무용 스타터입니다(로그인한 허용 사용자만 표·파일 접근). 사용자는 개발자가 아닙니다. 짧게 말하고, 명령을 대신 치고, 확인은 증거로 합니다.

## 앱 구조

- Next.js 15. 화면은 `app/page.js`·`app/m/[id]/page.js` → `components/AuthGate.jsx` → `components/Studio.jsx`.
  `src/`·`index.html`·`public/config.js`는 옛 버전 잔재이므로 건드리지 않습니다.
- **인증(AuthGate)**: `NEXT_PUBLIC_SUPABASE_*`가 있으면 Supabase Auth 이메일+비밀번호 로그인 화면을 먼저 보여 줍니다(가입 버튼 없음).
  로그인 뒤 `public.is_allowed_user()`(또는 자기 이메일 행 읽기)로 허용 사용자를 확인하고, 아니면 「접근 권한이 없는 계정입니다…」 안내와 로그아웃만 보여 줍니다. 허용될 때만 Studio를 마운트합니다.
  환경변수가 없으면 예전처럼 로컬 모드(이 브라우저에만 저장)로 Studio를 엽니다.
- 수파베이스 키는 **`.env.local`** 에서만 읽습니다 (`lib/supabase.js`). `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`. `public/config.js`에 넣어도 앱은 안 읽습니다.
- `NEXT_PUBLIC_*`는 dev 서버를 켤 때 박히므로 `.env.local`을 바꾸면 dev 서버를 **재시작**해야 합니다.
- 파일은 **비공개 버킷**이라 `getPublicUrl()`을 쓰지 않습니다. `lib/supabase.js`의 `signedUrl(path, bucket)`가 `createSignedUrl(path, 3600)`을 캐시(만료 5분 전 갱신)와 함께 호출합니다. 새로 파일을 읽는 코드도 반드시 `signedUrl`을 씁니다.
- 스키마는 `supabase.sql` 한 파일이 전부입니다. 표 7개(projects, models, comments, drawings, events, app_settings, allowed_users), 버킷 3개(models, photos, drawings — 모두 `public = false`), RLS(허용 사용자만), Realtime publication, 함수 `is_allowed_user`·`delete_project`·`update_comment`·`delete_comment`가 들어 있고 몇 번을 돌려도 안전합니다.
- 프로젝트가 기준입니다. `projects` 표에 한 행, 모델·코멘트는 `project_id`로 그 프로젝트에 묶입니다. 화면은 프로젝트를 바꾸면 그 프로젝트의 모델·코멘트만 보여 줍니다.
- 코멘트 `kind`: `model`(3D 객체, pos_z 있음) · `dwg`(DWG/DXF 2D 좌표) · `pdf`(PDF 페이지 정규화 좌표). `/` 키로 세 화면 모두에서 핀을 찍습니다.

## "수파베이스 연동해 줘" 라고 하면 — 이 순서대로, 묻지 말고 진행

사용자에게 SQL Editor에 붙여넣으라거나 키를 복사해 오라고 **시키지 않습니다.** 전부 수파베이스 MCP로 합니다.

0. 수파베이스 MCP 도구(`mcp__supabase__*`)가 안 보이면 진행하지 말고 이렇게만 안내하고 멈춥니다:
   「`/mcp` → `supabase` → Authenticate → 브라우저에서 GitHub로 로그인한 뒤 다시 말해 주세요.」
1. `list_projects`. 프로젝트가 하나면 그걸 씁니다. 여럿이면 이름을 나열하고 어느 걸 쓸지 묻습니다.
   하나도 없으면 `get_cost`(project, 해당 org)로 비용이 0인지 확인한 뒤 `confirm_cost` → `create_project`(이름 `viewer`, 리전 `ap-northeast-2`)로 만듭니다. 비용이 0이 아니면 만들지 말고 묻습니다. 새로 만들면 ACTIVE_HEALTHY가 될 때까지 `get_project`로 기다립니다.
2. `supabase.sql`을 읽어 `apply_migration`(name: `init_viewer_private`)으로 **파일 내용 그대로 한 번에** 실행합니다. 나누거나 고치거나 다시 쓰지 않습니다.
3. 증거로 확인합니다. 하나라도 빠지면 무엇이 빠졌는지 말하고 멈춥니다.
   - `list_tables`(schema public)에 projects, models, comments, drawings, events, app_settings, allowed_users
   - `execute_sql`: `select has_function_privilege('anon', 'public.delete_project(uuid, text)', 'execute')` → **false**, `select has_function_privilege('authenticated', 'public.delete_project(uuid, text)', 'execute')` → **true**
   - `execute_sql`: `select column_name from information_schema.columns where table_name in ('models','comments') and column_name = 'project_id'` → 두 줄
   - `execute_sql`: `select id, public from storage.buckets where id in ('models','photos','drawings')` → 셋 다 public = **false**
   - `execute_sql`: `select tablename from pg_publication_tables where pubname = 'supabase_realtime'` → projects, comments, drawings, events
   - `execute_sql`: `select polname from pg_policies where schemaname in ('public','storage') and (coalesce(qual,'') = 'true' or coalesce(with_check,'') = 'true')` → 0줄 (열린 정책 없음)
4. 로그인 설정을 안내합니다(대시보드에서만 가능): Authentication → Sign In / Providers 에서 **Allow new users to sign up 끄기**, Authentication → Users → Add user 로 팀 계정 만들기, 그리고 `execute_sql`로 `insert into public.allowed_users (email, note) values ('name@office.com', '이름')`. (이메일을 모르면 사용자에게 짧게 물어봅니다.)
5. `get_project_url`, `get_publishable_keys`로 URL과 anon(publishable) 키를 받아 `.env.local`에 씁니다. `.env.example`의 세 줄 형식 그대로, `NEXT_PUBLIC_TITLE`은 비어 있으면 `기록`. service_role 키는 어디에도 쓰지 않습니다.
6. 켜져 있던 dev 서버를 끄고 `npm run dev`로 다시 켠 뒤 `http://localhost:5173`을 엽니다.
7. 마지막에 사용자에게 딱 세 가지만 확인하라고 말합니다: 로그인 화면이 나오는지, 로그인 뒤 화면 왼쪽 위가 **연결됨**인지, 샘플 IFC를 올렸을 때 수파베이스 Table Editor의 `models` 표에 행이 생기고 파일이 열리는지.

`get_advisors`를 돌리면 RLS·security definer 관련 경고가 나올 수 있습니다. **열린 정책(using true)이나 anon 실행 권한이 보이면 그것은 고쳐야 할 문제입니다**(예전 공개 버전의 흔적). `is_allowed_user` 같은 security definer 함수가 anon에게 노출된다는 경고는 RLS 정책 평가에 필요하므로 의도한 것입니다.

## "깃허브에 올리고 Vercel로 배포해 줘" 라고 하면

- `.env.local`은 `.gitignore`에 있어 올라가지 않습니다. 배포 전에 `.env.local`의 두 값을 `vercel env add`로 Production에 넣습니다. 안 넣으면 배포된 주소는 "로컬" 모드로 뜹니다.
- 배포 주소를 알려 주고, 다른 기기에서 로그인해 보라고 합니다. "Deployed"는 확인이 아닙니다.
- 저장소·배포 주소 공개 범위와 Deployment Protection은 별도 설정입니다. 업무용이면 저장소를 Private으로 하고 Vercel Deployment Protection을 권합니다(임의로 바꾸지 말고 사용자에게 확인).

## 수정·삭제 코드

- 코멘트 수정 코드 기본값 `0000`(`edit_code_sha256`), 프로젝트·코멘트 삭제 코드 기본값 `1234`(`delete_code_sha256`). 바꾸려면 `supabase.sql` 5번 항목의 update 문을 `execute_sql`로 돌립니다. 코드는 해시로만 저장되며 대화나 파일에 평문으로 남기지 않습니다.
- 삭제해도 Storage의 실제 파일은 남습니다. 대시보드 Storage에서 지웁니다.

## 절대 하지 않는 것

- service_role 키, DB 비밀번호를 파일이나 대화에 쓰기
- `supabase.sql`을 임의로 수정하기
- 표·버킷·프로젝트 삭제
- RLS 정책을 `using (true)` 같은 열린 정책으로 되돌리기
