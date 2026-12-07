#!/bin/sh
# Remove every stored classification of one source document. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_ADMIN).
curl --fail-with-body -sS -X DELETE \
  "<gateway-url>/@<project-slug>/extensions/sentiment-analysis-agent/api/records/rev-1/classifications?source_collection=reviews" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}"
