# reShapr + agentgateway on Kubernetes

This folder shows how to run [reShapr](https://reshapr.io) behind [agentgateway](https://agentgateway.dev) on Kubernetes. reShapr turns your APIs into MCP servers and runs them; agentgateway is the front door that governs the traffic going to them. The two talk plain MCP over Streamable HTTP, so no specific integration is needed: it is all configuration.

You will find four patterns, each building on the previous one:

| # | Pattern | What you get |
|---|---|---|
| 1 | [Simple MCP exposure](#pattern-1-simple-mcp-exposure) | A reShapr MCP server reachable through agentgateway |
| 2 | [OAuth double validation + elicitation](#pattern-2-oauth-double-validation-and-elicitation) | agentgateway and reShapr both validate the user's token; reShapr gets a separate backend token through OAuth elicitation |
| 3 | [Gateway-only exposure](#pattern-3-gateway-only-exposure) | The reShapr proxy has no Ingress anymore: clients and browsers only talk to agentgateway |
| 4 | [End-to-end tracing](#pattern-4-end-to-end-tracing-with-opentelemetry) | A single OpenTelemetry trace across agentgateway, reShapr and the backend API |

The background and the reasoning behind these patterns are explained in the blog series on [reshapr.io/blog](https://reshapr.io/blog).

```
.
├── keycloak/
│   ├── 3rdparty-realm.json            # realms 3rdparty, clients, users, scopes
│   ├── backend-realm.json             # realms backend, clients, users, scopes
│   └── keycloak.yaml                  # dev-mode Keycloak behind the NGINX ingress (HTTPS)
├── 01-simple-mcp/
│   └── agentgateway.yaml              # AgentgatewayBackend + HTTPRoute
├── 02-oauth-elicitation/
│   ├── agentgateway.yaml              # JWT validation, protected resource metadata, passthrough
│   ├── reshapr.sh                     # elicitation secret, OAuth configuration plan, exposition
│   └── test-mcp.sh                    # step-by-step MCP 2026-07-28 tests with curl + jq
├── 03-gateway-only-exposure/
│   ├── agentgateway-elicitation-route.yaml
│   └── reshapr-proxy-upgrade.sh       # gateway.fqdns + Ingress removal
└── 04-observability/
    ├── otel-stack.yaml                # OTEL Collector + Jaeger
    ├── agentgateway-tracing.yaml      # frontend.tracing policy
    └── reshapr-proxy-otel.sh          # QUARKUS_OTEL_* through Helm, without losing extraEnv
```

## Tested versions

| Component | Version |
|---|---|
| Kubernetes | minikube, NGINX ingress addon |
| agentgateway | v1.8.1 (Kubernetes mode, Gateway API) |
| reShapr | 1.3.0, `reshapr-proxy` Helm chart 0.0.18 |
| Keycloak | 26.4 (`start-dev`) |
| OpenTelemetry Collector | 0.167.0 |
| Jaeger | 2.23.0 |
| MCP protocol | 2026-07-28 (older revisions work too for patterns 1 to 3) |

All examples use these names. Adapt them to your setup:

| Thing | Value in the examples |
|---|---|
| Minikube IP (for `nip.io` host names) | `192.168.49.2` |
| agentgateway Gateway | `agentgateway-proxy` in `agentgateway-system`, reachable at `http://localhost:8080` |
| Namespace for routes and backends | `agentgateway-dev` |
| reShapr proxy Service | `reshapr-proxy.reshapr-proxies:7777` |
| reShapr Exposition paths | `/mcp/reshapr/open-meteo-weather-forecast-api-1-0-default` (pattern 1, default plan), `/mcp/reshapr/open-meteo-weather-forecast-api-1-0-oauth-with-elicitation` (patterns 2 to 4, OAuth plan) |
| Keycloak | `https://keycloak.192.168.49.2.nip.io` (public), `http://keycloak.keycloak:8080` (in-cluster) |

## Installation

### agentgateway

Install agentgateway in Kubernetes mode in the `agentgateway-system` namespace.

The installation commands for minikube (Gateway API CRDs, Helm charts, `Gateway` named `agentgateway-proxy`, port-forward to `http://localhost:8080`) are in [install/agentgateway.md](install/agentgateway.md). For other setups, see the [agentgateway Kubernetes documentation](https://agentgateway.dev/docs/kubernetes/latest/).

> Note: on Kubernetes, agentgateway only routes to MCP servers that already exist on the network (Streamable HTTP or SSE targets). The OpenAPI-to-MCP bridge of the standalone mode is not available through the CRDs. Generating the MCP server is reShapr's job.

### reShapr

Install the reShapr control plane and a proxy (gateway group) with the [reShapr Helm charts](https://github.com/reshaprio/reshapr-helm-charts), then use the CLI to import an API and expose it:

```bash
reshapr login --server <control-plane-url> -k
reshapr import -u https://raw.githubusercontent.com/open-meteo/open-meteo/refs/heads/main/openapi/forecast.yml --backendEndpoint https://api.open-meteo.com
reshapr expo list        # note the Exposition path
```

`--backendEndpoint` creates a default configuration plan and Exposition, which is all pattern 1 needs.

### Keycloak (patterns 2 to 4)

Keycloak plays two roles, in two realms:

- `3rdparty` protects the MCP endpoint. MCP clients get a token there; agentgateway and reShapr both validate it.
- `backend` protects the backend API. reShapr asks the end user to log in there, through an OAuth elicitation, and uses that token to call the API.

You can use those following commands to install Keycloak in your `minikube` cluster, just replace `192.168.49.2` with the output of `minikube ip`.

```bash
kubectl create namespace keycloak
openssl req -x509 -newkey rsa:2048 -nodes -days 365 -keyout kc.key -out kc.crt \
  -subj "/CN=keycloak.192.168.49.2.nip.io" -addext "subjectAltName=DNS:keycloak.192.168.49.2.nip.io"
kubectl -n keycloak create secret tls keycloak-tls --cert=kc.crt --key=kc.key
kubectl apply -f keycloak/keycloak.yaml
```

> **A word on the self-signed certificate.** `KC_HOSTNAME` is fixed, so the `iss` claim is always the public HTTPS URL, even for tokens requested from inside the cluster. All in-cluster calls (JWKS, token endpoint) go through the plain HTTP Service instead, so neither agentgateway nor the Java-based reShapr proxy has to trust `kc.crt`. Only the browser does.

Once Keycloak is ready, open your browser on https://keycloak.192.168.49.2.nip.io, accept the self-signed certificate and import the `keycloak/3rdparty-realm.json` and `keycloak/backend-realm.json` realms.

* **3rdparty** realm defines the `mcp-client` client and a test user `laurent/laurent`.
* **backend** realm defaines the `reshapr-proxy` client and a test user `backend-user/backend-user`. It also configures redirect URIs: `https://mcp.192.168.49.2.nip.io` for pattern 2 and `http://localhost:8080` for pattern 3. You may need to adapt those depending on `minikube ip` command result and your local port agentgateway is exposed on.


## Pattern 1: simple MCP exposure

```mermaid
flowchart LR
  C[MCP client] -->|http://localhost:8080/mcp-open-meteo| AG[agentgateway]
  AG -->|Streamable HTTP<br/>reshapr-proxy.reshapr-proxies:7777| RP[reShapr proxy]
  RP --> API[api.open-meteo.com]
```

```bash
kubectl create namespace agentgateway-dev
kubectl apply -f 01-simple-mcp/agentgateway.yaml
```

An `AgentgatewayBackend` declares the reShapr Exposition as a static MCP target, and an `HTTPRoute` publishes it under `/mcp-open-meteo`. Point any MCP client (for instance MCP Inspector) at `http://localhost:8080/mcp-open-meteo`.

> [!TIP]
> the important/interesting part here is the definition of the `reshapr-open-meteo` target in the `AgentgatewayBackend`: we target the `reshapr-proxy`using ints internal address and port + the path provided by Reshapr when creating the MCP Server.

```yaml
- name: reshapr-open-meteo
  static:
    host: reshapr-proxy.reshapr-proxies.svc.cluster.local
    port: 7777
    path: /mcp/reshapr/open-meteo-weather-forecast-api-1-0-default
    protocol: StreamableHTTP
```

## Pattern 2: OAuth double validation and elicitation

```mermaid
sequenceDiagram
  autonumber
  participant C as MCP client
  participant KC as Keycloak
  participant AG as agentgateway
  participant RP as reShapr proxy
  participant API as Backend API
  C->>AG: MCP request (no token)
  AG-->>C: 401 + resource_metadata
  C->>KC: OAuth code flow + PKCE (realm 3rdparty)
  KC-->>C: access token (aud = MCP resource, scope mcp:invoke)
  C->>AG: tools/call + Bearer token
  AG->>AG: validate token (1st check)
  AG->>RP: same request + same token (passthrough)
  RP->>RP: validate token again (2nd check, zero trust)
  RP-->>C: input_required: open elicitation URL
  C->>KC: user logs in (realm backend) via reShapr's elicitation page
  KC->>RP: callback with code, exchanged for a backend token
  C->>AG: tools/call retry (inputResponses + requestState)
  AG->>RP: retry
  RP->>API: call with backend token
  API-->>C: result
```

Start creating an Elicitation secret on Reshapr so that it will be able to start an OAuth flow on the **backend** realm when needed:

```bash
reshapr secret create-elicitation backend-oauth \
  --oauth2ClientID 'reshapr-proxy' \
  --oauth2ClientSecret '4JKqglcdCa0tzLCJc1rzNhdOwqw5N2De' \
  --oauth2AuthorizationEndpoint 'https://keycloak.192.168.49.2.nip.io/realms/backend/protocol/openid-connect/auth' \
  --oauth2TokenEndpoint 'http://keycloak.keycloak.svc.cluster.local:8080/realms/backend/protocol/openid-connect/token'
```

> `oauth2ClientSecret` is defined directly into the `backend-realm.json` configuration file and reused for commdity here. In a real-world production environment, we would rather use an environment variable ref that would have been injected from a Kubernetes Secret into the `reshapr-proxy`.

Then create a ConfigurationPlan named `oauth-with-elicitation` that uses the **3rdparty** realm to secure its MCP Endpoint access + the Elicitation secret to provide to the backend endpoint:

```bash
export SERVICE_ID="$(reshapr service list -o json | jq -er 'first(.[]) | .id')"
export SECRET_ID="$(reshapr secret list -o json | jq -er 'first(.[]) | .id')"
reshapr config create-oauth 'oauth-with-elicitation' \
  --serviceId "${SERVICE_ID}" \
  --backendEndpoint "https://api.open-meteo.com" \
  --oauth2AuthorizationServers '["https://keycloak.192.168.49.2.nip.io/realms/3rdparty"]' \
  --oauth2jwksUri 'http://keycloak.keycloak.svc.cluster.local:8080/realms/3rdparty/protocol/openid-connect/certs' \
  --oauth2Scopes '["openid", "profile"]' \
  --oauth2DisableAudienceValidation \
  --backendSecret "${SECRET_ID}"

export CONFIG_ID="$(reshapr config list -o json | jq -er --arg name 'oauth-with-elicitation' 'first(.[] | select(.name == $name) | .id)')"
reshapr expo create --configuration "${CONFIG_ID}" --gateway-group 1
```

This exposes a new MCP Server on the `reshapr-proxy` under the `/mcp/reshapr/open-meteo-weather-forecast-api-1-0-oauth-with-elicitation` path, next to the default one of pattern 1.

Finally, create the `AgentgatewayBackend`, `HTTPRoute` and `AgentgatewayPolicy` that reaches the Reshapr endpoint and applies the OAuth checks policy.

```bash
kubectl apply -f 02-oauth-elicitation/agentgateway.yaml
```

What happens:

- **agentgateway** validates the `3rdparty` token with a `jwtAuthentication` policy on the route, fetching the JWKS from the in-cluster Keycloak Service. With `jwtAuthentication.mcp`, it also answers `/.well-known/oauth-protected-resource/mcp-open-meteo` itself (that request never reaches reShapr), so MCP clients discover Keycloak as their authorization server.
- **The token is forwarded.** The JWT policy strips the `Authorization` header after validation; use `preserveToken: true` on the policy.
- **reShapr validates the same token again** with an OAuth configuration plan. For simplicity purpose on the Keycloak configuration, we put `--oauth2DisableAudienceValidation` put if we had configured our token to carry audiences, we may have set `--oauth2StaticAudiences` to accept the agentgateway resource URL instead.
- **reShapr obtains a backend token** with an elicitation secret: the authorization endpoint is Keycloak's public URL (opened by the user's browser), the token endpoint is the in-cluster Service (called by the proxy).

### Testing

```bash
source 02-oauth-elicitation/test-mcp.sh
step1        # 401 + WWW-Authenticate from agentgateway
step2        # protected resource metadata
step4        # get a token for mcp-user
step5        # server/discover: both validations pass
step6        # tools/list
step7 get_v1_forecast '{"latitude":48.85,"longitude":2.35}'   # prints the elicitation URL
#   open it, log in as backend-user, then:
step8 get_v1_forecast '{"latitude":48.85,"longitude":2.35}'   # retry, returns the forecast
step9        # tampered token: rejected by agentgateway
step11       # how to prove that reShapr really validates the token too
```

Use `TARGET=$RESHAPR_DIRECT` (and `CURL_EXTRA=-k` for the self-signed Ingress) to bypass agentgateway and test reShapr alone.

### Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `Account is not fully set up` when getting a token | Since Keycloak 24 the user profile requires email, first and last name. `configure-realms.sh` sets them; fix existing users in the admin console. |
| `PKIX path building failed` in the reShapr proxy logs | The proxy calls a Keycloak HTTPS URL with a self-signed certificate. Use the in-cluster HTTP Service for the JWKS and the token endpoint. |
| `Invalid OAuth2 token received: Expired JWT` on the retry | The `3rdparty` token expired between the first call and the retry (Keycloak's default is 5 minutes). Get a new token or raise `accessTokenLifespan`. |
| `invalid_client_credentials` in Keycloak, `token endpoint returned error 401` in reShapr | The client secret seen by the proxy is wrong, often a trailing newline in the Kubernetes Secret. Recreate it with `--from-literal` and restart the proxy. |
| `serverInfo` is `null` through agentgateway | In MCP 2026-07-28 it lives in `result._meta["io.modelcontextprotocol/serverInfo"]`; agentgateway rebuilds the `server/discover` result and drops a top-level `serverInfo`. |

## Pattern 3: gateway-only exposure

In pattern 2, the reShapr proxy still needs a public Ingress, because the user's browser must reach its elicitation pages (`/elicitation/form`, `/elicitation/callback`). Those are plain HTTP pages, so agentgateway can route them too.

```mermaid
flowchart LR
  C[MCP client] -->|/mcp-open-meteo<br/>JWT validated| AG[agentgateway]
  B[User's browser] -->|/elicitation/*<br/>no JWT policy| AG
  B -->|login| KC[Keycloak]
  AG --> RP[reShapr proxy<br/>no Ingress]
  RP --> API[Backend API]
```

```bash
kubectl apply -f 03-gateway-only-exposure/agentgateway-elicitation-route.yaml
bash 03-gateway-only-exposure/reshapr-proxy-upgrade.sh
```

- The `/elicitation/` route is **separate** from the MCP route, so the JWT policy does not apply to it: the browser has no bearer token on those pages. reShapr protects its callback with a signed `state`.
- `gateway.fqdns=localhost:8080` makes the reShapr proxy build elicitation URLs that point to agentgateway; `ingress.enabled=false` removes its Ingress.
- In Keycloak's `backend` realm, the `reshapr-proxy` client must allow `http://localhost:8080/elicitation/callback*` as redirect URI (the default of `configure-realms.sh`).

Clients now only know `http://localhost:8080`; only the IdP remains exposed, which is expected. `step10` of the test script no longer applies.

## Pattern 4: end-to-end tracing with OpenTelemetry

```mermaid
flowchart LR
  C[MCP client] --> AG[agentgateway]
  AG -->|traceparent| RP[reShapr proxy]
  RP -->|traceparent| API[api.open-meteo.com]
  AG -->|OTLP/HTTP 4318| COL[OTEL Collector]
  RP -->|OTLP/gRPC 4317| COL
  COL --> J[Jaeger UI :16686]
```

Install an OpenTelemetry stack (Collector + Jaeger) in the `observability` namespace, create a new `AgentgatewayPolicy` to enable OTEL tracing on the `agentgateway-proxy` and update the `reshpar-proxy` deployment to connect to the collector: 

```bash
kubectl apply -f 04-observability/otel-stack.yaml
kubectl -n observability rollout status deploy/jaeger deploy/otel-collector
kubectl -n observability port-forward svc/jaeger 16686:16686 &
kubectl apply -f 04-observability/agentgateway-tracing.yaml
bash 04-observability/reshapr-proxy-otel.sh
```

- **agentgateway**: a `frontend.tracing` policy on the Gateway. `randomSampling: "true"` is required, otherwise requests that arrive without a `traceparent` (MCP Inspector, most MCP clients) are not traced. For each MCP call, agentgateway creates an outgoing span and injects its `traceparent` into the request to reShapr.
- **reShapr proxy**: OpenTelemetry is built in (Quarkus) but disabled by default in the Helm chart. The script sets the `QUARKUS_OTEL_*` variables while keeping the other `extraEnv` entries, because a values file would replace the whole list.
- **Collector**: the single entry point. Switching from Jaeger to Tempo, Grafana or a SaaS backend later does not touch agentgateway or reShapr.

Point any MCP client (for instance MCP Inspector) at `http://localhost:8080/mcp-open-meteo` and call the `get_v1_forecast` tool a bunch of time. This is the expected result, one trace with two services:

```
agentgateway    tools/call
agentgateway      tools/call <target>_<tool>
reshapr-proxy       POST /mcp/{organizationId}/{expositionName}
reshapr-proxy         ToolCallExecutor.execute
reshapr-proxy           ProxyService.doCallBackend   -> api.open-meteo.com
```

In our lab, a `get_v1_forecast` call took 85 ms end to end, 81.5 ms of which were spent in the call to Open-Meteo.

With the elicitation flow, the first `tools/call` and its retry would be two HTTP requests, hence two traces unless the client sends a `traceparent`; `otel2b` reuses the trace id of `otel2` to group them.

| Symptom | Check |
|---|---|
| No `agentgateway` trace | Policy status (`kubectl -n agentgateway-system get agentgatewaypolicy otel-tracing -o yaml`), `randomSampling` set |
| No `reshapr-proxy` trace | `kubectl -n reshapr-proxies exec deploy/reshapr-proxy -- env \| grep QUARKUS_OTEL`, proxy logs |
| Two traces instead of one | The request did not go through the MCP target of agentgateway (direct access to the Exposition) |

## Going further

- Production sampling: `randomSampling: "0.1"` on agentgateway, and keep reShapr's parent-based sampler so it follows agentgateway's decision.
- Require a logged-in user on the elicitation pages with agentgateway's `traffic.oidc` policy on the `/elicitation/` route (not tested here).
- Aggregate several reShapr Expositions, or reShapr and third-party MCP servers, behind one agentgateway route with multiple `targets`.

## Contributing

Found a problem or tested another version? Open an issue or a pull request on [reshaprio/community](https://github.com/reshaprio/community).
