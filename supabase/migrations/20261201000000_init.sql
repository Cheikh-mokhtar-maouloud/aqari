-- =====================================================================
-- عقاري — قاعدة البيانات الأساسية (Supabase / PostgreSQL)
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) الملفات الشخصية والأدوار
-- ---------------------------------------------------------------------
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  role text not null default 'client' check (role in ('client','owner','agent','admin')),
  avatar_url text,
  agency_name text,
  identity_status text not null default 'none' check (identity_status in ('none','pending','verified','rejected')),
  terms_accepted_at timestamptz,
  terms_version text,
  is_blocked boolean not null default false,
  rating_avg numeric(3,2),
  rating_count int not null default 0,
  expo_push_token text,
  created_at timestamptz not null default now()
);

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin');
$$;

-- إنشاء ملف شخصي تلقائياً عند التسجيل
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id) values (new.id) on conflict do nothing;
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- المستخدم العادي لا يستطيع أن يجعل نفسه مديراً أو يوثّق نفسه بنفسه
create or replace function public.guard_profile()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if public.is_admin() or auth.uid() is null then
    return new;
  end if;
  if new.role = 'admin' and old.role <> 'admin' then
    raise exception 'غير مسموح';
  end if;
  new.identity_status := old.identity_status;
  new.is_blocked := old.is_blocked;
  new.rating_avg := old.rating_avg;
  new.rating_count := old.rating_count;
  return new;
end $$;

create trigger guard_profile before update on public.profiles
  for each row execute function public.guard_profile();

alter table public.profiles enable row level security;
create policy "profiles readable by all" on public.profiles for select using (true);
create policy "update own profile" on public.profiles for update using (id = auth.uid() or public.is_admin());

-- تُعرض بيانات الاتصال الخاصة فقط عبر الدالة get_contact_phone (رقم الهاتف موجود في auth.users ولا يظهر هنا)

-- ---------------------------------------------------------------------
-- 2) توثيق الهوية (بطاقة التعريف + سيلفي)
-- ---------------------------------------------------------------------
create table public.identity_verifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  nni text not null check (nni ~ '^\d{10}$'),
  id_front_path text not null,
  id_back_path text,
  selfie_path text not null,
  status text not null default 'pending' check (status in ('pending','verified','rejected')),
  reviewer_note text,
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);
create index on public.identity_verifications (status, created_at);
create index on public.identity_verifications (nni);

create or replace function public.sync_identity_status()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and not public.is_admin() then
    raise exception 'المراجعة من صلاحيات الإدارة فقط';
  end if;
  if tg_op = 'INSERT' then
    new.status := 'pending';
  else
    new.reviewed_by := auth.uid();
    new.reviewed_at := now();
  end if;
  update public.profiles set identity_status = new.status where id = new.user_id;
  return new;
end $$;

create trigger sync_identity_status before insert or update on public.identity_verifications
  for each row execute function public.sync_identity_status();

alter table public.identity_verifications enable row level security;
create policy "submit own identity" on public.identity_verifications for insert with check (user_id = auth.uid());
create policy "read own identity" on public.identity_verifications for select using (user_id = auth.uid() or public.is_admin());
create policy "admin reviews identity" on public.identity_verifications for update using (public.is_admin());

