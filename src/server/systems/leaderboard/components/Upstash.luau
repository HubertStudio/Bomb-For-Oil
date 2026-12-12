--!nonstrict

--[=[
	Upstash Redis, over its REST API: the only way a Roblox server can reach it,
	one HTTPS request per call, carrying the token from the experience's secrets.

	  Upstash.command({ "ZCARD", "lb:KillsLeaderboard" })   -> result?, why?
	  Upstash.pipeline({ { "SET", ... }, { "ZADD", ... } }) -> { { result = } | { error = } }?, why?

	Both yield until the answer is back, and give nil and why when there is none:
	no token (the UpstashToken secret -- Creator Dashboard, the experience's
	Secrets; for Studio, File > Experience Settings > Security > Local Secrets,
	and Roblox only promises secrets to live servers and Team Test), HTTP
	requests not allowed (the same Security page), or the request failing.
	Server only.
]=]

local HttpService = game:GetService("HttpService")

-- The database's REST address (the Upstash console, REST API). Not a secret:
-- nothing can be done with it without the token.
local URL = "https://upright-drake-154188.upstash.io"

-- The experience secret holding the REST token, restricted to the host above
local SECRET_NAME = "UpstashToken"

local Upstash = {}

-- The Authorization header: nil until first asked for, false without a secret,
-- and then Roblox's reason for not giving it
local authorization = nil
local noSecretReason = nil

local function getAuthorization()
	if authorization == nil then
		local ok, secret = pcall(HttpService.GetSecret, HttpService, SECRET_NAME)
		if ok and secret then
			authorization = secret:AddPrefix("Bearer ")
		else
			authorization = false
			noSecretReason = tostring(secret)
			warn(("[Upstash] no '%s' secret -- leaderboards are off. Add it in the Creator Dashboard (Secrets); "
				.. "for Studio, File > Experience Settings > Security > Local Secrets, or test with Team Test. (%s)")
				:format(SECRET_NAME, tostring(secret)))
		end
	end
	return authorization or nil
end

-- One POST, its JSON answer decoded; nil and why when there is none
local function post(path: string, body: { any }): (any?, string?)
	local auth = getAuthorization()
	if not auth then
		return nil, ("no token: %s"):format(noSecretReason or "?")
	end

	local ok, response = pcall(HttpService.RequestAsync, HttpService, {
		Url = URL .. path,
		Method = "POST",
		Headers = {
			["Content-Type"] = "application/json",
			Authorization = auth,
		},
		Body = HttpService:JSONEncode(body),
	})
	if not ok then
		return nil, tostring(response)
	end

	local decoded = nil
	pcall(function()
		decoded = HttpService:JSONDecode(response.Body)
	end)
	if not response.Success then
		local why = if type(decoded) == "table" and decoded.error then decoded.error else nil
		return nil, ("HTTP %d %s"):format(response.StatusCode, why or response.StatusMessage)
	end
	if decoded == nil then
		return nil, "the answer was not JSON"
	end
	return decoded, nil
end

-- One command, its result
function Upstash.command(args: { any }): (any?, string?)
	local decoded, why = post("", args)
	if decoded == nil then
		return nil, why
	end
	if decoded.error then
		return nil, decoded.error
	end
	return decoded.result, nil
end

-- Several commands in one request, an answer for each in the same order
function Upstash.pipeline(commands: { { any } }): ({ any }?, string?)
	local decoded, why = post("/pipeline", commands)
	if decoded == nil then
		return nil, why
	end
	for _, answer in decoded do
		if type(answer) == "table" and answer.error then
			return decoded, answer.error
		end
	end
	return decoded, nil
end

return Upstash
