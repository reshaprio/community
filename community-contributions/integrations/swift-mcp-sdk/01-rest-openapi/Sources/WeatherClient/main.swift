import Foundation
import MCP

// Endpoint printed by `import.sh`, or passed as the first argument.
let defaultEndpoint = "http://localhost:7777/mcp/reshapr/open-meteo-weather-forecast-api-1-0-default"
let endpoint = URL(string: CommandLine.arguments.dropFirst().first ?? defaultEndpoint)!

let client = Client(name: "weather-swift-client", version: "1.0.0")
let connection = try await client.connect(transport: HTTPClientTransport(endpoint: endpoint))
print("Connected to \(connection.serverInfo?.name ?? "?") using \(connection.protocolVersion)")

let tools = try await client.listTools().tools
print("Tools:", tools.map(\.name).joined(separator: ", "))

let result = try await client.callTool(
    name: "get_v1_forecast",
    arguments: ["latitude": 48.8566, "longitude": 2.3522, "current": ["temperature_2m", "wind_speed_10m"]])
for text in result.content.compactMap(\.textValue) { print(text) }

await client.disconnect()
