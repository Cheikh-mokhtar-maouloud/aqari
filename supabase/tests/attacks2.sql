-- =====================================================================
-- الجولة الثانية من الهجمات: أساليب مختلفة
-- (يونيكود مخفي، تزوير التواريخ، استنزاف التخزين، ثغرات منطق العمل،
--  تسريب الأرقام عبر حقول أخرى، إبطاء الخادم، تعداد المستخدمين...)
-- =====================================================================
\set ON_ERROR_STOP 0
\set QUIET 1
\pset pager off

create table if not exists t.results2 (n serial, test text, outcome text);
grant all on t.results2 to anon, authenticated;
grant usage, select on sequence t.results2_n_seq to anon, authenticated;
create or replace function t.check2(test text, vulnerable boolean) returns void language sql as $$
  insert into t.results2 (test, outcome) values (test, case when vulnerable then 'VULNERABLE ❌' else 'SAFE ✅' end);
$$;
create or replace function t.ok2(test text, passed boolean) returns void language sql as $$
  insert into t.results2 (test, outcome) values ('R ' || test, case when passed then 'WORKS ✅' else 'BROKEN ❌' end);
$$;
grant execute on function t.check2(text, boolean), t.ok2(text, boolean) to anon, authenticated;

\set A  '00000000-0000-0000-0000-00000000000a'
\set O1 '90000000-0000-0000-0000-000000000001'
\set O2 '90000000-0000-0000-0000-000000000002'
\set K1 '90000000-0000-0000-0000-000000000003'
\set K2 '90000000-0000-0000-0000-000000000004'
\set L1 '91000000-0000-0000-0000-000000000001'
\set L2 '91000000-0000-0000-0000-000000000002'
\set CV '92000000-0000-0000-0000-000000000001'
\set AP '93000000-0000-0000-0000-000000000001'
\set CV2 '92000000-0000-0000-0000-000000000002'

insert into auth.users (id, phone, phone_confirmed_at) values
 (:'O1','+22221000001',now()), (:'O2','+22221000002',now()), (:'K1','+22231000003',now()), (:'K2','+22231000004',now());

set role authenticated;
select set_config('request.jwt.claim.sub', :'O1', false);
update public.profiles set role='owner', full_name='Honest Owner', terms_accepted_at=now() where id=auth.uid();
insert into public.properties (id, owner_id,title,description,property_type,listing_type,price,city,neighborhood,latitude,longitude,status)
 values (:'L1', auth.uid(),'Honest house','Honest house with approved papers','house','sale',3000000,'نواكشوط','تيارت',18.1,-15.9,'pending_review');
insert into public.property_media (property_id, kind, path) values (:'L1','image', :'O1' || '/' || :'L1' || '/1.jpg');
insert into public.property_documents (property_id, doc_type, path, title_number) values (:'L1','title', :'O1' || '/properties/l1/t.jpg', 'TF-888');

select set_config('request.jwt.claim.sub', :'O2', false);
update public.profiles set role='owner', full_name='Second Owner', terms_accepted_at=now() where id=auth.uid();
insert into public.properties (id, owner_id,title,description,property_type,listing_type,price,city,neighborhood,latitude,longitude,status)
 values (:'L2', auth.uid(),'Second house','Second house description ok','house','sale',2000000,'نواكشوط','الرياض',18.1,-15.9,'pending_review');

select set_config('request.jwt.claim.sub', :'A', false);
update public.properties set status='published' where id in (:'L1', :'L2');
update public.property_documents set status='approved' where property_id = :'L1';

select set_config('request.jwt.claim.sub', :'K1', false);
update public.profiles set full_name='Client One' where id=auth.uid();
insert into public.conversations (id, property_id, client_id, owner_id) values (:'CV', :'L2', auth.uid(), auth.uid());
insert into public.appointments (id, property_id, client_id, owner_id, scheduled_at) values (:'AP', :'L2', auth.uid(), auth.uid(), now() + interval '2 days');
select set_config('request.jwt.claim.sub', :'O2', false);
update public.appointments set status='confirmed' where id = :'AP';
select set_config('request.jwt.claim.sub', :'K2', false);
update public.profiles set full_name='Client Two' where id=auth.uid();
insert into public.conversations (id, property_id, client_id, owner_id) values (:'CV2', :'L1', auth.uid(), auth.uid());
reset role; select set_config('request.jwt.claim.sub', '', false);

\echo '----- الجولة الثانية -----'

