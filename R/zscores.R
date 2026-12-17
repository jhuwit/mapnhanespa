#' Map physical activity values to NHANES z-scores
#'
#' `map_nhanes_pa_zscores()` adds z-scores to a participant-level data frame,
#' standardizing each value against the NHANES reference distribution for the
#' same stratum (measure, age category, sex/gender, and optionally survey wave)
#' that [map_nhanes_pa_quantiles()] uses for quantiles.
#'
#' Two z-scores are available:
#'
#' * **Standard** (`zscore_col`): `(value - mean) / sd`, where `mean` and `sd`
#'   are the ordinary (unweighted) sample mean and standard deviation of the
#'   NHANES participants in the stratum. This describes the NHANES
#'   *sample*.
#' * **Survey-weighted** (`weighted_zscore_col`): `(value - mean_w) / sd_w`,
#'   where `mean_w` and `sd_w` use the NHANES survey weights
#'   (`wtmec4yr_adj_norm`), so they estimate the mean and standard deviation of
#'   the US *population* the stratum represents. This matches the
#'   survey-weighted CDFs used for quantiles. The weighted variance is the same
#'   estimate as [survey::svyvar()].
#'
#' The reference means and standard deviations for every stratum are returned
#' by [nhanes_pa_reference_stats()]. Many summaries (step counts and activity
#' counts in particular) are right-skewed, so a z-score is not a percentile:
#' use [map_nhanes_pa_quantiles()] for percentiles, or consider a log-scale
#' summary such as `log10AC` or `log10PAXMTSM`.
#'
#' @inheritParams map_nhanes_pa_quantiles
#' @param zscore_col Name of the output column for the standard (unweighted)
#'   z-score, or `NULL` to omit it.
#' @param weighted_zscore_col Name of the output column for the
#'   survey-weighted z-score, or `NULL` to omit it.
#'
#' @return `data` with the requested z-score column(s) and
#'   `age_category_pa_map`, the NHANES age category used to select the
#'   reference stratum. Z-scores are `NA` when the value is missing, the
#'   measure is unmapped, no matching stratum exists, or the stratum has
#'   fewer than two NHANES participants.
#' @seealso [nhanes_pa_zscore()] for a single value,
#'   [nhanes_pa_reference_stats()] for the reference means and standard
#'   deviations.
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
#' map_nhanes_pa_zscores(example_data)
#'
#' # Only the survey-weighted z-score, against the 2013-2014 wave
#' map_nhanes_pa_zscores(example_data, zscore_col = NULL, wave = "2013-2014")
#'
#' # Quantiles and z-scores together
#' map_nhanes_pa_zscores(map_nhanes_pa_quantiles(example_data))
map_nhanes_pa_zscores <- function(data,
                                  id = NULL,
                                  age = "age",
                                  sex = "sex",
                                  measure = "measure",
                                  value = "value",
                                  wave = NULL,
                                  age_category = NULL,
                                  zscore_col = "nhanes_zscore",
                                  weighted_zscore_col = "nhanes_zscore_weighted",
                                  min_wear_minutes = 1368,
                                  min_valid_days = 3) {
  if (is.null(zscore_col) && is.null(weighted_zscore_col)) {
    stop("At least one of `zscore_col` and `weighted_zscore_col` must be ",
         "non-NULL.", call. = FALSE)
  }
  criterion <- .resolve_wear_criterion(min_wear_minutes, min_valid_days)
  prep <- .nhanes_pa_prepare_strata(
    data = data, id = id, age = age, sex = sex, measure = measure,
    value = value, wave = wave, age_category = age_category
  )
  out <- prep$out
  key <- prep$key
  by_cols <- prep$by_cols

  stats_table <- .nhanes_pa_stats_table(
    by_wave = !is.null(wave),
    keys = unique(key[, by_cols, drop = FALSE]),
    criterion = criterion
  )

  matched <- dplyr::left_join(key, stats_table, by = by_cols)
  matched <- matched[order(matched$.row_id), , drop = FALSE]
  x <- suppressWarnings(as.numeric(matched$value))

  if (!is.null(zscore_col)) {
    out[[zscore_col]] <- (x - matched$mean) / matched$sd
  }
  if (!is.null(weighted_zscore_col)) {
    out[[weighted_zscore_col]] <-
      (x - matched$weighted_mean) / matched$weighted_sd
  }

  out
}

