begin;
do $$
declare c uuid; cr uuid; l uuid; lr uuid; r uuid; v uuid;
begin
insert into ledger.cards(source,oracle_id,canonical_name) values('scryfall',gen_random_uuid(),'Fixture MV4') returning id into c;
insert into ledger.card_revisions(card_id,revision_no,name,mana_value,colors_mask,identity_mask,type_line) values(c,1,'Fixture MV4',4,0,0,'Artifact Creature') returning id into cr;
insert into ledger.cards(source,oracle_id,canonical_name) values('scryfall',gen_random_uuid(),'Fixture MV6 Leader') returning id into l;
insert into ledger.card_revisions(card_id,revision_no,name,mana_value,colors_mask,identity_mask,type_line) values(l,1,'Fixture MV6 Leader',6,0,28,'Legendary Artifact Creature') returning id into lr;
insert into ledger.ruleset_versions(version_label,validation_revision) values('exception-test-'||gen_random_uuid(),'test') returning id into r;
insert into ledger.card_rule_exceptions(ruleset_id,card_id,allow_leader,allow_leader_mv,prohibit_color_modifiers,reason) values(r,l,true,true,true,'Fixture');
insert into ledger.cube_versions(ruleset_id,version_label,manifest_digest) values(r,'exception-test-'||gen_random_uuid(),repeat('a',64)) returning id into v;
insert into ledger.cube_version_cards(cube_version_id,card_id,card_revision_id,section) values(v,l,lr,'leader'),(v,c,cr,'regular');
update ledger.ruleset_versions set status='published' where id=r;
begin
 update ledger.cube_versions set status='published' where id=v;
 raise exception 'FAIL: unapproved MV4 accepted';
exception when check_violation then null; end;
begin
 insert into ledger.card_rule_exceptions(ruleset_id,card_id,allow_deck_mv,reason) values(r,c,true,'Fixture');
 raise exception 'FAIL: published exception insert accepted';
exception when sqlstate '55000' then null; end;
-- Separate draft ruleset with both approvals.
insert into ledger.ruleset_versions(version_label,validation_revision) values('exception-test-'||gen_random_uuid(),'test') returning id into r;
insert into ledger.card_rule_exceptions(ruleset_id,card_id,allow_leader,allow_leader_mv,prohibit_color_modifiers,reason) values(r,l,true,true,true,'Fixture');
insert into ledger.card_rule_exceptions(ruleset_id,card_id,allow_deck_mv,reason) values(r,c,true,'Fixture');
update ledger.cube_versions set ruleset_id=r where id=v;
update ledger.ruleset_versions set status='published' where id=r;
update ledger.cube_versions set status='published' where id=v;
if not exists(select 1 from ledger.cube_versions where id=v and status='published') then raise exception 'FAIL: approved exceptions not accepted'; end if;
begin
 update ledger.card_rule_exceptions set reason='changed' where ruleset_id=r;
 raise exception 'FAIL: published exceptions mutable';
exception when sqlstate '55000' then null; end;
if has_table_privilege('authenticated','ledger.card_rule_exceptions','SELECT') or has_table_privilege('anon','ledger.card_rule_exceptions','SELECT') then raise exception 'FAIL: public access'; end if;
end $$;
rollback;
select 'PASS: approved exceptions and immutability' as result;