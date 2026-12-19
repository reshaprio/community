import Foundation
import MCP

// Same client as 01-rest-openapi: only the endpoint changes. It lists the tools and calls none.
let defaultEndpoint = "http://localhost:7777/mcp/reshapr/github-graphql-1-0-default"
let endpoint = URL(string: CommandLine.arguments.dropFirst().first ?? defaultEndpoint)!

let client = Client(name: "graphql-swift-client", version: "1.0.0")
let connection = try await client.connect(transport: HTTPClientTransport(endpoint: endpoint))
print("Connected to \(connection.serverInfo?.name ?? "?") using \(connection.protocolVersion)")

let tools = try await client.listTools().tools
print("Tools: \(tools.count)", tools.map(\.name))

await client.disconnect()