-- ---------------------------------------------------------------------
-- 3) العقارات
-- ---------------------------------------------------------------------
create table public.properties (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  description text not null,
  property_type text not null check (property_type in ('house','apartment','villa','land','shop')),
  listing_type text not null check (listing_type in ('sale','rent')),
  rent_period text check (rent_period in ('monthly','daily')),
  price numeric(14,2) not null check (price > 0),
  negotiable boolean not null default false,
  deposit numeric(14,2),
  city text not null,
  district text,
  neighborhood text not null,
  landmark text,
  latitude double precision not null,
  longitude double precision not null,
  land_area numeric(10,2),
  built_area numeric(10,2),
  bedrooms int,
  bathrooms int,
  living_rooms int,
  floors int,
  has_kitchen boolean,
  has_yard boolean,
  has_garage boolean,
  has_water boolean,
  has_electricity boolean,
  furnished boolean,
  condition text check (condition in ('new','good','needs_renovation')),
  land_document_type text check (land_document_type in ('titre_foncier','permis_occuper','other')),
  is_corner boolean,
  street_width numeric(6,2),
  land_use text check (land_use in ('residential','commercial','agricultural')),
  is_owner_listing boolean not null default true, -- false = يعرضه وكيل/سمسار نيابة عن المالك
  status text not null default 'draft'
    check (status in ('draft','pending_review','published','rejected','sold','rented','archived')),
  verification_level smallint not null default 0 check (verification_level between 0 and 3),
  is_featured boolean not null default false,
  featured_until timestamptz,
  rejection_reason text,
  duplicate_flag boolean not null default false,
  views_count int not null default 0,
  closed_via text check (closed_via in ('app','outside','unknown')),
  closed_at timestamptz,
  cover_path text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index on public.properties (status, listing_type, property_type, city);
create index on public.properties (owner_id);
create index on public.properties (price);
create index on public.properties (latitude, longitude);

-- تحديثات داخلية موثوقة (عدّاد المشاهدات، كشف التكرار) تتجاوز قيود الحماية
create or replace function public.is_system_update()
returns boolean language sql stable as $$
  select coalesce(current_setting('aqari.system', true), '') = 'on';
$$;

create or replace function public.guard_property()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  p public.profiles;
begin
  if public.is_system_update() then return new; end if;
  new.updated_at := now();
  if public.is_admin() then
    if new.status = 'published' and new.verification_level = 0 then
      if exists (select 1 from public.profiles where id = new.owner_id and identity_status = 'verified') then
        new.verification_level := 1;
      end if;
    end if;
    return new;
  end if;

  select * into p from public.profiles where id = auth.uid();
  if p.is_blocked then raise exception 'حسابك موقوف'; end if;

  if tg_op = 'INSERT' then
    if p.role not in ('owner','agent') then raise exception 'يجب أن يكون حسابك مالكاً أو وكيلاً لإضافة عقار'; end if;
    new.owner_id := auth.uid();
    new.verification_level := 0;
    new.is_featured := false;
    new.featured_until := null;
    new.rejection_reason := null;
    new.duplicate_flag := false;
    new.views_count := 0;
    if new.status not in ('draft','pending_review') then new.status := 'draft'; end if;
  else
    -- حقول لا يغيرها إلا المدير
    new.owner_id := old.owner_id;
    new.verification_level := old.verification_level;
    new.is_featured := old.is_featured;
    new.featured_until := old.featured_until;
    new.rejection_reason := old.rejection_reason;
    new.duplicate_flag := old.duplicate_flag;
    new.views_count := old.views_count;

    if new.status in ('published','rejected') and new.status is distinct from old.status then
      raise exception 'النشر يتم بعد مراجعة الإدارة';
    end if;

    -- تعديل المحتوى الأساسي لإعلان منشور يعيده للمراجعة
    if old.status = 'published' and new.status = 'published' and (
      new.title is distinct from old.title or new.description is distinct from old.description or
      new.property_type is distinct from old.property_type or new.listing_type is distinct from old.listing_type or
      new.latitude is distinct from old.latitude or new.longitude is distinct from old.longitude
    ) then
      new.status := 'pending_review';
    end if;
  end if;

  if new.status = 'pending_review' and (p.terms_accepted_at is null) then
    raise exception 'يجب قبول شروط الاستخدام واتفاقية العمولة قبل النشر';
  end if;

  if new.status in ('sold','rented') and (tg_op = 'INSERT' or old.status not in ('sold','rented')) then
    new.closed_at := now();
    new.closed_via := coalesce(new.closed_via, 'unknown');
  end if;

  return new;
end $$;

create trigger guard_property before insert or update on public.properties
  for each row execute function public.guard_property();

create or replace function public.property_visible(pid uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.properties
    where id = pid and (status = 'published' or owner_id = auth.uid() or public.is_admin())
  );
$$;

alter table public.properties enable row level security;
create policy "read published or own" on public.properties for select
  using (status = 'published' or owner_id = auth.uid() or public.is_admin());
create policy "insert own property" on public.properties for insert with check (owner_id = auth.uid());
create policy "update own property" on public.properties for update using (owner_id = auth.uid() or public.is_admin());
create policy "delete own draft" on public.properties for delete
  using ((owner_id = auth.uid() and status in ('draft','rejected')) or public.is_admin());

create or replace function public.increment_views(pid uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform set_config('aqari.system', 'on', true);
  update public.properties set views_count = views_count + 1 where id = pid and status = 'published';
  perform set_config('aqari.system', '', true);
end $$;

-- ---------------------------------------------------------------------
-- 4) الصور والفيديوهات
-- ---------------------------------------------------------------------
create table public.property_media (
  id uuid primary key default gen_random_uuid(),
  property_id uuid not null references public.properties(id) on delete cascade,
  kind text not null check (kind in ('image','video')),
  path text not null,
  position int not null default 0,
  created_at timestamptz not null default now()
);
create index on public.property_media (property_id, position);

alter table public.property_media enable row level security;
create policy "read media of visible property" on public.property_media for select using (public.property_visible(property_id));
create policy "owner manages media" on public.property_media for all
  using (exists (select 1 from public.properties where id = property_id and (owner_id = auth.uid() or public.is_admin())))
  with check (exists (select 1 from public.properties where id = property_id and (owner_id = auth.uid() or public.is_admin())));

-- ---------------------------------------------------------------------
-- 5) وثائق الملكية (خاصة: لا يراها إلا صاحبها والإدارة)
-- ---------------------------------------------------------------------
create table public.property_documents (
  id uuid primary key default gen_random_uuid(),
  property_id uuid not null references public.properties(id) on delete cascade,
  doc_type text not null check (doc_type in ('title','mandate','other')),
  path text not null,
  title_number text, -- رقم الرسم العقاري / الرخصة لكشف التكرار
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewer_note text,
  created_at timestamptz not null default now()
);
create index on public.property_documents (title_number);

