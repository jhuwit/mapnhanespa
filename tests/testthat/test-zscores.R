test_that("z-scores use the stratum mean and SD", {
  data <- data.frame(
    id = c("A", "B"),
    age = c(25, 62),
    sex = c("Female", "Male"),
    measure = c("mims", "ssl_steps"),
    value = c(15000, 7500)
  )
  result <- map_nhanes_pa_zscores(data, id = "id")

  expect_equal(result$age_category_pa_map, c("[20,30)", "[60,70)"))
  expect_true(all(is.finite(result$nhanes_zscore)))
  expect_true(all(is.finite(result$nhanes_zscore_weighted)))

  stats <- nhanes_pa_reference_stats()
  ref <- stats[stats$measure == "PAXMTSM" & stats$cat_age == "[20,30)" &
                 stats$gender == "Female", ]
  expect_equal(result$nhanes_zscore[1], (15000 - ref$mean) / ref$sd)
  expect_equal(result$nhanes_zscore_weighted[1],
               (15000 - ref$weighted_mean) / ref$weighted_sd)
})

test_that("reference stats match direct and survey-package estimates", {
  stats <- nhanes_pa_reference_stats()
  ref <- stats[stats$measure == "scsslsteps" & stats$cat_age == "Overall" &
                 stats$gender == "Male", ]

  d <- nhanes_measure_data
  d <- d[d$measure == "scsslsteps" & d$gender == "Male", ]
  expect_equal(ref$n, nrow(d))
  expect_equal(ref$mean, mean(d$value))
  expect_equal(ref$sd, stats::sd(d$value))

  design <- survey::svydesign(
    id = ~masked_variance_pseudo_psu,
    strata = ~masked_variance_pseudo_stratum,
    weights = ~wtmec4yr_adj_norm,
    data = d,
    nest = TRUE
  )
  expect_equal(ref$weighted_mean,
               unname(stats::coef(survey::svymean(~value, design))))
  expect_equal(ref$weighted_sd,
               sqrt(unname(stats::coef(survey::svyvar(~value, design)))))
})

test_that("reference stats cover every stratum", {
  combined <- nhanes_pa_reference_stats()
  by_wave <- nhanes_pa_reference_stats(by_wave = TRUE)

  expect_equal(nrow(combined), 9 * 10 * 3)
  expect_equal(nrow(by_wave), 2 * nrow(combined))
  expect_true(all(c("n", "mean", "sd", "weighted_mean", "weighted_sd") %in%
                    names(combined)))
  expect_true(all(combined$n > 1))
  expect_true(all(combined$sd > 0 & combined$weighted_sd > 0))
  expect_error(nhanes_pa_reference_stats(by_wave = NA), "TRUE or FALSE")
})

test_that("scalar z-score matches the data frame version", {
  data <- data.frame(age = 25, sex = "Female", measure = "mims", value = 15000)
  result <- map_nhanes_pa_zscores(data, wave = 8)

  expect_equal(
    nhanes_pa_zscore(15000, age = 25, sex = "Female", measure = "mims",
                     wave = "2013-2014"),
    result$nhanes_zscore_weighted
  )
  expect_equal(
    nhanes_pa_zscore(15000, age = 25, sex = "Female", measure = "mims",
                     wave = "2013-2014", weighted = FALSE),
    result$nhanes_zscore
  )
  expect_error(
    nhanes_pa_zscore(15000, measure = "mims", weighted = NA),
    "TRUE or FALSE"
  )
})

test_that("z-score columns can be renamed or omitted", {
  data <- data.frame(age = 25, sex = "Female", measure = "mims", value = 15000)

  only_weighted <- map_nhanes_pa_zscores(data, zscore_col = NULL)
  expect_false("nhanes_zscore" %in% names(only_weighted))
  expect_true("nhanes_zscore_weighted" %in% names(only_weighted))

  renamed <- map_nhanes_pa_zscores(data, zscore_col = "z",
                                   weighted_zscore_col = "zw")
  expect_true(all(c("z", "zw") %in% names(renamed)))

  expect_error(
    map_nhanes_pa_zscores(data, zscore_col = NULL, weighted_zscore_col = NULL),
    "At least one"
  )
})

test_that("missing values, unmapped measures, and missing strata give NA", {
  data <- data.frame(
    age = c(25, 25, 25, 25),
    sex = c("Female", "Female", "Female", "unknown"),
    measure = c("mims", "steps_sdt", "mims", "mims"),
    value = c(NA, 7500, 15000, 15000)
  )
  expect_warning(
    result <- map_nhanes_pa_zscores(data),
    "steps_sdt"
  )
  expect_equal(is.na(result$nhanes_zscore), c(TRUE, TRUE, FALSE, TRUE))
  expect_equal(is.na(result$nhanes_zscore_weighted), c(TRUE, TRUE, FALSE, TRUE))
})

test_that("z-scores follow the wear-time criterion", {
  data <- data.frame(age = 25, sex = "Female", measure = "mims", value = 15000)
  default <- map_nhanes_pa_zscores(data)
  alt <- map_nhanes_pa_zscores(data, min_wear_minutes = 600, min_valid_days = 4)

  expect_false(isTRUE(all.equal(default$nhanes_zscore_weighted,
                                alt$nhanes_zscore_weighted)))
  expect_error(map_nhanes_pa_zscores(data, min_wear_minutes = 700),
               "min_wear_minutes")

  alt_stats <- nhanes_pa_reference_stats(min_wear_minutes = 600,
                                         min_valid_days = 4)
  ref <- alt_stats[alt_stats$measure == "PAXMTSM" &
                     alt_stats$cat_age == "[20,30)" &
                     alt_stats$gender == "Female", ]
  expect_equal(alt$nhanes_zscore, (15000 - ref$mean) / ref$sd)
})
