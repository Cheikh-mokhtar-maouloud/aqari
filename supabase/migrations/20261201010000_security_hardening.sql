-- =====================================================================
-- عقاري — تقوية الأمان (بعد اختبار الاختراق)
-- كل قسم يذكر رقم الهجوم الذي يمنعه (انظر supabase/tests/attacks.sql)
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0) أدوات مشتركة
-- ---------------------------------------------------------------------
-- خادم موثوق (محرر SQL أو مفتاح service_role) — وليس طلبات المستخدمين عبر الـAPI (anon / authenticated)
create or replace function public.is_trusted_backend()
returns boolean language sql stable as $$
  select current_setting('role') in ('none', 'postgres', 'service_role', 'supabase_admin');
$$;

create or replace function public.is_privileged()
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_trusted_backend() or public.is_admin();
$$;

create table public.security_events (
  id bigserial primary key,
  user_id uuid,
  kind text not null,
  details jsonb,
  created_at timestamptz not null default now()
);
alter table public.security_events enable row level security;
create policy "admin reads security events" on public.security_events for select using (public.is_admin());

create or replace function public.log_security_event(kind text, details jsonb)
returns void language sql security definer set search_path = public as $$
  insert into public.security_events (user_id, kind, details) values (auth.uid(), kind, details);
$$;
revoke execute on function public.log_security_event(text, jsonb) from public, anon, authenticated;

-- المستخدم الموقوف لا يستطيع أي عملية كتابة (A10)
create or replace function public.assert_active_user()
returns void language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is not null and exists (select 1 from public.profiles where id = auth.uid() and is_blocked) then
    raise exception 'حسابك موقوف. تواصل مع الدعم.' using errcode = '42501';
  end if;
end $$;

-- حد أقصى لعدد العمليات في فترة زمنية (حماية من الإغراق والرسائل المزعجة)
create or replace function public.assert_rate_limit(tbl text, user_col text, max_count int, per interval)
returns void language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if auth.uid() is null or public.is_privileged() then return; end if;
  execute format('select count(*) from public.%I where %I = $1 and created_at > now() - $2', tbl, user_col)
    into n using auth.uid(), per;
  if n >= max_count then
    raise exception 'عدد كبير من المحاولات، حاول لاحقاً' using errcode = '54000';
  end if;
end $$;
revoke execute on function public.assert_rate_limit(text, text, int, interval) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 1) حدود منطقية لكل الحقول (A11)
-- ---------------------------------------------------------------------
alter table public.properties
  add column published_at timestamptz,
  add constraint chk_title_len check (char_length(title) between 3 and 150),
  add constraint chk_desc_len check (char_length(description) <= 5000),
  add constraint chk_text_len check (char_length(city) <= 60 and char_length(coalesce(district,'')) <= 60
                                     and char_length(neighborhood) <= 100 and char_length(coalesce(landmark,'')) <= 150),
  add constraint chk_price check (price <= 1e12 and coalesce(deposit, 0) between 0 and 1e12),
  add constraint chk_coords check (latitude between -90 and 90 and longitude between -180 and 180),
  add constraint chk_areas check (coalesce(land_area, 0) between 0 and 1e7 and coalesce(built_area, 0) between 0 and 1e7),
  add constraint chk_counts check (coalesce(bedrooms,0) between 0 and 100 and coalesce(bathrooms,0) between 0 and 100
                                   and coalesce(living_rooms,0) between 0 and 100 and coalesce(floors,0) between 0 and 50),
  add constraint chk_street check (coalesce(street_width, 0) between 0 and 200),
  add constraint chk_rent_period check (listing_type = 'sale' or rent_period is not null or status = 'draft'),
  add constraint chk_cover_path check (cover_path is null or cover_path like owner_id::text || '/' || id::text || '/%');

update public.properties set published_at = created_at where status in ('published','sold','rented');

alter table public.profiles
  add constraint chk_name_len check (char_length(coalesce(full_name,'')) <= 80 and char_length(coalesce(agency_name,'')) <= 100);
