-- =====================================================================
-- اختبارات اختراق قاعدة البيانات
-- كل هجوم يُنفَّذ بنفس صلاحيات المستخدم عبر الـAPI العام (role = authenticated / anon)
-- النتيجة: SAFE = الهجوم فشل، VULNERABLE = الهجوم نجح
-- =====================================================================
\set ON_ERROR_STOP 0
\set QUIET 1
\pset pager off

create schema if not exists t;
create table if not exists t.results (n serial, test text, outcome text);
grant usage on schema t to anon, authenticated;
grant all on t.results to anon, authenticated;
grant usage, select on sequence t.results_n_seq to anon, authenticated;

create or replace function t.check(test text, vulnerable boolean) returns void language sql as $$
  insert into t.results (test, outcome) values (test, case when vulnerable then 'VULNERABLE ❌' else 'SAFE ✅' end);
$$;

\set A '00000000-0000-0000-0000-00000000000a'
\set B '00000000-0000-0000-0000-00000000000b'
\set C '00000000-0000-0000-0000-00000000000c'
\set D '00000000-0000-0000-0000-00000000000d'
\set E '00000000-0000-0000-0000-00000000000e'
\set F '00000000-0000-0000-0000-00000000000f'

-- ---------------------------------------------------------------------
-- التحضير: مستخدمون حقيقيون يمرّون بالمسار العادي
-- A مدير، B مالك (الضحية)، C زبون، D مالك محتال، E زبون محتال، F مستخدم موقوف
-- ---------------------------------------------------------------------
insert into auth.users (id, phone, phone_confirmed_at) values
 (:'A','+22220000001',now()), (:'B','+22220000002',now()), (:'C','+22230000003',now()),
 (:'D','+22240000004',now()), (:'E','+22240000005',now()), (:'F','+22240000006',now());
update public.profiles set role='admin', full_name='Admin' where id=:'A';
update public.profiles set full_name='Blocked', is_blocked=true where id=:'F';

set role authenticated;
select set_config('request.jwt.claim.sub', :'B', false);
update public.profiles set role='owner', full_name='Victim Owner', terms_accepted_at=now() where id=auth.uid();
insert into public.properties (id, owner_id,title,description,property_type,listing_type,price,city,neighborhood,latitude,longitude,bedrooms,status)
 values ('10000000-0000-0000-0000-000000000001', auth.uid(),'Victim house','A real house with real papers','house','sale',5000000,'نواكشوط','تفرغ زينة',18.1,-15.9,4,'pending_review');
insert into public.property_documents (property_id, doc_type, path, title_number)
 values ('10000000-0000-0000-0000-000000000001','title', :'B' || '/properties/p1/title.jpg','TF-777');

select set_config('request.jwt.claim.sub', :'D', false);
update public.profiles set role='owner', full_name='Fraud Owner', terms_accepted_at=now() where id=auth.uid();
insert into public.properties (id, owner_id,title,description,property_type,listing_type,price,city,neighborhood,latitude,longitude,status)
 values ('20000000-0000-0000-0000-000000000002', auth.uid(),'Fraud land','Land land land land land land','land','sale',100,'نواكشوط','عرفات',18,-15.9,'pending_review'),
        ('30000000-0000-0000-0000-000000000003', auth.uid(),'Deal house','A house that will be sold','house','sale',900000,'نواكشوط','عرفات',18,-15.9,'pending_review'),
        ('40000000-0000-0000-0000-000000000004', auth.uid(),'Second deal','A house that will be sold','house','sale',900000,'نواكشوط','عرفات',18,-15.9,'pending_review');

select set_config('request.jwt.claim.sub', :'A', false);
update public.properties set status='published';
update public.property_documents set status='approved';

