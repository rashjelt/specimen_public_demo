# Data credits

The files here are extracts of open food composition data, bundled into the
app as `ios/HealthApp/FoodTables.sqlite` (`npm run food:tables`). The rest of
this repository has no licence; these sources keep their own.

| File | Source | Licence |
|---|---|---|
| `fineli_per100g.csv` | [Fineli](https://fineli.fi), Finnish Institute for Health and Welfare (THL), open data release 20 | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Credit: "Terveyden ja hyvinvoinnin laitos, Fineli". Changed: extracted into this one file, columns renamed. The app is not made or endorsed by THL; Fineli is THL's registered trademark. |
| `matvaretabellen_per100g.csv` | Matvaretabellen, Norwegian Food Safety Authority (Mattilsynet), the 2026 version | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Credit: "[Matvaretabellen 2026](https://www.matvaretabellen.no). Norwegian Food Safety Authority." Changed: extracted into this one file, columns renamed. |
| `usda_per100g.csv` | USDA FoodData Central, SR Legacy (2018) | Public domain (U.S. Government work) |
| `openfoodfacts.csv` | The app's own list mapping [Open Food Facts](https://world.openfoodfacts.org) ingredient and category ids to the foods above | Open Food Facts is under the [Open Database License (ODbL) 1.0](https://opendatacommons.org/licenses/odbl/1-0/), its contents under the Database Contents License 1.0; this list is offered under the ODbL 1.0 too. |
| `crosswalk.csv` | The app's own links from a Fineli food to its match in Matvaretabellen and USDA, with the tables' ids and names | the three tables' licences above |

The app shows credits where the data appears: "Nutrient data: THL
Fineli (CC BY 4.0), Matvaretabellen (Mattilsynet, CC BY 4.0), USDA FoodData
Central." under the food tables, and "Barcode data: Open Food Facts (Open
Database License)." in Settings. Barcode lookups read Open Food Facts' API
at the time of the scan; none of its product data is stored here.
