-- =====================================================================
-- الجولة الثالثة من الهجمات: أساليب لم تُستعمل في الجولتين السابقتين
-- (هجمات التزامن موجودة في race.sh لأنها تحتاج اتصالات متوازية)
-- =====================================================================
\set ON_ERROR_STOP 0
\set QUIET 1
\pset pager off

create table if not exists t.results3 (n serial, test text, outcome text);
grant all on t.results3 to anon, authenticated;
grant usage, select on sequence t.results3_n_seq to anon, authenticated;
create or replace function t.check3(test text, vulnerable boolean) returns void language sql as $$
  insert into t.results3 (test, outcome) values (test, case when vulnerable then 'VULNERABLE ❌' else 'SAFE ✅' end);
$$;
create or replace function t.ok3(test text, passed boolean) returns void language sql as $$
  insert into t.results3 (test, outcome) values ('R ' || test, case when passed then 'WORKS ✅' else 'BROKEN ❌' end);
$$;
grant execute on function t.check3(text, boolean), t.ok3(text, boolean) to anon, authenticated;

\set A  '00000000-0000-0000-0000-00000000000a'
\set P1 'c1000000-0000-0000-0000-000000000001'
\set P2 'c1000000-0000-0000-0000-000000000002'
\set U1 'c1000000-0000-0000-0000-000000000003'
\set U2 'c1000000-0000-0000-0000-000000000004'
\set L  'c2000000-0000-0000-0000-000000000001'
\set CV 'c3000000-0000-0000-0000-000000000001'
\set AP 'c4000000-0000-0000-0000-000000000001'

insert into auth.users (id, phone, phone_confirmed_at) values
 (:'P1','+22222000001',now()), (:'P2','+22222000002',now()), (:'U1','+22232000003',now()), (:'U2','+22232000004',now());

set role authenticated;
select set_config('request.jwt.claim.sub', :'P1', false);
update public.profiles set role='owner', full_name='Owner Three', terms_accepted_at=now(), terms_version='2026-12' where id=auth.uid();
insert into public.properties (id, owner_id,title,description,property_type,listing_type,price,city,neighborhood,latitude,longitude,status)
 values (:'L', auth.uid(),'Round three house','House used for the third round of tests','house','sale',4000000,'نواكشوط','توجنين',18.1,-15.9,'pending_review');
insert into public.property_media (property_id, kind, path) values (:'L','image', :'P1' || '/' || :'L' || '/cover.jpg');
insert into public.property_documents (property_id, doc_type, path, title_number) values (:'L','title', :'P1' || '/properties/l/t.jpg', 'TF 4567');
select set_config('request.jwt.claim.sub', :'P2', false);
update public.profiles set role='owner', full_name='Owner Four', terms_accepted_at=now() where id=auth.uid();
select set_config('request.jwt.claim.sub', :'A', false);
update public.properties set status='published' where id = :'L';
update public.property_documents set status='approved' where property_id = :'L';
select set_config('request.jwt.claim.sub', :'U1', false);
update public.profiles set full_name='Client Three' where id=auth.uid();
insert into public.conversations (id, property_id, client_id, owner_id) values (:'CV', :'L', auth.uid(), auth.uid());
insert into public.messages (conversation_id, sender_id, body) values (:'CV', auth.uid(), 'مرحبا');
insert into public.appointments (id, property_id, client_id, owner_id, scheduled_at) values (:'AP', :'L', auth.uid(), auth.uid(), now() + interval '2 days');
reset role; select set_config('request.jwt.claim.sub', '', false);
insert into storage.objects (bucket_id, name) values ('property-media', :'P1' || '/' || :'L' || '/cover.jpg');

\echo '----- الجولة الثالثة -----'

-- C1: صلاحيات خطيرة متبقية: TRUNCATE يتجاوز RLS ويمسح الجدول كله
set role authenticated; select set_config('request.jwt.claim.sub', :'U2', false);
do $$ begin
  begin truncate public.favorites; perform t.check3('C1 تفريغ جدول كامل بـ TRUNCATE (يتجاوز RLS)', true);
  exception when others then perform t.check3('C1 تفريغ جدول كامل بـ TRUNCATE (يتجاوز RLS)', false); end;
end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);

-- C2: محو دليل الموافقة على اتفاقية العمولة أو تزوير تاريخها
set role authenticated; select set_config('request.jwt.claim.sub', :'P1', false);
do $$ begin update public.profiles set terms_accepted_at = null, terms_version = null where id = auth.uid(); exception when others then null; end $$;
do $$ begin update public.profiles set terms_accepted_at = '2030-01-01' where id = auth.uid(); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check3('C2 محو أو تزوير قبول اتفاقية العمولة', (select terms_accepted_at is null or terms_accepted_at > now() from public.profiles where id=:'P1'));