#' Evaluate a single NHANES physical activity z-score
#'
#' @inheritParams nhanes_pa_quantile
#' @param weighted Logical. If `TRUE` (the default), standardize with the
#'   survey-weighted NHANES mean and standard deviation; if `FALSE`, use the
#'   unweighted (standard) sample mean and standard deviation. See
#'   [map_nhanes_pa_zscores()].
#'
#' @return A numeric z-score, or `NA_real_` when no matching reference stratum
#'   is available.
#' @export
#'
#' @examples
#' nhanes_pa_zscore(value = 15000, age = 25, sex = "Female", measure = "mims")
#' nhanes_pa_zscore(value = 15000, age = 25, sex = "Female", measure = "mims",
#'                  weighted = FALSE)
nhanes_pa_zscore <- function(value,
                             age = NULL,
                             sex = NULL,
                             measure,
                             wave = NULL,
                             age_category = NULL,
                             weighted = TRUE,
                             min_wear_minutes = 1368,
                             min_valid_days = 3) {
  if (!is.logical(weighted) || length(weighted) != 1L || is.na(weighted)) {
    stop("`weighted` must be TRUE or FALSE.", call. = FALSE)
  }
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

  result <- map_nhanes_pa_zscores(
    data = data,
    age = if (is.null(age) && is.null(age_category)) NULL else "age",
    sex = if (is.null(sex)) NULL else "sex",
    wave = if (is.null(wave)) NULL else "wave",
    age_category = if (is.null(age_category)) NULL else "age_category",
    zscore_col = if (weighted) NULL else ".z",
    weighted_zscore_col = if (weighted) ".z" else NULL,
    min_wear_minutes = min_wear_minutes,
    min_valid_days = min_valid_days
  )
  result$.z
}

#' NHANES reference means and standard deviations
#'
#' Returns the NHANES reference statistics used by [map_nhanes_pa_zscores()]
#' for every supported stratum: each measure crossed with every age category
#' (including `"Overall"`) and sex/gender (including `"Overall"`), and
#' optionally each survey wave.
#'
#' @inheritParams map_nhanes_pa_quantiles
#' @param by_wave Logical. If `TRUE`, return statistics for each NHANES wave
#'   separately; otherwise for the combined 2011-2014 waves.
#'
#' @return A data frame with the stratum columns `measure`,
#'   `data_release_cycle` (only when `by_wave = TRUE`), `cat_age`, and
#'   `gender`, and:
#' \describe{
#'   \item{n}{number of NHANES participants in the stratum}
#'   \item{mean, sd}{unweighted sample mean and standard deviation}
#'   \item{weighted_mean, weighted_sd}{survey-weighted mean and standard
#'     deviation, using `wtmec4yr_adj_norm`}
#' }
#' @export
#'
#' @examples
#' stats <- nhanes_pa_reference_stats()
#' head(stats[stats$measure == "PAXMTSM", ])
nhanes_pa_reference_stats <- function(by_wave = FALSE,
                                      min_wear_minutes = 1368,
                                      min_valid_days = 3) {
  if (!is.logical(by_wave) || length(by_wave) != 1L || is.na(by_wave)) {
    stop("`by_wave` must be TRUE or FALSE.", call. = FALSE)
  }
  criterion <- .resolve_wear_criterion(min_wear_minutes, min_valid_days)
  out <- .nhanes_pa_stats_table(by_wave = by_wave, criterion = criterion)
  rownames(out) <- NULL
  out
}

.nhanes_pa_stats_table <- function(by_wave = FALSE, keys = NULL,
                                   criterion = NULL) {
  # Reuse the key validation and standardization of the CDF table without
  # building any CDFs.
  keys <- .nhanes_pa_cdf_table(by_wave = by_wave, keys = keys,
                               criterion = criterion, build = FALSE)
  stats <- lapply(seq_len(nrow(keys)), function(i) {
    .nhanes_pa_stats_one(
      measure = keys$measure[i],
      cat_age = keys$cat_age[i],
      gender = keys$gender[i],
      data_release_cycle = if (by_wave) keys$data_release_cycle[i] else NULL,
      criterion = criterion
    )
  })
  stats <- if (length(stats)) {
    do.call(rbind, stats)
  } else {
    .nhanes_pa_empty_stats()
  }
  cbind(keys, stats)
}

.nhanes_pa_stats_one <- function(measure,
                                 cat_age,
                                 gender,
                                 data_release_cycle = NULL,
                                 criterion = NULL) {
  key <- paste(
    "stats",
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
  stats <- run_stats(data)
  .nhanes_pa_cache$set_cdf(key, stats)
  stats
}

# Unweighted and survey-weighted mean and SD of `value`. The weighted
# variance equals survey::svyvar(): the weighted mean squared deviation
# scaled by n / (n - 1). Only point estimates are needed, so the PSU and
# strata of the design do not enter.
run_stats <- function(data) {
  keep <- !is.na(data$value) & !is.na(data$wtmec4yr_adj_norm)
  x <- as.numeric(data$value[keep])
  w <- as.numeric(data$wtmec4yr_adj_norm[keep])
  n <- length(x)
  if (n == 0) {
    return(.nhanes_pa_empty_stats(1L))
  }
  weighted_mean <- sum(w * x) / sum(w)
  weighted_sd <- if (n < 2) {
    NA_real_
  } else {
    sqrt(sum(w * (x - weighted_mean)^2) / sum(w) * n / (n - 1))
  }
  data.frame(
    n = n,
    mean = mean(x),
    sd = if (n < 2) NA_real_ else stats::sd(x),
    weighted_mean = weighted_mean,
    weighted_sd = weighted_sd
  )
}

.nhanes_pa_empty_stats <- function(n = 0L) {
  data.frame(
    n = rep(0L, n),
    mean = rep(NA_real_, n),
    sd = rep(NA_real_, n),
    weighted_mean = rep(NA_real_, n),
    weighted_sd = rep(NA_real_, n)
  )
}
