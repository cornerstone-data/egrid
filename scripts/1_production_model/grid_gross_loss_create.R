## -------------------------------
##
## Grid gross loss create
##
## Purpose:
##
## This file creates the grid gross loss (GGL) table for eGRID from Open Grid
## Emissions' (OGE) grid gross loss results, so that eGRID and OGE publish the same GGL.
## OGE calculates GGL for each interconnection and the U.S. from EIA-861 losses
## (reported, plus estimated losses of short-form utilities), EIA-923 net generation
## and direct use, international trade from EIA's Electric Power Monthly, and EIA-930
## flows between interconnections. See OGE's `grid_gross_loss.py` and
## singularity-energy/open-grid-emissions#498.
##
## Input: data/1_production_model/static_tables/oge_ggl/grid_gross_loss_{year}.csv,
## a copy of OGE's results/{year}/grid_gross_loss/grid_gross_loss.csv, committed to this
## repository so the run does not need OGE. OGE publishes the file with each year's
## results (https://github.com/singularity-energy/open-grid-emissions). Add the file for
## each new eGRID year, and record the OGE version it came from in FORK.md.
### Note: check for updates or changes each data year ###
##
## OGE's 11 interconnections are summed to eGRID's regions (Alaska and Hawaii each
## cover several of OGE's grids), and the columns are filled as OGE's eGRID-format
## workbook fills them:
##   ESTLOSS  = losses (reported plus short-form estimated losses)
##   TOTDISP  = net generation + international imports + interregional imports
##   DIRCTUSE = self-supplied direct use + customer-sited sales
##   GGRSLOSS = ESTLOSS / (TOTDISP - DIRCTUSE)
## The U.S. row is OGE's U.S. row. Flows between interconnections net out nationally,
## so its TOTDISP has no interregional imports and is less than the sum of the regions'.
##
## For data or manual changes that need to be checked every year, they are denoted with this note:
## ### Note: check for updates or changes each data year ###
##
## Authors:
##      Madeline Zhang, Abt Global
##      Cornerstone (OGE source, 2025)
##
## -------------------------------

# Load libraries ------

library(dplyr)
library(readr)

# Load necessary functions -----------------------

source("scripts/functions/function_check_params.R")
source("scripts/functions/function_save_output_data.R")


# Create and check parameters
if (!exists("params")) {
  params <- check_params()
} else {
  print("eGRID year and version parameters are already defined.")
}

# Locate OGE's grid gross loss results -----

ggl_file <- glue::glue("data/1_production_model/static_tables/oge_ggl/grid_gross_loss_{params$eGRID_year}.csv")

if (!file.exists(ggl_file)) {
  stop(glue::glue("OGE grid gross loss results for {params$eGRID_year} are not in {ggl_file}. ",
                  "Add OGE's results/{params$eGRID_year}/grid_gross_loss/grid_gross_loss.csv there."))
}

# Load OGE results -----

oge_ggl <- read_csv(ggl_file, show_col_types = FALSE)

# OGE regions and the eGRID regions they are summed into
### Note: check for updates or changes each data year ###
oge_region_to_egrid <- c(
  "eastern"                       = "Eastern",
  "western"                       = "Western",
  "ercot"                         = "ERCOT",
  "alaska_railbelt"               = "Alaska",
  "southeast_alaska_power_agency" = "Alaska",
  "alaska_juneau"                 = "Alaska",
  "alaska_isolated"               = "Alaska",
  "oahu"                          = "Hawaii",
  "maui"                          = "Hawaii",
  "hawaii_island"                 = "Hawaii",
  "kauai"                         = "Hawaii",
  "united_states"                 = "U.S."
)

# records OGE couldn't place in an interconnection are only in its U.S. row
oge_ggl <- oge_ggl %>% filter(!is.na(region))

unmapped <- setdiff(oge_ggl$region, names(oge_region_to_egrid))
if (length(unmapped) > 0) {
  stop(glue::glue("OGE grid gross loss regions have no eGRID region: {paste(unmapped, collapse = ', ')}. ",
                  "Add them to oge_region_to_egrid."))
}

# Sum OGE regions to eGRID regions and calculate GGL -----

ggl_interconnect <-
  oge_ggl %>%
  mutate(interconnect = unname(oge_region_to_egrid[region])) %>%
  group_by(interconnect) %>%
  summarise(est_losses_sum      = sum(losses_mwh),
            tot_disp_sub_ex_sum = sum(net_generation_mwh +
                                        international_imports_mwh +
                                        interregional_imports_mwh),
            direct_use_sum      = sum(self_supplied_direct_use_mwh +
                                        customer_sited_sales_mwh)) %>%
  mutate(ggl = est_losses_sum / (tot_disp_sub_ex_sum - direct_use_sum),
         ggl = round(ggl, 3),
         across(c(est_losses_sum, tot_disp_sub_ex_sum, direct_use_sum), round)) %>%
  # interconnections in alphabetical order, then the U.S.
  arrange(interconnect == "U.S.", interconnect)

# Add year to dataframe ------------
ggl_interconnect <- cbind(year = params$eGRID_year, ggl_interconnect)

# Export GGL file --------------
save_output_data(ggl_interconnect, "data/1_production_model/outputs", "grid_gross_loss.RDS")
