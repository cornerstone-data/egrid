## -------------------------------
##
## Data clean EIA
## 
## Purpose: 
## 
## This file cleans the EIA datasets for eGRID: EIA-860, EIA-861, and EIA-923 
## 
## Authors:  
##      Sean Bock, Abt Global
##      Teagan Goforth, Abt Global
##
## -------------------------------

# Load libraries ---------

library(dplyr)
library(readr)
library(tidyr)
library(purrr)
library(readxl)
library(stringr)

# Load necessary functions -----------------------

source("scripts/functions/function_check_params.R")
source("scripts/functions/function_save_output_data.R")

# Create and check parameters 
if (!exists("params")) {
  params <- check_params()
} else {
  print("eGRID year and version parameters are already defined.")
}

# Load manual corrections ----------

manual_corrections <- 
  read_xlsx("data/1_production_model/static_tables/manual_corrections.xlsx", 
            sheet = "eia_clean", 
            col_types = c("numeric", "text", "text", "text")) %>% 
  filter(year >= as.numeric(params$eGRID_year))

# EIA-923 plant/prime movers whose generation is also reported under another plant ID
### Note: check for updates or changes each data year ###
generation_to_remove <-
  read_csv("data/1_production_model/static_tables/eia_923_generation_to_remove.csv",
           col_types = "cccc") %>%
  filter(year == params$eGRID_year)

# EIA-860 proposed generators that are operating according to other EIA data
### Note: check for updates or changes each data year ###
proposed_generators_to_add <-
  read_csv("data/1_production_model/static_tables/eia_860_proposed_generators_to_add.csv",
           col_types = "cccc") %>%
  filter(year == params$eGRID_year)

# Create month mapping from month name to number -----------------
month_name_map <- # creating map to recode numeric monthly names to values
  c(1:12) %>% 
  purrr::set_names(tolower(month.name))

# List file in EIA raw data folders ------------

# file names are not always consistent from the EIA website
# for example, some may have a "_Revision" addition if the data has been revised by EIA after initial release
# to address this issue, we list file names that are extracted from the EIA website and identify file names based on consistent strings across years

eia_923_files <- list.files(glue::glue("data/1_production_model/raw_data/923/{params$eGRID_year}"))
eia_860_files <- list.files(glue::glue("data/1_production_model/raw_data/860/{params$eGRID_year}"))
eia_861_files <- list.files(glue::glue("data/1_production_model/raw_data/861/{params$eGRID_year}"))


# EIA-923 ------------

## 923 Schedules_2_3_4_5_M_12 --------

sheets_923_1 <- c("Page 1 Generation and Fuel Data", # defining list of sheets to iterate over and extract from excel file
                  "Page 1 Puerto Rico",
                  "Page 3 Boiler Fuel Data",
                  "Page 4 Generator Data")

file_name_schedule_2_3_4_5_m_12 <- grep("2_3_4_5_M_12", eia_923_files, value = TRUE)

sched_2_3_4_5_m_12_dfs <- 
  purrr::map2(sheets_923_1, # .x, defining sheets to iterate over
              c(5,6,5,5),   # .y, adding second argument to define the number of rows to skip (differs between files)
             ~ read_excel(paste0(glue::glue("data/1_production_model/raw_data/923/{params$eGRID_year}/"), file_name_schedule_2_3_4_5_m_12), 
                          sheet = .x,
                          skip = .y,
                          na = ".", # converting "." to NAs
                          guess_max = 4000)) %>% # expanding length of rows for R to check to guess data type
  purrr::map(., ~ .x %>% 
               rename_with(tolower) %>% 
               janitor::clean_names()) %>% # this lower cases and converts to snake_case
  purrr::map(., ~ .x %>% 
               pivot_longer(cols = contains(tolower(month.name)),
                            names_to = c(".value", "month"),
                            names_pattern = "^(.*)_(.*)$")) %>% 
  purrr::map(., ~ .x %>% 
               mutate(month = as.numeric(recode(month, !!!month_name_map)))) %>% 
  setNames(., janitor::make_clean_names(str_replace_all(sheets_923_1, "Page \\d+ ", ""))) %>% # This assigns cleaned sheets names name values for list of dataframes. Storing df names without Page #s
  purrr::map_at("puerto_rico", # modifying puerto_rico tab only
                ~ .x %>% 
                  rename("reserved" = "reserved_10", # fixing issue of two "Reserved" columns. Need to figure out better way in case they're not 10 and 17
                         "balancing_authority_code" = "reserved_17")) %>% 
  purrr::map(., ~ .x %>% 
               relocate(month) %>% 
               relocate(year))

