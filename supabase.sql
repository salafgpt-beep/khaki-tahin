-- ============================================================
-- تەحینی خۆماڵی خاکی: هەموو سێرڤەرەکە لەم فایلەدایە.
-- لە Supabase بچۆ بۆ SQL Editor، هەمووی لێرە دابنێ و Run دابگرە.
-- لە کۆتاییدا «کۆدی دامەزراندن» پیشان دەدات. هەڵیبگرە بۆ یەکەم چوونە ناو ئەپی ئەدمین.
-- دووبارە جێبەجێکردنی هیچ زانیارییەک ناسڕێتەوە.
-- ============================================================
create extension if not exists pgcrypto with schema extensions;

-- Nothing in this schema is reachable from the internet; only public.khaki_api() below is.
create schema if not exists khaki;
revoke all on schema khaki from public;

create table if not exists khaki.docs    (k text primary key, v jsonb not null);
create table if not exists khaki.papers  (rev int primary key, body jsonb not null);
create table if not exists khaki.people  (round text, phone text, name text not null, sess text not null, rev int not null, at bigint not null, done jsonb, primary key (round, phone));
create table if not exists khaki.winners (round text, phone text, body jsonb not null, primary key (round, phone));
create table if not exists khaki.logins  (token text primary key, expires timestamptz not null);
create table if not exists khaki.hits    (k text primary key, n int not null, until timestamptz not null);
create table if not exists khaki.images  (id text primary key, data text not null, at timestamptz not null default now());
alter table khaki.images enable row level security;
alter table khaki.people add column if not exists ans jsonb;
-- "phone" is the key of a participant: a mobile number in old rounds, now "d" + the id of the device.
alter table khaki.people add column if not exists city text not null default '';
alter table khaki.people add column if not exists note text not null default '';
alter table khaki.docs enable row level security;    alter table khaki.papers enable row level security;
alter table khaki.people enable row level security;  alter table khaki.winners enable row level security;
alter table khaki.logins enable row level security;  alter table khaki.hits enable row level security;

create or replace function khaki.now_ms() returns bigint language sql volatile as $$ select floor(extract(epoch from clock_timestamp()) * 1000)::bigint $$;
create or replace function khaki.rid(n int) returns text language sql volatile set search_path = '' as $$ select encode(extensions.gen_random_bytes(n), 'hex') $$;
create or replace function khaki.fail(code text) returns void language plpgsql as $$ begin raise exception '%', code using errcode = 'KH001'; end $$;
create or replace function khaki.txt(v jsonb, k text, lim int) returns text language sql immutable as $$ select left(btrim(coalesce(v->>k, '')), lim) $$;
create or replace function khaki.num(v jsonb, k text, lo numeric, hi numeric, d numeric) returns numeric language sql immutable as
$$ select case when coalesce(v->>k, '') ~ '^-?\d{1,15}(\.\d+)?$' then least(hi, greatest(lo, round((v->>k)::numeric))) else d end $$;
create or replace function khaki.arr(v jsonb, k text) returns jsonb language sql immutable as $$ select case when jsonb_typeof(v->k) = 'array' then v->k else '[]'::jsonb end $$;

-- Uniform random whole number in [0, n)
create or replace function khaki.pick(n int) returns int language plpgsql volatile set search_path = '' as $$
declare x bigint; top bigint := (4294967296 / n) * n;
begin
  loop
    x := ('x' || encode(extensions.gen_random_bytes(4), 'hex'))::bit(32)::bigint & 4294967295;
    if x < top then return (x % n)::int; end if;
  end loop;
end $$;

create or replace function khaki.phone(raw text) returns text language plpgsql immutable as $$
declare d text := regexp_replace(translate(coalesce(raw, ''), '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789'), '[^0-9]', '', 'g');
begin
  d := regexp_replace(d, '^(00964|964)', ''); d := regexp_replace(d, '^0+', '');
  return case when d ~ '^7[0-9]{9}$' then '0' || d end;
end $$;

