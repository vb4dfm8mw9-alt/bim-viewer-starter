'use client';

import { useEffect, useRef, useState } from 'react';
import { supabase, hasSupabase, APP_TITLE, clearSignedUrlCache } from '@/lib/supabase';
import { NO_ACCESS_MESSAGE, CHECK_FAILED_MESSAGE, authErrText, checkAccess } from '@/lib/auth';
import Studio from '@/components/Studio';

function AuthLoading({ label = '확인 중…' }) {
  return (
    <main className="auth-screen" role="status" aria-live="polite">
      <span className="spin" />
      <p>{label}</p>
    </main>
  );
}

/**
 * 비공개 업무용 뷰어의 문지기.
 * - hasSupabase 가 false 면(환경변수 없음) 예전처럼 이 브라우저에만 저장하는 로컬 모드로 Studio 를 엽니다.
 * - 로그인(Supabase Auth 이메일+비밀번호) 전에는 로그인 화면만 보여 줍니다. 가입 버튼은 없습니다.
 * - 로그인했지만 public.allowed_users 에 이메일이 없으면 안내와 로그아웃만 보여 줍니다.
 * - 허용된 사용자일 때만 Studio(뷰어·DB·Storage)를 마운트합니다.
 */
export default function AuthGate() {
  const [session, setSession] = useState(null);
  const [checked, setChecked] = useState(!hasSupabase);
  const [gate, setGate] = useState('checking'); // 'checking' | 'allowed' | 'denied' | 'error'
  const [gateMsg, setGateMsg] = useState('');
  const [tick, setTick] = useState(0);
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState('');
  const userRef = useRef('');

  // 1) 로그인 세션 구독
  useEffect(() => {
    if (!hasSupabase || !supabase) {
      setChecked(true);
      return undefined;
    }
    let alive = true;
    supabase.auth.getSession().then(({ data }) => {
      if (!alive) return;
      const s = data?.session || null;
      userRef.current = s?.user?.id || '';
      setSession(s);
      setChecked(true);
    });
    const { data: sub } = supabase.auth.onAuthStateChange((_event, next) => {
      if (!alive) return;
      const nextId = next?.user?.id || '';
      if (nextId !== userRef.current) clearSignedUrlCache(); // 사람이 바뀌면 이전 서명 URL은 버립니다
      userRef.current = nextId;
      setSession(next || null);
      setChecked(true);
      if (!next) {
        setPassword('');
        setErr('');
      }
    });
    return () => {
      alive = false;
      sub?.subscription?.unsubscribe?.();
    };
  }, []);

  // 2) 허용 사용자(public.allowed_users) 확인
  const userId = session?.user?.id || '';
  useEffect(() => {
    if (!hasSupabase || !supabase || !checked) return undefined;
    if (!userId) return undefined;
    let alive = true;
    setGate('checking');
    setGateMsg('');
    (async () => {
      const { state, message } = await checkAccess(supabase);
      if (!alive) return;
      setGate(state);
      setGateMsg(message);
    })();
    return () => {
      alive = false;
    };
  }, [checked, userId, tick]);

  async function onSignIn(e) {
    e.preventDefault();
    if (busy || !supabase) return;
    const mail = email.trim();
    if (!mail || !password) return;
    setBusy(true);
    setErr('');
    try {
      const { error } = await supabase.auth.signInWithPassword({ email: mail, password });
      if (error) {
        setErr(authErrText(error.message));
      } else {
        setPassword('');
      }
    } catch (ex) {
      setErr(authErrText(ex?.message));
    } finally {
      setBusy(false);
    }
  }

  async function signOut() {
    if (!supabase) return;
    clearSignedUrlCache();
    try {
      const { error } = await supabase.auth.signOut();
      if (error) await supabase.auth.signOut({ scope: 'local' });
    } catch {
      try { await supabase.auth.signOut({ scope: 'local' }); } catch { /* 이미 끊긴 세션 */ }
    }
    setPassword('');
    setErr('');
  }

  // 환경변수가 없으면 예전처럼 로컬 모드(이 브라우저에만 저장)
  if (!hasSupabase) return <Studio />;

  if (!checked) return <AuthLoading />;

  if (!session?.user) {
    return (
      <main className="auth-screen">
        <form className="auth-card" onSubmit={onSignIn} noValidate={false}>
          <p className="auth-word">{APP_TITLE}</p>
          <h1>로그인</h1>
          <p className="auth-desc">관리자가 등록한 팀 계정으로 로그인해 주세요.</p>
          <label className="auth-field">
            <span>이메일</span>
            <input
              type="email"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              autoComplete="username"
              inputMode="email"
              placeholder="name@office.com"
              required
            />
          </label>
          <label className="auth-field">
            <span>비밀번호</span>
            <input
              type="password"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              autoComplete="current-password"
              required
            />
          </label>
          {err && <p className="auth-err" role="alert">{err}</p>}
          <button type="submit" className="btn btn-primary auth-submit" disabled={busy || !email.trim() || !password}>
            {busy ? '로그인 중…' : '로그인'}
          </button>
          <p className="auth-note">계정 발급이나 비밀번호 재설정은 관리자에게 요청해 주세요.</p>
        </form>
      </main>
    );
  }

  if (gate === 'checking') return <AuthLoading label="권한 확인 중…" />;

  if (gate === 'denied') {
    return (
      <main className="auth-screen">
        <div className="auth-card" role="alert">
          <p className="auth-word">{APP_TITLE}</p>
          <h1>접근 권한이 없습니다</h1>
          <p className="auth-desc">{session.user.email}</p>
          <p className="auth-err">{NO_ACCESS_MESSAGE}</p>
          <div className="auth-actions">
            <button type="button" className="btn" onClick={() => setTick((n) => n + 1)}>권한 다시 확인</button>
            <button type="button" className="btn btn-primary" onClick={signOut}>로그아웃</button>
          </div>
        </div>
      </main>
    );
  }

  if (gate === 'error') {
    return (
      <main className="auth-screen">
        <div className="auth-card" role="alert">
          <p className="auth-word">{APP_TITLE}</p>
          <h1>확인하지 못했습니다</h1>
          <p className="auth-desc">{session.user.email}</p>
          <p className="auth-err">{gateMsg || CHECK_FAILED_MESSAGE}</p>
          <div className="auth-actions">
            <button type="button" className="btn" onClick={() => setTick((n) => n + 1)}>다시 시도</button>
            <button type="button" className="btn btn-primary" onClick={signOut}>로그아웃</button>
          </div>
        </div>
      </main>
    );
  }

  return <Studio userEmail={session.user.email || ''} onSignOut={signOut} />;
}