-- كشف التكرار: نفس رقم الوثيقة على عقار لمالك آخر => تعليم الإعلانين وإعادتهما للمراجعة
create or replace function public.detect_duplicate_title()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  my_owner uuid;
  dup_ids uuid[];
begin
  if new.title_number is null or length(trim(new.title_number)) = 0 then return new; end if;
  select owner_id into my_owner from public.properties where id = new.property_id;

  select array_agg(distinct d.property_id) into dup_ids
  from public.property_documents d join public.properties p on p.id = d.property_id
  where upper(trim(d.title_number)) = upper(trim(new.title_number))
    and d.property_id <> new.property_id and p.owner_id <> my_owner
    and p.status not in ('archived');

  if dup_ids is not null then
    perform set_config('aqari.system', 'on', true);
    update public.properties
       set duplicate_flag = true,
           status = case when status = 'published' then 'pending_review' else status end
     where id = any(dup_ids || new.property_id);
    perform set_config('aqari.system', '', true);
  end if;
  return new;
end $$;

create trigger detect_duplicate_title after insert or update of title_number on public.property_documents
  for each row execute function public.detect_duplicate_title();

-- عند اعتماد وثيقة الملكية من الإدارة يرتفع مستوى التوثيق إلى 2
create or replace function public.on_document_approved()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'approved' and old.status is distinct from 'approved' and new.doc_type = 'title' then
    update public.properties set verification_level = greatest(verification_level, 2) where id = new.property_id;
  end if;
  return new;
end $$;

create trigger on_document_approved after update on public.property_documents
  for each row execute function public.on_document_approved();

alter table public.property_documents enable row level security;
create policy "owner adds docs" on public.property_documents for insert
  with check (exists (select 1 from public.properties where id = property_id and owner_id = auth.uid()) and status = 'pending');
create policy "owner or admin reads docs" on public.property_documents for select
  using (public.is_admin() or exists (select 1 from public.properties where id = property_id and owner_id = auth.uid()));
create policy "admin reviews docs" on public.property_documents for update using (public.is_admin());
create policy "owner deletes pending docs" on public.property_documents for delete
  using (status = 'pending' and exists (select 1 from public.properties where id = property_id and owner_id = auth.uid()));

-- ---------------------------------------------------------------------
-- 6) أوقات الزيارة والمواعيد
-- ---------------------------------------------------------------------
create table public.availability_slots (
  id uuid primary key default gen_random_uuid(),
  property_id uuid not null references public.properties(id) on delete cascade,
  weekday smallint not null check (weekday between 0 and 6),
  start_time time not null,
  end_time time not null,
  check (end_time > start_time)
);

alter table public.availability_slots enable row level security;
create policy "read slots" on public.availability_slots for select using (public.property_visible(property_id));
create policy "owner manages slots" on public.availability_slots for all
  using (exists (select 1 from public.properties where id = property_id and owner_id = auth.uid()))
  with check (exists (select 1 from public.properties where id = property_id and owner_id = auth.uid()));

