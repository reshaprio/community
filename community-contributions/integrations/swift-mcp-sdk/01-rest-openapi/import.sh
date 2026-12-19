#!/usr/bin/env bash
# Expose the public Open-Meteo REST API (OpenAPI) as an MCP server on a local reShapr.
set -euo pipefail

reshapr import \
  -u https://raw.githubusercontent.com/open-meteo/open-meteo/1.5.6/openapi/forecast.yml \
  --be https://api.open-meteo.com