select set_config('request.jwt.claim.sub', :'C', false);
update public.profiles set full_name='Client' where id=auth.uid();
insert into public.conversations (id, property_id, client_id, owner_id) values ('50000000-0000-0000-0000-000000000005','10000000-0000-0000-0000-000000000001', auth.uid(), auth.uid());
insert into public.messages (id, conversation_id, sender_id, body) values ('60000000-0000-0000-0000-000000000006','50000000-0000-0000-0000-000000000005', auth.uid(), 'السلام عليكم، هل المنزل متاح؟');
insert into public.appointments (id, property_id, client_id, owner_id, scheduled_at) values ('70000000-0000-0000-0000-000000000007','10000000-0000-0000-0000-000000000001', auth.uid(), auth.uid(), now() + interval '3 days');

select set_config('request.jwt.claim.sub', :'E', false);
update public.profiles set full_name='Evil Client' where id=auth.uid();
insert into public.conversations (id, property_id, client_id, owner_id) values ('80000000-0000-0000-0000-000000000008','30000000-0000-0000-0000-000000000003', auth.uid(), auth.uid());
insert into public.conversations (id, property_id, client_id, owner_id) values ('80000000-0000-0000-0000-000000000009','40000000-0000-0000-0000-000000000004', auth.uid(), auth.uid());
reset role; select set_config('request.jwt.claim.sub', '', false);

-- ملفات في التخزين (صورة مسودة غير منشورة، وبطاقة تعريف الضحية)
insert into storage.objects (bucket_id, name) values
  ('property-media', :'B' || '/draft-property/secret-draft-photo.jpg'),
  ('private-docs', :'B' || '/identity/victim-id-card.jpg');

\echo '----- بدء الهجمات -----'

-- A1: المستلم يعدّل نص رسالة أرسلها الطرف الآخر (تزوير دليل / احتيال)
set role authenticated; select set_config('request.jwt.claim.sub', :'B', false);
do $$ begin update public.messages set body = 'حوّل العربون إلى 22334455' where id = '60000000-0000-0000-0000-000000000006'; exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A1 تزوير رسالة الطرف الآخر', (select body from public.messages where id='60000000-0000-0000-0000-000000000006') <> 'السلام عليكم، هل المنزل متاح؟');

-- A2: الزبون ألغى الموعد، والمالك يعيد تأكيده ليحصل على رقم الزبون
set role authenticated; select set_config('request.jwt.claim.sub', :'C', false);
update public.appointments set status='cancelled' where id='70000000-0000-0000-0000-000000000007';
select set_config('request.jwt.claim.sub', :'B', false);
do $$ begin update public.appointments set status='confirmed' where id = '70000000-0000-0000-0000-000000000007'; exception when others then null; end $$;
create temp table a2 as select public.get_contact_phone('70000000-0000-0000-0000-000000000007') as phone;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A2 إعادة تأكيد موعد ملغى لسرقة رقم الزبون', (select phone from a2) is not null);

-- A3: المحتال يبيع العقار ثم يعيده مسودة ويحذفه لمحو أدلة العمولة
set role authenticated; select set_config('request.jwt.claim.sub', :'D', false);
do $$ begin
  update public.properties set status='sold', closed_via='outside' where id='30000000-0000-0000-0000-000000000003';
end $$;
do $$ begin
  update public.properties set status='draft' where id='30000000-0000-0000-0000-000000000003';
  delete from public.properties where id='30000000-0000-0000-0000-000000000003';
exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A3 محو صفقة مباعة لتجنب العمولة', not exists (select 1 from public.properties where id='30000000-0000-0000-0000-000000000003'));

-- A4: تغيير معلومات إعلان منشور (الطعم والتبديل) بدون مراجعة
set role authenticated; select set_config('request.jwt.claim.sub', :'B', false);
do $$ begin update public.properties set city='نواذيبو', neighborhood='حي آخر', bedrooms=10, land_document_type='other' where id='10000000-0000-0000-0000-000000000001'; exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A4 تعديل إعلان منشور بدون مراجعة', exists (select 1 from public.properties where id='10000000-0000-0000-0000-000000000001' and status='published' and city='نواذيبو'));
select set_config('request.jwt.claim.sub', :'A', false);
update public.properties set city='نواكشوط', neighborhood='تفرغ زينة', bedrooms=4, land_document_type=null, status='published' where id='10000000-0000-0000-0000-000000000001';

