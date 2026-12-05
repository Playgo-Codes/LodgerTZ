alter table public.profiles drop constraint profiles_check;
alter table public.profiles
  add column account_status text not null default 'ACTIVE'
    check (account_status in (
      'PENDING_VERIFICATION', 'PENDING_APPROVAL', 'ACTIVE',
      'SUSPENDED', 'REJECTED', 'DISABLED'
    )),
  add column email text,
  add column email_verified boolean not null default false,
  add column full_name text,
  add column phone text,
  add column employee_number text,
  add column district text,
  add column created_by uuid references auth.users(id),
  add column created_at timestamptz not null default now(),
  add column updated_at timestamptz not null default now(),
  add constraint profiles_role_scope_check check (
    (role = 'SYSTEM_ADMIN' and lodge_id is null and region is null and council is null and ward is null)
    or role = 'LODGE_OWNER'
    or (role = 'RECEPTIONIST' and lodge_id is not null)
    or (role = 'COUNCIL_OFFICER' and region is not null)
    or (role = 'TRA_OFFICER' and region is not null)
  );

update public.profiles p
set email = lower(u.email),
    email_verified = (u.email_confirmed_at is not null)
from auth.users u
where u.id = p.user_id;

create unique index profiles_email_lower_unique on public.profiles (lower(email))
where email is not null;
create index profiles_role_status_idx on public.profiles(role, account_status, created_at desc);

create or replace function private.sync_auth_email_verification()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.email_confirmed_at is null then
    return new;
  end if;
  update public.profiles
  set email = lower(new.email),
      email_verified = true,
      account_status = case
        when role in ('RECEPTIONIST', 'COUNCIL_OFFICER', 'TRA_OFFICER')
          and account_status = 'PENDING_VERIFICATION' then 'ACTIVE'
        when role = 'LODGE_OWNER' and account_status = 'PENDING_VERIFICATION'
          then 'PENDING_APPROVAL'
        else account_status
      end,
      updated_at = now()
  where user_id = new.id
    and (email_verified is distinct from true
      or (role in ('RECEPTIONIST', 'COUNCIL_OFFICER', 'TRA_OFFICER')
        and account_status = 'PENDING_VERIFICATION')
      or (role = 'LODGE_OWNER' and account_status = 'PENDING_VERIFICATION'));
  update public.user_invitations
  set status = 'ACCEPTED', accepted_at = now()
  where auth_user_id = new.id and status = 'PENDING';
  return new;
end
$$;

create trigger auth_users_sync_email_verification
after insert or update of email_confirmed_at on auth.users
for each row execute function private.sync_auth_email_verification();

alter table public.lodges
  add column status text not null default 'ACTIVE'
    check (status in ('PENDING_APPROVAL', 'ACTIVE', 'SUSPENDED', 'REJECTED', 'DISABLED')),
  add column jurisdiction_id uuid;

create table public.geographic_jurisdictions (
  id uuid primary key default gen_random_uuid(),
  parent_id uuid references public.geographic_jurisdictions(id),
  level text not null check (level in ('REGION', 'DISTRICT', 'COUNCIL', 'WARD')),
  name text not null check (length(trim(name)) between 1 and 120),
  code text,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (parent_id, level, name),
  unique (code)
);
create index geographic_jurisdictions_parent_idx on public.geographic_jurisdictions(parent_id, level);
create unique index geographic_root_level_name_unique
on public.geographic_jurisdictions(level, lower(name))
where parent_id is null;
create unique index geographic_child_level_name_unique
on public.geographic_jurisdictions(parent_id, level, lower(name))
where parent_id is not null;

alter table public.lodges
  add constraint lodges_jurisdiction_fk
  foreign key (jurisdiction_id) references public.geographic_jurisdictions(id);

create table public.government_institutions (
  id uuid primary key default gen_random_uuid(),
  name text not null unique check (length(trim(name)) between 2 and 200),
  institution_type text not null check (institution_type in ('REGIONAL', 'DISTRICT', 'COUNCIL', 'WARD', 'OTHER')),
  verified boolean not null default false,
  active boolean not null default true,
  verified_by uuid references auth.users(id),
  verified_at timestamptz,
  created_at timestamptz not null default now()
);

create table public.government_officer_assignments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(user_id) on delete cascade,
  institution_id uuid not null references public.government_institutions(id),
  jurisdiction_id uuid not null references public.geographic_jurisdictions(id),
  employee_number text not null check (length(trim(employee_number)) between 1 and 80),
  job_title text not null check (length(trim(job_title)) between 1 and 120),
  active boolean not null default false,
  verified_by uuid references auth.users(id),
  verified_at timestamptz,
  created_at timestamptz not null default now(),
  unique (user_id, institution_id, jurisdiction_id)
);
create index government_assignments_jurisdiction_idx on public.government_officer_assignments(jurisdiction_id, active);

create table public.tra_offices (
  id uuid primary key default gen_random_uuid(),
  name text not null unique check (length(trim(name)) between 2 and 200),
  region text not null,
  district text,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.tra_officer_assignments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(user_id) on delete cascade,
  office_id uuid not null references public.tra_offices(id),
  jurisdiction_id uuid references public.geographic_jurisdictions(id),
  employee_number text not null check (length(trim(employee_number)) between 1 and 80),
  job_title text not null check (length(trim(job_title)) between 1 and 120),
  active boolean not null default false,
  verified_by uuid references auth.users(id),
  verified_at timestamptz,
  created_at timestamptz not null default now(),
  unique (user_id, office_id, jurisdiction_id)
);
create index tra_assignments_jurisdiction_idx on public.tra_officer_assignments(jurisdiction_id, active);

create table public.lodge_ownership (
  lodge_id uuid not null references public.lodges(id) on delete cascade,
  owner_user_id uuid not null references public.profiles(user_id) on delete cascade,
  status text not null default 'ACTIVE' check (status in ('PENDING', 'ACTIVE', 'SUSPENDED', 'REVOKED')),
  verified_by uuid references auth.users(id),
  verified_at timestamptz,
  created_at timestamptz not null default now(),
  primary key (lodge_id, owner_user_id)
);

create table public.lodge_memberships (
  lodge_id uuid not null references public.lodges(id) on delete cascade,
  user_id uuid not null references public.profiles(user_id) on delete cascade,
  membership_role text not null check (membership_role in ('LODGE_OWNER', 'RECEPTIONIST')),
  status text not null default 'ACTIVE' check (status in ('PENDING', 'ACTIVE', 'SUSPENDED', 'REVOKED')),
  assigned_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (lodge_id, user_id)
);
create index lodge_memberships_user_status_idx on public.lodge_memberships(user_id, status);

insert into public.lodge_memberships(lodge_id, user_id, membership_role, assigned_by)
select p.lodge_id, p.user_id, p.role::text, p.user_id
from public.profiles p
where p.role in ('LODGE_OWNER', 'RECEPTIONIST') and p.lodge_id is not null
on conflict (lodge_id, user_id) do nothing;

create table public.permissions (
  permission_key text primary key check (permission_key ~ '^[a-z][a-z0-9_.-]{1,100}$'),
  description text not null check (length(trim(description)) between 1 and 300)
);

create table public.role_permissions (
  role public.portal_role not null,
  permission_key text not null references public.permissions(permission_key) on delete cascade,
  primary key (role, permission_key)
);

create table public.user_permissions (
  user_id uuid not null references public.profiles(user_id) on delete cascade,
  permission_key text not null references public.permissions(permission_key) on delete cascade,
  granted_by uuid not null references public.profiles(user_id),
  reason text not null check (length(trim(reason)) between 3 and 500),
  created_at timestamptz not null default now(),
  primary key (user_id, permission_key)
);

