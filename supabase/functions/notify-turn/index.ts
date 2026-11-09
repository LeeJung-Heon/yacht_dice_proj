// 차례가 바뀌거나 게스트가 들어오면 DB 웹훅이 부른다. 알릴 좌석의 기기 토큰을 읽어 APNs로 "내 차례"를 보낸다.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";
import { importPrivateKey, makeToken, sendPush } from "./apns.ts";

import { adminPayload, invitableTokens, invitePayload, planAdminNotification, planInviteNotification, planNotification, planTournamentNotification, notificationPayload, type Webhook } from "./notification.ts";
export { planNotification } from "./notification.ts";

function env(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new Error(`${name} 시크릿이 없다`);
  return value;
}

Deno.serve(async (req: Request) => {
  if (req.headers.get("x-webhook-secret") !== env("WEBHOOK_SECRET")) {
    return new Response("forbidden", { status: 403 });
  }
  const hook = (await req.json()) as Webhook;
  const admin = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));
  // 신고는 관리자 기기 모두에게, 경기 웹훅은 차례인 좌석에게 보낸다.
  let uids: string[];
  let payload: Record<string, unknown>;
  // 초대의 게임. 그 게임을 모른다고 알린 기기에는 초대 푸시를 보내지 않는다.
  let inviteGame: string | null = null;
  const adminPlan = planAdminNotification(hook);
  if (hook.table === "room_invites") {
    // 초대는 받은 사람에게만 보낸다. 보낸 사람의 이름과 방의 게임은 서비스 키로 읽는다.
    const record = hook.record as unknown as { from_uid: string; room_id: string };
    const [{ data: from }, { data: room }] = await Promise.all([
      admin.from("accounts").select("nickname, tag, nickname_hidden").eq("uid", record.from_uid).maybeSingle(),
      admin.from("rooms").select("game").eq("id", record.room_id).maybeSingle(),
    ]);
    const name = from ? `${from.nickname_hidden ? "플레이어" : from.nickname}#${String(from.tag).padStart(4, "0")}` : "누군가";
    const plan = planInviteNotification(hook, name, room?.game ?? "");
    if (!plan) return Response.json({ sent: 0, skipped: true });
    uids = [plan.to];
    payload = invitePayload(plan);
    inviteGame = room?.game ?? null;
  } else if (hook.table === "tournaments") {
    // 결승이 열리면 사람 결승 진출자 모두에게 보낸다.
    const plan = planTournamentNotification(hook);
    if (!plan) return Response.json({ sent: 0, skipped: true });
    uids = plan.uids;
    payload = notificationPayload(plan, plan.matchID);
  } else if (adminPlan) {
    const { data: admins, error } = await admin.from("app_admins").select("uid");
    if (error) return Response.json({ error: error.message }, { status: 500 });
    uids = (admins ?? []).map((a: { uid: string }) => a.uid);
    payload = adminPayload(adminPlan);
  } else {
    const plan = planNotification(hook);
    if (!plan) return Response.json({ sent: 0, skipped: true });
    uids = [plan.uid];
    payload = notificationPayload(plan, hook.record.id);
  }
  if (uids.length === 0) return Response.json({ sent: 0 });
  const { data: rows, error } = await admin.from("device_tokens").select("token, games").in("uid", uids);
  if (error) return Response.json({ error: error.message }, { status: 500 });
  const all = (rows ?? []) as { token: string; games: string[] | null }[];
  const tokens = (inviteGame ? invitableTokens(all, inviteGame) : all.map((t) => t.token)).map((token) => ({ token }));
  if (tokens.length === 0) return Response.json({ sent: 0 });

  const apns = {
    keyId: env("APNS_KEY_ID"),
    teamId: env("APNS_TEAM_ID"),
    privateKey: env("APNS_PRIVATE_KEY").replace(/\\n/g, "\n"),
    bundleId: env("APNS_BUNDLE_ID"),
    host: Deno.env.get("APNS_HOST") ?? undefined,
  };
  const jwt = await makeToken(await importPrivateKey(apns.privateKey), apns.keyId, apns.teamId);
  let sent = 0;
  const dead: string[] = [];
  const failures: string[] = [];
  for (const { token } of tokens) {
    const result = await sendPush(token, payload, apns, jwt);
    if (result.ok) sent += 1;
    else if (result.dropToken) dead.push(token);
    else failures.push(`${result.status} ${result.reason}`);
  }
  if (dead.length > 0) await admin.from("device_tokens").delete().in("token", dead);
  return Response.json({ sent, dropped: dead.length, failures });
});
