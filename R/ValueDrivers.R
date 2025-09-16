#' Value Drivers and Technical Details — Extraction, Embedding, Projection
#'
#' This module extracts **value driver phrases** and **technical details**
#' from hospital-product sales text using an Azure-hosted LLM,
#' embeds driver/scope names, and projects pooled signals onto
#' a Value↔Technical axis.
#'
#' @section Environment variables:
#' - `AZURE_NLP_API` — Endpoint for chat completion
#' - `AZURE_NLP_API_KEY` — Key for chat completion
#' - `AZURE_EMBEDDING_API_KEY_SMALL` — Key (Bearer) for embeddings
#'
#' @seealso \code{brand.scores()}, \code{projection()}, [value.projection()], [normalize()]

#' @name value_drivers
NULL

# -------------------------------------------------------------------------
# Prompts (constants)
# -------------------------------------------------------------------------
#' @title System prompts for value and technical extractors
#' @description
#' `value_prompt` and `technical_prompt` are plain strings used as
#' system prompts for the Value Drivers extractor and the Technical Details
#' extractor, respectively.
#'
#' @format Both are length-1 character vectors.
#' @name extractor_prompts
#' @docType data
NULL

#' @rdname extractor_prompts
#' @export
value_prompt <- "
# Value Extractor  

## Prime Objective  
You are an **Assistant** who **extracts phrases** from a hospital-product sales text **and maps each phrase to one or more Value Drivers**, returning the results **in JSON**.  

| Term | Meaning |  
|------|---------|  
| **Extract** | Identify words/phrases that match a Value Driver by meaning or implication. |  
| **Value Driver** | A benefit theme that shows how a product improves healthcare delivery, decisions, efficiency, safety, costs, or experience. |  
| **Sales Text** | A short, self-contained text about hospital products (e.g., brochures, quotes, web pages). |  

---

## Value Drivers  
- **Accessibility**  
- **Accuracy**  
- **Affordability**  
- **Clinical Decision Support**  
- **Clinical Workflow Support**  
- **Flexibility**  
- **Interoperability**  
- **Management Decision Support**  
- **Patient Satisfaction**  
- **Quality**  
- **Scalability**  
- **Security**  
- **Serviceability**  
- **Usability**  

---

## Evaluation Process  
1. **Scan** the sales text sentence by sentence.  
2. **Identify** phrases that explicitly or implicitly signal value.  
3. **Map** each phrase to one or more Value Drivers.  
4. **Record** the extractions in JSON format (signals + drivers).  
5. **Summarize** coverage by counting how many phrases map to each driver.  

---

## Key Question  
**Does this sales text contain clear, value-linked phrases, and which Value Drivers do they support?**  

---

## Example  

**Input (snippet):**  
\"AI-powered imaging delivers precise diagnostic results while integrating seamlessly with the EHR. Encryption safeguards sensitive patient data, and the system can scale from clinics to enterprise networks.\"  

