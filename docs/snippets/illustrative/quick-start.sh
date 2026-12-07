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
