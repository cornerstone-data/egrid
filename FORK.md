# Fork notes

This repository is a fork of [USEPA/egrid](https://github.com/USEPA/egrid), maintained independently at [cornerstone-data/egrid](https://github.com/cornerstone-data/egrid). Full upstream git history is retained so original authors remain credited. The original MIT license and copyright notice in [LICENSE.md](LICENSE.md) are unchanged and continue to cover the upstream code. Fork modifications after `868b42b` are under [LICENSE-CORNERSTONE.txt](LICENSE-CORNERSTONE.txt).

## Fork point

The `main` branch of this repository reflects the code in the `development` branch of USEPA/egrid at upstream commit `868b42b` ("Updating read of EPA API data."). The upstream `main` branch at that time (`08eddc7`, 2025-06-12) was older than that `development` head, so `development` was merged into `main` here. All commits after `868b42b` are specific to this fork.

## Relationship to upstream

- Changes are not sent upstream as pull requests.
- Upstream fixes may be cherry-picked as needed; regular merges become harder as the code diverges.
- Supported data years: 2018 and later.

## Divergences from upstream

Add an entry here whenever this fork's behavior departs from upstream (date, files, reason).

- Puerto Rico 860m sheets and header row are detected by vintage instead of assumed; a warning is raised when Puerto Rico is absent (`scripts/1_production_model/data_clean_eia.R`).
- Output metadata links point to this repository rather than USEPA/egrid.
- 2026-12-11: Frontera 55098 is included from 2024, because it returned from the Mexican grid to ERCOT in 2023. `epa_plants_to_delete.csv` has a new `Last Year` column that ends a deletion (`unit_file_create.R`, `generator_file_create.R`, issue #17). Greenleaf One 10350 and New Gulf Power Facility 50137 also get Last Year 2021: their 2021 rows (not operating, retired) applied to every later year, so eGRID2023, eGRID2024 and 2025 left both out although they operate again.
- 2026-12-22: `name_matches.RData` is no longer tracked. `name_matching.R` rewrites it on every pipeline run, and the gzip header differs by operating system, so it showed as modified with identical contents.
- 2026-12-14: ozone-season (May-September) heat input and NOx are 0, not blank, for a unit or plant that has annual values but no values for May-September. They stay blank if the plant generated in May-September. Upstream left them blank. Applies to every data year (`unit_file_create.R`, `plant_file_create.R`, issue #3).
- 2026-12-10: CO2 that EPA CAMPD leaves blank for a unit's whole month stays blank when daily data are summed, so the unit file estimates it from heat input. Upstream sums it to 0 and labels it EPA/CAPD. Applies to every data year (`data_load_epa.R`, issue #16).
- 2026-12-11: heat input that EPA CAMPD leaves blank all year for a unit that ran stays blank, so it is filled from EIA-923; SO2 and NOx are treated the same if neither is reported. EIA-923 boiler matches now use heat from all fuels, and ADM Decatur 10865 units FBC1-9 are renamed CFB1-9 to match EIA. Applies to every data year (`data_load_epa.R`, `unit_file_create.R`, issue #16).
- 2026-12-11: at plants where EPA monitors only some units, fossil units that EPA does not monitor are added from EIA, limited to the plant's EIA-923 heat not already in EPA units; the fuel quantities used for their emission factors are limited by the same ratio. Upstream kept their generation but dropped their emissions. Plants whose EPA units cannot be matched to EIA are listed in the log and left unchanged. Applies to every data year (`unit_file_create.R`, issue #17).
- 2026-12-11: R S Nelson is one plant under its EIA ID, 1393; EPA's units under 50030 are renumbered to it. Upstream moved 1393 to 50030 and then deleted every 1393 row, losing coal unit 6's emissions. Applies to every data year (`unit_file_create.R`, `xwalk_oris_epa.csv`, issue #17).
- 2026-12-14: `qa_all.qmd` status messages count the table they check (five checks counted another table), and the positive-NOx, missing-SO2 check skips low-sulfur gases (issue #4).
- 2025 (2026-10-28): OTH fuel codes from Open Grid Emissions (`updated_oth_energy_source_codes.csv`) adopted for three plants in `og_oth_units_to_change_fuel_type.csv`: Neptune Gas Processing 56139 (OG), Chalmette Refining 50626 (PC), Kapaia 56258 (DFO). OGE's MSB codes for the phosphate plants 54472 and 50474 were not adopted, because their OTH units burn sulfur.
- 2025 (2026-10-28): `og_oth_units_to_change_fuel_type.csv` is filtered to the eGRID year in the generator and plant files, and `epa_plants_to_delete.csv` to `year <= eGRID year` in the generator file, matching the unit file. Upstream read all years, so a plant's later-year rows affected earlier runs.
- 2025 (2026-10-28): the previous-year eGRID for 2025 runs is Cornerstone eGRID 2024 from Zenodo (metric workbook; EPA did not publish eGRID2024) (`function_download_historical_egrid.R`).
- 2025 (2026-10-28): grid gross loss falls back to the previous year's EIA State Electricity Profiles when the eGRID year is not yet published (`grid_gross_loss_create.R`). The 2025 run uses 2024 GGL until EIA publishes 2025.
- 2025 (2026-10-28): plant-level lat/lon corrections in `manual_corrections.xlsx` were given a year (2025). Upstream left the year blank, so the `year >= eGRID year` filter dropped them.
- 2025 (2026-12-15): annual plant nonbaseload generation (PLNGENNB) is annual net generation × the annual nonbaseload factor. It was the sum of monthly nonbaseload generation, each month with its own factor, while nonbaseload emissions used the annual factor. That understated nonbaseload generation by about 16% and overstated nonbaseload output rates by about 18% in Cornerstone eGRID2024 (`plant_file_create.R`; issue #31).
- 2025 (2026-12-15): the plant capacity factor (CAPFAC), and with it the nonbaseload factor, follows Open Grid Emissions (singularity-energy/open-grid-emissions#490). Storage generators (BA, CE, ES, FW, PS) and their net generation are left out, and storage-only plants have no capacity factor. A generator's capacity counts only in months it was operating by its EIA-860 operating and retirement months, or generating. Annual capacity factors use 8,784 hours in leap years, for generators as well as plants. Upstream always used full-year nameplate capacity, storage included, and 8,760 hours. NAMEPCAP is unchanged (`generator_file_create.R`, `plant_file_create.R`, `function_temporal_res_cols.R`, `data_clean_eia.R`; issue #31).
- 2025 (2026-12-20): annual CHP values (`USETHRMO`, `PWRTOHT`, `ELCALLOC`) map EIA plant IDs to EPA plant IDs with `xwalk_oris_epa.csv` before joining EIA-923 fuel, as the CHP emissions adjustment already did (`plant_file_create.R`). Upstream left these blank at CHP plants stored under an EPA ID (2025: SRW Cogen 55120 and Nelson Industrial Steam 50030), even though their emissions were adjusted.

## Known differences from Open Grid Emissions

Differences from [Open Grid Emissions](https://github.com/singularity-energy/open-grid-emissions) (OGE) that are known and not changed for now.

- CHP flag. eGRID flags a plant as CHP if EIA-860, EIA-923 or the previous eGRID year says so (`plant_file_create.R`). OGE flags only plants whose EIA-923 fuel for electricity is less than total fuel. Both adjust the same plants: in 2025 every plant reporting fuel for heat has the EIA-923 CHP flag. The extra eGRID flags (162 in 2025) have an electric allocation factor of 1 and change no emissions. About 43 plants flagged by EIA-860 or the previous eGRID get no flag because they have no EIA-923 fuel; none of them reports fuel for heat.
- CHP database. Neither project uses one. eGRID's `chp_database_{year}.csv` is joined with `left_join`, so it never flags a plant. PR #51 (open) stops reading it.
- CHP electric allocation factor. Both use eGRID's formula with 0.8 and 0.75. eGRID calculates it once from each plant's annual totals; OGE calculates it for each subplant, month and fuel, and reports the fuel-weighted average.
