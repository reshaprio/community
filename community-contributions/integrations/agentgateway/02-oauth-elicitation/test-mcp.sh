#!/usr/bin/env bash
# Step-by-step test procedure (copy and paste one block at a time rather than running everything at once).
set -u
AG=http://localhost:8080/mcp-open-meteo-oauth-elicitation
KC=https://keycloak.192.168.49.2.nip.io
# Direct access to the reShapr Exposition (pattern 2 only, through the reShapr Ingress)
RESHAPR_DIRECT=https://mcp.192.168.49.2.nip.io/mcp/reshapr/open-meteo-weather-forecast-api-1-0-oauth-with-elicitation
INIT='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"curl","version":"0"}}}'
PV=2026-07-28
# Client capabilities: URL-mode elicitation (required for Reshapr OAuth elicitation)
CAPS='{"elicitation":{"url":{}}}'
TOKEN="${TOKEN:-}"
# Target of steps 1 and 5 to 9: agentgateway by default. To bypass agentgateway:
#   TARGET=$RESHAPR_DIREC T ; CURL_EXTRA="--cacert /path/to/ingress-ca.crt"   (or CURL_EXTRA=-k)
TARGET="${TARGET:-$AG}" 

# Builds the required 2026-07-28 params._meta and merges the provided params.
# Usage: body <id> <method> [params-json]
body() {
  jq -cn --argjson id "$1" --arg m "$2" --argjson p "${3:-{\}}" --arg pv "$PV" --argjson caps "$CAPS" '
    {jsonrpc:"2.0", id:$id, method:$m,
     params: ($p + {_meta: {
       "io.modelcontextprotocol/protocolVersion": $pv,
       "io.modelcontextprotocol/clientInfo": {name:"agw-reshapr-check", version:"0.1.0"},
       "io.modelcontextprotocol/clientCapabilities": $caps }})}'
}

# Usage: mcp <url> <id> <method> [params-json] [curl-opts...]
# Adds MCP-Protocol-Version, Mcp-Method and, for tools/call | resources/read | prompts/get, Mcp-Name.
mcp() {
  local url=$1 id=$2 m=$3 p=${4:-'{}'}; shift 4 2>/dev/null || shift $#
  local hdr=(-H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream'
             -H "MCP-Protocol-Version: $PV" -H "Mcp-Method: $m")
  case $m in
    tools/call|prompts/get) hdr+=(-H "Mcp-Name: $(jq -r .name <<<"$p")");;
    resources/read)         hdr+=(-H "Mcp-Name: $(jq -r .uri <<<"$p")");;
  esac
  [ -n "$TOKEN" ] && hdr+=(-H "Authorization: Bearer $TOKEN")
  curl -sk "${hdr[@]}" "$@" -d "$(body "$id" "$m" "$p")" "$url"
}
# Extracts JSON from an application/json or SSE response (last data: line)
json() { sed -n 's/^data: //p; /^{/p' | tail -1; }

step1() { echo "== 1. No token: 401 from agentgateway + WWW-Authenticate resource_metadata"
  TOKEN= mcp $TARGET 1 server/discover '{}' -o /dev/null -D - | grep -iE '^HTTP|www-authenticate'; }

step2() { echo "== 2. Metadonnees de ressource protegee (servies par AgentGateway)"
  curl -s http://localhost:8080/.well-known/oauth-protected-resource/mcp-open-meteo-oauth-elicitation | jq .; }

step3() { echo "== 3. CORS on Keycloak discovery (browser-based MCP clients)"
  curl -sk -o /dev/null -D - -H 'Origin: http://localhost:6274' \
    $KC/realms/3rdparty/.well-known/openid-configuration | grep -iE '^HTTP|access-control-allow-origin'; }

step4() { echo "== 4. Test token (password grant, enabled on mcp-client for testing only)"
  local PW; read -r -s -p 'Password of laurent (realm 3rdparty) : ' PW; echo
  TOKEN=$(curl -sk $KC/realms/3rdparty/protocol/openid-connect/token \
    --data-urlencode grant_type=password --data-urlencode client_id=mcp-client \
    --data-urlencode username=laurent --data-urlencode "password=$PW" \
    --data-urlencode 'scope=openid' | jq -r .access_token)
  export TOKEN
  cut -d. -f2 <<<"$TOKEN" | tr '_-' '/+' | base64 -d 2>/dev/null | jq '{iss,aud,scope,sub,azp,exp}'
  # Expected: aud contains http://localhost:8080/mcp-open-meteo, scope contains mcp:invoke
  # Expected: aud is empty and scope contains openid
}

step5() { echo "== 5. server/discover through agentgateway: both validations pass"
  mcp $TARGET 2 server/discover '{}' -D /dev/stderr | json | jq '.result.supportedVersions,
      {serverInfo_meta: .result._meta["io.modelcontextprotocol/serverInfo"], serverInfo_toplevel: .result.serverInfo}'
  echo "-- No Mcp-Session-Id expected on 2026-07-28 (see headers above)"; }

step6() { echo "== 6. tools/list through agentgateway"
  mcp $TARGET 3 tools/list '{}' | json | jq -r '.result.tools[] | "\(.name)\t\(.description // "" | .[0:80])"'; }

# Usage: step7 <tool> '<arguments-json>'   e.g.: step7 get_v1_forecast '{"latitude":48.85,"longitude":2.35}'
step7() { echo "== 7. tools/call through agentgateway (first attempt: backend elicitation expected)"
  local tool=$1 args=${2:-'{}'}
  R=$(mcp $TARGET 4 tools/call "$(jq -cn --arg n "$tool" --argjson a "$args" '{name:$n, arguments:$a}')" | json)
  jq . <<<"$R"
  if [ "$(jq -r .result.resultType <<<"$R")" = input_required ]; then
    jq -r '.result.inputRequests[] | select(.params.mode=="url") | "Ouvrir dans le navigateur : \(.params.url)"' <<<"$R"
    echo "Se connecter en backend-user (realm backend), puis lancer : step8 $tool '$args'"
  fi; }

# MRTR retry: same params + inputResponses (accept for each elicitation) + requestState returned unchanged
step8() { echo "== 8. tools/call retry with inputResponses + requestState"
  local tool=$1 args=${2:-'{}'}
  local p; p=$(jq -c --arg n "$tool" --argjson a "$args" '
    {name:$n, arguments:$a,
     inputResponses: (.result.inputRequests | with_entries(.value = {action:"accept"})),
     requestState: .result.requestState}' <<<"$R")
  mcp $TARGET 5 tools/call "$p" | json | jq .; }

step9() { echo "== 9. Tampered token: 401 from agentgateway (reShapr never called)"
  TOKEN="${TOKEN%?}x" mcp $TARGET 6 server/discover '{}' -o /dev/null -w '%{http_code}\n'; }

step10() { echo "== 10. Zero trust (pattern 2): reShapr called directly -> 401 without token, 200 with token"
  TOKEN= mcp $RESHAPR_DIRECT 7 server/discover '{}' -k -o /dev/null -w '%{http_code}\n'
  mcp $RESHAPR_DIRECT 8 server/discover '{}' -k -o /dev/null -w '%{http_code}\n'; }

step11() { echo "== 11. Proof of the second validation: remove policies.preserveToken from the backend,"
  echo "   re-run step5: the error must now come from reShapr (missing token). Put passthrough back afterwards."; }

echo "Functions loaded: step1 .. step11 (step7/step8 take <tool> '<arguments-json>')."