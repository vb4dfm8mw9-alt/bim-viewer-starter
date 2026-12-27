// 비공개 모드의 로그인·권한 확인 도우미 (components/AuthGate.jsx 에서 사용)

export const NO_ACCESS_MESSAGE = '접근 권한이 없는 계정입니다. 관리자에게 이메일 등록을 요청해 주세요.';
export const CHECK_FAILED_MESSAGE = '권한을 확인하지 못했습니다. 네트워크를 확인한 뒤 다시 시도해 주세요.';

export function authErrText(msg) {
  const s = String(msg || '');
  if (/invalid login credentials|invalid_credentials/i.test(s)) return '이메일 또는 비밀번호가 올바르지 않습니다.';
  if (/email not confirmed/i.test(s)) return '이메일 인증이 아직 끝나지 않았습니다. 관리자에게 문의해 주세요.';
  if (/rate limit|too many|over_email_send_rate_limit/i.test(s)) return '시도가 너무 많습니다. 잠시 뒤에 다시 시도해 주세요.';
  if (/failed to fetch|network|fetch failed/i.test(s)) return '서버에 연결하지 못했습니다. 잠시 뒤에 다시 시도해 주세요.';
  return '로그인하지 못했습니다. 잠시 뒤에 다시 시도해 주세요.';
}

/**
 * 로그인한 사용자가 허용 목록(public.allowed_users)에 있는지 확인합니다.
 * 1) RPC public.is_allowed_user() → true/false
 * 2) RPC 가 없거나 실패하면 allowed_users 표를 직접 읽어 봅니다 (RLS: 자기 이메일 행만 보임)
 *    → 허용 사용자면 1행, 아니면 0행
 * 3) 표도 없으면(예전 공개 스키마: supabase.sql 을 아직 다시 돌리지 않음) 허용으로 봅니다.
 * @returns {Promise<{state: 'allowed'|'denied'|'error', message: string}>}
 */
export async function checkAccess(client) {
  if (!client) return { state: 'allowed', message: '' };
  try {
    const rpc = await client.rpc('is_allowed_user');
    if (!rpc?.error && typeof rpc?.data === 'boolean') {
      return { state: rpc.data ? 'allowed' : 'denied', message: '' };
    }
    const probe = await client.from('allowed_users').select('email').limit(1);
    if (!probe?.error) {
      return { state: (probe?.data || []).length > 0 ? 'allowed' : 'denied', message: '' };
    }
    const msg = probe.error.message || '';
    if (/does not exist|42P01|schema cache|could not find/i.test(msg)) {
      return { state: 'allowed', message: '' };
    }
    return { state: 'error', message: CHECK_FAILED_MESSAGE };
  } catch {
    return { state: 'error', message: CHECK_FAILED_MESSAGE };
  }
}
