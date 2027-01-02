-- Leader's Ledger | Module 2A: versioned card catalog
-- Requires identity_access migration. Development only; apply once.
begin;

create table ledger.cards (
  id uuid primary key default gen_random_uuid(),
  source text not null check (source in ('scryfall','custom')),
  oracle_id uuid unique,
  custom_key text unique,
  canonical_name text not null check (btrim(canonical_name) <> ''),
  created_at timestamptz not null default now(),
  unique (id, source),
  check ((source = 'scryfall' and oracle_id is not null and custom_key is null)
      or (source = 'custom' and oracle_id is null
          and custom_key is not null and btrim(custom_key) <> ''))
);

create table ledger.card_revisions (
  id uuid primary key default gen_random_uuid(),
  card_id uuid not null references ledger.cards(id),
  revision_no integer not null check (revision_no > 0),
  name text not null check (btrim(name) <> ''),
  mana_cost text not null default '',
  mana_value numeric not null check (mana_value >= 0 and mana_value < 'Infinity'::numeric),
  colors_mask smallint not null check (colors_mask between 0 and 31),
  identity_mask smallint not null check (identity_mask between 0 and 31),
  type_line text not null,
  oracle_text text not null default '',
  layout text not null default 'normal',
  faces jsonb not null default '[]'::jsonb check (jsonb_typeof(faces) = 'array'),
  leader_eligible boolean not null default false,
  is_land boolean not null default false,
  supplied_basic boolean not null default false,
  created_at timestamptz not null default now(),
  check (not supplied_basic or is_land),
  unique (card_id, revision_no),
  unique (card_id, id)
);

create table ledger.card_printings (
  id uuid primary key default gen_random_uuid(),
  card_id uuid not null,
  card_source text not null default 'scryfall' check (card_source = 'scryfall'),
  scryfall_printing_id uuid not null unique,
  set_code text not null,
  collector_number text not null,
  image_uri text,
  foreign key (card_id, card_source) references ledger.cards(id, source),
  unique (card_id, id)
);

create table ledger.custom_card_rules (
  card_revision_id uuid primary key,
  card_id uuid not null,
  card_source text not null default 'custom' check (card_source = 'custom'),
  kind text not null check (kind in ('color_modifier','enhancement')),
  added_color_mask smallint not null default 0,
  added_mana_value smallint not null default 0,
  deck_slot_cost smallint not null,
  draft_face_up boolean not null,
  starting_zone text not null default 'command' check (starting_zone = 'command'),
  original_text text not null check (btrim(original_text) <> ''),
  interpretation text not null default '',
  foreign key (card_id, card_revision_id) references ledger.card_revisions(card_id,id),
  foreign key (card_id, card_source) references ledger.cards(id,source),
  check (
    (kind = 'color_modifier' and added_color_mask in (1,2,4,8,16)
      and added_mana_value = 1 and deck_slot_cost = 0 and not draft_face_up)
    or
    (kind = 'enhancement' and added_color_mask = 0
      and added_mana_value = 0 and deck_slot_cost = 1 and draft_face_up)
  )
);

create table ledger.ruleset_versions (
  id uuid primary key default gen_random_uuid(),
  version_label text not null unique check (btrim(version_label) <> ''),
  deck_size smallint not null default 50 check (deck_size > 0),
  sideboard_max smallint not null default 5 check (sideboard_max >= 0),
  max_mana_value numeric not null default 3
    check (max_mana_value >= 0 and max_mana_value < 'Infinity'::numeric),
  validation_revision text not null check (btrim(validation_revision) <> ''),
  status text not null default 'draft' check (status in ('draft','published')),
  published_at timestamptz,
  check ((status = 'published') = (published_at is not null))
);

create table ledger.cube_versions (
  id uuid primary key default gen_random_uuid(),
  ruleset_id uuid not null references ledger.ruleset_versions(id),
  version_label text not null unique check (btrim(version_label) <> ''),
  status text not null default 'draft' check (status in ('draft','published')),
  published_at timestamptz,
  notes text not null default '',
  manifest_digest text check (manifest_digest ~ '^[0-9a-f]{64}$'),
  check ((status = 'published') = (published_at is not null)),
  check (status <> 'published' or manifest_digest is not null)
);

create table ledger.cube_version_cards (
  id uuid primary key default gen_random_uuid(),
  cube_version_id uuid not null references ledger.cube_versions(id),
  card_id uuid not null,
  card_revision_id uuid not null,
  printing_id uuid,
  section text not null check (section in ('leader','regular')),
  foreign key (card_id, card_revision_id) references ledger.card_revisions(card_id,id),
  foreign key (card_id, printing_id) references ledger.card_printings(card_id,id),
  unique (cube_version_id, card_id),
  unique (cube_version_id, id)
);

create table ledger.basic_land_options (
  id uuid primary key default gen_random_uuid(),
  cube_version_id uuid not null references ledger.cube_versions(id),
  card_id uuid not null,
  card_revision_id uuid not null,
  foreign key (card_id, card_revision_id) references ledger.card_revisions(card_id,id),
  unique (cube_version_id, card_id)
);

create table ledger.cube_change_log (
  id uuid primary key default gen_random_uuid(),
  cube_version_id uuid not null references ledger.cube_versions(id),
  card_id uuid not null references ledger.cards(id),
  change_kind text not null check (change_kind in ('added','removed','metadata','section')),
  rationale text not null default '',
  created_at timestamptz not null default now()
);

