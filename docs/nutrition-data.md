# Health app – Nutrition data decisions

Nov 2, 2026 · the user

> The user's document, written in the Claude project "Nutrient Labels for app" and
> added here unchanged (2026-11-02). Every decision in it is the user's
> ([dev_user]; the history before 2026-11-20 is in a private repo). Built since: the three
> tables in the app (`ios/HealthApp/FoodTables.sqlite`, made by `scripts/food-tables.mts`, read by `HealthCore/FoodTables.swift`), the
> barcode through Open Food Facts, and pasted profiles through the label parser
> (`Micros.parseLabelText` in `HealthCore/Micros.swift`). Changed once, 2026-11-21: the label photo
> option taken out (barcode only, your decision).

## Summary

Food nutrient profiles are built per 100 g from three open food composition tables plus the official package label. For now the profiles are generated in the Claude project "Nutrient Labels for app" and entered into the app; later the tables will be imported into the app's own database. One open problem remains: how a user adds a known Finnish supermarket product in the app (see the last section).

## Data sources and priority

The official label always wins for the product it belongs to; the tables fill everything else, Nordic data first.

| Priority | Source | Used for | Matching ID |
| --- | --- | --- | --- |
| 1 | Official label (S-kaupat, K-Ruoka, Prisma, manufacturer site) | Energy, macros, fibre, sodium, labelled vitamins and minerals | EAN |
| 2 | Fineli (THL, Finland), release 20 | Main source for all other nutrients | FOODID, e.g. 11005 |
| 3 | Matvaretabellen (Mattilsynet, Norway) | Fills Fineli blanks; Nordic cross-check, especially iodine | FOODID, e.g. 05.034 |
| 4 | USDA FoodData Central, SR Legacy (2018) | Only what Nordic tables lack: amino acids except tryptophan, B5, choline, betaine, lutein + zeaxanthin, other carotenoids, CLA, caffeine, theobromine | FDCID |
| 5 | Literature estimates | Not in any table: biotin (B7), beta-glucan, polyphenols, alkylresorcinols, phytic acid, oxalate and other bioactives | – |

- Mixed products without ingredient percentages are built from the matching single ingredients, weighted by the label order (EU rule: descending by weight) or the Fineli recipe.
- Danish Frida (DTU) was considered as an extra Nordic gap-filler but not added yet.

## Prepared data files

The raw downloads were converted into three uniform tables; only these go into the Claude project, not the raw packages.

| File | Foods | Size | Built from |
| --- | --- | --- | --- |
| fineli\_per100g.csv | 4238 | 1.5 MB | Fineli open data, Peruspaketti 2 (74 components) |
| matvaretabellen\_per100g.csv | 2121 | 0.5 MB | Matvaretabellen API, /api/en/foods.json |
| usda\_per100g.csv | 7793 | 2.9 MB | FoodData Central SR Legacy, JSON (2018-04) |

Shared format:

- One row per food, values per 100 g, UTF-8, `;` separator, decimal point.
- Same column names and units in all three, e.g. `Iron mg`, `Selenium µg`, `Vitamin B9 µg`; molybdenum and fluoride converted to µg, EPA/DPA/DHA to mg.
- `Carbohydrates g` = available carbohydrate (fibre excluded) in every file; USDA's by-difference value had fibre subtracted.
- USDA has no omega-3/omega-6 totals; they were summed from individual fatty acids.
- An empty cell means not analysed, never zero.
- Matvaretabellen IDs must be read as text (leading zero, e.g. `05.034`).

## Profile format rules

Profiles are machine-parseable lines so they can be imported into the app without editing.

- Per 100 g as sold (frozen, raw, dry) unless stated otherwise.
- One line per nutrient, `Name amount unit` (e.g. `Vitamin C 45.0 mg`), in a single plain-text block; consistent names and units every time.
- Fixed order: energy (kcal, kJ) → protein → 18 amino acids → carbohydrates, sugars, starch, fibre, beta-glucan → fats (total, SFA, MUFA, PUFA, omega-6, omega-3, EPA, DHA, trans, CLA) → cholesterol, phytosterols, organic acids → ash → minerals → vitamins (A, D, E, K1, K2, C, B1–B12, choline, betaine) → carotenoids → bioactive compounds.
- Zero values are omitted; unknown values are estimated, not omitted.
- Never included: water, net carbs, salt equivalent, niacin equivalents, total fatty acids, total carotenoids, retinol, soluble/insoluble fibre, individual sugars, casein/whey, individual fatty acids (linoleic, ALA, arachidonic) or any other subset line.
- Vitamin B3 = preformed niacin only.
- Bioactives always included when present (capsaicinoids, isoflavones, caffeine, theobromine, glucosinolates, polyphenols, alkylresorcinols, avenanthramides, phytic acid, oxalate etc.).
- Supplements: active compound only (e.g. `Creatine 87.9 g`), never counted as protein.
- Each profile opens with one or two sentences naming which values came from the label and the matching IDs from each table; at most two sentences of notes after the list.

