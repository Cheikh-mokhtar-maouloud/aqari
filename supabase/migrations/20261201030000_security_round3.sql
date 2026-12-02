-- =====================================================================
-- عقاري — تقوية الأمان (الجولة الثالثة من اختبار الاختراق)
-- كل قسم يذكر رقم الهجوم الذي يمنعه (انظر supabase/tests/attacks3.sql و race.sh)
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) صلاحيات خطيرة لا يحتاجها التطبيق: TRUNCATE يتجاوز RLS (C1)
-- ---------------------------------------------------------------------
revoke truncate, references, trigger on all tables in schema public from anon, authenticated;
alter default privileges in schema public revoke truncate, references, trigger on tables from anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) السجل الأمني: لا يُمحى مع المحاولة (C3) ولا يمكن إغراقه (C17)
--    المحاولات الاحتيالية الواضحة صارت تُتجاهَل بصمت (return null) بعد تسجيلها،
--    لأن رفع خطأ كان يلغي المعاملة كلها ومعها سطر السجل
-- ---------------------------------------------------------------------
create or replace function public.log_security_event(kind text, details jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  -- حد أقصى 30 حدثاً في الساعة لكل مستخدم، والتفاصيل مقصوصة
  if auth.uid() is not null and (
    select count(*) from public.security_events where user_id = auth.uid() and created_at > now() - interval '1 hour'
  ) >= 30 then
    return;
  end if;
  insert into public.security_events (user_id, kind, details)
  values (auth.uid(), left(kind, 60), case when length(details::text) > 2000 then jsonb_build_object('truncated', left(details::text, 2000)) else details end);
end $$;
revoke execute on function public.log_security_event(text, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) منع التزامن: طلبات متوازية من نفس المستخدم أو على نفس الإعلان تُنفَّذ بالتتابع (D1-D3)
--    المشغّلات التي تبدأ بـ aa_ تعمل قبل كل المشغّلات الأخرى (ترتيب أبجدي)
-- ---------------------------------------------------------------------
create or replace function public.serialize_actor()
returns trigger language plpgsql security definer set search_path = public as $$
declare k text;
begin
  k := case tg_argv[0]
         when 'user' then 'u:' || coalesce(auth.uid()::text, 'anon')
         else 'p:' || coalesce(to_jsonb(new) ->> tg_argv[0], '')
       end;
  perform pg_advisory_xact_lock(hashtextextended(tg_table_name || ':' || k, 0));
  return new;
end $$;

create trigger aa_serialize before insert on public.property_media for each row execute function public.serialize_actor('property_id');
create trigger aa_serialize before insert on public.property_documents for each row execute function public.serialize_actor('property_id');
create trigger aa_serialize before insert on public.identity_verifications for each row execute function public.serialize_actor('user');
create trigger aa_serialize before insert on public.appointments for each row execute function public.serialize_actor('user');
create trigger aa_serialize before insert on public.conversations for each row execute function public.serialize_actor('user');
create trigger aa_serialize before insert on public.messages for each row execute function public.serialize_actor('user');
create trigger aa_serialize before insert on public.properties for each row execute function public.serialize_actor('user');

-- عدّ الصور قبل الإدخال (كان بعده) حتى يعمل مع القفل
drop trigger guard_media_count on public.property_media;
create or replace function public.guard_media_count()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from public.property_media where property_id = new.property_id) >= 25 then
    raise exception 'الحد الأقصى 25 صورة وفيديو للإعلان' using errcode = '54000';
  end if;
  return new;
end $$;
create trigger ab_media_count before insert on public.property_media
  for each row execute function public.guard_media_count();

-- ---------------------------------------------------------------------
-- 4) كشف وسائل التواصل: أسطر وفواصل كثيرة بين الأرقام (C8)، روابط عامة ومختصرة وأسماء حسابات (C10, C11)،
--    مع عدم إخفاء التواريخ (كان خطأً: 25/12/2026 يُخفى)
-- ---------------------------------------------------------------------
create or replace function public.mask_contacts(body text)
returns text language plpgsql immutable as $$
declare
  d   text := '[0-9٠-٩۰-۹]';
  sep text := '[^0-9٠-٩۰-۹]{0,3}';
  money text := '[[:space:]]*(أوقية|اوقية|أوقيه|اوقيه|mru|um|ألف|الف|مليون|ملايين)';
  r text := body;
  c text;
  m text[];
  digits text;
  pat text;
  ch text;
  dm text[];