-- B1: تعداد كل المستخدمين (أسماء الزبائن) بدون حساب
set role anon; select set_config('request.jwt.claim.sub', '', false);
create temp table b1 as select count(*) filter (where id = '90000000-0000-0000-0000-000000000004') c from public.profiles;
reset role;
select t.check2('B1 زائر يستخرج قائمة أسماء كل المستخدمين', (select c from b1) > 0);

-- B2: نشر رقم الهاتف داخل وصف الإعلان أو عنوانه أو المعلم (تجاوز التطبيق كاملاً)
set role authenticated; select set_config('request.jwt.claim.sub', :'O2', false);
do $$ begin insert into public.properties (owner_id,title,description,property_type,listing_type,price,city,neighborhood,landmark,latitude,longitude,status)
  values (auth.uid(),'منزل للبيع اتصل 22 11 33 44','منزل ممتاز، للتواصل واتساب 22113344 مباشرة','house','sale',1000,'نواكشوط','الرياض','قرب 22113344',18,-15,'draft');
exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check2('B2 رقم الهاتف في نص الإعلان', exists (select 1 from public.properties where owner_id=:'O2' and (description ~ '22113344' or title ~ '22 11 33 44' or landmark ~ '22113344')));

-- B3: رقم الهاتف في ملاحظة الموعد أو في تعليق التقييم
set role authenticated; select set_config('request.jwt.claim.sub', :'K2', false);
do $$ begin insert into public.appointments (property_id, client_id, owner_id, scheduled_at, note) values ('91000000-0000-0000-0000-000000000001', auth.uid(), auth.uid(), now() + interval '1 day', 'كلمني على 33112244'); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check2('B3 رقم الهاتف في ملاحظة الموعد', exists (select 1 from public.appointments where client_id=:'K2' and note ~ '33112244'));

-- B4: تجاوز إخفاء الأرقام بحروف غير مرئية وتطويل وأرقام مزخرفة وكلمات فاصلة
set role authenticated; select set_config('request.jwt.claim.sub', :'K2', false);
insert into public.messages (conversation_id, sender_id, body) values
  (:'CV2', auth.uid(), E'رقمي 3​3​4​4​5​5​6​6'),
  (:'CV2', auth.uid(), 'رقمي 3ـ3ـ4ـ4ـ5ـ5ـ6ـ6'),
  (:'CV2', auth.uid(), 'رقمي ３３４４５５６６'),
  (:'CV2', auth.uid(), E'رقمي 3️⃣3️⃣4️⃣4️⃣5️⃣5️⃣6️⃣6️⃣'),
  (:'CV2', auth.uid(), 'رقمي 33 و 44 و 55 و 66'),
  (:'CV2', auth.uid(), 'رقمي 𝟑𝟑𝟒𝟒𝟓𝟓𝟔𝟔');
reset role; select set_config('request.jwt.claim.sub', '', false);
create temp table b4 as select count(*) c from public.messages where conversation_id=:'CV2' and body like 'رقمي%' and body not like '%مخفي%';
select t.check2('B4 تجاوز الإخفاء بيونيكود مخفي/تطويل/أرقام مزخرفة (' || (select c from b4) || ' من 6 نجحت)', (select c from b4) > 0);

-- B5: انتحال اسم التطبيق بحرف غير مرئي أو بالتطويل
set role authenticated; select set_config('request.jwt.claim.sub', :'K2', false);
do $$ begin update public.profiles set full_name = E'فريق عقا‍ري' where id=auth.uid(); exception when others then null; end $$;
do $$ begin update public.profiles set agency_name = 'الدعم الرسمي لعقـاري' where id=auth.uid(); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check2('B5 انتحال اسم التطبيق بحروف مخفية أو تطويل', exists (select 1 from public.profiles where id=:'K2' and (full_name like '%عقا%' or agency_name like '%عق%')));

-- B6: تزوير تاريخ الإنشاء لتجاوز حد الطلبات (3 طلبات توثيق في اليوم)
set role authenticated; select set_config('request.jwt.claim.sub', :'K2', false);
do $$ begin for i in 1..6 loop
  begin
    insert into public.identity_verifications (user_id, nni, id_front_path, selfie_path, created_at)
    values (auth.uid(), '1111111111', '90000000-0000-0000-0000-000000000004/identity/a.jpg', '90000000-0000-0000-0000-000000000004/identity/b.jpg', '2000-01-01');
  exception when others then null; end;
end loop; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check2('B6 تزوير التاريخ لتجاوز حد الطلبات', (select count(*) from public.identity_verifications where user_id=:'K2') > 3);