alter table public.messages add constraint chk_body_len check (char_length(coalesce(body,'')) <= 4000);
alter table public.appointments add constraint chk_note_len check (char_length(coalesce(note,'')) <= 500);
alter table public.reviews add constraint chk_comment_len check (char_length(coalesce(comment,'')) <= 1000);
alter table public.property_documents
  add constraint chk_doc_text check (char_length(coalesce(title_number,'')) <= 50 and char_length(coalesce(reviewer_note,'')) <= 500);
alter table public.identity_verifications add constraint chk_id_note check (char_length(coalesce(reviewer_note,'')) <= 500);

-- ---------------------------------------------------------------------
-- 2) رموز الإشعارات في جدول خاص (A8)
-- ---------------------------------------------------------------------
create table public.push_tokens (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  token text not null check (char_length(token) <= 255),
  updated_at timestamptz not null default now()
);
insert into public.push_tokens (user_id, token)
  select id, expo_push_token from public.profiles where expo_push_token is not null;
alter table public.profiles drop column expo_push_token;
alter table public.push_tokens enable row level security;
create policy "own push token" on public.push_tokens for all
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ---------------------------------------------------------------------
-- 3) الملف الشخصي: منع انتحال اسم التطبيق (A15)
-- ---------------------------------------------------------------------
create or replace function public.guard_profile()
returns trigger language plpgsql security definer set search_path = public as $$
declare reserved text := '(^|[[:space:][:punct:]])(عقاري|aqari|admin|administrator|support|الإدارة|الادارة|الدعم|المدير)([[:space:][:punct:]]|$)';
begin
  if public.is_privileged() or public.is_system_update() then
    return new;
  end if;
  if new.role = 'admin' and old.role <> 'admin' then
    raise exception 'غير مسموح' using errcode = '42501';
  end if;
  if lower(coalesce(new.full_name,'')) ~ reserved or lower(coalesce(new.agency_name,'')) ~ reserved then
    raise exception 'هذا الاسم غير مسموح' using errcode = '22023';
  end if;
  new.identity_status := old.identity_status;
  new.is_blocked := old.is_blocked;
  new.rating_avg := old.rating_avg;
  new.rating_count := old.rating_count;
  new.created_at := old.created_at;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 4) توثيق الهوية: الملفات يجب أن تكون للمستخدم نفسه (A9, A16)
-- ---------------------------------------------------------------------
create or replace function public.sync_identity_status()
returns trigger language plpgsql security definer set search_path = public as $$
declare prefix text := auth.uid()::text || '/identity/';
begin
  if tg_op = 'UPDATE' and not public.is_privileged() then
    raise exception 'المراجعة من صلاحيات الإدارة فقط' using errcode = '42501';
  end if;
  if tg_op = 'INSERT' then
    perform public.assert_active_user();
    perform public.assert_rate_limit('identity_verifications', 'user_id', 3, interval '1 day');
    if new.user_id is distinct from auth.uid() and not public.is_privileged() then
      raise exception 'غير مسموح' using errcode = '42501';
    end if;
    if not public.is_privileged() and (
      new.id_front_path not like prefix || '%' or new.selfie_path not like prefix || '%'
      or (new.id_back_path is not null and new.id_back_path not like prefix || '%')
      or new.id_front_path like '%..%' or new.selfie_path like '%..%'
    ) then
      perform public.log_security_event('forged_identity_path', to_jsonb(new));
      raise exception 'مسار الملف غير صالح' using errcode = '42501';
    end if;
    new.status := 'pending';
    new.reviewer_note := null;
    new.reviewed_by := null;
    new.reviewed_at := null;
  else
    new.user_id := old.user_id;
    new.reviewed_by := auth.uid();
    new.reviewed_at := now();
  end if;
  perform set_config('aqari.system', 'on', true);
  update public.profiles set identity_status = new.status where id = new.user_id;
  perform set_config('aqari.system', '', true);
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 5) العقارات: آلة حالات صارمة، ومراجعة أي تعديل على إعلان منشور (A3, A4, A12)
-- ---------------------------------------------------------------------
create or replace function public.guard_property()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  p public.profiles;
  -- الحقول التي يمكن تعديلها في إعلان منشور بدون إعادة المراجعة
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
    new.created_at := now();
    if new.status not in ('draft','pending_review') then new.status := 'draft'; end if;
  else
    -- حقول لا يغيرها إلا المدير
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

    -- الانتقالات المسموحة للمعلن
    allowed := case old.status
      when 'draft'          then new.status in ('draft','pending_review','archived')
      when 'pending_review' then new.status in ('draft','pending_review','archived')
      when 'rejected'       then new.status in ('rejected','draft','pending_review','archived')
      when 'published'      then new.status in ('published','pending_review','sold','rented','archived')
      when 'archived'       then new.status in ('archived','draft','pending_review')
      else new.status = old.status  -- sold / rented: مقفل نهائياً
    end;
    if not allowed then
      perform public.log_security_event('illegal_property_transition', jsonb_build_object('id', old.id, 'from', old.status, 'to', new.status));
      raise exception 'لا يمكن تغيير حالة الإعلان من % إلى %', old.status, new.status using errcode = '42501';
    end if;

    -- الصفقة المغلقة لا تُعدّل (A12)
    if new.status in ('sold','rented') and old.status not in ('sold','rented') then
      new.closed_at := now();
      new.closed_via := coalesce(new.closed_via, 'unknown');
    else
      new.closed_at := old.closed_at;
      new.closed_via := old.closed_via;
    end if;

    -- المعلن المحظور من التعديل بعد البيع: كل الحقول مقفلة
    if old.status in ('sold','rented') and to_jsonb(new) - 'updated_at' <> to_jsonb(old) - 'updated_at' then
      raise exception 'لا يمكن تعديل إعلان تم بيعه أو كراؤه' using errcode = '42501';
    end if;

    -- أي تعديل في المحتوى لإعلان منشور يعيده للمراجعة (A4)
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