create table public.appointments (
  id uuid primary key default gen_random_uuid(),
  property_id uuid not null references public.properties(id) on delete cascade,
  client_id uuid not null references public.profiles(id) on delete cascade,
  owner_id uuid not null references public.profiles(id) on delete cascade,
  scheduled_at timestamptz not null,
  proposed_at timestamptz, -- وقت بديل يقترحه المالك
  status text not null default 'pending'
    check (status in ('pending','confirmed','rejected','rescheduled','cancelled','completed','no_show')),
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index on public.appointments (owner_id, scheduled_at);
create index on public.appointments (client_id, scheduled_at);

create or replace function public.guard_appointment()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  prop public.properties;
  me uuid := auth.uid();
  open_count int;
begin
  new.updated_at := now();
  if tg_op = 'INSERT' then
    select * into prop from public.properties where id = new.property_id;
    if prop.status <> 'published' then raise exception 'هذا العقار غير متاح'; end if;
    if prop.owner_id = me then raise exception 'لا يمكنك حجز موعد في عقارك'; end if;
    if new.scheduled_at < now() + interval '1 hour' then raise exception 'اختر وقتاً في المستقبل'; end if;
    -- حماية من الحجوزات الوهمية: يجب أن يكون الهاتف موثّقاً، وحد أقصى 5 مواعيد مفتوحة
    if not exists (select 1 from auth.users where id = me and phone_confirmed_at is not null) then
      raise exception 'وثّق رقم هاتفك أولاً';
    end if;
    select count(*) into open_count from public.appointments
      where client_id = me and status in ('pending','confirmed','rescheduled') and scheduled_at > now();
    if open_count >= 5 then raise exception 'لديك عدد كبير من المواعيد المفتوحة'; end if;
    new.client_id := me;
    new.owner_id := prop.owner_id;
    new.status := 'pending';
    new.proposed_at := null;
    return new;
  end if;

  if public.is_admin() then return new; end if;
  new.property_id := old.property_id;
  new.client_id := old.client_id;
  new.owner_id := old.owner_id;

  if me = old.owner_id then
    -- المالك: يقبل، يرفض، يقترح وقتاً آخر، أو يسجل نتيجة الزيارة
    if new.status not in ('confirmed','rejected','rescheduled','completed','no_show','cancelled') then
      raise exception 'حالة غير مسموحة';
    end if;
    if new.status = 'rescheduled' and (new.proposed_at is null or new.proposed_at < now()) then
      raise exception 'حدد وقتاً مقترحاً صحيحاً';
    end if;
    if new.status in ('completed','no_show') and old.scheduled_at > now() then
      raise exception 'لم يحن موعد الزيارة بعد';
    end if;
    new.scheduled_at := old.scheduled_at;
  elsif me = old.client_id then
    -- الزبون: يلغي، أو يقبل الوقت المقترح
    if new.status = 'confirmed' and old.status = 'rescheduled' then
      new.scheduled_at := old.proposed_at;
      new.proposed_at := null;
    elsif new.status = 'cancelled' then
      new.scheduled_at := old.scheduled_at;
    else
      raise exception 'حالة غير مسموحة';
    end if;
  else
    raise exception 'غير مسموح';
  end if;
  return new;
end $$;

create trigger guard_appointment before insert or update on public.appointments
  for each row execute function public.guard_appointment();

alter table public.appointments enable row level security;
create policy "participants read appointments" on public.appointments for select
  using (client_id = auth.uid() or owner_id = auth.uid() or public.is_admin());
create policy "client books" on public.appointments for insert with check (client_id = auth.uid());
create policy "participants update appointments" on public.appointments for update
  using (client_id = auth.uid() or owner_id = auth.uid() or public.is_admin());

-- رقم الهاتف يظهر فقط بعد تأكيد الموعد، ولطرفي الموعد فقط
create or replace function public.get_contact_phone(appointment_id uuid)
returns text language plpgsql stable security definer set search_path = public as $$
declare
  a public.appointments;
  other uuid;
  ph text;
begin
  select * into a from public.appointments where id = appointment_id;
  if a.id is null or a.status <> 'confirmed' then return null; end if;
  if auth.uid() = a.client_id then other := a.owner_id;
  elsif auth.uid() = a.owner_id then other := a.client_id;
  else return null; end if;
  select phone into ph from auth.users where id = other;
  return ph;
end $$;

-- ---------------------------------------------------------------------
-- 7) المحادثات
-- ---------------------------------------------------------------------
create table public.conversations (
  id uuid primary key default gen_random_uuid(),
  property_id uuid not null references public.properties(id) on delete cascade,
  client_id uuid not null references public.profiles(id) on delete cascade,
  owner_id uuid not null references public.profiles(id) on delete cascade,
  last_message text,
  last_message_at timestamptz,
  created_at timestamptz not null default now(),
  unique (property_id, client_id)
);