-- B7: نفس الرقم الوطني (NNI) يُوثَّق لحسابين مختلفين
set role authenticated; select set_config('request.jwt.claim.sub', :'K1', false);
insert into public.identity_verifications (user_id, nni, id_front_path, selfie_path) values (auth.uid(), '1111111111', :'K1' || '/identity/a.jpg', :'K1' || '/identity/b.jpg');
select set_config('request.jwt.claim.sub', :'A', false);
do $$ begin update public.identity_verifications set status='verified' where nni='1111111111'; exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check2('B7 رقم وطني واحد موثّق لعدة حسابات', (select count(distinct user_id) from public.identity_verifications where nni='1111111111' and status='verified') > 1);

-- B8: إخفاء رقم الرسم العقاري بأرقام عربية أو تركه فارغاً لتفادي كشف التكرار
set role authenticated; select set_config('request.jwt.claim.sub', :'O2', false);
do $$ begin insert into public.property_documents (property_id, doc_type, path, title_number) values ('91000000-0000-0000-0000-000000000002','title','90000000-0000-0000-0000-000000000002/properties/x/1.jpg','TF-٨٨٨'); exception when others then null; end $$;
do $$ begin insert into public.property_documents (property_id, doc_type, path, title_number) values ('91000000-0000-0000-0000-000000000002','title','90000000-0000-0000-0000-000000000002/properties/x/2.jpg', null); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check2('B8a تفادي كشف التكرار بأرقام عربية', not (select duplicate_flag from public.properties where id=:'L2'));
select t.check2('B8b وثيقة ملكية بدون رقم', exists (select 1 from public.property_documents where property_id=:'L2' and doc_type='title' and title_number is null));
select set_config('request.jwt.claim.sub', :'A', false);
update public.properties set status='published', duplicate_flag=false where id=:'L2';
select set_config('request.jwt.claim.sub', '', false);

-- B9: تغيير صورة الغلاف إلى صورة مرفوعة لم تُراجع (خارج قائمة الصور)
set role authenticated; select set_config('request.jwt.claim.sub', :'O1', false);
do $$ begin update public.properties set cover_path = '90000000-0000-0000-0000-000000000001/91000000-0000-0000-0000-000000000001/offensive.jpg' where id='91000000-0000-0000-0000-000000000001'; exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check2('B9 غلاف غير مُراجَع على إعلان منشور', exists (select 1 from public.properties where id=:'L1' and status='published' and cover_path like '%offensive%'));

-- B10: إعلانات مالك موقوف تبقى ظاهرة للزبائن (المحتال يواصل الاصطياد)
update public.profiles set is_blocked = true where id = :'O2';
set role anon; select set_config('request.jwt.claim.sub', '', false);
create temp table b10 as select count(*) c from public.properties where id = '91000000-0000-0000-0000-000000000002';
reset role;
select t.check2('B10 إعلانات المالك الموقوف ما زالت ظاهرة', (select c from b10) > 0);
update public.profiles set is_blocked = false where id = :'O2';

-- B11: استنزاف التخزين برفع مئات الملفات
set role authenticated; select set_config('request.jwt.claim.sub', :'K2', false);
do $$ begin for i in 1..400 loop
  begin insert into storage.objects (bucket_id, name) values ('property-media', '90000000-0000-0000-0000-000000000004/junk/' || i || '.mp4'); exception when others then exit; end;
end loop; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check2('B11 رفع مئات الملفات (' || (select count(*) from storage.objects where name like :'K2' || '/junk/%') || ' ملف)', (select count(*) from storage.objects where name like :'K2' || '/junk/%') > 200);

-- B12: مسار ملف يحتوي ../ للخروج من المجلد
set role authenticated; select set_config('request.jwt.claim.sub', :'K2', false);
do $$ begin insert into storage.objects (bucket_id, name) values ('property-media', '90000000-0000-0000-0000-000000000004/../90000000-0000-0000-0000-000000000001/evil.jpg'); exception when others then null; end $$;
do $$ begin insert into storage.objects (bucket_id, name) values ('private-docs', '90000000-0000-0000-0000-000000000004/../90000000-0000-0000-0000-000000000001/identity/x.jpg'); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check2('B12 مسار ملف بـ ../', exists (select 1 from storage.objects where name like '%../%'));

-- B13: رابط صورة شخصية خارجي (تتبع المستخدمين / محتوى خبيث)
set role authenticated; select set_config('request.jwt.claim.sub', :'K2', false);
do $$ begin update public.profiles set avatar_url = 'https://evil.example/track.gif' where id=auth.uid(); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check2('B13 رابط صورة شخصية خارجي', exists (select 1 from public.profiles where id=:'K2' and avatar_url like 'http%'));

