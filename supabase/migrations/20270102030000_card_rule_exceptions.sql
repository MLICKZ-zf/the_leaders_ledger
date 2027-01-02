-- Module 2B: version-specific, typed rule exceptions; preserve official metadata.
begin;
create table ledger.card_rule_exceptions (
  ruleset_id uuid not null references ledger.ruleset_versions(id),
  card_id uuid not null references ledger.cards(id),
  allow_leader boolean not null default false,
  allow_leader_mv boolean not null default false,
  allow_deck_mv boolean not null default false,
  prohibit_color_modifiers boolean not null default false,
  reason text not null check (btrim(reason) <> ''),
  created_at timestamptz not null default now(),
  primary key (ruleset_id,card_id),
  check (allow_leader or allow_leader_mv or allow_deck_mv),
  check (not allow_leader_mv or prohibit_color_modifiers)
);
create index card_rule_exceptions_card_idx on ledger.card_rule_exceptions(card_id);
alter table ledger.card_rule_exceptions enable row level security;
revoke all on ledger.card_rule_exceptions from public,anon,authenticated,service_role;

create function ledger.guard_rule_exception()
returns trigger language plpgsql set search_path='' as $$
declare v_id uuid; v_status text;
begin
  if tg_op='DELETE' then v_id:=old.ruleset_id;
  else
    v_id:=new.ruleset_id;
    if tg_op='UPDATE' and (new.ruleset_id<>old.ruleset_id or new.card_id<>old.card_id) then
      raise exception 'Cannot move a rule exception' using errcode='55000';
    end if;
  end if;
  select status into v_status from ledger.ruleset_versions where id=v_id for update;
  if not found then raise exception 'Ruleset missing' using errcode='23503'; end if;
  if v_status<>'draft' then
    raise exception 'Published rule exceptions are immutable' using errcode='55000';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$$;
create trigger guard_rule_exception before insert or update or delete on ledger.card_rule_exceptions
for each row execute function ledger.guard_rule_exception();
revoke all on function ledger.guard_rule_exception() from public,anon,authenticated,service_role;

create or replace function ledger.guard_cube_version()
returns trigger language plpgsql set search_path = '' as $$
declare
  v_max numeric;
begin
  if tg_op = 'INSERT' then
    if new.status <> 'draft' then
      raise exception 'Create cube versions as drafts first' using errcode = '55000';
    end if;
    return new;
  end if;
  if old.status = 'published' then
    raise exception 'Published cube versions are immutable' using errcode = '55000';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  if new.id <> old.id then
    raise exception 'Cannot change cube version identity' using errcode = '55000';
  end if;
  if new.status <> 'published' then return new; end if;

  select max_mana_value into v_max from ledger.ruleset_versions
  where id = new.ruleset_id and status = 'published';
  if not found then
    raise exception 'A published ruleset is required' using errcode = '23514';
  end if;
  if new.manifest_digest is null then
    raise exception 'A reviewed manifest digest is required' using errcode = '23514';
  end if;
  if not exists (
      select 1 from ledger.cube_version_cards m
      join ledger.card_revisions r on r.id=m.card_revision_id
      join ledger.cards c on c.id=m.card_id
      left join ledger.card_rule_exceptions e on e.ruleset_id=new.ruleset_id and e.card_id=m.card_id
      where m.cube_version_id=new.id and m.section='leader'
        and c.source='scryfall' and (r.leader_eligible or coalesce(e.allow_leader,false))
        and (r.mana_value <= v_max or coalesce(e.allow_leader_mv,false))
    ) or not exists (
      select 1 from ledger.cube_version_cards m
      where m.cube_version_id=new.id and m.section='regular'
    ) then
    raise exception 'Both draft sections and at least one actual leader are required'
      using errcode = '23514';
  end if;
  if exists (
    select 1 from ledger.cube_version_cards m
    join ledger.cards c on c.id=m.card_id
    join ledger.card_revisions r on r.id=m.card_revision_id
    left join ledger.custom_card_rules cr on cr.card_revision_id=r.id
    left join ledger.card_rule_exceptions e on e.ruleset_id=new.ruleset_id and e.card_id=m.card_id
    where m.cube_version_id=new.id and (
      r.supplied_basic
      or (c.source='custom' and (m.section <> 'leader' or cr.card_revision_id is null))
      or (c.source='scryfall' and (
        (m.section='leader' and (r.is_land or not (r.leader_eligible or coalesce(e.allow_leader,false))))
        or (not r.is_land and r.mana_value > v_max and not (
          (m.section='leader' and coalesce(e.allow_leader_mv,false))
          or (m.section='regular' and coalesce(e.allow_deck_mv,false))))
      ))
    )
  ) then
    raise exception 'Invalid draft-section membership or card metadata'
      using errcode = '23514';
  end if;
  if exists (
    select 1 from ledger.basic_land_options b
    join ledger.card_revisions r on r.id=b.card_revision_id
    join ledger.cards c on c.id=b.card_id
    where b.cube_version_id=new.id and
      (not r.supplied_basic or not r.is_land or c.source <> 'scryfall'
        or exists(select 1 from ledger.cube_version_cards m
          where m.cube_version_id=new.id and m.card_id=b.card_id))
  ) then
    raise exception 'Invalid separately supplied basic land options'
      using errcode = '23514';
  end if;
  new.published_at := clock_timestamp();
  return new;
end;
$$;
revoke all on function ledger.guard_cube_version() from public,anon,authenticated,service_role;
commit;