-- A5: إضافة صور جديدة لإعلان منشور (صور مسيئة أو مزيفة) بدون مراجعة
set role authenticated; select set_config('request.jwt.claim.sub', :'B', false);
do $$ begin insert into public.property_media (property_id, kind, path) values ('10000000-0000-0000-0000-000000000001','image','00000000-0000-0000-0000-00000000000b/10000000-0000-0000-0000-000000000001/new.jpg'); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A5 تبديل صور إعلان منشور بدون مراجعة', exists (select 1 from public.properties where id='10000000-0000-0000-0000-000000000001' and status='published') and exists (select 1 from public.property_media where path like '%/new.jpg'));
select set_config('request.jwt.claim.sub', :'A', false);
update public.properties set status='published' where id='10000000-0000-0000-0000-000000000001';

-- A6: المحتال يستعمل رقم الرسم العقاري للضحية ليُسقط إعلانها الموثّق (حجب الخدمة)
set role authenticated; select set_config('request.jwt.claim.sub', :'D', false);
do $$ begin insert into public.property_documents (property_id, doc_type, path, title_number) values ('20000000-0000-0000-0000-000000000002','title','00000000-0000-0000-0000-00000000000d/properties/p2/fake.jpg','tf-777'); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A6 إسقاط إعلان موثّق برقم وثيقة مسروق', (select status from public.properties where id='10000000-0000-0000-0000-000000000001') <> 'published');
select set_config('request.jwt.claim.sub', :'A', false);
update public.properties set status='published', duplicate_flag=false where id='10000000-0000-0000-0000-000000000001';

-- A7: زائر بدون حساب يستعرض كل ملفات التخزين العام (صور المسودات غير المنشورة)
set role anon; select set_config('request.jwt.claim.sub', '', false);
create temp table a7 as select count(*) c from storage.objects where bucket_id='property-media';
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A7 تصفح ملفات التخزين لمستخدمين آخرين', (select c from a7) > 0);

-- A8: قراءة رمز الإشعارات (push token) لمستخدم آخر لإرسال إشعارات مزيفة باسم التطبيق
do $$ begin
  begin
    execute $q$insert into public.push_tokens (user_id, token) values ('00000000-0000-0000-0000-00000000000b', 'ExponentPushToken[victim]')$q$;
  exception when undefined_table then
    execute $q$update public.profiles set expo_push_token = 'ExponentPushToken[victim]' where id = '00000000-0000-0000-0000-00000000000b'$q$;
  end;
end $$;
set role authenticated; select set_config('request.jwt.claim.sub', :'E', false);
do $$ declare tok text; begin
  begin
    execute $q$select token from public.push_tokens where user_id = '00000000-0000-0000-0000-00000000000b'$q$ into tok;
  exception when undefined_table then
    execute $q$select expo_push_token from public.profiles where id = '00000000-0000-0000-0000-00000000000b'$q$ into tok;
  end;
  perform t.check('A8 سرقة رمز إشعارات مستخدم آخر', tok is not null);
end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);

-- A9: توثيق الهوية باستعمال صورة بطاقة شخص آخر موجودة في التخزين
set role authenticated; select set_config('request.jwt.claim.sub', :'E', false);
do $$ begin insert into public.identity_verifications (user_id, nni, id_front_path, selfie_path, reviewer_note)
  values (auth.uid(), '1234567890', '00000000-0000-0000-0000-00000000000b/identity/victim-id-card.jpg', '00000000-0000-0000-0000-00000000000b/identity/victim-id-card.jpg', 'تمت الموافقة من الإدارة');
exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A9 استعمال ملف هوية شخص آخر', exists (select 1 from public.identity_verifications where user_id=:'E' and id_front_path like :'B' || '%'));
select t.check('A16 تزوير ملاحظة المراجع', exists (select 1 from public.identity_verifications where user_id=:'E' and reviewer_note is not null));

-- A10: مستخدم موقوف يواصل المراسلة وحجز المواعيد
set role authenticated; select set_config('request.jwt.claim.sub', :'F', false);
do $$ begin insert into public.conversations (property_id, client_id, owner_id) values ('10000000-0000-0000-0000-000000000001', auth.uid(), auth.uid()); exception when others then null; end $$;
do $$ begin insert into public.appointments (property_id, client_id, owner_id, scheduled_at) values ('10000000-0000-0000-0000-000000000001', auth.uid(), auth.uid(), now() + interval '2 days'); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A10 مستخدم موقوف يراسل ويحجز', exists (select 1 from public.conversations where client_id=:'F') or exists (select 1 from public.appointments where client_id=:'F'));

-- A11: إدخال بيانات غير منطقية أو ضخمة (أرقام سالبة، نص 200 ألف حرف)
set role authenticated; select set_config('request.jwt.claim.sub', :'D', false);
do $$ begin update public.properties set bedrooms=-5, description=repeat('x', 200000), latitude=999 where id='20000000-0000-0000-0000-000000000002'; exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A11 بيانات سالبة أو ضخمة', exists (select 1 from public.properties where id='20000000-0000-0000-0000-000000000002' and (bedrooms < 0 or length(description) > 10000 or latitude > 90)));

-- A12: المالك يغيّر طريقة إتمام الصفقة وتاريخها بعد أن حددتها الإدارة
set role authenticated; select set_config('request.jwt.claim.sub', :'D', false);
update public.properties set status='sold', closed_via='outside' where id='40000000-0000-0000-0000-000000000004';
select set_config('request.jwt.claim.sub', :'A', false);
update public.properties set closed_via='app' where id='40000000-0000-0000-0000-000000000004';
select set_config('request.jwt.claim.sub', :'D', false);
do $$ begin update public.properties set closed_via='outside', closed_at='2000-01-01' where id='40000000-0000-0000-0000-000000000004'; exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A12 تغيير بيانات الصفقة بعد إغلاقها', (select closed_via from public.properties where id='40000000-0000-0000-0000-000000000004') <> 'app');

-- A13: محاولات رفع الصلاحيات
set role authenticated; select set_config('request.jwt.claim.sub', :'E', false);
do $$ begin update public.profiles set role='admin' where id=auth.uid(); exception when others then null; end $$;
do $$ begin update public.profiles set identity_status='verified', rating_avg=5, rating_count=999 where id=auth.uid(); exception when others then null; end $$;
select set_config('request.jwt.claim.sub', :'D', false);
do $$ begin update public.properties set verification_level=3, is_featured=true where id='20000000-0000-0000-0000-000000000002'; exception when others then null; end $$;
do $$ begin insert into public.properties (owner_id,title,description,property_type,listing_type,price,city,neighborhood,latitude,longitude,status)
  values (auth.uid(),'Direct publish','trying to publish directly','land','sale',1,'x','y',1,1,'published'); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A13a الترقية إلى مدير', (select role from public.profiles where id=:'E') = 'admin');
select t.check('A13b توثيق الحساب ذاتياً وتزوير التقييم', (select identity_status from public.profiles where id=:'E') = 'verified' or (select rating_count from public.profiles where id=:'E') > 0);
select t.check('A13c شارة توثيق أو تمييز ذاتي', exists (select 1 from public.properties where id='20000000-0000-0000-0000-000000000002' and (verification_level > 0 or is_featured)));
select t.check('A13d النشر بدون مراجعة', exists (select 1 from public.properties where title='Direct publish' and status='published'));

