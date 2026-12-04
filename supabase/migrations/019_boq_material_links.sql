-- =====================================================================
-- Migration 019: BOQ-Material Links
-- Links materials to BOQ items for derived Required/Ordered/Consumed quantities
-- =====================================================================

-- -------------------------
-- boq_material_links table
-- Many-to-many relationship: materials <-> boq_items with quantity_per_unit factor
-- -------------------------
create table boq_material_links (
  id               uuid primary key default uuid_generate_v4(),
  project_id       uuid not null references projects on delete cascade,
  material_id      uuid not null references materials on delete restrict,
  boq_item_id      uuid not null references boq_items on delete cascade,
  quantity_per_unit numeric(18, 6) not null default 1,
  created_by       uuid references profiles,
  created_at       timestamptz not null default now(),
  unique (project_id, material_id, boq_item_id)
);

-- Index for efficient lookups
create index boq_material_links_project_material_idx
  on boq_material_links (project_id, material_id);

-- -------------------------
-- Row-Level Security
-- -------------------------
alter table boq_material_links enable row level security;

-- Read: users in the same org as the project
create policy "boq_material_links: read" on boq_material_links
  for select using (
    project_id in (
      select id from projects
      where org_id = (select org_id from profiles where id = auth.uid())
    )
  );

-- Write: users with appropriate roles in the same org
create policy "boq_material_links: write" on boq_material_links
  for all using (
    project_id in (
      select id from projects
      where org_id = (select org_id from profiles where id = auth.uid())
    )
    and (select role from profiles where id = auth.uid()) in
        ('admin', 'project_manager', 'qty_surveyor')
  );

-- -------------------------
-- Helper function: get aggregates for a single material in a project
-- Returns (required, ordered, consumed) as a single row
-- -------------------------
create or replace function get_material_aggregates(
  p_project_id uuid,
  p_material_id uuid
)
returns table (
  required numeric,
  ordered numeric,
  consumed numeric
)
language sql
stable
security definer
as $$
  select
    -- Required: sum of (boq_item.quantity × link.quantity_per_unit) for active BOQ items
    coalesce((
      select sum(bi.quantity * bml.quantity_per_unit)
      from boq_material_links bml
      join boq_items bi on bi.id = bml.boq_item_id
      where bml.project_id = p_project_id
        and bml.material_id = p_material_id
        and bi.status = 'active'
    ), 0) as required,

    -- Ordered: sum of GRN transactions
    coalesce((
      select sum(mt.quantity)
      from material_transactions mt
      where mt.project_id = p_project_id
        and mt.material_id = p_material_id
        and mt.txn_type = 'grn'
    ), 0) as ordered,

    -- Consumed: sum of issue transactions
    coalesce((
      select sum(mt.quantity)
      from material_transactions mt
      where mt.project_id = p_project_id
        and mt.material_id = p_material_id
        and mt.txn_type = 'issue'
    ), 0) as consumed
$$;

-- -------------------------
-- Helper function: get aggregates for ALL materials in a project (batch)
-- More efficient than N individual calls
-- -------------------------
create or replace function get_project_material_aggregates(p_project_id uuid)
returns table (
  material_id uuid,
  required numeric,
  ordered numeric,
  consumed numeric
)
language sql
stable
security definer
as $$
  select
    pm.material_id,

    -- Required: sum of (boq_item.quantity × link.quantity_per_unit) for active BOQ items
    coalesce((
      select sum(bi.quantity * bml.quantity_per_unit)
      from boq_material_links bml
      join boq_items bi on bi.id = bml.boq_item_id
      where bml.project_id = p_project_id
        and bml.material_id = pm.material_id
        and bi.status = 'active'
    ), 0) as required,

    -- Ordered: sum of GRN transactions
    coalesce((
      select sum(mt.quantity)
      from material_transactions mt
      where mt.project_id = p_project_id
        and mt.material_id = pm.material_id
        and mt.txn_type = 'grn'
    ), 0) as ordered,

    -- Consumed: sum of issue transactions
    coalesce((
      select sum(mt.quantity)
      from material_transactions mt
      where mt.project_id = p_project_id
        and mt.material_id = pm.material_id
        and mt.txn_type = 'issue'
    ), 0) as consumed

  from project_materials pm
  where pm.project_id = p_project_id
$$;
