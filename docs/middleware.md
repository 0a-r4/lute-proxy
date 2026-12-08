# Middleware

Lute Proxy looks for `middleware.luau` in `./`, `<execDir>/`, `./templates/`, and `<execDir>/templates/`. If missing or invalid, it logs the error and runs in pass-through mode. Restart the server after editing.

Built-in modules available via `require`: `@std/fs`, `@std/json`, `@std/path`, `@std/process`, `@std/luau`, `@lute/net/client`, and `@std/net` (aliased to `@lute/net/client`).

## Hook Interface

Return a table with optional `onRequest` and `onResponse` functions:

```luau
export type HeaderMap = { [string]: string }

export type MiddlewareRequest = {
	method: string,
	url: string,
	headers: HeaderMap, -- normalized to lowercase keys
	body: string?,      -- nil when request body is empty
}

export type MiddlewareResponse = {
	status: number,
	headers: HeaderMap,
	body: string,
}
```

- `onRequest(req: MiddlewareRequest) -> (MiddlewareRequest?, MiddlewareResponse?)`
  - Return `req, nil` to continue forwarding to the upstream server.
  - Return `req, earlyResponse` to short-circuit and return `earlyResponse` immediately without calling upstream.
- `onResponse(req: MiddlewareRequest, res: MiddlewareResponse) -> MiddlewareResponse?`
  - Return the modified `res`, or `nil` to keep the original response.

## Recipes

### 1. Rate Limiting (Early `429`)

```luau
--!strict
local WINDOW_SECONDS = 10
local MAX_REQUESTS = 20

local windowStart = os.time()
local requestCount = 0

local middleware = {}

function middleware.onRequest(req)
	local now = os.time()
	if now - windowStart >= WINDOW_SECONDS then
		windowStart = now
		requestCount = 0
	end

	requestCount += 1
	if requestCount > MAX_REQUESTS then
		return req, {
			status = 429,
			headers = { ["Content-Type"] = "application/json" },
			body = '{"error":"TooManyRequests","message":"Rate limit exceeded"}',
		}
	end

	return req, nil
end

return middleware
```

### 2. Payload Diet

```luau
--!strict
local json = require("@std/json")

local middleware = {}

function middleware.onResponse(req, res)
	if string.find(req.url, "users.roblox.com/v1/users/", 1, true) ~= nil and res.status == 200 then
		local decoded = json.deserialize(res.body)
		local obj = if decoded ~= nil then json.asObject(decoded) else nil
		if obj ~= nil then
			res.body = json.serialize({
				id = obj.id,
				name = obj.name,
				displayName = obj.displayName,
				isBanned = obj.isBanned,
			})
			res.headers["X-Data-Diet"] = "applied"
		end
	end

	return res
end

return middleware
```

### 3. In-Memory TTL Cache

```luau
--!strict
local CACHE_TTL_SECONDS = 60

type CacheEntry = {
	status: number,
	headers: { [string]: string },
	body: string,
	expiresAt: number,
}

local getCache: { [string]: CacheEntry } = {}

local function cloneHeaders(headers: { [string]: string }): { [string]: string }
	local copy: { [string]: string } = {}
	for k, v in headers do
		copy[k] = v
	end
	return copy
end

local middleware = {}

function middleware.onRequest(req)
	if string.upper(req.method) == "GET" then
		local cached = getCache[req.url]
		if cached ~= nil then
			if os.time() < cached.expiresAt then
				local hitHeaders = cloneHeaders(cached.headers)
				hitHeaders["X-Cache"] = "HIT"
				return req, {
					status = cached.status,
					headers = hitHeaders,
					body = cached.body,
				}
			end
			getCache[req.url] = nil
		end
	end

	return req, nil
end

function middleware.onResponse(req, res)
	if string.upper(req.method) == "GET" and res.status == 200 then
		getCache[req.url] = {
			status = res.status,
			headers = cloneHeaders(res.headers),
			body = res.body,
			expiresAt = os.time() + CACHE_TTL_SECONDS,
		}
		res.headers["X-Cache"] = "MISS"
	end

	return res
end

return middleware
```

### 4. Discord Webhook Formatting & Error Logging

```luau
--!strict
local json = require("@std/json")

local middleware = {}

function middleware.onRequest(req)
	if string.find(req.url, "discord.com/api/webhooks/", 1, true) ~= nil and req.body ~= nil then
		local decoded = json.deserialize(req.body)
		local data = if decoded ~= nil then json.asObject(decoded) else nil
		if data ~= nil and data.player ~= nil then
			req.body = json.serialize({
				embeds = {
					{
						title = tostring(data.event or "Game Event"),
						description = string.format("Player: **%s**", tostring(data.player)),
						color = 5814783,
					},
				},
			})
			req.headers["content-type"] = "application/json"
		end
	end

	return req, nil
end

function middleware.onResponse(req, res)
	if res.status >= 400 then
		print(string.format("[middleware] Upstream error %d for %s: %s", res.status, req.url, res.body))
	end

	return res
end

return middleware
```
