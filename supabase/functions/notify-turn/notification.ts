interface MatchRecord {
  id: string;
  game: string;
  host_uid: string;
  guest_uid: string | null;
  host_name: string;
  guest_name: string | null;
  status: string;
  turn_seat: number | null;
  /// 3–4좌석 판(P18b). 2좌석 판은 2이거나 없고, seat_uids·seats가 null이다.
  seat_count?: number;
  seat_uids?: (string | null)[] | null;
  seats?: { seat: number; uid: string | null; bot: string | null; dropped: boolean }[] | null;
  /// 4인 토너먼트 대진 판(P18c). 일반 판은 null이거나 없다.
  tournament_id?: string | null;
}

export interface Webhook {
  type: string;
  /// 웹훅을 보낸 표. 없으면 예전 경기 웹훅(matches)이다.
  table?: string;
  record: MatchRecord;
  old_record: MatchRecord | null;
}

const gameNames: Record<string, string> = {
  yacht: "요트 다이스", omok: "오목", cuppong: "컵퐁", alkkagi: "알까기", archery: "활쏘기", matgo: "맞고", seotda: "섯다",
  snakes: "뱀주사위", apple: "사과 게임",
};
type Notification = { uid: string; title: string };

/// 누구에게 무엇을 알릴지 정한다. 네트워크나 런타임 초기화 없이 검증한다.
export function planNotification(hook: Webhook): Notification | null {
  if (hook.table && hook.table !== "matches") return null;
  const { record, old_record } = hook;
  const name = Object.hasOwn(gameNames, record.game) ? gameNames[record.game] : undefined;
  if (!name || record.status === "finished" || record.status === "abandoned") return null;
  // 3–4좌석 판은 방장이 시작할 때 모두 앉아 있으므로 "상대가 들어왔어요"가 없다.
  const group = (record.seat_count ?? 2) > 2;
  // 토너먼트 대진 판은 서버가 두 사람을 함께 앉혀 열고, 결승은 따로 "결승이 열렸어요"를 보낸다.
  if (!group && !record.tournament_id && old_record && old_record.guest_uid === null && record.guest_uid !== null) {
    return record.host_uid ? { uid: record.host_uid, title: `[${name}] 상대가 들어왔어요!` } : null;
  }
  if (record.turn_seat === null || old_record?.turn_seat === record.turn_seat) return null;
  let uid: string | null;
  if (group) {
    // 컴퓨터 차례는 운전 기기가 두고, 빠진 좌석에는 알릴 사람이 없다.
    const seat = record.seats?.[record.turn_seat];
    uid = !seat || seat.bot || seat.dropped ? null : record.seat_uids?.[record.turn_seat] ?? null;
  } else {
    uid = record.turn_seat === 0 ? record.host_uid : record.turn_seat === 1 ? record.guest_uid : null;
  }
  return uid ? { uid, title: `[${name}] 차례가 돌아왔어요!` } : null;
}

interface TournamentRecord {
  id: string;
  game: string;
  stage: string;
  entrants: { seat: number; uid: string | null; bot: string | null; left?: boolean }[];
  games: { players: (number | null)[]; match: string | null }[];
}

/// 두 준결승이 끝나 결승 판이 열리면(stage semifinals → final) 사람 결승 진출자에게 알린다. 앱은 matchID로 결승 판을 연다.
export function planTournamentNotification(hook: Webhook): { uids: string[]; title: string; matchID: string } | null {
  if (hook.table !== "tournaments") return null;
  const record = hook.record as unknown as TournamentRecord;
  const old = hook.old_record as unknown as TournamentRecord | null;
  if (record.stage !== "final" || old?.stage !== "semifinals") return null;
  const name = Object.hasOwn(gameNames, record.game) ? gameNames[record.game] : undefined;
  const final = record.games?.[2];
  if (!name || !final?.match) return null;
  const uids = final.players
    .map((seat) => (seat === null ? undefined : record.entrants?.[seat]))
    .filter((e) => e && !e.bot && !e.left && e.uid)
    .map((e) => e!.uid as string);
  return uids.length > 0 ? { uids, title: `[${name}] 결승이 열렸어요!`, matchID: final.match } : null;
}

export function notificationPayload(plan: { title: string }, matchID: string) {
  return { aps: { alert: { title: plan.title }, sound: "default", "thread-id": matchID }, matchID };
}

/// 신고나 판돈 다툼이 생기면 관리자 기기에 제목만 보낸다. 누구의 일인지는 관리 화면과 DB에서 본다.
export function planAdminNotification(hook: Webhook): { title: string } | null {
  if (hook.type !== "INSERT") return null;
  if (hook.table === "reports") return { title: "신고가 들어왔어요" };
  if (hook.table === "wallet_disputes") return { title: "판돈 결과가 엇갈렸어요" };
  return null;
}

export function adminPayload(plan: { title: string }) {
  return { aps: { alert: { title: plan.title }, sound: "default" }, admin: true };
}

export interface InviteNotification { to: string; title: string; body: string; inviteID: string }

/// 대기실 초대가 생기면 받은 사람에게 "초대가 왔어요"를 보낸다. 앱은 inviteID로 수락·거절 팝업을 연다.
export function planInviteNotification(hook: Webhook, fromName: string, game: string): InviteNotification | null {
  if (hook.table !== "room_invites" || hook.type !== "INSERT") return null;
  const record = hook.record as unknown as { id: string; to_uid: string };
  const title = gameNames[game] ?? "게임";
  return { to: record.to_uid, title: "초대가 왔어요", body: `${fromName} 님이 ${title} 방에 초대했어요`, inviteID: record.id };
}

/** 초대 푸시를 받을 토큰. 앱이 아는 게임 목록을 올린 기기는 그 게임이 있을 때만 받고, 목록이 없는 옛 기기는 지금처럼 받는다. */
export function invitableTokens(tokens: { token: string; games: string[] | null }[], game: string): string[] {
  return tokens.filter((t) => t.games == null || t.games.includes(game)).map((t) => t.token);
}

export function invitePayload(plan: InviteNotification) {
  return { aps: { alert: { title: plan.title, body: plan.body }, sound: "default" }, inviteID: plan.inviteID };
}
