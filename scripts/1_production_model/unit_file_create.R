## -------------------------------
##
## Unit file create 
## 
## Purpose: 
## 
## This file creates the unit file for eGRID. 
## This includes all operating units for the specified eGRID data year
##
## For data or manual changes that need to be checked every year, they are denoted with this note:
## ### Note: check for updates or changes each data year ###
##
## Authors:  
##      Sean Bock, Abt Global
##      Caroline Watson, Abt Global
##      Teagan Goforth, Abt Global
##
## -------------------------------

# Load libraries ------

library(dplyr)
library(tidyr)
library(readr)
library(readxl)
library(stringr)

# Load functions -------------

source("scripts/functions/function_temporal_res_cols.R")
source("scripts/functions/function_check_params.R")
source("scripts/functions/function_paste_concat.R")
source("scripts/functions/function_save_output_data.R")
source("scripts/functions/function_check_file_exists.R")

# Set parameters -----------------------------

# Define flag whether or not to include biomass_units_to_add table
# we do this because we need to run a version of the unit and plant file without this table to identify which units need to be added 
# for running eGRID as expected, this should be TRUE
bio_units_to_add_flag <- TRUE

# Define paramters if necessary and check for valid params()
if (!exists("params")) {
  params <- check_params()
} else {
  print("eGRID year and version parameters are already defined.")
}

# Specify grouping columns based on temporal_res parameter
# for the unit file, we use the monthly level for both annual and monthly temporal_res and aggregate to annual version at the end if applicable
temporal_res_cols <- create_temporal_res_cols("monthly")

# create temporal_res columns for EIA-860 data, since it is just descriptive data
# for the unit file, we use the monthly level for both annual and monthly temporal_res and aggregate to annual version at the end if applicable
temporal_res_cols_to_add <- cols_to_add("monthly")

# Load necessary data ------

## EPA ------
epa_vars_to_keep <- 
  c("plant_state",
    "plant_name",
    "plant_id",
    "unit_id",
    "operating_status",
    "max_hourly_hi_rate_mmbtu_hr",
    "reporting_frequency",
    "program_code",
    "primary_fuel_type",
    "nameplate_capacity",
    "unit_type" = "unit_type_abb",
    "operating_hours" = "operating_time_count",
    "heat_input" = "heat_input_mmbtu",
    "nox_mass" = "nox_mass_short_tons",
    "so2_mass" = "so2_mass_short_tons",
    "co2_mass" = "co2_mass_short_tons",
    "hg_mass" = "hg_mass_lbs",
    "heat_input_source",
    "nox_source",
    "so2_source",
    "co2_source",
    "hg_source",
    "so2_controls",
    "nox_controls",
    "hg_controls",
    "year_online"
  ) 

epa <- check_file_exists(glue::glue("data/1_production_model/clean_data/epa/{params$eGRID_year}/epa_clean.RDS")) %>%
       select(all_of(temporal_res_cols), any_of(epa_vars_to_keep)) # keeping only necessary variables

## EIA ------------

eia_860 <- check_file_exists(glue::glue("data/1_production_model/clean_data/eia/{params$eGRID_year}/eia_860_clean.RDS"))

eia_923 <- check_file_exists(glue::glue("data/1_production_model/clean_data/eia/{params$eGRID_year}/eia_923_clean.RDS"))

## Generator file -------

gen_file <- 
  check_file_exists(glue::glue("data/1_production_model/outputs/{params$eGRID_year}/{params$temporal_res}/generator_file_{params$temporal_res}.RDS")) %>%
  group_by(plant_id, generator_id, prime_mover, nameplate_capacity) %>% 
  summarize(generation = sum(generation, na.rm = TRUE)) %>% 
  distinct() %>% 
  ungroup()

  
## Crosswalks and static tables ---------
# for each crosswalk or static table, we specify the column types (ex: character or numeric) to avoid misread values

# load in name matches for shorthand to snake_case
source("scripts/1_production_model/name_matching.R")

# Power Sector Data Crosswalk matches units between EPA and EIA data sets
# this will be used to help update Coal units in EPA and assign correct primary fuel type
xwalk_eia_epa <- 
  read_csv("data/1_production_model/static_tables/xwalk_epa_eia_power_sector.csv",
            col_types = cols_only(EPA_PLANT_ID = "c", 
                                  EPA_UNIT_ID = "c", 
                                  EPA_FUEL_TYPE = "c", 
                                  EIA_PLANT_ID = "c", 
                                  EIA_GENERATOR_ID = "c", 
                                  EIA_FUEL_TYPE = "c", 
                                  EIA_UNIT_TYPE = "c")) %>% # define col_types to all be characters
   janitor::clean_names() 

# Boiler Firing Type Crosswalk
xwalk_botfirty <- read_csv("data/1_production_model/static_tables/xwalk_boiler_firing_type.csv", 
                           col_types = "ccccc")

# Crosswalk to add additional boiler IDs 
### Note: check for updates or changes each data year ###
xwalk_control_ids <- read_csv("data/1_production_model/static_tables/xwalk_860_boiler_control_id.csv", 
                              col_types = "cccccccccc") 

# Crosswalk for Puerto Rico units to match EIA plant/unit IDs to EPA plant/unit IDs
xwalk_pr_oris <- read_csv("data/1_production_model/static_tables/xwalk_pr_oris.csv", 
                          col_types = "cccccc") 

# Biomass units to add, these units are identified from the plant file each data year
### Note: check for updates or changes each data year ###
if (bio_units_to_add_flag) { 
  biomass_units <- read_csv("data/1_production_model/static_tables/biomass_units_to_add_to_unit_file.csv", 
                            col_types = "ccccccc") %>% 
                   janitor::clean_names() %>% 
                   filter(year == params$eGRID_year) # only keep units from eGRID_year
} else {
  print("Skipping file biomass_units_to_add_to_unit_file.csv and creating empty dataframe.")
  biomass_units <- data.frame(plant_id = NA_character_, unit_id = NA_character_, prime_mover = NA_character_)}

# Some plants in EPA are not connected to the grid or are retired, so they are excluded from eGRID
### Note: check for updates or changes each data year ###
epa_plants_to_delete <- 
  read_csv("data/1_production_model/static_tables/epa_plants_to_delete.csv", 
            col_types = "ic") %>% 
  janitor::clean_names() %>% 
  select("year",
         "plant_id" = "oris_code") %>% 
  filter(year <= params$eGRID_year)


# Emission factors 
# physical units emission factors
emission_factors_pu <- read_csv("data/1_production_model/static_tables/emission_factors_physicalunits.csv", 
                             col_types = "cccdccccccdccccc")

# heat input emission factors
emission_factors_hi <- read_csv("data/1_production_model/static_tables/emission_factors_heatinput.csv", 
                                col_types = "cccdccccccdccccc")

# CO2 emission factors
co2_ef <- read_csv("data/1_production_model/static_tables/co2_ch4_n2o_ef.csv", 
                   col_types = "cccdcdcdcc")

# OG fuel types  
### Note: check for updates or changes each data year ###
og_fuel_types_update <- 
  read_csv("data/1_production_model/static_tables/og_oth_units_to_change_fuel_type.csv", 
           col_types = cols_only(year = "c",
                                 plant_id = "c", 
                                 unit_id = "c", 
                                 prime_mover = "c",
                                 primary_fuel_type = "c",
                                 fuel_code = "c")) %>% 
  filter(year == params$eGRID_year)

# NREL geothermal plants
### Note: check for updates or changes each data year ###
# this table is sourced from NREL, they will not update it until 2025
# check in 2025 for updated table 
nrel_geo_type <- read_csv("data/1_production_model/static_tables/nrel_geothermal_table.csv", 
                          col_types = "c") %>% 
                 rename("plant_id" = "ORISPL") %>% janitor::clean_names() %>% distinct()

# Geothermal emission factors
geo_emission_factors <- read_csv("data/1_production_model/static_tables/geothermal_emission_factors.csv", 
                                 col_types = "ccdddddd") %>% 
                        janitor::clean_names()

# Units to remove 
### Note: check for updates or changes each data year ###
units_to_remove <- read_csv("data/1_production_model/static_tables/units_to_remove.csv", 
                            col_types = "c") 

# EIA plants to delete 
# we delete plants that are already in EPA and matched to EIA from this crosswalk
eia_plants_to_delete <- read_csv("data/1_production_model/static_tables/xwalk_oris_epa.csv", 
                                 col_types = cols_only(eia_plant_id = "c")) %>% 
                        mutate(plant_id = eia_plant_id) %>% select(plant_id)

# Manual edits
# there are some units and plants that need manual changes 
# we document them in this Excel sheet 
### Note: check for updates or changes each data year ### 
manual_corrections <- 
  read_excel("data/1_production_model/static_tables/manual_corrections.xlsx", 
             sheet = "unit_file", 
             col_types = c("numeric", "text", "text", "text", "text", "text")) %>% 
  filter(year >= as.numeric(params$eGRID_year)) %>% 
  select(-year)

# Fuel types by category 
fuel_type_category <- read_csv("data/1_production_model/static_tables/fuel_type_categories.csv", 
                               col_types = cols_only(coal_fuels = "c",
                                                     combustion_fuels = "c")) 

coal_fuels <- fuel_type_category[["coal_fuels"]]
coal_fuels <- coal_fuels[!is.na(coal_fuels)]

combustion_fuels <- fuel_type_category[["combustion_fuels"]]

# Modify EPA data ---------

# fill reporting_frequency across temporal_res
# some units have an NA reporting frequency because they may not report data for each month
# specifically for ozone reporters (reporting frequency == OS), we want to fill non-ozone months with data and we need the correct reporting_frequency filled 
fill_reporting_frequency <- 
  epa %>% 
  arrange(plant_id, unit_id, reporting_frequency) %>%
  group_by(plant_id, unit_id) %>%
  slice(1) %>%
  select(plant_id, unit_id, reporting_frequency) %>% 
  filter(!is.na(reporting_frequency))

epa <- 
  epa %>%
  left_join(fill_reporting_frequency, by = c("plant_id", "unit_id")) %>%
  select(-reporting_frequency.x) %>%
  rename(reporting_frequency = reporting_frequency.y)

## Harmonizing fields with EIA ----------

# vectors of unit types matched to their respective EIA prime mover values
pm_st <- c("BFB", "C", "CB", "CFB", "DB", "DTF", "DVF", "KLN", "OB", "PRH", "S", "T", "WBF", "WBT")
pm_gt <- c("AF", "CT")
pm_ct <- c("CC", "IGC")
pm_ot <- c("OT")

epa_2 <- 
  epa %>% 
  left_join(manual_corrections %>% filter(column_to_update == "unit_id"), 
            by = c("plant_id", "unit_id")) %>% 
  mutate(
    # creating prime_mover based on mapping above
    prime_mover = case_when( 
      unit_type %in% pm_st ~ "ST",
      unit_type %in% pm_gt ~ "GT",
      unit_type %in% pm_ct ~ "CT",
      unit_type %in% pm_ot ~ "OT",
      TRUE ~ "EIA PM"),
    # modifying unit IDs to match 860 files
    ### Note: check for updates or changes each data year ###
    unit_id = case_when( 
      !is.na(update) ~ update, # update unit ID from manual_corrections
      TRUE ~ unit_id) 
  )

### Update fuel types ---------

#### Update coal fuel types ---------

# Units identified in EPA as "Coal" are updated in this order: 
    # 1) matched via an EPA / EIA crosswalk and energy_source_1 assigned for Coal units default to EIA-860 
    # 2) Coal fuel type with highest fuel consumption in EIA-923 
    # 3) Plants with Coal and Biomass units require a manual update to Coal fuel types, ignoring max fuel consumption from Biomass fuel types

# identify fuels in EPA use crosswalk to identify primary fuel type  

# some EPA units have leading zeroes in their unit_id
# We remove them to match the EIA-EPA crosswalk, and then replace them using a lookup table
epa_leading_zeroes <- 
  epa_2 %>% 
  filter(str_detect(unit_id, "^0+")) %>%  
  select(plant_id, unit_id) %>% 
  mutate(unit_id_clean = str_remove(unit_id, "^0+"),
         id = paste0(plant_id, "_", unit_id_clean))

lookup_epa_leading_zeroes <- with(epa_leading_zeroes, setNames(unit_id, id))

coal_xwalk_update <- 
  xwalk_eia_epa %>% 
  select(epa_plant_id, epa_unit_id, eia_plant_id, eia_generator_id, eia_unit_type) %>% 
  inner_join(epa_2 %>% filter(str_detect(primary_fuel_type, "^Coal")) %>% 
               mutate(unit_id = str_remove(unit_id, "^0+")), 
             by = c("epa_plant_id" = "plant_id", "epa_unit_id" = "unit_id", "eia_unit_type" = "prime_mover")) %>% 
  left_join(eia_860$combined, 
            by = c("eia_plant_id" = "plant_id", "eia_generator_id" = "generator_id", "eia_unit_type" = "prime_mover")) %>% 
  mutate(id = paste0(epa_plant_id, "_", epa_unit_id), 
         epa_unit_id = recode(id, !!!lookup_epa_leading_zeroes, .default = epa_unit_id)) %>% # replace leading zeroes that were removed when matching to crosswalk
  select(plant_id = epa_plant_id, 
         unit_id = epa_unit_id, 
         prime_mover = eia_unit_type, 
         energy_source_1) %>%
  distinct() %>% 
  group_by(plant_id, unit_id) %>% 
  filter(!n() > 1) %>% # keep units with only 1 fuel type 
  drop_na() %>% 
  ungroup()  

# identify coal fuel types in EPA and match to primary coal fuel types in EIA-923
# these coal fuel types will update the primary fuel type for those that do not have an energy_source_1 listed in EIA-860
coal_eia_923 <- 
  eia_923$generation_and_fuel_combined %>% # identify Coal units in EPA and match to EIA-923, and default to highest consumption Coal fuel in EIA-923
  select(plant_id, prime_mover, fuel_type, total_fuel_consumption_mmbtu) %>%
  filter(fuel_type %in% coal_fuels) %>% 
  group_by(plant_id, prime_mover) %>%
  slice_max(total_fuel_consumption_mmbtu, n = 1, with_ties = FALSE) %>% 
  ungroup() %>% # identify fuel type associate with max fuel consumption by plant
  select(plant_id, prime_mover, fuel_type)
  
coal_fuel_type_923 <- 
  epa_2 %>% filter(str_detect(primary_fuel_type, "^Coal")) %>% # identify any fuel types that start with Coal in EPA data
  left_join(coal_eia_923,
            by = c("plant_id", "prime_mover")) %>% 
  mutate(primary_fuel_type = fuel_type) %>% 
  select(-fuel_type) %>% distinct()

# some plants have both biomass and coal units, and biomass fuel types may have highest fuel consumption
# for EPA identified coal units, we want to default to Coal fuel types for the primary fuel type assignment
coal_biomass_plants <- 
  epa_2 %>% filter(str_detect(primary_fuel_type, "^Coal") & plant_id %in% biomass_units$plant_code) %>% 
  left_join(coal_eia_923,
            by = c("plant_id", "prime_mover")) %>% 
  mutate(primary_fuel_type = fuel_type) %>%  # filling missing primary_fuel_types with 923 value
  select(all_of(temporal_res_cols), plant_id, unit_id, plant_name, primary_fuel_type) 

#### Update all primary fuels --------  

# Updating fuel types to EIA codes for oil, other solid fuel, and coal 
# When there is match in EIA-860, we take the EIA-860 fuel code. For non-matches, we check EIA-923 Gen and Fuel file
# and take the primary fuel from each plant (i.e., the fuel code of the plant/prime mover with the highest fuel consumption).
# There are some left over, resulting from a) `UNIT ID` and GENID not matching and b) 0 fuel consumption values in the EIA-923 Gen and Fuel file.
# These cases may require individual updates once identified.

eia_max_fuel_cons <- 
  eia_923$generation_and_fuel_combined %>%  
  select(plant_id, prime_mover, fuel_type, total_fuel_consumption_mmbtu) %>%
  group_by(plant_id, prime_mover) %>%
  slice_max(total_fuel_consumption_mmbtu, n = 1, with_ties = FALSE) %>% 
  ungroup() %>% # identify fuel type associate with max fuel consumption by plant
  select(plant_id, prime_mover, fuel_type)