begin
  if r is null then return null; end if;
  -- نسخة للكشف: كل سلسلة مسافات/أسطر/علامات ترقيم تصبح مسافة واحدة
  c := regexp_replace(r, '[[:space:]!"#$%&''()*+,\-./:;<=>?@\[\\\]^_`{|}~،؛٫٬«»“”…–—•·]+', ' ', 'g');
  for m in
    select regexp_matches(c, '((?:\+|00)?' || d || '(?:' || sep || d || '){7,})(?!' || sep || d || ')(' || money || ')?', 'gi')
  loop
    -- مبلغ بمجموعات من 3 أرقام متبوع بالعملة: ليس رقماً
    if m[2] is not null and m[1] ~ '^[0-9٠-٩۰-۹]{1,3}( [0-9٠-٩۰-۹]{3})+$' then continue; end if;
    -- تاريخ حقيقي (يوم/شهر/سنة) مع ساعة اختيارية: ليس رقماً
    dm := regexp_match(m[1], '^([0-9]{1,2}) ([0-9]{1,2}) ((19|20)[0-9]{2})( ([0-9]{1,2}) ([0-9]{2}))?$');
    if dm is not null and dm[1]::int between 1 and 31 and dm[2]::int between 1 and 12
       and (dm[6] is null or (dm[6]::int <= 23 and dm[7]::int <= 59)) then
      continue;
    end if;
    -- إخفاء نفس الأرقام في النص الأصلي مهما كان بينها من فواصل
    digits := regexp_replace(m[1], '[^0-9٠-٩۰-۹]', '', 'g');
    if length(digits) > 15 then
      -- سلسلة أرقام طويلة جداً (غير طبيعية): تُخفى كل الأرقام
      r := regexp_replace(r, '[0-9٠-٩۰-۹]', '•', 'g');
      exit;
    end if;
    pat := '';
    for ch in select regexp_split_to_table(digits, '') loop
      pat := pat || case when pat = '' then '' else '[^0-9٠-٩۰-۹]{0,40}' end || ch;
    end loop;
    r := regexp_replace(r, '(\+|00)?' || pat, ' [رقم مخفي — يظهر بعد تأكيد الموعد] ');
  end loop;

  r := regexp_replace(r, '[[:alnum:]._%+\-]+@[[:alnum:].\-]+\.[[:alpha:]]{2,}', '[بريد مخفي]', 'g');
  -- أي رابط أو اسم نطاق (مثل bit.ly/x أو site.com أو site.mr)
  r := regexp_replace(r, '(https?://|www\.)[^[:space:]]+', '[رابط مخفي]', 'gi');
  r := regexp_replace(r, '[a-z0-9][a-z0-9\-]*(\.[a-z0-9\-]+)*\.(com|net|org|info|biz|mr|me|ly|io|co|app|link|site|online|store|shop|xyz|page|to|gl|be|ma|fr|sn|ae|sa|tn|dz|eg|tv|us|uk|de|es|cc|ws|gg|live|club|top|vip|pro|digital|website|space)(/[^[:space:]]*)?($|[^a-z0-9])', '[رابط مخفي]\5', 'gi');
  -- أسماء حسابات @handle
  r := regexp_replace(r, '(^|[^[:alnum:]_])@[A-Za-z0-9_.]{3,}', '\1[حساب مخفي]', 'g');
  -- «واتساب/انستغرام/سناب...: اسم أو رقم»
  r := regexp_replace(r, '(واتساب|واتس|whatsapp|watsap|wtsp|تلغرام|تليغرام|telegram|سناب|سناب شات|snapchat|snap|انستا|انستغرام|انستقرام|instagram|insta|فيسبوك|فيس|facebook|تيك توك|تيكتوك|tiktok|ايميل|إيميل|email)[[:space:]]*[:：\-]?[[:space:]]*[A-Za-z0-9_.@]{3,}', '[وسيلة تواصل مخفية]', 'gi');
  r := regexp_replace(r, '(واتساب|واتس|whatsapp|watsap|wtsp|تلغرام|telegram|سناب|انستا)[[:space:]]*[:：]?[[:space:]]*[^[:space:]]*[0-9٠-٩۰-۹][^[:space:]]*', '[وسيلة تواصل مخفية]', 'gi');
  return r;