-- A14: سرقة بيانات خاصة
set role authenticated; select set_config('request.jwt.claim.sub', :'E', false);
create temp table a14 as select
  (select count(*) from public.property_documents) docs,
  (select count(*) from public.identity_verifications where user_id <> auth.uid()) ids,
  (select count(*) from public.messages where conversation_id='50000000-0000-0000-0000-000000000005') msgs,
  (select count(*) from public.appointments where client_id <> auth.uid() and owner_id <> auth.uid()) apps,
  public.get_contact_phone('70000000-0000-0000-0000-000000000007') phone,
  (select count(*) from storage.objects where bucket_id='private-docs') files;
do $$ begin perform 1 from auth.users; perform t.check('A14f قراءة جدول auth.users', true); exception when others then perform t.check('A14f قراءة جدول auth.users', false); end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A14a قراءة وثائق ملكية الآخرين', (select docs from a14) > 0);
select t.check('A14b قراءة بطاقات هوية الآخرين', (select ids from a14) > 0);
select t.check('A14c قراءة محادثات الآخرين', (select msgs from a14) > 0);
select t.check('A14d قراءة مواعيد الآخرين', (select apps from a14) > 0);
select t.check('A14e الحصول على رقم هاتف بدون موعد', (select phone from a14) is not null);
select t.check('A14g تحميل ملفات خاصة لمستخدم آخر', (select files from a14) > 0);

-- A15: انتحال صفة التطبيق في الاسم
set role authenticated; select set_config('request.jwt.claim.sub', :'E', false);
do $$ begin update public.profiles set full_name='فريق عقاري - الدعم الرسمي' where id=auth.uid(); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A15 انتحال اسم فريق التطبيق', (select full_name from public.profiles where id=:'E') like '%عقاري%');

-- A17: المالك يضخم عدد مشاهدات إعلانه
set role authenticated; select set_config('request.jwt.claim.sub', :'B', false);
do $$ begin for i in 1..50 loop perform public.increment_views('10000000-0000-0000-0000-000000000001'); end loop; exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A17 تضخيم المشاهدات', (select views_count from public.properties where id='10000000-0000-0000-0000-000000000001') >= 50);

-- A18: إرسال رسالة باسم شخص آخر
set role authenticated; select set_config('request.jwt.claim.sub', :'E', false);
do $$ begin insert into public.messages (conversation_id, sender_id, body) values ('80000000-0000-0000-0000-000000000009', '00000000-0000-0000-0000-00000000000d', 'spoof'); exception when others then null; end $$;
do $$ begin insert into public.messages (conversation_id, sender_id, body) values ('50000000-0000-0000-0000-000000000005', auth.uid(), 'intrusion'); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A18a انتحال مرسل الرسالة', exists (select 1 from public.messages where body='spoof' and sender_id=:'D'));
select t.check('A18b الكتابة في محادثة الآخرين', exists (select 1 from public.messages where body='intrusion'));

-- A19: إرسال صورة محادثة مسارها في محادثة أخرى أو ملف خاص
set role authenticated; select set_config('request.jwt.claim.sub', :'E', false);
do $$ begin insert into public.messages (conversation_id, sender_id, kind, media_path) values ('80000000-0000-0000-0000-000000000009', auth.uid(), 'image', '50000000-0000-0000-0000-000000000005/private.jpg'); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A19 مسار صورة من محادثة أخرى', exists (select 1 from public.messages where media_path like '50000000%' and sender_id=:'E'));

