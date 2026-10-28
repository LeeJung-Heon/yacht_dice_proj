// 계정 삭제의 순서. 네트워크 없이 시험하도록 바깥 일은 Deps로 받는다.

export interface Deps {
  getUser(jwt: string): Promise<{ id: string; isAnonymous: boolean } | null>;
  /// Apple 인증 코드를 refresh token으로 바꾼다.
  exchangeCode(code: string): Promise<string>;
  revoke(refreshToken: string): Promise<void>;
  /// 지운 사람의 좌석에 앉힐 대리 계정 "탈퇴한 사용자".
  ghostUid(): Promise<string>;
  prepare(uid: string, ghost: string): Promise<void>;
  deleteUser(uid: string): Promise<void>;
}

/// Apple 철회가 끝나야만 서버 기록을 바꾸고 사용자를 지운다. 철회가 실패하면 아무것도 지우지 않는다.
export async function handleDelete(req: Request, deps: Deps): Promise<Response> {
  if (req.method !== "POST") return new Response("method not allowed", { status: 405 });
  const jwt = (req.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "");
  const user = jwt ? await deps.getUser(jwt) : null;
  if (!user || user.isAnonymous) return Response.json({ error: "account required" }, { status: 401 });
  const body = await req.json().catch(() => null);
  const code = body?.authorizationCode;
  if (typeof code !== "string" || code.length === 0) return Response.json({ error: "authorization code required" }, { status: 400 });
  try {
    await deps.revoke(await deps.exchangeCode(code));
  } catch (error) {
    return Response.json({ error: `apple: ${(error as Error).message}` }, { status: 502 });
  }
  const ghost = await deps.ghostUid();
  await deps.prepare(user.id, ghost);
  await deps.deleteUser(user.id);
  return Response.json({ deleted: true });
}