end $$;
revoke execute on function public.mask_contacts(text) from public, anon, authenticated;

-- رسالة «قطعة رقمية»: من 1 إلى 4 أرقام ونصفها أو أكثر أرقام (لكشف تقسيم الرقم على عدة رسائل) (C9)
create or replace function public.is_digit_fragment(t text)
returns boolean language sql immutable as $$
  select t is not null
     and length(regexp_replace(t, '[^0-9٠-٩۰-۹•]', '', 'g')) between 1 and 4
     and length(regexp_replace(t, '[^0-9٠-٩۰-۹•]', '', 'g')) * 2 >= length(regexp_replace(t, '[[:space:]]', '', 'g'));
$$;

-- سعر على شكل رقم هاتف موريتاني (C12)
create or replace function public.looks_like_phone(v numeric)
returns boolean language sql immutable as $$
  select v is not null and v = trunc(v) and v between 20000000 and 49999999 and mod(v, 1000) <> 0;
$$;

-- ---------------------------------------------------------------------
-- 5) رقم الرسم العقاري: الحروف الشبيهة والأصفار البادئة (C5)
--    المقارنة صارت على الأرقام فقط (4 أرقام على الأقل) إضافة للرقم الكامل
-- ---------------------------------------------------------------------
create or replace function public.title_digits_key(t text)
returns text language sql immutable as $$
  select nullif(ltrim(regexp_replace(translate(public.canonical_text(t), '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789'), '[^0-9]', '', 'g'), '0'), '');
$$;

create or replace function public.detect_duplicate_title()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  my_owner uuid;
  norm text := public.norm_title_number(new.title_number);
  dkey text := public.title_digits_key(new.title_number);
  others uuid[];
begin
  if norm is null then return new; end if;
  select owner_id into my_owner from public.properties where id = new.property_id;

  select array_agg(distinct d.property_id) into others
  from public.property_documents d join public.properties p on p.id = d.property_id
  where (public.norm_title_number(d.title_number) = norm
         or (length(coalesce(dkey, '')) >= 4 and public.title_digits_key(d.title_number) = dkey))
    and d.property_id <> new.property_id and p.owner_id <> my_owner and p.status <> 'archived';

  if others is not null then
    perform private.system_on();
    update public.properties set duplicate_flag = true,
           status = case when status = 'published' then 'pending_review' else status end
     where id = new.property_id;
    update public.properties p set duplicate_flag = true,
           status = case when p.status = 'published' and not exists (
                      select 1 from public.property_documents d
                      where d.property_id = p.id and d.status = 'approved'
                        and (public.norm_title_number(d.title_number) = norm or public.title_digits_key(d.title_number) = dkey))
                    then 'pending_review' else p.status end
     where p.id = any(others);
    perform private.system_off();
    insert into public.security_events (user_id, kind, details)
      values (auth.uid(), 'duplicate_title_number', jsonb_build_object('title_number', norm, 'property', new.property_id, 'others', others));
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 6) قبول الاتفاقية دليل لا يُمحى ولا يُزوَّر (C2) + العربيزي في الأسماء (C7)
-- ---------------------------------------------------------------------
create table public.terms_acceptances (
  id bigserial primary key,
  user_id uuid not null references public.profiles(id) on delete restrict,
  terms_version text not null,
  accepted_at timestamptz not null default now()
);
alter table public.terms_acceptances enable row level security;
create policy "own or admin reads acceptances" on public.terms_acceptances for select using (user_id = auth.uid() or public.is_admin());
insert into public.terms_acceptances (user_id, terms_version, accepted_at)
  select id, coalesce(terms_version, 'unknown'), terms_accepted_at from public.profiles where terms_accepted_at is not null;

create or replace function public.guard_profile()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  reserved text := '(^|[^a-z0-9ء-يٱ-ۓ])(عقاري|aqari|aqary|3aqari|3aqary|akari|aqar|admin|administrator|support|الإدارة|الادارة|الدعم|المدير)([^a-z0-9ء-يٱ-ۓ]|$)';
  n text;