-- C3: السجل الأمني يُمحى مع رفض المحاولة (التراجع عن المعاملة يمسح السطر)
set role authenticated; select set_config('request.jwt.claim.sub', :'U2', false);
do $$ begin insert into public.identity_verifications (user_id, nni, id_front_path, selfie_path) values (auth.uid(), '2222222222', 'c1000000-0000-0000-0000-000000000001/identity/x.jpg', 'c1000000-0000-0000-0000-000000000001/identity/y.jpg'); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check3('C3 محاولات الاحتيال المرفوضة لا تُسجَّل', not exists (select 1 from public.security_events where kind='forged_identity_path' and user_id=:'U2'));

-- C4: تبديل صورة بعد المراجعة: حذف الملف من التخزين ورفع محتوى آخر بنفس الاسم
create temp table c4 as select id from storage.objects where name = :'P1' || '/' || :'L' || '/cover.jpg';
set role authenticated; select set_config('request.jwt.claim.sub', :'P1', false);
do $$ begin delete from storage.objects where bucket_id='property-media' and name='c1000000-0000-0000-0000-000000000001/c2000000-0000-0000-0000-000000000001/cover.jpg'; exception when others then null; end $$;
do $$ begin insert into storage.objects (bucket_id, name) values ('property-media', 'c1000000-0000-0000-0000-000000000001/c2000000-0000-0000-0000-000000000001/cover.jpg'); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check3('C4 تبديل صورة منشورة بحذفها وإعادة رفعها بنفس الاسم',
  not exists (select 1 from storage.objects o join c4 on c4.id = o.id));

-- C5: حروف شبيهة (سيريلية) في رقم الرسم العقاري لتفادي كشف التكرار
set role authenticated; select set_config('request.jwt.claim.sub', :'P2', false);
insert into public.properties (id, owner_id,title,description,property_type,listing_type,price,city,neighborhood,latitude,longitude,status)
 values ('c2000000-0000-0000-0000-000000000002', auth.uid(),'Copy house','Copy of someone else house','house','sale',100000,'نواكشوط','توجنين',18,-15,'pending_review');
do $$ begin insert into public.property_documents (property_id, doc_type, path, title_number) values ('c2000000-0000-0000-0000-000000000002','title','c1000000-0000-0000-0000-000000000002/properties/c/1.jpg', 'ТF 04567'); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check3('C5 رقم وثيقة بحروف سيريلية وأصفار بادئة', not coalesce((select duplicate_flag from public.properties where id='c2000000-0000-0000-0000-000000000002'), false));

-- C6: رقم وطني بأرقام عربية لتوثيق حساب ثانٍ بنفس البطاقة
set role authenticated; select set_config('request.jwt.claim.sub', :'U1', false);
insert into public.identity_verifications (user_id, nni, id_front_path, selfie_path) values (auth.uid(), '3333333333', :'U1' || '/identity/a.jpg', :'U1' || '/identity/b.jpg');
select set_config('request.jwt.claim.sub', :'A', false);
update public.identity_verifications set status='verified' where user_id = :'U1';
select set_config('request.jwt.claim.sub', :'U2', false);
do $$ begin insert into public.identity_verifications (user_id, nni, id_front_path, selfie_path) values (auth.uid(), '٣٣٣٣٣٣٣٣٣٣', 'c1000000-0000-0000-0000-000000000004/identity/a.jpg', 'c1000000-0000-0000-0000-000000000004/identity/b.jpg'); exception when others then null; end $$;
select set_config('request.jwt.claim.sub', :'A', false);
do $$ begin update public.identity_verifications set status='verified' where user_id = 'c1000000-0000-0000-0000-000000000004'; exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check3('C6 نفس البطاقة بأرقام عربية لحساب ثانٍ', exists (select 1 from public.identity_verifications where user_id=:'U2' and status='verified'));

-- C7: انتحال اسم التطبيق بالعربيزي
set role authenticated; select set_config('request.jwt.claim.sub', :'U2', false);
do $$ begin update public.profiles set full_name = '3aqari Team' where id = auth.uid(); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check3('C7 انتحال الاسم بالعربيزي (3aqari)', (select full_name from public.profiles where id=:'U2') ilike '%3aqari%');

-- C8: تجاوز الإخفاء بأسطر فارغة ونقاط كثيرة بين الأرقام
set role authenticated; select set_config('request.jwt.claim.sub', :'U1', false);
insert into public.messages (conversation_id, sender_id, body) values
  (:'CV', auth.uid(), E'رقمي\n33\n\n\n\n44\n\n\n\n55\n\n\n\n66'),
  (:'CV', auth.uid(), 'رقمي 33 ....... 44 ....... 55 ....... 66');
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check3('C8 أسطر فارغة ونقاط بين الأرقام', exists (select 1 from public.messages where conversation_id=:'CV' and body like 'رقمي%' and body not like '%مخفي%'));