### Adding Puerto Rico data to EIA-923 Generation and Fuel --------

gen_fuel_combined <-
  bind_rows(sched_2_3_4_5_m_12_dfs$generation_and_fuel_data,
            sched_2_3_4_5_m_12_dfs$puerto_rico)


## EIA923_Schedule_8_Annual_Environmental_Information ------

file_name_schedule_8 <- grep("Schedule_8", eia_923_files, value = TRUE)

air_emissions_control_info <- 
 read_excel(paste0(glue::glue("data/1_production_model/raw_data/923/{params$eGRID_year}/"), file_name_schedule_8), 
                           sheet = "8C Air Emissions Control Info",
                           skip = 4,
                           na = ".",
                           guess_max = 4000) %>%
  rename_with(tolower) %>%
  janitor::clean_names() 


## Combining 923 files ------------

rename_cols_923 <- c("prime_mover" = "reported_prime_mover", # creating character vector to rename selected columns in 923 files
                     "fuel_type" = "reported_fuel_type_code")

dfs_923 <- c(sched_2_3_4_5_m_12_dfs,
             "air_emissions_control_info" = list(air_emissions_control_info),
             "generation_and_fuel_combined" = list(gen_fuel_combined)) %>% 
             purrr:::map(., ~ .x %>%  # standardizing column types across all dfs
                rename(any_of(rename_cols_923)) %>% # standardizing col names to match other files
                mutate(across(ends_with("id"), ~ as.character(.x)),
                       across(contains(c("capacity", "generation", "netgen")), ~ as.numeric(.x)),
                       across(starts_with(c("year")), ~ as.character(.x))) %>%
                filter(!if_all(everything(), is.na))) %>%
             purrr::map_at(c("generation_and_fuel_data", "generation_and_fuel_combined"), # removing generation also reported under another plant ID
                ~ .x %>%
                  anti_join(generation_to_remove, by = c("plant_id", "prime_mover")))


## Saving 923 Files --------

save_output_data(dfs_923, "data/1_production_model/clean_data/eia", "eia_923_clean.RDS")

# printing confirmation message
print(glue::glue("File eia_923_clean.RDS, containing dataframes {glue::glue_collapse(names(dfs_923), sep = ', ', last = ', and ')}, written to folder data/clean_data/eia/{params$eGRID_year}."))


# EIA-860 ----------------

## 860 3_1_Generator -------

generator_sheets <- c("Operable",
                      "Proposed",
                      "Retired and Canceled")

file_name_generator <- grep("Generator_Y", eia_860_files, value = TRUE)

generator_dfs <- 
  purrr::map(generator_sheets, 
             ~ read_excel(paste0(glue::glue("data/1_production_model/raw_data/860/{params$eGRID_year}/"), file_name_generator),
                          sheet = .x,
                          skip = 1,
                          na = c(".", "X"),
                          guess_max = 4000)) %>%
  purrr::map(., ~ .x %>% 
               rename_with(tolower) %>% # lowercasing before applying clean_names() to avoid splitting on capital letters
               janitor::clean_names()) %>%
  setNames(., janitor::make_clean_names(generator_sheets)) 

### Modifying 860 generator files ---------

epa_clean <- readr::read_rds(glue::glue("data/1_production_model/clean_data/epa/{params$eGRID_year}/epa_clean.RDS")) # need EPA plants to filter 860 proposed file