create or replace function public.guard_conversation()
returns trigger language plpgsql security definer set search_path = public as $$
declare prop public.properties;
begin
  select * into prop from public.properties where id = new.property_id;
  if prop.status <> 'published' then raise exception 'هذا العقار غير متاح'; end if;
  if prop.owner_id = auth.uid() then raise exception 'هذا عقارك'; end if;
  new.client_id := auth.uid();
  new.owner_id := prop.owner_id;
  return new;
end $$;

create trigger guard_conversation before insert on public.conversations
  for each row execute function public.guard_conversation();

alter table public.conversations enable row level security;
create policy "participants read conversations" on public.conversations for select
  using (client_id = auth.uid() or owner_id = auth.uid() or public.is_admin());
create policy "client starts conversation" on public.conversations for insert with check (client_id = auth.uid());

create table public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null default 'text' check (kind in ('text','image')),
  body text,
  media_path text,
  read_at timestamptz,
  created_at timestamptz not null default now(),
  check (body is not null or media_path is not null)
);
create index on public.messages (conversation_id, created_at);

create or replace function public.is_conversation_participant(cid uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.conversations where id = cid and (client_id = auth.uid() or owner_id = auth.uid()));
$$;

-- إخفاء أرقام الهواتف وروابط واتساب داخل الرسائل حتى يتم تأكيد موعد
create or replace function public.mask_contact_info()
returns trigger language plpgsql security definer set search_path = public as $$
declare c public.conversations;
begin
  new.sender_id := auth.uid();
  select * into c from public.conversations where id = new.conversation_id;
  if new.body is not null and not exists (
    select 1 from public.appointments
    where property_id = c.property_id and client_id = c.client_id and status in ('confirmed','completed')
  ) then
    new.body := regexp_replace(new.body, '(\+|00)?(222)?([\s\-\.]*[0-9٠-٩]){8,}', ' [رقم مخفي — يظهر بعد تأكيد الموعد] ', 'g');
    new.body := regexp_replace(new.body, '(wa\.me|whatsapp\.com|chat\.whatsapp)\S*', '[رابط مخفي]', 'gi');
  end if;
  return new;
end $$;

create trigger mask_contact_info before insert on public.messages
  for each row execute function public.mask_contact_info();

create or replace function public.touch_conversation()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.conversations
     set last_message = coalesce(left(new.body, 120), '📷 صورة'), last_message_at = new.created_at
   where id = new.conversation_id;
  return new;
end $$;

create trigger touch_conversation after insert on public.messages
  for each row execute function public.touch_conversation();

alter table public.messages enable row level security;
create policy "participants read messages" on public.messages for select
  using (public.is_conversation_participant(conversation_id) or public.is_admin());
create policy "participants send messages" on public.messages for insert
  with check (sender_id = auth.uid() and public.is_conversation_participant(conversation_id));
create policy "recipient marks read" on public.messages for update
  using (sender_id <> auth.uid() and public.is_conversation_participant(conversation_id));

-- ---------------------------------------------------------------------
-- 8) المفضلة والتقييمات
-- ---------------------------------------------------------------------
create table public.favorites (
  user_id uuid not null references public.profiles(id) on delete cascade,
  property_id uuid not null references public.properties(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, property_id)
);
alter table public.favorites enable row level security;
create policy "own favorites" on public.favorites for all using (user_id = auth.uid()) with check (user_id = auth.uid());

create table public.reviews (
  id uuid primary key default gen_random_uuid(),
  appointment_id uuid not null references public.appointments(id) on delete cascade,
  reviewer_id uuid not null references public.profiles(id) on delete cascade,
  reviewee_id uuid not null references public.profiles(id) on delete cascade,
  rating smallint not null check (rating between 1 and 5),
  comment text,
  created_at timestamptz not null default now(),
  unique (appointment_id, reviewer_id)
);

