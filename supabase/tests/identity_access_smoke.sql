-- Module 1 smoke tests | development only | after bootstrap
-- Simulates database roles/JWT claims; does not test real Auth sessions or HTTP.
-- All temporary changes are rolled back. A failing assertion raises an error.
begin;

do $$
declare
  a uuid;
  b uuid;
begin
  select auth_user_id into strict a from ledger.profiles
  where account_kind = 'admin' and membership_status = 'active';
  select auth_user_id into strict b from ledger.profiles
  where account_kind = 'player' and membership_status = 'active';
  if a is null or b is null or a = b then
    raise exception 'FAIL: expected distinct linked development accounts';
  end if;
  perform set_config('ledger_test.admin_uid', a::text, true);
  perform set_config('ledger_test.player_uid', b::text, true);
  if (select count(*) from pg_class c join pg_namespace n
      on n.oid = c.relnamespace
      where n.nspname = 'ledger' and c.relname in
        ('profiles','app_roles','membership_invites') and c.relrowsecurity) <> 3 then
    raise exception 'FAIL: RLS not enabled on every identity table';
  end if;
  if has_schema_privilege('anon','ledger','USAGE')
     or has_schema_privilege('authenticated','ledger','USAGE') then
    raise exception 'FAIL: client schema access';
  end if;
  if exists (
    select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
    cross join (values ('anon'),('authenticated')) as r(role_name)
    where n.nspname='ledger' and c.relkind='r'
      and (has_table_privilege(r.role_name,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'))
  ) then
    raise exception 'FAIL: client table grants';
  end if;
  if has_function_privilege('anon','public.ledger_my_profile()','EXECUTE')
     or has_function_privilege('anon','public.ledger_update_display_name(text)','EXECUTE')
     or has_function_privilege('authenticated','ledger.current_profile_id()','EXECUTE') then
    raise exception 'FAIL: unexpected function grants';
  end if;
  raise notice 'PASS: RLS and access grants';
end $$;

set local role anon;
do $$
begin
  begin
    perform public.ledger_my_profile();
    raise exception 'FAIL: anonymous profile API callable';
  exception when insufficient_privilege then null;
  end;
  raise notice 'PASS: unauthenticated access denied';
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub',current_setting('ledger_test.player_uid'),true);
select set_config('request.jwt.claims',jsonb_build_object(
  'sub',current_setting('ledger_test.player_uid'),'role','authenticated','is_anonymous',false)::text,true);
do $$
begin
  if (select count(*) from public.ledger_my_profile()) <> 1
     or not exists(select 1 from public.ledger_my_profile()
       where account_kind='player' and cardinality(roles)=0) then
    raise exception 'FAIL: player identity or roles';
  end if;
  -- Write and read must be separate SQL statements: the STABLE reader
  -- sees the snapshot at the start of its calling statement.
  if public.ledger_update_display_name('  Smoke Test  ') is distinct from 'Smoke Test' then
    raise exception 'FAIL: display name update returned an unexpected value';
  end if;
  if not exists(select 1 from public.ledger_my_profile() where display_name='Smoke Test') then
    raise exception 'FAIL: updated display name not visible in subsequent read';
  end if;
  begin
    perform public.ledger_update_display_name(' ');
    raise exception 'FAIL: blank display name allowed';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform 1 from ledger.profiles;
    raise exception 'FAIL: direct profile read';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into ledger.app_roles(profile_id,role)
      select profile_id,'application_admin' from public.ledger_my_profile();
    raise exception 'FAIL: player granted self an admin role';
  exception when insufficient_privilege then null;
  end;
  raise notice 'PASS: player isolation, edit validation and escalation denial';
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub',current_setting('ledger_test.admin_uid'),true);
select set_config('request.jwt.claims',jsonb_build_object(
  'sub',current_setting('ledger_test.admin_uid'),'role','authenticated','is_anonymous',false)::text,true);
do $$
begin
  if (select count(*) from public.ledger_my_profile()) <> 1
     or not exists(select 1 from public.ledger_my_profile()
       where account_kind='admin' and roles @> array['application_admin','cube_manager']::text[]) then
    raise exception 'FAIL: administrator identity or roles';
  end if;
  begin
    perform 1 from ledger.membership_invites;
    raise exception 'FAIL: admin browser accessed private invites';
  exception when insufficient_privilege then null;
  end;
  raise notice 'PASS: admin roles without direct private table access';
end $$;
reset role;

-- Simulate an authenticated but unapproved identity.
select set_config('ledger_test.unapproved_uid', gen_random_uuid()::text,true);
set local role authenticated;
select set_config('request.jwt.claim.sub',current_setting('ledger_test.unapproved_uid'),true);
select set_config('request.jwt.claims',jsonb_build_object(
  'sub',current_setting('ledger_test.unapproved_uid'),'role','authenticated','is_anonymous',false)::text,true);
do $$
begin
  if exists(select 1 from public.ledger_my_profile()) then
    raise exception 'FAIL: unapproved caller has a profile';
  end if;
  begin
    perform public.ledger_update_display_name('Unapproved');
    raise exception 'FAIL: unapproved caller edited profile';
  exception when insufficient_privilege then null;
  end;
  raise notice 'PASS: unapproved authenticated caller denied';
end $$;
reset role;

-- A suspended member with an otherwise valid JWT must lose application access.
update ledger.profiles set membership_status='suspended'
where auth_user_id=current_setting('ledger_test.player_uid')::uuid;
set local role authenticated;
select set_config('request.jwt.claim.sub',current_setting('ledger_test.player_uid'),true);
select set_config('request.jwt.claims',jsonb_build_object(
  'sub',current_setting('ledger_test.player_uid'),'role','authenticated','is_anonymous',false)::text,true);
do $$
begin
  if exists(select 1 from public.ledger_my_profile()) then
    raise exception 'FAIL: suspended user can read profile';
  end if;
  begin
    perform public.ledger_update_display_name('Suspended');
    raise exception 'FAIL: suspended user edited profile';
  exception when insufficient_privilege then null;
  end;
  raise notice 'PASS: suspended account denied';
end $$;
reset role;

rollback;
select 'PASS: Module 1 database smoke tests (all changes rolled back)' as result;
