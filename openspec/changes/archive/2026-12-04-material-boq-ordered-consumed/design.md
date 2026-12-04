## Context

The Materials page (`packages/app/src/pages/MaterialsPage.tsx`) currently tracks per-project inventory via two tabs:
- **Current Stock**: Shows `project_materials` rows with `on_hand`, `reorder_point`, `unit_cost`, and a status badge derived from stock levels
- **Transaction History**: Shows `material_transactions` (GRN, issue, return, adjustment) sorted by date

Materials are org-scoped (`materials` catalogue), then added to projects via `project_materials`. Transactions update `on_hand` via a database trigger (`update_stock_on_transaction` in migration 002).

BOQ items (`boq_items`) exist per-project with quantities and unit rates but have **no relationship** to materials today. The user wants to show:
1. **Required** — how much material the project needs (from BOQ)
2. **Ordered** — how much was purchased (sum of GRN)
3. **Consumed** — how much was used (sum of issue)

The fundamental gap is the missing link between materials and BOQ items. A simple FK won't suffice because:
- One BOQ item (e.g., "RCC Footing m³") requires multiple materials (cement, aggregate, steel)
- One material (e.g., cement) is used by multiple BOQ items (footings, columns, beams)
- The relationship needs a **conversion factor** (how many bags of cement per m³ of footing)

## Goals / Non-Goals

**Goals:**
- Surface "Required" (from BOQ), "Ordered" (GRN sum), and "Consumed" (issue sum) on the Materials stock table
- Allow linking materials to BOQ items with a `quantity_per_unit` conversion factor
- Compute totals efficiently without expensive joins on every page load
- Provide visual cues for under-ordered (required > ordered) and over-consumed (consumed > ordered) states

**Non-Goals:**
- Automatic material requisition generation — out of scope, procurement workflow is a separate feature
- Material-level costing/budgeting tied to BOQ amounts — EVM tracking already lives on `boq_items` and `activities`
- Linking materials to `boq_code_catalog` (the taxonomy) rather than `boq_items` (project-level) — the user specifically wants project-level BOQ quantity linkage
- Historical ordered/consumed tracking per period — the current totals suffice; date-range filtering is a future enhancement

## Decisions

**1. Create a `boq_material_links` join table, not a FK on either side.**
A many-to-many relationship is the only correct model: one material → many BOQ items, one BOQ item → many materials. Each link carries a `quantity_per_unit` factor (decimal).
*Alternative considered:* Add a `material_ids` array column to `boq_items`. Rejected — arrays don't support per-link attributes like `quantity_per_unit`, and RLS on array elements is fragile.

**2. Required = Σ (linked BOQ item quantity × link.quantity_per_unit) for active BOQ items only.**
Summed at query time via a simple join. If a BOQ item is `omitted`, `variation`, or `provisional`, exclude it from the required calculation unless explicitly flagged for inclusion (default: only `active`).

**3. Ordered = sum of `grn` transactions; Consumed = sum of `issue` transactions.**
Already derivable from `material_transactions`. Add two database functions or views:
- `get_material_ordered(project_id, material_id)` → sum of `quantity` where `txn_type = 'grn'`
- `get_material_consumed(project_id, material_id)` → sum of `quantity` where `txn_type = 'issue'`

Alternatively, fetch all transactions client-side and compute (current approach for `on_hand` trigger already does this server-side). For consistency and performance on large projects, server-side aggregates are preferred.

**4. The UI computes "under-ordered" and "over-consumed" client-side from the fetched totals.**
No new database columns — these are display-only derivations.

**5. BOQ link management lives in a dedicated "Link to BOQ" dialog, accessible from each material row's action menu.**
Not on the main Add Material dialog (which picks from the org catalogue) — linking happens after the material is already in the project.
*Alternative considered:* Inline expandable rows showing linked BOQ items. Rejected — adds visual complexity; a modal keeps the table scannable.

**6. `quantity_per_unit` is decimal (not integer) to support fractional rates.**
Example: 0.35 m³ of aggregate per 1 m² of plastering; 7.5 bags of cement per 1 m³ of RCC.

**7. Display column order: Material | Category | Required | Ordered | Consumed | On Hand | Reorder At | Unit Cost | Status | Actions.**
"Required" comes first to anchor procurement planning context, followed by the inflow (Ordered), outflow (Consumed), and resulting stock (On Hand).

**8. Status badge logic remains unchanged (based on `on_hand` vs `reorder_point`).**
A new "Procurement" status ("Under-ordered") could be added but is out of scope for this change — the visual comparison of Required vs Ordered columns already surfaces this.

## Risks / Trade-offs

- [Many-to-many links add N×M complexity to data management] → Mitigated by keeping the UI focused: "Link to BOQ" shows only unlinked, active BOQ items for the same project. Linking is optional — materials with no links simply show Required = 0.
- [Stale Required figures if BOQ quantities change] → Required is computed live at query time, so it always reflects current BOQ values. No denormalization drift.
- [Performance on large projects with hundreds of materials and thousands of BOQ items] → The required calculation joins `boq_material_links` (small) to `boq_items` (medium) and sums; transaction sums are on indexed `project_id + material_id`. If this proves slow, add a materialized view or denormalized `required` column updated by trigger. Start with the simple approach.
- [Conversion factor mistakes (entering 7.5 instead of 0.075)] → The UI should show "(bags of Cement per 1 m³ of RCC Footing)" inline for clarity; consider a "calculated preview" showing projected total. Out of scope for this change — initial release trusts user input, can iterate.

## Migration Plan

1. **Migration 019_boq_material_links.sql**
   - Create `boq_material_links` table with FK to `boq_items` and `materials`, plus `quantity_per_unit` and audit fields
   - Add RLS policies mirroring `project_materials` (project-scoped, org membership check)
   - Create helper functions `get_material_required(project_id, material_id)`, `get_material_ordered(project_id, material_id)`, `get_material_consumed(project_id, material_id)`

2. **Ship UI changes in the same release**
   - Add columns to table
   - Add "Link to BOQ" action
   - Extend `useQuery` to fetch required/ordered/consumed per material (can be a single RPC call returning all three aggregates)

3. **No data backfill** — existing projects have no links, so Required = 0 until users create links. This is correct behavior, not a bug.

4. **Rollback**: Drop the new table and functions; the existing columns and RLS stay intact.
