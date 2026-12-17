#' Map physical activity values to NHANES population quantiles
#'
#' `map_nhanes_pa_quantiles()` adds a population-level quantile column and the
#' NHANES age category used for each row to a
#' participant-level data frame. Quantiles are evaluated from NHANES
#' accelerometer cumulative distribution functions stratified by age category,
#' sex/gender, measure, and optionally survey wave.
#' Accepted measure names and their CDF summaries are listed by
#' [nhanes_pa_measure_map()]. Unmapped names return missing quantiles and are
#' listed in a warning.
#'
#' @param data A data frame with one row per participant-measure observation.
#' @param age,sex,measure,value Column names in `data` containing age in years,
#'   sex/gender, physical activity measure, and observed value. Set `age = NULL`
#'   to use the age-overall CDFs. Set `sex = NULL` to use the sex/gender-overall
#'   CDFs. Setting both to `NULL` uses the overall CDF across both dimensions.
#' @param id Optional participant identifier column name. The column is checked
#'   when supplied, but otherwise left unchanged.
#' @param wave Optional NHANES wave column name or scalar value. Supported values
#'   are `7`, `8`, `"2011-2012"`, and `"2013-2014"`. If `NULL`, the combined
#'   wave CDFs are used.
#' @param age_category Optional column name containing NHANES age categories
#'   such as `"[20,30)"` or `"Overall"`. When supplied, it is used instead of
#'   `age`.
#' @param quantile_col Name of the output quantile column.
#' @param min_wear_minutes,min_valid_days Accelerometer wear-time inclusion
#'   criterion for the NHANES reference population: the minimum minutes of
#'   wear for a valid day (`600`, `960`, `1296`, `1368`, or `1440`) and the
#'   minimum number of valid days (`1`, `3`, or `4`). The defaults
#'   (`1368` minutes, `3` days) use [nhanes_measure_data] and give the same
#'   results as earlier versions of the package. Other values use the matching
#'   criterion in [nhanes_measure_data_wear_criteria], with survey weights
#'   adjusted for that criterion. Choose the criterion that matches the
#'   inclusion rules applied to `data`. See [nhanes_pa_wear_criteria()].
#'
#' @return `data` with an added quantile column and `age_category_pa_map`, the
#'   NHANES age category used to select the CDF. The category is `"Overall"`
#'   when `age = NULL` and is taken directly from `age_category` when supplied.
#' @export
#'
#' @examples
#' example_data <- data.frame(
#'   id = 1:2,
#'   age = c(25, 62),
#'   sex = c("Female", "Male"),
#'   measure = c("mims", "ssl_steps"),
#'   value = c(15000, 7500)
#' )
#'
#' map_nhanes_pa_quantiles(example_data)
#'
#' map_nhanes_pa_quantiles(example_data, sex = NULL)
#'
#' map_nhanes_pa_quantiles(example_data, age = NULL, wave = "2011-2012")
#' map_nhanes_pa_quantiles(example_data, age = NULL, sex = NULL)
#'
#' # NHANES reference built with a 10-hour, 4-day wear criterion
#' map_nhanes_pa_quantiles(example_data, min_wear_minutes = 600,
#'                         min_valid_days = 4)
#'
map_nhanes_pa_quantiles <- function(data,
                                    id = NULL,
                                    age = "age",
                                    sex = "sex",
                                    measure = "measure",
                                    value = "value",
                                    wave = NULL,
                                    age_category = NULL,
                                    quantile_col = "nhanes_quantile",
                                    min_wear_minutes = 1368,
                                    min_valid_days = 3) {
  criterion <- .resolve_wear_criterion(min_wear_minutes, min_valid_days)
  prep <- .nhanes_pa_prepare_strata(
    data = data, id = id, age = age, sex = sex, measure = measure,
    value = value, wave = wave, age_category = age_category
  )
  out <- prep$out
  key <- prep$key
  by_cols <- prep$by_cols

  cdf_table <- .nhanes_pa_cdf_table(
    by_wave = !is.null(wave),
    keys = unique(key[, by_cols, drop = FALSE]),
    criterion = criterion
  )

  matched <- dplyr::left_join(
    key,
    cdf_table,
    by = by_cols
  )
  matched <- matched[order(matched$.row_id), , drop = FALSE]

  out[[quantile_col]] <- mapply(
    .evaluate_cdf,
    matched$cdf,
    matched$value,
    SIMPLIFY = TRUE,
    USE.NAMES = FALSE
  )

  out
}

