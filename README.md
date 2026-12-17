# MinecraftServerKit

A Swift Package for querying Minecraft Java Edition server status and resolving server addresses with Foundation and Network. This package is used by [Swift Craft Launcher](https://github.com/suhang12332/Swift-Craft-Launcher).

## Features

- Minecraft Server List Ping protocol support
- Server address parsing with optional `:port`
- SRV record lookup via `dig` when no explicit port is provided
- Codable server status models with MOTD plain-text formatting
- No launcher-specific dependencies

## Entry Points

- `NetworkUtils`: resolves server addresses and checks connection status
- `ResolvedServerAddress`: resolved target address, port, and original input
- `ServerConnectionStatus`: connection state and query result
- `MinecraftServerInfo`: version, players, description, favicon, and mod information