insert into public.permissions(permission_key, description) values
  ('admin.platform.read', 'Read administrative platform metadata'),
  ('admin.users.manage', 'Manage non-administrator account status'),
  ('admin.applications.review', 'Review lodge-owner applications'),
  ('admin.settings.manage', 'Change audited application settings'),
  ('admin.announcements.manage', 'Create and manage platform announcements'),
  ('government.accounts.manage', 'Provision verified government accounts'),
  ('tra.accounts.manage', 'Provision verified TRA accounts'),
  ('lodge.staff.manage', 'Manage receptionist access for owned lodges');

insert into public.role_permissions(role, permission_key)
select 'SYSTEM_ADMIN', permission_key from public.permissions;
insert into public.role_permissions(role, permission_key) values
  ('LODGE_OWNER', 'lodge.staff.manage');

create table public.user_invitations (
  id uuid primary key default gen_random_uuid(),
  auth_user_id uuid references auth.users(id),
  email text not null,
  intended_role public.portal_role not null check (intended_role <> 'SYSTEM_ADMIN'),
  lodge_id uuid references public.lodges(id),
  created_by uuid not null references public.profiles(user_id),
  status text not null default 'PENDING' check (status in ('PENDING', 'ACCEPTED', 'EXPIRED', 'REVOKED', 'FAILED')),
  idempotency_key uuid not null unique,
  request_fingerprint text not null check (request_fingerprint ~ '^[0-9a-f]{64}$'),
  expires_at timestamptz not null,
  accepted_at timestamptz,
  created_at timestamptz not null default now(),
  check (intended_role <> 'RECEPTIONIST' or lodge_id is not null)
);
create index user_invitations_email_status_idx on public.user_invitations(lower(email), status);

create table public.owner_registration_applications (
  id uuid primary key default gen_random_uuid(),
  applicant_id uuid not null references public.profiles(user_id) on delete cascade unique,
  owner_name text not null check (length(trim(owner_name)) between 2 and 200),
  email text not null,
  phone text not null check (length(trim(phone)) between 5 and 32),
  lodge_name text not null check (length(trim(lodge_name)) between 2 and 200),
  region text not null,
  district text not null,
  council text not null,
  ward text not null,
  street text,
  tin text not null check (tin ~ '^[0-9]{3}-[0-9]{3}-[0-9]{3}$'),
  license_no text not null check (length(trim(license_no)) between 2 and 100),
  status text not null default 'PENDING_VERIFICATION'
    check (status in ('PENDING_VERIFICATION', 'PENDING_APPROVAL', 'NEEDS_CORRECTION', 'APPROVED', 'REJECTED')),
  request_id uuid not null unique,
  submitted_at timestamptz,
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  review_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index owner_applications_tin_pending_unique on public.owner_registration_applications(tin)
where status in ('PENDING_VERIFICATION', 'PENDING_APPROVAL', 'NEEDS_CORRECTION', 'APPROVED');
create unique index owner_applications_license_pending_unique on public.owner_registration_applications(license_no)
where status in ('PENDING_VERIFICATION', 'PENDING_APPROVAL', 'NEEDS_CORRECTION', 'APPROVED');

create table public.business_verification_documents (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references public.owner_registration_applications(id) on delete cascade,
  applicant_id uuid not null references public.profiles(user_id) on delete cascade,
  document_kind text not null check (document_kind in ('BUSINESS_LICENSE', 'TIN_CERTIFICATE', 'OWNER_ID', 'OTHER')),
  bucket_id text not null default 'owner-registration-documents'
    check (bucket_id = 'owner-registration-documents'),
  object_name text not null unique,
  verification_status text not null default 'PENDING' check (verification_status in ('PENDING', 'VERIFIED', 'REJECTED')),
  request_id uuid not null unique,
  verified_by uuid references auth.users(id),
  verified_at timestamptz,
  created_at timestamptz not null default now()
);
create index business_documents_application_idx on public.business_verification_documents(application_id, verification_status);

create table public.approval_history (
  id bigint generated always as identity primary key,
  application_id uuid not null references public.owner_registration_applications(id),
  actor_id uuid not null references public.profiles(user_id),
  old_status text,
  new_status text not null,
  reason text not null,
  created_at timestamptz not null default now()
);

create table public.account_suspension_history (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(user_id),
  actor_id uuid not null references public.profiles(user_id),
  old_status text not null,
  new_status text not null,
  reason text not null check (length(trim(reason)) between 3 and 500),
  created_at timestamptz not null default now()
);

create table public.application_settings (
  setting_key text primary key check (setting_key ~ '^[a-z][a-z0-9_.-]{1,100}$'),
  setting_value jsonb not null,
  updated_by uuid references public.profiles(user_id),
  updated_at timestamptz not null default now()
);

insert into public.application_settings(setting_key, setting_value) values
  ('app_name', '"LodgeLedger TZ"'::jsonb),
  ('support_email', '""'::jsonb),
  ('default_language', '"en"'::jsonb),
  ('supported_languages', '["en","sw"]'::jsonb),
  ('maintenance_mode', 'false'::jsonb),
  ('public_registration_enabled', 'false'::jsonb),
  ('owner_registration_enabled', 'true'::jsonb),
  ('session_max_age_minutes', '60'::jsonb);

create table public.feature_flags (
  flag_key text primary key check (flag_key ~ '^[a-z][a-z0-9_.-]{1,100}$'),
  enabled boolean not null default false,
  description text not null,
  updated_by uuid references public.profiles(user_id),
  updated_at timestamptz not null default now()
);

create table public.platform_announcements (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(trim(title)) between 1 and 200),
  body text not null check (length(trim(body)) between 1 and 5000),
  audience text not null check (audience in ('ALL', 'LODGE_OWNER', 'RECEPTIONIST', 'COUNCIL_OFFICER', 'TRA_OFFICER')),
  active boolean not null default true,
  starts_at timestamptz not null default now(),
  ends_at timestamptz,
  created_by uuid not null references public.profiles(user_id),
  created_at timestamptz not null default now(),
  check (ends_at is null or ends_at > starts_at)
);

create table public.notification_templates (
  template_key text primary key check (template_key ~ '^[a-z][a-z0-9_.-]{1,100}$'),
  subject text not null,
  body text not null,
  updated_by uuid references public.profiles(user_id),
  updated_at timestamptz not null default now()
);

create table public.system_health_events (
  id bigint generated always as identity primary key,
  component text not null check (component in ('DATABASE', 'EDGE_FUNCTION', 'AUTH', 'STORAGE', 'INTEGRATION')),
  component_name text not null,
  status text not null check (status in ('OK', 'DEGRADED', 'ERROR', 'UNKNOWN')),
  details jsonb not null default '{}'::jsonb,
  checked_at timestamptz not null default now()
);
create index system_health_events_component_idx on public.system_health_events(component, component_name, checked_at desc);