#' Precompute and cache NHANES PA CDFs
#'
#' Builds every supported CDF combination and stores the result in the internal
#' cache. This covers combined and by-wave CDFs, age-specific and
#' age-overall strata, sex/gender-specific and sex/gender-overall strata, and
#' the overall-overall combination for each supported measure. CDFs are
#' cached separately for each wear-time criterion.
#'
#' @inheritParams map_nhanes_pa_quantiles
#' @return Invisibly returns a list with the cached combined and by-wave tables.
#' @export
precompute_nhanes_pa_cdfs <- function(min_wear_minutes = 1368,
                                      min_valid_days = 3) {
  criterion <- .resolve_wear_criterion(min_wear_minutes, min_valid_days)
  combined <- .nhanes_pa_cdf_table(by_wave = FALSE, criterion = criterion)
  by_wave <- .nhanes_pa_cdf_table(by_wave = TRUE, criterion = criterion)
  invisible(list(combined = combined, by_wave = by_wave))
}

#' Evaluate a single NHANES physical activity quantile
#'
#' @param value Observed physical activity value.
#' @param age Age in years. Set to `NULL` to use the age-overall CDFs. Ignored
#'   when `age_category` is supplied.
#' @param sex Sex/gender. Common values such as `"M"`, `"male"`, `"F"`, and
#'   `"female"` are normalized. Set to `NULL` to use the sex/gender-overall CDFs.
#' @param measure Physical activity measure. See [nhanes_pa_measure_map()]
#'   for every supported name and its CDF summary.
#' @param wave Optional NHANES wave. Supported values are `7`, `8`,
#'   `"2011-2012"`, and `"2013-2014"`.
#' @param age_category Optional NHANES age category such as `"[20,30)"` or
#'   `"Overall"`.
#' @inheritParams map_nhanes_pa_quantiles
#'
#' @return A numeric quantile in `[0, 1]`, or `NA_real_` when no matching CDF is
#'   available.
#' @export
#'
#' @examples
#' nhanes_pa_quantile(
#'   value = 15000,
#'   age = 25,
#'   sex = "Female",
#'   measure = "mims"
#' )
#'
#' nhanes_pa_quantile(
#'   value = 15000,
#'   age = 25,
#'   sex = NULL,
#'   measure = "mims",
#'   wave = "2013-2014"
#' )
#'
#' # Same value against a complete-wear (24 h), 1-day reference
#' nhanes_pa_quantile(
#'   value = 15000,
#'   age = 25,
#'   sex = "Female",
#'   measure = "mims",
#'   min_wear_minutes = 1440,
#'   min_valid_days = 1
#' )
nhanes_pa_quantile <- function(value,
                               age = NULL,
                               sex = NULL,
                               measure,
                               wave = NULL,
                               age_category = NULL,
                               min_wear_minutes = 1368,
                               min_valid_days = 3) {
  data <- data.frame(
    age = if (is.null(age)) "Overall" else age,
    sex = if (is.null(sex)) "Overall" else sex,
    measure = measure,
    value = value,
    stringsAsFactors = FALSE
  )

  if (!is.null(wave)) {
    data$wave <- wave
  }
  if (!is.null(age_category)) {
    data$age_category <- age_category
  }

  result <- map_nhanes_pa_quantiles(
    data = data,
    age = if (is.null(age) && is.null(age_category)) NULL else "age",
    sex = if (is.null(sex)) NULL else "sex",
    measure = "measure",
    value = "value",
    wave = if (is.null(wave)) NULL else "wave",
    age_category = if (is.null(age_category)) NULL else "age_category",
    min_wear_minutes = min_wear_minutes,
    min_valid_days = min_valid_days
  )

  result$nhanes_quantile
}

