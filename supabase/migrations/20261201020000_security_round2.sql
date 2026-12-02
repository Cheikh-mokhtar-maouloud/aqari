-- =====================================================================
-- عقاري — تقوية الأمان (الجولة الثانية من اختبار الاختراق)
-- كل قسم يذكر رقم الهجوم الذي يمنعه (انظر supabase/tests/attacks2.sql)
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0) علامة «تحديث داخلي موثوق» لا يمكن تزويرها حتى بـ SQL مباشر (B20b)
--    كانت تعتمد على متغير جلسة aqari.system يستطيع أي اتصال تغييره
-- ---------------------------------------------------------------------
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table private.system_tx (txid bigint primary key);
revoke all on private.system_tx from public, anon, authenticated;

create or replace function private.system_on() returns void language sql security definer set search_path = '' as $$
  insert into private.system_tx (txid) values (txid_current()) on conflict do nothing;
$$;
create or replace function private.system_off() returns void language sql security definer set search_path = '' as $$
  delete from private.system_tx where txid = txid_current();
$$;
revoke execute on all functions in schema private from public, anon, authenticated;

create or replace function public.is_system_update()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.system_tx where txid = txid_current());
$$;

-- ---------------------------------------------------------------------
-- 1) تنظيف النصوص: حذف الحروف غير المرئية وعكس الاتجاه والتطويل (B4, B5, B18)
-- ---------------------------------------------------------------------
create or replace function public.strip_invisible(t text)
returns text language sql immutable as $$
  select regexp_replace(t, '[­؜ـ᠎​-‏‪-‮⁠-⁩﻿︀-️⃣]', '', 'g');
$$;

-- نسخة موحّدة للكشف: حروف مخفية محذوفة + أرقام مزخرفة/عريضة تتحول لأرقام عادية
create or replace function public.canonical_text(t text)
returns text language sql immutable as $$
  select normalize(public.strip_invisible(coalesce(t, '')), NFKC);
$$;

-- ---------------------------------------------------------------------
-- 2) كشف وإخفاء أرقام الهواتف ووسائل التواصل (B2, B3, B4)
-- ---------------------------------------------------------------------
create or replace function public.mask_contacts(body text)
returns text language plpgsql immutable as $$
declare
  d   text := '[0-9٠-٩۰-۹]';
  sep text := '[^0-9٠-٩۰-۹]{0,3}';      -- حتى 3 حروف بين الأرقام: مسافات، «و»، شرطات...
  money text := '[[:space:]]*(أوقية|اوقية|أوقيه|اوقيه|mru|um|ألف|الف|مليون|ملايين)';
  r text := body;
  m text[];
  digits text;
begin
  if r is null then return null; end if;
  for m in
    select regexp_matches(r, '((?:\+|00)?' || d || '(?:' || sep || d || '){7,})(?!' || sep || d || ')(' || money || ')?', 'gi')
  loop
    digits := translate(regexp_replace(m[1], '[^0-9٠-٩۰-۹]', '', 'g'), '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789');
    digits := regexp_replace(digits, '^(00222|222)', '');
    -- يُستثنى فقط مبلغ مكتوب بمجموعات من 3 أرقام ومتبوع بالعملة (مثل 45 000 000 أوقية)
    if m[2] is not null and m[1] ~ '^[0-9٠-٩۰-۹]{1,3}([ .,][0-9٠-٩۰-۹]{3})+$' then
      continue;
    end if;
    r := replace(r, m[1], ' [رقم مخفي — يظهر بعد تأكيد الموعد] ');
  end loop;
  r := regexp_replace(r, '[[:alnum:]._%+\-]+@[[:alnum:].\-]+\.[[:alpha:]]{2,}', '[بريد مخفي]', 'g');
  r := regexp_replace(r, '((https?://)?(www\.)?)?(wa\.me|api\.whatsapp\.com|whatsapp\.com|chat\.whatsapp\.com|t\.me|telegram\.me|m\.me|facebook\.com|fb\.com|instagram\.com|snapchat\.com|tiktok\.com)[^[:space:]]*', '[رابط مخفي]', 'gi');
  r := regexp_replace(r, '(واتساب|واتس|whatsapp|watsap|wtsp|تلغرام|telegram|سناب|انستا)[[:space:]]*[:：]?[[:space:]]*[^[:space:]]*[0-9٠-٩۰-۹][^[:space:]]*', '[وسيلة تواصل مخفية]', 'gi');
  return r;