create table public.administrative_audit_logs (
  id bigint generated always as identity primary key,
  actor_id uuid not null references public.profiles(user_id),
  action text not null check (length(trim(action)) between 1 and 120),
  target_type text not null check (length(trim(target_type)) between 1 and 80),
  target_id text,
  reason text not null check (length(trim(reason)) between 3 and 500),
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index administrative_audit_logs_created_idx on public.administrative_audit_logs(created_at desc);
create index administrative_audit_logs_target_idx on public.administrative_audit_logs(target_type, target_id, created_at desc);

create table public.system_admin_grant_requests (
  id uuid primary key default gen_random_uuid(),
  target_user_id uuid not null references public.profiles(user_id),
  requested_by uuid not null references public.profiles(user_id),
  approved_by uuid references public.profiles(user_id),
  reason text not null check (length(trim(reason)) between 10 and 500),
  status text not null default 'PENDING' check (status in ('PENDING', 'APPROVED', 'REJECTED')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  check (approved_by is null or approved_by <> requested_by)
);

create table public.bootstrap_records (
  singleton boolean primary key default true check (singleton),
  system_admin_user_id uuid not null references public.profiles(user_id),
  created_at timestamptz not null default now()
);

create table private.owner_registration_attempts (
  id bigint generated always as identity primary key,
  email_hash text not null check (email_hash ~ '^[0-9a-f]{64}$'),
  network_hash text not null check (network_hash ~ '^[0-9a-f]{64}$'),
  attempted_at timestamptz not null default now()
);
create index owner_registration_attempts_email_time_idx on private.owner_registration_attempts(email_hash, attempted_at desc);
create index owner_registration_attempts_network_time_idx on private.owner_registration_attempts(network_hash, attempted_at desc);
create index owner_registration_attempts_time_idx on private.owner_registration_attempts(attempted_at);
revoke all on private.owner_registration_attempts from public, anon, authenticated;

create or replace function public.consume_owner_registration_limit(p_email_hash text, p_network_hash text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email_count integer;
  v_network_count integer;
begin
  if p_email_hash !~ '^[0-9a-f]{64}$' or p_network_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'Invalid rate limit subject';
  end if;
  perform pg_advisory_xact_lock(hashtext('email:' || p_email_hash));
  perform pg_advisory_xact_lock(hashtext('network:' || p_network_hash));
  delete from private.owner_registration_attempts
  where attempted_at < now() - interval '24 hours';
  select count(*) into v_email_count
  from private.owner_registration_attempts
  where email_hash = p_email_hash and attempted_at > now() - interval '24 hours';
  select count(*) into v_network_count
  from private.owner_registration_attempts
  where network_hash = p_network_hash and attempted_at > now() - interval '1 hour';
  insert into private.owner_registration_attempts(email_hash, network_hash)
  values (p_email_hash, p_network_hash);
  return v_email_count < 3 and v_network_count < 10;
end
$$;
revoke all on function public.consume_owner_registration_limit(text, text) from public, anon, authenticated;
grant execute on function public.consume_owner_registration_limit(text, text) to service_role;

create or replace function private.is_active_system_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles p
    where p.user_id = auth.uid()
      and p.role = 'SYSTEM_ADMIN'
      and p.account_status = 'ACTIVE'
      and coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
  )
$$;

create or replace function private.jurisdiction_contains(p_target uuid, p_assigned uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  with recursive ancestors(id, parent_id) as (
    select j.id, j.parent_id
    from public.geographic_jurisdictions j
    where j.id = p_target and j.active
    union
    select parent.id, parent.parent_id
    from public.geographic_jurisdictions parent
    join ancestors child on child.parent_id = parent.id
    where parent.active
  )
  select exists (select 1 from ancestors where id = p_assigned)
$$;

create or replace function private.allowed(p_lodge uuid, p_roles public.portal_role[])
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profiles p
    join public.lodges l on l.id = p_lodge and l.status = 'ACTIVE'
    where p.user_id = auth.uid()
      and p.role = any(p_roles)
      and p.account_status = 'ACTIVE'
      and (
        (
          p.role in ('RECEPTIONIST', 'LODGE_OWNER')
          and exists (
            select 1 from public.lodge_memberships m
            where m.lodge_id = l.id and m.user_id = p.user_id
              and m.status = 'ACTIVE' and m.membership_role = p.role::text
          )
        )
        or (
          p.role = 'COUNCIL_OFFICER'
          and exists (
            select 1
            from public.government_officer_assignments a
            join public.government_institutions i on i.id = a.institution_id and i.active and i.verified
            where a.user_id = p.user_id and a.active
              and l.jurisdiction_id is not null
              and private.jurisdiction_contains(l.jurisdiction_id, a.jurisdiction_id)
          )
        )
        or (
          p.role = 'TRA_OFFICER'
          and exists (
            select 1
            from public.tra_officer_assignments a
            join public.tra_offices o on o.id = a.office_id and o.active
            where a.user_id = p.user_id and a.active
              and a.jurisdiction_id is not null
              and l.jurisdiction_id is not null
              and private.jurisdiction_contains(l.jurisdiction_id, a.jurisdiction_id)
          )
        )
      )
  )
$$;

create or replace function private.has_permission(p_permission text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profiles p
    where p.user_id = auth.uid() and p.account_status = 'ACTIVE'
        and (p.role <> 'SYSTEM_ADMIN' or coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2')
      and (
        exists (select 1 from public.role_permissions rp where rp.role = p.role and rp.permission_key = p_permission)
        or exists (select 1 from public.user_permissions up where up.user_id = p.user_id and up.permission_key = p_permission)
      )
  )
$$;

create or replace function public.assert_admin_mfa()
returns boolean
language plpgsql
stable
security invoker
set search_path = ''
as $$
begin
  if not private.is_active_system_admin() then
    raise exception 'Active system administrator with MFA is required' using errcode = '42501';
  end if;
  return true;
end
$$;

create or replace function public.assert_lodge_owner(p_lodge uuid)
returns boolean
language plpgsql
stable
security invoker
set search_path = ''
as $$
begin
  if not private.allowed(p_lodge, array['LODGE_OWNER']::public.portal_role[]) then
    raise exception 'Active lodge owner membership is required' using errcode = '42501';
  end if;
  return true;
end
$$;

create or replace function private.prevent_admin_audit_mutation()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'Administrative audit records are immutable';
end
$$;

create trigger administrative_audit_immutable
before update or delete on public.administrative_audit_logs
for each row execute function private.prevent_admin_audit_mutation();

create or replace function private.protect_last_active_system_admin()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.role = 'SYSTEM_ADMIN' and old.account_status = 'ACTIVE'
     and (tg_op = 'DELETE' or new.role <> 'SYSTEM_ADMIN' or new.account_status <> 'ACTIVE')
     and (select count(*) from public.profiles p
          where p.role = 'SYSTEM_ADMIN' and p.account_status = 'ACTIVE') <= 1 then
    raise exception 'Cannot remove or suspend the last active system administrator';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end
$$;

create trigger profiles_protect_last_admin
before update or delete on public.profiles
for each row execute function private.protect_last_active_system_admin();

alter table public.profiles enable row level security;
create policy system_admin_profiles_read on public.profiles
for select to authenticated using (private.is_active_system_admin());

alter table public.geographic_jurisdictions enable row level security;
alter table public.government_institutions enable row level security;
alter table public.government_officer_assignments enable row level security;
alter table public.tra_offices enable row level security;
alter table public.tra_officer_assignments enable row level security;
alter table public.lodge_ownership enable row level security;
alter table public.lodge_memberships enable row level security;
alter table public.permissions enable row level security;
alter table public.role_permissions enable row level security;
alter table public.user_permissions enable row level security;
alter table public.user_invitations enable row level security;
alter table public.owner_registration_applications enable row level security;
alter table public.business_verification_documents enable row level security;
alter table public.approval_history enable row level security;
alter table public.account_suspension_history enable row level security;
alter table public.application_settings enable row level security;
alter table public.feature_flags enable row level security;
alter table public.platform_announcements enable row level security;
alter table public.notification_templates enable row level security;
alter table public.system_health_events enable row level security;
alter table public.administrative_audit_logs enable row level security;
alter table public.system_admin_grant_requests enable row level security;
alter table public.bootstrap_records enable row level security;

revoke all on public.geographic_jurisdictions, public.government_institutions,
  public.government_officer_assignments, public.tra_offices, public.tra_officer_assignments,
  public.lodge_ownership, public.lodge_memberships, public.permissions, public.role_permissions,
  public.user_permissions, public.user_invitations, public.owner_registration_applications,
  public.business_verification_documents, public.approval_history, public.account_suspension_history,
  public.application_settings, public.feature_flags, public.platform_announcements,
  public.notification_templates, public.system_health_events, public.administrative_audit_logs,
  public.system_admin_grant_requests, public.bootstrap_records
from public, anon, authenticated;

grant select on public.profiles, public.geographic_jurisdictions, public.government_institutions,
  public.government_officer_assignments, public.tra_offices, public.tra_officer_assignments,
  public.lodge_ownership, public.lodge_memberships, public.permissions, public.role_permissions,
  public.user_permissions, public.user_invitations, public.owner_registration_applications,
  public.business_verification_documents, public.approval_history, public.account_suspension_history,
  public.application_settings, public.feature_flags, public.platform_announcements,
  public.notification_templates, public.system_health_events, public.administrative_audit_logs,
  public.system_admin_grant_requests to authenticated;
grant select (status, jurisdiction_id) on public.lodges to authenticated;

create policy jurisdictions_admin_read on public.geographic_jurisdictions
for select to authenticated using (private.is_active_system_admin());
create policy jurisdictions_active_authenticated_read on public.geographic_jurisdictions
for select to authenticated using (active);
create policy lodges_admin_read on public.lodges
for select to authenticated using (private.is_active_system_admin());
create policy institutions_admin_read on public.government_institutions
for select to authenticated using (private.is_active_system_admin());
create policy government_assignments_scoped_read on public.government_officer_assignments
for select to authenticated using (user_id = auth.uid() or private.is_active_system_admin());
create policy tra_offices_admin_read on public.tra_offices
for select to authenticated using (private.is_active_system_admin());
create policy tra_assignments_scoped_read on public.tra_officer_assignments
for select to authenticated using (user_id = auth.uid() or private.is_active_system_admin());
create policy lodge_ownership_scoped_read on public.lodge_ownership
for select to authenticated using (owner_user_id = auth.uid() or private.is_active_system_admin());
create policy lodge_memberships_scoped_read on public.lodge_memberships
for select to authenticated using (user_id = auth.uid() or private.is_active_system_admin());
create policy permissions_admin_read on public.permissions
for select to authenticated using (private.is_active_system_admin());
create policy role_permissions_admin_read on public.role_permissions
for select to authenticated using (private.is_active_system_admin());
create policy user_permissions_scoped_read on public.user_permissions
for select to authenticated using (user_id = auth.uid() or private.is_active_system_admin());
create policy invitations_scoped_read on public.user_invitations
for select to authenticated using (created_by = auth.uid() or private.is_active_system_admin());
create policy owner_applications_scoped_read on public.owner_registration_applications
for select to authenticated using (applicant_id = auth.uid() or private.is_active_system_admin());
create policy business_documents_scoped_read on public.business_verification_documents
for select to authenticated using (applicant_id = auth.uid() or private.is_active_system_admin());
create policy approval_history_scoped_read on public.approval_history
for select to authenticated using (
  private.is_active_system_admin()
  or exists (
    select 1 from public.owner_registration_applications a
    where a.id = application_id and a.applicant_id = auth.uid()
  )
);
create or replace function private.can_delete_unregistered_owner_document(p_bucket text, p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null
    and p_bucket = 'owner-registration-documents'
    and (storage.foldername(p_name))[1] = auth.uid()::text
    and exists (
      select 1 from public.profiles p
      where p.user_id = auth.uid() and p.role = 'LODGE_OWNER'
        and p.account_status in ('PENDING_VERIFICATION', 'PENDING_APPROVAL')
    )
    and exists (
      select 1 from storage.objects o
      where o.bucket_id = p_bucket and o.name = p_name
    )
    and not exists (
      select 1 from public.business_verification_documents d
      where d.bucket_id = p_bucket and d.object_name = p_name
    )
$$;
create policy owner_registration_documents_delete on storage.objects
for delete to authenticated
using (private.can_delete_unregistered_owner_document(bucket_id, name));
create policy account_suspension_admin_read on public.account_suspension_history
for select to authenticated using (private.is_active_system_admin());
create policy application_settings_admin_read on public.application_settings
for select to authenticated using (private.is_active_system_admin());
create policy feature_flags_admin_read on public.feature_flags
for select to authenticated using (private.is_active_system_admin());
create policy announcements_admin_read on public.platform_announcements
for select to authenticated using (private.is_active_system_admin());
create policy notification_templates_admin_read on public.notification_templates
for select to authenticated using (private.is_active_system_admin());
create policy health_admin_read on public.system_health_events
for select to authenticated using (private.is_active_system_admin());
create policy integrations_admin_read on public.integration_events
for select to authenticated using (private.is_active_system_admin());
create policy administrative_audit_admin_read on public.administrative_audit_logs
for select to authenticated using (private.is_active_system_admin());
create policy admin_grants_admin_read on public.system_admin_grant_requests
for select to authenticated using (private.is_active_system_admin());

revoke all on function private.is_active_system_admin() from public, anon;
revoke all on function private.jurisdiction_contains(uuid, uuid) from public, anon;
revoke all on function private.has_permission(text) from public, anon;
revoke all on function private.can_delete_unregistered_owner_document(text, text) from public, anon;
revoke all on function public.assert_admin_mfa() from public, anon;
revoke all on function public.assert_lodge_owner(uuid) from public, anon;
grant usage on schema private to authenticated, service_role;
grant execute on function private.is_active_system_admin() to authenticated;
grant execute on function private.jurisdiction_contains(uuid, uuid) to authenticated;
grant execute on function private.has_permission(text) to authenticated;
grant execute on function private.can_delete_unregistered_owner_document(text, text) to authenticated;
grant execute on function public.assert_admin_mfa() to authenticated;
grant execute on function public.assert_lodge_owner(uuid) to authenticated;

insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values (
  'owner-registration-documents',
  'owner-registration-documents',
  false,
  10485760,
  array['application/pdf', 'image/png', 'image/jpeg']
)
on conflict (id) do update
set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

create policy owner_registration_documents_insert on storage.objects
for insert to authenticated
with check (
  bucket_id = 'owner-registration-documents'
  and (storage.foldername(name))[1] = auth.uid()::text
  and exists (
    select 1 from public.profiles p
    where p.user_id = auth.uid() and p.role = 'LODGE_OWNER'
      and p.account_status in ('PENDING_VERIFICATION', 'PENDING_APPROVAL')
  )
);
create policy owner_registration_documents_read on storage.objects
for select to authenticated
using (
  bucket_id = 'owner-registration-documents'
  and (
    (storage.foldername(name))[1] = auth.uid()::text
    or private.is_active_system_admin()
  )
);

create or replace function public.bootstrap_system_admin(p_user_id uuid, p_email text, p_full_name text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_existing public.profiles;
begin
  if p_user_id is null or nullif(trim(p_email), '') is null or nullif(trim(p_full_name), '') is null then
    raise exception 'Administrator identity details are required';
  end if;

  perform pg_advisory_xact_lock(hashtext('lodgeledger_system_admin_bootstrap'));
  if not exists (
    select 1 from auth.users u
    where u.id = p_user_id
      and lower(u.email) = lower(trim(p_email))
      and u.email_confirmed_at is not null
  ) then
    raise exception 'The supplied administrator email must match a verified Auth identity';
  end if;
  select * into v_existing from public.profiles where user_id = p_user_id;
  if found and v_existing.role = 'SYSTEM_ADMIN' then
    return p_user_id;
  elsif found then
    raise exception 'User already has a different assigned role';
  end if;
  if exists (select 1 from public.bootstrap_records where singleton) then
    raise exception 'System administrator bootstrap has already been completed';
  end if;
  if not exists (select 1 from auth.users where id = p_user_id) then
    raise exception 'The invited Auth user does not exist';
  end if;

  insert into public.profiles(user_id, role, account_status, email, email_verified, full_name)
  values (p_user_id, 'SYSTEM_ADMIN', 'ACTIVE', lower(trim(p_email)), true, trim(p_full_name));
  insert into public.bootstrap_records(singleton, system_admin_user_id)
  values (true, p_user_id);
  insert into public.administrative_audit_logs(actor_id, action, target_type, target_id, reason)
  values (p_user_id, 'SYSTEM_ADMIN_BOOTSTRAPPED', 'profile', p_user_id::text, 'One-time secure administrator bootstrap');
  return p_user_id;
end
$$;

revoke all on function public.bootstrap_system_admin(uuid, text, text) from public, anon, authenticated;
grant execute on function public.bootstrap_system_admin(uuid, text, text) to service_role;
revoke all on public.bootstrap_records from public, anon, authenticated, service_role;

create or replace function public.submit_owner_application(
  p_owner_name text,
  p_phone text,
  p_lodge_name text,
  p_region text,
  p_district text,
  p_council text,
  p_ward text,
  p_street text,
  p_tin text,
  p_license_no text,
  p_request uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email text;
  v_confirmed_at timestamptz;
  v_profile public.profiles;
  v_application public.owner_registration_applications;
  v_id uuid;
begin
  if auth.uid() is null or p_request is null then
    raise exception 'Sign in and provide an idempotency key';
  end if;
  select lower(u.email), u.email_confirmed_at
  into v_email, v_confirmed_at
  from auth.users u where u.id = auth.uid();
  if v_confirmed_at is null or v_email is null then
    raise exception 'Verify the account email before submitting a lodge application';
  end if;
  select * into v_profile from public.profiles where user_id = auth.uid();
  if found and (v_profile.role <> 'LODGE_OWNER' or v_profile.account_status not in ('PENDING_VERIFICATION', 'PENDING_APPROVAL')) then
    raise exception 'This account cannot submit an owner application';
  end if;

  select * into v_application
  from public.owner_registration_applications where request_id = p_request;
  if found then
    if v_application.applicant_id = auth.uid()
       and v_application.email = v_email
       and v_application.lodge_name = trim(p_lodge_name) then
      return v_application.id;
    end if;
    raise exception 'Request id was already used';
  end if;

  select * into v_application
  from public.owner_registration_applications
  where applicant_id = auth.uid() for update;
  if found then
    if v_application.status not in ('PENDING_VERIFICATION', 'NEEDS_CORRECTION') then
      raise exception 'An owner application already exists for this account';
    end if;
    update public.owner_registration_applications
    set owner_name = trim(p_owner_name), email = v_email, phone = trim(p_phone),
        lodge_name = trim(p_lodge_name), region = trim(p_region), district = trim(p_district),
        council = trim(p_council), ward = trim(p_ward), street = nullif(trim(p_street), ''),
        tin = trim(p_tin), license_no = trim(p_license_no),
        status = 'PENDING_APPROVAL', request_id = p_request,
        submitted_at = now(), reviewed_by = null, reviewed_at = null, review_reason = null,
        updated_at = now()
    where id = v_application.id
    returning id into v_id;
    update public.business_verification_documents
    set verification_status = 'PENDING', verified_by = null, verified_at = null
    where application_id = v_application.id;
  else
    insert into public.profiles(user_id, role, account_status, email, email_verified, full_name, phone)
    values (auth.uid(), 'LODGE_OWNER', 'PENDING_APPROVAL', v_email, true, trim(p_owner_name), trim(p_phone));
    insert into public.owner_registration_applications(
      applicant_id, owner_name, email, phone, lodge_name, region, district, council,
      ward, street, tin, license_no, status, request_id, submitted_at
    )
    values (
      auth.uid(), trim(p_owner_name), v_email, trim(p_phone), trim(p_lodge_name),
      trim(p_region), trim(p_district), trim(p_council), trim(p_ward),
      nullif(trim(p_street), ''), trim(p_tin), trim(p_license_no),
      'PENDING_APPROVAL', p_request, now()
    )
    returning id into v_id;
  end if;
  update public.profiles
  set account_status = 'PENDING_APPROVAL', email = v_email, email_verified = true,
      full_name = trim(p_owner_name), phone = trim(p_phone), updated_at = now()
  where user_id = auth.uid() and role = 'LODGE_OWNER';
  return v_id;
end
$$;

create or replace function public.register_business_document(
  p_application uuid,
  p_document_kind text,
  p_object_name text,
  p_request uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_application public.owner_registration_applications;
  v_existing public.business_verification_documents;
  v_id uuid;
begin
  if auth.uid() is null or p_request is null
     or p_document_kind not in ('BUSINESS_LICENSE', 'TIN_CERTIFICATE', 'OWNER_ID', 'OTHER')
     or (storage.foldername(p_object_name))[1] <> auth.uid()::text then
    raise exception 'Invalid document registration';
  end if;
  select * into v_application from public.owner_registration_applications
  where id = p_application and applicant_id = auth.uid() for update;
  if not found or v_application.status not in ('PENDING_APPROVAL', 'NEEDS_CORRECTION') then
    raise exception 'No editable owner application was found';
  end if;
  if not exists (
    select 1 from public.profiles p
    where p.user_id = auth.uid() and p.role = 'LODGE_OWNER'
      and p.account_status = 'PENDING_APPROVAL' and p.email_verified
  ) then
    raise exception 'An active application owner with a verified email is required';
  end if;
  if not exists (
    select 1 from storage.objects
    where bucket_id = 'owner-registration-documents' and name = p_object_name
  ) then
    raise exception 'Upload the private document before registering it';
  end if;
  select * into v_existing from public.business_verification_documents where request_id = p_request;
  if found then
    if v_existing.applicant_id = auth.uid()
       and v_existing.application_id = p_application
       and v_existing.object_name = p_object_name then
      return v_existing.id;
    end if;
    raise exception 'Request id was already used';
  end if;
  insert into public.business_verification_documents(
    application_id, applicant_id, document_kind, object_name, request_id
  )
  values (p_application, auth.uid(), p_document_kind, p_object_name, p_request)
  returning id into v_id;
  return v_id;
end
$$;

create or replace function public.admin_review_business_document(
  p_document_id uuid,
  p_status text,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.is_active_system_admin() then
    raise exception 'Active system administrator with MFA is required' using errcode = '42501';
  end if;
  if p_status not in ('VERIFIED', 'REJECTED') or nullif(trim(p_reason), '') is null then
    raise exception 'A valid document decision and audit reason are required';
  end if;
  update public.business_verification_documents
  set verification_status = p_status, verified_by = auth.uid(), verified_at = now()
  where id = p_document_id;
  if not found then raise exception 'Business document not found'; end if;
  insert into public.administrative_audit_logs(actor_id, action, target_type, target_id, reason)
  values (auth.uid(), 'BUSINESS_DOCUMENT_' || p_status, 'business_document', p_document_id::text, trim(p_reason));
end
$$;

create or replace function public.admin_dashboard()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.is_active_system_admin() then
    raise exception 'Active system administrator with MFA is required' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'total_lodges', (select count(*) from public.lodges),
    'active_lodges', (select count(*) from public.lodges where status = 'ACTIVE'),
    'pending_owner_applications', (select count(*) from public.owner_registration_applications where status in ('PENDING_VERIFICATION', 'PENDING_APPROVAL', 'NEEDS_CORRECTION')),
    'total_users', (select count(*) from public.profiles),
    'active_users', (select count(*) from public.profiles where account_status = 'ACTIVE'),
    'suspended_accounts', (select count(*) from public.profiles where account_status = 'SUSPENDED'),
    'government_accounts', (select count(*) from public.profiles where role = 'COUNCIL_OFFICER'),
    'tra_accounts', (select count(*) from public.profiles where role = 'TRA_OFFICER'),
    'lodge_owners', (select count(*) from public.profiles where role = 'LODGE_OWNER'),
    'receptionists', (select count(*) from public.profiles where role = 'RECEPTIONIST'),
    'database_health', 'ok',
    'edge_function_health', coalesce(
      (select jsonb_agg(jsonb_build_object('component', component_name, 'status', status, 'checked_at', checked_at)
        order by checked_at desc)
       from public.system_health_events
       where component = 'EDGE_FUNCTION'
         and checked_at > now() - interval '24 hours'),
      '[]'::jsonb
    ),
    'integration_status', coalesce(
      (select jsonb_agg(jsonb_build_object('provider', provider, 'status', status)
        order by provider, created_at desc)
       from (
         select distinct on (provider) provider, status, created_at
         from public.integration_events
         order by provider, created_at desc
       ) latest),
      '[]'::jsonb
    ),
    'recent_activity', coalesce(
      (select jsonb_agg(jsonb_build_object(
        'action', action, 'target_type', target_type, 'target_id', target_id,
        'actor_id', actor_id, 'created_at', created_at
      ) order by created_at desc)
       from (
         select action, target_type, target_id, actor_id, created_at
         from public.administrative_audit_logs
         order by created_at desc limit 10
       ) recent),
      '[]'::jsonb
    )
  );
end
$$;

create or replace function public.admin_set_account_status(
  p_user_id uuid,
  p_status text,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old_status text;
begin
  if not private.is_active_system_admin() then
    raise exception 'Active system administrator with MFA is required' using errcode = '42501';
  end if;
  if p_status not in ('ACTIVE', 'SUSPENDED', 'DISABLED', 'REJECTED')
     or nullif(trim(p_reason), '') is null then
    raise exception 'A valid account status and audit reason are required';
  end if;
  select account_status into v_old_status
  from public.profiles where user_id = p_user_id for update;
  if not found then raise exception 'User not found'; end if;
  if p_status = 'ACTIVE' and not exists (
    select 1 from public.profiles p
    where p.user_id = p_user_id and p.email_verified
  ) then
    raise exception 'The account email must be verified before activation';
  end if;
  if v_old_status = p_status then return; end if;

  update public.profiles set account_status = p_status, updated_at = now()
  where user_id = p_user_id;
  insert into public.account_suspension_history(user_id, actor_id, old_status, new_status, reason)
  values (p_user_id, auth.uid(), v_old_status, p_status, trim(p_reason));
  insert into public.administrative_audit_logs(actor_id, action, target_type, target_id, reason)
  values (auth.uid(), 'ACCOUNT_STATUS_CHANGED', 'profile', p_user_id::text, trim(p_reason));
end
$$;

create or replace function public.review_owner_application(
  p_application_id uuid,
  p_decision text,
  p_reason text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_application public.owner_registration_applications;
  v_lodge_id uuid;
  v_jurisdiction_id uuid;
begin
  if not private.is_active_system_admin() then
    raise exception 'Active system administrator with MFA is required' using errcode = '42501';
  end if;
  if p_decision not in ('APPROVE', 'REJECT', 'NEEDS_CORRECTION')
     or nullif(trim(p_reason), '') is null then
    raise exception 'A valid decision and audit reason are required';
  end if;
  select * into v_application
  from public.owner_registration_applications
  where id = p_application_id for update;
  if not found then raise exception 'Owner application not found'; end if;
  if v_application.status not in ('PENDING_VERIFICATION', 'PENDING_APPROVAL', 'NEEDS_CORRECTION') then
    raise exception 'Owner application is no longer reviewable';
  end if;

  if p_decision = 'APPROVE' then
    if not exists (
      select 1 from public.profiles p
      where p.user_id = v_application.applicant_id
        and p.role = 'LODGE_OWNER' and p.email_verified
        and p.account_status = 'PENDING_APPROVAL'
    ) then
      raise exception 'Owner email verification and pending account status are required';
    end if;
    if not exists (
      select 1 from public.business_verification_documents d
      where d.application_id = v_application.id and d.document_kind = 'BUSINESS_LICENSE'
        and d.verification_status = 'VERIFIED'
    ) or not exists (
      select 1 from public.business_verification_documents d
      where d.application_id = v_application.id and d.document_kind = 'TIN_CERTIFICATE'
        and d.verification_status = 'VERIFIED'
    ) then
      raise exception 'Business license and TIN documents must be verified before approval';
    end if;
    select ward.id into v_jurisdiction_id
    from public.geographic_jurisdictions ward
    join public.geographic_jurisdictions council
      on council.id = ward.parent_id and council.level = 'COUNCIL' and council.active
    join public.geographic_jurisdictions district
      on district.id = council.parent_id and district.level = 'DISTRICT' and district.active
    join public.geographic_jurisdictions region
      on region.id = district.parent_id and region.level = 'REGION' and region.active
    where ward.level = 'WARD' and ward.active
      and lower(region.name) = lower(v_application.region)
      and lower(district.name) = lower(v_application.district)
      and lower(council.name) = lower(v_application.council)
      and lower(ward.name) = lower(v_application.ward);
    if not found then
      raise exception 'The application location must match an active configured jurisdiction';
    end if;
    insert into public.lodges(
      name, owner_name, phone, region, district, council, ward, street, tin, license_no, status, jurisdiction_id
    )
    values (
      v_application.lodge_name, v_application.owner_name, v_application.phone,
      v_application.region, v_application.district, v_application.council, v_application.ward,
      v_application.street, v_application.tin, v_application.license_no, 'ACTIVE', v_jurisdiction_id
    ) returning id into v_lodge_id;
    update public.profiles
    set lodge_id = v_lodge_id, account_status = 'ACTIVE', email = lower(v_application.email),
        full_name = v_application.owner_name, phone = v_application.phone, updated_at = now()
    where user_id = v_application.applicant_id and role = 'LODGE_OWNER';
    if not found then raise exception 'Applicant does not have a pending owner account'; end if;
    insert into public.lodge_ownership(lodge_id, owner_user_id, status, verified_by, verified_at)
    values (v_lodge_id, v_application.applicant_id, 'ACTIVE', auth.uid(), now());
    insert into public.lodge_memberships(lodge_id, user_id, membership_role, assigned_by)
    values (v_lodge_id, v_application.applicant_id, 'LODGE_OWNER', auth.uid());
    update public.owner_registration_applications
    set status = 'APPROVED', reviewed_by = auth.uid(), reviewed_at = now(),
        review_reason = trim(p_reason), updated_at = now()
    where id = v_application.id;
  elsif p_decision = 'REJECT' then
    update public.owner_registration_applications
    set status = 'REJECTED', reviewed_by = auth.uid(), reviewed_at = now(),
        review_reason = trim(p_reason), updated_at = now()
    where id = v_application.id;
    update public.profiles set account_status = 'REJECTED', updated_at = now()
    where user_id = v_application.applicant_id;
  else
    update public.owner_registration_applications
    set status = 'NEEDS_CORRECTION', reviewed_by = auth.uid(), reviewed_at = now(),
        review_reason = trim(p_reason), updated_at = now()
    where id = v_application.id;
    update public.profiles set account_status = 'PENDING_APPROVAL', updated_at = now()
    where user_id = v_application.applicant_id;
  end if;

  insert into public.approval_history(application_id, actor_id, old_status, new_status, reason)
  values (
    v_application.id, auth.uid(), v_application.status,
    case p_decision when 'APPROVE' then 'APPROVED' when 'REJECT' then 'REJECTED' else 'NEEDS_CORRECTION' end,
    trim(p_reason)
  );
  insert into public.administrative_audit_logs(actor_id, action, target_type, target_id, reason)
  values (auth.uid(), 'OWNER_APPLICATION_' || p_decision, 'owner_application', v_application.id::text, trim(p_reason));
  return v_lodge_id;
end
$$;

create or replace function public.update_application_setting(p_key text, p_value jsonb, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_expected_type text;
begin
  if not private.is_active_system_admin() then
    raise exception 'Active system administrator with MFA is required' using errcode = '42501';
  end if;
  if nullif(trim(p_reason), '') is null then raise exception 'An audit reason is required'; end if;
  v_expected_type := case
    when p_key in ('app_name', 'support_email', 'default_language') then 'string'
    when p_key in ('maintenance_mode', 'public_registration_enabled', 'owner_registration_enabled') then 'boolean'
    when p_key = 'supported_languages' then 'array'
    when p_key = 'session_max_age_minutes' then 'number'
    else null
  end;
  if v_expected_type is null or jsonb_typeof(p_value) <> v_expected_type then
    raise exception 'Setting key or value type is not allowed';
  end if;
  if p_key = 'default_language' and p_value not in ('"en"'::jsonb, '"sw"'::jsonb) then
    raise exception 'Default language must be en or sw';
  end if;
  if p_key = 'session_max_age_minutes' and (p_value::text)::integer not between 5 and 1440 then
    raise exception 'Session age must be between 5 and 1440 minutes';
  end if;
  insert into public.application_settings(setting_key, setting_value, updated_by, updated_at)
  values (p_key, p_value, auth.uid(), now())
  on conflict (setting_key) do update
  set setting_value = excluded.setting_value, updated_by = excluded.updated_by, updated_at = excluded.updated_at;
  insert into public.administrative_audit_logs(actor_id, action, target_type, target_id, reason, details)
  values (auth.uid(), 'APPLICATION_SETTING_UPDATED', 'application_setting', p_key, trim(p_reason),
    jsonb_build_object('value', p_value));
end
$$;

create or replace function public.update_feature_flag(p_key text, p_enabled boolean, p_description text, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.is_active_system_admin() then
    raise exception 'Active system administrator with MFA is required' using errcode = '42501';
  end if;
  if p_key !~ '^[a-z][a-z0-9_.-]{1,100}$'
     or nullif(trim(p_description), '') is null or nullif(trim(p_reason), '') is null then
    raise exception 'Feature key, description and audit reason are required';
  end if;
  insert into public.feature_flags(flag_key, enabled, description, updated_by, updated_at)
  values (p_key, p_enabled, trim(p_description), auth.uid(), now())
  on conflict (flag_key) do update
  set enabled = excluded.enabled, description = excluded.description,
      updated_by = excluded.updated_by, updated_at = excluded.updated_at;
  insert into public.administrative_audit_logs(actor_id, action, target_type, target_id, reason)
  values (auth.uid(), 'FEATURE_FLAG_UPDATED', 'feature_flag', p_key, trim(p_reason));
end
$$;

create or replace function public.create_platform_announcement(
  p_title text, p_body text, p_audience text, p_starts_at timestamptz, p_ends_at timestamptz, p_reason text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if not private.is_active_system_admin() then
    raise exception 'Active system administrator with MFA is required' using errcode = '42501';
  end if;
  if nullif(trim(p_title), '') is null or nullif(trim(p_body), '') is null
     or p_audience not in ('ALL', 'LODGE_OWNER', 'RECEPTIONIST', 'COUNCIL_OFFICER', 'TRA_OFFICER')
     or nullif(trim(p_reason), '') is null then
    raise exception 'Announcement content, audience and audit reason are required';
  end if;
  insert into public.platform_announcements(title, body, audience, starts_at, ends_at, created_by)
  values (trim(p_title), trim(p_body), p_audience, coalesce(p_starts_at, now()), p_ends_at, auth.uid())
  returning id into v_id;
  insert into public.administrative_audit_logs(actor_id, action, target_type, target_id, reason)
  values (auth.uid(), 'PLATFORM_ANNOUNCEMENT_CREATED', 'announcement', v_id::text, trim(p_reason));
  return v_id;
end
$$;

create or replace function public.admin_create_jurisdiction(
  p_parent uuid, p_level text, p_name text, p_code text, p_reason text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_parent_level text;
  v_expected_parent_level text;
  v_id uuid;
begin
  if not private.is_active_system_admin() then
    raise exception 'Active system administrator with MFA is required' using errcode = '42501';
  end if;
  if p_level is null or p_level not in ('REGION', 'DISTRICT', 'COUNCIL', 'WARD')
     or nullif(trim(p_name), '') is null
     or length(trim(p_name)) > 120
     or (p_code is not null and length(trim(p_code)) > 120)
     or nullif(trim(p_reason), '') is null then
    raise exception 'A valid jurisdiction and audit reason are required';
  end if;
  if p_level = 'REGION' then
    if p_parent is not null then raise exception 'A region cannot have a parent'; end if;
  else
    if p_parent is null then raise exception 'A non-region jurisdiction requires a parent'; end if;
    select level into v_parent_level
    from public.geographic_jurisdictions
    where id = p_parent and active;
    if not found then
      raise exception 'Jurisdiction parent level is invalid or inactive';
    end if;
    v_expected_parent_level := case p_level
      when 'DISTRICT' then 'REGION'
      when 'COUNCIL' then 'DISTRICT'
      when 'WARD' then 'COUNCIL'
    end;
    if v_parent_level <> v_expected_parent_level then
      raise exception 'Jurisdiction parent level is invalid or inactive';
    end if;
  end if;
  insert into public.geographic_jurisdictions(parent_id, level, name, code)
  values (p_parent, p_level, trim(p_name), nullif(trim(p_code), ''))
  returning id into v_id;
  insert into public.administrative_audit_logs(actor_id, action, target_type, target_id, reason)
  values (auth.uid(), 'JURISDICTION_CREATED', 'jurisdiction', v_id::text, trim(p_reason));
  return v_id;
end
$$;

create or replace function public.admin_set_jurisdiction_active(
  p_jurisdiction uuid, p_active boolean, p_reason text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.is_active_system_admin() then
    raise exception 'Active system administrator with MFA is required' using errcode = '42501';
  end if;
  if p_active is null or nullif(trim(p_reason), '') is null then
    raise exception 'Jurisdiction status and audit reason are required';
  end if;
  update public.geographic_jurisdictions set active = p_active where id = p_jurisdiction;
  if not found then raise exception 'Jurisdiction not found'; end if;
  insert into public.administrative_audit_logs(actor_id, action, target_type, target_id, reason)
  values (auth.uid(), 'JURISDICTION_STATUS_CHANGED', 'jurisdiction', p_jurisdiction::text, trim(p_reason));
end
$$;

create or replace function public.admin_assign_lodge_jurisdiction(
  p_lodge uuid, p_jurisdiction uuid, p_reason text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.is_active_system_admin() then
    raise exception 'Active system administrator with MFA is required' using errcode = '42501';
  end if;
  if p_lodge is null or p_jurisdiction is null or nullif(trim(p_reason), '') is null then
    raise exception 'Lodge, jurisdiction and audit reason are required';
  end if;
  if not exists (
    select 1
    from public.lodges l
    join public.geographic_jurisdictions ward
      on ward.id = p_jurisdiction and ward.level = 'WARD' and ward.active
    join public.geographic_jurisdictions council
      on council.id = ward.parent_id and council.level = 'COUNCIL' and council.active
    join public.geographic_jurisdictions district
      on district.id = council.parent_id and district.level = 'DISTRICT' and district.active
    join public.geographic_jurisdictions region
      on region.id = district.parent_id and region.level = 'REGION' and region.active
    where l.id = p_lodge
      and lower(l.region) = lower(region.name)
      and lower(l.district) = lower(district.name)
      and lower(l.council) = lower(council.name)
      and lower(l.ward) = lower(ward.name)
  ) then
    raise exception 'The lodge location must match an active configured ward hierarchy';
  end if;
  update public.lodges set jurisdiction_id = p_jurisdiction where id = p_lodge;
  if not found then raise exception 'Lodge not found'; end if;
  insert into public.administrative_audit_logs(actor_id, action, target_type, target_id, reason)
  values (auth.uid(), 'LODGE_JURISDICTION_ASSIGNED', 'lodge', p_lodge::text, trim(p_reason));
end
$$;

create or replace function public.admin_create_government_institution(
  p_name text, p_type text, p_reason text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if not private.is_active_system_admin() then
    raise exception 'Active system administrator with MFA is required' using errcode = '42501';
  end if;
  if p_name is null or nullif(trim(p_name), '') is null or length(trim(p_name)) > 200
     or p_type is null or p_type not in ('REGIONAL', 'DISTRICT', 'COUNCIL', 'WARD', 'OTHER')
     or nullif(trim(p_reason), '') is null then
    raise exception 'Valid institution details and audit reason are required';
  end if;
  insert into public.government_institutions(name, institution_type, verified, active)
  values (trim(p_name), p_type, false, false)
  returning id into v_id;
  insert into public.administrative_audit_logs(actor_id, action, target_type, target_id, reason)
  values (auth.uid(), 'GOVERNMENT_INSTITUTION_CREATED', 'government_institution', v_id::text, trim(p_reason));
  return v_id;
end
$$;

create or replace function public.admin_verify_government_institution(
  p_institution uuid, p_verified boolean, p_active boolean, p_reason text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.is_active_system_admin() then
    raise exception 'Active system administrator with MFA is required' using errcode = '42501';
  end if;
  if p_verified is null or p_active is null or nullif(trim(p_reason), '') is null
     or (p_active and not p_verified) then
    raise exception 'Institution verification, status and audit reason are required';
  end if;
  update public.government_institutions
  set verified = p_verified, active = p_active,
      verified_by = case when p_verified then auth.uid() else null end,
      verified_at = case when p_verified then now() else null end
  where id = p_institution;
  if not found then raise exception 'Government institution not found'; end if;
  insert into public.administrative_audit_logs(actor_id, action, target_type, target_id, reason)
  values (auth.uid(), 'GOVERNMENT_INSTITUTION_STATUS_CHANGED', 'government_institution', p_institution::text, trim(p_reason));
end
$$;

create or replace function public.admin_create_tra_office(
  p_name text, p_region text, p_district text, p_reason text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if not private.is_active_system_admin() then
    raise exception 'Active system administrator with MFA is required' using errcode = '42501';
  end if;
  if p_name is null or nullif(trim(p_name), '') is null or length(trim(p_name)) > 200
     or p_region is null or nullif(trim(p_region), '') is null
     or p_reason is null or nullif(trim(p_reason), '') is null
     or not exists (
       select 1 from public.geographic_jurisdictions
       where level = 'REGION' and active and lower(name) = lower(trim(p_region))
     ) then
    raise exception 'A valid region, office name and audit reason are required';
  end if;
  insert into public.tra_offices(name, region, district, active)
  values (trim(p_name), trim(p_region), nullif(trim(p_district), ''), false)
  returning id into v_id;
  insert into public.administrative_audit_logs(actor_id, action, target_type, target_id, reason)
  values (auth.uid(), 'TRA_OFFICE_CREATED', 'tra_office', v_id::text, trim(p_reason));
  return v_id;
end
$$;

create or replace function public.admin_set_tra_office_active(
  p_office uuid, p_active boolean, p_reason text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not private.is_active_system_admin() then
    raise exception 'Active system administrator with MFA is required' using errcode = '42501';
  end if;
  if p_active is null or nullif(trim(p_reason), '') is null then
    raise exception 'TRA office status and audit reason are required';
  end if;
  update public.tra_offices o set active = p_active
  where o.id = p_office
    and (
      not p_active
      or exists (
        select 1 from public.geographic_jurisdictions j
        where j.level = 'REGION' and j.active and lower(j.name) = lower(o.region)
      )
    );
  if not found then raise exception 'TRA office not found'; end if;
  insert into public.administrative_audit_logs(actor_id, action, target_type, target_id, reason)
  values (auth.uid(), 'TRA_OFFICE_STATUS_CHANGED', 'tra_office', p_office::text, trim(p_reason));
end
$$;

create or replace function public.owner_set_staff_access(
  p_lodge uuid, p_user uuid, p_active boolean, p_reason text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null
     or not private.allowed(p_lodge, array['LODGE_OWNER']::public.portal_role[])
     or not private.has_permission('lodge.staff.manage') then
    raise exception 'Authorized lodge-owner permission is required' using errcode = '42501';
  end if;
  if p_active is null or nullif(trim(p_reason), '') is null then
    raise exception 'Staff access status and audit reason are required';
  end if;
  update public.lodge_memberships m
  set status = case when p_active then 'ACTIVE' else 'SUSPENDED' end,
      updated_at = now()
  where m.lodge_id = p_lodge and m.user_id = p_user
    and m.membership_role = 'RECEPTIONIST'
    and exists (
      select 1 from public.profiles p
      where p.user_id = p_user and p.role = 'RECEPTIONIST'
    );
  if not found then raise exception 'Receptionist membership not found'; end if;
  update public.staff_members
  set active = p_active, updated_at = now()
  where lodge_id = p_lodge and user_id = p_user;
  insert into public.administrative_audit_logs(actor_id, action, target_type, target_id, reason, details)
  values (
    auth.uid(), 'OWNER_STAFF_ACCESS_CHANGED', 'profile', p_user::text, trim(p_reason),
    jsonb_build_object('lodge_id', p_lodge, 'active', p_active)
  );
end
$$;

revoke all on function public.admin_dashboard() from public, anon;
revoke all on function public.admin_set_account_status(uuid, text, text) from public, anon;
revoke all on function public.review_owner_application(uuid, text, text) from public, anon;
revoke all on function public.update_application_setting(text, jsonb, text) from public, anon;
revoke all on function public.update_feature_flag(text, boolean, text, text) from public, anon;
revoke all on function public.create_platform_announcement(text, text, text, timestamptz, timestamptz, text) from public, anon;
revoke all on function public.submit_owner_application(text, text, text, text, text, text, text, text, text, text, uuid) from public, anon;
revoke all on function public.register_business_document(uuid, text, text, uuid) from public, anon;
revoke all on function public.admin_review_business_document(uuid, text, text) from public, anon;
revoke all on function public.admin_create_jurisdiction(uuid, text, text, text, text) from public, anon;
revoke all on function public.admin_set_jurisdiction_active(uuid, boolean, text) from public, anon;
revoke all on function public.admin_assign_lodge_jurisdiction(uuid, uuid, text) from public, anon;
revoke all on function public.admin_create_government_institution(text, text, text) from public, anon;
revoke all on function public.admin_verify_government_institution(uuid, boolean, boolean, text) from public, anon;
revoke all on function public.admin_create_tra_office(text, text, text, text) from public, anon;
revoke all on function public.admin_set_tra_office_active(uuid, boolean, text) from public, anon;
revoke all on function public.owner_set_staff_access(uuid, uuid, boolean, text) from public, anon;
grant execute on function public.admin_dashboard() to authenticated;
grant execute on function public.admin_set_account_status(uuid, text, text) to authenticated;
grant execute on function public.review_owner_application(uuid, text, text) to authenticated;
grant execute on function public.update_application_setting(text, jsonb, text) to authenticated;
grant execute on function public.update_feature_flag(text, boolean, text, text) to authenticated;
grant execute on function public.create_platform_announcement(text, text, text, timestamptz, timestamptz, text) to authenticated;
grant execute on function public.submit_owner_application(text, text, text, text, text, text, text, text, text, text, uuid) to authenticated;
grant execute on function public.register_business_document(uuid, text, text, uuid) to authenticated;
grant execute on function public.admin_review_business_document(uuid, text, text) to authenticated;
grant execute on function public.admin_create_jurisdiction(uuid, text, text, text, text) to authenticated;
grant execute on function public.admin_set_jurisdiction_active(uuid, boolean, text) to authenticated;
grant execute on function public.admin_assign_lodge_jurisdiction(uuid, uuid, text) to authenticated;
grant execute on function public.admin_create_government_institution(text, text, text) to authenticated;
grant execute on function public.admin_verify_government_institution(uuid, boolean, boolean, text) to authenticated;
grant execute on function public.admin_create_tra_office(text, text, text, text) to authenticated;
grant execute on function public.admin_set_tra_office_active(uuid, boolean, text) to authenticated;
grant execute on function public.owner_set_staff_access(uuid, uuid, boolean, text) to authenticated;