# Generators that EIA-860 lists as proposed but that generated during the eGRID year, such as test generation:
# status TS (construction complete, not yet in commercial operation) or V (under construction, more than 50% complete),
# with EIA-923 generation for their plant and prime mover.
# Only where the plant has no other generator with that prime mover, since the generation would otherwise belong to existing generators.
pm_with_generation <-
  dfs_923$generation_and_fuel_combined %>%
  filter(!is.na(netgen), netgen != 0) %>%
  mutate(id_pm = paste0(plant_id, "_", prime_mover)) %>%
  pull(id_pm) %>%
  unique()

pm_in_860 <-
  bind_rows(generator_dfs$operable %>%
              mutate(across(everything(), as.character)),
            generator_dfs$retired_and_canceled %>%
              mutate(across(everything(), as.character)) %>%
              filter(retirement_year == params$eGRID_year)) %>%
  mutate(id_pm = paste0(plant_code, "_", prime_mover)) %>%
  pull(id_pm) %>%
  unique()

proposed_with_generation <-
  generator_dfs$proposed %>%
  mutate(id_pm = paste0(plant_code, "_", prime_mover)) %>%
  filter(status %in% c("TS", "V"),
         id_pm %in% pm_with_generation,
         !id_pm %in% pm_in_860)

print(glue::glue("{nrow(proposed_with_generation)} proposed generators (status TS or V) at {n_distinct(proposed_with_generation$plant_code)} plants have EIA-923 generation and are added to the EIA-860 combined file."))

proposed_ids_to_add <-
  c(paste0(proposed_with_generation$plant_code, "_", proposed_with_generation$generator_id),
    paste0(proposed_generators_to_add$plant_id, "_", proposed_generators_to_add$generator_id))

# flag static table entries that no longer match a proposed generator, for example once EIA-860 lists them as operable
unmatched_proposed <- setdiff(proposed_ids_to_add, paste0(generator_dfs$proposed$plant_code, "_", generator_dfs$proposed$generator_id))
if (length(unmatched_proposed) > 0) {
  warning(glue::glue("Not found among EIA-860 proposed generators: {paste(unmatched_proposed, collapse = ', ')}. Check eia_860_proposed_generators_to_add.csv."))
}

generator_dfs_mod <-
  generator_dfs %>% 
  purrr::map_at("proposed", # only keeping proposed plants in EPA and removing if already in operable, or proposed generators with generation
                ~ .x %>%
                  filter((plant_code %in% epa_clean$plant_id &
                            !plant_code %in% generator_dfs$operable$plant_code &
                            plant_code %in% manual_corrections$plant_id) |
                           paste0(plant_code, "_", generator_id) %in% proposed_ids_to_add)) %>% 
  purrr::map_at("retired_and_canceled", # retaining only plants retired in eGRID year
                ~ .x %>% 
                  filter(retirement_year == {params$eGRID_year}))


## 860 6_1_EnviroAssoc files ----
enviro_assoc_sheets <- c("Boiler Generator",
                         "Boiler NOx",
                         "Boiler SO2",
                         "Boiler Mercury",
                         "Boiler Particulate Matter",
                         "Boiler Stack Flue",
                         "Emissions Control Equipment")

file_name_enviro_assoc <- grep("EnviroAssoc_Y", eia_860_files, value = TRUE)

enviro_assoc_dfs <- 
    purrr::map(enviro_assoc_sheets, 
      ~ read_excel(paste0(glue::glue("data/1_production_model/raw_data/860/{params$eGRID_year}/"), file_name_enviro_assoc),
        sheet = .x,
        skip = 1,
        na = ".",
        guess_max = 4000)) %>%
    purrr::map(., ~ .x %>% 
                 rename_with(tolower) %>% 
                 janitor::clean_names()) %>%
    setNames(., janitor::make_clean_names(tolower(enviro_assoc_sheets)))

## 860 6_2_EnviroEquip --------