-- الحذف مسموح فقط لإعلان لم يُنشر أبداً (A3)
drop policy "delete own draft" on public.properties;
create policy "delete never-published draft" on public.properties for delete
  using ((owner_id = auth.uid() and status in ('draft','rejected') and published_at is null) or public.is_admin());

-- المالك لا يضخّم مشاهدات إعلانه (A17)
create or replace function public.increment_views(pid uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform set_config('aqari.system', 'on', true);
  update public.properties set views_count = views_count + 1
   where id = pid and status = 'published' and owner_id is distinct from auth.uid();
  perform set_config('aqari.system', '', true);
end $$;

-- ---------------------------------------------------------------------
-- 6) الصور والفيديو: المسار يجب أن يكون داخل مجلد العقار، وأي إضافة لإعلان منشور تعيده للمراجعة (A5)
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
  end if;
  if prop.status = 'published' and (tg_op = 'INSERT' or new.path is distinct from old.path or new.kind is distinct from old.kind) then
    perform set_config('aqari.system', 'on', true);
    update public.properties set status = 'pending_review', updated_at = now() where id = prop.id;
    perform set_config('aqari.system', '', true);
  end if;
  return new;
end $$;

create trigger guard_property_media before insert or update on public.property_media
  for each row execute function public.guard_property_media();

create or replace function public.guard_media_count()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from public.property_media where property_id = new.property_id) > 25 then
    raise exception 'عدد الصور والفيديوهات كبير جداً' using errcode = '54000';
  end if;
  return new;
end $$;
create trigger guard_media_count after insert on public.property_media
  for each row execute function public.guard_media_count();

-- ---------------------------------------------------------------------
-- 7) وثائق الملكية: مسار خاص بالمالك، وكشف التكرار بدون إسقاط الإعلانات الموثّقة (A6)
-- ---------------------------------------------------------------------
create or replace function public.guard_property_document()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.is_privileged() then return new; end if;
  perform public.assert_active_user();
  if new.path not like auth.uid()::text || '/properties/%' or new.path like '%..%' then
    perform public.log_security_event('forged_document_path', to_jsonb(new));
    raise exception 'مسار الملف غير صالح' using errcode = '42501';
  end if;
  new.status := 'pending';
  new.reviewer_note := null;
  new.title_number := nullif(upper(regexp_replace(coalesce(new.title_number, ''), '[^0-9A-Za-z]', '', 'g')), '');
  return new;
end $$;

create trigger guard_property_document before insert on public.property_documents
  for each row execute function public.guard_property_document();

create or replace function public.detect_duplicate_title()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  my_owner uuid;
  norm text := upper(regexp_replace(coalesce(new.title_number, ''), '[^0-9A-Za-z]', '', 'g'));
  others uuid[];
