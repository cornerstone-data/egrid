## -------------------------------
##
## Function for temporal resolution columns
## 
## Purpose: 
## 
## This function creates a dataframe of all temporal_res combinations to avoid NAs in date and time columns
## 
## Authors:  
##      Teagan Goforth, Abt Global
##
## -------------------------------


create_temporal_res_cols <- function(temporal_res) {
  
  #' create_temporal_res_cols
  #' 
  #' Create vector that contains all of the temporal_res columns
  #' needed for groupby 
  #' 
  #' @param temporal_res Temporal resolution of data run, likely will be the same as params$temporal_res
  #' @return Dataframe of all date and time combinations 
  
  # Specify grouping columns based on temporal_res parameter
  temporal_res_cols_all <- 
    list("annual"  = c("year"), 
         "monthly" = c("year", "month"), 
         "daily"   = c("year", "month", "day"), 
         "hourly"  = c("year", "month", "day", "hour"))
  
  # Save column names 
  temporal_res_cols <- unlist(temporal_res_cols_all[temporal_res], use.names = FALSE)
  
  return(temporal_res_cols)
}


cols_to_add <- function(temporal_res) {
  
  #' cols_to_add
  #' 
  #' Create dataframe that contains all date and time combinations. 
  #' 
  #' @param temporal_res Temporal resolution of data run, likely will be the same as params$temporal_res
  #' @return Dataframe of all date and time combinations 
  
  if (temporal_res == "annual") { 
    df <- data.frame(year = params$eGRID_year)}
  if (temporal_res == "monthly") { 
    df <- data.frame(year = params$eGRID_year, 
                 month = c(1:12))}
  if (temporal_res == "daily") {
    if ((as.numeric(params$eGRID_year) %% 4 == 0 & as.numeric(params$eGRID_year) %% 100 != 0) | 
        (as.numeric(params$eGRID_year) %% 400 == 0)) { 
      feb_days <- 29
    } else {feb_days <- 28}
    df <- as.data.frame(cbind(year = params$eGRID_year, 
                          month = c(rep(1, each = 31), 
                                    rep(2, each = feb_days), 
                                    rep(3, each = 31), 
                                    rep(4, each = 30), 
                                    rep(5, each = 31), 
                                    rep(6, each = 30), 
                                    rep(7, each = 31), 
                                    rep(8, each = 31), 
                                    rep(9, each = 30), 
                                    rep(10, each = 31), 
                                    rep(11, each = 30), 
                                    rep(12, each = 31)), 
                          day = c(1:31, 1:feb_days, 1:31, 1:30, 1:31, 1:30, 1:31, 1:31, 1:30, 1:31, 1:30, 1:31)))}
  if (temporal_res == "hourly") { 
    if ((as.numeric(params$eGRID_year) %% 4 == 0 & as.numeric(params$eGRID_year) %% 100 != 0) | 
        (as.numeric(params$eGRID_year) %% 400 == 0)) { 
      feb_days <- 29
      days <- 366
    } else {feb_days <- 28
    days <- 365}
    df <- as.data.frame(cbind(year = params$eGRID_year, 
                          month = c(rep(1, each = 31), 
                                    rep(2, each = feb_days), 
                                    rep(3, each = 31), 
                                    rep(4, each = 30), 
                                    rep(5, each = 31), 
                                    rep(6, each = 30), 
                                    rep(7, each = 31), 
                                    rep(8, each = 31), 
                                    rep(9, each = 30), 
                                    rep(10, each = 31), 
                                    rep(11, each = 30), 
                                    rep(12, each = 31)), 
                          day = c(1:31, 1:feb_days, 1:31, 1:30, 1:31, 1:30, 1:31, 1:31, 1:30, 1:31, 1:30, 1:31),
                          hour = rep(1:24, each = days)))}
  return(df)
}


capfac_hours <- function(temporal_res, eGRID_year) {
  
  #' capfac_hours
  #' 
  #' Create dataframe that contains the amount of hours total necessary 
  #' to calculate capacity factor or "capfac"
  #' 
  #' @param temporal_res Temporal resolution of data run, likely will be the same as params$temporal_res
  #' @param eGRID_year Year of data being used/calculated, likely will be the same as params$eGRID_year
  #' @return Dataframe of all date and time combinations 
  
  is_leap_year <- (as.numeric(eGRID_year) %% 4 == 0 & as.numeric(eGRID_year) %% 100 != 0) |
    (as.numeric(eGRID_year) %% 400 == 0)

  # create dataframe of number of hours in each year or month
  # leap years have 8,784 hours, as in OGE (eGRID previously always used 8,760; issue #31)
  if (temporal_res == "annual") {
    hours <- data.frame(year = eGRID_year,
                        hours = if (is_leap_year) 8784 else 8760)}
  if (temporal_res == "monthly") {
    hours <-
      data.frame(year = eGRID_year,
                 month = c(1:12),
                 hours = c(744, 672, 744, 720, 744, 720, 744, 744, 720, 744, 720, 744))
    if (is_leap_year) {
      hours <- hours %>% mutate(hours = case_when(month == 2 ~ 696,
                                                  TRUE ~ hours))}} # if it is a leap year, assign hours of 29 days to february

  return(hours)
}


calculate_plant_capfac <- function(generation, storage_generation, operating_capacity_mwh,
                                   full_capacity_mwh, storage_only) {

  #' calculate_plant_capfac
  #'
  #' Plant capacity factor, as in OGE (singularity-energy/open-grid-emissions#490; issue #31):
  #' net generation other than energy storage, divided by the generation at nameplate capacity
  #' in the months when the plant's generators other than storage were operating or generating.
  #'
  #' @param generation Plant net generation (MWh)
  #' @param storage_generation Net generation of the plant's storage generators (MWh), left out
  #' @param operating_capacity_mwh Nameplate capacity times hours in the months each non-storage
  #'   generator was operating or generating (MWh), from generator_file_create.R
  #' @param full_capacity_mwh Plant nameplate capacity times all hours in the period (MWh), used
  #'   where operating_capacity_mwh is blank or zero (e.g. plants without generator data)
  #' @param storage_only TRUE for plants whose generators are all storage, which get no capacity factor
  #' @return Capacity factor: 0 where net generation is negative, blank where there is no capacity
  #'   or the plant only has storage

  capacity_mwh <- if_else(!is.na(operating_capacity_mwh) & operating_capacity_mwh > 0,
                          operating_capacity_mwh,
                          full_capacity_mwh)
  capacity_mwh <- if_else(capacity_mwh > 0, capacity_mwh, NA_real_)
  capfac <- (generation - coalesce(storage_generation, 0)) / capacity_mwh
  capfac <- if_else(capfac < 0, 0, capfac) # some generation values may be negative, set to 0 if so
  if_else(storage_only %in% TRUE, NA_real_, capfac)
}
