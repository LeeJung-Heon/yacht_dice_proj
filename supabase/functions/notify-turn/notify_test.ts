import { assertEquals } from "jsr:@std/assert@1";
import { adminPayload, invitableTokens, invitePayload, planAdminNotification, planInviteNotification, planNotification, planTournamentNotification, notificationPayload, type Webhook } from "./notification.ts";

function hook(game = "yacht"): Webhook {
  const old = { id: "match", game, host_uid: "host", guest_uid: "guest", host_name: "A", guest_name: "B", status: "playing", turn_seat: 0 };
  return { type: "UPDATE", record: { ...old, turn_seat: 1 }, old_record: old };
}
for (const [game, name] of Object.entries({ yacht: "요트 다이스", omok: "오목", cuppong: "컵퐁", alkkagi: "알까기", archery: "활쏘기" })) {
  Deno.test(`${name} 차례 알림은 게임 이름을 붙인 제목만 보낸다`, () => {
    assertEquals(planNotification(hook(game)), { uid: "guest", title: `[${name}] 차례가 돌아왔어요!` });
    const host = hook(game); host.old_record!.turn_seat = 1; host.record.turn_seat = 0;
    assertEquals(planNotification(host), { uid: "host", title: `[${name}] 차례가 돌아왔어요!` });
  });
  Deno.test(`${name} 입장 알림은 방장에게 제목만 보낸다`, () => {
    const joined = hook(game); joined.old_record!.guest_uid = null; joined.record.turn_seat = null;
    assertEquals(planNotification(joined), { uid: "host", title: `[${name}] 상대가 들어왔어요!` });
  });
}
Deno.test("끝난 판은 입장 전환이 함께 있어도 보내지 않는다", () => {
  for (const status of ["finished", "abandoned"]) {
    const ended = hook(); ended.record.status = status; ended.old_record!.guest_uid = null;
    assertEquals(planNotification(ended), null);
  }
});
Deno.test("같은 차례·빈 차례·모르는 게임·빈 수신자는 보내지 않는다", () => {
  const same = hook(); same.record.turn_seat = 0; assertEquals(planNotification(same), null);
  same.record.turn_seat = null; assertEquals(planNotification(same), null);
  assertEquals(planNotification(hook("unknown")), null);
  const absent = hook(); absent.old_record!.guest_uid = null; absent.record.guest_uid = null;
  assertEquals(planNotification(absent), null);
});
Deno.test("APNs 실제 페이로드는 alert 제목만 넣고 경기 ID를 유지한다", () => {
  const plan = planNotification(hook())!;
  assertEquals(notificationPayload(plan, "match"), {
    aps: { alert: { title: "[요트 다이스] 차례가 돌아왔어요!" }, sound: "default", "thread-id": "match" },
    matchID: "match",
  });
});

Deno.test("신고 웹훅은 관리자에게 제목만 보내고 관리 화면 표시를 싣는다", () => {
  const report = { type: "INSERT", table: "reports", record: { id: 1, target: "t", kind: "photo" }, old_record: null } as unknown as Webhook;
  assertEquals(planAdminNotification(report), { title: "신고가 들어왔어요" });
  assertEquals(planNotification(report), null);
  assertEquals(adminPayload(planAdminNotification(report)!), { aps: { alert: { title: "신고가 들어왔어요" }, sound: "default" }, admin: true });
  assertEquals(planAdminNotification(hook()), null);
});

Deno.test("판돈 다툼은 관리자에게 제목만 보낸다", () => {
  const dispute = { type: "INSERT", table: "wallet_disputes", record: { id: 1, match_id: "match" }, old_record: null } as unknown as Webhook;
  assertEquals(planAdminNotification(dispute), { title: "판돈 결과가 엇갈렸어요" });
  assertEquals(planNotification(dispute), null);
  assertEquals(planAdminNotification({ ...dispute, type: "UPDATE" }), null);
});

Deno.test("초대 웹훅은 받은 사람에게 보낸 사람과 게임을 알린다", () => {
  const invite = { type: "INSERT", table: "room_invites", record: { id: "inv", room_id: "room", from_uid: "a", to_uid: "b" }, old_record: null } as unknown as Webhook;
  const plan = planInviteNotification(invite, "주사위#0042", "yacht");
  assertEquals(plan, { to: "b", title: "초대가 왔어요", body: "주사위#0042 님이 요트 다이스 방에 초대했어요", inviteID: "inv" });
  assertEquals(invitePayload(plan!), { aps: { alert: { title: "초대가 왔어요", body: "주사위#0042 님이 요트 다이스 방에 초대했어요" }, sound: "default" }, inviteID: "inv" });
  assertEquals(planInviteNotification({ ...invite, type: "UPDATE" }, "x", "omok"), null);
  assertEquals(planInviteNotification(hook(), "x", "omok"), null);
  assertEquals(planAdminNotification(invite), null);
  assertEquals(planNotification(invite), null);
});