-- The same password typed on a Kurdish, Persian or Latin number row is the same password.
create or replace function khaki.pw_ok(pw text, h text) returns boolean language plpgsql volatile set search_path = '' as $$
declare l text := translate(coalesce(pw, ''), '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789'); t text;
begin
  foreach t in array array(select distinct unnest(array[coalesce(pw, ''), l, translate(l, '0123456789', '٠١٢٣٤٥٦٧٨٩'), translate(l, '0123456789', '۰۱۲۳۴۵۶۷۸۹')])) loop
    if extensions.crypt(left(t, 72), h) = h then return true; end if;
  end loop;
  return false;
end $$;

create or replace function khaki.limit_hits(key text, max int, secs int) returns void language plpgsql set search_path = '' as $$
declare c int;
begin
  insert into khaki.hits as h values (key, 1, clock_timestamp() + make_interval(secs => secs))
  on conflict (k) do update set n = case when h.until < clock_timestamp() then 1 else h.n + 1 end,
    until = case when h.until < clock_timestamp() then excluded.until else h.until end returning n into c;
  if c > max then perform khaki.fail('slow_down'); end if;
end $$;

create or replace function khaki.status(c jsonb) returns text language sql volatile as $$
  select case when not coalesce((c->'round'->>'opened')::boolean, true) or (c->'round'->>'startsAt')::bigint > khaki.now_ms() then 'empty'
              when (c->'round'->>'closed')::boolean or (c->'round'->>'endsAt')::bigint <= khaki.now_ms() then 'closed'
              when jsonb_array_length(c->'mcq') + jsonb_array_length(c->'tf') = 0 then 'empty' else 'open' end $$;
create or replace function khaki.need(total int, pct numeric) returns int language sql immutable as $$ select ceil(total * pct / 100)::int $$;

-- Checks everything the admin app sends before it is stored.
create or replace function khaki.clean(c jsonb) returns jsonb language plpgsql set search_path = '' as $$
declare q jsonb; o jsonb; mcq jsonb := '[]'; tf jsonb := '[]'; tips jsonb := '[]'; items jsonb := '[]'; a int; pl text;
begin
  for q in select * from jsonb_array_elements(khaki.arr(c, 'mcq')) loop
    select coalesce(jsonb_agg(left(btrim(x), 200) order by n), '[]') into o from jsonb_array_elements_text(khaki.arr(q, 'opts')) with ordinality t(x, n) where btrim(x) <> '';
    a := khaki.num(q, 'a', 0, 9, 0);
    if khaki.txt(q, 'q', 500) = '' or jsonb_array_length(o) not between 2 and 6 or a >= jsonb_array_length(o) then perform khaki.fail('bad_question'); end if;
    mcq := mcq || jsonb_build_array(jsonb_build_object('id', coalesce(nullif(khaki.txt(q, 'id', 20), ''), khaki.rid(5)), 'q', khaki.txt(q, 'q', 500), 'opts', o, 'a', a, 'pts', khaki.num(q, 'pts', 1, 100, 10)));
  end loop;
  for q in select * from jsonb_array_elements(khaki.arr(c, 'tf')) loop
    if khaki.txt(q, 'q', 500) = '' then perform khaki.fail('bad_question'); end if;
    tf := tf || jsonb_build_array(jsonb_build_object('id', coalesce(nullif(khaki.txt(q, 'id', 20), ''), khaki.rid(5)), 'q', khaki.txt(q, 'q', 500), 'a', coalesce(q->'a' = 'true'::jsonb, false), 'pts', khaki.num(q, 'pts', 1, 100, 10)));
  end loop;
  for q in select * from jsonb_array_elements(khaki.arr(c, 'tips')) loop
    if khaki.txt(q, 'text', 1500) = '' then perform khaki.fail('bad_tip'); end if;
    pl := coalesce(q->>'place', '');
    tips := tips || jsonb_build_array(jsonb_build_object('id', coalesce(nullif(khaki.txt(q, 'id', 20), ''), khaki.rid(5)), 'title', khaki.txt(q, 'title', 120), 'text', khaki.txt(q, 'text', 1500),
      'place', case when pl ~ '^(start|mid|end|(mcq|tf):[0-9]+)$' then pl else 'mid' end));
  end loop;
  for q in select * from jsonb_array_elements(khaki.arr(c, 'items')) limit 12 loop
    if khaki.txt(q, 'name', 80) = '' then perform khaki.fail('bad_item'); end if;
    items := items || jsonb_build_array(jsonb_build_object('id', coalesce(nullif(khaki.txt(q, 'id', 20), ''), khaki.rid(5)), 'name', khaki.txt(q, 'name', 80), 'size', khaki.txt(q, 'size', 40), 'price', khaki.num(q, 'price', 0, 1000000000, 0), 'img', case when q->>'img' ~ '^[0-9a-f]{20}$' then q->>'img' end));
  end loop;
  return jsonb_build_object('mcq', mcq, 'tf', tf, 'tips', tips, 'items', items, 'perQ', khaki.num(c, 'perQ', 0, 600, 0), 'passPercent', khaki.num(c, 'passPercent', 0, 100, 75),
    'prize', khaki.txt(c, 'prize', 200), 'about', khaki.txt(c, 'about', 1200), 'review', case when c->>'review' = 'end' then 'end' else 'now' end,
    'photos', (select coalesce(jsonb_agg(x order by i), '[]') from jsonb_array_elements_text(khaki.arr(c, 'photos')) with ordinality z(x, i) where x ~ '^[0-9a-f]{20}$' and i <= 12),
    -- Every wording, colour, number and picture of the site, as plain text by name.
    'site', (select coalesce(jsonb_object_agg(key, left(btrim(value), 600)), '{}') from (select key, value from jsonb_each_text(case when jsonb_typeof(c->'site') = 'object' then c->'site' else '{}'::jsonb end) where key ~ '^[A-Za-z0-9]{1,24}$' and btrim(value) <> '' order by key limit 90) z));
