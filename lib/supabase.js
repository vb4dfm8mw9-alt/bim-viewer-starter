import { createClient } from '@supabase/supabase-js';

const url = process.env.NEXT_PUBLIC_SUPABASE_URL || '';
const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY || '';

export const hasSupabase = Boolean(url && key);
export const supabase = hasSupabase
  ? createClient(url, key, {
      auth: {
        persistSession: true,
        autoRefreshToken: true,
        detectSessionInUrl: false,
      },
    })
  : null;

export const BUCKET = 'models';
export const PHOTO_BUCKET = 'photos';
export const DRAWING_BUCKET = 'drawings';
export const APP_TITLE = process.env.NEXT_PUBLIC_TITLE || '기록';

// 비공개 모드에서는 버킷이 private 이라 getPublicUrl() 로는 열 수 없습니다.
// 로그인한 사용자의 JWT로 1시간(3600초)짜리 서명 URL을 받아 씁니다.
export const SIGNED_URL_TTL = 3600;
const RENEW_MARGIN_MS = 5 * 60 * 1000; // 만료 5분 전부터는 새로 발급

// bucket:path -> { url, expiresAt } | { pending }
// 같은 파일을 여러 번 그려도(목록·썸네일·도면) 서명 요청은 한 번만 나가게 합니다.
const signedCache = new Map();

export function clearSignedUrlCache() {
  signedCache.clear();
}

/**
 * 비공개 버킷 파일의 서명 URL을 돌려줍니다. 실패하면 '' 를 돌려줍니다(예외를 던지지 않음).
 * - 캐시: 만료 전(5분 여유)까지 같은 주소를 재사용합니다.
 * - opts.force: 캐시를 건너뛰고 새로 발급합니다(만료로 실패했을 때 재시도용).
 */
export function signedUrl(path, bucket = BUCKET, opts = {}) {
  if (!supabase || !path) return Promise.resolve('');
  const ttl = Number(opts.ttl) > 0 ? Number(opts.ttl) : SIGNED_URL_TTL;
  const force = Boolean(opts.force);
  const cacheKey = `${bucket}:${path}`;
  const hit = signedCache.get(cacheKey);
  if (!force) {
    if (hit?.url && hit.expiresAt - Date.now() > RENEW_MARGIN_MS) return Promise.resolve(hit.url);
    if (hit?.pending) return hit.pending;
  }
  const pending = supabase.storage
    .from(bucket)
    .createSignedUrl(path, ttl)
    .then(({ data, error }) => {
      if (error || !data?.signedUrl) {
        if (signedCache.get(cacheKey)?.pending === pending) signedCache.delete(cacheKey);
        console.warn('서명 URL을 받지 못했어요:', bucket, path, error?.message || '');
        return '';
      }
      const signed = data.signedUrl;
      signedCache.set(cacheKey, { url: signed, expiresAt: Date.now() + ttl * 1000 });
      return signed;
    })
    .catch((err) => {
      if (signedCache.get(cacheKey)?.pending === pending) signedCache.delete(cacheKey);
      console.warn('서명 URL을 받지 못했어요:', bucket, path, err?.message || err);
      return '';
    });
  signedCache.set(cacheKey, { pending });
  return pending;
}
