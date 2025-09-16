test_that("exports exist", {
  expect_true(exists("value_prompt"))
  expect_true(exists("technical_prompt"))
  expect_true(exists("get.llm.response"))
  expect_true(exists("get.embedding"))
  expect_true(exists("get.vector.embeddings"))
  expect_true(exists("normalize"))
  expect_true(exists("cosine.similarity"))
  expect_true(exists("softmax"))
  expect_true(exists("make.corpus.matrix"))
  expect_true(exists("extract.value.drivers"))
  expect_true(exists("extract.technical.details"))
  expect_true(exists("value.projection"))
  expect_true(exists("value.score"))
})

test_that("normalize and cosine.similarity behave", {
  u <- normalize(c(1, 0))
  v <- normalize(c(0.5, sqrt(3)/2))
  expect_equal(sum(u^2), 1, tolerance = 1e-12)
  expect_equal(cosine.similarity(u, u), 1, tolerance = 1e-12)
  expect_equal(cosine.similarity(u, v), 0.5, tolerance = 1e-12)
})

test_that("softmax returns proportion", {
  expect_equal(softmax(1, 1), 0.5, tolerance = 1e-12)
  expect_gt(softmax(10, 1), 0.9)
})

test_that("projection toy geometry works", {
  good <- normalize(c(1, 0))
  bad  <- normalize(c(0.5, sqrt(3)/2))
  expect_equal(value.projection(good, good, bad), 200, tolerance = 1e-9)
  expect_equal(value.projection(bad,  good, bad), -100, tolerance = 1e-9)
})

test_that("extractors return matrices with mocked LLM", {
  testthat::local_mocked_bindings(
    get.llm.response = \(text, prompt) {
      if (grepl("Value", prompt)) list(value_drivers = list(Accuracy = "signal"))
      else list(scopes = list(Hardware = "signal"))
    },
    get.vector.embeddings = \(x) c(1, 0)
  )

  m1 <- extract.value.drivers("txt", "Value Extractor")
  m2 <- extract.technical.details("txt", "Technical Extractor")
  expect_true(is.matrix(m1))
  expect_true(is.matrix(m2))
})

test_that("value.score aggregates correctly with mocks", {
  good_vec <- c(1, 0)
  bad_vec  <- c(0.5, sqrt(3)/2)

  testthat::local_mocked_bindings(
    get.llm.response = \(txt, prompt) {
      if (grepl("Value", prompt)) list(value_drivers = list(Quality = "s1", Accuracy = "s2"))
      else list(scopes = list(Hardware = "s3"))
    },
    get.vector.embeddings = \(name) switch(name,
      "Quality"  = good_vec,
      "Accuracy" = good_vec,
      "Hardware" = bad_vec,
      good_vec
    )
  )

  v_ref <- normalize(c(1, 0))
  t_ref <- normalize(c(0.5, sqrt(3)/2))

  corpus <- list(
    value_drivers   = data.frame(value_drivers   = I(list(c("Quality","Accuracy")))),
    technical_scope = data.frame(technical_scope = I(list(c("Hardware"))))
  )
  
  sc <- value.score("sample", corpus)
  
  expect_true(is.numeric(sc))
  expect_length(sc, 1L)
  expect_true(is.finite(sc))
})