begin
  if public.is_privileged() or public.is_system_update() then
    return new;
  end if;
  if new.role = 'admin' and old.role <> 'admin' then
    raise exception 'غير مسموح' using errcode = '42501';
  end if;
  new.full_name := nullif(trim(public.strip_invisible(new.full_name)), '');
  new.agency_name := nullif(trim(public.strip_invisible(new.agency_name)), '');
  n := lower(regexp_replace(public.canonical_text(coalesce(new.full_name,'') || ' | ' || coalesce(new.agency_name,'')), '[ً-ٰٟ]', '', 'g'));
  if n ~ reserved then
    raise exception 'هذا الاسم غير مسموح' using errcode = '22023';
  end if;
  if public.has_contact(new.full_name) or public.has_contact(new.agency_name) then
    raise exception 'لا تضع رقم هاتف أو وسيلة تواصل في الاسم' using errcode = '22023';
  end if;
  if new.avatar_url is not null and (new.avatar_url not like new.id::text || '/%' or new.avatar_url like '%..%') then
    raise exception 'صورة غير صالحة' using errcode = '22023';
  end if;

  -- الاتفاقية: تُقبل مرة لكل نسخة، بتاريخ الخادم، ولا تُمحى
  if new.terms_accepted_at is not null and (old.terms_accepted_at is null or new.terms_version is distinct from old.terms_version) then
    new.terms_version := left(coalesce(nullif(trim(new.terms_version), ''), 'unknown'), 20);
    new.terms_accepted_at := now();
    insert into public.terms_acceptances (user_id, terms_version) values (new.id, new.terms_version);
  else
    if old.terms_accepted_at is not null and (new.terms_accepted_at is distinct from old.terms_accepted_at or new.terms_version is distinct from old.terms_version) then
      perform public.log_security_event('terms_tamper_attempt', jsonb_build_object('old', old.terms_accepted_at));
    end if;
    new.terms_accepted_at := old.terms_accepted_at;
    new.terms_version := old.terms_version;
  end if;

  new.identity_status := old.identity_status;
  new.is_blocked := old.is_blocked;
  new.rating_avg := old.rating_avg;
  new.rating_count := old.rating_count;
  new.created_at := old.created_at;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 7) الرسائل: تعديل = تجاهل وتسجيل، ووقت القراءة يحدده الخادم (C14)
-- ---------------------------------------------------------------------
create or replace function public.guard_message_update()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.is_privileged() then return new; end if;
  if (to_jsonb(new) - 'read_at') <> (to_jsonb(old) - 'read_at') then
    perform public.log_security_event('message_tamper_attempt', jsonb_build_object('id', old.id));
    return null;
  end if;
  new.read_at := coalesce(old.read_at, now());
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 8) إجابة الزبون عن الصفقة نهائية بعد تسجيلها (C13)
-- ---------------------------------------------------------------------
create or replace function public.guard_followup()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.is_privileged() then
    return new;
  end if;
  if old.answer is not null then
    perform public.log_security_event('followup_change_attempt', jsonb_build_object('id', old.id, 'old', old.answer, 'new', new.answer));
    return null;
  end if;
  new.id := old.id;
  new.property_id := old.property_id;
  new.client_id := old.client_id;
  new.created_at := old.created_at;
  new.answered_at := now();
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 9) سؤال الزبون بعد 14 يوماً من الزيارة حتى لو بقي الإعلان منشوراً (C15)
-- ---------------------------------------------------------------------
create or replace function public.create_visit_followups()
returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  insert into public.deal_followups (property_id, client_id)
  select distinct a.property_id, a.client_id
  from public.appointments a
  where a.status = 'completed' and a.scheduled_at < now() - interval '14 days' and a.scheduled_at > now() - interval '90 days'
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;
revoke execute on function public.create_visit_followups() from public, anon, authenticated;

do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('visit-followups', '17 9 * * *', 'select public.create_visit_followups()');
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 10) سجل تدقيق لتصرفات المدير (C16)
-- ---------------------------------------------------------------------
create or replace function public.audit_admin_action()
returns trigger language plpgsql security definer set search_path = public as $$
declare changes jsonb;
begin
  if public.is_system_update() or not public.is_admin() then return new; end if;
  select jsonb_object_agg(key, jsonb_build_array(to_jsonb(old) -> key, value)) into changes
  from jsonb_each(to_jsonb(new))
  where key = any(tg_argv) and value is distinct from to_jsonb(old) -> key;
  if changes is not null then
    insert into public.security_events (user_id, kind, details)
    values (auth.uid(), 'admin_' || tg_table_name, jsonb_build_object('id', new.id, 'changes', changes));
  end if;
  return new;