## Cross-check rules

Every profile is compared against the closest foods in all three tables, and only meaningful disagreements are reported.

- Flag a nutrient when sources differ by more than 2× and the amount is above roughly 5% of daily need per 100 g.
- Fineli vs Matvaretabellen disagreement counts as a stronger warning than Fineli vs USDA.
- Expected Finland–US differences are ignored: selenium (Finnish fertiliser), iodine and vitamin D (fortification), fibre (analysis method).
- Flags go in one `Check:` line after the notes, e.g. `Check: Iodine Fineli 20 µg, Matvaretabellen 0.7 µg`. Nothing flagged → no line.
- The Fineli value is kept unless clearly wrong; then the profile states which value was used and why.

First real case: for four-grain flakes, Fineli 11005 gives 20 µg iodine while Matvaretabellen 05.034 gives 0.7 µg, so \~1 µg is used.

## Licensing and attribution

All three tables can be used freely in the app if each source is credited, e.g. on an About or Settings page.

| Source | Licence | Required |
| --- | --- | --- |
| Fineli | CC BY 4.0 | Credit "Terveyden ja hyvinvoinnin laitos, Fineli". The app must not look THL-made or THL-endorsed; Fineli is a registered trademark, so no Fineli name or logo in branding. |
| Matvaretabellen | CC BY 4.0 (the 2026 table; earlier ones were under NLOD) | Credit "Matvaretabellen 2026. Norwegian Food Safety Authority." and say what was changed. |
| USDA FoodData Central | Public domain | Citation recommended. |

Suggested app line: "Nutrient data: THL Fineli (CC BY 4.0), Matvaretabellen (Mattilsynet, CC BY 4.0), USDA FoodData Central."

## Interim workflow and later database import

Until the tables live in the app, foods are added by generating a profile in the Claude project and pasting it into the app.

1. Name the product in the Claude project (brand + product + pack size, e.g. "Kotimaista 4 Viljan hiutale 750 g").
2. Claude finds the label, fills the rest from the three tables and cross-checks.
3. Paste the plain-text block into the app; the app parses `Name amount unit` lines.

Later import plan (decided):

- Import the downloaded packages into the app's own database at build time; do not call the Fineli or Matvaretabellen APIs live. Matvaretabellen updates once a year (autumn); Fineli and SR Legacy change rarely.
- Keep Fineli's portion data (foodaddunit.csv, foodunit\_EN.csv) for logging by dl, piece or portion, and its recipes (contribfood.csv) for mixed dishes.
- Store a source per value: label, Fineli, Matvaretabellen, USDA or estimate.

## Open problem: adding a Finnish supermarket product

Not decided yet. The core issue: label data (EAN, macros, ingredients) and full nutrient data (Fineli etc.) live in different places, and no open Finnish source gives both.

Ways to get the label data:

| Option | Pros | Cons |
| --- | --- | --- |
| Barcode scan → Open Food Facts lookup by EAN | Open data, free API, many Finnish products | Incomplete and sometimes outdated; macros only |
| Paste a profile generated in this Claude project | Already works; full micronutrients and cross-check | Manual, outside the app |
| Store product pages (S-kaupat, K-Ruoka) | Most current Finnish labels | No open API; scraping may break terms of use |
| GS1 Finland product data (Synkka) | Official, complete | Commercial, not open |

Candidate flow:

1. Scan the barcode or search by name; if the EAN is already in the app's product table, done.
2. Otherwise fetch label values (Open Food Facts) and let the user confirm them.
3. App suggests the closest Fineli food (or a mix by ingredient order) as the micronutrient base; user accepts or picks another.
4. Label values override the base; save the product under its EAN with a source per value, so it is instant next time.
