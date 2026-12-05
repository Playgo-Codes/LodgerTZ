alter table public.payments
  add constraint payments_id_lodge_unique unique (id, lodge_id);

create table public.staff_members (
  id uuid primary key default gen_random_uuid(),
  lodge_id uuid not null references public.lodges(id),
  user_id uuid not null references auth.users(id) on delete cascade,
  job_title text not null,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (lodge_id, user_id)
);

create table public.reservations (
  id uuid primary key default gen_random_uuid(),
  lodge_id uuid not null references public.lodges(id),
  room_id uuid not null,
  check_in timestamptz not null,
  expected_out timestamptz not null,
  rate bigint not null check (rate > 0),
  status text not null default 'CONFIRMED' check (status in ('CONFIRMED', 'CANCELLED', 'EXPIRED')),
  created_by uuid not null references auth.users(id),
  request_id uuid not null unique,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, lodge_id),
  foreign key (room_id, lodge_id) references public.rooms(id, lodge_id),
  check (expected_out > check_in and expected_out <= check_in + interval '365 days')
);

create index reservations_room_period_idx on public.reservations(room_id, check_in, expected_out)
where status = 'CONFIRMED';

create table public.reservation_contacts (
  reservation_id uuid not null,
  lodge_id uuid not null,
  guest_name text not null check (length(trim(guest_name)) between 1 and 200),
  phone text,
  created_at timestamptz not null default now(),
  primary key (reservation_id),
  foreign key (reservation_id, lodge_id) references public.reservations(id, lodge_id) on delete cascade
);

create table public.stay_extensions (
  id uuid primary key default gen_random_uuid(),
  lodge_id uuid not null references public.lodges(id),
  stay_id uuid not null,
  previous_expected_out timestamptz not null,
  new_expected_out timestamptz not null,
  added_nights integer not null check (added_nights > 0),
  created_by uuid not null references auth.users(id),
  request_id uuid not null unique,
  created_at timestamptz not null default now(),
  foreign key (stay_id, lodge_id) references public.stays(id, lodge_id),
  check (new_expected_out > previous_expected_out)
);

