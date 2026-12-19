# reShapr + the MCP Swift SDK

> 🚀 **Community-Driven Effort**
> This folder is maintained by **community contributors**, not the core reShapr maintainers. It is best-effort and not officially supported.

This folder shows a Swift app calling a [reShapr](https://reshapr.io) MCP server with the official [MCP Swift SDK](https://github.com/modelcontextprotocol/swift-sdk) 1.0. The SDK is the client library inside your app. reShapr is the runtime that turns an existing API contract into MCP tools. Both speak plain MCP over Streamable HTTP, so there is no specific integration: the Swift client only needs an endpoint URL.

The background is explained in the blog post [reShapr and the MCP Swift SDK](https://reshapr.io/blog/swift-sdk-and-reshapr).

| # | Example | What it shows |
|---|---|---|
| 1 | [REST (OpenAPI)](01-rest-openapi) | Import the Open-Meteo OpenAPI contract, then list and call the generated tool from Swift |
| 2 | [GraphQL](02-graphql) | Import the GitHub GraphQL schema by URL, keep two operations, list the tools from the same Swift client with a different endpoint |

```
.
├── 01-rest-openapi/
│   ├── import.sh                      # reshapr import of the Open-Meteo OpenAPI contract
│   ├── Package.swift
│   └── Sources/WeatherClient/main.swift
└── 02-graphql/
    ├── import.sh                      # reshapr import of the GitHub GraphQL schema, with --io
    ├── Package.swift
    └── Sources/GraphQLClient/main.swift
```

## Tested versions

| Component | Version |
|---|---|
| reShapr | 1.3.0 (local stack, Docker engine) |
| MCP Swift SDK | 1.0.0 |
| Swift | 6.4.4 (the SDK needs 6.2.3 or later, Xcode 26.2) |
| Platform | macOS 15 or later (iOS 18 or later in `Package.swift`) |
| MCP protocol | 2026-07-28 |

## Prerequisites

- A local reShapr, started with the [CLI](https://reshapr.io/docs/references/cli-commands) (`npm install -g @reshapr/reshapr-cli`).
- Swift 6.2.3 or later.

```bash
reshapr run -r 1.3.0
reshapr login -u admin -s http://localhost:5555     # default local password: password
```

## Example 1: REST (OpenAPI)

```bash
cd 01-rest-openapi
./import.sh
swift run WeatherClient
```

`import.sh` creates a Service, a default Configuration Plan and an Exposition, and prints the endpoint. The client defaults to `http://localhost:7777/mcp/reshapr/open-meteo-weather-forecast-api-1-0-default`. Pass another endpoint as the first argument: `swift run WeatherClient <endpoint>`.

Output (the JSON is shortened):

```text
Connected to Open-Meteo Weather Forecast API MCP server using 2026-07-28
Tools: get_v1_forecast
{"latitude":48.853382,"longitude":2.355208, ...
```

## Example 2: GraphQL

```bash
cd 02-graphql
./import.sh
swift run GraphQLClient
```

The client is the same as in example 1. Only the endpoint changed, and it only lists the tools:

```text
Connected to GitHub GraphQL MCP server using 2026-07-28
Tools: 2 ["repository", "viewer"]
```

GraphQL imports need `--sn` (service name) and `--sv` (service version). `--io '["repository","viewer"]'` keeps two operations: an unfiltered GitHub GraphQL schema becomes 308 tools, which is a lot of context for an AI assistant. This example does not call the GitHub API, which would need a backend secret.

## Gotchas

- **Re-running an import** for the same Service name and version can fail. Delete the Service first (`reshapr service delete <id>`) or change `--sv`.
- **Endpoints** have two forms: `/mcp/<ExpositionID>` and `/mcp/<organization>/<exposition-name>`. The name comes from the Service name and version, so a different `--sv` gives a different path.
- **Plain HTTP** to `localhost` is fine for this local test. Use HTTPS for a real deployment.
- **OAuth, API keys and elicitation** are not covered here. The SDK supports a `requestModifier` for headers and an `authorizer` for OAuth. See the [reShapr security docs](https://reshapr.io/docs/how-to-guides/security/oauth) and the blog post.
- **GraphQL, gRPC and event streams** use the same client. Only the REST and GraphQL imports were run for this folder.