#' Convert ages to NHANES physical activity CDF age categories
#'
#' Ages are grouped into 10-year bins from `[0,10)` through `[70,80)`. Ages
#' greater than or equal to 80 are assigned to the oldest available CDF
#' category, `"[80,85)"`. Ages greater than 85 also map to `"[80,85)"`, with a
#' warning by default.
#'
#' @param age Numeric age in years.
#' @param warn Logical. If `TRUE`, warn when non-missing ages greater than 85
#'   are mapped into the `"[80,85)"` category.
#'
#' @return A character vector of NHANES age category labels.
#' @export
#'
#' @examples
#' nhanes_pa_age_category(c(8, 25, 84, 90))
nhanes_pa_age_category <- function(age, warn = TRUE) {
  age <- suppressWarnings(as.numeric(age))
  if (isTRUE(warn)) {
    .warn_ages_over_85(age)
  }
  labels <- c(
    "[0,10)", "[10,20)", "[20,30)", "[30,40)", "[40,50)",
    "[50,60)", "[60,70)", "[70,80)", "[80,85)"
  )
  out <- rep(NA_character_, length(age))
  ok <- !is.na(age) & age >= 0
  out[ok] <- labels[pmin(floor(age[ok] / 10) + 1, length(labels))]
  out
}

.warn_ages_over_85 <- function(age, id = NULL) {
  age <- suppressWarnings(as.numeric(age))
  over_85 <- which(!is.na(age) & age > 85)
  if (length(over_85) == 0) {
    return(invisible(NULL))
  }

  participant <- if (is.null(id)) {
    paste0("row ", over_85)
  } else {
    paste0("participant ", id[over_85])
  }

  warning(
    paste(
      paste(participant, "has age", age[over_85], "> 85"),
      collapse = "; "
    ),
    ". Mapping to age category [80,85).",
    call. = FALSE
  )
  invisible(NULL)
}


# Validate the columns of `data` and build one stratum key per row: the
# standardized measure, NHANES age category, sex/gender, and (optionally) wave.
# Shared by map_nhanes_pa_quantiles() and map_nhanes_pa_zscores().
.nhanes_pa_prepare_strata <- function(data, id, age, sex, measure, value,
                                      wave, age_category) {
  if (!is.data.frame(data)) {
    stop("`data` must be a data frame.", call. = FALSE)
  }

  required <- c(measure, value)
  if (!is.null(id)) {
    required <- c(required, id)
  }
  if (is.null(age_category) && !is.null(age)) {
    required <- c(required, age)
  } else if (!is.null(age_category)) {
    required <- c(required, age_category)
  }
  if (!is.null(sex)) {
    required <- c(required, sex)
  }
  if (!is.null(wave) && length(wave) == 1 && is.character(wave) && wave %in% names(data)) {
    required <- c(required, wave)
  }
  missing_cols <- setdiff(unique(required), names(data))
  if (length(missing_cols) > 0) {
    stop(
      "Missing required column(s): ",
      paste(missing_cols, collapse = ", "),
      call. = FALSE
    )
  }

  out <- data
  .warn_unmapped_measures(data[[measure]])
  if (is.null(age_category) && !is.null(age)) {
    .warn_ages_over_85(
      data[[age]],
      id = if (is.null(id)) NULL else data[[id]]
    )
  }
  key <- data.frame(
    .row_id = seq_len(nrow(data)),
    measure = .standardize_measure(data[[measure]]),
    value = data[[value]],
    cat_age = if (is.null(age_category)) {
      if (is.null(age)) {
        rep("Overall", nrow(data))
      } else {
        nhanes_pa_age_category(data[[age]], warn = FALSE)
      }
    } else {
      as.character(data[[age_category]])
    },
    gender = if (is.null(sex)) {
      rep("Overall", nrow(data))
    } else {
      .standardize_gender(data[[sex]])
    },
    stringsAsFactors = FALSE
  )
  out$age_category_pa_map <- key$cat_age

  if (is.null(wave)) {
    key$data_release_cycle <- NA_integer_
    by_cols <- c("measure", "cat_age", "gender")
  } else {
    key$data_release_cycle <- .standardize_wave(.value_or_column(data, wave, nrow(data)))
    by_cols <- c("measure", "data_release_cycle", "cat_age", "gender")
  }

  list(out = out, key = key, by_cols = by_cols)
}

