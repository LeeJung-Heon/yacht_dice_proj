import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import { clientSecret, exchangeCode, revoke } from "./apple.ts";
import { handleDelete, type Deps } from "./handler.ts";

function decode(part: string): Record<string, unknown> {
  const b64 = part.replace(/-/g, "+").replace(/_/g, "/");
  return JSON.parse(atob(b64 + "=".repeat((4 - b64.length % 4) % 4)));
}

async function testKey() {
  const pair = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
  const der = new Uint8Array(await crypto.subtle.exportKey("pkcs8", pair.privateKey));
  let s = "";
  for (const b of der) s += String.fromCharCode(b);
  return { pem: `-----BEGIN PRIVATE KEY-----\n${btoa(s)}\n-----END PRIVATE KEY-----`, publicKey: pair.publicKey };
}

Deno.test("Apple client secret은 팀·번들·키 ID와 5분 만료를 담고 서명이 검증된다", async () => {
  const { pem, publicKey } = await testKey();
  const jwt = await clientSecret("TEAM", "com.example.app", "KEY", pem, 1_700_000_000);
  const [h, p, sig] = jwt.split(".");
  assertEquals(decode(h), { alg: "ES256", kid: "KEY" });
  assertEquals(decode(p), { iss: "TEAM", iat: 1_700_000_000, exp: 1_700_000_300, aud: "https://appleid.apple.com", sub: "com.example.app" });
  const bytes = Uint8Array.from(atob(sig.replace(/-/g, "+").replace(/_/g, "/") + "=".repeat((4 - sig.length % 4) % 4)), (c) => c.charCodeAt(0));
  assert(await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, publicKey, bytes, new TextEncoder().encode(`${h}.${p}`)));
});

type Call = { url: string; body: URLSearchParams };
function fakeFetch(responses: Record<string, Response>, calls: Call[]): typeof fetch {
  return (async (input: string | URL | Request, init?: RequestInit) => {
    const url = String(input);
    calls.push({ url, body: new URLSearchParams(String(init?.body ?? "")) });
    return responses[url] ?? new Response("{}", { status: 404 });
  }) as typeof fetch;
}

Deno.test("인증 코드를 refresh token으로 바꾸고 실패하면 던진다", async () => {
  const calls: Call[] = [];
  const ok = fakeFetch({ "https://appleid.apple.com/auth/token": Response.json({ refresh_token: "r1" }) }, calls);
  assertEquals(await exchangeCode(ok, "com.example.app", "secret", "code1"), "r1");
  assertEquals(Object.fromEntries(calls[0].body), { client_id: "com.example.app", client_secret: "secret", code: "code1", grant_type: "authorization_code" });
  const bad = fakeFetch({ "https://appleid.apple.com/auth/token": Response.json({ error: "invalid_grant" }, { status: 400 }) }, []);
  await assertRejects(() => exchangeCode(bad, "com.example.app", "secret", "code1"));
});

Deno.test("철회는 refresh token 힌트를 보내고 실패하면 던진다", async () => {
  const calls: Call[] = [];
  const ok = fakeFetch({ "https://appleid.apple.com/auth/revoke": new Response("", { status: 200 }) }, calls);
  await revoke(ok, "com.example.app", "secret", "r1");
  assertEquals(Object.fromEntries(calls[0].body), { client_id: "com.example.app", client_secret: "secret", token: "r1", token_type_hint: "refresh_token" });
  const bad = fakeFetch({ "https://appleid.apple.com/auth/revoke": new Response("", { status: 400 }) }, []);
  await assertRejects(() => revoke(bad, "com.example.app", "secret", "r1"));
});

function deps(log: string[], overrides: Partial<Deps> = {}): Deps {
  return {
    getUser: async (jwt) => jwt === "account" ? { id: "u1", isAnonymous: false } : jwt === "anon" ? { id: "a1", isAnonymous: true } : null,
    exchangeCode: async (code) => { log.push(`exchange:${code}`); return "refresh"; },
    revoke: async (token) => { log.push(`revoke:${token}`); },
    ghostUid: async () => { log.push("ghost"); return "g1"; },
    prepare: async (uid, ghost) => { log.push(`prepare:${uid}:${ghost}`); },
    deleteUser: async (uid) => { log.push(`delete:${uid}`); },
    ...overrides,
  };
}
function request(jwt: string | null, body: unknown = { authorizationCode: "code1" }): Request {
  const headers: Record<string, string> = { "Content-Type": "application/json" };
  if (jwt) headers.Authorization = `Bearer ${jwt}`;
  return new Request("https://x/functions/v1/delete-account", { method: "POST", headers, body: JSON.stringify(body) });
}

Deno.test("교환 → 철회 → 삭제 준비 → 사용자 삭제 순서로 지운다", async () => {
  const log: string[] = [];
  const res = await handleDelete(request("account"), deps(log));
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { deleted: true });
  assertEquals(log, ["exchange:code1", "revoke:refresh", "ghost", "prepare:u1:g1", "delete:u1"]);
});

Deno.test("Apple 교환이나 철회가 실패하면 아무것도 지우지 않는다", async () => {
  for (const failing of ["exchangeCode", "revoke"] as const) {
    const log: string[] = [];
    const res = await handleDelete(request("account"), deps(log, { [failing]: async () => { throw new Error("apple"); } }));
    assertEquals(res.status, 502);
    assert(!log.some((l) => l.startsWith("prepare") || l.startsWith("delete")), log.join(","));
  }
});

Deno.test("익명·토큰 없음은 401, 코드 없음은 400", async () => {
  assertEquals((await handleDelete(request("anon"), deps([]))).status, 401);
  assertEquals((await handleDelete(request(null), deps([]))).status, 401);
  assertEquals((await handleDelete(request("account", {}), deps([]))).status, 400);
});
