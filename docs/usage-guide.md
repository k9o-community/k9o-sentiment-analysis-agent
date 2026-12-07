# Sentiment Analysis Agent: usage guide

For integrators and operators. Each task starts from a project with the extension installed and ends in a result you can see. Do the tasks in order the first time. The [README](README.md) explains what the agent does and the [API reference](api-reference.md) lists every field and error.

Operators reach this extension only through the extension forwarder, signed in with a Console or CLI session. A personal access token is refused.

Every snippet reads your operator token from `K9O_OPERATOR_TOKEN` and uses these placeholders:

| Placeholder | Meaning |
|---|---|
| `<gateway-url>` | The base address of your gateway. |
| `<project-slug>` | The slug of the project. |

## Contents

1. [Send the first text and read the result](#1-send-the-first-text-and-read-the-result)
2. [Read a stored classification back](#2-read-a-stored-classification-back)
3. [Read the themes across stored classifications](#3-read-the-themes-across-stored-classifications)
4. [Analyse many texts in one call](#4-analyse-many-texts-in-one-call)
5. [Change what the agent is told about a text](#5-change-what-the-agent-is-told-about-a-text)
6. [Erase a source document's classifications](#6-erase-a-source-documents-classifications)
7. [Turn on the daily sentiment trend](#7-turn-on-the-daily-sentiment-trend)

A concept used throughout: the agent writes each classification straight to its own `sentiment_scores` collection, so the record exists for the read routes as soon as the call answers and the agent asks for no approval of its own. The classification id is `<source_collection>__<document_id>`.

## Create the collections

An operator creates the collection before first use; the extension does not create it. In the Console, open Data > Collections and create:

- `sentiment_scores`: the agent writes, reads and deletes its own classifications here. Its source texts are never read or written.
- `sentiment_trends`: only needed for the daily trend (task 7). The agent writes one aggregate row per source collection and day here.

Until it exists, every route that reaches it answers `409` with `COLLECTION_MISSING` and the collection's name.

## 1. Send the first text and read the result

**Goal.** Send one review to the agent and see the sentiment, score and aspect tags it stores.

**Before you start**

- The extension is installed and enabled in the project, and the `sentiment_scores` collection exists.
- You have an operator token with `PROJECT_EDITOR` or higher in `K9O_OPERATOR_TOKEN`.
- You know `<gateway-url>` and `<project-slug>`.

**Steps**

1. Call `POST /feedback/analyze` with an operator token in the `Authorization: Bearer` header and a JSON body. See [`POST /feedback/analyze`](api-reference.md#post-feedbackanalyze).
2. Put these fields in the body: `source_collection` (1 to 128 characters), `document_id` (1 to 128 characters), `text` (1 to 20,000 characters) and, optionally, `subject_id` (1 to 128 characters) and `metadata` (a JSON object).
3. Read the `200` or `202` answer. Its fields are `classification_id`, `status`, `sentiment`, `score`, `aspect_tags` and `reasoning`, plus `pending_change_id` when `status` is `queued`; the reference describes each.

**Check.** `status` is `stored` (answer `200`), `score is a number from -1 to 1 and `sentiment` agrees with its sign (`positive` is 0 or above, `negative` is 0 or below). Keep `classification_id`: you need it in task 2. If the answer is `202` with `status: "queued"`, a project approval policy holds the record: it is stored when the change named by `pending_change_id` is applied, and a read answers `404` until then. Do not send the call again; that queues a second change.

**When it goes wrong**

- `400` `K9O_VALIDATION_ERROR`: the `error` text names the field. `text` must hold something other than whitespace and at most 20,000 characters.
- `422` `SENTIMENT_ANALYSIS_AGENT_MODEL_OUTPUT_INVALID`: the model's answer failed validation and nothing was stored. Run the call again.
- `409` `COLLECTION_MISSING`: `sentiment_scores` has not been created. An operator creates it in the Console (Data > Collections); see "Create the collections".
- `502` `SENTIMENT_ANALYSIS_AGENT_INFERENCE_FAILED` or `SENTIMENT_ANALYSIS_AGENT_WRITE_FAILED`: the model call or the write failed; run the call again. A write held by an approval policy is not this error: it answers `202` `queued`.

**Next.** Task 2 reads the stored classification.

## 2. Read a stored classification back

**Goal.** Read the classification that task 1 stored.

**Before you start**

- Task 1 gave you a `classification_id`.

**Steps**

1. Open `snippets/illustrative/read-a-classification.sh` and set `classification_id` to the value from task 1.
2. Run it. The curl twin is `snippets/illustrative/read-a-classification.sh`.

`snippets/illustrative/read-a-classification.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Read one stored classification. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_VIEWER or higher).
curl --fail-with-body -sS \
  "<gateway-url>/@<project-slug>/extensions/sentiment-analysis-agent/api/classifications/reviews__rev-1" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}"
```

**Check.** The read answers `200` with the record, including `model` and `analyzed_at`.

**When it goes wrong**

- `404`: check that `classification_id` is the one from the analyze response.
- `502` `SENTIMENT_ANALYSIS_AGENT_READ_FAILED`: run the read again.

**Next.** Task 3 reads the themes across stored classifications.

## 3. Read the themes across stored classifications

**Goal.** See which aspects your texts mention most, and how they feel about each.

**Before you start**

- At least one classification is stored (task 1). Themes need several to be useful.

**Steps**

1. Open `snippets/illustrative/list-themes.sh`. Set `source_collection` to count one collection, or remove it to count all. Set `limit` (1 to 200, default 20).
2. Run it. The curl twin is `snippets/illustrative/list-themes.sh`.

`snippets/illustrative/list-themes.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Rank aspect tags across stored classifications. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_VIEWER or higher).
curl --fail-with-body -sS \
  "<gateway-url>/@<project-slug>/extensions/sentiment-analysis-agent/api/themes?source_collection=reviews&limit=10" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}"
```

**Check.** `items` is sorted by `mention_count`. `scanned` is the number of stored classifications counted, and `truncated` is `false`.

**When it goes wrong**

- `items` is empty: no classification is stored, or `source_collection` matches none. Check the `source_collection` value.
- `truncated` is `true`: 1000 classifications were counted and more exist. Filter with `source_collection`.
- `400` `K9O_VALIDATION_ERROR`: `limit` is not an integer from 1 to 200.

**Next.** Task 4 analyses many texts.

## 4. Analyse many texts in one call

**Goal.** Send up to 25 texts and see which succeeded.

**Before you start**

- An operator token with `PROJECT_EDITOR` or higher.

**Steps**

1. Open `snippets/illustrative/batch-analyze.sh` and replace the placeholders. Put your texts in `items`.
2. Run it. The curl twin is `snippets/illustrative/batch-analyze.sh`.

`snippets/illustrative/batch-analyze.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Analyse several texts in one call. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_EDITOR or higher).
curl --fail-with-body -sS -X POST \
  "<gateway-url>/@<project-slug>/extensions/sentiment-analysis-agent/api/feedback/batch-analyze" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "items": [
      { "source_collection": "reviews", "document_id": "rev-10", "text": "Great pricing and friendly support." },
      { "source_collection": "reviews", "document_id": "rev-11", "text": "Refund took three weeks." },
      { "source_collection": "reviews", "document_id": "rev-12", "text": "Good value." }
    ]
  }'
```

The call answers `200`. Each entry in `results` has `ok`; for an entry with `ok: true`, `status` is `stored` or `queued` (with a `pending_change_id`); for an entry with `ok: false`, `status` is `failed` (with a `code`) or `not_started`.

**Check.** `item_count` equals `succeeded + queued + failed + notStarted`. Each `stored` entry is a classification written to `sentiment_scores`. A `queued` entry is held by a project approval policy and is stored when its change is applied; it is not a failure and is not sent again.

**When it goes wrong**

- A `failed` entry: its `code` says why. Send that text again, alone or in a new batch.
- A `not_started` entry: the call ran out of its 25 s budget. Send those texts again.
- `400` `K9O_VALIDATION_ERROR`: `items` is empty, longer than 25 or holds an invalid entry. The `error` text starts with `items[<index>]:` for an invalid entry, and no text was analysed.

**Next.** Task 5 changes what the agent is told.

## 5. Change what the agent is told about a text

**Goal.** Give the model different input for a text and get a new classification.

**Before you start**

- Task 1 works for you.

The agent's instructions to the model, and the four sentiment labels are fixed. The model is the one the `default_inference_model` install setting names, `phi-3-mini` unless an administrator changes it; no request field changes it. The aspect tags are not drawn from a list you set: the model picks them. What you control is the content of the request:

- `text`: the model sees the first 4000 characters. Put what matters first, or send an excerpt.
- `subject_id`: your id for the person the text is about or from. It is stored with the record as `subject_id` and is not sent to the model. Send the platform end-user id when the person is a platform end user: the erasure hook then deletes the record when that subject is erased. Leave it out when the text is not about a person you can identify.
- `metadata`: every entry is added to the prompt as `key: value`. Use it for facts the text does not carry, for example `{ "stars": 5 }` or `{ "channel": "email" }`.
- `source_collection`: the model is told which collection the text came from. Use a name that describes the text, such as `reviews` or `nps_responses`.

**Steps**

1. In `snippets/illustrative/analyze-a-text.sh` (quoted below; the curl twin is `snippets/illustrative/analyze-a-text.sh`), replace the placeholders and change `text` and `metadata`.
2. Run it again. If `source_collection` and `document_id` are unchanged, the result has the same `classification_id` and replaces the stored classification for that source document.

`snippets/illustrative/analyze-a-text.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Analyse one text. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_EDITOR or higher).
curl --fail-with-body -sS -X POST \
  "<gateway-url>/@<project-slug>/extensions/sentiment-analysis-agent/api/feedback/analyze" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "source_collection": "reviews",
    "document_id": "rev-1",
    "text": "Great pricing and friendly support.",
    "metadata": { "stars": 5 }
  }'