# update EPA with primary fuel types by matching EIA fuel codes or using EIA data  
epa_3 <-
  epa_2 %>%
  left_join(eia_860$combined %>% # joining with 860_combined to get EIA primary fuel codes
              distinct(plant_id, generator_id, energy_source_1), 
            by = c("plant_id", "unit_id" = "generator_id")) %>% 
  rows_update(coal_xwalk_update, by = c("plant_id", "unit_id", "prime_mover")) %>% # update Coal energy sources via EIA-EPA crosswalk
  mutate(primary_fuel_type = case_when(
    primary_fuel_type %in% c("Other Oil", "Other Solid Fuel", "Coal") ~ energy_source_1,
    primary_fuel_type == "Diesel Oil" ~ "DFO",
    primary_fuel_type == "Natural Gas" ~ "NG",
    primary_fuel_type == "Pipeline Natural Gas" ~ "NG",
    primary_fuel_type == "Other Gas" ~ "OG",
    primary_fuel_type == "Petroleum Coke" ~ "PC",
    primary_fuel_type == "Process Gas" ~ "PRG",
    primary_fuel_type == "Residual Oil" ~ "RFO",
    primary_fuel_type == "Tire Derived Fuel" ~ "TDF",
    primary_fuel_type == "Coal Refuse" ~ "WC",
    primary_fuel_type == "Wood" ~ "WDS",
    TRUE ~ NA_character_)) %>% 
  rows_patch(coal_fuel_type_923, by = c(temporal_res_cols, "plant_id", "unit_id"), unmatched = "ignore") %>% # update Coal units from Coal fuel type with highest consumption in EIA-923
  rows_update(coal_biomass_plants, by = c(temporal_res_cols, "plant_id", "unit_id"), unmatched = "ignore") %>% # update Coal units from plants that also have biomass units
  left_join(eia_max_fuel_cons, # joining generation and fuel file, based on max fuel consumption by plant
            by = c("plant_id", "prime_mover")) %>% 
  mutate(primary_fuel_type = if_else(is.na(primary_fuel_type), fuel_type, primary_fuel_type)) %>%  # filling missing primary_fuel_types with 923 value
  select(-fuel_type) 


## identify units remaining with missing primary_fuel_types
missing_fuel_types <- 
  epa_3 %>% 
  filter(is.na(epa_3$primary_fuel_type))

print(glue::glue("{nrow(missing_fuel_types %>% 
                        select(plant_id, unit_id, prime_mover) %>% 
                        distinct())} units having missing primary fuel types."))


### Add boiler firing type ------------
# A crosswalk is used to create a boiler firing type variable, based on unit type. 
# some units have more specific boiler firing types available in the 860 boiler info file
# and these are used where available
### Note: check for updates or changes each data year ###

epa_4 <- 
  epa_3 %>% 
  left_join(xwalk_botfirty,
            by = c("unit_type" = "EPA")) %>% 
  mutate(botfirty = eGRID) %>% 
  select(-any_of(names(xwalk_botfirty)))

botfirty_to_update <- # matching with 860 data to see if more specific botfirty type exists
  epa_4 %>% 
  select(plant_id, unit_id, botfirty) %>% distinct() %>% 
  filter(botfirty %in% c("OTHER BOILER", "OTHER TURBINE", NA_character_)) %>% 
  left_join(eia_860$boiler_info_design_parameters %>% 
              select(plant_id,
                     "unit_id" = boiler_id,
                     firing_type_1)) %>%
  left_join(xwalk_botfirty %>% select(`EIA-860`, eGRID) %>% filter(!is.na(`EIA-860`)),
            by = c("firing_type_1" = "EIA-860")) %>% 
  filter(!is.na(eGRID)) %>% 
  select(plant_id, unit_id, eGRID) 


epa_5 <- # updating units where available
  epa_4 %>% 
  left_join(botfirty_to_update) %>% 
  mutate(botfirty = if_else(!is.na(eGRID), eGRID, botfirty)) %>% 
  select(-eGRID) 


### Delete specified plants -----------

# delete plants with null heat inputs for all units
# some plants will be added back in from EIA data
epa_null_heat_input <- 
  epa_5 %>% group_by(plant_id) %>% 
  filter(all(is.na(heat_input))) %>% 
  select(plant_id) %>% distinct() %>% ungroup()

epa_6 <- 
  epa_5 %>% 
  rows_delete(epa_plants_to_delete, by = c("plant_id"), unmatched = "ignore") %>% # delete specified plants from EPA dataframe
  rows_delete(epa_null_heat_input, by = c("plant_id"), unmatched = "ignore") %>%  # delete plants with null heat input
  mutate(id = paste0(plant_id, "_", unit_id, "_", prime_mover))


# Include EIA units (generators and boilers) -----------

## EIA boilers ----------

# identify manual updates to prime movers
### Note: check for updates or changes each data year ###
prime_mover_corrections <- 
  manual_corrections %>% 
  filter(column_to_update == "prime_mover" & !is.na(prime_mover)) %>% 
  select(plant_id, "boiler_id" = unit_id, prime_mover, update)

prime_mover_corrections_2 <- 
  manual_corrections %>% 
  filter(column_to_update == "prime_mover" & is.na(prime_mover)) %>% 
  select(plant_id, "boiler_id" = unit_id, prime_mover = update)

eia_923_boilers <- 
  eia_923$boiler_fuel_data %>% 
  mutate(heat_input = quantity_of_fuel_consumed * mmbtu_per_unit) %>% # calculating heat input
  select(all_of(temporal_res_cols), 
         plant_id, 
         plant_name, 
         plant_state, 
         prime_mover, 
         boiler_id, 
         fuel_type, 
         "fuel_consum" = quantity_of_fuel_consumed, 
         heat_input, 
         respondent_frequency) %>% 
  group_by(pick(all_of(temporal_res_cols)), plant_id, plant_name, plant_state, prime_mover, boiler_id, fuel_type, respondent_frequency) %>% 
  summarize(heat_input = sum(heat_input, na.rm = TRUE), 
            fuel_consum = sum(fuel_consum, na.rm = TRUE)) %>% 
  ungroup() %>% 
  mutate(id = paste0(plant_id, "_", boiler_id, "_", prime_mover)) %>% 
  left_join(prime_mover_corrections, by = c("plant_id", "boiler_id", "prime_mover")) %>% 
  mutate(prime_mover = if_else(!is.na(update), update, prime_mover)) %>% 
  rows_update(prime_mover_corrections_2, by = c("plant_id", "boiler_id"), unmatched = "ignore") %>% 
  select(-update) %>% 
  distinct()

eia_923_boilers_grouped <- 
  eia_923_boilers %>% 
  group_by(pick(all_of(temporal_res_cols)), 
           plant_id,
           boiler_id, 
           prime_mover,
           fuel_type) %>%
  mutate(# summing heat input by either monthly or annual values 
         heat_input = if_else(all(is.na(heat_input)), 
                              NA_real_, 
                              sum(heat_input, na.rm = TRUE)), 
         fuel_consum = if_else(all(is.na(fuel_consum)), 
                                         NA_real_, 
                                         sum(fuel_consum, na.rm = TRUE))) %>% 
  ungroup() %>% 
  distinct()

## Determining primary fuel type for EIA-923 boilers based on type of unit with max fuel consumption 
 
primary_fuel_types_923_boilers <- # this will be joined with final dataframe of boilers to be added 
  eia_923_boilers_grouped %>% 
  group_by(plant_id, boiler_id, prime_mover, fuel_type) %>% 
  summarize(heat_input = sum(heat_input, na.rm = TRUE), 
            fuel_consum = sum(fuel_consum, na.rm = TRUE)) %>% 
  ungroup() %>% 
  group_by(plant_id, boiler_id, prime_mover) %>% 
  arrange(plant_id, boiler_id, fuel_type) %>% # order primary fuels alphabetically 
  slice_max(if_else(!is.na(heat_input), heat_input, fuel_consum), # identifying row with highest heat input to get primary_fuel_type
            n = 1, 
            with_ties = FALSE) %>% # only retain first row, if there are ties, it will take the first fuel alphabetically
  select(plant_id, 
         boiler_id, 
         prime_mover,
         "primary_fuel_type" = fuel_type) %>% 
  ungroup()

# after primary fuel is identified, identify Annual reporters
# identify annual reporters and make current heat input and fuel consumption NA 
# these values will be filled by EIA-923 Gen and Fuel later distributed across months
check_gen_units <- 
  gen_file %>% 
  mutate(id = paste0(plant_id, "_", generator_id, "_", prime_mover)) %>% 
  pull(id)

am_annual_responders <- 
  eia_923_boilers %>% 
  filter(respondent_frequency == "AM") %>% 
  group_by(plant_id, boiler_id, prime_mover, fuel_type) %>% 
  mutate(tot_heat_input = sum(heat_input, na.rm = TRUE),
         id = paste0(plant_id, "_", boiler_id, "_", prime_mover)) %>% 
  filter(tot_heat_input == heat_input, # check where December heat input equals annual heat input for AM responders
         month == 12, 
         heat_input != 0) %>% 
  pull(id)

# some annual reporting units are not in the generator file, and their heat inputs remain NA
# we fill these using the distribution of heat input in EIA-923 Generation and Fuel file
eia_923_annual_props <- 
  eia_923$generation_and_fuel_combined %>% 
  filter(!(plant_id == 54808 & combined_heat_and_power_plant == "N")) %>%  # Temporary fix: excluding due to a duplication issue 
  inner_join(eia_923_boilers %>% filter(respondent_frequency == "A", 
                                        !id %in% check_gen_units)) %>% 
  mutate(prop_heat = if_else(total_fuel_consumption_mmbtu == 0, 0, tot_mmbtu / total_fuel_consumption_mmbtu), 
         prop_fuel = if_else(total_fuel_consumption_quantity == 0, 0, quantity / total_fuel_consumption_quantity)) %>% 
  group_by(plant_id, boiler_id, prime_mover) %>% 
  mutate(tot_monthly_heat_input = sum(heat_input, na.rm = TRUE), 
         tot_monthly_fuel_consum = sum(fuel_consum, na.rm = TRUE)) %>% 
  ungroup() %>% 
  mutate(heat_input = prop_heat * tot_monthly_heat_input, 
         fuel_consum = prop_fuel * tot_monthly_fuel_consum) %>%
  select(year, month, plant_id, boiler_id, fuel_type, prime_mover, heat_input, fuel_consum)

eia_923_boilers_2 <-
  eia_923_boilers %>%
  rows_update(eia_923_annual_props, by = c("year", "month", "plant_id", "boiler_id", "prime_mover", "fuel_type")) %>%
  mutate(heat_input = case_when(respondent_frequency  == "A" & id %in% check_gen_units ~ NA_real_,
                                id %in% am_annual_responders & id %in% check_gen_units ~ NA_real_,
                                TRUE ~ heat_input),
         fuel_consum = case_when(respondent_frequency == "A" & id %in% check_gen_units ~ NA_real_,
                                 id %in% am_annual_responders & id %in% check_gen_units ~ NA_real_,
                                 TRUE ~ fuel_consum))

eia_923_boilers_grouped_2 <- 
  eia_923_boilers_2 %>% 
  group_by(pick(all_of(temporal_res_cols)), 
           plant_id,
           boiler_id, 
           prime_mover,
           fuel_type) %>%
  mutate(# summing heat input by either monthly or annual values 
    heat_input = if_else(all(is.na(heat_input)), 
                         NA_real_, 
                         sum(heat_input, na.rm = TRUE)), 
    fuel_consum = if_else(all(is.na(fuel_consum)), 
                          NA_real_, 
                          sum(fuel_consum, na.rm = TRUE))) %>% 
  ungroup() %>% 
  distinct()

eia_923_boilers_heat <- 
  eia_923_boilers_2 %>% 
  group_by(pick(all_of(temporal_res_cols)), 
           plant_id, 
           plant_name, 
           plant_state, 
           prime_mover, 
           boiler_id) %>% 
  summarize(# summing heat input  
    heat_input = if_else(all(is.na(heat_input)), 
                         NA_real_, 
                         sum(heat_input, na.rm = TRUE))) %>% 
  ungroup()

# We only want to keep EIA-923 boilers that are: 
# 1) from plants that are not already in EPA
# 2) matches in the EIA-860 combined file
# 3) matches to plant/gen_id in the EIA-860 combined

# getting vectors of ids for 860 tables to filter on
eia_860_boil_gen_ids <- eia_860$boiler_generator %>% mutate(id = paste0(plant_id, "_", boiler_id)) %>% pull(id)
eia_860_combined_ids <- eia_860$combined %>% mutate(id_pm = paste0(plant_id, "_", generator_id, "_", prime_mover)) %>% pull(id_pm)

eia_boilers_to_add <- 
  eia_923_boilers_heat %>% 
  mutate(id = paste0(plant_id, "_", boiler_id), 
         id_pm = paste0(plant_id, "_", boiler_id, "_", prime_mover)) %>%
  filter(!plant_id %in% epa_6$plant_id, # removing boilers that are in plants in EPA
         !plant_id %in% epa_plants_to_delete$plant_id) %>% # removing plants that are in epa_plants_to_delete
  filter(id %in% eia_860_boil_gen_ids | id_pm %in% eia_860_combined_ids) %>%  # keeping only boilers that are in 860, under boiler or unit id
  mutate(heat_input_source = "EIA Unit-level Data") %>% 
  left_join(primary_fuel_types_923_boilers) # adding primary fuel type as determined by fuel type of max heat input of boiler 

 print(glue::glue("{nrow(eia_923_boilers_heat) - nrow(eia_boilers_to_add)} EIA-923 boilers removed because:\n 
                  1) plant_id is already in EPA, or\n
                  2) boiler does not match plant/boiler in EIA-860 files (EIA-860 Boiler Generator, EIA-860 Combined)"))


## EIA generators -----

# We add additional generators from the EIA-860 (combined file). 
# We remove certain generators: 
  # 1) Generators from plants already included from EPA, unless it is a renewable EIA generator that is not included in EPA
  # 2) Generators that are included within EIA-923 boilers. These are identified using the EIA-860 Boiler Generator file, which serves as a crosswalk between associated boiler and generator ids

# creating unique ids for plant/boiler and plant/generator combos. These will be used to identify units already included from 923 boiler file 
eia_860_boil_gen <- 
  eia_860$boiler_generator %>%
    mutate(id_gen = paste0(plant_id, "_", generator_id), # creating unique id for generator ids
           id_boil = paste0(plant_id, "_", boiler_id)) # creating unique id for boiler id

eia_860_gens_to_remove <-
  eia_860_boil_gen %>%
  ### Note: check for updates or changes each data year ###
  filter(id_boil %in% eia_boilers_to_add$id & plant_id != 50489) %>% # ensure we include plant 50489 generator C3 due to prime mover changes
  pull(id_gen) %>%
  c(., eia_boilers_to_add$id) # adding additional units that are in eia_boilers but not in 860_boiler_generator file


# identify EIA renewable units from plants in EPA. These will be excluded when filtering out EPA plants below
renewable_ids <- 
  eia_860$combined %>% 
  filter(plant_id %in% epa_6$plant_id, # only plants in EPA
         energy_source_1 %in% c("SUN", "WAT", "WND")) %>% # identifying renewable sources
  mutate(id = paste0(plant_id, "_", generator_id, "_", prime_mover)) %>%
  pull(id)
  
eia_860_generators_to_add <- 
  eia_860$combined %>% 
  mutate(id = paste0(plant_id, "_", generator_id),
         id_pm = paste0(plant_id, "_", generator_id, "_", prime_mover)) %>% 
  filter(!(plant_id %in% epa_6$plant_id & !id_pm %in% renewable_ids), # removing generators from plants in EPA, unless it is a renewable generator
         !id %in% eia_860_gens_to_remove, 
         !plant_id %in% epa_plants_to_delete$plant_id) %>%  
  select(plant_id, 
         plant_name,
         plant_state, 
         generator_id, 
         nameplate_capacity,
         prime_mover,
         "operating_status" = status,
         "primary_fuel_type" = energy_source_1, 
         "id" = id_pm)