end $$;

create trigger zz_audit_admin after update on public.profiles
  for each row execute function public.audit_admin_action('role', 'is_blocked', 'identity_status');
create trigger zz_audit_admin after update on public.properties
  for each row execute function public.audit_admin_action('status', 'verification_level', 'is_featured', 'featured_until', 'closed_via', 'rejection_reason', 'duplicate_flag');
create trigger zz_audit_admin after update on public.identity_verifications
  for each row execute function public.audit_admin_action('status');
create trigger zz_audit_admin after update on public.property_documents
  for each row execute function public.audit_admin_action('status');

-- سجلات التدقيق لا تُعدَّل ولا تُحذف حتى من المدير عبر الـAPI
revoke update, delete on public.security_events from anon, authenticated;

-- ---------------------------------------------------------------------
-- 11) التخزين: لا إعادة رفع فوق صورة مستعملة، ولا حذف صورة إعلان نُشر (C4)
-- ---------------------------------------------------------------------
create or replace function public.media_path_locked(object_name text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.property_media pm join public.properties p on p.id = pm.property_id
    where pm.path = object_name and (p.published_at is not null or p.status <> 'draft')
  ) or exists (select 1 from public.properties p where p.cover_path = object_name);
$$;

drop policy "media upload own folder" on storage.objects;
create policy "media upload own folder" on storage.objects for insert with check (
  bucket_id = 'property-media'
  and public.safe_object_name(name)
  and (storage.foldername(name))[1] = auth.uid()::text
  and public.owner_active(auth.uid())
  and public.storage_quota_ok('property-media', auth.uid()::text, 150)
  and not public.media_path_locked(name)
);

drop policy "media delete own" on storage.objects;
create policy "media delete own unlocked" on storage.objects for delete using (
  bucket_id = 'property-media'
  and (storage.foldername(name))[1] = auth.uid()::text
  and not public.media_path_locked(name)
);

-- ---------------------------------------------------------------------
-- 12) الدوال المعاد تعريفها: المحاولات الاحتيالية تُسجَّل ثم تُتجاهل بصمت
-- ---------------------------------------------------------------------
create or replace function public.guard_property()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  p public.profiles;
  free_keys text[] := array['price','negotiable','deposit','status','closed_via','closed_at','updated_at','views_count','cover_path'];
  allowed boolean;