begin
  if norm = '' then return new; end if;
  select owner_id into my_owner from public.properties where id = new.property_id;

  select array_agg(distinct d.property_id) into others
  from public.property_documents d join public.properties p on p.id = d.property_id
  where upper(regexp_replace(coalesce(d.title_number, ''), '[^0-9A-Za-z]', '', 'g')) = norm
    and d.property_id <> new.property_id and p.owner_id <> my_owner and p.status <> 'archived';

  if others is not null then
    perform set_config('aqari.system', 'on', true);
    -- الإعلان الجديد يُسحب للمراجعة
    update public.properties set duplicate_flag = true,
           status = case when status = 'published' then 'pending_review' else status end
     where id = new.property_id;
    -- الإعلانات القديمة: تُعلَّم فقط، ولا تُسحب إذا كانت وثيقتها مقبولة من الإدارة
    update public.properties p set duplicate_flag = true,
           status = case when p.status = 'published' and not exists (
                      select 1 from public.property_documents d
                      where d.property_id = p.id and d.status = 'approved'
                        and upper(regexp_replace(coalesce(d.title_number,''), '[^0-9A-Za-z]', '', 'g')) = norm)
                    then 'pending_review' else p.status end
     where p.id = any(others);
    perform set_config('aqari.system', '', true);
    insert into public.security_events (user_id, kind, details)
      values (auth.uid(), 'duplicate_title_number', jsonb_build_object('title_number', norm, 'property', new.property_id, 'others', others));
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 8) المواعيد: آلة حالات صارمة (A2)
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
    if prop.id is null or prop.status <> 'published' then raise exception 'هذا العقار غير متاح'; end if;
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
      when 'confirmed'   then new.status in ('confirmed','cancelled')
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
    elsif new.status = 'cancelled' and old.status in ('pending','rescheduled','confirmed') then
      new.scheduled_at := old.scheduled_at;
      new.proposed_at := old.proposed_at;
    else
      raise exception 'لا يمكن تغيير الموعد من % إلى %', old.status, new.status using errcode = '42501';
    end if;
  else
    raise exception 'غير مسموح' using errcode = '42501';
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 9) المحادثات والرسائل (A1, A10, A19, A20)
-- ---------------------------------------------------------------------
create or replace function public.guard_conversation()
returns trigger language plpgsql security definer set search_path = public as $$
declare prop public.properties;
begin
  perform public.assert_active_user();
  perform public.assert_rate_limit('conversations', 'client_id', 30, interval '1 day');
  select * into prop from public.properties where id = new.property_id;
  if prop.id is null or prop.status <> 'published' then raise exception 'هذا العقار غير متاح'; end if;
  if prop.owner_id = auth.uid() then raise exception 'هذا عقارك'; end if;
  new.client_id := auth.uid();
  new.owner_id := prop.owner_id;
  new.last_message := null;
  new.last_message_at := null;
  new.created_at := now();
  return new;
end $$;

-- إخفاء وسائل التواصل خارج التطبيق قبل تأكيد الموعد
create or replace function public.mask_contacts(body text)
returns text language plpgsql immutable as $$
declare
  d text := '[0-9٠-٩۰-۹]';
  sep text := '[[:space:]\-\.\/_,()]{0,3}';
  money text := '[[:space:]]*(أوقية|اوقية|أوقيه|اوقيه|mru|um|ألف|الف|مليون|ملايين)';
  r text := body;
