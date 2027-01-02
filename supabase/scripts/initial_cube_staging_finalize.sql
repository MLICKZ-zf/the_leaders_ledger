-- Module 2B: finalize approved CSV staging into draft catalog, development only.
-- Run only after all 120 encoded chunks are loaded. This does not publish.
begin;
lock table ledger.initial_cube_import_stage in share mode;
lock table ledger.cards, ledger.ruleset_versions, ledger.cube_versions in share row exclusive mode;
do $guard$
begin
 if exists(select 1 from ledger.cards) or exists(select 1 from ledger.ruleset_versions)
    or exists(select 1 from ledger.cube_versions) then
   raise exception 'Initial catalog is not empty. Stop; do not rerun or delete records.';
 end if;
 if (select count(*) from ledger.initial_cube_import_stage) <> 120 then
   raise exception 'Staging is incomplete; exactly 120 chunks required';
 end if;
 if (select encode(sha256(decode(string_agg(payload,'' order by chunk_no),'base64')),'hex')
     from ledger.initial_cube_import_stage)
     is distinct from 'bea6141b1c8e3a7101e723cf5cec2bd62589271dc8c621d73558d950c35e6a02' then
   raise exception 'Manifest checksum mismatch. No cards imported.';
 end if;
end $guard$;
create temp table ledger_import on commit drop as
select * from jsonb_to_recordset((
 select convert_from(decode(string_agg(payload,'' order by chunk_no),'base64'),'UTF8')::jsonb -> 'cards'
 from ledger.initial_cube_import_stage
)) as t(
 id uuid, revision_id uuid, printing_id uuid, oracle_id uuid, scryfall_printing_id uuid,
 custom_key text, source text, name text, section text, mana_cost text, mana_value numeric,
 colors_mask smallint, identity_mask smallint, type_line text, oracle_text text, layout text,
 faces jsonb, leader_eligible boolean, is_land boolean, supplied_basic boolean,
 set_code text, collector_number text, image_uri text, custom jsonb, exception jsonb);
do $counts$
begin
 if (select count(*) from ledger_import where source='scryfall' and section='leader') <> 90
 or (select count(*) from ledger_import where source='scryfall' and section='regular') <> 900
 or (select count(*) from ledger_import where source='custom' and section='leader') <> 10
 or (select count(*) from ledger_import where section='basic') <> 5
 or (select count(*) from ledger_import where exception is not null and exception <> 'null'::jsonb) <> 4
 or (select count(*) from ledger_import) <> 1005
 or (select count(distinct id) from ledger_import) <> 1005 then
   raise exception 'Manifest count or singleton validation failed';
 end if;
end $counts$;
insert into ledger.cards(id,source,oracle_id,custom_key,canonical_name)
 select id,source,oracle_id,custom_key,name from ledger_import;
insert into ledger.card_revisions(id,card_id,revision_no,name,mana_cost,mana_value,colors_mask,identity_mask,type_line,oracle_text,layout,faces,leader_eligible,is_land,supplied_basic)
 select revision_id,id,1,name,mana_cost,mana_value,colors_mask,identity_mask,type_line,oracle_text,layout,faces,leader_eligible,is_land,supplied_basic from ledger_import;
insert into ledger.card_printings(id,card_id,scryfall_printing_id,set_code,collector_number,image_uri)
 select printing_id,id,scryfall_printing_id,set_code,collector_number,image_uri from ledger_import where source='scryfall';
insert into ledger.custom_card_rules(card_revision_id,card_id,kind,added_color_mask,added_mana_value,deck_slot_cost,draft_face_up,original_text,interpretation)
 select revision_id,id,custom->>'kind',(custom->>'added_color_mask')::smallint,(custom->>'added_mana_value')::smallint,
 (custom->>'deck_slot_cost')::smallint,(custom->>'draft_face_up')::boolean,custom->>'original_text',custom->>'interpretation'
 from ledger_import where source='custom';
insert into ledger.ruleset_versions(id,version_label,validation_revision)
 values('2ad6024a-d09c-51c1-b2b6-f11517787ea5','1.0.0','registration-v1-planned');
insert into ledger.card_rule_exceptions(ruleset_id,card_id,allow_leader,allow_leader_mv,allow_deck_mv,prohibit_color_modifiers,reason)
 select '2ad6024a-d09c-51c1-b2b6-f11517787ea5',id,coalesce((exception->>'allow_leader')::boolean,false),
 coalesce((exception->>'allow_leader_mv')::boolean,false),
 coalesce((exception->>'allow_deck_mv')::boolean,false),
 coalesce((exception->>'prohibit_color_modifiers')::boolean,false),exception->>'reason'
 from ledger_import where exception is not null and exception <> 'null'::jsonb;
insert into ledger.cube_versions(id,ruleset_id,version_label,manifest_digest,notes)
 values('6228029b-7d0b-5f3e-b1c1-c1a4175a08bd','2ad6024a-d09c-51c1-b2b6-f11517787ea5','1.0.0','bea6141b1c8e3a7101e723cf5cec2bd62589271dc8c621d73558d950c35e6a02','Initial imported draft; review before publication.');
insert into ledger.cube_version_cards(cube_version_id,card_id,card_revision_id,printing_id,section)
 select '6228029b-7d0b-5f3e-b1c1-c1a4175a08bd',id,revision_id,printing_id,section from ledger_import where section in ('leader','regular');
insert into ledger.basic_land_options(cube_version_id,card_id,card_revision_id)
 select '6228029b-7d0b-5f3e-b1c1-c1a4175a08bd',id,revision_id from ledger_import where section='basic';
insert into ledger.card_imports(cube_version_id,source_uri,digest,status,review_details)
 select '6228029b-7d0b-5f3e-b1c1-c1a4175a08bd', s.uri,
 'bea6141b1c8e3a7101e723cf5cec2bd62589271dc8c621d73558d950c35e6a02','pending','{"scope":"combined manifest SHA-256","transport":"verified CSV staging"}'::jsonb
 from (values ('https://archidekt.com/decks/24967657/tiny_leaders_cube_leaders'),('https://archidekt.com/decks/25430177/tiny_leaders_cube_cards'),('https://api.scryfall.com/cards/collection'),('custom-cards:photo-transcription')) s(uri);
commit;
select 'PASS: checksum verified and initial draft imported' as result;
