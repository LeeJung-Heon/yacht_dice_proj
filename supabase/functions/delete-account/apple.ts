// Sign in with Apple 토큰 철회. App Store는 계정을 지울 때 Apple 토큰을 철회하라고 요구한다.
import { importPrivateKey, signJWT } from "../notify-turn/apns.ts";

/// Apple REST API의 client_secret. 팀 ID가 발급하고 번들 ID를 대상으로 하는 5분짜리 ES256 JWT다.
export async function clientSecret(
  teamId: string, clientId: string, keyId: string, privateKeyPem: string, now = Math.floor(Date.now() / 1000),
): Promise<string> {
  const key = await importPrivateKey(privateKeyPem);
  return await signJWT(key, { alg: "ES256", kid: keyId },
    { iss: teamId, iat: now, exp: now + 300, aud: "https://appleid.apple.com", sub: clientId });
}

function form(values: Record<string, string>): RequestInit {
  return { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body: new URLSearchParams(values).toString() };
}

/// 앱이 재로그인으로 받은 인증 코드를 refresh token으로 바꾼다.
export async function exchangeCode(fetcher: typeof fetch, clientId: string, secret: string, code: string): Promise<string> {
  const res = await fetcher("https://appleid.apple.com/auth/token",
    form({ client_id: clientId, client_secret: secret, code, grant_type: "authorization_code" }));
  const json = await res.json().catch(() => ({}));
  if (!res.ok || typeof json.refresh_token !== "string") throw new Error(`apple token ${res.status}`);
  return json.refresh_token;
}

export async function revoke(fetcher: typeof fetch, clientId: string, secret: string, token: string): Promise<void> {
  const res = await fetcher("https://appleid.apple.com/auth/revoke",
    form({ client_id: clientId, client_secret: secret, token, token_type_hint: "refresh_token" }));
  if (!res.ok) throw new Error(`apple revoke ${res.status}`);
}