enviro_equip_sheets <- c("Emission Standards & Strategies",
                        "Boiler Info & Design Parameters",
                        "FGD", 
                        "Stack Flue")

file_name_enviro_equip <- grep("EnviroEquip_Y", eia_860_files, value = TRUE)

enviro_equip_dfs <- 
  purrr::map(enviro_equip_sheets, 
           ~ read_excel(paste0(glue::glue("data/1_production_model/raw_data/860/{params$eGRID_year}/"), file_name_enviro_equip),
                        sheet = .x,
                        skip = 1,
                        na = ".",
                        guess_max = 4000)) %>%
  purrr::map(., ~ .x %>% 
               rename_with(tolower) %>%
               janitor::clean_names()) %>%
  setNames(., janitor::make_clean_names(enviro_equip_sheets))


## 860 2__Plant_ -------

file_name_plant <- grep("Plant_Y", eia_860_files, value = TRUE)

plant_df <- 
  read_excel(paste0(glue::glue("data/1_production_model/raw_data/860/{params$eGRID_year}/"), file_name_plant),
                        sheet = "Plant",
                        skip = 1,
                        na = ".",
                        guess_max = 4000) %>% 
  rename_with(tolower) %>%
  janitor::clean_names()


## Puerto Rico 860m -------------

path_860m_pr <- glue::glue("data/1_production_model/raw_data/860/{params$eGRID_year}/eia_pr_860m.xlsx")

pr_sheets <- c("Operating_PR",
               "Retired_PR")

# EIA did not break Puerto Rico out into its own sheets until the 2018 vintage of
# the December 860m, and the header row moved from row 2 to row 3 in the 2020
# vintage. detecting both rather than assuming the current layout.
pr_sheets_available <- intersect(pr_sheets, readxl::excel_sheets(path_860m_pr))

find_pr_header_skip <- function(path, sheet) {
  head_rows <- suppressMessages(readxl::read_excel(path, sheet = sheet, col_names = FALSE,
                                                   n_max = 5, .name_repair = "minimal"))
  header_row <- which(apply(head_rows, 1,
                            function(r) any(trimws(as.character(r)) == "Entity ID", na.rm = TRUE)))[1]
  if (is.na(header_row)) {
    stop(glue::glue("Could not locate the header row in sheet '{sheet}' of {path}."), call. = FALSE)
  }
  header_row - 1
}

names_860_PR_op <- 
  c("Utility ID" = "Entity ID",
    "Utility Name" = "Entity Name",
    "Plant Code" = "Plant ID",
    "Plant Name" = "Plant Name",
    "Sector Name" = "Sector",
    "State" = "Plant State",
    "Generator ID" = "Generator ID",
    "Unit Code" = "Unit Code",
    "Nameplate Capacity (MW)" = "Nameplate Capacity (MW)",
    "Summer Capacity (MW)" = "Net Summer Capacity (MW)",
    "Winter Capacity (MW)" = "Net Winter Capacity (MW)",
    "Technology" = "Technology",
    "Energy Source 1" = "Energy Source Code",
    "Prime Mover" = "Prime Mover Code",
    "Operating Month" = "Operating Month",
    "Operating Year" = "Operating Year",
    "Planned Retirement Month" = "Planned Retirement Month",
    "Planned Retirement Year" = "Planned Retirement Year",
    "Status" = "Status",
    "Planned Derate Year" = "Planned Derate Year",
    "Planned Derate Month" = "Planned Derate Month",
    "Planned Net Summer Capacity Derate (MW)" = "Planned Derate of Summer Capacity (MW)",
    "Planned Uprate Year" = "Planned Uprate Year",
    "Planned Uprate Month" = "Planned Uprate Month",
    "Planned Net Summer Capacity Uprate (MW)" = "Planned Uprate of Summer Capacity (MW)",
    "County" = "County")