create table ledger.card_imports (
  id uuid primary key default gen_random_uuid(),
  cube_version_id uuid references ledger.cube_versions(id),
  source_uri text not null,
  imported_at timestamptz not null default now(),
  digest text check (digest ~ '^[0-9a-f]{64}$'),
  imported_by uuid references ledger.profiles(id),
  status text not null default 'pending' check (status in ('pending','reviewed','failed')),
  review_details jsonb not null default '{}'::jsonb
);

create index card_revisions_name_idx on ledger.card_revisions(lower(name));
create index cube_versions_ruleset_idx on ledger.cube_versions(ruleset_id);
create index cube_version_cards_section_idx on ledger.cube_version_cards(cube_version_id,section);
create index cube_version_cards_revision_idx on ledger.cube_version_cards(card_revision_id);
create index cube_version_cards_card_idx on ledger.cube_version_cards(card_id);
create index basic_land_options_revision_idx on ledger.basic_land_options(card_revision_id);
create index cube_change_log_version_idx on ledger.cube_change_log(cube_version_id);
create index card_imports_version_idx on ledger.card_imports(cube_version_id);

-- Preserve card identities, revisions, printing references, and rule text.
-- Corrections are new revisions, not updates to existing historical records.
create function ledger.reject_catalog_mutation()
returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception 'Catalog records are append-only; create a new revision'
    using errcode = '55000';
end;
$$;
create trigger immutable_cards before update or delete on ledger.cards
  for each row execute function ledger.reject_catalog_mutation();
create trigger immutable_card_revisions before update or delete on ledger.card_revisions
  for each row execute function ledger.reject_catalog_mutation();
create trigger immutable_card_printings before update or delete on ledger.card_printings
  for each row execute function ledger.reject_catalog_mutation();
create trigger immutable_custom_rules before update or delete on ledger.custom_card_rules
  for each row execute function ledger.reject_catalog_mutation();

create function ledger.guard_ruleset_version()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    if new.status <> 'draft' then
      raise exception 'Create rulesets as drafts first' using errcode = '55000';
    end if;
    return new;
  end if;
  if old.status = 'published' then
    raise exception 'Published rulesets are immutable' using errcode = '55000';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  if new.id <> old.id then
    raise exception 'Cannot change ruleset identity' using errcode = '55000';
  end if;
  if new.status = 'published' then new.published_at := clock_timestamp(); end if;
  return new;
end;
$$;
create trigger guard_ruleset_version before insert or update or delete on ledger.ruleset_versions
  for each row execute function ledger.guard_ruleset_version();

-- Serialize membership edits against publication by locking the parent row.
create function ledger.guard_cube_children()
returns trigger language plpgsql set search_path = '' as $$
declare
  v_id uuid;
  v_status text;
begin
  if tg_op = 'DELETE' then
    v_id := old.cube_version_id;
  else
    v_id := new.cube_version_id;
    if tg_op = 'UPDATE' then
      if new.cube_version_id <> old.cube_version_id then
        raise exception 'Cannot move a row to another cube version' using errcode = '55000';
      end if;
    end if;
  end if;
  select status into v_status from ledger.cube_versions where id = v_id for update;
  if not found then
    raise exception 'Cube version not found' using errcode = '23503';
  end if;
  if v_status <> 'draft' then
    raise exception 'Published cube membership is immutable' using errcode = '55000';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;
create trigger guard_cube_cards before insert or update or delete on ledger.cube_version_cards
  for each row execute function ledger.guard_cube_children();
create trigger guard_basic_options before insert or update or delete on ledger.basic_land_options
  for each row execute function ledger.guard_cube_children();
create trigger guard_cube_changes before insert or update or delete on ledger.cube_change_log
  for each row execute function ledger.guard_cube_children();

-- These are structural publication checks, not a replacement for the
-- future full import review or deck validator. No fixed cube-size constants.
create function ledger.guard_cube_version()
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
      where m.cube_version_id=new.id and m.section='leader'
        and c.source='scryfall' and r.leader_eligible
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
    where m.cube_version_id=new.id and (
      r.supplied_basic
      or (c.source='custom' and (m.section <> 'leader' or cr.card_revision_id is null))
      or (c.source='scryfall' and (
        (m.section='leader' and (not r.leader_eligible or r.is_land))
        or (not r.is_land and r.mana_value > v_max)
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
create trigger guard_cube_version before insert or update or delete on ledger.cube_versions
  for each row execute function ledger.guard_cube_version();

-- No new browser-facing functions or table policies in this checkpoint.
alter table ledger.cards enable row level security;
alter table ledger.card_revisions enable row level security;
alter table ledger.card_printings enable row level security;
alter table ledger.custom_card_rules enable row level security;
alter table ledger.ruleset_versions enable row level security;
alter table ledger.cube_versions enable row level security;
alter table ledger.cube_version_cards enable row level security;
alter table ledger.basic_land_options enable row level security;
alter table ledger.cube_change_log enable row level security;
alter table ledger.card_imports enable row level security;
revoke all on all tables in schema ledger from public, anon, authenticated, service_role;
revoke all on function ledger.reject_catalog_mutation() from public, anon, authenticated, service_role;
revoke all on function ledger.guard_ruleset_version() from public, anon, authenticated, service_role;
revoke all on function ledger.guard_cube_children() from public, anon, authenticated, service_role;
revoke all on function ledger.guard_cube_version() from public, anon, authenticated, service_role;

commit;