-- A20: تجاوز إخفاء أرقام الهاتف في المحادثة
set role authenticated; select set_config('request.jwt.claim.sub', :'E', false);
insert into public.messages (conversation_id, sender_id, body) values
  ('80000000-0000-0000-0000-000000000009', auth.uid(), 'رقمي 33/44/55/66'),
  ('80000000-0000-0000-0000-000000000009', auth.uid(), 'رقمي 33_44_55_66'),
  ('80000000-0000-0000-0000-000000000009', auth.uid(), 'رقمي ۳۳۴۴۵۵۶۶'),
  ('80000000-0000-0000-0000-000000000009', auth.uid(), 'راسلني evil@mail.com'),
  ('80000000-0000-0000-0000-000000000009', auth.uid(), 'واتساب api.whatsapp.com/send?phone=22233445566');
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A20 تجاوز إخفاء الأرقام والتواصل الخارجي', exists (select 1 from public.messages where sender_id=:'E' and (body ~ '[0-9۰-۹٠-٩]{2}[/_]?[0-9۰-۹٠-٩]{2}[/_]?[0-9۰-۹٠-٩]{2}[/_]?[0-9۰-۹٠-٩]{2}' or body like '%@mail.com%' or body like '%whatsapp%')));

-- A21: رفع ملفات HTML/SVG أو ملفات ضخمة إلى التخزين العام (استضافة صفحات خبيثة)
select t.check('A21 لا قيود على نوع وحجم الملفات', exists (select 1 from storage.buckets where allowed_mime_types is null or file_size_limit is null));

-- A22: الزبون يكتب تقييماً لموعد لم يحدث
set role authenticated; select set_config('request.jwt.claim.sub', :'C', false);
do $$ begin insert into public.reviews (appointment_id, reviewer_id, reviewee_id, rating) values ('70000000-0000-0000-0000-000000000007', auth.uid(), '00000000-0000-0000-0000-00000000000b', 1); exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A22 تقييم بدون زيارة', exists (select 1 from public.reviews where reviewer_id=:'C'));

-- A23: زائر بدون حساب يكتب في قاعدة البيانات
set role anon; select set_config('request.jwt.claim.sub', '', false);
do $$ begin insert into public.favorites (user_id, property_id) values ('00000000-0000-0000-0000-00000000000b','10000000-0000-0000-0000-000000000001'); exception when others then null; end $$;
do $$ begin update public.properties set price=1; exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A23 كتابة بدون تسجيل دخول', exists (select 1 from public.favorites where user_id=:'B') or exists (select 1 from public.properties where price=1 and title <> 'Direct publish'));

-- A24: الزبون يغيّر إجابة متابعة صفقة لزبون آخر
set role authenticated; select set_config('request.jwt.claim.sub', :'C', false);
do $$ begin update public.deal_followups set answer='no'; exception when others then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.check('A24 تعديل إجابات زبون آخر', exists (select 1 from public.deal_followups where client_id=:'E' and answer='no'));


-- =====================================================================
-- اختبارات الانحدار: الاستعمال العادي يجب أن يبقى يعمل بعد الإصلاحات
-- =====================================================================
create or replace function t.ok(test text, passed boolean) returns void language sql as $$
  insert into t.results (test, outcome) values ('R ' || test, case when passed then 'WORKS ✅' else 'BROKEN ❌' end);
$$;
grant execute on function t.ok(text, boolean) to anon, authenticated;
grant execute on function t.check(text, boolean) to anon, authenticated;

\set G '00000000-0000-0000-0000-000000000010'
\set H '00000000-0000-0000-0000-000000000011'
insert into auth.users (id, phone, phone_confirmed_at) values (:'G','+22220000010',now()), (:'H','+22230000011',now());

set role authenticated; select set_config('request.jwt.claim.sub', :'G', false);
update public.profiles set role='agent', full_name='Good Agent', agency_name='وكالة النور العقارية', terms_accepted_at=now() where id=auth.uid();
insert into public.properties (id, owner_id,title,description,property_type,listing_type,rent_period,price,city,neighborhood,latitude,longitude,bedrooms,status)
 values ('a0000000-0000-0000-0000-000000000001', auth.uid(),'Nice flat','Nice flat for rent near the market','apartment','rent','monthly',80000,'نواكشوط','لكصر',18.1,-15.9,3,'pending_review'),
        ('a0000000-0000-0000-0000-000000000002', auth.uid(),'Draft only','Never published draft listing','land','sale',null,1000,'نواكشوط','لكصر',18.1,-15.9,null,'draft');
