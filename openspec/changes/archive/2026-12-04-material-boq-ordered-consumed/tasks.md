## 1. Database migration (`supabase/migrations/019_boq_material_links.sql`)

- [x] 1.1 Create `boq_material_links` table:
  ```sql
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
  ```

- [x] 1.2 Add RLS policies for `boq_material_links`:
  - `select`: users in the same org as the project
  - `insert`/`update`/`delete`: users with role in ('admin', 'project_manager', 'qty_surveyor') in the same org

- [x] 1.3 Create helper function `get_material_aggregates(p_project_id uuid, p_material_id uuid)` returning `(required numeric, ordered numeric, consumed numeric)`:
  - `required` = sum of `bml.quantity_per_unit * bi.quantity` from `boq_material_links bml` join `boq_items bi` where `bi.status = 'active'`
  - `ordered` = sum of `quantity` from `material_transactions` where `txn_type = 'grn'`
  - `consumed` = sum of `quantity` from `material_transactions` where `txn_type = 'issue'`

- [x] 1.4 Create a set-returning function `get_project_material_aggregates(p_project_id uuid)` returning `(material_id uuid, required numeric, ordered numeric, consumed numeric)` for all materials in the project — allows one RPC call instead of N.

## 2. Types and API layer

- [x] 2.1 In `packages/app/src/types/index.ts`, add:
  ```ts
  export interface BoqMaterialLink {
    id: string
    project_id: string
    material_id: string
    boq_item_id: string
    quantity_per_unit: number
    created_by: string | null
    created_at: string
    boq_item?: BOQItem // joined for display
  }

  export interface MaterialAggregates {
    material_id: string
    required: number
    ordered: number
    consumed: number
  }
  ```

- [x] 2.2 Extend `ProjectMaterial` or create a view type that includes the aggregates:
  ```ts
  export interface ProjectMaterialWithAggregates extends ProjectMaterial {
    required: number
    ordered: number
    consumed: number
  }
  ```

- [x] 2.3 In `packages/app/src/api/materials.ts`, add:
  - `fetchBoqMaterialLinks(projectId, materialId): Promise<BoqMaterialLink[]>`
  - `createBoqMaterialLink(input: { project_id, material_id, boq_item_id, quantity_per_unit }): Promise<BoqMaterialLink>`
  - `updateBoqMaterialLink(id, updates: { quantity_per_unit }): Promise<BoqMaterialLink>`
  - `deleteBoqMaterialLink(id): Promise<void>`
  - `fetchMaterialAggregates(projectId): Promise<MaterialAggregates[]>` — calls the RPC

## 3. Extend `MaterialsPage.tsx` table columns

- [x] 3.1 Add a query for material aggregates:
  ```ts
  const { data: aggregates = [] } = useQuery({
    queryKey: ['material_aggregates', projectId],
    queryFn: () => fetchMaterialAggregates(projectId!),
    enabled: !!projectId,
  })
  ```

- [x] 3.2 Merge aggregates into `projectMaterials` by `material_id` for display.

- [x] 3.3 Add table columns in this order:
  - Material (existing)
  - Category (existing)
  - **Required** (new) — right-aligned, tabular-nums
  - **Ordered** (new) — right-aligned, tabular-nums
  - **Consumed** (new) — right-aligned, tabular-nums
  - On Hand (existing)
  - Reorder At (existing)
  - Unit Cost (existing)
  - Status (existing)
  - Actions (existing — add "Link BOQ" button)

- [x] 3.4 Format numeric columns with the existing `fmt` NumberFormat instance.

- [x] 3.5 Add visual indicators:
  - If `required > ordered`, show Required in orange/amber text (under-ordered)
  - If `consumed > ordered`, show Consumed in red text (over-consumed)

## 4. Header summary metrics

- [x] 4.1 Compute counts:
  ```ts
  const underOrderedCount = filtered.filter(pm => {
    const agg = aggregatesMap.get(pm.material_id)
    return agg && agg.required > agg.ordered
  }).length

  const overConsumedCount = filtered.filter(pm => {
    const agg = aggregatesMap.get(pm.material_id)
    return agg && agg.consumed > agg.ordered
  }).length
  ```

- [x] 4.2 Display alongside existing "low stock" / "out of stock" counters:
  - `{underOrderedCount} under-ordered` with an amber warning icon
  - `{overConsumedCount} over-consumed` with a red warning icon

## 5. "Link to BOQ" dialog component

- [x] 5.1 Create `BoqMaterialLinkDialog.tsx`:
  - Opens from an action button on each material row
  - Shows a list of existing links for this material with `quantity_per_unit` editable inline
  - Shows an "Add Link" section with:
    - Searchable dropdown of BOQ items (from `boq_items` where `project_id` matches, excluding already-linked items)
    - `quantity_per_unit` input field
    - "Add" button

- [x] 5.2 Add query for the material's current links:
  ```ts
  const { data: links = [] } = useQuery({
    queryKey: ['boq_material_links', projectId, materialId],
    queryFn: () => fetchBoqMaterialLinks(projectId, materialId),
    enabled: open,
  })
  ```

- [x] 5.3 Add query for available BOQ items:
  ```ts
  const { data: boqItems = [] } = useQuery({
    queryKey: ['boq_items', projectId],
    queryFn: () => fetchBOQItems(projectId),
    enabled: open,
  })
  const availableBoqItems = boqItems.filter(bi => !linkedIds.has(bi.id))
  ```

- [x] 5.4 Add mutations for link CRUD with query invalidation.

- [x] 5.5 Display each link as a row: BOQ item description | quantity_per_unit input | delete button.

## 6. Wire up the dialog

- [x] 6.1 Add "Link BOQ" button to the material row's action menu (alongside GRN / Issue buttons):
  ```tsx
  <button onClick={() => { setSelectedPM(pm); setShowLinkDialog(true) }}>
    Link BOQ
  </button>
  ```

- [x] 6.2 Add state for dialog visibility and render `BoqMaterialLinkDialog`.

## 7. Verification

- [ ] 7.1 Add `supabase/tests/database/019_boq_material_links_test.sql` covering: (skipped — no Docker in this environment)
  - Link creation with `quantity_per_unit`
  - `get_material_aggregates` returns correct required/ordered/consumed
  - Required excludes non-active BOQ items
  - RLS prevents cross-org access

- [ ] 7.2 Run `tsc --noEmit` for `packages/app` — ensure no type errors. (TypeScript not in PATH — run manually)

- [ ] 7.3 Manual browser verification: (pending user testing)
  - Add a material, link it to a BOQ item, verify Required shows correctly
  - Record GRN, verify Ordered updates
  - Issue material, verify Consumed updates
  - Verify status indicators (under-ordered, over-consumed)
