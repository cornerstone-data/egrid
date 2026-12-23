# Expected departures from Open Grid Emissions

This fork aligns with [Open Grid Emissions](https://github.com/singularity-energy/open-grid-emissions) (OGE) on matching units, generators, plants and regions, and on how gaps in the data are handled for particular facilities. It keeps eGRID's existing estimation methods. Where the two differ for that reason, eGRID and OGE results are expected to differ. This page lists the known cases, including some from pull requests that are still open (marked "open") so that a comparison of the two doesn't treat them as errors.

Each entry gives what eGRID does, what OGE does, the size of the difference in 2025 where it is known, and where it is tracked. Fixes that would need a new method in eGRID go to OGE instead of this fork.

Add an entry when a fix is declined as out of scope or when a known difference is found. Remove it once the two agree.

## Methods eGRID keeps

### Multi-fuel units without measured emissions use the primary fuel's factor

- **eGRID:** when EPA CAMPD doesn't measure a unit's CO2, the unit's total heat input is multiplied by the CO2 factor of its primary fuel. SO2 and NOx use the primary fuel's consumption or factor in the same way. Fuel at a plant/prime mover that is no unit's primary fuel isn't assigned to any unit, so its SO2 and NOx are left out.
- **OGE:** estimates emissions by fuel from EIA-923 fuel consumption allocated to generators. It fills CEMS CO2 gaps first from the unit's own CEMS data, then with a fuel-weighted factor from EIA-923, and only then with the primary fuel's factor.
- **Where it matters:** steel plants burning blast furnace gas with natural gas and coke oven gas, and pulp and paper mills burning wood with natural gas. The plant file's biomass adjustment then subtracts each plant's EIA-923 biomass CO2, which makes the error larger at a gas-primary unit that also burns wood.
- **Size in 2025:** fuel weighting would change CO2 at 1,523 estimated units: −1.34M short tons net and 8.4M gross before adjustments, and −0.30M short tons after the biomass and CHP adjustments. At the 151 plants that would change by more than 1,000 short tons, the total gap between eGRID and OGE unadjusted CO2 is 14.5M short tons. Fuel weighting would cut that to 7.9M. Examples (unadjusted CO2, short tons):

  | Plant | eGRID | With fuel weighting | OGE |
  |---|---|---|---|
  | 10245 ArcelorMittal Burns Harbor | 1,052,415 | 2,985,756 | 3,028,449 |
  | 54995 Indiana Harbor E 5 AC | 4,198,399 | 3,899,897 | 3,899,942 |
  | 10398 Cleveland Works | 1,621,002 | 1,342,548 | 1,342,547 |
  | 50192 International Paper Valliant | 1,651,323 | 1,809,850 | 1,809,787 |
  | 50810 Westrock Hodge | 1,988,238 | 1,780,403 | 1,780,341 |
  | 61148 Central San Juan | 1,863,292 | 1,581,751 | 1,581,699 |
  | 61147 Costa Sur | 2,746,648 | 2,909,543 | 2,909,445 |

  For NOx, the total gap at the 137 plants that would change would fall from 26.3k to 19.5k short tons. For SO2, at 159 plants, it would fall from 54.2k to 53.2k.
- **Related:** after the biomass-units second pass (#38), unit heat input exceeds EIA-923 total fuel by 30–46% at four plants (10017, 10244, 54638, 50472) and by 8–9% at three more (50900, 50397, 54099). Fuel at the prime-mover level is spread across CAMPD units and is also counted at the added biomass boilers. A fuel-based estimate, as OGE makes, would avoid this.
- **Tracked in:** #34 (closed as not planned). PR #44 implemented fuel weighting and was closed without merging; its description has the full analysis, and the branch `2025_P1-issue34-multifuel-co2` is kept.

### Some plants are stored under their EPA plant ID

- **eGRID:** where EPA CAMPD and EIA give a plant different IDs, eGRID stores it under the EPA ID and folds the EIA plant into it, using `xwalk_oris_epa.csv`. One EPA plant can stand for more than one EIA plant: for example H F Lee (EPA 2709) is EIA's Wayne County (7538) and Lee Combined Cycle (58215).
- **OGE:** uses EIA plant IDs for every plant, and maps CAMPD units to them with the EPA–EIA crosswalk.
- **Where it matters:** comparisons by plant ID. In 2025, 25 of the plants in OGE's file and not in eGRID's are EIA plants that eGRID stores under one of 10 EPA IDs. To compare these, map OGE's EIA IDs to eGRID's EPA IDs with `xwalk_oris_epa.csv` first. Matched this way, 24 of the 25 pairs have the same subregion in both models.
- **West Marinette:** eGRID stores West Marinette 34 (EIA 7799) under West Marinette (EPA 4076), in RFCW. OGE keeps 7799 separate, in MROE, and also puts 4076 in RFCW. EPA's eGRID2023 had 4076 in MROE. It moved to RFCW in eGRID2024, when EIA-860 changed the plant's NERC region from MRO to RFC. Marinette is in Wisconsin Public Service territory, next to Pulliam (MROE), so MROE may be right for both plants. This is unresolved.

### CHP flag and electric allocation

- **CHP flag:** eGRID flags a plant as CHP if EIA-860, EIA-923 or the previous eGRID year says so (`plant_file_create.R`). OGE flags only plants whose EIA-923 fuel for electricity is less than total fuel.
- **Where it matters:** both adjust the same plants. In 2025 every plant reporting fuel for heat has the EIA-923 CHP flag. The extra eGRID flags (162 in 2025) have an electric allocation factor of 1 and change no emissions. About 43 plants flagged by EIA-860 or the previous eGRID get no flag because they have no EIA-923 fuel; none of them reports fuel for heat.
- **CHP database:** neither project uses one. eGRID's `chp_database_{year}.csv` is joined with `left_join`, so it never flags a plant. #51 stopped reading it.
- **Electric allocation factor:** both use eGRID's formula with 0.8 and 0.75. eGRID calculates it once from each plant's annual totals; OGE calculates it for each subplant, month and fuel, and reports the fuel-weighted average.
- **Tracked in:** #46, which moved these notes here from FORK.md.

## Facility data where OGE has a gap

These are cases where eGRID handles a facility or a data gap that OGE does not yet handle. OGE issues are open for each, so the difference should go away once OGE adopts a fix.

| Difference | eGRID | OGE | Tracked in |
|---|---|---|---|
| SO2 and NOx that CAMPD leaves blank all year for a unit that ran | Estimated from EIA-923 with eGRID's emission factors (#22 for NOx; #52 for SO2) | Left unfilled | [OGE #153](https://github.com/singularity-energy/open-grid-emissions/issues/153) |
| Units that report steam load but no fuel to CAMPD, such as ADM Decatur 10865 | Heat input filled from EIA-923 (#22) | Treated as complete | [OGE #511](https://github.com/singularity-energy/open-grid-emissions/issues/511) |
| Boilers whose EIA-860 firing type is blank: Yellowstone Energy 50931 BLR1 and BLR2 | Fluidized bed from the state air permit, about 3,126 short tons SO2 (#47) | Standard boiler factor, about 31,270 short tons; the permit caps SO2 at 2,476 | [OGE #178](https://github.com/singularity-energy/open-grid-emissions/issues/178) |
| Frontera 55098, back on the ERCOT grid since 2023 | Included from 2024 (#25) | Excluded as not grid connected in every year | [OGE #513](https://github.com/singularity-energy/open-grid-emissions/issues/513), [PR #515](https://github.com/singularity-energy/open-grid-emissions/pull/515) |
| Okeechobee 60345 OCEC1A–C and York 55524 units 5 and 6, matched in OGE's manual crosswalk | Included | Removed as "Manual CAMD Excluded" | [OGE #514](https://github.com/singularity-energy/open-grid-emissions/issues/514), [PR #515](https://github.com/singularity-energy/open-grid-emissions/pull/515) |
| Anadarko 3006 CAMPD units 7 and 8 (EIA GEN1 and GEN2), which EIA moved from WFEC GenCo 55655 to Anadarko in 2025 | Counted once, at Anadarko | Counted at Anadarko and again as plant 55655 from the 2024 crosswalk: 52,510 MWh and 38,880 t CO2 | [OGE #516](https://github.com/singularity-energy/open-grid-emissions/issues/516) |
| OTH fuel at sulfuric acid plants Swift Creek 50474 (units E, F) and Simplot Phosphates 54472 (LURGI, MECS): steam from burning sulfur, no CO2 | Coded WH, zero emissions; Simplot keeps 1,260 t from its gas units (#35) | Coded MSB from heat content: about 315,000 t CO2 at Swift Creek and 288,000 t at Simplot. 50473 is also MSB but reports nothing in 2025 | [OGE #518](https://github.com/singularity-energy/open-grid-emissions/issues/518) |

## Facility data where eGRID has a gap

These are cases where OGE handles a facility or a data gap that eGRID's existing method does not. Fixing them in eGRID would need a new method, so they are left as they are.

| Difference | eGRID | OGE | Found in |
|---|---|---|---|
| Mountain Peak Power Station 68386 (CO), new in 2025: CAMPD has no data for its six turbines in June–September, while EIA-923 reports 792,078 MMBtu in those months | CAMPD units use CAMPD data only, so heat input is 586,246 MMBtu (CAMPD's three months) | Fills the missing months from EIA-923: 1,378,324 MMBtu | 2025 QA, `qa_all.qmd` ozone-season heat input check |
| Rumford Cogeneration 10495 (ME), boilers 6 and 7: primary fuel tire-derived fuel (TDF), also burning coal, wood and residual oil; EIA-923 reports their TDF sulfur content as 0 | SO2 is blank for both boilers, as in the published eGRID2024, because the primary fuel's sulfur content is 0 and a fuel-weighted estimate was declined (#34). Boiler CRECV (black liquor) has 204 short tons | Allocates all 12.78 million MMBtu to black liquor on one generator: 306.7 short tons SO2 | 2025 QA, positive NOx with missing SO2 check |

## Not yet compared

- **Fluidized bed coal SO2.** eGRID uses EIA's fluidized bed factors, which include in-bed sorbent capture, and counts Schedule 8C removal only where EIA's factor isn't used (#49). Whether OGE counts in-bed capture once or twice hasn't been checked. [OGE #248](https://github.com/singularity-energy/open-grid-emissions/issues/248) covers its fluidized bed SO2 factors.
