-- DEVELOPMENT ONLY. Do not commit actual IDs or credentials.
-- Create two confirmed email/password users in Authentication > Users first.
-- Replace the two UUID placeholders below in the SQL Editor, not in GitHub.
-- Run once. This does not create auth credentials or send emails.
begin;
do $$
declare
  v_admin_user uuid := 'REPLACE_WITH_HOST_USER_UUID';
  v_player_user uuid := 'REPLACE_WITH_PLAYER_USER_UUID';
  v_admin_profile uuid;
begin
  if v_admin_user = v_player_user then
    raise exception 'Host and player must be different Auth users';
  end if;
  if (select count(*) from auth.users
      where id in (v_admin_user, v_player_user)
      and email_confirmed_at is not null
      and not coalesce(is_anonymous, false)) <> 2 then
    raise exception 'Both confirmed non-anonymous Auth users must exist';
  end if;
  if exists (select 1 from ledger.profiles
             where auth_user_id in (v_admin_user, v_player_user)) then
    raise exception 'One or both users already have a profile; do not rerun bootstrap';
  end if;

  insert into ledger.profiles(auth_user_id, display_name, account_kind)
  values (v_admin_user, 'Ledger Host', 'admin')
  returning id into v_admin_profile;
  insert into ledger.app_roles(profile_id, role, granted_by)
  values (v_admin_profile, 'application_admin', v_admin_profile),
         (v_admin_profile, 'cube_manager', v_admin_profile);

  insert into ledger.profiles(auth_user_id, display_name, account_kind)
  values (v_player_user, 'Test Player', 'player');
end;
$$;
commit;

-- Expected: two rows in a fresh development project; no email/password data.
select p.display_name, p.account_kind, p.membership_status,
       array(select r.role from ledger.app_roles r
             where r.profile_id = p.id order by r.role) as roles
from ledger.profiles p
order by p.account_kind;
