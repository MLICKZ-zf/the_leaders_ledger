-- Module 2A smoke tests | development only | no real cards imported
-- Test data is synthetic. A successful run rolls back every change.
begin;
do $$
declare
  l uuid; lr uuid; a uuid; ar uuid; b uuid; br uuid; bp uuid;
  k uuid; kr uuid; x uuid; xr uuid; r uuid; v1 uuid; v2 uuid;
  suffix text := gen_random_uuid()::text;
begin
  if (select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='ledger' and c.relrowsecurity and c.relname in
      ('cards','card_revisions','card_printings','custom_card_rules','ruleset_versions',
       'cube_versions','cube_version_cards','basic_land_options','cube_change_log','card_imports')) <> 10 then
    raise exception 'FAIL: catalog RLS missing';
  end if;
  if has_schema_privilege('authenticated','ledger','USAGE')
    or has_schema_privilege('anon','ledger','USAGE') then
    raise exception 'FAIL: private schema exposed';
  end if;
  if exists (
    select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
    cross join (values ('anon'),('authenticated')) as u(role_name)
    where n.nspname='ledger' and c.relkind='r'
      and has_table_privilege(u.role_name,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
  ) then raise exception 'FAIL: client table grants'; end if;
  raise notice 'PASS: catalog access restrictions';

  insert into ledger.cards(source,oracle_id,canonical_name)
    values('scryfall',gen_random_uuid(),'Fixture Leader') returning id into l;
  insert into ledger.card_revisions(card_id,revision_no,name,mana_cost,mana_value,colors_mask,identity_mask,type_line,leader_eligible)
    values(l,1,'Fixture Leader','{W}{W}',2,1,1,'Legendary Creature',true) returning id into lr;
  insert into ledger.cards(source,oracle_id,canonical_name)
    values('scryfall',gen_random_uuid(),'Fixture A') returning id into a;
  insert into ledger.card_revisions(card_id,revision_no,name,mana_cost,mana_value,colors_mask,identity_mask,type_line)
    values(a,1,'Fixture A','{W}',1,1,1,'Instant') returning id into ar;
  insert into ledger.cards(source,oracle_id,canonical_name)
    values('scryfall',gen_random_uuid(),'Fixture B') returning id into b;
  insert into ledger.card_revisions(card_id,revision_no,name,mana_cost,mana_value,colors_mask,identity_mask,type_line)
    values(b,1,'Fixture B','{1}{W}',2,1,1,'Sorcery') returning id into br;
  insert into ledger.card_printings(card_id,scryfall_printing_id,set_code,collector_number)
    values(b,gen_random_uuid(),'fixture','1') returning id into bp;
  insert into ledger.cards(source,oracle_id,canonical_name)
    values('scryfall',gen_random_uuid(),'Fixture Basic') returning id into k;
  insert into ledger.card_revisions(card_id,revision_no,name,mana_value,colors_mask,identity_mask,type_line,is_land,supplied_basic)
    values(k,1,'Fixture Basic',0,0,1,'Basic Land',true,true) returning id into kr;
  insert into ledger.cards(source,custom_key,canonical_name)
    values('custom','fixture-'||suffix,'Fixture White Modifier') returning id into x;
  insert into ledger.card_revisions(card_id,revision_no,name,mana_value,colors_mask,identity_mask,type_line)
    values(x,1,'Fixture White Modifier',0,0,0,'Custom') returning id into xr;

  begin
    insert into ledger.custom_card_rules(card_id,card_revision_id,kind,added_color_mask,added_mana_value,deck_slot_cost,draft_face_up,original_text)
      values(x,xr,'color_modifier',1,1,1,false,'Synthetic invalid test');
    raise exception 'FAIL: invalid modifier deck-slot cost accepted';
  exception when check_violation then null; end;
  insert into ledger.custom_card_rules(card_id,card_revision_id,kind,added_color_mask,added_mana_value,deck_slot_cost,draft_face_up,original_text)
    values(x,xr,'color_modifier',1,1,0,false,'Synthetic fixture only');

  insert into ledger.ruleset_versions(version_label,validation_revision)
    values('fixture-rules-'||suffix,'fixture-only') returning id into r;
  insert into ledger.cube_versions(ruleset_id,version_label,manifest_digest)
    values(r,'fixture-v1-'||suffix,repeat('a',64)) returning id into v1;
  begin
    insert into ledger.cube_version_cards(cube_version_id,card_id,card_revision_id,section)
      values(v1,a,br,'regular');
    raise exception 'FAIL: mismatched card revision accepted';
  exception when foreign_key_violation then null; end;
  begin
    insert into ledger.cube_version_cards(cube_version_id,card_id,card_revision_id,printing_id,section)
      values(v1,a,ar,bp,'regular');
    raise exception 'FAIL: mismatched printing accepted';
  exception when foreign_key_violation then null; end;
  insert into ledger.cube_version_cards(cube_version_id,card_id,card_revision_id,section)
    values(v1,l,lr,'leader'),(v1,a,ar,'regular'),(v1,x,xr,'leader');
  insert into ledger.basic_land_options(cube_version_id,card_id,card_revision_id)
    values(v1,k,kr);
  begin
    insert into ledger.cube_version_cards(cube_version_id,card_id,card_revision_id,section)
      values(v1,a,ar,'regular');
    raise exception 'FAIL: duplicate cube membership accepted';
  exception when unique_violation then null; end;
  begin
    update ledger.cube_versions set status='published' where id=v1;
    raise exception 'FAIL: unpublished ruleset accepted';
  exception when check_violation then null; end;
  update ledger.ruleset_versions set status='published' where id=r;

  -- Drafted basic lands supplied separately must not enter cube membership.
  insert into ledger.cube_version_cards(cube_version_id,card_id,card_revision_id,section)
    values(v1,k,kr,'regular');
  begin
    update ledger.cube_versions set status='published' where id=v1;
    raise exception 'FAIL: separately supplied basic drafted';
  exception when check_violation then null; end;
  delete from ledger.cube_version_cards where cube_version_id=v1 and card_id=k;
  update ledger.cube_versions set status='published' where id=v1;
  if not exists(select 1 from ledger.cube_versions
    where id=v1 and status='published' and published_at is not null) then
    raise exception 'FAIL: valid cube not published';
  end if;
  raise notice 'PASS: card identifiers, custom rules and publication constraints';

  begin
    update ledger.card_revisions set mana_value=9 where id=ar;
    raise exception 'FAIL: card revision mutable';
  exception when sqlstate '55000' then null; end;
  begin
    update ledger.ruleset_versions set deck_size=60 where id=r;
    raise exception 'FAIL: published ruleset mutable';
  exception when sqlstate '55000' then null; end;
  begin
    update ledger.cube_versions set notes='changed' where id=v1;
    raise exception 'FAIL: published cube mutable';
  exception when sqlstate '55000' then null; end;
  begin
    delete from ledger.cube_version_cards where cube_version_id=v1 and card_id=a;
    raise exception 'FAIL: published membership deletable';
  exception when sqlstate '55000' then null; end;
  begin
    insert into ledger.cube_version_cards(cube_version_id,card_id,card_revision_id,section)
      values(v1,b,br,'regular');
    raise exception 'FAIL: published membership insertable';
  exception when sqlstate '55000' then null; end;
  begin
    delete from ledger.basic_land_options where cube_version_id=v1;
    raise exception 'FAIL: published basic options mutable';
  exception when sqlstate '55000' then null; end;

  insert into ledger.cube_versions(ruleset_id,version_label,manifest_digest)
    values(r,'fixture-v2-'||suffix,repeat('b',64)) returning id into v2;
  insert into ledger.cube_version_cards(cube_version_id,card_id,card_revision_id,section)
    values(v2,l,lr,'leader'),(v2,b,br,'regular'),(v2,x,xr,'leader');
  insert into ledger.basic_land_options(cube_version_id,card_id,card_revision_id)
    values(v2,k,kr);
  update ledger.cube_versions set status='published' where id=v2;
  if not exists(select 1 from ledger.cube_version_cards where cube_version_id=v1 and card_id=a)
    or exists(select 1 from ledger.cube_version_cards where cube_version_id=v1 and card_id=b)
    or not exists(select 1 from ledger.cube_version_cards where cube_version_id=v2 and card_id=b)
    or exists(select 1 from ledger.cube_version_cards where cube_version_id=v2 and card_id=a) then
    raise exception 'FAIL: independent historical snapshots';
  end if;
  raise notice 'PASS: immutable published versions and independent substitution history';
end $$;
set local role authenticated;
do $$
begin
  begin
    perform 1 from ledger.cards;
    raise exception 'FAIL: client read private catalog directly';
  exception when insufficient_privilege then null;
  end;
  raise notice 'PASS: authenticated client direct catalog access denied';
end $$;
reset role;
rollback;
select 'PASS: Module 2A card catalog smoke tests (all changes rolled back)' as result;
