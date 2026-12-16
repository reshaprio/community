#!/usr/bin/env bash
# reShapr proxy -> OTEL collector (OTLP/gRPC traces, plus OTLP metrics and logs).
# Checked against reshaprio/reshapr-helm-charts (proxy chart 0.0.18) and reshaprio/reshapr (proxy):
#  - the chart sets QUARKUS_OTEL_SDK_DISABLED=true in the default "extraEnv" value;
#  - the application (Quarkus, quarkus-opentelemetry) already enables traces, with W3C
#    tracecontext/baggage propagators and a parentbased_always_on sampler: the traceparent
#    sent by agentgateway becomes the parent of reShapr's spans;
#  - spans produced by reShapr: HTTP server span, ToolCallExecutor.execute / executeInternal,
#    ProxyService.doCallBackend (CLIENT span, which propagates traceparent to the backend API).
#
# WARNING: "extraEnv" is a LIST, and a -f values file that redefines it REPLACES the whole list.
# This script reads the release's current values and only replaces the QUARKUS_OTEL_* entries,
# keeping e.g. BACKEND_OAUTH_CLIENT_SECRET if it is passed through extraEnv.
set -euo pipefail

REL=${REL:-reshapr-proxy}
NS=${NS:-reshapr-proxies}
CHART=${CHART:-oci://quay.io/reshapr/reshapr-helm-charts/reshapr-proxy}
VERSION=${VERSION:-0.0.18}
OTLP_ENDPOINT=${OTLP_ENDPOINT:-http://otel-collector.observability.svc.cluster.local:4317}

CUR=$(mktemp); NEW=reshapr-proxy-otel-values.json
helm get values "$REL" -n "$NS" -o json > "$CUR"
# "null" when the release has no user-supplied values
[ "$(cat "$CUR")" = "null" ] && echo '{}' > "$CUR"

jq --arg ep "$OTLP_ENDPOINT" '
  .extraEnv = (((.extraEnv // []) | map(select(.name | startswith("QUARKUS_OTEL_") | not))) + [
    {name: "QUARKUS_OTEL_SDK_DISABLED",           value: "false"},
    {name: "QUARKUS_OTEL_EXPORTER_OTLP_ENDPOINT", value: $ep},
    {name: "QUARKUS_OTEL_EXPORTER_OTLP_PROTOCOL", value: "grpc"},
    {name: "QUARKUS_OTEL_SERVICE_NAME",           value: "reshapr-proxy"},
    {name: "QUARKUS_OTEL_RESOURCE_ATTRIBUTES",    value: "service.namespace=reshapr-proxies,deployment.environment.name=minikube"}
  ])' "$CUR" > "$NEW"
rm -f "$CUR"

echo "== extraEnv to be applied:"; jq '.extraEnv' "$NEW"
# $NEW holds the complete values of the release: no need for --reuse-values.
helm upgrade "$REL" "$CHART" --version "$VERSION" -n "$NS" -f "$NEW"
kubectl -n "$NS" rollout status deploy/"$REL" --timeout=180s

echo "== Variables in the pod:"
kubectl -n "$NS" exec deploy/"$REL" -- env | grep '^QUARKUS_OTEL_' | sort
echo "$NEW contains the release values (possibly secrets): do not commit it."