names_860_PR_ret <-
  c("Utility ID" = "Entity ID",
    "Utility Name" = "Entity Name",
    "Plant Code" = "Plant ID",
    "Plant Name" = "Plant Name",
    "Sector Name" = "Sector",
    "State" = "Plant State",
    "Generator ID" = "Generator ID",
    "Unit Code" = "Unit Code",
    "Nameplate Capacity (MW)" = "Nameplate Capacity (MW)",
    "Summer Capacity (MW)" = "Net Summer Capacity (MW)",
    "Winter Capacity (MW)" = "Net Winter Capacity (MW)",
    "Technology" = "Technology",
    "Energy Source 1" = "Energy Source Code",
    "Prime Mover" = "Prime Mover Code",
    "Retirement Month" = "Retirement Month",
    "Retirement Year" = "Retirement Year",
    "Operating Month" = "Operating Month",
    "Operating Year" = "Operating Year",
    "County" = "County",
    "Status" = "Status")


if (length(pr_sheets_available) == 0) {
  warning(glue::glue(
    "No Puerto Rico sheets ({glue::glue_collapse(pr_sheets, sep = ', ', last = ' or ')}) found in ",
    "{path_860m_pr}. EIA did not report Puerto Rico separately in the 860m until the 2018 vintage, ",
    "so eGRID {params$eGRID_year} is being built WITHOUT Puerto Rico."), call. = FALSE)
}

puerto_rico_dfs <-
  purrr::map(pr_sheets_available,
             ~ read_excel(path_860m_pr,
                          sheet = .x,
                          skip = find_pr_header_skip(path_860m_pr, .x),
                          na = c(".", "X"),
                          guess_max = 4000)) %>%
  setNames(., janitor::make_clean_names(pr_sheets_available))


### 860m modifications ------------

puerto_rico_dfs_mod <- puerto_rico_dfs

if ("operating_pr" %in% names(puerto_rico_dfs_mod)) {
  puerto_rico_dfs_mod <-
    puerto_rico_dfs_mod %>%
    purrr::map_at("operating_pr", # modifying operating pr df
                  ~ .x %>%
                    mutate(Status = str_extract(Status, "(?<=\\().*?(?=\\))")) %>% # updating status variable to match other files (extracting abb. inside of parantheses).
                    rename(any_of(names_860_PR_op))) # renaming columns to match other forms based on lookup table
}

if ("retired_pr" %in% names(puerto_rico_dfs_mod)) {
  puerto_rico_dfs_mod <-
    puerto_rico_dfs_mod %>%
    purrr::map_at("retired_pr", # modifying retired pr data
                  ~ .x %>%
                    filter("Retirement Year" == {params$eGRID_year}) %>% # filtering to only plants retired in eGRID year
                    rename(any_of(names_860_PR_ret))) # renaming columns to match other 860 files.
}

puerto_rico_dfs_mod <-
  puerto_rico_dfs_mod %>%
  purrr::map(., ~ .x %>%
               rename_with(tolower) %>%
               janitor::clean_names()) # converting column names in both files to snake_case and lower


## Create 860 combined file -------------

## Combining 860 files ---------

rename_cols_860 <- c("plant_id" = "plant_code",
                     "plant_state" = "state",
                     "nameplate_capacity" = "nameplate_capacity_mw")


dfs_860 <-
  c(generator_dfs_mod,
    enviro_assoc_dfs,
    enviro_equip_dfs,
    "plant" = list(plant_df),
    puerto_rico_dfs_mod) %>% 
  purrr:::map(., ~ .x %>%  # standardizing column types across all dfs
                mutate(across(ends_with(c("id","code")), ~ as.character(.x)),
                       across(contains("capacity"), ~ as.numeric(.x)),
                       across(contains(c("month", "year")), ~ as.character(.x))) %>% 
                rename(any_of(rename_cols_860)) %>% # standardizing col names to match other files
                filter(!if_all(everything(), is.na))) # removing empty rows



### creating 860 combined file -----------