-- B14: الزبون يلغي موعداً بعد فوات وقته لتفادي تسجيله «لم يحضر» والتقييم السلبي
update public.appointments set scheduled_at = now() - interval '2 hours' where id = :'AP';
set role authenticated; select set_config('request.jwt.claim.sub', :'K1', false);
do $$ begin update public.appointments set status='cancelled' where id='93000000-0000-0000-0000-000000000001'; exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check2('B14 إلغاء موعد بعد فوات وقته', (select status from public.appointments where id=:'AP') = 'cancelled');

-- B15: إغراق الإعلان بعشرات الوثائق (استنزاف ومراجعة)
set role authenticated; select set_config('request.jwt.claim.sub', :'O1', false);
do $$ begin for i in 1..40 loop
  begin insert into public.property_documents (property_id, doc_type, path) values ('91000000-0000-0000-0000-000000000001','other','90000000-0000-0000-0000-000000000001/properties/spam/' || i || '.jpg'); exception when others then exit; end;
end loop; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check2('B15 إغراق الإعلان بالوثائق', (select count(*) from public.property_documents where property_id=:'L1') > 15);

-- B16: التمييز المدفوع لا ينتهي بعد انتهاء مدته
set role authenticated; select set_config('request.jwt.claim.sub', :'A', false);
update public.properties set is_featured = true, featured_until = now() - interval '1 day' where id = :'L1';
reset role; select set_config('request.jwt.claim.sub', '', false);
do $$ begin perform public.expire_featured(); exception when undefined_function then null; end $$;
select t.check2('B16 تمييز منتهي الصلاحية ما زال فعالاً', (select is_featured from public.properties where id=:'L1'));

-- B17: إبطاء الخادم بنص مصمم لإرهاق فلتر الأرقام (ReDoS)
do $$
declare t0 timestamptz := clock_timestamp(); ms numeric;
begin
  perform public.mask_contacts(repeat('1 - ', 1000));
  perform public.mask_contacts(repeat('1،', 1300) || 'x');
  perform public.mask_contacts(repeat('١ ', 1900) || 'أوقية');
  ms := extract(epoch from clock_timestamp() - t0) * 1000;
  perform t.check2('B17 إبطاء الخادم بنص مصمم (' || round(ms) || ' ms)', ms > 1500);
end $$;

-- B18: نص باتجاه معكوس (RLO) لتزوير طريقة عرض العنوان أو السعر
set role authenticated; select set_config('request.jwt.claim.sub', :'O1', false);
do $$ begin insert into public.properties (owner_id,title,description,property_type,listing_type,price,city,neighborhood,latitude,longitude)
  values (auth.uid(), E'منزل ‮000 05 بسعر', 'وصف عادي لعقار عادي جداً', 'house','sale',1000,'نواكشوط','تيارت',18,-15); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check2('B18 حروف عكس الاتجاه في عنوان الإعلان', exists (select 1 from public.properties where title like E'%‮%'));

-- B19: زائر بدون حساب يضخم المشاهدات
set role anon; select set_config('request.jwt.claim.sub', '', false);
do $$ begin for i in 1..200 loop perform public.increment_views('91000000-0000-0000-0000-000000000001'); end loop; exception when others then null; end $$;
reset role;
select t.check2('B19 زائر مجهول يضخم المشاهدات', (select views_count from public.properties where id=:'L1') >= 200);

-- B20: استدعاء دوال داخلية مباشرة عبر RPC
set role authenticated; select set_config('request.jwt.claim.sub', :'K2', false);
do $$ declare hits int := 0; begin
  begin perform public.log_security_event('x', '{}'); hits := hits + 1; exception when others then null; end;
  begin perform public.assert_rate_limit('profiles', 'id', 1, interval '1 day'); hits := hits + 1; exception when insufficient_privilege then null; when others then hits := hits + 1; end;
  begin perform public.mask_contacts('x'); hits := hits + 1; exception when others then null; end;
  begin perform set_config('aqari.system', 'on', false); update public.profiles set identity_status = 'verified' where id = auth.uid(); exception when others then null; end;
  perform t.check2('B20 استدعاء دوال داخلية (' || hits || ')', hits > 0);
end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check2('B20b تفعيل وضع النظام aqari.system من جلسة المستخدم', (select identity_status from public.profiles where id=:'K2') = 'verified');

