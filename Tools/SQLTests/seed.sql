-- 예전 앱이 남긴 행: 진행 중 오목(규칙 2), 규칙 없는 요트, 끝난 판, 대기 방. 트리거를 끄고 넣는다.
set session_replication_role = replica;
insert into auth.users(id, is_anonymous) values
 ('00000000-0000-0000-0000-00000000000a', true), ('00000000-0000-0000-0000-00000000000b', true),
 ('00000000-0000-0000-0000-00000000000c', true), ('00000000-0000-0000-0000-00000000000d', true);
insert into public.matches(id, code, host_uid, guest_uid, host_name, guest_name, game, log, status, event_count, turn_seat) values
 ('10000000-0000-0000-0000-000000000001','100001','00000000-0000-0000-0000-00000000000a','00000000-0000-0000-0000-00000000000b','A','B','omok','{"rulesVersion":2,"moves":[{"x":7,"y":7}]}','playing',1,1),
 ('10000000-0000-0000-0000-000000000002','100002','00000000-0000-0000-0000-00000000000a','00000000-0000-0000-0000-00000000000b','A','B','yacht','{"formatVersion":1,"playerCount":2,"events":[]}','playing',0,0),
 ('10000000-0000-0000-0000-000000000003','100003','00000000-0000-0000-0000-00000000000c','00000000-0000-0000-0000-00000000000d','C','D','omok','{"rulesVersion":2,"moves":[]}','finished',9,null),
 ('10000000-0000-0000-0000-000000000004','100004','00000000-0000-0000-0000-00000000000c',null,'C',null,'omok','{"rulesVersion":2,"moves":[]}','waiting',0,null);
set session_replication_role = origin;
