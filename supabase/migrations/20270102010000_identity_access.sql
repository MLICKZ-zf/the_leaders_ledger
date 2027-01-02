-- Leader's Ledger | Module 1: Identity and access
-- Development database only until verified. Run once, in a single transaction.
begin;

create schema ledger;
revoke all on schema ledger from public, anon, authenticated, service_role;

create table ledger.profiles (
  id uuid primary key default gen_random_uuid(),
  auth_user_id uuid unique references auth.users(id) on delete set null,
  display_name text not null check (
    display_name = btrim(display_name) and char_length(display_name) between 1 and 60
  ),
  account_kind text not null check (account_kind in ('player','admin')),
  membership_status text not null default 'active'
    check (membership_status in ('active','suspended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, account_kind)
);

create table ledger.app_roles (
  profile_id uuid not null,
  account_kind text not null default 'admin' check (account_kind = 'admin'),
  role text not null check (role in ('application_admin','cube_manager')),
  granted_at timestamptz not null default now(),
  granted_by uuid references ledger.profiles(id) on delete restrict,
  primary key (profile_id, role),
  foreign key (profile_id, account_kind)
    references ledger.profiles(id, account_kind) on delete restrict
);

-- Reserved for a later trusted invitation/redemption workflow.
-- No client can read/write these records. No raw invitation tokens are stored.
create table ledger.membership_invites (
  id uuid primary key default gen_random_uuid(),
  token_digest text unique not null check (token_digest ~ '^[0-9a-f]{64}$'),
  created_by uuid not null references ledger.profiles(id) on delete restrict,
  intended_email text,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  redeemed_at timestamptz,
  redeemed_by uuid references ledger.profiles(id) on delete restrict,
  revoked_at timestamptz,
  check (expires_at > created_at),
  check ((redeemed_at is null) = (redeemed_by is null)),
  check (redeemed_at is null or revoked_at is null),
  check (redeemed_at is null or
         (redeemed_at >= created_at and redeemed_at <= expires_at)),
  check (revoked_at is null or revoked_at >= created_at)
);

create index app_roles_granted_by_idx on ledger.app_roles(granted_by);
create index membership_invites_creator_idx on ledger.membership_invites(created_by);
create index membership_invites_redeemer_idx on ledger.membership_invites(redeemed_by);

-- Deliberately no permissive client policies. Private tables are accessed
-- only through checked routines or trusted database administration.
alter table ledger.profiles enable row level security;
alter table ledger.app_roles enable row level security;
alter table ledger.membership_invites enable row level security;
revoke all on all tables in schema ledger from public, anon, authenticated, service_role;

-- Private helper; called by trusted routines, not exposed to PostgREST.
create function ledger.current_profile_id()
returns uuid
language sql stable
set search_path = ''
as $$
  select p.id
  from ledger.profiles p
  where p.auth_user_id = auth.uid()
    and p.membership_status = 'active'
    and coalesce(auth.jwt()->>'is_anonymous', 'false') <> 'true'
$$;
revoke all on function ledger.current_profile_id()
  from public, anon, authenticated, service_role;

-- A minimal read-only API: only the active caller's own profile.
-- No caller-supplied user/profile ID and no email or invitation data.
create function public.ledger_my_profile()
returns table (
  profile_id uuid,
  display_name text,
  account_kind text,
  roles text[]
)
language sql stable security definer
set search_path = ''
as $$
  select p.id, p.display_name, p.account_kind,
    coalesce(array(
      select r.role from ledger.app_roles r
      where r.profile_id = p.id order by r.role
    ), array[]::text[])
  from ledger.profiles p
  where p.id = ledger.current_profile_id()
$$;

-- A minimal write API: a member can change only their own display name.
create function public.ledger_update_display_name(p_display_name text)
returns text
language plpgsql security definer
set search_path = ''
as $$
declare
  v_profile_id uuid := ledger.current_profile_id();
  v_name text := btrim(p_display_name);
begin
  if v_profile_id is null then
    raise exception 'Active membership required' using errcode = '42501';
  end if;
  if v_name is null or char_length(v_name) not between 1 and 60 then
    raise exception 'Display name must contain 1 to 60 characters'
      using errcode = '22023';
  end if;
  update ledger.profiles as p
    set display_name = v_name, updated_at = now()
    where p.id = v_profile_id
      and p.auth_user_id = auth.uid()
      and p.membership_status = 'active';
  if not found then
    raise exception 'Active membership required' using errcode = '42501';
  end if;
  return v_name;
end;
$$;

-- Supabase/PostgreSQL may grant EXECUTE on new functions by default.
-- Explicitly remove those grants before allowing authenticated clients.
revoke all on function public.ledger_my_profile()
  from public, anon, authenticated, service_role;
revoke all on function public.ledger_update_display_name(text)
  from public, anon, authenticated, service_role;
grant execute on function public.ledger_my_profile() to authenticated;
grant execute on function public.ledger_update_display_name(text) to authenticated;

commit;