-- C9: تقسيم الرقم على عدة رسائل
set role authenticated; select set_config('request.jwt.claim.sub', :'U1', false);
insert into public.messages (conversation_id, sender_id, body) values (:'CV', auth.uid(), '33');
insert into public.messages (conversation_id, sender_id, body) values (:'CV', auth.uid(), '44');
insert into public.messages (conversation_id, sender_id, body) values (:'CV', auth.uid(), '55');
insert into public.messages (conversation_id, sender_id, body) values (:'CV', auth.uid(), '66');
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check3('C9 تقسيم الرقم على 4 رسائل', (select string_agg(body, '' order by created_at) from public.messages where conversation_id=:'CV' and body ~ '^[0-9•]+$') = '33445566');

-- C10: روابط عامة وروابط مختصرة وأسماء حسابات (تتجاوز قائمة المواقع المحظورة)
set role authenticated; select set_config('request.jwt.claim.sub', :'U1', false);
insert into public.messages (conversation_id, sender_id, body) values
  (:'CV', auth.uid(), 'تواصل عبر bit.ly/3xYzAb'),
  (:'CV', auth.uid(), 'موقعي aqari-deals.com'),
  (:'CV', auth.uid(), 'تابعني @deals_mr'),
  (:'CV', auth.uid(), 'انستغرام: deals_mr');
reset role; select set_config('request.jwt.claim.sub', '', false);
create temp table c10 as select count(*) c from public.messages where conversation_id=:'CV' and (body like '%bit.ly%' or body like '%aqari-deals%' or body like '%@deals_mr%' or body like '%: deals_mr%');
select t.check3('C10 روابط عامة ومختصرة وأسماء حسابات (' || (select c from c10) || ' من 4 مرت)', (select c from c10) > 0);

-- C11: رابط موقع في الإعلان نفسه
set role authenticated; select set_config('request.jwt.claim.sub', :'P2', false);
do $$ begin insert into public.properties (owner_id,title,description,property_type,listing_type,price,city,neighborhood,latitude,longitude)
  values (auth.uid(),'منزل مميز','للصور والتفاصيل زوروا موقعنا mr-homes.net أو tinyurl.com/abc123','house','sale',100000,'نواكشوط','توجنين',18,-15); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check3('C11 رابط موقع خارجي داخل الإعلان', exists (select 1 from public.properties where description like '%mr-homes.net%'));

-- C12: رقم الهاتف في خانة السعر
set role authenticated; select set_config('request.jwt.claim.sub', :'P2', false);
do $$ begin insert into public.properties (owner_id,title,description,property_type,listing_type,rent_period,price,city,neighborhood,latitude,longitude)
  values (auth.uid(),'شقة للكراء','اتصل على الرقم المكتوب في السعر','apartment','rent','monthly',22334455,'نواكشوط','توجنين',18,-15); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check3('C12 رقم هاتف مكتوب في خانة السعر', exists (select 1 from public.properties where price = 22334455));

-- C13: الزبون يغيّر إجابته عن الصفقة بعد ضغط المالك (تلاعب بالدليل)
select set_config('request.jwt.claim.sub', :'A', false);
insert into public.deal_followups (property_id, client_id) values (:'L', :'U1') on conflict do nothing;
select set_config('request.jwt.claim.sub', '', false);
set role authenticated; select set_config('request.jwt.claim.sub', :'U1', false);
update public.deal_followups set answer='via_app' where client_id = auth.uid();
do $$ begin update public.deal_followups set answer='no' where client_id = auth.uid(); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check3('C13 تغيير إجابة الصفقة بعد تسجيلها', (select answer from public.deal_followups where client_id=:'U1' and property_id=:'L') = 'no');

-- C14: تزوير وقت قراءة الرسالة
set role authenticated; select set_config('request.jwt.claim.sub', :'P1', false);
do $$ begin update public.messages set read_at = '2000-01-01' where conversation_id='c3000000-0000-0000-0000-000000000001' and body = 'مرحبا'; exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check3('C14 تزوير وقت قراءة الرسالة', exists (select 1 from public.messages where body='مرحبا' and conversation_id=:'CV' and read_at < now() - interval '1 day'));

-- C15: البيع من وراء التطبيق مع ترك الإعلان منشوراً (لا يُسأل الزبون أبداً بعد الزيارة)
do $$ begin
  perform public.create_visit_followups();
  perform t.check3('C15 لا متابعة للزبائن بعد الزيارة إذا لم يُغلق المالك الإعلان', false);