end $$;

create or replace function khaki.winners_of(r text) returns jsonb language sql stable set search_path = '' as
$$ select coalesce(jsonb_agg(body order by (body->>'at')::bigint desc), '[]') from khaki.winners where round = r $$;
create or replace function khaki.people_of(r text) returns jsonb language sql stable set search_path = '' as
$$ select coalesce(jsonb_agg(jsonb_build_object('name', name, 'city', city, 'note', note, 'phone', phone, 'at', at, 'done', done) order by at), '[]') from khaki.people where round = r $$;

-- One participant's paper with the right answers beside their own.
create or replace function khaki.review(rv int, ans jsonb) returns jsonb language sql stable set search_path = '' as
$$ select jsonb_agg(jsonb_build_object('q', q->'q', 'opts', q->'opts', 'a', q->'a', 'pts', coalesce(q->'pts', '10'), 'mine', ans->(q->>'id')) order by part, i)
   from (select 1 part, q, i from khaki.papers p, jsonb_array_elements(p.body->'mcq') with ordinality z(q, i) where p.rev = rv
         union all select 2, q, i from khaki.papers p, jsonb_array_elements(p.body->'tf') with ordinality z(q, i) where p.rev = rv) y where ans is not null $$;

create or replace function khaki.overview() returns jsonb language plpgsql volatile set search_path = '' as $$
declare c jsonb := (select v from khaki.docs where k = 'cfg');
begin
  return jsonb_build_object('now', khaki.now_ms(), 'status', khaki.status(c), 'cfg', c, 'need', khaki.need(jsonb_array_length(c->'mcq') + jsonb_array_length(c->'tf'), (c->>'passPercent')::numeric),
    'people', khaki.people_of(c->'round'->>'id'), 'winners', khaki.winners_of(c->'round'->>'id'), 'archive', coalesce((select v from khaki.docs where k = 'archive'), '[]'));
end $$;

