#!/usr/bin/env bash
# Expose two operations of the public GitHub GraphQL schema as MCP tools on a local reShapr.
# GraphQL imports need a service name (--sn) and version (--sv). --io keeps only the listed operations.
set -euo pipefail

reshapr import \
  -u https://docs.github.com/public/fpt/schema.docs.graphql \
  --sn 'GitHub GraphQL' --sv '1.0' \
  --be https://api.github.com/graphql \
  --io '["repository","viewer"]'
