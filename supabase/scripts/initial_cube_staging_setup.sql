-- Module 2B operational staging, development only. Not a permanent schema migration.
-- Use only with the approved initial manifest.
begin;
create table ledger.initial_cube_import_stage (
  chunk_no integer primary key check (chunk_no between 1 and 120),
  payload text not null check (
    length(payload) = case when chunk_no = 120 then 1720 else 12000 end
    and payload ~ '^[A-Za-z0-9+/]+={0,2}$'
  )
);
comment on table ledger.initial_cube_import_stage is 'Temporary private staging for the approved Module 2B initial manifest, SHA-256 bea6141b1c8e3a7101e723cf5cec2bd62589271dc8c621d73558d950c35e6a02. Not application data.';
alter table ledger.initial_cube_import_stage enable row level security;
revoke all on ledger.initial_cube_import_stage from public, anon, authenticated, service_role;
commit;