function groupHook(turn: number, seats: Array<{ uid: string | null; bot: string | null; dropped: boolean }>): Webhook {
  const old = {
    id: "match", game: "yacht", host_uid: "a", guest_uid: null, host_name: "A", guest_name: null, status: "playing", turn_seat: 0,
    seat_count: seats.length, seat_uids: seats.map((s) => s.uid),
    seats: seats.map((s, seat) => ({ seat, uid: s.uid, name: "x", avatarStyle: null, bot: s.bot, dropped: s.dropped, rank: null })),
  };
  return { type: "UPDATE", record: { ...old, turn_seat: turn }, old_record: old };
}
const four = [
  { uid: "a", bot: null, dropped: false }, { uid: "b", bot: null, dropped: false },
  { uid: "c", bot: null, dropped: false }, { uid: null, bot: "normal", dropped: false },
];
Deno.test("plan: N좌석 turn_seat 2의 사람에게 보낸다", () => {
  assertEquals(planNotification(groupHook(2, four)), { uid: "c", title: "[요트 다이스] 차례가 돌아왔어요!" });
  assertEquals(planNotification(groupHook(1, four)), { uid: "b", title: "[요트 다이스] 차례가 돌아왔어요!" });
});
Deno.test("plan: 컴퓨터 차례면 보내지 않는다", () => {
  assertEquals(planNotification(groupHook(3, four)), null);
});
Deno.test("plan: 빠진 좌석과 N좌석의 입장 전환에는 보내지 않는다", () => {
  const dropped = four.map((s, i) => (i === 2 ? { ...s, dropped: true } : s));
  assertEquals(planNotification(groupHook(2, dropped)), null);
  const joined = groupHook(1, four); joined.record.guest_uid = "b";
  assertEquals(planNotification(joined), { uid: "b", title: "[요트 다이스] 차례가 돌아왔어요!" });
});

function tournamentHook(stage: string, finalPlayers: (number | null)[], bots: (string | null)[], oldStage = "semifinals"): Webhook {
  const entrants = bots.map((bot, seat) => ({ seat, uid: bot ? null : `u${seat}`, name: `p${seat}`, avatarStyle: null, bot }));
  const games = [
    { players: [0, 1], match: "a", winner: 0, how: "played" },
    { players: [2, 3], match: "b", winner: 2, how: "played" },
    { players: finalPlayers, match: stage === "final" ? "final" : null, winner: null, how: null },
  ];
  const old = { id: "t", room_id: "room", game: "archery", stage: oldStage, entrants, games, champion: null };
  return { type: "UPDATE", table: "tournaments", record: { ...old, stage }, old_record: old } as unknown as Webhook;
}
const humans = [null, null, null, null];
Deno.test("planTournamentNotification: 결승이 열리면 사람 결승 진출자 둘에게 보낸다", () => {
  assertEquals(planTournamentNotification(tournamentHook("final", [0, 2], humans)),
    { uids: ["u0", "u2"], title: "[활쏘기] 결승이 열렸어요!", matchID: "final" });
});
Deno.test("planTournamentNotification: 컴퓨터 결승 진출자는 빼고 보낸다", () => {
  assertEquals(planTournamentNotification(tournamentHook("final", [0, 2], [null, null, "normal", "easy"])),
    { uids: ["u0"], title: "[활쏘기] 결승이 열렸어요!", matchID: "final" });
  const left = tournamentHook("final", [0, 2], humans);
  (left.record as unknown as { entrants: { left?: boolean }[] }).entrants[2].left = true;
  assertEquals(planTournamentNotification(left)?.uids, ["u0"]);
});
Deno.test("planTournamentNotification: 결승이 아닌 단계 바뀜은 보내지 않는다", () => {
  assertEquals(planTournamentNotification(tournamentHook("finished", [0, 2], humans)), null);
  assertEquals(planTournamentNotification(tournamentHook("final", [0, 2], humans, "final")), null);
  assertEquals(planTournamentNotification(tournamentHook("void", [null, null], humans)), null);
  assertEquals(planTournamentNotification(hook("archery")), null);
  assertEquals(planNotification(tournamentHook("final", [0, 2], humans)), null);
});
Deno.test("planNotification: 컴퓨터 손님 차례는 보내지 않는다", () => {
  const bot = hook("archery"); bot.record.guest_uid = null; bot.old_record!.guest_uid = null;
  assertEquals(planNotification(bot), null);
  bot.old_record!.turn_seat = 1; bot.record.turn_seat = 0;
  assertEquals(planNotification(bot), { uid: "host", title: "[활쏘기] 차례가 돌아왔어요!" });
});
Deno.test("planNotification: 토너먼트 대진 판이 열릴 때는 상대가 들어왔어요를 보내지 않는다", () => {
  const opened = hook("archery"); opened.old_record!.guest_uid = null; opened.record.turn_seat = null;
  (opened.record as unknown as { tournament_id: string }).tournament_id = "t";
  assertEquals(planNotification(opened), null);
});