end $$;

create or replace function public.has_contact(t text)
returns boolean language sql immutable as $$
  select public.mask_contacts(public.canonical_text(t)) <> public.canonical_text(t);
$$;

revoke execute on function public.mask_contacts(text), public.has_contact(text) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) الملفات الشخصية: لا تُكشف إلا لمن له علاقة (B1)، أسماء نظيفة (B5)، صورة من التخزين فقط (B13)
-- ---------------------------------------------------------------------
create or replace function public.owner_active(uid uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select not coalesce((select is_blocked from public.profiles where id = uid), true);
$$;

create or replace function public.profile_is_visible(uid uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select uid = auth.uid()
      or public.is_admin()
      -- أصحاب الإعلانات المنشورة (الاسم والتقييم يظهران في الإعلان)
      or exists (select 1 from public.properties p where p.owner_id = uid and p.status = 'published')
      -- الطرف الآخر في محادثة أو موعد
      or exists (select 1 from public.conversations c where (c.client_id = auth.uid() and c.owner_id = uid) or (c.owner_id = auth.uid() and c.client_id = uid))
      or exists (select 1 from public.appointments a where (a.client_id = auth.uid() and a.owner_id = uid) or (a.owner_id = auth.uid() and a.client_id = uid));
$$;

drop policy "profiles readable by all" on public.profiles;
create policy "profiles visible to related users" on public.profiles for select using (public.profile_is_visible(id));

create or replace function public.guard_profile()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  -- حدود الكلمة محددة صراحة بالحروف العربية واللاتينية (لا تعتمد على إعدادات اللغة في الخادم)
  reserved text := '(^|[^a-z0-9\u0621-\u064A\u0671-\u06D3])(عقاري|aqari|admin|administrator|support|الإدارة|الادارة|الدعم|المدير)([^a-z0-9\u0621-\u064A\u0671-\u06D3]|$)';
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
  -- الكشف على نسخة بدون تشكيل ولا تطويل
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
  new.identity_status := old.identity_status;
  new.is_blocked := old.is_blocked;
  new.rating_avg := old.rating_avg;
  new.rating_count := old.rating_count;
  new.created_at := old.created_at;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 4) توثيق الهوية: تاريخ لا يُزوَّر (B6)، ورقم وطني واحد لحساب واحد (B7)
-- ---------------------------------------------------------------------
create unique index identity_one_verified_per_nni on public.identity_verifications (nni) where status = 'verified';

create or replace function public.sync_identity_status()
returns trigger language plpgsql security definer set search_path = public as $$
declare prefix text := auth.uid()::text || '/identity/';
begin
  if tg_op = 'UPDATE' and not public.is_privileged() then
    raise exception 'المراجعة من صلاحيات الإدارة فقط' using errcode = '42501';
  end if;
  if tg_op = 'INSERT' then
    new.created_at := now();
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
      raise exception 'مسار الملف غير صالح' using errcode = '42501';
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

-- ---------------------------------------------------------------------
-- 5) العقارات: لا أرقام هواتف في الإعلان (B2)، لا حروف مخفية (B18)،
--    الغلاف من صور الإعلان فقط (B9)، وإعلانات الموقوفين تختفي (B10)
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
      raise exception 'لا يمكن تغيير حالة الإعلان من % إلى %', old.status, new.status using errcode = '42501';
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
      raise exception 'صورة الغلاف يجب أن تكون من صور الإعلان' using errcode = '42501';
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

drop policy "read published or own" on public.properties;
create policy "read published (active owners) or own" on public.properties for select
  using ((status = 'published' and public.owner_active(owner_id)) or owner_id = auth.uid() or public.is_admin());

create or replace function public.property_visible(pid uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.properties
    where id = pid and ((status = 'published' and public.owner_active(owner_id)) or owner_id = auth.uid() or public.is_admin())
  );
$$;

-- ---------------------------------------------------------------------
-- 6) المشاهدات: مستخدم مسجّل، مرة واحدة في اليوم لكل إعلان (B19)
-- ---------------------------------------------------------------------
create table private.property_views (
  property_id uuid not null references public.properties(id) on delete cascade,
  viewer_id uuid not null,
  day date not null default current_date,
  primary key (property_id, viewer_id, day)
);