```

**Check.** The new response shows the sentiment, score and tags for the new input. Scores can differ between calls with the same input.

**When it goes wrong**

- The result ignores part of the text: it was beyond the 4000th character. Send the relevant part.
- `400` `K9O_VALIDATION_ERROR`: `metadata` must be an object, and `text` at most 20,000 characters.

**Next.** Task 6 erases a source document's records.

## 6. Erase a source document's classifications

**Goal.** Remove every stored classification of one source document.

**Before you start**

- An operator token with `PROJECT_ADMIN` in `K9O_OPERATOR_TOKEN`.
- You know that this deletes stored records and cannot be undone.

**Steps**

1. Open `snippets/illustrative/erase-a-record.sh`. Set the document id in the path and `source_collection` in the query. Without `source_collection`, the call removes the classifications of every source collection that has a document with this id.
2. Run it. The curl twin is `snippets/illustrative/erase-a-record.sh`.

`snippets/illustrative/erase-a-record.sh`

Illustrative: shows the shape of the call. Replace the placeholders for your project.
```sh
#!/bin/sh
# Remove every stored classification of one source document. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_ADMIN).
curl --fail-with-body -sS -X DELETE \
  "<gateway-url>/@<project-slug>/extensions/sentiment-analysis-agent/api/records/rev-1/classifications?source_collection=reviews" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}"