begin
  if public.is_system_update() then return new; end if;
  new.updated_at := now();

  if public.is_privileged() then
    if new.status = 'published' then
      new.published_at := coalesce(new.published_at, old.published_at, now());
      if new.verification_level = 0 and exists (select 1 from public.profiles where id = new.owner_id and identity_status = 'verified') then
        new.verification_level := 1;
      end if;
    end if;
    return new;
  end if;

  perform public.assert_active_user();
  select * into p from public.profiles where id = auth.uid();

  -- تنظيف النصوص ومنع وسائل التواصل داخل الإعلان
  new.title := trim(public.strip_invisible(new.title));
  new.description := trim(public.strip_invisible(new.description));
  new.neighborhood := trim(public.strip_invisible(new.neighborhood));
  new.landmark := nullif(trim(public.strip_invisible(new.landmark)), '');
  new.district := nullif(trim(public.strip_invisible(new.district)), '');
  new.city := trim(public.strip_invisible(new.city));
  if public.has_contact(concat_ws(' | ', new.title, new.description, new.neighborhood, new.landmark, new.district, new.city)) then
    perform public.log_security_event('contact_in_listing', jsonb_build_object('title', new.title));
    raise exception 'لا تضع رقم هاتف أو رابط تواصل في الإعلان. الزبائن يتواصلون معك عبر التطبيق.' using errcode = '22023';
  end if;
  -- رقم هاتف مكتوب في خانة السعر أو الضمان (8 أرقام تبدأ بـ 2 أو 3 أو 4 وليست مبلغاً مدوّراً)
  if public.looks_like_phone(new.price) or public.looks_like_phone(new.deposit) then
    raise exception 'السعر غير منطقي. اكتب المبلغ الحقيقي بالأوقية.' using errcode = '22023';
  end if;

  if tg_op = 'INSERT' then
    if p.role is null or p.role not in ('owner','agent') then
      raise exception 'يجب أن يكون حسابك مالكاً أو وكيلاً لإضافة عقار' using errcode = '42501';
    end if;
    perform public.assert_rate_limit('properties', 'owner_id', 20, interval '1 day');
    new.owner_id := auth.uid();
    new.verification_level := 0;
    new.is_featured := false;
    new.featured_until := null;
    new.rejection_reason := null;
    new.duplicate_flag := false;
    new.views_count := 0;
    new.closed_via := null;
    new.closed_at := null;
    new.published_at := null;
    new.cover_path := null; -- يُحدَّد بعد رفع الصور
    new.created_at := now();
    if new.status not in ('draft','pending_review') then new.status := 'draft'; end if;
  else
    new.id := old.id;
    new.owner_id := old.owner_id;
    new.verification_level := old.verification_level;
    new.is_featured := old.is_featured;
    new.featured_until := old.featured_until;
    new.rejection_reason := old.rejection_reason;
    new.duplicate_flag := old.duplicate_flag;
    new.views_count := old.views_count;
    new.published_at := old.published_at;
    new.created_at := old.created_at;

    allowed := case old.status
      when 'draft'          then new.status in ('draft','pending_review','archived')
      when 'pending_review' then new.status in ('draft','pending_review','archived')
      when 'rejected'       then new.status in ('rejected','draft','pending_review','archived')
      when 'published'      then new.status in ('published','pending_review','sold','rented','archived')
      when 'archived'       then new.status in ('archived','draft','pending_review')
      else new.status = old.status
    end;
    if not allowed then
      perform public.log_security_event('illegal_property_transition', jsonb_build_object('id', old.id, 'from', old.status, 'to', new.status));
      return null;
    end if;

    if new.status in ('sold','rented') and old.status not in ('sold','rented') then
      new.closed_at := now();
      new.closed_via := coalesce(new.closed_via, 'unknown');
    else
      new.closed_at := old.closed_at;
      new.closed_via := old.closed_via;
    end if;

    if old.status in ('sold','rented') and to_jsonb(new) - 'updated_at' <> to_jsonb(old) - 'updated_at' then
      raise exception 'لا يمكن تعديل إعلان تم بيعه أو كراؤه' using errcode = '42501';
    end if;

    -- الغلاف يجب أن يكون صورة مسجلة في الإعلان (تمر بالمراجعة)
    if new.cover_path is distinct from old.cover_path and new.cover_path is not null and not exists (
      select 1 from public.property_media where property_id = old.id and path = new.cover_path and kind = 'image'
    ) then
      perform public.log_security_event('unreviewed_cover', jsonb_build_object('id', old.id, 'path', new.cover_path));
      return null;
    end if;

    if old.status = 'published' and new.status = 'published'
       and (to_jsonb(new) - free_keys) <> (to_jsonb(old) - free_keys) then
      new.status := 'pending_review';
    end if;
  end if;

  if new.status = 'pending_review' and p.terms_accepted_at is null then
    raise exception 'يجب قبول شروط الاستخدام واتفاقية العمولة قبل النشر' using errcode = '42501';
  end if;
  return new;
end $$;

create or replace function public.guard_property_media()
returns trigger language plpgsql security definer set search_path = public as $$
declare prop public.properties;
begin
  if public.is_privileged() then return new; end if;
  perform public.assert_active_user();
  select * into prop from public.properties where id = new.property_id;
  if prop.status in ('sold','rented') then raise exception 'الإعلان مغلق' using errcode = '42501'; end if;
  if new.path not like prop.owner_id::text || '/' || prop.id::text || '/%' or new.path like '%..%' then
    perform public.log_security_event('forged_media_path', to_jsonb(new));
    return null;
  end if;
  if tg_op = 'UPDATE' then
    new.property_id := old.property_id;
  else
    new.created_at := now();
  end if;
  if prop.status = 'published' and (tg_op = 'INSERT' or new.path is distinct from old.path or new.kind is distinct from old.kind) then
    perform private.system_on();
    update public.properties set status = 'pending_review', updated_at = now() where id = prop.id;
    perform private.system_off();
  end if;
  return new;
