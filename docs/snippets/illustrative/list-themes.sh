#!/bin/sh
# Rank aspect tags across stored classifications. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_VIEWER or higher).
curl --fail-with-body -sS \
  "<gateway-url>/@<project-slug>/extensions/sentiment-analysis-agent/api/themes?source_collection=reviews&limit=10" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}"