create or replace function public.increment_views(pid uuid)
returns void language plpgsql security definer set search_path = public as $$
declare inserted int;
begin
  if auth.uid() is null then return; end if;
  insert into private.property_views (property_id, viewer_id) values (pid, auth.uid()) on conflict do nothing;
  get diagnostics inserted = row_count;
  if inserted = 0 then return; end if;
  perform private.system_on();
  update public.properties set views_count = views_count + 1
   where id = pid and status = 'published' and owner_id <> auth.uid();
  perform private.system_off();
end $$;
revoke execute on function public.increment_views(uuid) from public, anon;
grant execute on function public.increment_views(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 7) التمييز المدفوع ينتهي تلقائياً (B16)
-- ---------------------------------------------------------------------
create or replace function public.expire_featured()
returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  perform private.system_on();
  update public.properties set is_featured = false
   where is_featured and featured_until is not null and featured_until < now();
  get diagnostics n = row_count;
  perform private.system_off();
  return n;
end $$;
revoke execute on function public.expire_featured() from public, anon, authenticated;

-- جدولة كل ساعة إذا كانت إضافة pg_cron مفعّلة (Database → Extensions → pg_cron)
do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('expire-featured', '5 * * * *', 'select public.expire_featured()');
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 8) الصور: علامة النظام الجديدة
-- ---------------------------------------------------------------------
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
    raise exception 'مسار الملف غير صالح' using errcode = '42501';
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

-- ---------------------------------------------------------------------
-- 9) وثائق الملكية: رقم موحّد (حتى بالأرقام العربية) وإلزامي، وحد أقصى 10 وثائق (B8, B15)
-- ---------------------------------------------------------------------
create or replace function public.norm_title_number(t text)
returns text language sql immutable as $$
  select nullif(upper(regexp_replace(
           translate(public.canonical_text(t), '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789'),
           '[^0-9A-Za-z]', '', 'g')), '');
$$;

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
    raise exception 'مسار الملف غير صالح' using errcode = '42501';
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

create or replace function public.detect_duplicate_title()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  my_owner uuid;
  norm text := public.norm_title_number(new.title_number);
  others uuid[];
begin
  if norm is null then return new; end if;
  select owner_id into my_owner from public.properties where id = new.property_id;

  select array_agg(distinct d.property_id) into others
  from public.property_documents d join public.properties p on p.id = d.property_id
  where public.norm_title_number(d.title_number) = norm
    and d.property_id <> new.property_id and p.owner_id <> my_owner and p.status <> 'archived';

  if others is not null then
    perform private.system_on();
    update public.properties set duplicate_flag = true,
           status = case when status = 'published' then 'pending_review' else status end
     where id = new.property_id;
    update public.properties p set duplicate_flag = true,
           status = case when p.status = 'published' and not exists (
                      select 1 from public.property_documents d
                      where d.property_id = p.id and d.status = 'approved' and public.norm_title_number(d.title_number) = norm)
                    then 'pending_review' else p.status end
     where p.id = any(others);
    perform private.system_off();
    insert into public.security_events (user_id, kind, details)
      values (auth.uid(), 'duplicate_title_number', jsonb_build_object('title_number', norm, 'property', new.property_id, 'others', others));
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 10) المواعيد: لا إلغاء بعد فوات الوقت (B14)، وإخفاء الأرقام في الملاحظة (B3)
-- ---------------------------------------------------------------------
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
      raise exception 'لا يمكن تغيير الموعد من % إلى %', old.status, new.status using errcode = '42501';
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
      raise exception 'لا يمكن تغيير الموعد من % إلى %', old.status, new.status using errcode = '42501';
    end if;
  else
    raise exception 'غير مسموح' using errcode = '42501';
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 11) المحادثات والرسائل (B4) + صور المحادثة في مجلد المرسل (B11)
-- ---------------------------------------------------------------------
create or replace function public.guard_conversation()
returns trigger language plpgsql security definer set search_path = public as $$
declare prop public.properties;
begin
  perform public.assert_active_user();
  perform public.assert_rate_limit('conversations', 'client_id', 30, interval '1 day');
  select * into prop from public.properties where id = new.property_id;
  if prop.id is null or prop.status <> 'published' or not public.owner_active(prop.owner_id) then
    raise exception 'هذا العقار غير متاح';
  end if;
  if prop.owner_id = auth.uid() then raise exception 'هذا عقارك'; end if;
  new.client_id := auth.uid();
  new.owner_id := prop.owner_id;
  new.last_message := null;
  new.last_message_at := null;
  new.created_at := now();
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
    raise exception 'مسار الملف غير صالح' using errcode = '42501';
  end if;
  if new.body is not null then
    new.body := nullif(trim(public.canonical_text(new.body)), '');
    if not exists (
      select 1 from public.appointments
      where property_id = c.property_id and client_id = c.client_id and status in ('confirmed','completed')
    ) then
      new.body := public.mask_contacts(new.body);
    end if;
  end if;
  if new.body is null and new.media_path is null then
    raise exception 'رسالة فارغة';
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 12) التقييمات: إخفاء الأرقام في التعليق + علامة النظام الجديدة
-- ---------------------------------------------------------------------
create or replace function public.guard_review()
returns trigger language plpgsql security definer set search_path = public as $$
declare a public.appointments;
begin
  perform public.assert_active_user();
  select * into a from public.appointments where id = new.appointment_id;
  if a.id is null or a.status not in ('completed','no_show') then raise exception 'التقييم بعد الزيارة فقط'; end if;
  new.reviewer_id := auth.uid();
  if auth.uid() = a.client_id then new.reviewee_id := a.owner_id;
  elsif auth.uid() = a.owner_id then new.reviewee_id := a.client_id;
  else raise exception 'غير مسموح' using errcode = '42501'; end if;
  new.comment := nullif(trim(public.mask_contacts(public.canonical_text(new.comment))), '');
  new.created_at := now();
  return new;