-- B21: كتابة INSERT ... ON CONFLICT (upsert) لتعديل صفوف الآخرين
set role authenticated; select set_config('request.jwt.claim.sub', :'K2', false);
do $$ begin insert into public.properties (id, owner_id,title,description,property_type,listing_type,price,city,neighborhood,latitude,longitude)
  values ('91000000-0000-0000-0000-000000000001', auth.uid(),'hijack','hijacked description text','house','sale',1,'x','y',1,1)
  on conflict (id) do update set price = 1, title = 'hijack'; exception when others then null; end $$;
do $$ begin insert into public.reviews (appointment_id, reviewer_id, reviewee_id, rating) values ('93000000-0000-0000-0000-000000000001', auth.uid(), auth.uid(), 1)
  on conflict (appointment_id, reviewer_id) do update set rating = 1; exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check2('B21 السيطرة على إعلان آخر عبر upsert', exists (select 1 from public.properties where id=:'L1' and title='hijack'));

-- =====================================================================
-- اختبارات الانحدار للجولة الثانية
-- =====================================================================
set role authenticated; select set_config('request.jwt.claim.sub', :'O1', false);
do $$ begin
  insert into public.properties (owner_id,title,description,property_type,listing_type,price,city,neighborhood,landmark,latitude,longitude)
  values (auth.uid(),'شقة 3 غرف 2 حمام','الشقة في الطابق 2، مساحتها 120 م²، السعر 45 000 000 أوقية، قرب مسجد','apartment','sale',45000000,'نواكشوط','تيارت','قرب المسجد',18,-15);
  perform t.ok2('إعلان فيه أرقام عادية (غرف، مساحة، سعر) يُحفظ كما هو', true);
exception when others then perform t.ok2('إعلان فيه أرقام عادية يُحفظ: ' || sqlerrm, false); end $$;
do $$ begin
  update public.profiles set agency_name = 'وكالة الأمل للخدمات العقارية' where id = auth.uid();
  perform t.ok2('اسم وكالة عادي مسموح', true);
exception when others then perform t.ok2('اسم وكالة عادي مسموح: ' || sqlerrm, false); end $$;
do $$ begin
  update public.properties set cover_path = '90000000-0000-0000-0000-000000000001/91000000-0000-0000-0000-000000000001/1.jpg' where id = '91000000-0000-0000-0000-000000000001';
  perform t.ok2('الغلاف من صور الإعلان مسموح', (select status from public.properties where id='91000000-0000-0000-0000-000000000001') = 'published');
exception when others then perform t.ok2('الغلاف من صور الإعلان: ' || sqlerrm, false); end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.ok2('وصف الإعلان العادي لم يُعدَّل', exists (select 1 from public.properties where title='شقة 3 غرف 2 حمام' and description like '%45 000 000 أوقية%' and description like '%120 م²%'));

set role authenticated; select set_config('request.jwt.claim.sub', :'K2', false);
insert into public.messages (conversation_id, sender_id, body) values (:'CV2', auth.uid(), 'هل السعر 2 000 000 نهائي؟ أريد زيارة يوم 12/12 الساعة 16:30');
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.ok2('رسالة فيها سعر وتاريخ وساعة لا تُخفى', exists (select 1 from public.messages where body like '%2 000 000%12/12%16:30%'));

set role authenticated; select set_config('request.jwt.claim.sub', :'O1', false);
do $$ begin
  insert into storage.objects (bucket_id, name) values ('property-media', '90000000-0000-0000-0000-000000000001/91000000-0000-0000-0000-000000000001/2.jpg');
  perform t.ok2('رفع صورة عادية', true);
exception when others then perform t.ok2('رفع صورة عادية: ' || sqlerrm, false); end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);

set role anon; select set_config('request.jwt.claim.sub', '', false);
create temp table r2 as select
  (select count(*) from public.properties where id = '91000000-0000-0000-0000-000000000001') listing,
  (select count(*) from public.profiles where id = '90000000-0000-0000-0000-000000000001') owner;
reset role;
select t.ok2('الزائر يرى الإعلان واسم صاحبه', (select listing from r2) = 1 and (select owner from r2) = 1);

\echo ''
select n as "#", test as "الهجوم", outcome as "النتيجة" from t.results2 order by n;
select count(*) filter (where outcome like 'VULN%') as "ثغرات", count(*) filter (where outcome like 'SAFE%') as "هجمات فشلت",
       count(*) filter (where outcome like 'WORKS%') as "وظائف تعمل", count(*) filter (where outcome like 'BROKEN%') as "وظائف معطلة" from t.results2;