### Update fuel types where mismatch between EIA sources -----

gen_fuel_types_to_update <- 
  eia_923$generation_and_fuel_combined %>% 
  group_by(plant_id) %>% 
  slice_max(n = 1, total_fuel_consumption_mmbtu) %>% # identifying primary fuel
  ungroup() %>%
  filter(total_fuel_consumption_mmbtu != 0, # where max fuel isn't 0
         !is.na(total_fuel_consumption_mmbtu)) %>% 
  select(plant_id, prime_mover, total_fuel_consumption_mmbtu, fuel_type) %>% 
  inner_join(
    (eia_860$combined %>% # finding primary fuels in 860
       select(plant_id,
              generator_id,
              prime_mover_860 = prime_mover,
              fuel_type_860 = energy_source_1) %>%
       group_by(plant_id) %>% 
       mutate(n_gens = n()) %>% 
       filter(n_gens == 1) %>% # only for plants with 1 generator
       ungroup()), 
    by = c("plant_id")) %>% 
  mutate(diffs = if_else(fuel_type != fuel_type_860, TRUE, FALSE)) %>%  # identifying discrepancies
  filter(diffs == TRUE & fuel_type != "MSN") %>% # exclude MSN since this is eventually updated to MSW later
  mutate(primary_fuel_type = fuel_type) %>% # use EIA-923 fuel type for differences
  select(plant_id, 
         generator_id,
         prime_mover,
         primary_fuel_type) %>% 
  distinct()

# update primary fuel types and add monthly columns
eia_860_generators_to_add_2 <- 
  eia_860_generators_to_add %>%
  rows_update(gen_fuel_types_to_update, # updating with new fuel codes
            by = c("plant_id", "generator_id"), unmatched = "ignore") %>% 
  left_join(prime_mover_corrections %>% rename("generator_id" = boiler_id), 
              by = c("plant_id", "generator_id", "prime_mover")) %>% 
  mutate(prime_mover = if_else(!is.na(update), update, prime_mover),
         year = params$eGRID_year) %>% 
  select(-update) %>% 
  full_join(temporal_res_cols_to_add, by = c("year"))


### Add NUC and GEO generators -------
# some generators that are type "NUC" and "GEO" are in EIA-860 but not included in EPA. These don't get added above because their associated plant_ids are in EPA. 
# We add these and distribute heat from EIA-923 file 

nuc_geo_gens_to_add <- 
  eia_860$combined %>% 
  filter(plant_id %in% epa$plant_id,
         energy_source_1 %in% c("NUC", "GEO")) %>% 
  left_join(eia_923$generation_and_fuel_combined %>% select(all_of(temporal_res_cols), plant_id, nuclear_unit_id, prime_mover, tot_mmbtu),
            by = c("plant_id", "generator_id" = "nuclear_unit_id", "prime_mover")) %>% 
  group_by(pick(all_of(temporal_res_cols)), plant_id, generator_id, prime_mover) %>% 
  mutate(heat_input = sum(tot_mmbtu, na.rm = TRUE),
         heat_input_source = "EIA Prime Mover-level Data") %>%  
  select(all_of(temporal_res_cols), 
         plant_id,
         plant_name, 
         plant_state,
         generator_id,
         prime_mover,
         primary_fuel_type = energy_source_1,
         operating_status = status,
         heat_input, 
         heat_input_source) %>% 
  distinct()

eia_860_generators_to_add_3 <-
  eia_860_generators_to_add_2 %>%
  bind_rows(nuc_geo_gens_to_add) %>% 
  mutate(year = params$eGRID_year) 

# Include additional biomass units ------

# We include additional biomass units. This is a static table that is created each year after the plant file.
### Note: check for updates or changes each data year ###

if (bio_units_to_add_flag) { 
  biomass_units_to_add <- 
    biomass_units %>% # this CSV is also used while updating coal fuel types, use now to add in biomass plants
    rename("primary_fuel_type" = fuel_type, 
           "plant_id" = plant_code) %>% 
    mutate(plant_id = as.character(plant_id), 
           source = "plant_file_biomass") %>% 
    select(-year)
} else {biomass_units_to_add <- biomass_units}


# Fill missing heat inputs for all units --------

# Now we combine all units, and fill heat inputs where missing with various approaches

## Combine all units ------

### Update prime mover -----------

prime_mover_corrections_3 <- 
  manual_corrections %>% 
  filter(column_to_update == "prime_mover" & !is.na(prime_mover)) %>% 
  select(plant_id, unit_id, prime_mover, update)

primary_fuel_corrections <- 
  manual_corrections %>% 
  filter(column_to_update == "primary_fuel_type") %>% 
  select(plant_id, unit_id, prime_mover, primary_fuel_type = update)

all_units <- # binding all units together, and adding a source column to track row origins
  bind_rows((epa_6 %>% mutate(source = "EPA", id = paste0(plant_id, "_", unit_id, "_", prime_mover))),
            (eia_boilers_to_add %>% select(-id) %>% mutate(source = "923_boilers") %>% 
               rename("id" = id_pm) %>% rename("unit_id" = boiler_id)),
            (eia_860_generators_to_add_3 %>% mutate(source = "860_generators", id = paste0(plant_id, "_", generator_id, "_", prime_mover)) %>% 
               rename("unit_id" = generator_id)),
            (biomass_units_to_add %>% mutate(id = paste0(plant_id, "_", unit_id, "_", prime_mover)) %>% 
                                               cross_join(temporal_res_cols_to_add) %>% 
               filter(!id %in% epa_6$id, 
                      !id %in% eia_boilers_to_add$id, 
                      !id %in% eia_860_generators_to_add_3$id))) %>% 
  select(-update) %>% 
  left_join(prime_mover_corrections_3, by = c("plant_id", "unit_id", "prime_mover")) %>% 
  mutate(prime_mover = if_else(!is.na(update), update, prime_mover)) %>% 
  select(-update) %>% 
  rows_update(primary_fuel_corrections, by = c("plant_id", "unit_id", "prime_mover"), unmatched = "ignore")

# Remove plants from EIA that are in EPA 
# These plants are duplicated since they have different plant IDs, so we are removing the EIA units 

all_units_2 <- 
  all_units %>% 
  rows_delete(eia_plants_to_delete, by = "plant_id", unmatched = "ignore") %>% # crosswalk plants may have retired
  mutate(across(.cols = c("heat_input", "nox_mass", "so2_mass", "co2_mass"),  
                .fns = ~ if_else(reporting_frequency == "OS" & month == 4 & .x == 0, 
                                 NA_real_, .x)),
         across(.cols = c("heat_input_source", "nox_source", "so2_source", "co2_source"), 
                .fns = ~ if_else(reporting_frequency == "OS" & month == 4 & 
                                   is.na(get(str_replace_all(cur_column(), c("heat_input_source" = "heat_input", 
                                                                             "source" = "mass")))), 
                                 NA_character_, .x))) %>% # set as NA to fill during next step
  group_by(month, plant_id) %>% 
  # Plant 52152 has positive heat input in two retired units. This heat input should be allocated to unit 6RB instead
  ### Note: check for updates or changes each data year ###
  mutate(heat_input = case_when(plant_id == "52152" & unit_id == "6RB" ~ sum(heat_input[(plant_id == "52152") & (primary_fuel_type == "BLQ")], na.rm = TRUE), 
                                plant_id == "52152" & !unit_id == "6RB" & primary_fuel_type == "BLQ" ~ NA_real_, 
                                TRUE ~ heat_input),
         heat_input_source = case_when(plant_id == "52152" & unit_id == "6RB" ~ "EIA Prime Mover-level Data", # set heat input source for plant 52152 unit 6RB
                                       plant_id == "52152" & !unit_id == "6RB" ~ NA_character_, 
                                       TRUE ~ heat_input_source)) %>% 
  ungroup() 

# identify units missing heat input values 

units_missing_heat_unit <- # creating separate dataframe of units with missing heat input to update
  all_units_2 %>% 
  group_by(plant_id, unit_id, prime_mover) %>% 
  filter(all(is.na(heat_input))) %>% 
  mutate(id = paste0(plant_id, "_", unit_id, "_", prime_mover)) %>% 
  ungroup()

units_missing_heat_ozone <- # identify ozone units that are missing heat input
  all_units_2 %>% 
  filter(reporting_frequency == "OS", is.na(heat_input)) %>% 
  mutate(id = paste0(plant_id, "_", unit_id, "_", prime_mover)) 

units_missing_heat <- 
  rbind(units_missing_heat_unit, 
        units_missing_heat_ozone)

print(glue::glue("{nrow(units_missing_heat %>% 
                        select(plant_id, unit_id, prime_mover) %>% 
                        distinct())} units with missing heat inputs to update."))

## Summarize EIA-923 Generation and Fuel to PM and fuel type level --------------

eia_fuel_consum_pm <- # summing fuel and consum to PM level
  eia_923$generation_and_fuel_combined %>%
  group_by(pick(all_of(temporal_res_cols)), plant_id, prime_mover) %>%
  summarize(heat_input_923 = sum(tot_mmbtu, na.rm = TRUE), # sum and rename monthly heat input columns   
            fuel_consum_923 = sum(quantity, na.rm = TRUE)  # sum and rename monthly fuel consumption columns
  ) %>% ungroup() %>% 
  select(all_of(temporal_res_cols), plant_id, prime_mover, heat_input_923, fuel_consum_923)

eia_fuel_consum_fuel_type <- # summing fuel and consum to PM and fuel_type level
  eia_923$generation_and_fuel_combined %>%
  group_by(pick(all_of(temporal_res_cols)), plant_id, prime_mover, fuel_type) %>%
  summarize(heat_input_923 = sum(tot_mmbtu, na.rm = TRUE), # sum and rename monthly heat input columns   
            fuel_consum_923 = sum(quantity, na.rm = TRUE) # sum and rename monthly fuel consumption columns
  ) %>% ungroup() %>% 
  select(all_of(temporal_res_cols), plant_id, prime_mover, fuel_type, heat_input_923, fuel_consum_923)


## Update heat input with EIA prime-mover level data --------

# We calculate a distributional proportion to distribute heat to generators based on nameplate capacity using 923 gen and fuel and generator file.
# calculating ratio from generator file based on nameplate capacity to distribute heat

dist_props <- # determining distributional proportions to distribute heat inputs
  gen_file %>% 
  filter(generation != 0) %>% 
  group_by(plant_id, prime_mover) %>% 
  mutate(sum_namecap = sum(nameplate_capacity, na.rm = TRUE)) %>%
  ungroup() %>% 
  mutate(prop = if_else(sum_namecap != 0, nameplate_capacity / sum_namecap, NA_real_)) %>% 
  select(plant_id, prime_mover, generator_id, prop) 

distributed_heat_input <- # determining distributional heat input via proportion of nameplate capacity
  dist_props %>% 
  left_join(eia_fuel_consum_pm, 
            by = c("plant_id", "prime_mover")) %>% 
  mutate(heat_input = prop * heat_input_923) %>% 
  select(all_of(temporal_res_cols),
         plant_id, 
         prime_mover, 
         generator_id, 
         contains("heat_input"), 
         -contains("923")) %>% 
  filter(!is.na(heat_input), # keeping only heat inputs that aren't missing or aren't 0
         heat_input != 0) 

units_heat_updated_pm_data <- # dataframe with units having heat input updated by 923 gen and fuel file
  units_missing_heat %>% 
  rows_patch(distributed_heat_input %>% rename("unit_id" = generator_id), # updating heat input and source columns where available
             by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover"),
             unmatched = "ignore") %>% # ignore rows in distributed_heat_input that aren't in units_missing_heat
  filter(!is.na(heat_input)) %>% 
  mutate(heat_input_source = "EIA Prime Mover-level Data") 

print(glue::glue("{nrow(units_heat_updated_pm_data)} units updated with EIA Prime Mover-level Data. {(nrow(units_missing_heat) - nrow(units_heat_updated_pm_data))} with missing heat input remain."))

units_missing_heat_2 <- # creating updated dataframe with remaining missing heat inputs
  units_missing_heat %>% 
  anti_join(units_heat_updated_pm_data, # removing units that were updated with PM data.
            by = c("plant_id", "unit_id", "prime_mover"))


## Update heat input for direct boiler matches ------

### Match units EIA-923 boiler file on plant and boiler id -------

eia_923_boiler_update_heat <- 
  eia_923_boilers_2 %>%  
  select(all_of(temporal_res_cols), plant_id, unit_id = boiler_id, prime_mover, fuel_consum, heat_input) %>% 
  group_by(pick(all_of(temporal_res_cols)), plant_id, unit_id, prime_mover) %>% 
  slice_max(fuel_consum, n = 1, with_ties = FALSE) %>% 
  select(-fuel_consum) %>% 
  distinct() %>% 
  drop_na(heat_input)