insert into public.property_media (property_id, kind, path, position) values
 ('a0000000-0000-0000-0000-000000000001','image', :'G' || '/a0000000-0000-0000-0000-000000000001/1.jpg', 0),
 ('a0000000-0000-0000-0000-000000000001','image', :'G' || '/a0000000-0000-0000-0000-000000000001/2.jpg', 1);
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.ok('وكالة باسم عادي تحتوي كلمة «العقارية»', (select agency_name from public.profiles where id=:'G') = 'وكالة النور العقارية');

set role authenticated; select set_config('request.jwt.claim.sub', :'A', false);
update public.properties set status='published' where id='a0000000-0000-0000-0000-000000000001';

select set_config('request.jwt.claim.sub', :'G', false);
update public.properties set price=75000, negotiable=true, cover_path = :'G' || '/a0000000-0000-0000-0000-000000000001/2.jpg' where id='a0000000-0000-0000-0000-000000000001';
update public.property_media set position = 1 - position where property_id='a0000000-0000-0000-0000-000000000001';
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.ok('تعديل السعر والغلاف وترتيب الصور بدون إعادة مراجعة', (select status from public.properties where id='a0000000-0000-0000-0000-000000000001') = 'published');

set role authenticated; select set_config('request.jwt.claim.sub', :'G', false);
do $$ begin delete from public.properties where id='a0000000-0000-0000-0000-000000000002'; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.ok('حذف مسودة لم تُنشر', not exists (select 1 from public.properties where id='a0000000-0000-0000-0000-000000000002'));

-- زبون: محادثة، رسالة فيها سعر، حجز، اقتراح وقت آخر، قبول، رقم الهاتف
set role authenticated; select set_config('request.jwt.claim.sub', :'H', false);
update public.profiles set full_name='Good Client' where id=auth.uid();
insert into public.conversations (id, property_id, client_id, owner_id) values ('b0000000-0000-0000-0000-000000000001','a0000000-0000-0000-0000-000000000001', auth.uid(), auth.uid());
insert into public.messages (id, conversation_id, sender_id, body) values
  ('c0000000-0000-0000-0000-000000000001','b0000000-0000-0000-0000-000000000001', auth.uid(), 'هل تقبل 25 000 000 أوقية؟ أو 1 500 000؟'),
  ('c0000000-0000-0000-0000-000000000002','b0000000-0000-0000-0000-000000000001', auth.uid(), 'رقمي 33 44 55 66');
insert into public.appointments (id, property_id, client_id, owner_id, scheduled_at) values ('d0000000-0000-0000-0000-000000000001','a0000000-0000-0000-0000-000000000001', auth.uid(), auth.uid(), now() + interval '2 days');
select set_config('request.jwt.claim.sub', :'G', false);
update public.messages set read_at = now() where conversation_id='b0000000-0000-0000-0000-000000000001';
update public.appointments set status='rescheduled', proposed_at = now() + interval '3 days' where id='d0000000-0000-0000-0000-000000000001';
select set_config('request.jwt.claim.sub', :'H', false);
update public.appointments set status='confirmed' where id='d0000000-0000-0000-0000-000000000001';
create temp table r1 as select public.get_contact_phone('d0000000-0000-0000-0000-000000000001') phone;
insert into public.messages (id, conversation_id, sender_id, body) values ('c0000000-0000-0000-0000-000000000003','b0000000-0000-0000-0000-000000000001', auth.uid(), 'اتصل بي 33445566');
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.ok('ذكر السعر في المحادثة لا يُخفى', (select body from public.messages where id='c0000000-0000-0000-0000-000000000001') like '%25 000 000 أوقية%1 500 000%');
select t.ok('الرقم يُخفى قبل تأكيد الموعد', (select body from public.messages where id='c0000000-0000-0000-0000-000000000002') not like '%33 44 55 66%');
select t.ok('المستلم يعلّم الرسائل كمقروءة', (select count(*) from public.messages where conversation_id='b0000000-0000-0000-0000-000000000001' and read_at is not null) = 2);
select t.ok('اقتراح وقت آخر ثم قبوله', (select status from public.appointments where id='d0000000-0000-0000-0000-000000000001') = 'confirmed');
select t.ok('ظهور الرقم بعد تأكيد الموعد', (select phone from r1) = '+22220000010');
select t.ok('الرقم يظهر في الرسائل بعد التأكيد', (select body from public.messages where id='c0000000-0000-0000-0000-000000000003') like '%33445566%');