.evaluate_cdf <- function(cdf, value) {
  if (!is.function(cdf) || is.na(value)) {
    return(NA_real_)
  }
  as.numeric(cdf(value))
}

# `criterion` is NULL for the default data (`nhanes_measure_data`) or a label
# from `nhanes_pa_wear_criteria()$criterion`.
.nhanes_pa_cdf_table <- function(by_wave = FALSE, keys = NULL, criterion = NULL,
                                 build = TRUE) {
  if (is.null(keys)) {
    keys <- .nhanes_pa_cdf_keys(by_wave = by_wave, criterion = criterion)
  } else {
    keys <- as.data.frame(keys, stringsAsFactors = FALSE)
    if (!"measure" %in% names(keys)) {
      stop("`keys` must include a `measure` column.", call. = FALSE)
    }
    if (!"cat_age" %in% names(keys)) {
      keys$cat_age <- "Overall"
    }
    if (!"gender" %in% names(keys)) {
      keys$gender <- "Overall"
    }
    keys$measure <- .standardize_measure(keys$measure)
    keys$cat_age <- as.character(keys$cat_age)
    keys$gender <- .standardize_gender(keys$gender)
    if (by_wave) {
      if (!"data_release_cycle" %in% names(keys)) {
        stop("`keys` must include `data_release_cycle` when `by_wave = TRUE`.", call. = FALSE)
      }
      keys$data_release_cycle <- .standardize_wave(keys$data_release_cycle)
    }
  }

  by_cols <- if (by_wave) {
    c("measure", "data_release_cycle", "cat_age", "gender")
  } else {
    c("measure", "cat_age", "gender")
  }

  keys <- keys[stats::complete.cases(keys[, by_cols, drop = FALSE]), by_cols, drop = FALSE]
  keys <- unique(keys)
  if (!build) {
    return(keys)
  }

  keys$cdf <- if (nrow(keys) == 0) {
    list()
  } else if (by_wave) {
    purrr::pmap(
      keys,
      function(measure, data_release_cycle, cat_age, gender) {
        .nhanes_pa_cdf_one(
          measure = measure,
          cat_age = cat_age,
          gender = gender,
          data_release_cycle = data_release_cycle,
          criterion = criterion
        )
      }
    )
  } else {
    purrr::pmap(
      keys,
      function(measure, cat_age, gender) {
        .nhanes_pa_cdf_one(
          measure = measure,
          cat_age = cat_age,
          gender = gender,
          criterion = criterion
        )
      }
    )
  }

  keys
}

.nhanes_pa_cdf_keys <- function(by_wave = FALSE, criterion = NULL) {
  if (is.null(criterion)) {
    data <- mapnhanespa::nhanes_measure_data
    measures <- sort(unique(.standardize_measure(data$measure)))
  } else {
    data <- .nhanes_pa_criterion_data(criterion)
    measures <- sort(intersect(names(data), nhanes_pa_measure_map()$summary))
  }
  ages <- sort(unique(as.character(data$cat_age)))
  genders <- sort(unique(.standardize_gender(data$gender)))

  ages <- unique(c(ages, "Overall"))
  genders <- unique(c(genders, "Overall"))

  if (by_wave) {
    waves <- sort(unique(data$data_release_cycle))
    expand.grid(
      measure = measures,
      data_release_cycle = waves,
      cat_age = ages,
      gender = genders,
      stringsAsFactors = FALSE
    )
  } else {
    expand.grid(
      measure = measures,
      cat_age = ages,
      gender = genders,
      stringsAsFactors = FALSE
    )
  }
}

