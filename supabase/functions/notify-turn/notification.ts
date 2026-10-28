interface MatchRecord {
  id: string;
  game: string;
  host_uid: string;
  guest_uid: string | null;
  host_name: string;
  guest_name: string | null;
  status: string;
  turn_seat: number | null;
}

export interface Webhook {
  type: string;
  /// 웹훅을 보낸 표. 없으면 예전 경기 웹훅(matches)이다.
  table?: string;
  record: MatchRecord;
  old_record: MatchRecord | null;
}

const gameNames: Record<string, string> = {
  yacht: "요트 다이스", omok: "오목", cuppong: "컵퐁", alkkagi: "알까기", archery: "활쏘기",
};
type Notification = { uid: string; title: string };

/// 누구에게 무엇을 알릴지 정한다. 네트워크나 런타임 초기화 없이 검증한다.
export function planNotification(hook: Webhook): Notification | null {
  if (hook.table && hook.table !== "matches") return null;
  const { record, old_record } = hook;
  const name = Object.hasOwn(gameNames, record.game) ? gameNames[record.game] : undefined;
  if (!name || record.status === "finished" || record.status === "abandoned") return null;
  if (old_record && old_record.guest_uid === null && record.guest_uid !== null) {
    return record.host_uid ? { uid: record.host_uid, title: `[${name}] 상대가 들어왔어요!` } : null;
  }
  if (record.turn_seat === null || old_record?.turn_seat === record.turn_seat) return null;
  const uid = record.turn_seat === 0 ? record.host_uid : record.turn_seat === 1 ? record.guest_uid : null;
  return uid ? { uid, title: `[${name}] 차례가 돌아왔어요!` } : null;
}

export function notificationPayload(plan: Notification, matchID: string) {
  return { aps: { alert: { title: plan.title }, sound: "default", "thread-id": matchID }, matchID };
}

/// 신고가 들어오면 관리자 기기에 제목만 보낸다. 누구의 신고인지는 관리 화면에서 본다.
export function planAdminNotification(hook: Webhook): { title: string } | null {
  return hook.table === "reports" && hook.type === "INSERT" ? { title: "신고가 들어왔어요" } : null;
}

export function adminPayload(plan: { title: string }) {
  return { aps: { alert: { title: plan.title }, sound: "default" }, admin: true };
}