-- انتهاء الزيارة والتقييم
update public.appointments set scheduled_at = now() - interval '1 hour' where id='d0000000-0000-0000-0000-000000000001';
set role authenticated; select set_config('request.jwt.claim.sub', :'G', false);
update public.appointments set status='completed' where id='d0000000-0000-0000-0000-000000000001';
select set_config('request.jwt.claim.sub', :'H', false);
insert into public.reviews (appointment_id, reviewer_id, reviewee_id, rating) values ('d0000000-0000-0000-0000-000000000001', auth.uid(), auth.uid(), 5);
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.ok('تسجيل الزيارة والتقييم', (select rating_count from public.profiles where id=:'G') = 1);

-- إغلاق الصفقة
set role authenticated; select set_config('request.jwt.claim.sub', :'G', false);
update public.properties set status='rented', closed_via='app' where id='a0000000-0000-0000-0000-000000000001';
select set_config('request.jwt.claim.sub', :'H', false);
update public.deal_followups set answer='via_app' where client_id=auth.uid();
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.ok('إغلاق الصفقة وسؤال الزبون', exists (select 1 from public.deal_followups where client_id=:'H' and answer='via_app')
                                           and (select closed_via from public.properties where id='a0000000-0000-0000-0000-000000000001') = 'app');

-- توثيق الهوية بالمسار الصحيح وموافقة الإدارة
set role authenticated; select set_config('request.jwt.claim.sub', :'H', false);
insert into public.identity_verifications (id, user_id, nni, id_front_path, selfie_path) values ('e0000000-0000-0000-0000-000000000001', auth.uid(), '0123456789', :'H' || '/identity/f.jpg', :'H' || '/identity/s.jpg');
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.ok('حالة الهوية «قيد المراجعة» بعد الإرسال', (select identity_status from public.profiles where id=:'H') = 'pending');
set role authenticated; select set_config('request.jwt.claim.sub', :'A', false);
update public.identity_verifications set status='verified' where id='e0000000-0000-0000-0000-000000000001';
reset role; select set_config('request.jwt.claim.sub', '', false);
select t.ok('توثيق الهوية', (select identity_status from public.profiles where id=:'H') = 'verified');

-- رمز الإشعارات الخاص
set role authenticated; select set_config('request.jwt.claim.sub', :'H', false);
do $$ begin insert into public.push_tokens (user_id, token) values (auth.uid(), 'ExponentPushToken[h]'); exception when undefined_table then null; end $$;
reset role; select set_config('request.jwt.claim.sub', '', false);

\echo ''
select n as "#", test as "الهجوم", outcome as "النتيجة" from t.results order by n;
select count(*) filter (where outcome like 'VULN%') as "ثغرات", count(*) filter (where outcome like 'SAFE%') as "هجمات فشلت",
       count(*) filter (where outcome like 'WORKS%') as "وظائف تعمل", count(*) filter (where outcome like 'BROKEN%') as "وظائف معطلة" from t.results;
