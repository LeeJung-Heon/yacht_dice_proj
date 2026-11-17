"""방 사로가 판과 대진에 보존되고 구형 호출도 열리는지 확인한다."""
from harness import *

def make(host, venue='snow', capacity=2):
    tail = '' if venue is None else f", p_archery_venue => '{venue}'"
    return as_user(host, f"select public.create_room('archery', '사로', 10000, {capacity}::smallint{tail});")

def start(host, rid):
    return json.loads(as_user(host, f'''select public.start_room('{rid}', '{{"rulesVersion":2,"moves":[]}}');'''))

def test_선택과_구형호출과_검사():
    h = account_user('방장')
    for venue in ['dusk', 'forest', 'snow', 'coast', 'random', None]:
        rid = make(h, venue)
        assert row('rooms', f"id='{rid}'")['archery_venue'] == venue
        assert json.loads(as_user(h, f"select public.room_state('{rid}');"))['archeryVenue'] == venue
        assert json.loads(as_user(h, "select public.lobby_rooms('archery');"))[0]['archeryVenue'] == venue
        as_user(h, f"select public.add_room_bot('{rid}', 'normal');")
        assert start(h, rid)['archeryVenue'] == venue
    assert 'invalid venue' in err(h, "select public.create_room('archery','사로',10000,2::smallint,p_archery_venue=>'invalid');")

def test_두사람_서버판에_사로를_보관한다():
    h, g = account_user('방장'), account_user('손님')
    rid = make(h)
    as_user(g, f"select public.join_room('{rid}', null);")
    as_user(g, f"select public.set_ready('{rid}', true);")
    m = start(h, rid)['match']
    assert m['archery_venue'] == 'snow'
    assert row('matches', f"id='{m['id']}'")['archery_venue'] == 'snow'
    assert 'archery venue is server only' in err(h, f"update public.matches set archery_venue='coast' where id='{m['id']}';")

def test_토너먼트_모든_판에_사로를_보관한다():
    h = account_user('방장')
    rid = make(h, 'coast', 4)
    for _ in range(3): as_user(h, f"select public.add_room_bot('{rid}', 'normal');")
    start(h, rid)
    t = row('tournaments', f"room_id='{rid}'")
    assert t['log']['archeryVenue'] == 'coast'
    assert sql(f"select bool_and(archery_venue = 'coast') from public.matches where tournament_id='{t['id']}'") == 't'
    mid = sql(f"select id from public.matches where tournament_id='{t['id']}' and status='playing'")
    sql(f"set yacht.clock='on'; set yacht.opening='on'; update public.matches set status='finished', winner_seat=0, turn_seat=null, event_count=event_count+1 where id='{mid}';")
    final = row('matches', f"tournament_id='{t['id']}' and bracket_game=2")
    assert final is not None and final['archery_venue'] == 'coast'

if __name__ == '__main__': run_tests(globals())