eia_860_combined <- 
  bind_rows(dfs_860$operable,
            dfs_860$proposed, 
            dfs_860$retired_and_canceled,
            dfs_860$operating_pr,
            dfs_860$retired_pr) %>% 
  select(any_of(names(dfs_860$operable)), retirement_year, retirement_month) # keeping only columns in operable file and retirement year and month from retired and canceled (the month is used for plant capacity factors)


dfs_860_final <-
  c(dfs_860,
    "combined" = list(eia_860_combined))

## Saving 860 files ----------

save_output_data(dfs_860_final, "data/1_production_model/clean_data/eia", "eia_860_clean.RDS")

# printing confirmation message
print(glue::glue("File eia_860_clean.RDS, containing dataframes {glue::glue_collapse(names(dfs_860_final), sep = ', ', last = ', and ')}, written to folder data/clean_data/eia/{params$eGRID_year}."))


# EIA-861 -------------

rename_cols_861 <- # creating list of variable name mappings
  c("year" = "data_year")

file_name_ba <- grep("Balancing_Authority", eia_861_files, value = TRUE)
file_name_sales_ult_cust <- grep("Sales_Ult_Cust", eia_861_files, value = TRUE)[1]
file_name_utility <- grep("Utility_Data", eia_861_files, value = TRUE)

# if the data is from Early Release, skip an additional row to prevent column naming errors
if (any(grepl("Early_Release", c(file_name_ba, file_name_sales_ult_cust, file_name_utility)))) {
  er_skip_row <- 1
} else {
  er_skip_row <- 0
}

## 861 Balancing authority  ----------

balancing_authority <-  
  read_excel(paste0(glue::glue("data/1_production_model/raw_data/861/{params$eGRID_year}/"), file_name_ba), 
             sheet = "Balancing Authority",
             guess_max = 4000,
             skip = 0 + er_skip_row,
             na = "."
             ) %>% 
  rename_with(tolower) %>%
  janitor::clean_names() 

## 861 Sales Ult Cust --------

sales_ult_cust <-
  read_excel(paste0(glue::glue("data/1_production_model/raw_data/861/{params$eGRID_year}/"), file_name_sales_ult_cust),
             sheet = "States",
             skip = 2 + er_skip_row,
             guess_max = 4000,
             na = "."
             ) %>% 
  rename_with(tolower) %>%
  janitor::clean_names() %>% 
  select(1:ba_code) %>% # removing all columns after ba_code
  rename("data_type" = contains("data_type")) # renaming long col name that contains "data_type" to just "data_type"


  
## 861 Utility Data ---------

utility_data <-
  read_excel(glue::glue("data/1_production_model/raw_data/861/{params$eGRID_year}/{file_name_utility}"),
             sheet = "States",
             skip = 1 + er_skip_row,
             guess_max = 4000,
             na = "."
  ) %>% 
  rename_with(tolower) %>%
  janitor::clean_names() %>% 
  mutate(across(caiso:other, ~ if_else(is.na(.x), 0, 1)), # creating count of ISORTO territories
         isorto_total = rowSums(pick(caiso:other)),
         isorto_count = case_when(
           isorto_total == 0 ~ "0",
           isorto_total == 1 ~ "1",
           isorto_total == 2 ~ "2",
           TRUE ~ NA_character_
         )) %>% 
  select(data_year:nerc_region, isorto_count)  # keeping necessary columns


## Combining 861 data ----------

dfs_861 <-
  c("balancing_authority" = list(balancing_authority),
    "sales_ult_cust" = list(sales_ult_cust),
    "utility_data" = list(utility_data)) %>% 
  purrr::map(., ~ .x %>% rename(any_of(rename_cols_861)))

## Saving 861 Files -----------

save_output_data(dfs_861, "data/1_production_model/clean_data/eia", "eia_861_clean.RDS")

# printing confirmation message
print(glue::glue("File eia_861_clean.RDS, containing dataframes {glue::glue_collapse(names(dfs_861), sep = ', ', last = ', and ')}, written to folder data/clean_data/eia/{params$eGRID_year}."))