begin
  -- 8 أرقام أو أكثر (مع فواصل)، إلا إذا كانت مبلغاً متبوعاً بالعملة
  r := regexp_replace(r,
        '(\+|00)?' || '(' || d || sep || '){7,}' || d || '(?!' || sep || d || ')(?!' || money || ')',
        ' [رقم مخفي — يظهر بعد تأكيد الموعد] ', 'gi');
  r := regexp_replace(r, '[[:alnum:]._%+\-]+@[[:alnum:].\-]+\.[[:alpha:]]{2,}', '[بريد مخفي]', 'g');
  r := regexp_replace(r, '((https?://)?(www\.)?)?(wa\.me|api\.whatsapp\.com|whatsapp\.com|chat\.whatsapp\.com|t\.me|telegram\.me|m\.me|facebook\.com|fb\.com|instagram\.com|snapchat\.com|tiktok\.com)[^[:space:]]*', '[رابط مخفي]', 'gi');
  r := regexp_replace(r, '(واتساب|واتس|whatsapp|watsap|wtsp|تلغرام|telegram|سناب|انستا)[[:space:]]*[:：]?[[:space:]]*[^[:space:]]*[0-9٠-٩۰-۹][^[:space:]]*', '[وسيلة تواصل مخفية]', 'gi');
  return r;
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
  if new.media_path is not null and (new.media_path not like c.id::text || '/%' or new.media_path like '%..%') then
    perform public.log_security_event('forged_chat_media_path', to_jsonb(new));
    raise exception 'مسار الملف غير صالح' using errcode = '42501';
  end if;
  if new.body is not null and not exists (
    select 1 from public.appointments
    where property_id = c.property_id and client_id = c.client_id and status in ('confirmed','completed')
  ) then
    new.body := public.mask_contacts(new.body);
  end if;
  return new;
end $$;

-- المستلم يستطيع فقط تعليم الرسالة كمقروءة، ولا يغيّر أي شيء آخر (A1)
create or replace function public.guard_message_update()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.is_privileged() then return new; end if;
  if (to_jsonb(new) - 'read_at') <> (to_jsonb(old) - 'read_at') then
    perform public.log_security_event('message_tamper_attempt', jsonb_build_object('id', old.id));
    raise exception 'لا يمكن تعديل الرسائل' using errcode = '42501';
  end if;
  if old.read_at is not null then new.read_at := old.read_at; end if;
  return new;
end $$;

create trigger guard_message_update before update on public.messages
  for each row execute function public.guard_message_update();

-- ---------------------------------------------------------------------
-- 10) التقييمات والمتابعات والمفضلة: منع الموقوفين وتثبيت الحقول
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
  new.created_at := now();
  return new;
end $$;

create or replace function public.guard_followup()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not public.is_privileged() then
    new.id := old.id;
    new.property_id := old.property_id;
    new.client_id := old.client_id;
    new.created_at := old.created_at;
  end if;
  new.answered_at := now();
  return new;
end $$;

-- تحديث متوسط التقييم (كان حارس الملف الشخصي يلغيه)
create or replace function public.update_rating()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform set_config('aqari.system', 'on', true);
  update public.profiles p set
    rating_avg = (select avg(rating) from public.reviews where reviewee_id = new.reviewee_id),
    rating_count = (select count(*) from public.reviews where reviewee_id = new.reviewee_id)
  where p.id = new.reviewee_id;
  perform set_config('aqari.system', '', true);
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 11) التخزين: لا تصفح لملفات الآخرين، وقيود على النوع والحجم (A7, A21)
-- ---------------------------------------------------------------------
-- الملفات العامة تُعرض عبر الرابط العام بدون الحاجة لسياسة قراءة؛ سياسة القراءة كانت تسمح بتصفح كل الملفات
drop policy "media public read" on storage.objects;
create policy "media list own" on storage.objects for select
  using (bucket_id = 'property-media' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));

update storage.buckets set
  file_size_limit = 104857600, -- 100MB للفيديو
  allowed_mime_types = array['image/jpeg','image/png','image/webp','image/heic','image/heif','video/mp4','video/quicktime','video/3gpp']
where id = 'property-media';
update storage.buckets set
  file_size_limit = 10485760,
  allowed_mime_types = array['image/jpeg','image/png','image/webp','image/heic','image/heif','application/pdf']
where id = 'private-docs';
update storage.buckets set
  file_size_limit = 10485760,
  allowed_mime_types = array['image/jpeg','image/png','image/webp','image/heic','image/heif']
where id = 'chat-media';

-- ---------------------------------------------------------------------
-- 12) تقليل الدوال المكشوفة للعامة
-- ---------------------------------------------------------------------
revoke execute on function public.get_contact_phone(uuid) from public, anon;
grant execute on function public.get_contact_phone(uuid) to authenticated;
revoke execute on function public.assert_active_user() from public, anon, authenticated;
revoke execute on function public.mask_contacts(text) from public, anon, authenticated;