units_heat_updated_boiler_matches <- 
  units_missing_heat_2 %>% 
  rows_patch(eia_923_boiler_update_heat, 
             by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover"), unmatched = "ignore") %>% 
  filter(!is.na(heat_input)) %>% 
  mutate(heat_input_source = "EIA Unit-level Data") %>% 
  select(all_of(temporal_res_cols), 
         plant_id, 
         unit_id, 
         prime_mover,
         starts_with("heat_input")) %>% 
  ungroup()

units_missing_heat_3 <- 
  units_missing_heat_2 %>% 
  anti_join(units_heat_updated_boiler_matches,
            by = c("plant_id", "unit_id", "prime_mover"))

print(glue::glue("{nrow(units_heat_updated_boiler_matches)} units updated with EIA Unit-level Data from direct matches in EIA 923 boiler file. {nrow(units_missing_heat_3)} with missing heat input remain."))


## Update heat input with distributed heat to boilers ----------

# here we estimate heat to be distributed to boilers based on differences between prime mover level heat we have included and what is in EIA-923 Gen and Fuel file

boiler_dist_props <-  # determining distributional proportions for EIA-923 boilers 
  eia_923_boilers_2 %>%
  group_by(pick(all_of(temporal_res_cols)), 
           plant_id,
           boiler_id,
           prime_mover) %>% 
  slice_max(fuel_consum, 
            n = 1,
            with_ties = FALSE) %>%  
  ungroup() %>%
  group_by(pick(all_of(temporal_res_cols)), 
           plant_id, 
           prime_mover) %>% 
  mutate(sum_totfuel = sum(fuel_consum, na.rm = TRUE),
         prop = if_else(sum_totfuel != 0, fuel_consum / sum_totfuel, NA_real_)) %>% 
  select(all_of(temporal_res_cols), plant_id, prime_mover, boiler_id, prop) %>% 
  ungroup() %>% 
  filter(!is.na(prop))

heat_differences <- # calculating prime mover-level heat differences between units included in unit file and EIA-923 Gen & Fuel file
  all_units_2 %>% 
  rows_update(units_heat_updated_pm_data, by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover")) %>% 
  rows_update(units_heat_updated_boiler_matches, by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover")) %>% 
  group_by(pick(all_of(temporal_res_cols)), plant_id, prime_mover) %>% 
  summarize(heat_input = sum(heat_input, na.rm = TRUE)) %>% 
  left_join(eia_fuel_consum_pm) %>% 
  mutate(heat_input_diff = heat_input - heat_input_923) %>% 
  filter(heat_input_diff > 0) %>% # keeping only differences where 923 values are greater than boiler values
  select(all_of(temporal_res_cols), plant_id, prime_mover, ends_with("diff")) %>% 
  ungroup()

units_heat_updated_boiler_distributed <- # distributing heat input via proportion to units that do not yet have heat input values
  units_missing_heat_3 %>% 
  select(all_of(temporal_res_cols), plant_id, unit_id, prime_mover, starts_with("heat_input")) %>%
  inner_join(boiler_dist_props, # now joining missing heat units with boiler dist group to keep boilers where we have a distributional proportion
            by = c(temporal_res_cols, "plant_id", "unit_id" = "boiler_id", "prime_mover")) %>% 
  filter(!is.na(prop)) %>%
  left_join(heat_differences) %>%
  filter(!is.na(heat_input_diff)) %>% 
  mutate(heat_input = heat_input_diff * prop,
         heat_input_source = "EIA Prime Mover-level Data") %>% 
select(all_of(temporal_res_cols),
       plant_id, 
       unit_id, 
       prime_mover,
       heat_input,
       heat_input_source,
       -contains("diff"))

units_missing_heat_4 <- # identify units still missing heat input
  units_missing_heat_3 %>% 
  anti_join(units_heat_updated_boiler_distributed,
            by = c("plant_id", "unit_id", "prime_mover"))

print(glue::glue("{nrow(units_heat_updated_boiler_distributed)} units updated with EIA Prime Mover-level Data, distributed from 923 Generation and Fuel File. {nrow(units_missing_heat_4)} with missing heat input remain."))


## Update heat input for ozone reporters with remaining EIA-923 Gen and Fuel data --------------

# Some ozone reporters do not fill heat input for non-ozone months using generator level proportions
# Here we identify ozone reporters with heat input in EIA-923 Gen and Fuel and distribute using EPA nameplate capacity values
os_nameplate_props <- 
  epa_6 %>% 
  select(plant_id, unit_id, prime_mover, reporting_frequency, nameplate_capacity) %>% 
  distinct() %>% 
  group_by(plant_id, prime_mover) %>% 
  mutate(sum_namecap = sum(nameplate_capacity, na.rm = TRUE)) %>% 
  ungroup() %>% 
  filter(reporting_frequency == "OS") %>% 
  mutate(prop = if_else(sum_namecap != 0, nameplate_capacity / sum_namecap, 0)) %>% 
  filter(!is.na(prop), prop > 0) %>% 
  select(plant_id, unit_id, prime_mover, prop)

os_max_hi_rate_props <- 
  epa_6 %>% 
  select(plant_id, unit_id, prime_mover, reporting_frequency, max_hourly_hi_rate_mmbtu_hr) %>% 
  distinct() %>% 
  group_by(plant_id, prime_mover) %>% 
  mutate(sum_max_hi_rate = sum(max_hourly_hi_rate_mmbtu_hr, na.rm = TRUE)) %>% 
  ungroup() %>% 
  filter(reporting_frequency == "OS") %>% 
  mutate(prop = if_else(sum_max_hi_rate != 0, max_hourly_hi_rate_mmbtu_hr / sum_max_hi_rate, 0)) %>% 
  filter(!is.na(prop), prop > 0) %>% 
  select(plant_id, unit_id, prime_mover, prop)

units_heat_updated_ozone_dist <- 
  eia_fuel_consum_pm %>% 
  inner_join(units_missing_heat_4 %>% filter(reporting_frequency == "OS"), by = c("year", "month", "plant_id", "prime_mover")) %>% 
  left_join(os_nameplate_props, by = c("plant_id", "unit_id", "prime_mover")) %>%
  rows_patch(os_max_hi_rate_props, by = c("plant_id", "unit_id", "prime_mover"), unmatched = "ignore") %>% 
  filter(!is.na(prop), prop > 0) %>% 
  mutate(heat_input = prop * heat_input_923, 
         heat_input_source = "EIA Prime Mover-level Data") %>% 
  filter(!is.na(heat_input)) %>% 
  select(all_of(temporal_res_cols), plant_id, unit_id, prime_mover, heat_input, heat_input_source)

units_missing_heat_5 <- # identify units still missing heat input
  units_missing_heat_4 %>% 
  anti_join(units_heat_updated_ozone_dist,
            by = c("plant_id", "unit_id", "prime_mover"))

print(glue::glue("{nrow(units_heat_updated_ozone_dist)} units updated with EIA Prime Mover-level Data, distributed from 923 Generation and Fuel File. {nrow(units_missing_heat_5)} with missing heat input remain."))

## Updating all units with filled heat input

filled_heat_inputs <- 
  bind_rows(units_heat_updated_pm_data, 
            units_heat_updated_boiler_matches, 
            units_heat_updated_boiler_distributed, 
            units_heat_updated_ozone_dist) %>% 
  select(all_of(temporal_res_cols), plant_id, unit_id, prime_mover, starts_with("heat"))


all_units_3 <- 
  all_units_2 %>% 
  rows_update(filled_heat_inputs,
              by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover"))


# Additional updates before emissions ------

## 860 NOx and SO2 controls -----

so2_controls_860 <- # creating DF of so2_controls to update where available
  eia_860$emissions_control_equipment %>% 
  filter(status == "OP") %>%
  select(plant_id, so2_control_id, equipment_type) %>% distinct() %>% # delete any duplicates
  inner_join(eia_860$boiler_so2 %>% select(plant_id, boiler_id, so2_control_id)) %>%  # adding matching boiler ids for so2
  group_by(plant_id, boiler_id) %>% 
  mutate(so2_controls = paste(equipment_type, collapse =  ", ")) %>% 
  ungroup() %>% 
  distinct(plant_id, boiler_id, so2_controls)

nox_controls_860 <- # creating DF of no2_controls to update where available
  eia_860$emissions_control_equipment %>% 
  filter(status == "OP") %>%
  select(plant_id, nox_control_id, equipment_type) %>% distinct() %>% # delete any duplicates
  inner_join(eia_860$boiler_nox %>% select(plant_id, boiler_id, nox_control_id)) %>%  # adding matching boiler ids for so2
  group_by(plant_id, boiler_id) %>% 
  mutate(nox_controls = paste(equipment_type, collapse =  ", ")) %>% 
  ungroup() %>% 
  distinct(plant_id, boiler_id, nox_controls)

## 860 firing types ------------

botfirty_eia <- 
  eia_860$boiler_info_design_parameters %>% 
  select(plant_id, boiler_id, firing_type_1) %>%
  filter(!is.na(firing_type_1)) %>%
  left_join(xwalk_botfirty %>% select("EIA-860", eGRID),
            by = c("firing_type_1" = "EIA-860")) %>%
  select(-firing_type_1)

## 860 Boiler Prime Movers --------

pm_860 <- 
  eia_923$boiler_fuel_data %>% 
  select(plant_id, boiler_id) %>% 
  inner_join(eia_860$operable %>% select(plant_id, generator_id, prime_mover),
             by = c( "plant_id","boiler_id" = "generator_id")) %>% 
  distinct()

## Calculate number of generators -------

num_gens_860 <- # determining count of generator per boiler 
  eia_860$boiler_generator %>% 
  group_by(plant_id, boiler_id) %>% 
  mutate(num_generators = n()) %>% 
  ungroup() %>% 
  distinct(plant_id,
           boiler_id,
           num_generators)

## Update Hg Controls Flag -------

hg_flags_to_update <- # boilers that have strategy == "ACI" get mercury controls updated to "Yes" 
  eia_860$emission_standards_strategies %>%
  filter(mercury_control_existing_strategy_1 == "ACI") %>% 
  select(plant_id, boiler_id) %>% 
  distinct() %>%
  mutate(hg_controls_flag = "Yes")


## Updating units with available values ------

controls_manual_corrections <- 
  manual_corrections %>% 
  filter(column_to_update %in% c("so2_controls", "nox_controls", "hg_controls_flag")) %>% 
  select(plant_id, column_to_update, update) %>% 
  pivot_wider(names_from = "column_to_update", 
              values_from = "update")

all_units_4 <-  
  all_units_3 %>% 
  rows_patch(nox_controls_860 %>%  # updating with available 860 NOx controls
               rename("unit_id" = "boiler_id"),
             by = c("plant_id", "unit_id"),
             unmatched = "ignore") %>%
  mutate(primary_fuel_type = if_else(primary_fuel_type %in% c("MSB", "MSN"), "MSW", primary_fuel_type)) %>%  # Changing "MSB" and "MSN" fuel codes to "MSW", necessary for EF methodology
  rows_patch(so2_controls_860 %>% # updating with available 860 SO2 controls
               rename("unit_id" = "boiler_id"),
            by = c("plant_id","unit_id"),
            unmatched = "ignore") %>%
  rows_patch(botfirty_eia %>% 
               rename("unit_id" = "boiler_id", 
                      "botfirty" = eGRID),
             by = c("plant_id", "unit_id"),
             unmatched = "ignore") %>%
  rows_patch(pm_860 %>% rename("unit_id" = "boiler_id"), # updating missing prime movers
             by = c("plant_id", "unit_id"),
             unmatched = "ignore") %>% 
  rows_update(controls_manual_corrections, by = c("plant_id")) %>% # update SO2 controls manually
  left_join(num_gens_860, # Adding num_generators variable from 860 boiler generator file
            by = c("plant_id", "unit_id" = "boiler_id")) %>%
  left_join(hg_flags_to_update, # Adding HG flag variable
            by = c("unit_id" = "boiler_id", "plant_id")) %>%
  rows_update(og_fuel_types_update %>% select(plant_id, unit_id, "primary_fuel_type" = "fuel_code"), # updating fuel codes for "OG" primary fuel types
              by = c("plant_id", "unit_id"),
              unmatched = "ignore")


# Calculate emissions -----------
  
## Schedule 8c updates ------------

# To identify unit level NOx rates, we need to fill EIA-923 Air Emissions & Control Info with Boiler IDs 

# EIA-923 does not have Boiler IDs in the Air & Emissions Control Info 
# We use EIA-860 Boiler data to fill the Boiler IDs
# Because EIA-823 Air & Emissions Control Info lists rows by unique control technologies, 
# we have to update the Boiler ID as a 4-step process:
#     1) match EIA-860 Boiler data for each emission control type 
#     2) update boiler ID using a crosswalk between EIA-860 and EIA-923 data 
#     3) identify where boiler ID is NA, and fill with boiler IDs from each emission control type 
#     4) fill any remaining NA boiler IDs with the NOx control ID 

schedule_8c <- 
  eia_923$air_emissions_control_info %>%
  # join EIA-860 boiler data with unique boiler ID columns 
  left_join(eia_860$boiler_nox %>% select(plant_id, nox_control_id, "boiler_id_nox" = boiler_id) %>% 
              filter(!is.na(boiler_id_nox)) %>% distinct(), 
            by = c("plant_id","nox_control_id")) %>%  
  left_join(eia_860$boiler_so2 %>% select(plant_id, so2_control_id, "boiler_id_so2" = boiler_id) %>% 
              filter(!is.na(boiler_id_so2)) %>% distinct(), 
            by = c("plant_id", "so2_control_id")) %>%  
  left_join(eia_860$boiler_particulate_matter %>% select(plant_id, "pm_control_id" = particulate_matter_control_id, "boiler_id_pm" = boiler_id) %>% 
              filter(!is.na(boiler_id_pm)) %>% distinct(), 
            by = c("plant_id", "pm_control_id")) %>% 
  left_join(eia_860$boiler_mercury %>% select(plant_id, mercury_control_id, "boiler_id_hg" = boiler_id) %>% 
              filter(!is.na(boiler_id_hg)) %>% distinct(), 
            by = c("plant_id", "mercury_control" = "mercury_control_id")) %>% 
  # use control ID crosswalk to match EIA-860 boiler IDs to EIA-923 control IDs
  rows_patch(xwalk_control_ids %>% select(plant_id, "boiler_id_nox" = boiler_id, "nox_control_id" = `923_8c_nox_control_id`) %>% drop_na(),
             by = c("plant_id", "nox_control_id"),
             unmatched = "ignore") %>% 
  rows_patch(xwalk_control_ids %>% select(plant_id, "boiler_id_so2" = boiler_id, "so2_control_id" =  `923_8c_so2_control`) %>% drop_na(),
             by = c("plant_id", "so2_control_id"),
             unmatched = "ignore") %>% 
  rows_patch(xwalk_control_ids %>% select(plant_id, "boiler_id_pm" = boiler_id, "pm_control_id" =  `923_8c_pm_control_id`) %>% drop_na(),
             by = c("plant_id", "pm_control_id"),
             unmatched = "ignore") %>%
  rows_patch(xwalk_control_ids %>% select(plant_id, "boiler_id_hg" = boiler_id, "mercury_control" =  `hg_8c_pm_control_id`) %>% drop_na(),
             by = c("plant_id", "mercury_control"),
             unmatched = "ignore") %>% 
  # assign boiler ID by identifying non-NA IDs
  mutate(boiler_id = case_when(
    !is.na(boiler_id_nox) ~ boiler_id_nox, 
    is.na(boiler_id_nox) & !is.na(boiler_id_so2) ~ boiler_id_so2, 
    is.na(boiler_id_nox) & is.na(boiler_id_so2) & !is.na(boiler_id_pm) ~ boiler_id_pm, 
    is.na(boiler_id_nox) & is.na(boiler_id_so2) & is.na(boiler_id_pm) & !is.na(boiler_id_hg) ~ boiler_id_hg, 
    TRUE ~ NA_character_), 
    boiler_id = if_else(is.na(boiler_id), nox_control_id, boiler_id)) %>% # if boiler ID is still NA, assign NOx control ID as the Boiler ID
  select(-contains("boiler_id_"))

## SO2 emissions - sulfur content --------
  
### Determine default sulfur content -------

# calculate monthly reported sulfur contents 
avg_sulfur_content <- 
  eia_923$boiler_fuel_data %>% 
  mutate(# calculating monthly boiler heat input, based on corresponding consumption and mmbtu_per_unit
    heat_input = quantity_of_fuel_consumed * mmbtu_per_unit) %>% 
  group_by(pick(all_of(temporal_res_cols)), plant_id, boiler_id, prime_mover, fuel_type, physical_unit_label) %>% 
  summarize(across(c("quantity_of_fuel_consumed", "mmbtu_per_unit", "heat_input"), ~ sum(.x, na.rm = TRUE)),
            sulfur_content = max(sulfur_content, na.rm = TRUE),
            avg_sulfur_content = if_else(sum(quantity_of_fuel_consumed, na.rm = TRUE) > 0,
                                         sum(quantity_of_fuel_consumed * sulfur_content, na.rm = TRUE) / sum(quantity_of_fuel_consumed, na.rm = TRUE),
                                         sum(quantity_of_fuel_consumed * sulfur_content, na.rm = TRUE) / 1),
            heat_input = sum(heat_input, na.rm = TRUE),  
            fuel_consum = sum(quantity_of_fuel_consumed, na.rm = TRUE)) %>% 
  ungroup() %>% 
  mutate(fuel_type = if_else(fuel_type %in% c("MSN", "MSB"), "MSW", fuel_type)) %>% 
  group_by(pick(all_of(temporal_res_cols)), plant_id, boiler_id, prime_mover, fuel_type, physical_unit_label) %>% 
  slice_max(fuel_consum) %>% # take maximum value of total fuel consumption if there are duplicates
  ungroup() %>% 
  arrange(as.numeric(plant_id)) %>%
  select(all_of(temporal_res_cols),
         plant_id, 
         boiler_id,
         prime_mover,
         fuel_type,
         physical_unit_label,
         avg_sulfur_content,
         heat_input,
         fuel_consum) 
  
# identify annual sulfur content for annual reporters to all months, since they will only report in December
avg_sulfur_content_annual_reporters <- 
  avg_sulfur_content %>% 
  left_join(eia_923$boiler_fuel_data %>% 
              select(all_of(temporal_res_cols), plant_id, boiler_id, prime_mover, fuel_type, respondent_frequency)) %>% 
  filter(respondent_frequency == "A" | paste0(plant_id, "_", boiler_id, "_", prime_mover) %in% am_annual_responders, 
         month == 12) %>% 
  select(-respondent_frequency, -month, -heat_input, -fuel_consum) # only keep unit identifiers and sulfur content data 

# update avg_sulfur_content with annual reporters data, applied to each month
avg_sulfur_content_2 <- 
  avg_sulfur_content %>% 
  rows_update(avg_sulfur_content_annual_reporters, by = c("plant_id", "boiler_id", "prime_mover", "fuel_type")) %>% 
  rows_update(all_units_4 %>% # add in heat input
                left_join(eia_923$boiler_fuel_data %>% filter(respondent_frequency %in% c("A", "AM"))) %>% 
                filter(respondent_frequency == "A" | paste0(plant_id, "_", boiler_id, "_", prime_mover) %in% am_annual_responders) %>% 
                select(all_of(temporal_res_cols), plant_id, "boiler_id" = unit_id, prime_mover, "fuel_type" = primary_fuel_type, heat_input) %>% 
                distinct(), 
              by = c(temporal_res_cols, "plant_id", "boiler_id", "prime_mover", "fuel_type"), unmatched = "ignore") %>% 
  rows_update(eia_923_annual_props %>% select(all_of(temporal_res_cols), plant_id, boiler_id, prime_mover, fuel_type, fuel_consum), 
              by = c(temporal_res_cols, "plant_id", "boiler_id", "prime_mover", "fuel_type"), unmatched = "ignore") # add in fuel consum for annual reporters when available

avg_sulfur_content_fuel <- # avg sulfur content grouped by fuel type
  avg_sulfur_content_2 %>%
  filter(avg_sulfur_content > 0) %>%
  group_by(fuel_type) %>% 
  summarize(avg_sulfur_content = mean(avg_sulfur_content, na.rm = TRUE),
            sd_sulfur_content = sd(avg_sulfur_content, na.rm = TRUE),
            min_sulfur_content = min(avg_sulfur_content),
            max_sufur_content = max(avg_sulfur_content)) %>% 
  arrange(fuel_type) %>% 
  ungroup()


### Estimate SO2 emissions using sulfur content ---------

# combine EF tables 
emission_factors_all <- 
  rbind(emission_factors_pu, 
        emission_factors_hi) %>% 
  distinct()

estimated_so2_emissions_content <- 
  all_units_4 %>% select(all_of(temporal_res_cols), plant_id, unit_id, prime_mover, botfirty, primary_fuel_type) %>% 
  inner_join(avg_sulfur_content_2 %>% filter(avg_sulfur_content > 0), 
             by = c(temporal_res_cols, "plant_id", "unit_id" = "boiler_id", "primary_fuel_type" = "fuel_type", "prime_mover")) %>% # inner join to only include units with sulfur content
  left_join(schedule_8c %>% 
              select(plant_id, boiler_id, so2_removal_efficiency_rate_at_annual_operating_factor) %>% 
              group_by(plant_id, boiler_id) %>% 
              slice_max(so2_removal_efficiency_rate_at_annual_operating_factor, # identify maximum SO2 removal values for each unit 
                        with_ties = FALSE) %>% 
              ungroup(), 
            by = c("plant_id", "unit_id" = "boiler_id")) %>% 
  mutate(so2_removal_efficiency_rate_at_annual_operating_factor = 
           if_else(is.na(so2_removal_efficiency_rate_at_annual_operating_factor), 0, 
                   so2_removal_efficiency_rate_at_annual_operating_factor)) %>%  
  left_join(emission_factors_all %>%
              select(prime_mover, botfirty, so2_ef, so2_flag, unit_flag, primary_fuel_type) %>% 
              mutate(botfirty = if_else(botfirty %in% c("null", "N/A"), NA_character_, botfirty)) %>% # fill null or N/A botfirty with NA
                       distinct(), 
            by = c("prime_mover", "botfirty", "primary_fuel_type")) %>%
  mutate(avg_sulfur_content = if_else(so2_flag == "S" & !is.na(so2_flag), avg_sulfur_content, 1), 
         so2_mass = if_else(unit_flag == "PhysicalUnits",
                            (so2_ef * avg_sulfur_content * fuel_consum * (1 - so2_removal_efficiency_rate_at_annual_operating_factor)) / 2000,
                            (so2_ef * avg_sulfur_content * heat_input * (1 - so2_removal_efficiency_rate_at_annual_operating_factor)) / 2000)) %>% 
  filter(so2_mass >= 0) %>% 
  mutate(so2_source = "Estimated using emissions factor and plant-specific sulfur content") %>% 
    select(all_of(temporal_res_cols),
         plant_id, 
         unit_id, 
         prime_mover, 
         so2_mass, 
         so2_source, 
         unit_flag) %>%
  add_count(pick(all_of(temporal_res_cols)), plant_id, unit_id, prime_mover, sort = TRUE) %>% # Some units match to multiple EF under different unit_flags. We want default to be "PhysicalUnits", so where there are multiple rows per unit, we take only "PhysicalUnits"
  group_by(pick(all_of(temporal_res_cols)), plant_id, unit_id, prime_mover) %>% 
  mutate(flags = tolower(paste(unit_flag, collapse = ", "))) %>% ungroup() %>% # listing unit flags to only keep units that have 1 "PhysicalUnits" EF estimation
  filter(unit_flag == "PhysicalUnits" & n == 1 |
         unit_flag == "PhysicalUnits" & n == 2 & flags == "physicalunits, heatinput" | 
         unit_flag != "PhysicalUnits" & n == 1) %>%
  select(-n, -flags) %>% ungroup()

# determine SO2 mass for PR coal plants 
### Note: check for updates or changes each data year ###

pr_coal_plants <- 
  all_units_4 %>% 
  filter(plant_state == "PR", primary_fuel_type %in% coal_fuels) %>% 
  select(plant_id, primary_fuel_type, prime_mover, botfirty) %>% distinct()

so2_pr <- # calculate average sulfur content and removal rate for coal types by fuel, PM, and botfirty
  avg_sulfur_content_2 %>% 
  left_join(schedule_8c %>%
              select(plant_id, boiler_id, so2_removal_efficiency_rate_at_annual_operating_factor) %>%
              group_by(plant_id, boiler_id) %>%
              slice_max(so2_removal_efficiency_rate_at_annual_operating_factor, # identify max so2 removal rate
                        with_ties = FALSE) %>% ungroup(),
            by = c("plant_id", "boiler_id")) %>%
  mutate(botfirty = NA_character_) %>% # create a botfirty column, and fill in with data from all_units_4
  rows_update(all_units_4 %>% 
                select(all_of(temporal_res_cols), plant_id, boiler_id = unit_id, botfirty, prime_mover) %>% 
                distinct(), 
              by = c(temporal_res_cols, "plant_id", "boiler_id", "prime_mover"), 
              unmatched = "ignore") %>% 
  filter(fuel_type %in% unique(pr_coal_plants$primary_fuel_type), 
         prime_mover %in% unique(pr_coal_plants$prime_mover), 
         botfirty == "FLUIDIZED", 
         avg_sulfur_content > 0) %>% # check each year if botfirty needs to change
  group_by(pick(all_of(temporal_res_cols)), fuel_type, prime_mover, botfirty) %>% 
  summarize(avg_sulfur_content = mean(avg_sulfur_content, na.rm = TRUE), 
            so2_removal_efficiency_rate_at_annual_operating_factor = mean(so2_removal_efficiency_rate_at_annual_operating_factor, na.rm = TRUE)) %>% 
  ungroup()

estimated_so2_emissions_content_pr <- # estimate SO2 mass for PR coal plants
  eia_923$generation_and_fuel_combined %>% 
  filter(plant_id %in% pr_coal_plants$plant_id & fuel_type %in% pr_coal_plants$primary_fuel_type) %>% 
  select(all_of(temporal_res_cols),
         plant_id, 
         prime_mover, 
         "primary_fuel_type" = fuel_type, 
         physical_unit_label, 
         quantity, 
         tot_mmbtu) %>% 
  left_join(dist_props) %>% 
  mutate(fuel_consum = prop * quantity, 
         heat_input = prop * tot_mmbtu) %>%
  group_by(pick(all_of(temporal_res_cols)), plant_id, generator_id, prime_mover, primary_fuel_type) %>% 
  summarize(fuel_consum = sum(fuel_consum, na.rm = TRUE), 
            heat_input = sum(heat_input, na.rm = TRUE)) %>% 
  ungroup() %>% 
  left_join(so2_pr, by = c(temporal_res_cols, "primary_fuel_type" = "fuel_type", "prime_mover")) %>% 
  left_join(emission_factors_all %>%
              select(prime_mover, botfirty, so2_ef, so2_flag, unit_flag, primary_fuel_type),
            by = c("prime_mover", "botfirty", "primary_fuel_type")) %>%
  mutate(so2_mass = if_else(unit_flag == "PhysicalUnits", 
                            (so2_ef * avg_sulfur_content * fuel_consum * (1 - so2_removal_efficiency_rate_at_annual_operating_factor)) / 2000,
                            (so2_ef * avg_sulfur_content * heat_input * (1 - so2_removal_efficiency_rate_at_annual_operating_factor)) / 2000), 
         so2_source = "Estimated using emissions factor and plant-specific sulfur content") %>% 
  select(all_of(temporal_res_cols), plant_id, unit_id = generator_id, prime_mover, so2_mass, so2_source) 

### Join sulfur emissions to all units df  --------

all_units_5 <- # update all units
  all_units_4 %>%
  rows_patch(estimated_so2_emissions_content %>% select(-unit_flag),  
              by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover"), unmatched = "ignore") %>% 
  rows_patch(estimated_so2_emissions_content_pr, 
              by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover"), unmatched = "ignore") 


## SO2 emissions - physical units ----------

biomass_consum_edits <- 
  eia_fuel_consum_fuel_type %>% 
  filter(fuel_type %in% c("MSN", "MSB")) %>% 
  mutate(fuel_type = "MSW") %>% 
  group_by(pick(all_of(temporal_res_cols)), plant_id, prime_mover, fuel_type) %>% 
  summarize(across(contains("923"), 
                   ~ sum(.x)))

eia_fuel_consum_fuel_type_2 <- 
  rbind(eia_fuel_consum_fuel_type %>% filter(!fuel_type %in% c("MSN", "MSB")), 
        biomass_consum_edits)

prop_manual_corrections <- 
  manual_corrections %>% 
  filter(column_to_update == "prop") %>% 
  select(plant_id, unit_id, "prop" = update) %>% 
  mutate(prop = as.numeric(prop))

units_estimated_fuel <- # df that will be used to calculate SO2 and NOx emissions with distributed heat input and fuel consumption
  all_units_5 %>% 
  group_by(pick(all_of(temporal_res_cols)), plant_id, plant_state, prime_mover, primary_fuel_type) %>% 
  mutate(total_heat_input = sum(heat_input, na.rm = TRUE)) %>% 
  ungroup() %>% 
  filter(!is.na(heat_input)) %>%   
  mutate(prop = if_else(total_heat_input != 0, heat_input / total_heat_input, 0)) %>% # handle divide by 0 by assigning prop of 0 to zero total_heat_input values
  select(all_of(temporal_res_cols),
         plant_id, 
         plant_state,
         prime_mover, 
         unit_id, 
         botfirty,
         primary_fuel_type,
         prop) %>% 
  rows_update(prop_manual_corrections, by = c("plant_id", "unit_id"), unmatched = "ignore") %>% # manually update some proportions due to wrong assignment of 1 instead of 0
  rows_update(og_fuel_types_update %>% select(plant_id, unit_id, primary_fuel_type), # convert to OG fuel type to match EIA-923 data
              by = c("plant_id", "unit_id"), unmatched = "ignore") %>% 
  left_join(eia_fuel_consum_fuel_type_2,
             by = c(temporal_res_cols, "plant_id", "prime_mover", "primary_fuel_type" = "fuel_type")) %>%
  rows_update(og_fuel_types_update %>% select(plant_id, unit_id, "primary_fuel_type" = fuel_code), # convert fuel type back to more specific gas to calculate emissions
              by = c("plant_id", "unit_id"), unmatched = "ignore") %>% 
  mutate(heat_input = heat_input_923 * prop,
         fuel_consum = fuel_consum_923 * prop) %>% 
  select(-c(contains("923")), -c(contains("nonoz"))) 

# calculating sulfur content for coal fuel types by state
default_sulfur_content_coal <- 
  eia_923$boiler_fuel_data %>% 
  group_by(plant_state, fuel_type) %>% 
  summarize(across(c(starts_with(c("quantity", "mmbtu_")), "total_fuel_consumption_quantity"), ~ sum(.x, na.rm = TRUE)),
            sulfur_content = max(sulfur_content, na.rm = TRUE)) %>% 
  ungroup() %>% 
  mutate(heat_input = quantity_of_fuel_consumed * mmbtu_per_unit) %>% 
  group_by(plant_state, fuel_type) %>% 
  summarize(avg_sulfur_content = if_else(sum(quantity_of_fuel_consumed, na.rm = TRUE) > 0, 
                                         sum(quantity_of_fuel_consumed * sulfur_content, na.rm = TRUE) / sum(quantity_of_fuel_consumed, na.rm = TRUE), 
                                         sum(quantity_of_fuel_consumed * sulfur_content, na.rm = TRUE) / 1)) %>% 
  filter(fuel_type %in% coal_fuels, avg_sulfur_content > 0) %>% 
  select(plant_state,
         fuel_type,
         avg_sulfur_content)

### creating physical units table for SO2

emission_factors_so2_pu <- 
  emission_factors_pu %>%
  filter(primary_fuel_type != "OTH" |
           so2_ef != 2.8,
         unit_flag == "PhysicalUnits") %>%
  select(!starts_with("nox")) %>% 
  mutate(botfirty = if_else(botfirty %in% c("null", "N/A"), NA_character_, botfirty)) %>% # fill null or N/A botfirty with NA
  distinct()
  
## creating heat input table for SO2

emission_factors_so2_heat <- 
  emission_factors_hi %>%
  mutate(unit_flag = if_else(unit_flag == "heatinput", "HeatInput", unit_flag)) %>%
  filter(unit_flag == "HeatInput") %>%
  select(!starts_with("nox")) %>% 
  mutate(botfirty = if_else(botfirty %in% c("null", "N/A"), NA_character_, botfirty)) %>%  # fill null or N/A botfirty with NA
  distinct()

### Estimate SO2 emissions - coal --------

so2_emissions_pu_coal <-
  units_estimated_fuel %>% 
  inner_join(default_sulfur_content_coal, 
            by = c("plant_state",
                   "primary_fuel_type" = "fuel_type")) %>% 
  left_join(emission_factors_so2_pu %>% 
              select(prime_mover, primary_fuel_type, botfirty, so2_ef, so2_flag, unit_flag), 
            by = c("prime_mover",
                   "botfirty",
                   "primary_fuel_type")) %>%
  mutate(avg_sulfur_content = if_else(so2_flag == "S" & !is.na(so2_flag), avg_sulfur_content, 1),
         so2_mass = if_else(unit_flag == "PhysicalUnits", 
                            so2_ef * avg_sulfur_content * fuel_consum / 2000,
                            so2_ef * avg_sulfur_content * heat_input / 2000)) %>% 
  filter(so2_mass >= 0 & !is.na(heat_input)) %>% 
  select(all_of(temporal_res_cols),
         plant_id,
         unit_id,
         prime_mover,
         so2_mass, 
         -contains("oz")) %>% 
  mutate(so2_source = "Estimated using emissions factor") 

### Estimate SO2 emissions - non coal ----------

so2_emissions_pu_noncoal <- 
  units_estimated_fuel %>% 
  left_join(avg_sulfur_content_fuel %>% select(fuel_type, avg_sulfur_content), 
            by = c("primary_fuel_type" = "fuel_type")) %>% 
  left_join(emission_factors_so2_pu %>% 
              select(prime_mover, primary_fuel_type, botfirty, so2_ef, so2_flag, unit_flag), 
            by = c("prime_mover",
                   "botfirty",
                   "primary_fuel_type")) %>%
  mutate(avg_sulfur_content = if_else(so2_flag == "S" & !is.na(so2_flag), avg_sulfur_content, 1),
         so2_mass = if_else(unit_flag == "PhysicalUnits", 
                            so2_ef * avg_sulfur_content * fuel_consum / 2000,
                            so2_ef * avg_sulfur_content * heat_input / 2000)) %>% 
  filter(so2_mass >= 0 & !is.na(heat_input)) %>% 
  select(all_of(temporal_res_cols),
         plant_id,
         unit_id,
         prime_mover,
         so2_mass, 
         -contains("oz")) %>% 
  mutate(so2_source = "Estimated using emissions factor") 
  
  
### Estimate SO2 emissions with heat input - coal ------

so2_emissions_heat_coal <- 
  units_estimated_fuel %>% 
  rows_update(all_units_5 %>% # update NA heat inputs with those from the unit file
                select(all_of(temporal_res_cols), plant_id, unit_id, prime_mover, heat_input) %>% 
                filter(!is.na(heat_input)) %>% 
                distinct(), 
              by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover"), unmatched = "ignore") %>% 
  left_join(default_sulfur_content_coal, # renaming for consistent naming
            by = c("primary_fuel_type" = "fuel_type",
                   "plant_state")) %>% 
  left_join(emission_factors_so2_heat %>% 
              select(prime_mover, primary_fuel_type, botfirty, so2_ef, so2_flag, unit_flag), 
            by = c("prime_mover",
                   "botfirty",
                   "primary_fuel_type")) %>%
  mutate(avg_sulfur_content = if_else(so2_flag == "S" & !is.na(so2_flag), avg_sulfur_content, 1),
         so2_mass = if_else(unit_flag == "HeatInput", 
                            so2_ef * avg_sulfur_content * heat_input / 2000, 0)) %>% 
  filter(so2_mass >= 0 & !is.na(heat_input)) %>% 
  select(all_of(temporal_res_cols),
         plant_id,
         unit_id,
         prime_mover,
         so2_mass, 
         -contains("oz")) %>% 
  mutate(so2_source = "Estimated using emissions factor")


### Estimate SO2 emissions with heat input - non coal ---------

so2_emissions_heat_noncoal <- 
  units_estimated_fuel %>% 
  rows_update(all_units_5 %>% # update NA heat inputs with those from the unit file
                select(all_of(temporal_res_cols), plant_id, unit_id, prime_mover, heat_input) %>% 
                filter(!is.na(heat_input)) %>% 
                distinct(), 
              by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover"), unmatched = "ignore") %>% 
  left_join(avg_sulfur_content_fuel %>% select(fuel_type, avg_sulfur_content), # renaming for consistent naming
            by = c("primary_fuel_type" = "fuel_type")) %>%
  left_join(emission_factors_so2_heat %>% 
              select(prime_mover, primary_fuel_type, botfirty, so2_ef, so2_flag, unit_flag), 
            by = c("prime_mover",
                   "botfirty",
                   "primary_fuel_type")) %>%
  mutate(avg_sulfur_content = if_else(so2_flag == "S" & !is.na(so2_flag), avg_sulfur_content, 1),
         so2_mass = if_else(unit_flag == "HeatInput", 
                            so2_ef * avg_sulfur_content * heat_input / 2000, 0)) %>% 
  filter(so2_mass >= 0 & !is.na(heat_input)) %>% 
  select(all_of(temporal_res_cols), 
         plant_id,
         unit_id,
         prime_mover,
         so2_mass, 
         -contains("oz")) %>% 
  mutate(so2_source = "Estimated using emissions factor") 


### Update units with estimated SO2 --------

# update all_units DF
all_units_6 <- 
  all_units_5 %>% 
  rows_patch(so2_emissions_pu_coal, 
             by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover")) %>% 
  rows_patch(so2_emissions_pu_noncoal, 
             by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover")) %>% 
  rows_patch(so2_emissions_heat_coal, 
             by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover")) %>% 
  rows_patch(so2_emissions_heat_noncoal, 
             by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover"))

## CO2 emissions --------

### Fuel-weighted CO2 emission factors --------

# Units that burn several fuels get a heat-weighted CO2 emission factor from their EIA-923 fuel
# mix, rather than the factor of their primary fuel (issue #34). This follows OGE, which estimates
# emissions by fuel from EIA-923 fuel consumption, and fills gaps in CAMPD CO2 with a fuel-weighted
# factor from EIA-923 before falling back to the primary fuel. In order of preference:
#  1) the unit's EIA-923 boiler fuel mix in the month, or else over the year (annual reporters)
#  2) for units not in CAMPD whose heat input is distributed from EIA-923 prime mover-level data, the fuel mix
#     of the plant and prime mover in EIA-923 Generation and Fuel in the month, the same data
#     as their heat input
#  3) the unit's primary fuel factor
# OG and OTH in the fuel mix are recoded for units in og_oth_units_to_change_fuel_type.csv, as
# their primary fuel is (e.g. OG at Burns Harbor is coke oven gas). Fuels without a CO2 factor
# are left out of the mix. The biomass adjustment in the plant file later removes the CO2 of
# biomass fuels, so it now removes it from units that were assigned the biomass factor.

co2_ef_by_fuel <-
  co2_ef %>%
  filter(!is.na(eia_fuel_code)) %>%
  distinct(fuel_type = eia_fuel_code, co2_ef)

# recode OG and OTH fuel to each unit's more specific fuel code
og_oth_fuel_recodes <-
  og_fuel_types_update %>%
  distinct(plant_id, unit_id, fuel_type = primary_fuel_type, fuel_code) %>%
  group_by(plant_id, unit_id, fuel_type) %>%
  slice_head(n = 1) %>%
  ungroup()

recode_og_oth_fuel <- function(fuel_mix) {
  fuel_mix %>%
    left_join(og_oth_fuel_recodes, by = c("plant_id", "unit_id", "fuel_type")) %>%
    mutate(fuel_type = coalesce(fuel_code, fuel_type)) %>%
    select(-fuel_code)
}

# fuels whose CO2 emissions are considered zero (eGRID2023 Technical Guide, section 3.1.1.1),
# which have no factor in co2_ch4_n2o_ef.csv
zero_co2_fuels <- c("H2", "NUC", "PUR", "SUN", "WH", "WAT", "WND", "MWH")

# heat-weighted CO2 emission factor of each group's fuel mix. Groups with a fuel that has no
# CO2 factor (e.g. SGC) get none, so they keep their primary fuel factor
calc_weighted_co2_ef <- function(fuel_mix, group_cols) {
  fuel_mix %>%
    filter(heat_input > 0) %>%
    left_join(co2_ef_by_fuel, by = "fuel_type") %>%
    mutate(co2_ef = if_else(fuel_type %in% zero_co2_fuels, 0, co2_ef)) %>%
    group_by(pick(all_of(group_cols))) %>%
    summarize(co2_ef_mix = if_else(any(is.na(co2_ef)), NA_real_,
                                   sum(heat_input * co2_ef) / sum(heat_input))) %>%
    ungroup()
}

# 1) unit-level fuel mix from EIA-923 boiler fuel data
unit_fuel_mix <-
  eia_923_boilers %>%
  select(all_of(temporal_res_cols), plant_id, unit_id = boiler_id, prime_mover, fuel_type, heat_input) %>%
  recode_og_oth_fuel()

unit_co2_ef_month <-
  calc_weighted_co2_ef(unit_fuel_mix, c(temporal_res_cols, "plant_id", "unit_id", "prime_mover")) %>%
  rename(co2_ef_unit_month = co2_ef_mix)

unit_co2_ef_year <-
  calc_weighted_co2_ef(unit_fuel_mix, c("year", "plant_id", "unit_id", "prime_mover")) %>%
  rename(co2_ef_unit_year = co2_ef_mix)

# 2) plant and prime mover fuel mix from EIA-923 Generation and Fuel, for units not in CAMPD with prime 
# mover-level heat input. CAMPD units keep their own primary fuel: e.g. auxiliary oil boilers at coal 
# plants (Cardinal 2828, Mountaineer 6264) would otherwise get the coal factor of the plant's steam turbines
pm_fuel_mix <-
  all_units_6 %>%
  filter(heat_input_source == "EIA Prime Mover-level Data", source != "EPA") %>%
  distinct(across(all_of(temporal_res_cols)), plant_id, unit_id, prime_mover) %>%
  inner_join(eia_923$generation_and_fuel_combined %>%
               filter(!(plant_id == 54808 & combined_heat_and_power_plant == "N")) %>% # same exclusion as above, for a duplication issue
               group_by(pick(all_of(temporal_res_cols)), plant_id, prime_mover, fuel_type) %>%
               summarize(heat_input = sum(tot_mmbtu, na.rm = TRUE)) %>%
               ungroup(),
             by = c(temporal_res_cols, "plant_id", "prime_mover"),
             relationship = "many-to-many") %>%
  recode_og_oth_fuel()

pm_co2_ef_month <-
  calc_weighted_co2_ef(pm_fuel_mix, c(temporal_res_cols, "plant_id", "unit_id", "prime_mover")) %>%
  rename(co2_ef_pm_month = co2_ef_mix)

### Estimate CO2 emissions --------

co2_emissions <-
  all_units_6 %>%
  select(all_of(temporal_res_cols), plant_id, unit_id, primary_fuel_type, prime_mover, heat_input, heat_input_source, co2_mass) %>%
  inner_join(co2_ef_by_fuel, by = c("primary_fuel_type" = "fuel_type")) %>% # 3) primary fuel factor; as before, only units whose primary fuel has a CO2 factor are estimated
  left_join(unit_co2_ef_month, by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover")) %>%
  left_join(unit_co2_ef_year, by = c("year", "plant_id", "unit_id", "prime_mover")) %>%
  left_join(pm_co2_ef_month, by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover")) %>%
  mutate(co2_ef = case_when(!is.na(co2_ef_unit_month) ~ co2_ef_unit_month,
                            !is.na(co2_ef_unit_year) ~ co2_ef_unit_year,
                            heat_input_source == "EIA Prime Mover-level Data" & !is.na(co2_ef_pm_month) ~ co2_ef_pm_month,
                            TRUE ~ co2_ef),
         co2_mass = heat_input * co2_ef,
         co2_source = "Estimated using emissions factor") %>%
  select(-c(co2_ef, starts_with("co2_ef_"), heat_input, heat_input_source, primary_fuel_type)) %>%
  filter(!is.na(co2_mass))

### Update units with estimated CO2 emissions --------

all_units_7 <- 
  all_units_6 %>% 
  rows_patch(co2_emissions %>% distinct(),
             by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover"), unmatched = "ignore") 

## NOx Emissions -----

### NOx emissions - rate -------

# where available, NOx rates are used to estimates NOx emissions
# we use Schedule 8C to obtain unit level NOx rates

nox_rates_ann <- # calculating annual NOx emission rates used to estimate NOx emissions
  schedule_8c %>% 
  rename(unit_id = boiler_id) %>%
  select(plant_id, unit_id, nox_emission_rate_entire_year_lbs_mmbtu, status) %>%
  filter(!is.na(nox_emission_rate_entire_year_lbs_mmbtu)) %>% 
  group_by(plant_id, unit_id) %>%
  summarize(nox_rate_ann = min(nox_emission_rate_entire_year_lbs_mmbtu, na.rm = TRUE)) %>% 
  ungroup()

nox_rates_oz <- # calculating ozone NOx emission rates used to estimate NOx emissions
  schedule_8c %>% 
  rename(unit_id = boiler_id) %>%
  select(plant_id, unit_id, nox_emission_rate_may_through_september_lbs_mmbtu, status) %>%
  filter(!is.na(nox_emission_rate_may_through_september_lbs_mmbtu)) %>% 
  group_by(plant_id, unit_id) %>%
  summarize(nox_rate_oz = min(nox_emission_rate_may_through_september_lbs_mmbtu, na.rm = TRUE)) %>% 
  ungroup()

# calculate NOx emissions using annual emissions rate for non-ozone months
nox_emissions_ann <- 
  all_units_7 %>% select(all_of(temporal_res_cols), plant_id, unit_id, prime_mover, heat_input) %>% 
  filter(!month %in% c(5:9)) %>% 
  inner_join(nox_rates_ann) %>% 
  mutate(# calculate NOx emissions for each unit and time period
    nox_mass = nox_rate_ann * heat_input / 2000, 
    nox_source = "Estimated based on unit-level NOx emission rates") %>%
  select(-nox_rate_ann, -contains("heat_input")) %>% 
  filter(!is.na(nox_mass))

# calculate NOx emissions using ozone emissions rate for ozone months
nox_emissions_oz <-
  all_units_7 %>% select(all_of(temporal_res_cols), plant_id, unit_id, prime_mover, heat_input) %>%
  filter(month %in% c(5:9)) %>% 
  inner_join(nox_rates_oz) %>%
  mutate(nox_mass = (nox_rate_oz * heat_input) / 2000,
         nox_source = "Estimated based on unit-level NOx ozone season emission rates") %>%
  select(-nox_rate_oz) %>%
  filter(!is.na(nox_mass)) 

# fill ozone months using the annual NOx rates if they are not filled previously 
nox_emissions_oz_annual_rate <- 
  all_units_7 %>% select(all_of(temporal_res_cols), plant_id, unit_id, prime_mover, heat_input) %>%
  filter(month %in% c(5:9)) %>% 
  inner_join(nox_rates_ann) %>% 
  mutate(# calculate NOx emissions for each unit and time period
    nox_mass = nox_rate_ann * heat_input / 2000, 
    nox_source = "Estimated based on unit-level NOx emission rates") %>%
  select(-nox_rate_ann, -contains("heat_input")) %>% 
  filter(!is.na(nox_mass))

nox_emissions_rates <-
  all_units_7 %>%
  rows_patch(nox_emissions_ann, 
             by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover"), unmatched = "ignore") %>% 
  rows_patch(nox_emissions_oz,
             by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover"), unmatched = "ignore") %>% 
  rows_patch(nox_emissions_oz_annual_rate, 
             by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover"), unmatched = "ignore")

### NOx emissions - emissions factor -----

### creating NOx physical units table

emission_factors_nox_pu <- 
  emission_factors_pu %>%
  filter(nox_unit_flag == "PhysicalUnits") %>%
  select(!starts_with("so2") & -c(unit_flag)) %>%
  mutate(botfirty = if_else(botfirty %in% c("null", "N/A"), NA_character_, botfirty)) %>% # some null or NA botfirty are text, fill with NA
  distinct() 
  

#### Estimate NOx annual emissions with EF --------

nox_emissions_factor <-
  units_estimated_fuel %>% 
  left_join(emission_factors_nox_pu %>%
              select(prime_mover, primary_fuel_type, botfirty, nox_ef, nox_ef_num, nox_ef_denom), 
            by = c("prime_mover",
                   "botfirty",
                   "primary_fuel_type")) %>%
  group_by(pick(all_of(temporal_res_cols)), plant_id, unit_id, prime_mover) %>%
  mutate(# calculate NOx emissions 
         nox_mass = fuel_consum * nox_ef / 2000,
         nox_source = "Estimated using emissions factor") %>%
  ungroup() %>% 
  filter(nox_mass >= 0 & !is.na(heat_input)) %>% 
  select(all_of(temporal_res_cols),
         plant_id,
         unit_id,
         prime_mover,
         nox_mass, 
         nox_source) 


#### Estimate NOx annual emissions with heat input --------

emission_factors_nox_hi <- 
  emission_factors_hi %>%
  filter(nox_unit_flag == "HeatInput") %>%
  select(!starts_with("so2") & -c(unit_flag)) %>%
  mutate(botfirty = if_else(botfirty %in% c("null", "N/A"), NA_character_, botfirty)) %>% # some null or NA botfirty are text, fill with NA
  distinct() 

nox_emissions_heat_input <- 
  nox_emissions_rates %>%
  inner_join(emission_factors_nox_hi %>%
              select(prime_mover, primary_fuel_type, botfirty, nox_ef, nox_ef_num, nox_ef_denom), 
            by = c("prime_mover",
                   "botfirty",
                   "primary_fuel_type")) %>%
  select(all_of(temporal_res_cols), plant_id, unit_id, primary_fuel_type, prime_mover, heat_input, nox_ef, nox_ef, nox_ef_num, nox_ef_denom) %>%
  group_by(pick(all_of(temporal_res_cols)), plant_id, unit_id, primary_fuel_type, nox_ef, nox_ef_num, nox_ef_denom) %>%
  mutate(# calculate NOx emissions 
         nox_mass = heat_input * nox_ef / 2000,
         nox_source = "Estimated using emissions factor") %>%
  ungroup() %>%
  filter(nox_mass >= 0 & !is.na(heat_input)) %>% 
  select(all_of(temporal_res_cols),
         plant_id,
         unit_id,
         prime_mover,
         primary_fuel_type, 
         nox_mass,
         nox_source) 


#### Update units with estimating NOx --------

all_units_8 <- 
  nox_emissions_rates %>%
  rows_patch(nox_emissions_factor,
             by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover"), unmatched = "ignore") %>%
  rows_patch(nox_emissions_heat_input,
             by = c(temporal_res_cols, "plant_id", "unit_id", "prime_mover"), unmatched = "ignore")


## SO2 and NOx from secondary fuels --------

# SO2 estimated from unit-level sulfur content, and SO2 and NOx estimated with physical-unit
# emission factors, use the EIA-923 consumption of each unit's primary fuel at its plant and prime
# mover, distributed among the units with that primary fuel. Fuel at the plant and prime mover that
# is no unit's primary fuel (e.g. blast furnace gas and natural gas at Burns Harbor) was not
# assigned to any unit, so its SO2 and NOx were missing (issue #34). As in OGE, which calculates
# SO2 and NOx by fuel, we add them here:
#  a) units with EIA-923 boiler fuel data get the unassigned fuels their boiler reports
#  b) remaining unassigned fuel at a plant and prime mover without CAMPD units is distributed to
#     its units by heat input (at plants with CAMPD units, it may belong to a monitored unit)
# Emissions use the same factor tables and sulfur contents as the primary fuel: physical-unit
# factors where available, else heat-input factors, with the unit's own sulfur content where
# reported and its Schedule 8C SO2 removal efficiency where reported. They are only added to estimates from
# these paths: CAMPD SO2 and NOx, NOx from Schedule 8C rates, and heat-input estimates (which
# already use the unit's total heat input) are unchanged.

unit_keys <- c(temporal_res_cols, "plant_id", "unit_id", "prime_mover")

# units whose SO2 or NOx were estimated by the paths above
so2_content_keys <-
  all_units_4 %>% filter(is.na(so2_mass)) %>% select(all_of(unit_keys)) %>%
  semi_join(estimated_so2_emissions_content %>% filter(!is.na(so2_mass)), by = unit_keys)

so2_pu_keys <-
  all_units_5 %>% filter(is.na(so2_mass)) %>% select(all_of(unit_keys)) %>%
  semi_join(bind_rows(so2_emissions_pu_coal, so2_emissions_pu_noncoal) %>% filter(!is.na(so2_mass)), by = unit_keys)

nox_pu_keys <-
  nox_emissions_rates %>% filter(is.na(nox_mass)) %>% select(all_of(unit_keys)) %>%
  semi_join(nox_emissions_factor %>% filter(!is.na(nox_mass)), by = unit_keys)

# each unit's primary fuel as matched to EIA-923 Generation and Fuel above (OG/OTH units use their EIA code)
units_primary_923 <-
  units_estimated_fuel %>%
  distinct(across(all_of(unit_keys)), primary_fuel_type) %>%
  rows_update(og_fuel_types_update %>% distinct(plant_id, unit_id, primary_fuel_type),
              by = c("plant_id", "unit_id"), unmatched = "ignore")

assigned_fuels <-
  units_primary_923 %>%
  distinct(across(all_of(temporal_res_cols)), plant_id, prime_mover, fuel_type = primary_fuel_type)

unassigned_fuels_pm <-
  eia_fuel_consum_fuel_type_2 %>%
  filter(heat_input_923 > 0 | fuel_consum_923 > 0) %>%
  anti_join(assigned_fuels, by = c(temporal_res_cols, "plant_id", "prime_mover", "fuel_type")) %>%
  semi_join(assigned_fuels, by = c(temporal_res_cols, "plant_id", "prime_mover")) # plant and prime movers with units

# a) unassigned fuels reported in each unit's EIA-923 boiler fuel data
secondary_fuels_boilers <-
  eia_923_boilers %>%
  mutate(fuel_type = if_else(fuel_type %in% c("MSN", "MSB"), "MSW", fuel_type)) %>%
  group_by(across(all_of(temporal_res_cols)), plant_id, unit_id = boiler_id, prime_mover, fuel_type) %>%
  summarize(heat_input = sum(heat_input, na.rm = TRUE),
            fuel_consum = sum(fuel_consum, na.rm = TRUE)) %>%
  ungroup() %>%
  filter(heat_input > 0 | fuel_consum > 0) %>%
  semi_join(units_primary_923, by = unit_keys) %>%
  semi_join(unassigned_fuels_pm, by = c(temporal_res_cols, "plant_id", "prime_mover", "fuel_type"))

# b) remaining unassigned fuel, at plant and prime movers without CAMPD units, by heat input
pm_with_campd <-
  all_units_8 %>% filter(source == "EPA") %>% distinct(plant_id, prime_mover)

units_heat_pm <-
  all_units_8 %>%
  filter(heat_input > 0) %>%
  select(all_of(unit_keys), heat_input) %>%
  semi_join(units_primary_923, by = unit_keys) %>%
  anti_join(pm_with_campd, by = c("plant_id", "prime_mover")) %>%
  group_by(across(all_of(temporal_res_cols)), plant_id, prime_mover) %>%
  mutate(prop = heat_input / sum(heat_input)) %>%
  ungroup() %>%
  select(-heat_input)

secondary_fuels_distributed <-
  unassigned_fuels_pm %>%
  left_join(secondary_fuels_boilers %>%
              group_by(across(all_of(temporal_res_cols)), plant_id, prime_mover, fuel_type) %>%
              summarize(heat_boilers = sum(heat_input), consum_boilers = sum(fuel_consum)) %>%
              ungroup(),
            by = c(temporal_res_cols, "plant_id", "prime_mover", "fuel_type")) %>%
  mutate(heat_left = pmax(heat_input_923 - coalesce(heat_boilers, 0), 0),
         consum_left = pmax(fuel_consum_923 - coalesce(consum_boilers, 0), 0)) %>%
  filter(heat_left > 0 | consum_left > 0) %>%
  inner_join(units_heat_pm, by = c(temporal_res_cols, "plant_id", "prime_mover"), relationship = "many-to-many") %>%
  anti_join(secondary_fuels_boilers %>% distinct(plant_id, unit_id, prime_mover), # units with boiler data are covered by a)
            by = c("plant_id", "unit_id", "prime_mover")) %>%
  transmute(across(all_of(unit_keys)), fuel_type,
            heat_input = heat_left * prop,
            fuel_consum = consum_left * prop)

# first emission factor per prime mover, boiler firing type and fuel
first_ef <- function(ef_table, ef_cols) {
  ef_table %>%
    select(prime_mover, botfirty, fuel_type = primary_fuel_type, all_of(ef_cols)) %>%
    filter(!is.na(.data[[ef_cols[1]]])) %>%
    group_by(prime_mover, botfirty, fuel_type) %>%
    slice_head(n = 1) %>%
    ungroup()
}

so2_ef_pu_by_fuel <- first_ef(emission_factors_so2_pu, c("so2_ef", "so2_flag")) %>% rename(so2_ef_pu = so2_ef, so2_flag_pu = so2_flag)
so2_ef_hi_by_fuel <- first_ef(emission_factors_so2_heat, c("so2_ef", "so2_flag")) %>% rename(so2_ef_hi = so2_ef, so2_flag_hi = so2_flag)
nox_ef_pu_by_fuel <- first_ef(emission_factors_nox_pu, "nox_ef") %>% rename(nox_ef_pu = nox_ef)
nox_ef_hi_by_fuel <- first_ef(emission_factors_nox_hi, "nox_ef") %>% rename(nox_ef_hi = nox_ef)

so2_removal <-
  schedule_8c %>%
  group_by(plant_id, unit_id = boiler_id) %>%
  summarize(so2_removal = max(so2_removal_efficiency_rate_at_annual_operating_factor, na.rm = TRUE)) %>%
  ungroup() %>%
  filter(is.finite(so2_removal))

secondary_fuel_emissions <-
  bind_rows(secondary_fuels_boilers, secondary_fuels_distributed) %>%
  rename(fuel_type_923 = fuel_type) %>%
  left_join(og_oth_fuel_recodes %>% rename(fuel_type_923 = fuel_type), # OG/OTH to the unit's more specific code
            by = c("plant_id", "unit_id", "fuel_type_923")) %>%
  mutate(fuel_type = coalesce(fuel_code, fuel_type_923)) %>%
  select(-fuel_code) %>%
  left_join(all_units_8 %>% distinct(across(all_of(unit_keys)), plant_state, botfirty), by = unit_keys) %>%
  left_join(so2_ef_pu_by_fuel, by = c("prime_mover", "botfirty", "fuel_type")) %>%
  left_join(so2_ef_hi_by_fuel, by = c("prime_mover", "botfirty", "fuel_type")) %>%
  left_join(nox_ef_pu_by_fuel, by = c("prime_mover", "botfirty", "fuel_type")) %>%
  left_join(nox_ef_hi_by_fuel, by = c("prime_mover", "botfirty", "fuel_type")) %>%
  # sulfur content: the unit's own, else the state average for coal, else the fuel average
  left_join(avg_sulfur_content_2 %>%
              filter(avg_sulfur_content > 0) %>%
              group_by(across(all_of(temporal_res_cols)), plant_id, unit_id = boiler_id, prime_mover, fuel_type_923 = fuel_type) %>%
              summarize(sulfur_unit = max(avg_sulfur_content)) %>%
              ungroup(),
            by = c(unit_keys, "fuel_type_923")) %>%
  left_join(default_sulfur_content_coal %>% rename(fuel_type_923 = fuel_type, sulfur_state = avg_sulfur_content),
            by = c("plant_state", "fuel_type_923")) %>%
  left_join(avg_sulfur_content_fuel %>% select(fuel_type_923 = fuel_type, sulfur_fuel = avg_sulfur_content),
            by = "fuel_type_923") %>%
  left_join(so2_removal, by = c("plant_id", "unit_id")) %>%
  mutate(sulfur = coalesce(sulfur_unit, if_else(fuel_type_923 %in% coal_fuels, sulfur_state, sulfur_fuel)),
         so2_mass_add = case_when(!is.na(so2_ef_pu) ~ so2_ef_pu * if_else(so2_flag_pu %in% "S", sulfur, 1) * fuel_consum / 2000,
                                  !is.na(so2_ef_hi) ~ so2_ef_hi * if_else(so2_flag_hi %in% "S", sulfur, 1) * heat_input / 2000),
         nox_mass_add = case_when(!is.na(nox_ef_pu) ~ nox_ef_pu * fuel_consum / 2000,
                                  !is.na(nox_ef_hi) ~ nox_ef_hi * heat_input / 2000))

# SO2 from secondary fuels is reduced by the unit's Schedule 8C SO2 removal efficiency where reported, as in OGE
secondary_so2 <-
  secondary_fuel_emissions %>%
  filter(so2_mass_add > 0) %>%
  mutate(so2_mass_add = so2_mass_add * (1 - coalesce(so2_removal, 0))) %>%
  semi_join(bind_rows(so2_content_keys, so2_pu_keys), by = unit_keys) %>%
  group_by(across(all_of(unit_keys))) %>%
  summarize(so2_mass_add = sum(so2_mass_add)) %>%
  ungroup()

secondary_nox <-
  secondary_fuel_emissions %>%
  filter(nox_mass_add > 0) %>%
  semi_join(nox_pu_keys, by = unit_keys) %>%
  group_by(across(all_of(unit_keys))) %>%
  summarize(nox_mass_add = sum(nox_mass_add)) %>%
  ungroup()

print(glue::glue("Secondary fuels: added {round(sum(secondary_so2$so2_mass_add))} tons SO2 to {nrow(distinct(secondary_so2, plant_id, unit_id))} units ",
                 "and {round(sum(secondary_nox$nox_mass_add))} tons NOx to {nrow(distinct(secondary_nox, plant_id, unit_id))} units."))

# Heat-input estimates (unit total heat input times the primary fuel factor) already count all
# fuels, but with the primary fuel's factor. Weight the factor by the unit's fuel mix, as for CO2:
# the unit's EIA-923 boiler fuel mix in the month (else the year), or for non-CAMPD units with
# prime mover-level heat input the plant and prime mover mix. Mixes with a fuel that has no
# heat-input factor keep the primary fuel factor. Sulfur contents are the state coal or fuel
# averages used for the primary fuel.
fuel_shares <- function(fuel_mix, group_cols) {
  fuel_mix %>%
    filter(heat_input > 0) %>%
    group_by(pick(all_of(group_cols))) %>%
    mutate(share = heat_input / sum(heat_input)) %>%
    ungroup() %>%
    select(all_of(group_cols), fuel_type, share)
}

unit_heat_shares <-
  bind_rows(
    fuel_shares(unit_fuel_mix, unit_keys) %>% mutate(tier = 1),
    fuel_shares(unit_fuel_mix, c("year", "plant_id", "unit_id", "prime_mover")) %>%
      inner_join(all_units_8 %>% distinct(across(all_of(unit_keys))), by = c("year", "plant_id", "unit_id", "prime_mover"),
                 relationship = "many-to-many") %>% mutate(tier = 2),
    fuel_shares(pm_fuel_mix %>% semi_join(all_units_8 %>% filter(source != "EPA"), by = unit_keys), unit_keys) %>%
      mutate(tier = 3)) %>%
  group_by(across(all_of(unit_keys))) %>%
  filter(tier == min(tier)) %>%
  ungroup() %>%
  mutate(fuel_type = if_else(fuel_type %in% c("MSN", "MSB"), "MSW", fuel_type)) %>%
  group_by(across(all_of(unit_keys)), fuel_type) %>%
  summarize(share = sum(share)) %>%
  ungroup()

# The primary fuel's share keeps the treatment of the primary fuel estimate (state coal or fuel
# average sulfur, no removal). For SO2, other fuels use the unit's own EIA-923 sulfur content where
# reported and its Schedule 8C SO2 removal efficiency, as for secondary fuels above.
unit_sulfur_by_fuel <-
  avg_sulfur_content_2 %>%
  filter(avg_sulfur_content > 0) %>%
  group_by(across(all_of(temporal_res_cols)), plant_id, unit_id = boiler_id, prime_mover, fuel_type) %>%
  summarize(sulfur_unit = max(avg_sulfur_content)) %>%
  ungroup() %>%
  recode_og_oth_fuel()

weighted_hi_factor <- function(ef_hi, ef_col, flag_col = NULL) {
  unit_heat_shares %>%
    left_join(all_units_8 %>% distinct(across(all_of(unit_keys)), plant_state, botfirty, primary_fuel_type), by = unit_keys) %>%
    left_join(ef_hi, by = c("prime_mover", "botfirty", "fuel_type")) %>%
    left_join(default_sulfur_content_coal %>% rename(sulfur_state = avg_sulfur_content), by = c("plant_state", "fuel_type")) %>%
    left_join(avg_sulfur_content_fuel %>% select(fuel_type, sulfur_fuel = avg_sulfur_content), by = "fuel_type") %>%
    left_join(unit_sulfur_by_fuel, by = c(unit_keys, "fuel_type")) %>%
    left_join(so2_removal, by = c("plant_id", "unit_id")) %>%
    mutate(secondary = fuel_type != primary_fuel_type,
           sulfur = if_else(fuel_type %in% coal_fuels, sulfur_state, sulfur_fuel),
           sulfur = if_else(secondary & !is.na(sulfur_unit), sulfur_unit, sulfur),
           ef = if (is.null(flag_col)) .data[[ef_col]] else
             .data[[ef_col]] * if_else(.data[[flag_col]] %in% "S", sulfur, 1) * if_else(secondary, 1 - coalesce(so2_removal, 0), 1)) %>%
    group_by(across(all_of(unit_keys))) %>%
    filter(n() > 1) %>% # only units with more than one fuel
    summarize(ef_weighted = if_else(any(is.na(ef)), NA_real_, sum(share * ef))) %>%
    ungroup() %>%
    filter(!is.na(ef_weighted))
}

so2_hi_keys <-
  all_units_5 %>% filter(is.na(so2_mass)) %>% select(all_of(unit_keys)) %>%
  anti_join(so2_pu_keys, by = unit_keys) %>%
  semi_join(bind_rows(so2_emissions_heat_coal, so2_emissions_heat_noncoal) %>% filter(!is.na(so2_mass), so2_mass > 0), by = unit_keys)

nox_hi_keys <-
  nox_emissions_rates %>% filter(is.na(nox_mass)) %>% select(all_of(unit_keys)) %>%
  anti_join(nox_pu_keys, by = unit_keys) %>%
  semi_join(nox_emissions_heat_input %>% filter(!is.na(nox_mass)), by = unit_keys)

so2_hi_weighted <-
  weighted_hi_factor(so2_ef_hi_by_fuel, "so2_ef_hi", "so2_flag_hi") %>%
  semi_join(so2_hi_keys, by = unit_keys) %>%
  inner_join(all_units_8 %>% select(all_of(unit_keys), heat_input), by = unit_keys) %>%
  transmute(across(all_of(unit_keys)), so2_mass_hi = ef_weighted * heat_input / 2000)

nox_hi_weighted <-
  weighted_hi_factor(nox_ef_hi_by_fuel, "nox_ef_hi") %>%
  semi_join(nox_hi_keys, by = unit_keys) %>%
  inner_join(all_units_8 %>% select(all_of(unit_keys), heat_input), by = unit_keys) %>%
  transmute(across(all_of(unit_keys)), nox_mass_hi = ef_weighted * heat_input / 2000)

print(glue::glue("Heat-input estimates with fuel-weighted factors: SO2 for {nrow(distinct(so2_hi_weighted, plant_id, unit_id))} units ",
                 "({round(sum(so2_hi_weighted$so2_mass_hi))} tons, was {round(sum(semi_join(all_units_8, so2_hi_weighted, by = unit_keys)$so2_mass, na.rm = TRUE))}), ",
                 "NOx for {nrow(distinct(nox_hi_weighted, plant_id, unit_id))} units ",
                 "({round(sum(nox_hi_weighted$nox_mass_hi))} tons, was {round(sum(semi_join(all_units_8, nox_hi_weighted, by = unit_keys)$nox_mass, na.rm = TRUE))})."))

all_units_8 <-
  all_units_8 %>%
  left_join(so2_hi_weighted, by = unit_keys) %>%
  left_join(nox_hi_weighted, by = unit_keys) %>%
  mutate(so2_mass = coalesce(so2_mass_hi, so2_mass),
         nox_mass = coalesce(nox_mass_hi, nox_mass)) %>%
  select(-so2_mass_hi, -nox_mass_hi) %>%
  left_join(secondary_so2, by = unit_keys) %>%
  left_join(secondary_nox, by = unit_keys) %>%
  mutate(so2_mass = if_else(!is.na(so2_mass_add), so2_mass + so2_mass_add, so2_mass),
         nox_mass = if_else(!is.na(nox_mass_add), nox_mass + nox_mass_add, nox_mass)) %>%
  select(-so2_mass_add, -nox_mass_add)


## Geothermal Emissions --------

geo_emissions <- 
  all_units_8 %>%
  filter(primary_fuel_type == "GEO") %>% 
  left_join(nrel_geo_type %>% filter(table_flag == "new"), 
            by = "plant_id") %>% 
  rows_patch(nrel_geo_type %>% filter(table_flag == "old"), # gap fill with old geothermal data for units that do not have a geo_code in newest data table
                by = "plant_id", unmatched = "ignore") %>% 
  left_join(geo_emission_factors , by = c("prime_mover" = "geo_type_code")) %>% 
  mutate(# calculate geothermal emissions 
         nox_mass = heat_input * nox_ef_lb_mmbtu / 2000, 
         so2_mass = heat_input * so2_ef_lb_mmbtu / 2000, 
         co2_mass = heat_input * co2_ef_lb_mmbtu / 2000, 
         nox_source = if_else(!is.na(nox_mass), "Estimated using emissions factor", NA_character_), 
         so2_source = if_else(!is.na(so2_mass), "Estimated using emissions factor", NA_character_), 
         co2_source = if_else(!is.na(co2_mass), "Estimated using emissions factor", NA_character_)) %>% 
  select(all_of(temporal_res_cols), 
         plant_id, 
         unit_id, 
         nox_mass, 
         so2_mass, 
         co2_mass, 
         nox_source, 
         so2_source, 
         co2_source)


# update all_units with geothermal emissions 

all_units_9 <- 
  all_units_8 %>% 
  rows_patch(geo_emissions, by = c(temporal_res_cols, "plant_id", "unit_id"))


# Final modifications -----  

## Add stack height ----------

stack_info <- 
  all_units_9 %>% 
  left_join(eia_860$boiler_stack_flue %>% select(plant_id, # match boiler ID to stack flue ID
                                                 boiler_id, 
                                                 stack_flue_id), 
            by = c("plant_id", "unit_id" = "boiler_id")) %>% 
  inner_join(eia_860$stack_flue %>% select(plant_id, # merge in stack flue status and stack height using stack flue ID
                                          "stack_flue_id" = stack_or_flue_id, 
                                          stack_flue_status, 
                                          "stack_height" = stack_height_feet),
            by = c("plant_id", "stack_flue_id")) %>% 
  group_by(plant_id, unit_id, prime_mover) %>% 
  filter(stack_flue_status == "OP") %>% # only include operating stacks
  mutate(stack_height = as.numeric(stack_height)) %>% # convert stack height to numeric
  slice_max(stack_height) %>% # only include highest stack 
  ungroup() %>% 
  select(plant_id, unit_id, prime_mover, stack_height) %>% 
  distinct()


## Clean up source flags --------

clean_source_flags <- 
  all_units_9 %>% 
  mutate(nox_source = replace(nox_source, is.na(nox_mass), NA_character_), # replacing NA emission masses with NA sources
         so2_source = replace(so2_source, is.na(so2_mass), NA_character_), 
         co2_source = replace(co2_source, is.na(co2_mass), NA_character_), 
         hg_source = replace(hg_source, is.na(hg_mass), NA_character_))


## Change necessary plant names -------
# Check for duplicate plant names and default to EPA names

check_plant_names <- 
  all_units_9 %>% select(plant_id, plant_name, source) %>% 
  group_by(plant_id, plant_name) %>% 
  distinct() %>% ungroup() %>% 
  group_by(plant_id) %>% 
  filter(n() > 1 & !is.na(plant_name), 
         source == "EPA") %>% # default to EPA names
  ungroup()
  
  
## Update FC prime mover CO2 emissions data ------
# Update FC prime mover to null CO2 emissions 

update_fc_data <- 
  all_units_9 %>% select(all_of(temporal_res_cols), plant_id, unit_id, prime_mover, co2_mass, co2_source) %>% 
  filter((prime_mover == "FC") & ((!is.na(co2_mass)) | (!is.na(co2_source)))) %>%  # only update necessary rows 
  mutate(co2_mass = NA_character_, 
         co2_source = NA_character_, 
         co2_mass = as.numeric(co2_mass), 
         co2_source = as.character(co2_source)) %>% 
  select(all_of(temporal_res_cols), plant_id, unit_id, prime_mover, co2_mass, co2_source) 

## Delete specified units -------- 
### Delete units in "Units to remove" table, which is manually updated each year ----------

# See static table units_to_remove that is loaded in "Crosswalk and static tables" section

### Delete retired units  ------- 
# delete units with operating status "RE" based on operating status ("RE") from EIA-860 Boiler Info & Design Parameters 
# check if the unit retires before the current data year

delete_retired_units <- 
  eia_860$boiler_info_design_parameters %>% 
  left_join(all_units_9 %>% select(plant_id, unit_id, operating_status), 
            by = c("plant_id", "boiler_id" = "unit_id")) %>% 
  filter(boiler_status == "RE" & 
           (as.numeric(retirement_year) < as.numeric(params$eGRID_year) | is.na(retirement_year)) &
           (operating_status == "RE" | is.na(operating_status))) %>% 
  select(plant_id, 
         unit_id = "boiler_id", 
         boiler_status, retirement_year)


### Delete noted EIA units ------ 
### Note: check for updates or changes each data year ###

eia_units_to_delete <- 
  manual_corrections %>% # check if manual_corrections has any units to delete 
  filter(column_to_update == "delete") %>% 
  select(plant_id) %>% distinct()


## Update status ------
# Update operating status via EIA-860 Boiler Info and Design Parameters for boilers and EIA-860 Generator file for EIA generators

update_status_generators <- # operating status for generators updated via EIA-860 
  all_units_9 %>% select(plant_id, unit_id, operating_status, source) %>% 
  filter(source == "860_generators", is.na(operating_status)) %>% # only update status for those that are NA
  rows_patch(eia_860$combined %>% select(plant_id, "operating_status" = status, "unit_id" = generator_id), 
             by = c("plant_id", "unit_id"), unmatched = "ignore") %>% 
  mutate(operating_status = toupper(operating_status)) %>% 
  filter(!is.na(operating_status)) %>% distinct() %>% select(-source)
  
  
update_status_boilers <- # operating status for boilers updated via EIA-860 Boiler Info and Design Parameters
  all_units_9 %>% select(plant_id, unit_id, operating_status, source) %>% 
  filter(source == "923_boilers", is.na(operating_status)) %>% # only update status for those that are NA
  rows_patch(eia_860$boiler_info_design_parameters %>% select(plant_id, "unit_id" = boiler_id, "operating_status" = boiler_status), 
             by = c("plant_id", "unit_id"), unmatched = "ignore") %>% 
  mutate(operating_status = toupper(operating_status)) %>% 
  filter(!is.na(operating_status)) %>% distinct() %>% select(-source)


## Create and edit EPA flag ----- 

# ID EPA units 
epa_units <- epa_6 %>% pull(id)
epa_units_no_pm <- epa_6 %>% mutate(id = paste0(plant_id, "_", unit_id)) %>% pull(id) # PR crosswalk does not have PM data, just match on plant and unit ID

# update PR EPA flag from crosswalk
update_pr_epa_flag <- 
  xwalk_pr_oris %>% 
  select("plant_id" = "eia_plant_id", 
         "unit_id" = "eia_unit_id", 
         "plant_name" = "eia_plant_name") %>% 
  mutate(id = paste0(plant_id, "_", unit_id), 
         capd_flag = if_else(id %in% epa_units_no_pm, "Yes", NA_character_)) %>% 
  filter(capd_flag == "Yes")

# create CAPD flag 
all_units_10 <- 
  all_units_9 %>%  
  mutate(capd_flag = if_else(paste0(plant_id, "_", unit_id, "_", prime_mover) %in% epa_units, "Yes", NA_character_)) %>% 
  rows_update(update_pr_epa_flag, by = c("plant_id", "unit_id"))


## Implement changes in main unit file ------

# plant ID and plant name manual corrections 
plant_id_corrections <- 
  manual_corrections %>% filter(column_to_update == "plant_id") %>% 
  select(plant_id, plant_id_update = update)

plant_name_corrections <- 
  manual_corrections %>% filter(column_to_update == "plant_name") %>% 
  select(plant_id, plant_name_update = update)
  
all_units_11 <- 
  all_units_10 %>% # update to most recent unit file data frame
  left_join(stack_info, by = c("plant_id", "unit_id", "prime_mover")) %>% 
  left_join(plant_id_corrections, by = c("plant_id")) %>% 
  mutate(plant_id = if_else(!is.na(plant_id_update), plant_id_update, plant_id)) %>% 
  left_join(plant_name_corrections, by = c("plant_id")) %>% 
  mutate(plant_name = if_else(!is.na(plant_name_update), plant_name_update, plant_name)) %>% 
  rows_delete(units_to_remove, 
                by = c("plant_id", "unit_id"), unmatched = "ignore") %>% 
  rows_delete(delete_retired_units, 
                by= c("plant_id", "unit_id"), unmatched = "ignore") %>%
  rows_delete(eia_units_to_delete, 
                by = c("plant_id"), unmatched = "ignore") %>% 
  rows_update(update_fc_data, 
                by = c(temporal_res_cols, "plant_id", "unit_id"), unmatched = "ignore") %>% 
  rows_update(check_plant_names,   
                by = c("plant_id"), unmatched = "ignore") %>% 
  rows_patch(update_status_generators, 
                by = c("plant_id", "unit_id"), unmatched = "ignore") %>% 
  rows_patch(update_status_boilers, 
                by = c("plant_id", "unit_id"), unmatched = "ignore") %>% 
  mutate(across(c(starts_with("heat_input"), -contains("source")), ~ round(.x, 3)), 
         across(contains("_mass"), ~ round(.x, 3))) 

# Format unit file --------------

# creating named vector of final variable order and variable name included in unit file
# load names from name_matches.R
final_vars_monthly <- unit_nonmetric_monthly

units_formatted_monthly <-
  all_units_11 %>%
  arrange(plant_state, plant_name) %>% 
  mutate(sequnt = row_number(), 
         year = params$eGRID_year) %>% 
  select(as_tibble(final_vars_monthly)$value) %>% # keeping columns with tidy names for QA steps
  drop_na(plant_id, unit_id)

# Export monthly unit file -------------
if(bio_units_to_add_flag) {
  save_output_data(units_formatted_monthly, "data/1_production_model/outputs", glue::glue("unit_file_monthly.RDS"))
} else { 
  save_output_data(units_formatted_monthly, "data/1_production_model/outputs", glue::glue("unit_file_no_bio_added_monthly.RDS"))}

# Aggregate the data to annual level and export if running annual version --------------------

if(params$temporal_res == "annual") { 
  ozone_months <- c(5:9)
  
  cols_to_sum <- 
    c("operating_hours",
      "heat_input", 
      "nox_mass", 
      "so2_mass", 
      "co2_mass", 
      "hg_mass", 
      "heat_input_source", 
      "nox_source", 
      "so2_source", 
      "co2_source", 
      "hg_source")
  
  all_units_annual <- 
    all_units_11 %>% 
    select(-unit_type, -reporting_frequency, -contains("update"), -hg_controls, -energy_source_1, -id, -source, -nameplate_capacity) %>% # remove unnecessary columns
    group_by(pick(-c(all_of(cols_to_sum), month))) %>% 
    summarize(operating_hours = if_else(all(is.na(operating_hours)), NA_real_, sum(operating_hours, na.rm = TRUE)), 
              heat_input_oz = if_else(all(is.na(heat_input[month %in% ozone_months])), NA_real_, 
                                      sum(heat_input[month %in% ozone_months], na.rm = TRUE)),
              heat_input = if_else(all(is.na(heat_input)), NA_real_, sum(heat_input, na.rm = TRUE)), 
              nox_oz_mass = if_else(all(is.na(nox_mass[month %in% ozone_months])), NA_real_, 
                                    sum(nox_mass[month %in% ozone_months], na.rm = TRUE)),
              nox_mass = if_else(all(is.na(nox_mass)), NA_real_, sum(nox_mass, na.rm = TRUE)), 
              so2_mass = if_else(all(is.na(so2_mass)), NA_real_, sum(so2_mass, na.rm = TRUE)), 
              co2_mass = if_else(all(is.na(co2_mass)), NA_real_, sum(co2_mass, na.rm = TRUE)), 
              hg_mass = if_else(all(is.na(hg_mass)), NA_real_, sum(hg_mass, na.rm = TRUE)), 
              heat_input_oz_source = paste_concat(heat_input_source[month %in% ozone_months]), 
              heat_input_source = paste_concat(heat_input_source), 
              nox_oz_source = paste_concat(nox_source[month %in% ozone_months]),
              nox_source = paste_concat(nox_source), 
              so2_source = paste_concat(so2_source), 
              co2_source = paste_concat(co2_source), 
              hg_source = paste_concat(hg_source)) %>% 
    ungroup() %>% 
    mutate(nox_oz_mass = case_when(nox_oz_mass > nox_mass ~ nox_mass, # check for nox_oz_mass greater than nox_mass
                                   TRUE ~ nox_oz_mass)) 
  
  # creating named vector of final variable order and variable name included in unit file
  # load names from name_matches.R
  final_vars_annual <- unit_nonmetric_annual
  
  units_formatted_annual <-
    all_units_annual %>%
    arrange(plant_state, plant_name) %>% 
    mutate(sequnt = row_number(), 
           year = params$eGRID_year) %>% 
    select(as_tibble(final_vars_annual)$value) %>% # keeping columns with tidy names for QA steps
    drop_na(plant_id, unit_id)
  
  # Export annual unit file -------------
  if(bio_units_to_add_flag) {
    save_output_data(units_formatted_annual, "data/1_production_model/outputs", glue::glue("unit_file_annual.RDS"))
  } else { 
    save_output_data(units_formatted_annual, "data/1_production_model/outputs", glue::glue("unit_file_no_bio_added_annual.RDS"))}
}