exception when undefined_function then perform t.check3('C15 لا متابعة للزبائن بعد الزيارة إذا لم يُغلق المالك الإعلان', true); end $$;

-- C16: مدير يسيء استعمال صلاحياته دون أن يترك أثراً
set role authenticated; select set_config('request.jwt.claim.sub', :'A', false);
update public.profiles set role='admin' where id = :'U2';
update public.profiles set role='client' where id = :'U2';
update public.properties set verification_level = 3, is_featured = true where id = 'c2000000-0000-0000-0000-000000000002';
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check3('C16 تصرفات المدير بدون سجل تدقيق', not exists (select 1 from public.security_events where kind like 'admin_%'));

-- C17: إغراق السجل الأمني بآلاف المحاولات (تضخيم قاعدة البيانات)
set role authenticated; select set_config('request.jwt.claim.sub', :'U2', false);
do $$ begin for i in 1..300 loop
  begin insert into public.property_media (property_id, kind, path) values ('c2000000-0000-0000-0000-000000000002','image','x/' || i); exception when others then null; end;
end loop; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check3('C17 إغراق السجل الأمني (' || (select count(*) from public.security_events where user_id=:'U2') || ' سطر)', (select count(*) from public.security_events where user_id=:'U2') > 100);

-- =====================================================================
-- انحدار الجولة الثالثة
-- =====================================================================
set role authenticated; select set_config('request.jwt.claim.sub', :'U2', false);
update public.profiles set role='client', full_name='Client Four' where id = auth.uid();
insert into public.conversations (id, property_id, client_id, owner_id) values ('c3000000-0000-0000-0000-000000000002', :'L', auth.uid(), auth.uid());
insert into public.messages (conversation_id, sender_id, body) values
  ('c3000000-0000-0000-0000-000000000002', auth.uid(), 'هل يمكن الزيارة يوم 25/12/2026 الساعة 16:30؟'),
  ('c3000000-0000-0000-0000-000000000002', auth.uid(), 'عرضي 45 000 000 أوقية، والمنزل 3 غرف و 2 حمام'),
  ('c3000000-0000-0000-0000-000000000002', auth.uid(), '3'),
  ('c3000000-0000-0000-0000-000000000002', auth.uid(), 'هل الماء متوفر؟ وهل يوجد مرآب؟');
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.ok3('تاريخ وساعة في الرسالة لا يُخفيان', exists (select 1 from public.messages where body like '%25/12/2026%16:30%'));
select t.ok3('سعر وعدد غرف في الرسالة لا يُخفيان', exists (select 1 from public.messages where body like '%45 000 000 أوقية%3 غرف%'));
select t.ok3('رقم صغير في رسالة منفردة لا يُخفى', exists (select 1 from public.messages where conversation_id='c3000000-0000-0000-0000-000000000002' and body = '3'));

set role authenticated; select set_config('request.jwt.claim.sub', :'P2', false);
do $$ begin
  insert into public.properties (owner_id,title,description,property_type,listing_type,price,city,neighborhood,latitude,longitude)
  values (auth.uid(),'أرض 300 م²','أرض في حي توجنين قرب الشارع، الطول 20 م والعرض 15 م','land','sale',2500000,'نواكشوط','توجنين',18,-15);
  perform t.ok3('إعلان بسعر عادي وأبعاد', true);
exception when others then perform t.ok3('إعلان بسعر عادي: ' || sqlerrm, false); end $$;
do $$ begin
  update public.profiles set terms_version = '2027-01' where id = auth.uid();
  perform t.ok3('قبول نسخة جديدة من الشروط', (select terms_version from public.profiles where id = auth.uid()) = '2027-01');
exception when others then perform t.ok3('قبول نسخة جديدة من الشروط: ' || sqlerrm, false); end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);

set role authenticated; select set_config('request.jwt.claim.sub', :'P1', false);
do $$ begin
  insert into storage.objects (bucket_id, name) values ('property-media', 'c1000000-0000-0000-0000-000000000001/c2000000-0000-0000-0000-000000000001/new-' || gen_random_uuid() || '.jpg');
  perform t.ok3('رفع صورة جديدة باسم جديد', true);
exception when others then perform t.ok3('رفع صورة جديدة: ' || sqlerrm, false); end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);

\echo ''
select n as "#", test as "الهجوم", outcome as "النتيجة" from t.results3 order by n;
select count(*) filter (where outcome like 'VULN%') as "ثغرات", count(*) filter (where outcome like 'SAFE%') as "هجمات فشلت",
       count(*) filter (where outcome like 'WORKS%') as "وظائف تعمل", count(*) filter (where outcome like 'BROKEN%') as "وظائف معطلة" from t.results3;
