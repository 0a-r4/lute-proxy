--!strict
-- lute-proxy Custom Middleware Module
-- Place custom request/response logic here.
-- Restart the proxy server after editing this file.

local json = require("@std/json")

export type HeaderMap = { [string]: string }

export type MiddlewareRequest = {
	method: string,
	url: string,
	headers: HeaderMap,
	body: string?,
}

export type MiddlewareResponse = {
	status: number,
	headers: HeaderMap,
	body: string,
}

type CacheEntry = {
	status: number,
	headers: HeaderMap,
	body: string,
	expiresAt: number,
}

local middleware = {}

-- Example 1: In-memory GET response cache (TTL: 60 seconds, os.time() based)
local CACHE_TTL_SECONDS = 60
local getCache: { [string]: CacheEntry } = {}

local function cloneHeaders(headers: HeaderMap): HeaderMap
	local copy: HeaderMap = {}
	for k, v in headers do
		copy[k] = v
	end
	return copy
end

-- Pre-request hook:
-- Return (modifiedReq, nil) to continue forwarding,
-- or (req, earlyResponse) to short-circuit and respond immediately.
function middleware.onRequest(req: MiddlewareRequest): (MiddlewareRequest?, MiddlewareResponse?)
	-- [Example 1] In-memory GET cache lookup (Short-circuit on HIT)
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
			else
				-- Expired entry
				getCache[req.url] = nil
			end
		end
	end

	return req, nil
end

-- Post-response hook:
-- Inspect or transform the upstream response before sending it back to Roblox.
function middleware.onResponse(req: MiddlewareRequest, res: MiddlewareResponse): MiddlewareResponse?
	-- [Example 1] Store successful GET responses in memory cache
	if string.upper(req.method) == "GET" and res.status == 200 then
		getCache[req.url] = {
			status = res.status,
			headers = cloneHeaders(res.headers),
			body = res.body,
			expiresAt = os.time() + CACHE_TTL_SECONDS,
		}
		res.headers["X-Cache"] = "MISS"
	end

	-- [Example 2] JSON response data diet (reduce payload size for Roblox HttpService)
	-- Uncomment and customize the URL pattern below for your target API:
	--[[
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
	]]

	-- Keep @std/json referenced for strict type-checkers when Example 2 is commented out
	local _ = json

	return res
end

return middleware
