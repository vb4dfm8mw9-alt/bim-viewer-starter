# 모델 뷰어 · 코멘트 (viewer-starter) — 비공개 업무용

IFC·DWG·PDF를 브라우저에서 열고, 프로젝트별로 객체를 찍어 코멘트를 남기는 작은 서비스입니다.
예전 수업용 공개 버전과 달리, 지금은 **로그인한 허용 사용자(팀원)만** 표·파일을 읽고 쓸 수 있는 **비공개 업무용**으로 바뀌었습니다.

- 뷰어: three.js + web-ifc (IFC), dxf-viewer (DXF), pdf.js (PDF)
- 저장: Supabase — 파일은 Storage(`models`·`drawings`·`photos`, 모두 **비공개 버킷**), 표는 `projects`·`models`·`comments`·`drawings`·`events` + 허용 목록 `allowed_users`
- 로그인: Supabase Auth 이메일 + 비밀번호. 허용 목록(`public.allowed_users`)에 이메일이 있는 계정만 들어옵니다.
- 파일 주소: 공개 주소(`getPublicUrl`)가 아니라 로그인한 사용자용 **서명 URL(1시간)** 로 엽니다.
- 배포: Vercel (Next.js)

## 다시 살리는 순서 (새 Supabase 프로젝트 + Vercel)

1. **Supabase 프로젝트 만들기** — 대시보드에서 New project. 리전은 서울(`ap-northeast-2`) 권장.
2. **SQL 실행** — SQL Editor → New query → 이 저장소의 `supabase.sql` 전체를 붙여넣고 Run.
   - 표·버킷(`public = false`)·RLS 정책·Realtime·DB 함수가 한 번에 만들어집니다. 여러 번 실행해도 안전합니다.
   - 이미 공개 버전으로 쓰던 프로젝트라면 같은 SQL을 다시 실행하기만 하면 비공개로 전환됩니다.
3. **회원가입 막기** — Authentication → Sign In / Providers → **Allow new users to sign up** 을 끕니다.
   (앱 화면에는 가입 버튼이 없지만, 밖에서 API로 가입하지 못하게 여기서 막아야 합니다.)
4. **팀 계정 만들기** — Authentication → Users → **Add user** → Create new user 로 팀원 이메일·비밀번호를 만듭니다.
   (이메일 확인이 필요한 설정이면 Confirm email 또는 Auto Confirm 을 함께 처리하세요.)
5. **허용 목록에 추가** — SQL Editor에서 팀원 이메일을 `allowed_users`에 넣습니다.
   ```sql
   insert into public.allowed_users (email, note)
   values ('name@office.com', '홍길동')
   on conflict (email) do update set note = excluded.note;
   ```
   - 허용 목록에서 빼려면: `delete from public.allowed_users where email = 'name@office.com';`
   - 로그인은 되지만 허용 목록에 없으면 앱에 「접근 권한이 없는 계정입니다. 관리자에게 이메일 등록을 요청해 주세요.」 안내만 보이고, 표·파일은 하나도 보이지 않습니다.
6. **Vercel 환경변수 넣기** — Project → Settings → Environment Variables (Production)에
   `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY` 를 넣고 (선택: `NEXT_PUBLIC_TITLE`, 기본 `기록`) **Redeploy** 합니다.
   - Supabase → Project Settings → API 에서 URL과 anon(publishable) 키를 복사합니다.
   - `service_role` 키는 절대 넣지 않습니다.
   - 로컬에서 돌릴 때는 `.env.local`에 같은 값을 넣고 `npm install && npm run dev` (http://localhost:5173).
7. **확인** — 배포 주소를 엽니다.
   - 로그인 화면이 나오면 → 위에서 만든 계정으로 로그인 → 오른쪽 위에 로그인 이메일과 **로그아웃** 버튼, 왼쪽 위에 **연결됨**이 보이면 됩니다.
   - 샘플 IFC를 올렸을 때 Supabase Table Editor의 `models` 표에 행이 생기고, 파일이 화면에 열리면 됩니다.
   - 허용 목록에 없는 계정으로 로그인하면 접근 권한 안내만 나오는지 확인합니다.

## 운영 메모

- **삭제·수정 코드 기본값**: 프로젝트 삭제·코멘트 삭제 `1234`, 코멘트 수정 `0000`.
  바꾸는 SQL은 `supabase.sql` 5·6번 항목에 있습니다(해시로만 저장됨). 삭제해도 Storage의 실제 파일은 남으니 대시보드 Storage에서 지웁니다.
- **허용 사용자 관리**는 Supabase SQL Editor(또는 service_role)에서만 합니다. 앱 안에는 계정 관리 기능이 없습니다.
- **서명 URL**은 1시간 동안 유효합니다. 탭을 오래 열어 둔 채 파일을 열면 앱이 한 번 자동으로 새 주소를 받아 다시 시도합니다.
- **공개 범위**: 데이터 접근은 위 SQL·로그인으로 막히지만, GitHub 저장소와 Vercel 배포 주소 자체는 공개될 수 있습니다.
  업무용이면 GitHub 저장소를 Private으로 바꾸고, Vercel의 Deployment Protection(예: Vercel Authentication)이나 사내 공유 제한을 함께 켜는 것을 권장합니다.
- `.env.local`의 anon 키는 브라우저에 실리는 공개용 키입니다. 이제는 로그인(허용 사용자) 없이는 이 키만으로 아무것도 읽거나 쓰거나 파일을 열 수 없습니다.

## 키

`.env.local`의 anon 키는 브라우저에 실리는 공개용 키입니다. `service_role` 키는 어디에도 넣지 않습니다. `.env.local`은 깃허브에 올라가지 않으니, Vercel엔 환경변수로 따로 넣습니다.
