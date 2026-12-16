#!/usr/bin/env bash
# Pattern 3, reShapr side: make the proxy announce agentgateway's public address, so the
# elicitation URL returned to the MCP client (inputRequests[].params.url) and the OAuth
# redirect_uri point to agentgateway, then remove the proxy's Ingress.
# Value names from the reshapr-proxy Helm chart (gateway.fqdns, ingress.enabled).
set -euo pipefail
REL=${REL:-reshapr-proxy}
NS=${NS:-reshapr-proxies}
CHART=${CHART:-oci://quay.io/reshapr/reshapr-helm-charts/reshapr-proxy}
VERSION=${VERSION:-0.0.18}
PUBLIC_ADDRESS=${PUBLIC_ADDRESS:-localhost:8080}

# During a transition you can announce both addresses: escape the comma for --set,
#   --set gateway.fqdns='localhost:8080\,mcp.192.168.49.2.nip.io'
helm upgrade "$REL" "$CHART" --version "$VERSION" -n "$NS" \
  --reuse-values \
  --set gateway.fqdns="$PUBLIC_ADDRESS" \
  --set ingress.enabled=false
kubectl -n "$NS" rollout status deploy/"$REL" --timeout=180s
kubectl -n "$NS" exec deploy/"$REL" -- printenv RESHAPR_GATEWAY_FQDNS

# Keycloak, realm backend: the reshapr-proxy client must now accept
#   redirect URI  http://localhost:8080/elicitation/callback*
#   web origin    http://localhost:8080
# (this is the default of keycloak/configure-realms.sh, ELICITATION_ORIGIN=http://localhost:8080)