create table public.room_tasks (
  id uuid primary key default gen_random_uuid(),
  lodge_id uuid not null references public.lodges(id),
  room_id uuid not null,
  task_type text not null check (task_type in ('HOUSEKEEPING', 'MAINTENANCE')),
  status text not null default 'OPEN' check (status in ('OPEN', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED')),
  description text not null check (length(trim(description)) between 1 and 1000),
  created_by uuid not null references auth.users(id),
  assigned_to uuid references auth.users(id),
  completed_at timestamptz,
  request_id uuid not null unique,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (room_id, lodge_id) references public.rooms(id, lodge_id)
);

create table public.payment_adjustments (
  id uuid primary key default gen_random_uuid(),
  lodge_id uuid not null references public.lodges(id),
  payment_id uuid not null,
  amount_delta bigint not null check (amount_delta <> 0),
  reason_code text not null check (reason_code ~ '^[A-Z0-9_]{1,80}$'),
  status text not null default 'REQUESTED' check (status in ('REQUESTED', 'APPROVED', 'REJECTED')),
  requested_by uuid not null references auth.users(id),
  reviewed_by uuid references auth.users(id),
  request_id uuid not null unique,
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  foreign key (payment_id, lodge_id) references public.payments(id, lodge_id)
);

create table public.refunds (
  id uuid primary key default gen_random_uuid(),
  lodge_id uuid not null references public.lodges(id),
  payment_id uuid not null,
  amount bigint not null check (amount > 0),
  reason text not null check (reason in ('DUPLICATE_PAYMENT', 'SERVICE_NOT_PROVIDED', 'GOODWILL', 'OTHER')),
  status text not null default 'REQUESTED' check (status in ('REQUESTED', 'AUTHORIZED', 'REJECTED', 'SETTLED')),
  requested_by uuid not null references auth.users(id),
  authorized_by uuid references auth.users(id),
  request_id uuid not null unique,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  authorized_at timestamptz,
  foreign key (payment_id, lodge_id) references public.payments(id, lodge_id)
);

create table public.receipts (
  id uuid primary key default gen_random_uuid(),
  lodge_id uuid not null references public.lodges(id),
  payment_id uuid not null,
  receipt_code text not null unique,
  status text not null default 'INTERNAL_ONLY' check (status = 'INTERNAL_ONLY'),
  created_by uuid not null references auth.users(id),
  request_id uuid not null unique,
  created_at timestamptz not null default now(),
  unique (lodge_id, payment_id),
  foreign key (payment_id, lodge_id) references public.payments(id, lodge_id)
);

comment on table public.receipts is 'Internal payment receipt references only; not an official fiscal receipt.';

create table public.staff_shifts (
  id uuid primary key default gen_random_uuid(),
  lodge_id uuid not null references public.lodges(id),
  user_id uuid not null references auth.users(id),
  opened_at timestamptz not null default now(),
  closed_at timestamptz,
  opening_cash bigint not null default 0 check (opening_cash >= 0),
  expected_cash bigint check (expected_cash >= 0),
  counted_cash bigint check (counted_cash >= 0),
  difference bigint,
  request_id uuid not null unique,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, lodge_id)
);

create unique index one_open_staff_shift on public.staff_shifts(lodge_id, user_id)
where closed_at is null;

create table public.expenses (
  id uuid primary key default gen_random_uuid(),
  lodge_id uuid not null references public.lodges(id),
  amount bigint not null check (amount > 0),
  category text not null check (length(trim(category)) between 1 and 80),
  description text not null check (length(trim(description)) between 1 and 500),
  incurred_on date not null,
  created_by uuid not null references auth.users(id),
  request_id uuid not null unique,
  created_at timestamptz not null default now()
);

create table public.revenue_ledger (
  id bigint generated always as identity primary key,
  lodge_id uuid not null references public.lodges(id),
  entry_type text not null check (entry_type in ('PAYMENT', 'EXPENSE')),
  source_id uuid not null,
  amount bigint not null check (amount <> 0),
  recorded_at timestamptz not null default now(),
  unique (entry_type, source_id)
);

create index revenue_ledger_lodge_date_idx on public.revenue_ledger(lodge_id, recorded_at);

create table public.municipal_levy_assessments (
  id uuid primary key default gen_random_uuid(),
  lodge_id uuid not null references public.lodges(id),
  period_start date not null check (extract(day from period_start) = 1),
  declared_turnover bigint not null check (declared_turnover >= 0),
  applied_rate numeric(9, 6) not null check (applied_rate between 0 and 1),
  calculated_amount bigint not null check (calculated_amount >= 0),
  legal_source text not null check (length(trim(legal_source)) between 1 and 500),
  status text not null default 'INTERNAL_ESTIMATE' check (status in ('INTERNAL_ESTIMATE', 'UNDER_REVIEW')),
  created_by uuid not null references auth.users(id),
  request_id uuid not null unique,
  created_at timestamptz not null default now(),
  unique (lodge_id, period_start),
  unique (id, lodge_id)
);

create table public.municipal_levy_collections (
  id uuid primary key default gen_random_uuid(),
  lodge_id uuid not null references public.lodges(id),
  assessment_id uuid not null,
  amount bigint not null check (amount > 0),
  reference text not null check (length(trim(reference)) between 1 and 120),
  status text not null default 'RECORDED_INTERNALLY' check (status = 'RECORDED_INTERNALLY'),
  recorded_by uuid not null references auth.users(id),
  request_id uuid not null unique,
  created_at timestamptz not null default now(),
  foreign key (assessment_id, lodge_id) references public.municipal_levy_assessments(id, lodge_id)
);

create table public.compliance_records (
  id uuid primary key default gen_random_uuid(),
  lodge_id uuid not null references public.lodges(id),
  record_type text not null check (length(trim(record_type)) between 1 and 80),
  period_start date,
  period_end date,
  status text not null check (status in ('DRAFT', 'SUBMITTED_INTERNAL', 'UNDER_REVIEW', 'CLOSED')),
  reference text check (reference is null or reference ~ '^[A-Za-z0-9._/-]{1,120}$'),
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (period_end is null or period_start is null or period_end >= period_start)
);

create table public.audit_notices (
  id uuid primary key default gen_random_uuid(),
  lodge_id uuid not null references public.lodges(id),
  issuing_officer uuid not null references auth.users(id),
  notice_type text not null check (length(trim(notice_type)) between 1 and 80),
  reference text not null unique,
  reason_code text not null check (reason_code ~ '^[A-Z0-9_]{1,80}$'),
  status text not null default 'INTERNAL_DRAFT' check (status in ('INTERNAL_DRAFT', 'INTERNAL_REVIEW', 'CLOSED')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  lodge_id uuid references public.lodges(id),
  title text not null check (length(trim(title)) between 1 and 160),
  body text not null check (length(trim(body)) between 1 and 2000),
  read_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.lodge_documents (
  id uuid primary key default gen_random_uuid(),
  lodge_id uuid not null references public.lodges(id),
  bucket_id text not null check (bucket_id in ('lodge-documents', 'inspection-documents', 'compliance-reports', 'receipts', 'guest-documents')),
  object_name text not null,
  document_kind text not null check (length(trim(document_kind)) between 1 and 80),
  uploaded_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  unique (bucket_id, object_name)
);

create table private.system_settings (
  key text primary key check (length(trim(key)) between 1 and 100),
  value jsonb not null,
  updated_at timestamptz not null default now()
);

create function private.touch_updated_at()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.updated_at := pg_catalog.now();
  return new;
end
$$;

revoke all on function private.touch_updated_at() from public, anon, authenticated;

create trigger staff_members_touch_updated_at before update on public.staff_members
for each row execute function private.touch_updated_at();
create trigger reservations_touch_updated_at before update on public.reservations
for each row execute function private.touch_updated_at();
create trigger room_tasks_touch_updated_at before update on public.room_tasks
for each row execute function private.touch_updated_at();
create trigger refunds_touch_updated_at before update on public.refunds
for each row execute function private.touch_updated_at();
create trigger staff_shifts_touch_updated_at before update on public.staff_shifts
for each row execute function private.touch_updated_at();
create trigger compliance_records_touch_updated_at before update on public.compliance_records
for each row execute function private.touch_updated_at();
create trigger audit_notices_touch_updated_at before update on public.audit_notices
for each row execute function private.touch_updated_at();
create trigger notifications_touch_updated_at before update on public.notifications
for each row execute function private.touch_updated_at();
alter table private.system_settings enable row level security;
revoke all on private.system_settings from public, anon, authenticated;

alter table public.staff_members enable row level security;
alter table public.reservations enable row level security;
alter table public.reservation_contacts enable row level security;
alter table public.stay_extensions enable row level security;
alter table public.room_tasks enable row level security;
alter table public.payment_adjustments enable row level security;
alter table public.refunds enable row level security;
alter table public.receipts enable row level security;
alter table public.staff_shifts enable row level security;
alter table public.expenses enable row level security;
alter table public.revenue_ledger enable row level security;
alter table public.municipal_levy_assessments enable row level security;
alter table public.municipal_levy_collections enable row level security;
alter table public.compliance_records enable row level security;
alter table public.audit_notices enable row level security;
alter table public.notifications enable row level security;
alter table public.lodge_documents enable row level security;

revoke all on public.staff_members, public.reservations, public.reservation_contacts,
  public.stay_extensions, public.room_tasks, public.payment_adjustments, public.refunds,
  public.receipts, public.staff_shifts, public.expenses, public.revenue_ledger,
  public.municipal_levy_assessments, public.municipal_levy_collections,
  public.compliance_records, public.audit_notices, public.notifications,
  public.lodge_documents from public, anon, authenticated;

grant select on public.staff_members, public.reservations, public.stay_extensions,
  public.room_tasks, public.payment_adjustments, public.refunds, public.receipts,
  public.staff_shifts, public.expenses, public.revenue_ledger,
  public.municipal_levy_assessments, public.municipal_levy_collections,
  public.compliance_records, public.audit_notices, public.notifications,
  public.lodge_documents to authenticated;

create policy staff_members_scoped_read on public.staff_members for select to authenticated
using (
  private.allowed(lodge_id, array['LODGE_OWNER']::public.portal_role[])
  or (user_id = auth.uid() and private.allowed(lodge_id, array['RECEPTIONIST']::public.portal_role[]))
);
create policy reservations_scoped_read on public.reservations for select to authenticated
using (private.allowed(lodge_id, array['RECEPTIONIST', 'LODGE_OWNER']::public.portal_role[]));
grant select on public.reservation_contacts to authenticated;
create policy reservation_contacts_reception_read on public.reservation_contacts for select to authenticated
using (private.allowed(lodge_id, array['RECEPTIONIST']::public.portal_role[]));
create policy stay_extensions_scoped_read on public.stay_extensions for select to authenticated
using (private.allowed(lodge_id, array['RECEPTIONIST', 'LODGE_OWNER']::public.portal_role[]));
create policy room_tasks_scoped_read on public.room_tasks for select to authenticated
using (private.allowed(lodge_id, array['RECEPTIONIST', 'LODGE_OWNER']::public.portal_role[]));
create policy payment_adjustments_scoped_read on public.payment_adjustments for select to authenticated
using (private.allowed(lodge_id, array['RECEPTIONIST', 'LODGE_OWNER']::public.portal_role[]));
create policy refunds_scoped_read on public.refunds for select to authenticated
using (private.allowed(lodge_id, array['RECEPTIONIST', 'LODGE_OWNER']::public.portal_role[]));
create policy receipts_scoped_read on public.receipts for select to authenticated
using (private.allowed(lodge_id, array['RECEPTIONIST', 'LODGE_OWNER']::public.portal_role[]));
create policy staff_shifts_scoped_read on public.staff_shifts for select to authenticated
using (
  private.allowed(lodge_id, array['LODGE_OWNER']::public.portal_role[])
  or (user_id = auth.uid() and private.allowed(lodge_id, array['RECEPTIONIST']::public.portal_role[]))
);
create policy expenses_owner_read on public.expenses for select to authenticated
using (private.allowed(lodge_id, array['LODGE_OWNER']::public.portal_role[]));
create policy revenue_ledger_owner_read on public.revenue_ledger for select to authenticated
using (private.allowed(lodge_id, array['LODGE_OWNER']::public.portal_role[]));
create policy municipal_assessments_scoped_read on public.municipal_levy_assessments for select to authenticated
using (private.allowed(lodge_id, array['LODGE_OWNER', 'COUNCIL_OFFICER']::public.portal_role[]));
create policy municipal_collections_scoped_read on public.municipal_levy_collections for select to authenticated
using (private.allowed(lodge_id, array['LODGE_OWNER', 'COUNCIL_OFFICER']::public.portal_role[]));
create policy compliance_records_scoped_read on public.compliance_records for select to authenticated
using (private.allowed(lodge_id, array['LODGE_OWNER', 'TRA_OFFICER']::public.portal_role[]));
create policy audit_notices_scoped_read on public.audit_notices for select to authenticated
using (private.allowed(lodge_id, array['LODGE_OWNER', 'TRA_OFFICER']::public.portal_role[]));
create policy notifications_self_read on public.notifications for select to authenticated
using (user_id = auth.uid());
create policy lodge_documents_scoped_read on public.lodge_documents for select to authenticated
using (private.allowed(lodge_id, array['RECEPTIONIST', 'LODGE_OWNER']::public.portal_role[]));

create or replace function public.check_in(
  p_room uuid,
  p_name text,
  p_phone text,
  p_id_type text,
  p_id_number text,
  p_residence text,
  p_nationality text,
  p_purpose text,
  p_nights integer,
  p_request uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_room public.rooms;
  v_guest_id uuid;
  v_stay_id uuid;
  v_existing public.stays;
  v_guest_matches boolean;
begin
  select * into v_room from public.rooms where id = p_room for update;
  if not found or not private.allowed(v_room.lodge_id, array['RECEPTIONIST']::public.portal_role[]) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;

  select * into v_existing from public.stays where request_id = p_request;
  if found then
    select exists (
      select 1
      from public.guests g
      where g.id = v_existing.guest_id
        and g.lodge_id = v_existing.lodge_id
        and g.full_name = trim(p_name)
        and g.phone is not distinct from nullif(trim(p_phone), '')
        and g.id_type = p_id_type
        and g.id_number = trim(p_id_number)
        and g.residence is not distinct from p_residence
        and g.nationality is not distinct from p_nationality
        and g.purpose is not distinct from p_purpose
    ) into v_guest_matches;
    if v_existing.room_id = p_room and v_existing.created_by = auth.uid()
       and v_existing.nights = p_nights and v_guest_matches then
      return v_existing.id;
    end if;
    raise exception 'Request id was already used';
  end if;

  if v_room.status <> 'Available' or p_nights not between 1 and 365
     or nullif(trim(p_name), '') is null or nullif(trim(p_id_number), '') is null
     or p_request is null then
    raise exception 'Invalid check-in';
  end if;

  if exists (
    select 1 from public.reservations r
    where r.room_id = v_room.id and r.status = 'CONFIRMED'
      and r.check_in < now() + make_interval(days => p_nights)
      and r.expected_out > now()
  ) then
    raise exception 'Room is reserved during the requested stay';
  end if;

  insert into public.guests(lodge_id, full_name, phone, id_type, id_number, residence, nationality, purpose)
  values (v_room.lodge_id, trim(p_name), nullif(trim(p_phone), ''), p_id_type,
    trim(p_id_number), p_residence, p_nationality, p_purpose)
  returning id into v_guest_id;

  insert into public.stays(lodge_id, room_id, guest_id, expected_out, rate, nights, created_by, request_id)
  values (v_room.lodge_id, v_room.id, v_guest_id, now() + make_interval(days => p_nights),
    v_room.rate, p_nights, auth.uid(), p_request)
  returning id into v_stay_id;

  update public.rooms set status = 'Occupied' where id = v_room.id;
  insert into public.audit_logs(lodge_id, actor, action, entity_id)
  values (v_room.lodge_id, auth.uid(), 'CHECK_IN', v_stay_id);
  return v_stay_id;
end
$$;

create function public.check_in_with_payment(
  p_room uuid,
  p_name text,
  p_phone text,
  p_id_type text,
  p_id_number text,
  p_residence text,
  p_nationality text,
  p_purpose text,
  p_nights integer,
  p_checkin_request uuid,
  p_amount bigint,
  p_method text,
  p_payment_request uuid
)
returns table (stay_id uuid, payment_id uuid)
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_stay_id uuid;
  v_payment_id uuid;
begin
  if p_amount is null or p_amount < 0 then
    raise exception 'Payment amount must be nonnegative';
  end if;

  v_stay_id := public.check_in(
    p_room, p_name, p_phone, p_id_type, p_id_number, p_residence,
    p_nationality, p_purpose, p_nights, p_checkin_request
  );

  if p_amount > 0 then
    if p_method is null or p_payment_request is null then
      raise exception 'Payment method and request id are required when recording a payment';
    end if;
    v_payment_id := public.record_payment(v_stay_id, p_amount, p_method, p_payment_request);
  end if;

  return query select v_stay_id, v_payment_id;
end
$$;

create function public.create_reservation(
  p_room uuid,
  p_guest_name text,
  p_guest_phone text,
  p_check_in timestamptz,
  p_expected_out timestamptz,
  p_request uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_room public.rooms;
  v_reservation_id uuid;
  v_existing public.reservations;
begin
  select * into v_room from public.rooms where id = p_room for update;
  if not found or not private.allowed(v_room.lodge_id, array['RECEPTIONIST']::public.portal_role[]) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if p_request is null or nullif(trim(p_guest_name), '') is null or
     p_check_in is null or p_expected_out is null or
     p_expected_out <= p_check_in or p_expected_out > p_check_in + interval '365 days' or
     v_room.status = 'Maintenance' then
    raise exception 'Invalid reservation details';
  end if;

  select * into v_existing from public.reservations where request_id = p_request;
  if found then
    if v_existing.created_by = auth.uid() and v_existing.room_id = p_room
       and v_existing.check_in = p_check_in and v_existing.expected_out = p_expected_out
       and exists (
         select 1 from public.reservation_contacts c
         where c.reservation_id = v_existing.id
           and c.guest_name = trim(p_guest_name)
           and c.phone is not distinct from nullif(trim(p_guest_phone), '')
       ) then
      return v_existing.id;
    end if;
    raise exception 'Request id was already used';
  end if;

  if exists (
    select 1 from public.stays s
    where s.room_id = p_room and s.check_in < p_expected_out
      and coalesce(s.check_out, s.expected_out) > p_check_in
  ) or exists (
    select 1 from public.reservations r
    where r.room_id = p_room and r.status = 'CONFIRMED'
      and r.check_in < p_expected_out and r.expected_out > p_check_in
  ) then
    raise exception 'Room is already reserved for the requested period';
  end if;

  insert into public.reservations(lodge_id, room_id, check_in, expected_out, rate, created_by, request_id)
  values (v_room.lodge_id, v_room.id, p_check_in, p_expected_out, v_room.rate, auth.uid(), p_request)
  returning id into v_reservation_id;

  insert into public.reservation_contacts(reservation_id, lodge_id, guest_name, phone)
  values (v_reservation_id, v_room.lodge_id, trim(p_guest_name), nullif(trim(p_guest_phone), ''));

  insert into public.audit_logs(lodge_id, actor, action, entity_id)
  values (v_room.lodge_id, auth.uid(), 'RESERVATION_CREATED', v_reservation_id);

  return v_reservation_id;
end
$$;

create function public.cancel_reservation(p_reservation uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reservation public.reservations;
begin
  select * into v_reservation from public.reservations where id = p_reservation for update;
  if not found or not private.allowed(v_reservation.lodge_id, array['RECEPTIONIST']::public.portal_role[]) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if v_reservation.status = 'CANCELLED' then
    return;
  end if;
  if v_reservation.status <> 'CONFIRMED' then
    raise exception 'Reservation cannot be cancelled in its current state';
  end if;

  perform 1 from public.rooms where id = v_reservation.room_id for update;
  update public.reservations set status = 'CANCELLED' where id = v_reservation.id;
  insert into public.audit_logs(lodge_id, actor, action, entity_id)
  values (v_reservation.lodge_id, auth.uid(), 'RESERVATION_CANCELLED', v_reservation.id);
end
$$;

create function public.extend_stay(p_stay uuid, p_new_expected_out timestamptz, p_request uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_stay public.stays;
  v_existing public.stay_extensions;
  v_new_nights integer;
  v_added_nights integer;
  v_extension_id uuid;
begin
  select * into v_stay from public.stays where id = p_stay for update;
  if not found or not private.allowed(v_stay.lodge_id, array['RECEPTIONIST']::public.portal_role[]) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if p_request is null then
    raise exception 'Request id is required';
  end if;

  select * into v_existing from public.stay_extensions where request_id = p_request;
  if found then
    if v_existing.stay_id = v_stay.id and v_existing.new_expected_out = p_new_expected_out
       and v_existing.created_by = auth.uid() then
      return v_existing.id;
    end if;
    raise exception 'Request id was already used';
  end if;
  if v_stay.check_out is not null or p_new_expected_out is null
     or p_new_expected_out <= v_stay.expected_out then
    raise exception 'Stay cannot be extended in its current state';
  end if;

  perform 1 from public.rooms where id = v_stay.room_id for update;
  v_added_nights := greatest(1, ceil(extract(epoch from (p_new_expected_out - v_stay.expected_out)) / 86400)::integer);
  v_new_nights := v_stay.nights + v_added_nights;
  if v_new_nights > 365 or exists (
    select 1 from public.stays s
    where s.room_id = v_stay.room_id and s.id <> v_stay.id
      and s.check_in < p_new_expected_out
      and coalesce(s.check_out, s.expected_out) > v_stay.expected_out
  ) or exists (
    select 1 from public.reservations r
    where r.room_id = v_stay.room_id and r.status = 'CONFIRMED'
      and r.check_in < p_new_expected_out and r.expected_out > v_stay.expected_out
  ) then
    raise exception 'Stay extension conflicts with room availability';
  end if;

  insert into public.stay_extensions(
    lodge_id, stay_id, previous_expected_out, new_expected_out, added_nights, created_by, request_id
  ) values (
    v_stay.lodge_id, v_stay.id, v_stay.expected_out, p_new_expected_out,
    v_added_nights, auth.uid(), p_request
  ) returning id into v_extension_id;

  update public.stays set expected_out = p_new_expected_out, nights = v_new_nights where id = v_stay.id;
  insert into public.audit_logs(lodge_id, actor, action, entity_id)
  values (v_stay.lodge_id, auth.uid(), 'STAY_EXTENDED', v_stay.id);
  return v_extension_id;
end
$$;

create function public.request_refund(
  p_payment uuid,
  p_amount bigint,
  p_reason text,
  p_request uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_payment public.payments;
  v_refund_id uuid;
  v_existing public.refunds;
  v_reserved bigint;
begin
  select * into v_payment from public.payments where id = p_payment for update;
  if not found or not private.allowed(v_payment.lodge_id, array['RECEPTIONIST']::public.portal_role[]) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if p_amount is null or p_amount <= 0 or p_request is null or p_reason is null
     or p_reason not in ('DUPLICATE_PAYMENT', 'SERVICE_NOT_PROVIDED', 'GOODWILL', 'OTHER') then
    raise exception 'Invalid refund request';
  end if;

  select * into v_existing from public.refunds where request_id = p_request;
  if found then
    if v_existing.payment_id = v_payment.id and v_existing.amount = p_amount
       and v_existing.requested_by = auth.uid() and v_existing.reason = trim(p_reason) then
      return v_existing.id;
    end if;
    raise exception 'Request id was already used';
  end if;

  select coalesce(sum(amount), 0) into v_reserved
  from public.refunds
  where payment_id = v_payment.id and status in ('REQUESTED', 'AUTHORIZED', 'SETTLED');
  if p_amount > v_payment.amount - v_reserved then
    raise exception 'Refund amount exceeds the refundable balance';
  end if;

  insert into public.refunds(lodge_id, payment_id, amount, reason, requested_by, request_id)
  values (v_payment.lodge_id, v_payment.id, p_amount, trim(p_reason), auth.uid(), p_request)
  returning id into v_refund_id;
  insert into public.audit_logs(lodge_id, actor, action, entity_id)
  values (v_payment.lodge_id, auth.uid(), 'REFUND_REQUESTED', v_refund_id);
  return v_refund_id;
end
$$;

create function public.authorize_refund(p_refund uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_refund public.refunds;
begin
  select * into v_refund from public.refunds where id = p_refund for update;
  if not found or not private.allowed(v_refund.lodge_id, array['LODGE_OWNER']::public.portal_role[]) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if v_refund.status = 'AUTHORIZED' then
    return;
  end if;
  if v_refund.status <> 'REQUESTED' then
    raise exception 'Refund is not awaiting authorization';
  end if;

  update public.refunds
  set status = 'AUTHORIZED', authorized_by = auth.uid(), authorized_at = now()
  where id = v_refund.id;
  insert into public.audit_logs(lodge_id, actor, action, entity_id)
  values (v_refund.lodge_id, auth.uid(), 'REFUND_AUTHORIZED_INTERNAL', v_refund.id);
end
$$;

create function public.create_internal_receipt(p_payment uuid, p_request uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_payment public.payments;
  v_receipt_id uuid;
  v_existing public.receipts;
begin
  select * into v_payment from public.payments where id = p_payment for update;
  if not found or not private.allowed(v_payment.lodge_id, array['RECEPTIONIST', 'LODGE_OWNER']::public.portal_role[]) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if p_request is null then
    raise exception 'Request id is required';
  end if;

  select * into v_existing from public.receipts where request_id = p_request;
  if found then
    if v_existing.payment_id = v_payment.id and v_existing.created_by = auth.uid() then
      return v_existing.id;
    end if;
    raise exception 'Request id was already used';
  end if;
  select * into v_existing from public.receipts where payment_id = v_payment.id;
  if found then
    return v_existing.id;
  end if;

  insert into public.receipts(lodge_id, payment_id, receipt_code, created_by, request_id)
  values (v_payment.lodge_id, v_payment.id, 'INTERNAL-' || gen_random_uuid()::text, auth.uid(), p_request)
  returning id into v_receipt_id;
  insert into public.audit_logs(lodge_id, actor, action, entity_id)
  values (v_payment.lodge_id, auth.uid(), 'INTERNAL_RECEIPT_CREATED', v_receipt_id);
  return v_receipt_id;
end
$$;

create function public.open_staff_shift(p_opening_cash bigint, p_request uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_lodge_id uuid;
  v_shift_id uuid;
  v_existing public.staff_shifts;
begin
  select lodge_id into v_lodge_id
  from public.profiles
  where user_id = auth.uid() and role = 'RECEPTIONIST';
  if v_lodge_id is null or not private.allowed(v_lodge_id, array['RECEPTIONIST']::public.portal_role[]) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if p_opening_cash is null or p_opening_cash < 0 or p_request is null then
    raise exception 'Invalid shift details';
  end if;

  select * into v_existing from public.staff_shifts where request_id = p_request;
  if found then
    if v_existing.user_id = auth.uid() and v_existing.lodge_id = v_lodge_id
       and v_existing.opening_cash = p_opening_cash then
      return v_existing.id;
    end if;
    raise exception 'Request id was already used';
  end if;

  insert into public.staff_shifts(lodge_id, user_id, opening_cash, request_id)
  values (v_lodge_id, auth.uid(), p_opening_cash, p_request)
  returning id into v_shift_id;
  insert into public.audit_logs(lodge_id, actor, action, entity_id)
  values (v_lodge_id, auth.uid(), 'STAFF_SHIFT_OPENED', v_shift_id);
  return v_shift_id;
end
$$;

create function public.close_staff_shift(p_shift uuid, p_counted_cash bigint)
returns table (shift_id uuid, expected_cash bigint, counted_cash bigint, difference bigint)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shift public.staff_shifts;
  v_expected_cash bigint;
begin
  select * into v_shift from public.staff_shifts where id = p_shift for update;
  if not found or v_shift.user_id <> auth.uid()
     or not private.allowed(v_shift.lodge_id, array['RECEPTIONIST']::public.portal_role[]) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if p_counted_cash is null or p_counted_cash < 0 then
    raise exception 'Counted cash cannot be negative';
  end if;
  if v_shift.closed_at is null then
    select v_shift.opening_cash + coalesce(sum(p.amount), 0) into v_expected_cash
    from public.payments p
    where p.lodge_id = v_shift.lodge_id and p.received_by = v_shift.user_id
      and p.method = 'Cash' and p.received_at >= v_shift.opened_at
      and p.received_at <= now();

    update public.staff_shifts
    set closed_at = now(), expected_cash = v_expected_cash,
        counted_cash = p_counted_cash, difference = p_counted_cash - v_expected_cash
    where id = v_shift.id
    returning * into v_shift;
    insert into public.audit_logs(lodge_id, actor, action, entity_id)
    values (v_shift.lodge_id, auth.uid(), 'STAFF_SHIFT_CLOSED', v_shift.id);
  elsif v_shift.counted_cash <> p_counted_cash then
    raise exception 'Shift is already closed with a different cash count';
  end if;

  return query select v_shift.id, v_shift.expected_cash, v_shift.counted_cash, v_shift.difference;
end
$$;

create function public.record_expense(
  p_amount bigint,
  p_category text,
  p_description text,
  p_incurred_on date,
  p_request uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_lodge_id uuid;
  v_expense_id uuid;
  v_existing public.expenses;
begin
  select lodge_id into v_lodge_id
  from public.profiles
  where user_id = auth.uid() and role = 'LODGE_OWNER';
  if v_lodge_id is null or not private.allowed(v_lodge_id, array['LODGE_OWNER']::public.portal_role[]) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if p_amount is null or p_amount <= 0 or nullif(trim(p_category), '') is null
     or nullif(trim(p_description), '') is null or p_incurred_on is null or p_request is null then
    raise exception 'Invalid expense details';
  end if;

  select * into v_existing from public.expenses where request_id = p_request;
  if found then
    if v_existing.lodge_id = v_lodge_id and v_existing.amount = p_amount
       and v_existing.created_by = auth.uid() and v_existing.category = trim(p_category)
       and v_existing.description = trim(p_description) and v_existing.incurred_on = p_incurred_on then
      return v_existing.id;
    end if;
    raise exception 'Request id was already used';
  end if;

  insert into public.expenses(lodge_id, amount, category, description, incurred_on, created_by, request_id)
  values (v_lodge_id, p_amount, trim(p_category), trim(p_description), p_incurred_on, auth.uid(), p_request)
  returning id into v_expense_id;
  insert into public.revenue_ledger(lodge_id, entry_type, source_id, amount)
  values (v_lodge_id, 'EXPENSE', v_expense_id, -p_amount);
  insert into public.audit_logs(lodge_id, actor, action, entity_id)
  values (v_lodge_id, auth.uid(), 'EXPENSE_RECORDED', v_expense_id);
  return v_expense_id;
end
$$;

create function private.write_payment_ledger_entry()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.revenue_ledger(lodge_id, entry_type, source_id, amount, recorded_at)
  values (new.lodge_id, 'PAYMENT', new.id, new.amount, new.received_at)
  on conflict (entry_type, source_id) do nothing;
  return new;
end
$$;

revoke all on function private.write_payment_ledger_entry() from public, anon, authenticated;
create trigger payment_ledger_entry after insert on public.payments
for each row execute function private.write_payment_ledger_entry();

insert into public.revenue_ledger(lodge_id, entry_type, source_id, amount, recorded_at)
select lodge_id, 'PAYMENT', id, amount, received_at
from public.payments
on conflict (entry_type, source_id) do nothing;

create function public.calculate_municipal_levy(p_lodge uuid, p_period date, p_turnover bigint)
returns table (applied_rate numeric, calculated_amount bigint, legal_source text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_council text;
  v_rate public.statutory_rates;
begin
  if p_period is null or extract(day from p_period) <> 1 or p_turnover is null or p_turnover < 0 then
    raise exception 'Invalid levy calculation period or turnover';
  end if;
  if not private.allowed(p_lodge, array['LODGE_OWNER', 'COUNCIL_OFFICER']::public.portal_role[]) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;

  select council into v_council from public.lodges where id = p_lodge;
  select * into v_rate
  from public.statutory_rates
  where council = v_council and verified
    and effective_from <= p_period and (effective_to is null or effective_to >= p_period)
  order by effective_from desc
  limit 1;
  if not found or nullif(trim(v_rate.legal_source), '') is null then
    raise exception 'No verified statutory rate with a legal source is configured';
  end if;

  return query select v_rate.rate, round(p_turnover * v_rate.rate)::bigint, v_rate.legal_source;
end
$$;

create function public.create_inspection(p_lodge uuid, p_notes text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_inspection_id uuid;
begin
  if not private.allowed(p_lodge, array['COUNCIL_OFFICER']::public.portal_role[]) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if nullif(trim(p_notes), '') is null or length(p_notes) > 4000 then
    raise exception 'Invalid inspection details';
  end if;
  insert into public.inspections(lodge_id, officer, notes)
  values (p_lodge, auth.uid(), trim(p_notes))
  returning id into v_inspection_id;
  insert into public.audit_logs(lodge_id, actor, action, entity_id)
  values (p_lodge, auth.uid(), 'INSPECTION_RECORDED_INTERNAL', v_inspection_id);
  return v_inspection_id;
end
$$;

create function public.create_audit_notice(p_lodge uuid, p_notice_type text, p_reference text, p_reason_code text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_notice_id uuid;
begin
  if not private.allowed(p_lodge, array['TRA_OFFICER']::public.portal_role[]) then
    raise exception 'Forbidden' using errcode = '42501';
  end if;
  if nullif(trim(p_notice_type), '') is null
     or nullif(trim(p_reference), '') is null
     or p_reference !~ '^[A-Za-z0-9._/-]{1,120}$'
     or nullif(trim(p_reason_code), '') is null
     or p_reason_code !~ '^[A-Z0-9_]{1,80}$' then
    raise exception 'Invalid audit notice details';
  end if;
  insert into public.audit_notices(lodge_id, issuing_officer, notice_type, reference, reason_code)
  values (p_lodge, auth.uid(), trim(p_notice_type), trim(p_reference), trim(p_reason_code))
  returning id into v_notice_id;
  insert into public.audit_logs(lodge_id, actor, action, entity_id)
  values (p_lodge, auth.uid(), 'AUDIT_NOTICE_CREATED_INTERNAL', v_notice_id);
  return v_notice_id;
end
$$;

create function public.mark_notification_read(p_notification uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.notifications
  set read_at = coalesce(read_at, now())
  where id = p_notification and user_id = auth.uid();
  if not found then
    raise exception 'Notification not found' using errcode = '42501';
  end if;
end
$$;

revoke all on function public.check_in_with_payment(uuid,text,text,text,text,text,text,text,integer,uuid,bigint,text,uuid)
  from public, anon, authenticated;
grant execute on function public.check_in_with_payment(uuid,text,text,text,text,text,text,text,integer,uuid,bigint,text,uuid)
  to authenticated;
revoke all on function public.create_reservation(uuid,text,text,timestamptz,timestamptz,uuid)
  from public, anon, authenticated;
grant execute on function public.create_reservation(uuid,text,text,timestamptz,timestamptz,uuid)
  to authenticated;
revoke all on function public.cancel_reservation(uuid) from public, anon, authenticated;
grant execute on function public.cancel_reservation(uuid) to authenticated;
revoke all on function public.extend_stay(uuid,timestamptz,uuid) from public, anon, authenticated;
grant execute on function public.extend_stay(uuid,timestamptz,uuid) to authenticated;
revoke all on function public.request_refund(uuid,bigint,text,uuid) from public, anon, authenticated;
grant execute on function public.request_refund(uuid,bigint,text,uuid) to authenticated;
revoke all on function public.authorize_refund(uuid) from public, anon, authenticated;
grant execute on function public.authorize_refund(uuid) to authenticated;
revoke all on function public.create_internal_receipt(uuid,uuid) from public, anon, authenticated;
grant execute on function public.create_internal_receipt(uuid,uuid) to authenticated;
revoke all on function public.open_staff_shift(bigint,uuid) from public, anon, authenticated;
grant execute on function public.open_staff_shift(bigint,uuid) to authenticated;
revoke all on function public.close_staff_shift(uuid,bigint) from public, anon, authenticated;
grant execute on function public.close_staff_shift(uuid,bigint) to authenticated;
revoke all on function public.record_expense(bigint,text,text,date,uuid) from public, anon, authenticated;
grant execute on function public.record_expense(bigint,text,text,date,uuid) to authenticated;
revoke all on function public.calculate_municipal_levy(uuid,date,bigint) from public, anon, authenticated;
grant execute on function public.calculate_municipal_levy(uuid,date,bigint) to authenticated;
revoke all on function public.create_inspection(uuid,text) from public, anon, authenticated;
grant execute on function public.create_inspection(uuid,text) to authenticated;
revoke all on function public.create_audit_notice(uuid,text,text,text) from public, anon, authenticated;
grant execute on function public.create_audit_notice(uuid,text,text,text) to authenticated;
revoke all on function public.mark_notification_read(uuid) from public, anon, authenticated;
grant execute on function public.mark_notification_read(uuid) to authenticated;

insert into storage.buckets(id, name, public)
values
  ('lodge-documents', 'lodge-documents', false),
  ('inspection-documents', 'inspection-documents', false),
  ('compliance-reports', 'compliance-reports', false),
  ('receipts', 'receipts', false),
  ('guest-documents', 'guest-documents', false)
on conflict (id) do update set public = false;

create function private.storage_lodge_id(p_name text)
returns uuid
language sql
immutable
set search_path = ''
as $$
  select case
    when (storage.foldername(p_name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    then ((storage.foldername(p_name))[1])::uuid
  end
$$;

revoke all on function private.storage_lodge_id(text) from public, anon;
grant execute on function private.storage_lodge_id(text) to authenticated;

create policy lodge_documents_read on storage.objects for select to authenticated
using (bucket_id = 'lodge-documents' and private.allowed(private.storage_lodge_id(name), array['RECEPTIONIST', 'LODGE_OWNER']::public.portal_role[]));
create policy lodge_documents_upload on storage.objects for insert to authenticated
with check (bucket_id = 'lodge-documents' and private.allowed(private.storage_lodge_id(name), array['RECEPTIONIST', 'LODGE_OWNER']::public.portal_role[]));

create policy inspection_documents_read on storage.objects for select to authenticated
using (bucket_id = 'inspection-documents' and private.allowed(private.storage_lodge_id(name), array['LODGE_OWNER', 'COUNCIL_OFFICER']::public.portal_role[]));
create policy inspection_documents_upload on storage.objects for insert to authenticated
with check (bucket_id = 'inspection-documents' and private.allowed(private.storage_lodge_id(name), array['LODGE_OWNER', 'COUNCIL_OFFICER']::public.portal_role[]));

create policy compliance_reports_read on storage.objects for select to authenticated
using (bucket_id = 'compliance-reports' and private.allowed(private.storage_lodge_id(name), array['LODGE_OWNER', 'TRA_OFFICER']::public.portal_role[]));
create policy compliance_reports_upload on storage.objects for insert to authenticated
with check (bucket_id = 'compliance-reports' and private.allowed(private.storage_lodge_id(name), array['LODGE_OWNER', 'TRA_OFFICER']::public.portal_role[]));

create policy receipts_read on storage.objects for select to authenticated
using (bucket_id = 'receipts' and private.allowed(private.storage_lodge_id(name), array['RECEPTIONIST', 'LODGE_OWNER']::public.portal_role[]));
create policy receipts_upload on storage.objects for insert to authenticated
with check (bucket_id = 'receipts' and private.allowed(private.storage_lodge_id(name), array['RECEPTIONIST', 'LODGE_OWNER']::public.portal_role[]));

create policy guest_documents_read on storage.objects for select to authenticated
using (bucket_id = 'guest-documents' and private.allowed(private.storage_lodge_id(name), array['RECEPTIONIST']::public.portal_role[]));
create policy guest_documents_upload on storage.objects for insert to authenticated
with check (bucket_id = 'guest-documents' and private.allowed(private.storage_lodge_id(name), array['RECEPTIONIST']::public.portal_role[]));