Deno.test("맞고 차례 알림과 초대는 맞고 이름을 쓰고 패 정보를 싣지 않는다", () => {
  const turn = hook("matgo");
  (turn.record as unknown as Record<string, unknown>).log = { matgo: { floor: ["01-gwang"], handCounts: [10, 9] } };
  const plan = planNotification(turn);
  assertEquals(plan, { uid: "guest", title: "[맞고] 차례가 돌아왔어요!" });
  assertEquals(JSON.stringify(notificationPayload(plan!, "match")).includes("01-gwang"), false);
  const invite = { type: "INSERT", table: "room_invites", record: { id: "invite", to_uid: "to" }, old_record: null } as unknown as Webhook;
  assertEquals(planInviteNotification(invite, "A", "matgo")?.body, "A 님이 맞고 방에 초대했어요");
});

Deno.test("섯다 차례 알림과 초대는 섯다 이름을 쓰고 패 정보를 싣지 않는다", () => {
  const turn = hook("seotda");
  (turn.record as unknown as Record<string, unknown>).log = {
    seotda: { cardCounts: [2, 2], events: [{ type: "showdown", hands: { "0": ["03-gwang", "08-gwang"] } }] },
  };
  const plan = planNotification(turn);
  assertEquals(plan, { uid: "guest", title: "[섯다] 차례가 돌아왔어요!" });
  const payload = JSON.stringify(notificationPayload(plan!, "match"));
  assertEquals(payload.includes("03-gwang") || payload.includes("log"), false);
  const invite = { type: "INSERT", table: "room_invites", record: { id: "invite", to_uid: "to" }, old_record: null } as unknown as Webhook;
  assertEquals(planInviteNotification(invite, "A", "seotda")?.body, "A 님이 섯다 방에 초대했어요");
});

Deno.test("뱀주사위 차례 알림과 초대는 뱀주사위 이름을 쓰고 판 상태를 싣지 않는다", () => {
  const turn = hook("snakes");
  (turn.record as unknown as Record<string, unknown>).log = {
    snakes: { map: "gym", positions: [12, 35], events: [{ type: "rolled", seat: 0, dice: { a: 3, b: 4 } }] },
  };
  const plan = planNotification(turn);
  assertEquals(plan, { uid: "guest", title: "[뱀주사위] 차례가 돌아왔어요!" });
  const payload = JSON.stringify(notificationPayload(plan!, "match"));
  assertEquals(payload.includes("log") || payload.includes("positions") || payload.includes("rolled"), false);
  // 더블은 같은 사람이 다시 굴려 차례 좌석이 그대로이므로 알리지 않는다.
  const double = hook("snakes"); double.record.turn_seat = 0;
  assertEquals(planNotification(double), null);
  const invite = { type: "INSERT", table: "room_invites", record: { id: "invite", to_uid: "to" }, old_record: null } as unknown as Webhook;
  assertEquals(planInviteNotification(invite, "A", "snakes")?.body, "A 님이 뱀주사위 방에 초대했어요");
});

Deno.test("사과 게임은 턴이 없어 턴 알림을 보내지 않고, 초대는 사과 게임 이름으로 사과를 아는 기기에만 보낸다", () => {
  const clear = hook("apple"); clear.old_record!.turn_seat = null; clear.record.turn_seat = null;
  assertEquals(planNotification(clear), null);
  const invite = { type: "INSERT", table: "room_invites", record: { id: "invite", to_uid: "to" }, old_record: null } as unknown as Webhook;
  assertEquals(planInviteNotification(invite, "A", "apple")?.body, "A 님이 사과 게임 방에 초대했어요");
  const tokens = [{ token: "old", games: null }, { token: "new", games: ["snakes", "apple"] }, { token: "noapple", games: ["snakes"] }];
  assertEquals(invitableTokens(tokens, "apple"), ["old", "new"]);
});

Deno.test("초대 푸시는 그 게임을 모른다고 알린 기기에는 보내지 않고, 게임을 알리지 않은 옛 기기에는 보낸다", () => {
  const tokens = [{ token: "old", games: null }, { token: "new", games: ["yacht", "snakes"] }, { token: "nosnakes", games: ["yacht"] }];
  assertEquals(invitableTokens(tokens, "snakes"), ["old", "new"]);
  assertEquals(invitableTokens(tokens, "yacht"), ["old", "new", "nosnakes"]);
});