end $$;

create or replace function public.update_rating()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform private.system_on();
  update public.profiles p set
    rating_avg = (select avg(rating) from public.reviews where reviewee_id = new.reviewee_id),
    rating_count = (select count(*) from public.reviews where reviewee_id = new.reviewee_id)
  where p.id = new.reviewee_id;
  perform private.system_off();
  return new;
end $$;

-- المفضلة: تاريخ لا يُزوَّر
create or replace function public.guard_favorite()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform public.assert_active_user();
  new.user_id := auth.uid();
  new.created_at := now();
  return new;
end $$;
create trigger guard_favorite before insert on public.favorites
  for each row execute function public.guard_favorite();

-- ---------------------------------------------------------------------
-- 13) التخزين: لا مسارات ../ (B12)، وحصة يومية لكل مستخدم (B11)
-- ---------------------------------------------------------------------
create or replace function public.storage_quota_ok(bucket text, folder text, max_per_day int)
returns boolean language sql stable security definer set search_path = '' as $$
  select (select count(*) from storage.objects o
          where o.bucket_id = bucket and o.name like folder || '/%' and o.created_at > now() - interval '1 day') < max_per_day;
$$;

create or replace function public.safe_object_name(name text)
returns boolean language sql immutable as $$
  select name !~ '(\.\./|/\.\.|^/|\\|//|[[:cntrl:]])' and length(name) < 300;
$$;

drop policy "media upload own folder" on storage.objects;
create policy "media upload own folder" on storage.objects for insert with check (
  bucket_id = 'property-media'
  and public.safe_object_name(name)
  and (storage.foldername(name))[1] = auth.uid()::text
  and public.owner_active(auth.uid())
  and public.storage_quota_ok('property-media', auth.uid()::text, 150)
);

drop policy "docs upload own folder" on storage.objects;
create policy "docs upload own folder" on storage.objects for insert with check (
  bucket_id = 'private-docs'
  and public.safe_object_name(name)
  and (storage.foldername(name))[1] = auth.uid()::text
  and public.owner_active(auth.uid())
  and public.storage_quota_ok('private-docs', auth.uid()::text, 40)
);

-- صور المحادثة: chat-media/<conversation_id>/<user_id>/<file>
drop policy "chat upload participant" on storage.objects;
create policy "chat upload participant" on storage.objects for insert with check (
  bucket_id = 'chat-media'
  and public.safe_object_name(name)
  and public.is_conversation_participant(((storage.foldername(name))[1])::uuid)
  and (storage.foldername(name))[2] = auth.uid()::text
  and public.owner_active(auth.uid())
  and public.storage_quota_ok('chat-media', (storage.foldername(name))[1] || '/' || auth.uid()::text, 60)
);

revoke execute on function public.storage_quota_ok(text, text, int) from public, anon;