create or replace function khaki.login() returns jsonb language plpgsql set search_path = '' as $$
declare t text := khaki.rid(32);
begin
  delete from khaki.logins where expires < now(); delete from khaki.hits where until < now();
  insert into khaki.logins values (encode(extensions.digest(t, 'sha256'), 'hex'), now() + interval '30 days');
  return jsonb_build_object('token', t);
end $$;

-- Every action of both apps. Throws KH001 with a short code when something is refused.
create or replace function khaki.run(action text, b jsonb, token text, ip text) returns jsonb language plpgsql volatile set search_path = '' as $$
declare
  c jsonb; r text; p text; nm text; s text; paper jsonb; e khaki.people; w khaki.people; ends bigint; closes bigint;
  m int; t int; mt int; tt int; needed int; pe int; pt int; code text; n int; ar jsonb; x jsonb; nx jsonb; closing boolean; was boolean; names jsonb;
  abc constant text := '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
begin
  select v into c from khaki.docs where k = 'cfg'; r := c->'round'->>'id';
  n := jsonb_array_length(c->'mcq') + jsonb_array_length(c->'tf');

  if action = 'state' then
    x := khaki.winners_of(r);
    if x = '[]' then x := coalesce(khaki.winners_of((select v->0->>'id' from khaki.docs where k = 'archive')), '[]'); end if;
    return jsonb_build_object('now', khaki.now_ms(), 'status', khaki.status(c), 'round', jsonb_build_object('id', r, 'title', c->'round'->'title', 'endsAt', c->'round'->'endsAt', 'startsAt', case when (c->'round'->>'opened')::boolean then c->'round'->'startsAt' end),
      'counts', jsonb_build_object('mcq', jsonb_array_length(c->'mcq'), 'tf', jsonb_array_length(c->'tf'), 'total', n, 'need', khaki.need(n, (c->>'passPercent')::numeric)),
      'pass', c->'passPercent', 'perQ', c->'perQ', 'prize', c->'prize', 'about', c->'about', 'items', c->'items', 'photos', coalesce(c->'photos', '[]'), 'site', coalesce(c->'site', '{}'),
      'winners', (select coalesce(jsonb_agg(jsonb_build_object('name', y->>'name', 'city', coalesce(y->>'city', ''), 'phone', case when y->>'phone' like '0%' then left(y->>'phone', 4) || '•••' || right(y->>'phone', 3) else '' end)), '[]') from jsonb_array_elements(x) y where (y->>'shown')::boolean));

  elsif action = 'image' then
    select data into s from khaki.images where id = b->>'id'; if not found then perform khaki.fail('gone'); end if;
    return jsonb_build_object('data', s);

  elsif action = 'start' then
    perform khaki.limit_hits('s:' || ip, 60, 60);
    if khaki.status(c) <> 'open' then perform khaki.fail('closed'); end if;
    nm := khaki.txt(b, 'name', 60); if length(nm) < 2 then perform khaki.fail('bad_name'); end if;
    if b ? 'dev' then
      if length(khaki.txt(b, 'city', 40)) < 2 then perform khaki.fail('bad_city'); end if;
      if coalesce(b->>'dev', '') !~ '^[0-9a-f]{20}$' then perform khaki.fail('bad_device'); end if;
      p := 'd' || (b->>'dev');
    else p := khaki.phone(b->>'phone'); if p is null then perform khaki.fail('bad_phone'); end if;
    end if;
    s := khaki.rid(12);
    insert into khaki.papers values ((c->>'rev')::int, jsonb_build_object('mcq', c->'mcq', 'tf', c->'tf', 'pass', c->'passPercent')) on conflict do nothing;
    insert into khaki.people (round, phone, name, city, sess, rev, at) values (r, p, nm, khaki.txt(b, 'city', 40), s, (c->>'rev')::int, khaki.now_ms()) on conflict do nothing;
    if not found then perform khaki.fail('already'); end if;
    return jsonb_build_object('sess', s, 'phone', p, 'name', nm, 'city', khaki.txt(b, 'city', 40), 'round', r, 'perQ', c->'perQ', 'tips', c->'tips',
      'mcq', (select coalesce(jsonb_agg(q - 'a' order by i), '[]') from jsonb_array_elements(c->'mcq') with ordinality z(q, i)),
      'tf', (select coalesce(jsonb_agg(q - 'a' order by i), '[]') from jsonb_array_elements(c->'tf') with ordinality z(q, i)));

  elsif action = 'note' then
    perform khaki.limit_hits('n:' || ip, 30, 60);
    update khaki.people set note = khaki.txt(b, 'note', 600) where round = b->>'round' and phone = b->>'phone' and sess = b->>'sess';
    if not found then perform khaki.fail('gone'); end if;
    return '{"ok":true}';

  elsif action = 'submit' then
    p := coalesce(khaki.phone(b->>'phone'), b->>'phone');
    select * into e from khaki.people where round = b->>'round' and phone = p and sess = b->>'sess' for update;
    if not found then perform khaki.fail('gone'); end if;
    if e.done is null then
      -- A minute of grace, so answers sent at the buzzer on a slow line still count.
      ends := (c->'round'->>'endsAt')::bigint; closes := case when (c->'round'->>'closed')::boolean then coalesce((c->'round'->>'closedAt')::bigint, 0) end;
      if e.round <> r or khaki.now_ms() > least(ends, closes) + 60000 then perform khaki.fail('closed'); end if;
      select body into paper from khaki.papers where rev = e.rev; if not found then perform khaki.fail('gone'); end if;
      x := case when jsonb_typeof(b->'answers') = 'object' then b->'answers' else '{}'::jsonb end;
      select count(*), count(*) filter (where x->(q->>'id') = q->'a') into mt, m from jsonb_array_elements(paper->'mcq') q;
      select count(*), count(*) filter (where x->(q->>'id') = q->'a') into tt, t from jsonb_array_elements(paper->'tf') q;
      needed := khaki.need(mt + tt, (paper->>'pass')::numeric);
      select sum(coalesce((q->>'pts')::int, 10)), coalesce(sum(coalesce((q->>'pts')::int, 10)) filter (where x->(q->>'id') = q->'a'), 0) into pt, pe from (select jsonb_array_elements((paper->'mcq') || (paper->'tf')) q) z;
      was := pe * 100 >= pt * (paper->>'pass')::numeric;
      if was then code := 'KH-'; for i in 1..5 loop code := code || substr(abc, khaki.pick(length(abc)) + 1, 1); end loop; end if;
      e.done := jsonb_build_object('at', khaki.now_ms(), 'm', m, 'mt', mt, 't', t, 'tt', tt, 'score', m + t, 'total', mt + tt, 'ok', was, 'mark', floor(pe * 100.0 / pt), 'pts', pe, 'of', pt, 'need', needed, 'pass', paper->'pass', 'code', code);
      select coalesce(jsonb_object_agg(q->>'id', x->(q->>'id')), '{}') into e.ans from (select jsonb_array_elements((paper->'mcq') || (paper->'tf')) q) z where jsonb_typeof(x->(q->>'id')) in ('number', 'boolean');
      update khaki.people set done = e.done, ans = e.ans where round = e.round and phone = e.phone;
    end if;
    -- Right answers are sent only after this person has finished, and only when the admin allows it.
    if coalesce(c->>'review', 'now') = 'end' and e.round = r and khaki.status(c) = 'open' then return jsonb_build_object('name', e.name, 'later', true) || e.done; end if;
    return jsonb_build_object('name', e.name, 'review', khaki.review(e.rev, e.ans)) || e.done;

  elsif action = 'admin/hello' then
    return jsonb_build_object('ready', exists (select from khaki.docs where k = 'auth'), 'needsCode', true);
  elsif action = 'admin/setup' then
    perform khaki.limit_hits('l:' || ip, 10, 600);
    if exists (select from khaki.docs where k = 'auth') then perform khaki.fail('already_setup'); end if;
    if upper(btrim(coalesce(b->>'code', ''))) is distinct from (select v->>'code' from khaki.docs where k = 'setup') then return jsonb_build_object('error', 'wrong_code'); end if;
    if length(coalesce(b->>'password', '')) < 6 then perform khaki.fail('weak_password'); end if;
    p := khaki.phone(b->>'phone'); if p is null then perform khaki.fail('bad_phone'); end if;
    insert into khaki.docs values ('auth', jsonb_build_object('phone', p, 'hash', extensions.crypt(left(b->>'password', 72), extensions.gen_salt('bf', 10)))) on conflict do nothing;
    if not found then perform khaki.fail('already_setup'); end if;
    delete from khaki.docs where k = 'setup';
    return khaki.login();
  elsif action = 'admin/login' then
    perform khaki.limit_hits('l:' || ip, 10, 600);
    select v->>'hash' into s from khaki.docs where k = 'auth';
    -- Returned, not raised, so the failed try stays counted.
    if s is null or not khaki.pw_ok(b->>'password', s) or khaki.phone(b->>'phone') is distinct from (select v->>'phone' from khaki.docs where k = 'auth') then return jsonb_build_object('error', 'wrong_password'); end if;
    return khaki.login();
  end if;

  if action not like 'admin/%' then perform khaki.fail('not_found'); end if;
  if not exists (select from khaki.logins l where l.token = encode(extensions.digest(coalesce(run.token, ''), 'sha256'), 'hex') and l.expires > now()) then perform khaki.fail('unauthorized'); end if;
  -- One admin change at a time.
  if action not in ('admin/overview', 'admin/archived') then select v into c from khaki.docs where k = 'cfg' for update; r := c->'round'->>'id'; end if;

  case action
  when 'admin/overview' then null;
  when 'admin/save' then
    if (b->>'rev') is distinct from (c->>'rev') then perform khaki.fail('conflict'); end if;
    if khaki.num(b->'cfg'->'round', 'startsAt', 0, 4000000000000, null) >= khaki.num(b->'cfg'->'round', 'endsAt', 0, 4000000000000, null) then perform khaki.fail('bad_times'); end if;
    nx := khaki.clean(b->'cfg'); x := b->'cfg'->'round'; closing := coalesce((x->>'closed')::boolean, false); was := (c->'round'->>'closed')::boolean;
    -- A round opens only when the admin starts it, and never goes back.
    if not coalesce((c->'round'->>'opened')::boolean, true) and coalesce((x->>'opened')::boolean, false) then
      if jsonb_array_length(nx->'mcq') + jsonb_array_length(nx->'tf') = 0 then perform khaki.fail('no_questions'); end if;
      c := jsonb_set(jsonb_set(c, '{round,opened}', 'true'), '{round,startedAt}', to_jsonb(khaki.now_ms()));
    end if;
    update khaki.docs set v = nx || jsonb_build_object('rev', (c->>'rev')::int + 1, 'round', (c->'round') || jsonb_build_object(
      'title', coalesce(nullif(khaki.txt(x, 'title', 80), ''), 'خولی نوێ'), 'endsAt', khaki.num(x, 'endsAt', 0, 4000000000000, null), 'startsAt', khaki.num(x, 'startsAt', 0, 4000000000000, null), 'closed', closing,
      'closedAt', case when closing and not was then to_jsonb(khaki.now_ms()) when closing then c->'round'->'closedAt' end)) where k = 'cfg';
    -- Pictures no longer used by any product or gallery are dropped.
    delete from khaki.images g where g.at < now() - interval '1 hour' and not exists (select from khaki.docs, jsonb_array_elements(khaki.arr(v, 'items')) q where k = 'cfg' and q->>'img' = g.id)
      and not exists (select from khaki.docs where k = 'cfg' and khaki.arr(v, 'photos') ? g.id)
      and not exists (select from khaki.docs, jsonb_each_text(coalesce(v->'site', '{}')) t where k = 'cfg' and t.value = g.id);
  when 'admin/addImage' then
    if length(coalesce(b->>'data', '')) > 700000 or coalesce(b->>'data', '') !~ '^data:image/(jpeg|webp|png);base64,[A-Za-z0-9+/]+=*$' then perform khaki.fail('bad_image'); end if;
    if (select count(*) from khaki.images) >= 80 then perform khaki.fail('too_many_images'); end if;
    insert into khaki.images (id, data) values (khaki.rid(10), b->>'data') returning id into s;
    return jsonb_build_object('id', s);
  when 'admin/removePerson' then delete from khaki.people where round = r and phone = b->>'phone';
  when 'admin/renamePerson' then
    nm := khaki.txt(b, 'name', 60); if length(nm) < 2 then perform khaki.fail('bad_name'); end if;
    s := khaki.txt(b, 'city', 40);
    update khaki.people set name = nm, city = s where round = r and phone = b->>'phone'; if not found then perform khaki.fail('gone'); end if;
    update khaki.winners set body = body || jsonb_build_object('name', nm, 'city', s) where round = r and phone = b->>'phone';
  when 'admin/person' then
    select * into e from khaki.people where round = coalesce(b->>'round', r) and phone = b->>'phone'; if not found then perform khaki.fail('gone'); end if;
    return jsonb_build_object('name', e.name, 'city', e.city, 'note', e.note, 'phone', e.phone, 'at', e.at, 'done', e.done, 'review', khaki.review(e.rev, e.ans));
  when 'admin/clearPeople' then delete from khaki.people where round = r; delete from khaki.winners where round = r;
  when 'admin/newRound' then
    select count(*), count(*) filter (where (done->>'ok')::boolean) into m, t from khaki.people where round = r;
    ar := coalesce((select v from khaki.docs where k = 'archive'), '[]');
    if m > 0 then ar := jsonb_build_array(jsonb_build_object('id', r, 'title', c->'round'->'title', 'from', c->'round'->'startedAt', 'to', khaki.now_ms(), 'people', m, 'passed', t)) || ar; end if;
    insert into khaki.docs values ('archive', ar) on conflict (k) do update set v = excluded.v;
    if (b->>'clearQuestions')::boolean then c := c || '{"mcq":[],"tf":[],"tips":[]}'; end if;
    update khaki.docs set v = c || jsonb_build_object('rev', (c->>'rev')::int + 1, 'round', jsonb_build_object('id', 'r' || khaki.rid(4), 'title', coalesce(nullif(khaki.txt(b, 'title', 80), ''), 'خولی نوێ'),
      'startedAt', khaki.now_ms(), 'endsAt', khaki.num(b, 'endsAt', 0, 4000000000000, null), 'closed', false, 'opened', false)) where k = 'cfg';
  when 'admin/archived' then return jsonb_build_object('people', khaki.people_of(b->>'id'), 'winners', khaki.winners_of(b->>'id'));
  when 'admin/removeArchive' then
    ar := coalesce((select v from khaki.docs where k = 'archive'), '[]');
    if not exists (select from jsonb_array_elements(ar) z where z->>'id' = b->>'id') then perform khaki.fail('gone'); end if;
    delete from khaki.people where round = b->>'id'; delete from khaki.winners where round = b->>'id';
    update khaki.docs set v = (select coalesce(jsonb_agg(z order by i), '[]') from jsonb_array_elements(ar) with ordinality q(z, i) where z->>'id' <> b->>'id') where k = 'archive';
  when 'admin/draw' then
    select count(*), jsonb_agg(q.name order by q.at, q.phone) into n, names from khaki.people q where q.round = r and (q.done->>'ok')::boolean and not exists (select from khaki.winners v where v.round = r and v.phone = q.phone);
    if n = 0 then perform khaki.fail('no_pool'); end if;
    select q.* into w from khaki.people q where q.round = r and (q.done->>'ok')::boolean and not exists (select from khaki.winners v where v.round = r and v.phone = q.phone) order by q.at, q.phone offset khaki.pick(n) limit 1;
    x := jsonb_build_object('name', w.name, 'city', w.city, 'phone', w.phone, 'code', w.done->'code', 'at', khaki.now_ms(), 'from', n, 'shown', false);
    insert into khaki.winners values (r, w.phone, x);
    return jsonb_build_object('winner', x, 'names', names, 'count', n);
  when 'admin/showWinner' then
    update khaki.winners set body = body || jsonb_build_object('shown', coalesce((b->>'shown')::boolean, false)) where round = r and phone = b->>'phone';
    if not found then perform khaki.fail('gone'); end if;
  when 'admin/removeWinner' then delete from khaki.winners where round = r and phone = b->>'phone';
  when 'admin/password' then
    perform khaki.limit_hits('l:' || ip, 10, 600);
    select v->>'hash' into s from khaki.docs where k = 'auth';
    if not khaki.pw_ok(b->>'old', s) then return jsonb_build_object('error', 'wrong_password'); end if;
    if length(coalesce(b->>'next', '')) < 6 then perform khaki.fail('weak_password'); end if;
    p := khaki.phone(b->>'phone'); if p is null and btrim(coalesce(b->>'phone', '')) <> '' then perform khaki.fail('bad_phone'); end if;
    update khaki.docs set v = v || jsonb_build_object('phone', coalesce(p, v->>'phone'), 'hash', extensions.crypt(left(b->>'next', 72), extensions.gen_salt('bf', 10))) where k = 'auth';
    delete from khaki.logins;
    return khaki.login();
  else perform khaki.fail('not_found');
  end case;
  return khaki.overview();