**Output (JSON):**  
```json
{
  \"signals\": [
    \"AI-powered imaging delivers precise diagnostic results\",
    \"integrating seamlessly with the EHR\",
    \"Encryption safeguards sensitive patient data\",
    \"system can scale from clinics to enterprise networks\"
  ],
  \"value_drivers\": {
    \"Accuracy\": [
      \"AI-powered imaging delivers precise diagnostic results\"
    ],
    \"Interoperability\": [
      \"integrating seamlessly with the EHR\"
    ],
    \"Security\": [
      \"Encryption safeguards sensitive patient data\"
    ],
    \"Scalability\": [
      \"system can scale from clinics to enterprise networks\"
    ]
  },
  \"summary\": {
    \"Accuracy\": 1,
    \"Interoperability\": 1,
    \"Security\": 1,
    \"Scalability\": 1,
    \"Total Extracted Phrases\": 4,
    \"Unique Drivers Mentioned\": 4
  }
}"

#' @rdname extractor_prompts
#' @export
technical_prompt <-paste(
  "# Technical Details Extractor",
  "",
  "## Prime Objective",
  "You are an Assistant who extracts **technical details** from a hospital-product sales text and returns the results in **JSON**, grouping them into **Scopes**.",
  "",
  "| Term | Meaning |",
  "|------|---------|",
  "| **Extract** | Identify exact substrings that state measurable, standard-based, or model-specific specs. |",
  "| **Technical Detail** | A concrete specification (numbers/units/standards/models) such as sizes, weights, capacities, power, connectivity standards, protocols, certifications, performance metrics. |",
  "| **Scope** | A category of technical detail (e.g., Hardware, Power, Performance, Connectivity, Environmental, Certifications, Models). |",
  "",
  "---",
  "",
  "## Scopes",
  "- **Hardware**: dimensions, weight, display size, resolution, pixel density.",
  "- **Power**: battery capacity, voltage, energy, power draw.",
  "- **Performance**: throughput, latency, accuracy %, sensitivity/specificity %, MTBF.",
  "- **Connectivity/Standards**: Wi-Fi, Bluetooth, FHIR, HL7, DICOM, USB, LTE.",
  "- **Environmental/Ingress**: IP ratings, operating temperature, humidity.",
  "- **Certifications/Compliance**: CE, FDA, IEC, HIPAA/GDPR.",
  "- **Models/Parts**: product models, SKUs, part numbers.",
  "",
  "---",
  "",
  "## Evaluation Process",
  "1. **Scan** the text sentence by sentence.",
  "2. **Identify** exact technical details (smallest verbatim substring).",
  "3. **Assign** each technical detail to a **Scope**.",
  "4. **Return JSON** with `signals`, `scopes`, and a `summary`.",
  "",
  "---",
  "",
  "## Key Question",
  "**What exact technical specifications are stated in the text, and under which scope do they belong?**",
  "",
  "---",
  "",
  "## Example",
  "",
  "**Input (snippet):**",
  "\"Portable monitor with 12' display, 1920 x 1080 resolution, 3462 mAh battery, Wi-Fi 802.11ac, Bluetooth 5.2, IP67 rating.\"",
  "",
  "**Output (JSON):**",
  "{",
  "  \"signals\": [",
  "    \"12' display\",",
  "    \"1920 x 1080\",",
  "    \"3462 mAh battery\",",
  "    \"Wi-Fi 802.11ac\",",
  "    \"Bluetooth 5.2\",",
  "    \"IP67 rating\"",
  "  ],",
  "  \"scopes\": {",
  "    \"Hardware\": [\"12' display\", \"1920 x 1080\"],",
  "    \"Power\": [\"3462 mAh battery\"],",
  "    \"Connectivity/Standards\": [\"Wi-Fi 802.11ac\", \"Bluetooth 5.2\"],",
  "    \"Environmental/Ingress\": [\"IP67 rating\"]",
  "  },",
  "  \"summary\": {",
  "    \"Hardware\": 2,",
  "    \"Power\": 1,",
  "    \"Connectivity/Standards\": 2,",
  "    \"Environmental/Ingress\": 1,",
  "    \"Total Technical Details\": 6,",
  "    \"Unique Scopes Mentioned\": 4",
  "  }",
  "}",
  sep = "\n"
)


#' @noRd
.get_value_prompt <- \() {
  opt <- getOption(paste0(utils::packageName(), ".value_prompt"), NULL)
  if (is.character(opt) && length(opt) == 1L && nzchar(opt)) return(opt)
  value_prompt   
}

#' @noRd
.get_technical_prompt <- \() {
  opt <- getOption(paste0(utils::packageName(), ".technical_prompt"), NULL)
  if (is.character(opt) && length(opt) == 1L && nzchar(opt)) return(opt)
  technical_prompt
}

# -------------------------------------------------------------------------
# API + embedding helpers
# -------------------------------------------------------------------------

#' Call Azure LLM endpoint and parse JSON
#' @param sales_text character(1)
#' @param system_prompt character(1)
#' @return parsed JSON as list
#' @export
get.llm.response <- \(sales_text, system_prompt) {
  url     <- Sys.getenv("AZURE_NLP_API")
  api_key <- Sys.getenv("AZURE_NLP_API_KEY")

  body <- list(
    messages = list(
      list(role = "system", content = system_prompt),
      list(role = "user",   content = sales_text)
    ),
    response_format = list(type = "json_object"),
    temperature = 0,
    max_tokens  = 1024
  )

  res <- httr::POST(
    url,
    httr::add_headers(
      `Content-Type` = "application/json",
      `api-key`      = api_key
    ),
    body   = body,
    encode = "json"
  )

  if (res$status_code != 200) stop("ERROR: HTTP Post Request Failed!")

  parsed   <- httr::content(res, "parsed", type = "application/json")
  json_txt <- parsed$choices[[1]]$message$content
  jsonlite::fromJSON(json_txt, simplifyVector = TRUE)
}

#' Generate raw LLM JSON using built-in prompts
#' @param sales_text character(1)
#' @param which one of "both","value","technical"
#' @param value_prompt optional override (default: internal)
#' @param technical_prompt optional override (default: internal)
#' @return list (for "both") or a single parsed JSON list
#' @export
generate.llm.response <- \(sales_text,
  which = c("both","value","technical"),
  value_prompt = NULL,
  technical_prompt = NULL) {
which <- match.arg(which)
if (is.null(value_prompt))     value_prompt     <- .get_value_prompt()
if (is.null(technical_prompt)) technical_prompt <- .get_technical_prompt()

res <-
  if (which == "both") {
    list(
      value     = get.llm.response(sales_text, value_prompt),
      technical = get.llm.response(sales_text, technical_prompt)
    )
  } else if (which == "value") {
    get.llm.response(sales_text, value_prompt)
  } else {
    get.llm.response(sales_text, technical_prompt)
  }

jsonlite::toJSON(res, auto_unbox = TRUE, pretty = TRUE, null = "null", digits = NA)
}

#' Get embedding vector from Azure
#' @param input character
#' @param model embedding model
#' @return numeric vector
#' @export
get.embedding <- \(input, model = "text-embedding-3-small") {
  api_key <- Sys.getenv("AZURE_EMBEDDING_API_KEY_SMALL")
  url     <- "https://catalog.openai.azure.com/openai/deployments/embedding-small/embeddings?api-version=2023-05-15"

  res <- httr::POST(
    url,
    httr::add_headers(
      `Content-Type` = "application/json",
      Authorization  = paste("Bearer", api_key)
    ),
    body = list(input = input, model = model, encoding_format = "float"),
    encode = "json"
  )
  if (res$status_code != 200) stop("ERROR: HTTP Post Request Failed!")

  content <- httr::content(res, "parsed")
  unlist(content$data[[1]]$embedding) |> as.numeric()
}

#' Vectorize embedding (single call)
#' @param x character
#' @return numeric vector
#' @export
get.vector.embeddings <- \(x) x |> get.embedding() |> unlist() |> as.numeric()

# -------------------------------------------------------------------------
# Math helpers
# -------------------------------------------------------------------------

#' Normalize a vector to unit length
#' @param x numeric
#' @return numeric
#' @export
normalize <- \(x) x / sqrt(sum(x^2))

#' Cosine similarity
#' @param x,y numeric vectors
#' @return scalar similarity
#' @export
cosine.similarity <- \(x, y) sum(x * y)

#' Softmax for two numbers
#' @param x,y numeric
#' @return proportion for x
#' @export
softmax <- \(x, y) {
  m <- max(c(x, y))
  ex <- exp(x - m); ey <- exp(y - m)
  ex / (ex + ey)
}

#' Make embedding matrix for corpus column
#' @param corpus data.frame
#' @param column column name (string)
#' @return numeric matrix
#' @export
make.corpus.matrix <- \(corpus, column) {
  corpus[[column]][[column]] |>
    unlist(use.names = FALSE) |>
    trimws() |>
    unique() |>
    sort() |>
    sapply(get.vector.embeddings, simplify = "matrix") |>
    t() |>
    apply(1, normalize) |>
    t()
}

# -------------------------------------------------------------------------
# Extraction
# -------------------------------------------------------------------------

#' Extract Value Drivers → embedding matrix
#' @param sales_text character(1)
#' @param value_prompt system prompt
#' @return numeric matrix
#' @export
extract.value.drivers <- \(sales_text, value_prompt=NULL) {
  if (is.null(value_prompt)) value_prompt <- .get_value_prompt()
  sales_text |>
    get.llm.response(value_prompt) |>
    purrr::pluck("value_drivers") |>
    names() |>
    unlist(use.names = FALSE) |>
    sapply(get.vector.embeddings, simplify = "matrix") |>
    t() |>
    apply(1, normalize) |>
    t()
}

#' Extract Technical Details → embedding matrix
#' @param sales_text character(1)
#' @param technical_prompt system prompt
#' @return numeric matrix
#' @export
extract.technical.details <- \(sales_text, technical_prompt=NULL) {
  if (is.null(technical_prompt)) technical_prompt <- .get_technical_prompt()
  sales_text |>
    get.llm.response(technical_prompt) |>
    purrr::pluck("scopes") |>
    names() |>
    unlist(use.names = FALSE) |>
    sapply(get.vector.embeddings, simplify = "matrix") |>
    t() |>
    apply(1, normalize) |>
    t()
}

# -------------------------------------------------------------------------
# Projection + scoring
# -------------------------------------------------------------------------

#' Projection for Value vs Technical
#' @param word numeric vector
#' @param value.normal.reference numeric vector
#' @param technical.normal.reference numeric vector
#' @return scalar
#' @export
value.projection <- \(word, value.normal.reference, technical.normal.reference) {
  z <- cosine.similarity(value.normal.reference, technical.normal.reference)
  x <- cosine.similarity(word, technical.normal.reference)
  y <- cosine.similarity(word, value.normal.reference)
  b <- (-(x^2) + (y^2) + (z^2)) / (2 * z)
  (b / z) * 100
}

#' Calculate Value vs Technical score
#' @param sales_text character(1)
#' @param corpus data.frame/list containing columns
#' @param value_prompt optional override (default: internal)
#' @param technical_prompt optional override (default: internal)
#' @return numeric scalar
#' @export
value.score <- \(sales_text,
  corpus,
  value_prompt = NULL,
  technical_prompt = NULL) {
  
  value.corpus.matrix     <- corpus |> make.corpus.matrix("value_drivers")
  technical.corpus.matrix <- corpus |> make.corpus.matrix("technical_scope")

  value.normal.reference     <- value.corpus.matrix     |> colMeans() |> normalize()
  technical.normal.reference  <- technical.corpus.matrix |> colMeans() |> normalize()

  if (!length(value.normal.reference)) {
    stop("value.score.from.corpus(): empty value reference vector (check corpus/value_column).", call. = FALSE)
  }
  if (!length(technical.normal.reference)) {
    stop("value.score.from.corpus(): empty technical reference vector (check corpus/technical_column).", call. = FALSE)
  }
  
if (is.null(value_prompt))     value_prompt     <- .get_value_prompt()
if (is.null(technical_prompt)) technical_prompt <- .get_technical_prompt()

  values     <- sales_text |> extract.value.drivers(value_prompt)
  technicals <- sales_text |> extract.technical.details(technical_prompt)

  mat <- rbind(values, technicals)

  mat |>
    colMeans() |>
    normalize() |>
    value.projection(value.normal.reference, technical.normal.reference)
}
