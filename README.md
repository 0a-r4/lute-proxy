# Lute Proxy

> **Beta:** This project is currently in beta. Features, configuration, and behavior may change before `v1.0.0`.

Single-binary API proxy powered by Lute for secret injection, host whitelisting, and Luau middleware.

## Features

- **Luau Middleware:** Write custom caching, rate limiting, and payload shaping hooks in pure Luau without learning a separate backend language.
- **Zero-Dependency Single Binary:** No Node.js or package installations. Drop the compiled executable alongside `config.toml` and run immediately.
- **Ultra-Lightweight Footprint:** Powered by the C++ Lute runtime with minimal RAM and CPU usage, ideal for free or low-tier cloud hosts.

## Installation

Download the `.zip` archive for your OS from [GitHub Releases](https://github.com/0a-r4/lute-proxy/releases) and extract it.

Or build from source with [Rokit](https://github.com/rojo-rbx/rokit):

```bash
rokit install && lute compile src/main.luau --output dist/lute-proxy
```

On Windows (PowerShell):

```powershell
rokit install; lute compile src/main.luau --output dist/lute-proxy.exe
```

## Quick Start

1. Edit `config.toml` to set your `auth_token` and `allowed_hosts`.
2. Run the binary:

```bash
./lute-proxy        # Linux / macOS
.\lute-proxy.exe    # Windows
```

3. Verify the server is listening:

```bash
curl http://localhost:8080/health
# {"status":"ok"}
```

Full guides, middleware recipes, and Roblox integration are available in the **[Documentation](https://0a-r4.github.io/lute-proxy/)**.