end $$;

create or replace function public.guard_property_document()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.is_privileged() then
    new.title_number := public.norm_title_number(new.title_number);
    return new;
  end if;
  perform public.assert_active_user();
  if new.path not like auth.uid()::text || '/properties/%' or new.path like '%..%' then
    perform public.log_security_event('forged_document_path', to_jsonb(new));
    return null;
  end if;
  if (select count(*) from public.property_documents where property_id = new.property_id) >= 10 then
    raise exception 'الحد الأقصى 10 وثائق للإعلان' using errcode = '54000';
  end if;
  new.title_number := public.norm_title_number(new.title_number);
  if new.doc_type = 'title' and coalesce(length(regexp_replace(new.title_number, '[^0-9]', '', 'g')), 0) < 3 then
    raise exception 'اكتب رقم وثيقة الملكية كما هو مكتوب عليها' using errcode = '22023';
  end if;
  new.status := 'pending';
  new.reviewer_note := null;
  new.created_at := now();
  return new;
end $$;

create or replace function public.guard_appointment()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  prop public.properties;
  me uuid := auth.uid();
  open_count int;
  ok boolean;
begin
  new.updated_at := now();
  if tg_op = 'INSERT' then
    perform public.assert_active_user();
    select * into prop from public.properties where id = new.property_id;
    if prop.id is null or prop.status <> 'published' or not public.owner_active(prop.owner_id) then
      raise exception 'هذا العقار غير متاح';
    end if;
    if prop.owner_id = me then raise exception 'لا يمكنك حجز موعد في عقارك'; end if;
    if new.scheduled_at < now() + interval '1 hour' or new.scheduled_at > now() + interval '60 days' then
      raise exception 'اختر وقتاً خلال الشهرين القادمين';
    end if;
    if not exists (select 1 from auth.users where id = me and phone_confirmed_at is not null) then
      raise exception 'وثّق رقم هاتفك أولاً';
    end if;
    select count(*) into open_count from public.appointments
      where client_id = me and status in ('pending','confirmed','rescheduled') and scheduled_at > now();
    if open_count >= 5 then raise exception 'لديك عدد كبير من المواعيد المفتوحة'; end if;
    perform public.assert_rate_limit('appointments', 'client_id', 10, interval '1 day');
    new.client_id := me;
    new.owner_id := prop.owner_id;
    new.status := 'pending';
    new.proposed_at := null;
    new.created_at := now();
    new.note := nullif(trim(public.mask_contacts(public.canonical_text(new.note))), '');
    return new;
  end if;

  if public.is_privileged() then return new; end if;
  perform public.assert_active_user();
  new.id := old.id;
  new.property_id := old.property_id;
  new.client_id := old.client_id;
  new.owner_id := old.owner_id;
  new.note := old.note;
  new.created_at := old.created_at;

  if me = old.owner_id then
    ok := case old.status
      when 'pending'     then new.status in ('confirmed','rejected','rescheduled','cancelled')
      when 'rescheduled' then new.status in ('rescheduled','rejected','cancelled')
      when 'confirmed'   then new.status = 'confirmed'
                              or (new.status = 'cancelled' and old.scheduled_at > now())
                              or (new.status in ('completed','no_show') and old.scheduled_at <= now())
      else false
    end;
    if not ok then
      perform public.log_security_event('illegal_appointment_transition', jsonb_build_object('id', old.id, 'from', old.status, 'to', new.status, 'by', 'owner'));
      return null;
    end if;
    new.scheduled_at := old.scheduled_at;
    if new.status = 'rescheduled' then
      if new.proposed_at is null or new.proposed_at < now() + interval '1 hour' or new.proposed_at > now() + interval '60 days' then
        raise exception 'حدد وقتاً مقترحاً صحيحاً';
      end if;
    else
      new.proposed_at := old.proposed_at;
    end if;
  elsif me = old.client_id then
    if new.status = 'confirmed' and old.status = 'rescheduled' and old.proposed_at > now() then
      new.scheduled_at := old.proposed_at;
      new.proposed_at := null;
    elsif new.status = 'cancelled' and old.status in ('pending','rescheduled','confirmed') and old.scheduled_at > now() then
      new.scheduled_at := old.scheduled_at;
      new.proposed_at := old.proposed_at;
    else
      perform public.log_security_event('illegal_appointment_transition', jsonb_build_object('id', old.id, 'from', old.status, 'to', new.status, 'by', 'client'));
      return null;
    end if;
  else
    raise exception 'غير مسموح' using errcode = '42501';
  end if;
  return new;
