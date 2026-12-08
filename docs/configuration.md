# Configuration

Lute Proxy searches for `config.toml` in this order:

1. `./config.toml` (current working directory)
2. `<execDir>/config.toml` (next to the binary)
3. `./templates/config.toml`
4. `<execDir>/templates/config.toml`

Restart the server after modifying `config.toml`.

## `config.toml` Keys

| Key | Type | Required | Behavior |
| :--- | :--- | :--- | :--- |
| `port` | `number` | Yes | Port to listen on (`1` to `65535`). Bound to `0.0.0.0`. |
| `auth_token` | `string` | Yes | Non-empty secret token matched against the `X-Proxy-Auth` request header. |
| `allowed_hosts` | `string[]` | Yes | Exact host whitelist (case-insensitive). Do not include schemes or ports. Subdomains and wildcards are not matched automatically. |
| `[inject_headers."<host>"]` | `table` | No | Key-value string headers injected into outbound requests for `<host>` (case-insensitive). Overwrites client-supplied headers with the same name. |

## Example `config.toml`

```toml
port = 8080
auth_token = "change-me-to-a-strong-secret-token"

allowed_hosts = [
    "httpbin.org",
    "discord.com",
    "api.openai.com",
    "users.roblox.com",
]

[inject_headers."api.openai.com"]
Authorization = "Bearer sk-your-openai-api-key"

[inject_headers."discord.com"]
Authorization = "Bot your-discord-bot-token"

[inject_headers."httpbin.org"]
X-Injected-By = "lute-proxy"
```
