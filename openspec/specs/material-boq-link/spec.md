# material-boq-link

## Purpose

Linking materials to BOQ items with a quantity-per-unit conversion factor, enabling derived "Required", "Ordered", and "Consumed" quantities on the Materials page for procurement planning and consumption tracking.

## Requirements

### Requirement: Link materials to BOQ items with a conversion factor
When a material is in a project, the system SHALL allow users to link it to one or more BOQ items from that project, specifying a `quantity_per_unit` factor (how many units of the material are needed per 1 unit of the BOQ item).

#### Scenario: Creating a link
- **GIVEN** a material "OPC Cement" is tracked in project "Site A"
- **AND** a BOQ item "RCC Footing" (m³) exists in project "Site A"
- **WHEN** a user creates a link with `quantity_per_unit = 7.5`
- **THEN** the link is stored and the material's Required quantity reflects this relationship

#### Scenario: Multiple materials per BOQ item
- **GIVEN** BOQ item "RCC Footing" requires Cement, Aggregate, and Steel
- **WHEN** links are created for each material
- **THEN** each material shows its own Required quantity derived from the same BOQ item

#### Scenario: One material serving multiple BOQ items
- **GIVEN** material "OPC Cement" is linked to both "RCC Footing" and "RCC Column"
- **WHEN** the system computes Required quantity
- **THEN** it sums the contributions from all linked BOQ items

#### Scenario: Editing a link's conversion factor
- **WHEN** a user changes `quantity_per_unit` from 7.5 to 8.0 on an existing link
- **THEN** the material's Required quantity updates accordingly

#### Scenario: Deleting a link
- **WHEN** a user deletes a link between a material and a BOQ item
- **THEN** that BOQ item no longer contributes to the material's Required quantity

### Requirement: Compute Required quantity from linked BOQ items
The system SHALL compute a material's Required quantity as the sum of `(boq_item.quantity × link.quantity_per_unit)` for all linked, active BOQ items.

#### Scenario: Basic calculation
- **GIVEN** material "OPC Cement" is linked to:
  - BOQ item "RCC Footing" (quantity = 100 m³) with `quantity_per_unit = 7.5`
  - BOQ item "RCC Column" (quantity = 50 m³) with `quantity_per_unit = 8.0`
- **WHEN** the system computes Required
- **THEN** Required = (100 × 7.5) + (50 × 8.0) = 750 + 400 = 1150 bags

#### Scenario: Only active BOQ items are included
- **GIVEN** material "OPC Cement" is linked to:
  - BOQ item "RCC Footing" (status = `active`, quantity = 100)
  - BOQ item "RCC Column" (status = `omitted`, quantity = 50)
- **WHEN** the system computes Required
- **THEN** only the active item's contribution is included (100 × quantity_per_unit)

#### Scenario: No links
- **GIVEN** a material has no links to any BOQ items
- **WHEN** the system computes Required
- **THEN** Required = 0

### Requirement: Compute Ordered quantity from GRN transactions
The system SHALL compute a material's Ordered quantity as the sum of `quantity` from all `grn` (Goods Received Note) transactions for that material in that project.

#### Scenario: Multiple GRN transactions
- **GIVEN** material "OPC Cement" in project "Site A" has transactions:
  - GRN: 500 bags on 2026-11-01
  - GRN: 300 bags on 2026-11-15
  - Issue: 200 bags on 2026-11-10
- **WHEN** the system computes Ordered
- **THEN** Ordered = 500 + 300 = 800 bags (issue is not counted)

#### Scenario: No GRN transactions
- **GIVEN** a material has no GRN transactions
- **WHEN** the system computes Ordered
- **THEN** Ordered = 0

### Requirement: Compute Consumed quantity from issue transactions
The system SHALL compute a material's Consumed quantity as the sum of `quantity` from all `issue` transactions for that material in that project.

#### Scenario: Multiple issue transactions
- **GIVEN** material "OPC Cement" in project "Site A" has transactions:
  - Issue: 200 bags on 2026-11-05
  - Issue: 150 bags on 2026-11-20
  - GRN: 500 bags on 2026-11-01
- **WHEN** the system computes Consumed
- **THEN** Consumed = 200 + 150 = 350 bags (GRN is not counted)

#### Scenario: Returns do not reduce consumed
- **GIVEN** a material has an `issue` of 200 and a `return` of 50
- **WHEN** the system computes Consumed
- **THEN** Consumed = 200 (returns affect stock, not consumption tracking)

### Requirement: Display Required, Ordered, and Consumed on the Materials table
The Materials page's Current Stock table SHALL display columns for Required, Ordered, and Consumed quantities alongside existing columns.

#### Scenario: Column display
- **WHEN** a user views the Materials > Current Stock table
- **THEN** columns appear in this order: Material, Category, Required, Ordered, Consumed, On Hand, Reorder At, Unit Cost, Status, Actions

#### Scenario: Visual indicator for under-ordered
- **GIVEN** a material has Required = 1000 and Ordered = 600
- **WHEN** the user views the table
- **THEN** the Required value is visually highlighted (e.g., amber/orange text) to indicate a shortfall

#### Scenario: Visual indicator for over-consumed
- **GIVEN** a material has Ordered = 800 and Consumed = 900
- **WHEN** the user views the table
- **THEN** the Consumed value is visually highlighted (e.g., red text) to indicate over-consumption

### Requirement: Summary metrics for procurement alerts
The Materials page header SHALL show counts of materials that are under-ordered or over-consumed.

#### Scenario: Under-ordered count
- **GIVEN** project has 3 materials where Required > Ordered
- **WHEN** the user views the Materials page
- **THEN** the header shows "3 under-ordered" with an amber warning icon

#### Scenario: Over-consumed count
- **GIVEN** project has 2 materials where Consumed > Ordered
- **WHEN** the user views the Materials page
- **THEN** the header shows "2 over-consumed" with a red warning icon

### Requirement: Link management UI
The system SHALL provide a "Link to BOQ" action on each material row, opening a dialog to manage that material's BOQ item links.

#### Scenario: Opening the link dialog
- **WHEN** a user clicks "Link BOQ" on a material row
- **THEN** a dialog opens showing:
  - Existing links with BOQ item description and editable `quantity_per_unit`
  - An "Add Link" section to link to additional BOQ items

#### Scenario: Adding a new link from the dialog
- **WHEN** a user selects a BOQ item from the dropdown, enters a `quantity_per_unit`, and clicks "Add"
- **THEN** the link is created and appears in the existing links list

#### Scenario: BOQ items already linked are excluded from selection
- **WHEN** a material is already linked to "RCC Footing"
- **THEN** "RCC Footing" does not appear in the available BOQ items dropdown
