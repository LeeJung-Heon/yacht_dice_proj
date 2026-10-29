import { assertEquals } from "jsr:@std/assert@1";
import { adminPayload, invitePayload, planAdminNotification, planInviteNotification, planNotification, notificationPayload, type Webhook } from "./notification.ts";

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