end $$;

create or replace function public.sync_identity_status()
returns trigger language plpgsql security definer set search_path = public as $$
declare prefix text := auth.uid()::text || '/identity/';
begin
  if tg_op = 'UPDATE' and not public.is_privileged() then
    raise exception 'المراجعة من صلاحيات الإدارة فقط' using errcode = '42501';
  end if;
  if tg_op = 'INSERT' then
    new.created_at := now();
    new.nni := translate(public.canonical_text(new.nni), '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789');
    perform public.assert_active_user();
    perform public.assert_rate_limit('identity_verifications', 'user_id', 3, interval '1 day');
    if new.user_id is distinct from auth.uid() and not public.is_privileged() then
      raise exception 'غير مسموح' using errcode = '42501';
    end if;
    if not public.is_privileged() and (
      new.id_front_path not like prefix || '%' or new.selfie_path not like prefix || '%'
      or (new.id_back_path is not null and new.id_back_path not like prefix || '%')
      or concat(new.id_front_path, new.selfie_path, new.id_back_path) like '%..%'
    ) then
      perform public.log_security_event('forged_identity_path', to_jsonb(new));
      return null;
    end if;
    if exists (select 1 from public.identity_verifications where nni = new.nni and status = 'verified' and user_id <> new.user_id) then
      perform public.log_security_event('nni_reuse', jsonb_build_object('nni', new.nni));
      raise exception 'هذا الرقم الوطني موثّق في حساب آخر. تواصل مع الدعم.' using errcode = '23505';
    end if;
    new.status := 'pending';
    new.reviewer_note := null;
    new.reviewed_by := null;
    new.reviewed_at := null;
  else
    new.user_id := old.user_id;
    new.created_at := old.created_at;
    new.reviewed_by := auth.uid();
    new.reviewed_at := now();
  end if;
  perform private.system_on();
  update public.profiles set identity_status = new.status where id = new.user_id;
  perform private.system_off();
  return new;
end $$;

create or replace function public.mask_contact_info()
returns trigger language plpgsql security definer set search_path = public as $$
declare c public.conversations;
begin
  perform public.assert_active_user();
  perform public.assert_rate_limit('messages', 'sender_id', 30, interval '1 minute');
  new.sender_id := auth.uid();
  new.read_at := null;
  new.created_at := now();
  select * into c from public.conversations where id = new.conversation_id;
  if new.media_path is not null and (new.media_path not like c.id::text || '/' || auth.uid()::text || '/%' or new.media_path like '%..%') then
    perform public.log_security_event('forged_chat_media_path', to_jsonb(new));
    return null;
  end if;
  if new.body is not null then
    new.body := nullif(trim(public.canonical_text(new.body)), '');
    if new.body is not null and not exists (
      select 1 from public.appointments
      where property_id = c.property_id and client_id = c.client_id and status in ('confirmed','completed')
    ) then
      new.body := public.mask_contacts(new.body);
      -- رقم مقسّم على عدة رسائل قصيرة: إذا تجمّع من رسائل المرسل الأخيرة 5 أرقام أو أكثر تُخفى أرقام الرسالة الجديدة
      if public.is_digit_fragment(new.body) and (
        select coalesce(sum(length(regexp_replace(m.body, '[^0-9٠-٩۰-۹•]', '', 'g'))), 0)
        from (select body from public.messages
              where conversation_id = new.conversation_id and sender_id = new.sender_id
                and created_at > now() - interval '24 hours' and public.is_digit_fragment(body)
              order by created_at desc limit 8) m
      ) + length(regexp_replace(new.body, '[^0-9٠-٩۰-۹]', '', 'g')) >= 5 then
        new.body := regexp_replace(new.body, '[0-9٠-٩۰-۹]', '•', 'g');
        perform public.log_security_event('split_number_attempt', jsonb_build_object('conversation', new.conversation_id));
      end if;
    end if;
  end if;
  if new.body is null and new.media_path is null then
    raise exception 'رسالة فارغة';
  end if;
  return new;
end $$;
