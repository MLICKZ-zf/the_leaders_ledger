-- Module 2B: read-only initial draft verification, after approved import.
select v.version_label, v.status, r.status as ruleset_status, v.manifest_digest,
 count(*) filter (where m.section='leader' and c.source='scryfall') as official_leaders,
 count(*) filter (where m.section='leader' and c.source='custom') as custom_leaders,
 count(*) filter (where m.section='regular') as regular_cards,
 count(*) filter (where m.section='regular' and cr.is_land) as regular_front_face_lands,
 count(*) as draftable_total,
 (select count(*) from ledger.basic_land_options b where b.cube_version_id=v.id) as basic_options
from ledger.cube_versions v
join ledger.ruleset_versions r on r.id=v.ruleset_id
join ledger.cube_version_cards m on m.cube_version_id=v.id
join ledger.cards c on c.id=m.card_id
join ledger.card_revisions cr on cr.id=m.card_revision_id
where v.version_label='1.0.0'
group by v.id,v.version_label,v.status,r.status;

select c.canonical_name, cr.kind, cr.added_color_mask, cr.added_mana_value,
 cr.deck_slot_cost, cr.draft_face_up
from ledger.cube_versions v join ledger.cube_version_cards m on m.cube_version_id=v.id
join ledger.cards c on c.id=m.card_id join ledger.custom_card_rules cr on cr.card_revision_id=m.card_revision_id
where v.version_label='1.0.0' order by cr.kind,c.canonical_name;

select cr.name from ledger.cube_versions v join ledger.basic_land_options b on b.cube_version_id=v.id
join ledger.card_revisions cr on cr.id=b.card_revision_id where v.version_label='1.0.0' order by cr.name;
