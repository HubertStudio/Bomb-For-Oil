# Net

`Net` is a lightweight Roblox networking library with:

- Namespaced remotes
- Reliable + unreliable events
- Promise-based request/response functions (without `RemoteFunction`)
- Server-authoritative replicated state
- Middleware at global, namespace, and endpoint levels

`Net` auto-selects server/client context via `RunService:IsServer()`.

---

## Install / Require

```luau
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage.Packages.Net)
```

---

## Quick Start

### Server

```luau
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage.Packages.Net)

local Combat = Net.Server("Combat")

local Health = Combat:State("Health", 100)
local Footstep = Combat:Event("Footstep")
local Damage = Combat:Function("Damage")

Footstep:On(function(player, surface)
	print(player.Name, surface)
end)

Damage:OnRequest(function(player, amount)
	Health:Update(function(current)
		return math.max(0, current - amount)
	end)
	return Health:Get()
end)
```

### Client

```luau
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage.Packages.Net)

local Combat = Net.Client("Combat")

local Health = Combat:State("Health")
local Footstep = Combat:Event("Footstep")
local Damage = Combat:Function("Damage")

Health:Observe(function(newValue, previousValue)
	print("Health:", previousValue, "->", newValue)
end)

Footstep:Fire("Grass")

Damage:Request(25):Then(function(newHealth)
	print("New health:", newHealth)
end)
```

---

## Core Concepts

- **Namespace**: logical channel (ex: `"Combat"`, `"Inventory"`)
- **Event**: fire-and-forget messages
- **Function**: request/response over `RemoteEvent` packets with Promises
- **State**: replicated data, authoritative on server, read-only on client
- **Middleware**: composable interception layer for events/functions

---

## Root API

### `Net.Server(name: string)`
Returns a namespace object in server context.

### `Net.Client(name: string)`
Returns a namespace object in client context.

### `Net.Namespace(name: string)`
Alias used by both contexts.

### `Net.State(index: string, initialValue: any?)`
Creates/gets a state inside the global namespace `"__global"`.

### `Net:Use(...middleware)`
Registers **global** middleware.

### `Net.middleware`
Built-in middleware table:

- `Net.middleware.logger`
- `Net.middleware.throttle(seconds?)`
- `Net.middleware.bufferize`

---

## Namespace API

Given `local Combat = Net.Server("Combat")` or `Net.Client("Combat")`:

### `namespace:Use(...middleware)`
Registers namespace-level middleware.

### `namespace:Event(name: string)`
Creates/gets a reliable event endpoint.

### `namespace:UnreliableEvent(name: string)`
Creates/gets an unreliable event endpoint.

### `namespace:Rpc(name: string)`
Creates/gets a function endpoint.

### `namespace:Function(name: string)`
Alias of `namespace:Rpc(name)`.

### `namespace:State(name: string, initialValue: any?)`
Creates/gets state in this namespace.

---

## Event API

All event endpoints support:

### `event:Use(...middleware)`
Endpoint-level middleware.

### `event:On(callback)`
Registers event handler.

Aliases:

- `event:Connect(callback)`
- Server: `event:OnServerEvent(callback)`
- Client: `event:OnClientEvent(callback)`

### Fire methods

#### Server event fire methods
- `event:Fire(player, ...)`
- `event:FireAll(...)`
- `event:FireExcept(excludedPlayer, ...)`

#### Client event fire method
- `event:Fire(...)`

---

## Function API (Promise-based)

Functions use request/response packets over `RemoteEvent` transport.

All function endpoints support:

### `fn:Use(...middleware)`
Endpoint-level middleware.

### `fn:On(callback)`
Registers request handler.

Aliases:

- `fn:OnRequest(callback)`

### Invoke methods

#### Server
- `fn:Invoke(player, ...)`
- Alias: `fn:Request(player, ...)`

#### Client
- `fn:Invoke(...)`
- Alias: `fn:Request(...)`

### Return type

`Invoke/Request` return a Promise.

On reject, common errors include:

- `"RPC timeout"`
- `"RPC failed"`
- `"RPC not found"`
- `"RPC caller disconnected"` (server pending calls when player leaves)

---

## State API

### Server behavior

State is writable on server and replicates to clients.

### Client behavior

State is read-only mirror. Calling `Set/Update` on client throws.

### Methods

- `state:Get()`
- `state:Set(value, player?)` *(server only; optional player-targeted update)*
- `state:Update(updaterFn, player?)` *(server only)*
- `state:Observe(function(newValue, previousValue) end)`

Lowercase aliases exist:

- `state:get()`
- `state:set(...)`
- `state:update(...)`
- `state:observe(...)`

### Observe return

`Observe` returns a disconnect handle with both:

- `handle:Disconnect()`
- `handle:disconnect()`

### Replication model

- Server stores authoritative value
- Per-client cache for delta computation
- Sends full snapshot (`m = "f"`) or patch (`m = "p"`)
- Coalesces replication and flushes on heartbeat
- Client requests `sync` on startup for late-load safety

---

## Middleware

Middleware signature:

```luau
local function myMiddleware(next, ctx)
	return function(...)
		-- pre
		local result = next(...)
		-- post
		return result
	end
end
```

### Middleware context (`ctx`)

Common fields:

- `ctx.kind` (`"event" | "function"`)
- `ctx.namespace`
- `ctx.name`
- `ctx.direction` (`"in" | "out"`)

Optional fields:

- `ctx.player` (server inbound/outbound where relevant)
- `ctx.unreliable` (event endpoints)

### Composition order

Pipeline order is:

1. Global (`Net:Use`)
2. Namespace (`namespace:Use`)
3. Endpoint (`event:Use` / `fn:Use`)

---

## Built-in Middleware

### `Net.middleware.logger`
Logs basic endpoint activity:

- kind
- `namespace.name`
- direction

### `Net.middleware.throttle(seconds?)`
Rate limits by `(kind, namespace, endpoint, player/global)` key.

- default: `0.1` seconds
- default scope: **events only**
- drops events inside the throttle window

You can pass options:

```luau
Net.middleware.throttle({
	seconds = 0.1,
	event = true,
	["function"] = false,
})
```

If function throttling is enabled, throttled calls throw an error instead of silently returning `nil`.

### `Net.middleware.bufferize`
Encodes outbound Event/Function payloads with `Bufferize`, then decodes on inbound.

- Use on **both sender and receiver** contexts (typically globally on server + client)
- Works best for large/complex payloads
- Preserves your endpoint API (`Fire`, `Invoke`, `Request`, `On`)
- Malformed inbound encoded payloads are safely dropped for Events and rejected for Functions

---

## Common Patterns

### Global middleware

```luau
Net:Use(Net.middleware.logger)
```

```luau
-- register on both server and client startup
Net:Use(Net.middleware.bufferize)
```

### Namespace middleware

```luau
local Combat = Net.Server("Combat")
Combat:Use(Net.middleware.throttle(0.05))
```

### Endpoint middleware

```luau
local Hit = Combat:Event("Hit")
Hit:Use(function(next, ctx)
	return function(...)
		return next(...)
	end
end)
```

---

## Notes

- No `RemoteFunction` is used for `Function`; transport is packetized over remotes.
- Namespaces and endpoints are cached by name.
- State objects persist until process shutdown; per-player replication caches are cleaned when players leave.
