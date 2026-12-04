## Why

The Materials page currently tracks only **on-hand stock** (via GRN and issue transactions), but provides no visibility into how material quantities relate to project requirements. A site engineer or QS must cross-reference the BOQ manually to understand:
- How much material the project actually needs (derived from BOQ quantities)
- How much has been ordered/purchased (sum of GRN transactions)
- How much has been consumed (sum of issue transactions)

This gap forces frequent tab-switching and manual calculation, especially during procurement planning and progress monitoring. Without these figures side-by-side, overstocking and understocking both slip through undetected until they cause delays.

## What Changes

### 1. Link materials to BOQ items
Introduce a linking relationship between `materials` and `boq_items` via a new `boq_material_links` join table, allowing multiple materials to contribute to a single BOQ item (e.g., cement + aggregate + steel → "RCC Footing") and a single material to serve multiple BOQ items.

### 2. Add "Required", "Ordered", and "Consumed" columns to the Materials table
On the Current Stock tab:
- **Required**: Total quantity required for this project, derived from linked BOQ items (sum of `boq_items.quantity × link.quantity_per_unit` for all linked, active BOQ items)
- **Ordered**: Total quantity purchased, computed as sum of `grn` transactions for this material on this project
- **Consumed**: Total quantity consumed, computed as sum of `issue` transactions for this material on this project

Display order: Material | Category | Required | Ordered | Consumed | On Hand | Reorder At | Unit Cost | Status | Actions

### 3. Add BOQ link management UI
On the "Add Material" / "Edit Material to Project" dialog, allow users to link/unlink BOQ items and specify "quantity per unit" for each link (how many units of this material are needed per 1 unit of the BOQ item).

### 4. Computed rollup for quick visibility
Show summary metrics at the top of the page alongside existing counters:
- "X materials under-ordered" (required − ordered > 0)
- "X materials over-consumed" (consumed > ordered)

## Capabilities

### New Capabilities
- `material-boq-link`: Link materials to BOQ items with a quantity-per-unit conversion factor, enabling derived "required" quantities on the Materials page

### Modified Capabilities
- (none — no existing spec governs the Materials page; this change defines the linkage capability fresh)

## Impact

- **Database**: New `boq_material_links` table (`id`, `project_id`, `material_id`, `boq_item_id`, `quantity_per_unit`, `created_by`, `created_at`); RLS policies matching `project_materials` pattern
- **Frontend**: `MaterialsPage.tsx` gains Required/Ordered/Consumed columns, computed from transactions + links; dialog expanded for link management
- **Types/API**: New `BoqMaterialLink` type and CRUD functions in `packages/app/src/api/materials.ts`
- **No breaking changes**: The existing `on_hand`, transaction flow, and catalogue remain intact