end $$;

-- The one door from the internet.
create or replace function public.khaki_api(action text, body jsonb default '{}', token text default null) returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare ip text;
begin
  begin ip := btrim(split_part(current_setting('request.headers', true)::json->>'x-forwarded-for', ',', 1)); exception when others then ip := null; end;
  return khaki.run(action, coalesce(body, '{}'), token, coalesce(nullif(ip, ''), 'x'));
exception when sqlstate 'KH001' then return jsonb_build_object('error', sqlerrm);
end $$;
revoke all on all functions in schema khaki from public;
revoke all on function public.khaki_api(text, jsonb, text) from public;
grant execute on function public.khaki_api(text, jsonb, text) to anon, authenticated;

-- First run only: an empty round and the setup code.
insert into khaki.docs values ('cfg', jsonb_build_object('rev', 1, 'perQ', 60, 'passPercent', 75, 'prize', '',
  'round', jsonb_build_object('id', 'r' || khaki.rid(4), 'title', 'خولی یەکەم', 'startedAt', khaki.now_ms(), 'endsAt', null, 'closed', false, 'opened', false),
  'about', 'تەحینی خاکی خۆماڵییە و لە کونجییەوە دێت. نیشانەکەی دەستاڕە، ئەو بەردە کۆنەی کە نەوە لە دوای نەوە کونجی پێ هاڕدراوە.',
  'items', '[{"id":"tahin","name":"تەحینی خۆماڵی خاکی","size":"","price":0}]'::jsonb,
  'mcq', '[]'::jsonb, 'tf', '[]'::jsonb, 'tips', '[]'::jsonb))
on conflict do nothing;
insert into khaki.docs select 'setup', jsonb_build_object('code', upper(khaki.rid(4))) where not exists (select from khaki.docs where k = 'auth') on conflict do nothing;

-- پاسۆردت لەبیر چوو؟ ئەم دێڕە بەبێ -- جێبەجێ بکە، پاشان هەموو فایلەکە دووبارە Run بکە تا کۆدێکی نوێت پێ بدات:
-- delete from khaki.docs where k = 'auth';

notify pgrst, 'reload schema';
select coalesce((select v->>'code' from khaki.docs where k = 'setup'), 'پاسۆرد پێشتر دانراوە') as "کۆدی دامەزراندن";