.nhanes_pa_cdf_one <- function(measure,
                               cat_age,
                               gender,
                               data_release_cycle = NULL,
                               criterion = NULL) {
  # The criterion is part of the key so CDFs from different wear-time
  # criteria never collide in the cache.
  key <- paste(
    if (is.null(criterion)) "default" else criterion,
    if (is.null(data_release_cycle)) "combined" else paste0("wave-", data_release_cycle),
    measure,
    cat_age,
    gender,
    sep = "|"
  )

  if (.nhanes_pa_cache$has_cdf(key)) {
    return(.nhanes_pa_cache$get_cdf(key))
  }

  data <- .nhanes_pa_stratum_data(
    measure = measure,
    cat_age = cat_age,
    gender = gender,
    data_release_cycle = data_release_cycle,
    criterion = criterion
  )

  cdf <- if (nrow(data) == 0) {
    NA_real_
  } else {
    run_cdf(data)
  }

  .nhanes_pa_cache$set_cdf(key, cdf)
  cdf
}

# NHANES reference rows for one stratum, with the summary in `value`.
.nhanes_pa_stratum_data <- function(measure,
                                    cat_age,
                                    gender,
                                    data_release_cycle = NULL,
                                    criterion = NULL) {
  if (is.null(criterion)) {
    data <- mapnhanespa::nhanes_measure_data
    data <- data[data$measure == measure, , drop = FALSE]
  } else {
    data <- .nhanes_pa_criterion_data(criterion)
    if (!measure %in% names(data)) {
      data <- data[0, , drop = FALSE]
    }
    data$value <- data[[measure]]
  }
  if (!is.null(data_release_cycle)) {
    data <- data[data$data_release_cycle == data_release_cycle, , drop = FALSE]
  }
  if (!identical(cat_age, "Overall")) {
    data <- data[data$cat_age == cat_age, , drop = FALSE]
  }
  if (!identical(gender, "Overall")) {
    data <- data[data$gender == gender, , drop = FALSE]
  }

  data
}

# Rows of `nhanes_measure_data_wear_criteria` for one criterion. Never mixes
# rows across criteria, because survey weights are criterion-specific.
.nhanes_pa_criterion_data <- function(criterion) {
  data <- mapnhanespa::nhanes_measure_data_wear_criteria
  data[data$criterion == criterion, , drop = FALSE]
}

.standardize_gender <- function(gender) {
  x <- trimws(as.character(gender))
  key <- tolower(x)

  out <- rep(NA_character_, length(key))
  out[key %in% c("female", "f", "woman", "women", "2")] <- "Female"
  out[key %in% c("male", "m", "man", "men", "1")] <- "Male"
  out[key %in% c("overall", "all", "both", "total")] <- "Overall"
  out
}

.standardize_wave <- function(wave) {
  x <- trimws(as.character(wave))
  key <- gsub("[^0-9a-z]+", "", tolower(x))

  out <- suppressWarnings(as.integer(x))
  out[key %in% c("20112012", "2011to2012", "cycle7", "wave7")] <- 7L
  out[key %in% c("20132014", "2013to2014", "cycle8", "wave8")] <- 8L
  out
}

.value_or_column <- function(data, x, n) {
  if (length(x) == 1 && is.character(x) && x %in% names(data)) {
    return(data[[x]])
  }
  rep(x, length.out = n)
}

.nhanes_pa_cache <- local({
  cdf_cache <- new.env(parent = emptyenv())

  list(
    has_cdf = function(key) {
      exists(key, envir = cdf_cache, inherits = FALSE)
    },
    get_cdf = function(key) {
      get(key, envir = cdf_cache, inherits = FALSE)
    },
    set_cdf = function(key, value) {
      assign(key, value, envir = cdf_cache)
      invisible(value)
    },
    clear_cdf = function() {
      rm(list = ls(cdf_cache, all.names = TRUE), envir = cdf_cache)
      invisible(NULL)
    },
    size = function() {
      length(ls(cdf_cache, all.names = TRUE))
    }
  )
})

lockBinding(".nhanes_pa_cache", environment())