```

**Check.** `deleted` is the number of records removed. Call the route again: `deleted` is `0` when nothing is left.

**When the platform erases a subject.** The platform calls the agent's erasure hook, `POST /erasure`, which no operator can call. It deletes the records whose `subject_id` equals the subject's platform id and answers with `outcome.deleted`, and `outcome.not_found: 1` when nothing matched. Rows with another id or none stay. If the receipt shows `not_found`, erase them by source document with this route.

**When it goes wrong**

- `409` `SENTIMENT_ANALYSIS_AGENT_ERASE_QUEUED`: a project approval policy queued a deletion, and the erasure is not complete. Approve the queued deletion or lift the policy, then call again. Records already deleted stay deleted.
- `502` `SENTIMENT_ANALYSIS_AGENT_ERASE_FAILED`: the removal stopped part-way, or the set has more than 5,000 records. Call again.
- The classification returns after a `200`: the document was analysed again after the erase. Run the erase again.

**Next.** Task 7 turns on the daily trend. See the [API reference](api-reference.md) for every field and error.

## 7. Turn on the daily sentiment trend

**Goal.** Get one row per source collection each day with the number of stored scores, their mean, the negative percentage and an alert flag.

**Before you start**

- Some classifications are stored (task 1) and the `sentiment_trends` collection exists.
- You are a project administrator who can pass a step-up.

**Steps**

1. In the Console, open the extension's install settings and switch `scheduled_trend_enabled` on. The change asks for a fresh step-up. Optionally set `max_records_scanned`, `min_records`, `negative_share_alert_percent` and `aggregation_window` (days of scores to count, 30 unless changed).
2. Wait for 06:15 UTC. The platform's scheduler calls `POST /schedules/sentiment-trend`; no operator calls it and there is no snippet for it.
3. Open Data > Collections > `sentiment_trends`.

**Check.** There is one row per source collection with `window_end` set to that day. A second run on the same day updates the same rows. A row with `alert: true` has at least `min_records` scores and a negative percentage at or above the alert level; it sends no message, so look at the collection or build your own workflow on it. A row with `truncated: true` was made from the first `max_records_scanned` scores the run was given, because more are stored.

**When it goes wrong**

- No rows after the run: the setting is off, or it could not be read (the run does nothing in both cases), or no scores are stored.
- Some collections are missing from the day's rows: a run writes at most 20 collections and the starting point moves each day; the next days reach the rest.
- The run stops with `409` `COLLECTION_MISSING`: create the collection the response names.

**Turn it off.** Switch `scheduled_trend_enabled` off. Rows already written stay until a project admin removes them.

**Next.** None.