create or replace function public.guard_review()
returns trigger language plpgsql security definer set search_path = public as $$
declare a public.appointments;
begin
  select * into a from public.appointments where id = new.appointment_id;
  if a.status not in ('completed','no_show') then raise exception 'التقييم بعد الزيارة فقط'; end if;
  new.reviewer_id := auth.uid();
  if auth.uid() = a.client_id then new.reviewee_id := a.owner_id;
  elsif auth.uid() = a.owner_id then new.reviewee_id := a.client_id;
  else raise exception 'غير مسموح'; end if;
  return new;
end $$;

create trigger guard_review before insert on public.reviews
  for each row execute function public.guard_review();

create or replace function public.update_rating()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.profiles p set
    rating_avg = (select avg(rating) from public.reviews where reviewee_id = new.reviewee_id),
    rating_count = (select count(*) from public.reviews where reviewee_id = new.reviewee_id)
  where p.id = new.reviewee_id;
  return new;
end $$;

create trigger update_rating after insert on public.reviews
  for each row execute function public.update_rating();

alter table public.reviews enable row level security;
create policy "reviews readable" on public.reviews for select using (true);
create policy "write own review" on public.reviews for insert with check (reviewer_id = auth.uid());

-- ---------------------------------------------------------------------
-- 9) متابعة الصفقات (لمعرفة هل بيع العقار عن طريق التطبيق)
-- ---------------------------------------------------------------------
create table public.deal_followups (
  id uuid primary key default gen_random_uuid(),
  property_id uuid not null references public.properties(id) on delete cascade,
  client_id uuid not null references public.profiles(id) on delete cascade,
  answer text check (answer in ('via_app','yes','no')), -- via_app = اشتريته/استأجرته من هذا المالك
  answered_at timestamptz,
  created_at timestamptz not null default now(),
  unique (property_id, client_id)
);

-- عند إغلاق أو أرشفة إعلان: نسأل كل زبون تواصل مع المالك هل أتم الصفقة
create or replace function public.create_deal_followups()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status in ('sold','rented','archived') and old.status not in ('sold','rented','archived') then
    insert into public.deal_followups (property_id, client_id)
    select distinct new.id, client_id from (
      select client_id from public.conversations where property_id = new.id
      union
      select client_id from public.appointments where property_id = new.id
    ) s
    on conflict do nothing;
  end if;
  return new;
end $$;

create trigger create_deal_followups after update of status on public.properties
  for each row execute function public.create_deal_followups();

create or replace function public.guard_followup()
returns trigger language plpgsql as $$
begin
  if not public.is_admin() then
    new.property_id := old.property_id;
    new.client_id := old.client_id;
  end if;
  new.answered_at := now();
  return new;
end $$;

create trigger guard_followup before update on public.deal_followups
  for each row execute function public.guard_followup();

alter table public.deal_followups enable row level security;
create policy "client reads own followups" on public.deal_followups for select using (client_id = auth.uid() or public.is_admin());
create policy "client answers followups" on public.deal_followups for update using (client_id = auth.uid());

-- ---------------------------------------------------------------------
-- 10) التخزين (Storage)
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public) values
  ('property-media', 'property-media', true),
  ('private-docs', 'private-docs', false),
  ('chat-media', 'chat-media', false)
on conflict (id) do nothing;

-- كل مستخدم يرفع داخل مجلد باسم معرّفه: <user_id>/...
create policy "media public read" on storage.objects for select using (bucket_id = 'property-media');
create policy "media upload own folder" on storage.objects for insert
  with check (bucket_id = 'property-media' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "media delete own" on storage.objects for delete
  using (bucket_id = 'property-media' and (storage.foldername(name))[1] = auth.uid()::text);

create policy "docs upload own folder" on storage.objects for insert
  with check (bucket_id = 'private-docs' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "docs read own or admin" on storage.objects for select
  using (bucket_id = 'private-docs' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));

-- صور المحادثات: chat-media/<conversation_id>/<file>
create policy "chat upload participant" on storage.objects for insert
  with check (bucket_id = 'chat-media' and public.is_conversation_participant(((storage.foldername(name))[1])::uuid));
create policy "chat read participant" on storage.objects for select
  using (bucket_id = 'chat-media' and (public.is_conversation_participant(((storage.foldername(name))[1])::uuid) or public.is_admin()));

-- ---------------------------------------------------------------------
-- 11) التحديث الفوري (Realtime)
-- ---------------------------------------------------------------------
alter publication supabase_realtime add table public.messages, public.conversations, public.appointments;
