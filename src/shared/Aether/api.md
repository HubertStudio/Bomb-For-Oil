# Aether API Reference

**Version:** 3.0.0

Aether is a mobile-first, live-ops-first Roblox framework: module resolution and
lifecycle orchestration, a validated persistent data layer, user-centric networking,
monetization, a shop, live-ops config, and feature modules — all reachable through
`shared("Name")`.

Everything below is what the framework actually exposes. Server-only surfaces are
marked; context-split modules (`Data`, `Store`, `Shop`, `Config`, `Ops`,
`Leaderboards`) return a server authority on the server and a client view on the
client, so `shared("Name")` gives the right one automatically.

## Contents

- [Quick Start](#quick-start)
- [Launch Configuration](#launch-configuration)
- [Schema](#schema)
- [Module Resolution](#module-resolution)
- [System Lifecycle](#system-lifecycle)
- [Data](#data)
- [Networking](#networking)
- [Chrono](#chrono)
- [Stores](#stores)
- [Store (monetization)](#store-monetization)
- [Shop](#shop)
- [Config (live-ops)](#config-live-ops)
- [Analytics](#analytics)
- [Ops](#ops)
- [Loader](#loader)
- [Quests](#quests)
- [Leaderboards](#leaderboards)
- [DailyRewards](#dailyrewards)
- [Input](#input)

## Quick Start

`Aether.Launch` runs once from each entry point (server and client). It scans module
roots, registers systems, and enables built-ins.

```luau
local Aether = require(ReplicatedStorage.Shared.Aether)
local Schema = require(ReplicatedStorage.Shared.Schema)

Aether.Launch({
    Modules = { ReplicatedStorage.Packages, ReplicatedStorage.Shared, script },
    Systems = { script:WaitForChild("systems") },
    Data = { schema = Schema, store = "PlayerData" },
    Chrono = true,
})
```

Enabling `Data` automatically wires the whole live-game stack on top of it: `Stores`,
`Guards` (a 30 Hz rate limit), `Config`, `Ops`, `Analytics`, `Store`, `Shop`,
`Leaderboards`, `Quests`, `DailyRewards`, and (client) the `Loader`.

## Launch Configuration

| Field | Type | Description |
| --- | --- | --- |
| `Modules` | `{ Instance }` | Roots scanned for `ModuleScript`s reachable via `shared(name)`. |
| `Systems` | `{ Instance }` | Roots scanned for systems (`service` on server, `controller` on client). |
| `Data` | `DataConfig` | Enables the data layer + everything built on it. Requires `Net` in `Modules`. |
| `Chrono` | `boolean` | Synchronized time. Defaults to `true`. Requires `Net`. |
| `Strict` | `boolean` | Missing modules / load failures / rejected writes error instead of warn. |
| `AllowSharedOverride` | `boolean` | Allow installing the `shared` metatable over an existing one. |

`DataConfig` = `{ schema = <Schema.define result>, store = "PlayerData"?, strict = false? }`.
(The legacy key `Users` is still accepted as an alias for `Data`.)

## Schema

Your data shape lives in `Schema.luau`, which requires `Aether.SchemaLib` and returns
`Schema.define({ ... })`. Field constructors: `int`, `float`, `string`, `bool`,
`bignum` (APint-backed, no `2^53` cap), `list(itemField)`, `map(shape)`. Modifiers:
`:min(n)`, `:max(n)`, `:serverOnly()`.

```luau
local Schema = require(script.Parent.Aether.SchemaLib)

return Schema.define({
    version = 1,
    fields = {
        coins     = Schema.int(0):min(0):max(1e15),
        inventory = Schema.list(Schema.string(), {}):max(500),
        stats     = Schema.map({ kills = Schema.int(0), deaths = Schema.int(0) }),
        lastDaily = Schema.int(0):serverOnly(),
    },
    migrations = {
        -- [2] = function(data) data.gems = data.gems or 0; return data end,
    },
})
```

Writes are validated against this schema; a write that violates type/range/shape is
rejected (and rolled back). On load, data is migrated from its stored `version` up to
the current one, then any field failing validation is repaired to its default.

## Module Resolution

After `Launch`, `shared(name)` returns modules, built-ins, and Roblox services by name.

```luau
local Data   = shared("Data")
local Signal = shared("Signal")
local Players = shared("Players")
```

If two modules require each other at module scope, Aether returns a proxy and warns —
defer the lookup to function scope to break the cycle.

## System Lifecycle

A system is a `ModuleScript` named `*service*` (server) or `*controller*` (client)
that returns a table. Systems are dependency-sorted, then their lifecycle methods run.

| Method | Phase | Notes |
| --- | --- | --- |
| `onInit(self)` | Init | Synchronous; must not yield. |
| `onStart(self)` | Start | `task.spawn`; may yield. |
| `onUserReady(self, user)` | Running | When a player's data loads (server, `Data` enabled). |
| `onUserLeaving(self, user)` | Running | Before a session ends; data still writable. |

`Priority` (lower runs earlier) breaks ties when no dependency order is inferred.
`DirectoriesToLoad = { "classes" }` attaches supporting modules to `self.Internal`.

## Data

### Server (`shared("Data")`)

| Method | Description |
| --- | --- |
| `Data:get(userId)` | Wrapped user or `nil`. |
| `Data:getAll()` | Array of loaded users. |
| `Data:onReady(fn)` | `fn(user)` when a user's data loads (also for already-loaded). |
| `Data:onLeaving(fn)` | `fn(user)` before a session ends. |
| `Data:fromPlayer(player)` | Wrapped user for a `Player` instance (used by the net swap). |

**Wrapped user** — `user.UserId`, `user.Name`, `user.data` (deep read-only). `key`
supports `/`-nested paths. Mutators return `true` on success, `false` if rejected.

| Method | Description |
| --- | --- |
| `user:get(key)` | Read a field. |
| `user:set(key, value)` | Validated write. |
| `user:add(key, n, opts?)` | Checked numeric add; `opts.clamp` clamps to schema bounds. |
| `user:give(key, n)` / `user:take(key, n, opts?)` | Add / subtract (take refuses < 0 unless `opts.clamp`). |
| `user:push(key, v)` / `user:pull(key, v)` | Append / remove from a list field. |
| `user:toggle(key)` | Flip a boolean field. |
| `user:transaction(fn)` | Atomic multi-field write; `fn(tx)` uses the same mutators, all-or-nothing. |
| `user:observe(key, fn)` | Fires now + on change; returns a disconnect. |
| `user:save()` | Force an immediate persistent save (use after high-value writes). |
| `user:getInstance()` | The raw `Player`. |

```luau
Data:onReady(function(user)
    user:add("coins", 100)
    user:transaction(function(tx)
        tx:take("coins", 50)
        tx:push("inventory", "Sword")
    end)
end)
```

### Client (`shared("Data")`)

| Method | Description |
| --- | --- |
| `Data:get(key)` | Current value (predicted if a prediction is active). |
| `Data:observe(key, fn)` | `fn(value, source)`; `source` is `"predict"` or `"server"`. |
| `Data:predict(key, valueOrFn)` | Optimistic local value, overwritten by server truth. |
| `Data:isReady()` / `Data:onReady(fn)` | First snapshot received. |

## Networking

Uses the `Net` package (`shared("Net")`). Server-side **inbound event/RPC handlers
receive the wrapped `user`** (falling back to the raw `Player` before that user's data
is ready), and `Fire`/`FireExcept`/`Invoke` accept either a `Player` or a user as the
target.

```luau
local ns = shared("Net").Server("Combat")
ns:Event("hit"):On(function(user, data)      -- user, not player
    user:add("score", 1)
end)
ns:Event("hit"):Fire(user, { crit = true })  -- user accepted as target
```

**Guards** (`shared("Guards")`, server) — inbound protection. A 30 Hz per-player rate
limit is installed globally by default; tighten specific namespaces:

```luau
shared("Net").Server("Combat"):Use(shared("Guards").rateLimit({ hz = 10 }))
```

## Chrono

`shared("Chrono")` — synchronized server time on both contexts.
`Chrono.now()`, `Chrono.ready()`, and (client) `Chrono.ping()`, `Chrono.latency()`,
`Chrono.confidence()`.

## Stores

`shared("Stores")` (server) — budget-managed, retried access to every persistent store,
plus GDPR erasure. Nothing should call `DataStoreService` raw.

| Call | Returns |
| --- | --- |
| `Stores.data(name, scope?)` | `:get / :set / :update / :increment / :remove` |
| `Stores.ordered(name, scope?)` | `:set / :increment / :remove / :top(count, ascending?)` |
| `Stores.memory(name)` | `:get / :set(k,v,ttl?) / :update / :remove` (MemoryStore) |
| `Stores.registerErasable(fn)` | register a per-user purge for `erase` |
| `Stores.erase(userId)` | purge a user everywhere (kicks + waits for release) |
| `Stores.isHealthy()` | `false` in DataStore outage mode |

## Store (monetization)

### Server (`shared("Store")`)

Registry builders auto-register and chain:

```luau
Store.product(123456)
    :grant(function(user) user:add("gems", 500) end)
    :giftable(223344)             -- id of the separate gift dev product

Store.gamepass(987654)
    :entitlement("vip")
    :benefits({ dailyGemBonus = 100 })
    :onOwned(function(user) user:set("isVIP", true) end)
    :giftable(334455)

Store.subscription("SUB_ID")
    :entitlement("club")
    :onActive(function(user) end)
    :giftable(445566, { days = 30 })
```

Entitlements resolve **Roblox ownership OR a data-granted entitlement**:

| Call | Description |
| --- | --- |
| `Store.owns(user, name)` | boolean |
| `Store.entitlementExpiry(user, name)` | expiry timestamp or `nil` |
| `Store.requires(user, name)` | `(ok, reason)` — `reason`: `"expired"` / `"never"` |
| `Store.observe(user, name, fn)` | `fn(active)` now + on change; disconnect |
| `Store.grantEntitlement(user, name, opts?)` | `opts.days` for a timed grant |

Purchases go through a crash-safe, idempotent `ProcessReceipt` (bounded 100-entry
receipt log + force-save). Gifting delivers to the recipient — online here, or queued
for their next join to any server if offline.

### Client (`shared("Store")`)

| Method | Description |
| --- | --- |
| `Store:promptProduct(id)` / `Store:promptGamepass(id)` | Open a prompt. |
| `Store:promptGift(giftProductId, recipientUserId)` | Record recipient, then prompt. |
| `Store:observeFlow(fn)` | `fn(state, info)`; state ∈ `idle/prompting/processing/success/declined/failed/pending`. |
| `Store:onGiftReceived(fn)` | `fn({ productId, from })`. |

The flow holds `processing` until the server confirms the grant, resolving to
`pending` (not a frozen spinner) if the receipt is slow.

## Shop

### Server (`shared("Shop")`)

```luau
Shop.define({
    rotations = {
        featured = Shop.rotation({ every = "12h", pick = 4, seed = "v1", pool = { "swordSkin" } }),
    },
    items = {
        swordSkin = Shop.item(gemsProduct):stock(100):iconOverride("rbxassetid://123")
            :available(function(user) return user:get("level") >= 5 end),
    },
})
```

Rotation is deterministic from `Chrono.now()` (every server computes the same shelf,
no coordination). Stock is a cross-server MemoryStore counter.

### Client (`shared("Shop")`)

| Method | Description |
| --- | --- |
| `Shop:observe(shelfName, fn)` | `fn(shelf)`; items are display-ready (name/price/icon fetched client-side). |
| `Shop:timeUntilRotation(shelfName)` | Seconds until rotation (Chrono). |
| `Shop:purchase(itemKey)` | Stock-checks, then prompts via `Store`. |

## Config (live-ops)

### Server (`shared("Config")`)

Values persist in a global store and hot-push to every server via MessagingService.

| Call | Description |
| --- | --- |
| `Config.define(defaults)` | Declare tunables + defaults. |
| `Config.get(key)` / `Config.getAll()` | Resolved value(s). |
| `Config.set(key, value)` | Persist + hot-push to all servers/clients. |
| `Config.observe(key, fn)` | `fn(value)` now + on change; disconnect. |
| `Config.flag(name)` | Boolean feature flag. |
| `Config.rollout(name, userId)` | Deterministic % gate (reads `<name>_rollout`). |
| `Config.experiment(name, variants, user)` | Sticky per-user A/B variant + exposure log. |
| `Config.onExposure(fn)` | `fn(user, name, variant)` for telemetry. |

### Client (`shared("Config")`)

`Config:get(key)`, `Config:flag(name)`, `Config:observe(key, fn)`.

## Analytics

`shared("Analytics")` (server) — batched telemetry.
`Analytics.track(user, name, props?)`, `Analytics.addSink(fn)`,
`Analytics.httpSink(url)`, `Analytics.flush()`. Experiment exposures are tracked
automatically. Batches flush on interval, when full, and on server close.

## Ops

### Server (`shared("Ops")`)

| Call | Description |
| --- | --- |
| `Ops.announce(text)` | Broadcast to every server's clients. |
| `Ops.ban(userId, reason?, expiresAt?)` / `Ops.unban(userId)` | Persistent ban (kicks if online). |
| `Ops.isBanned(userId)` | `(banned, reason?)`. |
| `Ops.registerCompensation(id, fn)` | `fn(user)` applies a named compensation grant. |
| `Ops.issueCompensation(id)` | Every player (incl. offline) claims it on next join. |

### Client (`shared("Ops")`)

`Ops:onAnnouncement(fn)` — `fn(text)`; returns a disconnect.

## Loader

`shared("Loader")` (client) — the boot orchestrator. Register assets/steps, bind a
load screen, then `start()`.

```luau
local Loader = shared("Loader")
Loader.preload({ "rbxassetid://123" })
Loader.step("Build HUD", function() Hud.build() end)
Loader:onProgress(function(p) bar.Size = UDim2.fromScale(p.fraction, 1) end)
Loader:onReady(function() loadScreen:Destroy() end)
Loader:onError(function(phase, err) showRetry(phase, err) end)
Loader:start()
```

Phases: `connecting → framework → data → config → assets → warmup → ready`. Progress
is weighted, monotonic, and reflects real completion; each phase has a timeout + retry.

## Quests

`shared("Quests")` (server). Quests advance from per-system signals.

```luau
Quests.define({
    killTen = {
        trigger = { system = "CombatService", signal = "EnemyKilled" },
        goal = 10,
        reset = "daily",           -- "daily" | "weekly" | nil
        reward = function(user) user:add("coins", 100) end,
    },
})
```

`Quests.getProgress(user, id)`, `Quests.claim(user, id)`, `Quests.onCompleted(fn)`.

## Leaderboards

### Server (`shared("Leaderboards")`)

```luau
Leaderboards.define({ coins = { limit = 100, track = "coins", ascending = false } })
```

`track` mirrors a data field onto the board automatically. `Leaderboards.submit(userId,
boardId, value)`, `Leaderboards.top(boardId)`.

### Client (`shared("Leaderboards")`)

`Leaderboards:observe(boardId, fn)` — `fn(top)`, each entry `{ userId, value, name }`.

## DailyRewards

`shared("DailyRewards")` (server) — Chrono-gated login streaks.

```luau
DailyRewards.setRewards({
    function(user) user:add("coins", 100) end,   -- day 1
    function(user) user:add("coins", 200) end,   -- day 2 (cycles)
})
```

`DailyRewards.canClaim(user)`, `DailyRewards.getStreak(user)`,
`DailyRewards.claim(user)` → `(ok, streakOrReason)`.

## Input

`shared("Input")` (client) — bind semantic actions, not devices. Touch / mouse /
keyboard / gamepad feed the same actions, plus a unified movement vector and reactive
device detection. It's a logic layer: it wires the on-screen controls you build, but
never creates or styles UI.

```luau
local Input = shared("Input")

Input.define({
    Jump     = { keyboard = Enum.KeyCode.Space, gamepad = Enum.KeyCode.ButtonA },
    Interact = { keyboard = Enum.KeyCode.E,     gamepad = Enum.KeyCode.ButtonX },
})

Input:onPressed("Jump", function() character:jump() end)
Input:observeMovement(function(dir) humanoid:Move(Vector3.new(dir.X, 0, -dir.Y)) end)
Input:observeDevice(function(device) hud:setPromptStyle(device) end)

Input:bindButton(jumpButton, "Jump")        -- your GuiButton drives "Jump"
Input:bindThumbstick(stickFrame, stickKnob) -- your frame+knob feed movement
```

| Method | Description |
| --- | --- |
| `Input.define(actions)` | Declare actions with per-device bindings. |
| `Input:onPressed / onReleased(action, fn)` | Fire on press / release; returns disconnect. |
| `Input:observe(action, fn)` | `fn(isDown)` now + on change. |
| `Input:isDown(action)` | boolean. |
| `Input:getMovement()` / `observeMovement(fn)` | Unified `Vector2` from WASD / thumbstick / touch joystick. |
| `Input:getDevice()` / `isTouch()` / `observeDevice(fn)` | `"touch"` / `"gamepad"` / `"keyboard"`, reactive. |
| `Input:bindButton(guiButton, action)` | A GuiButton drives an action (touch-friendly). |
| `Input:bindThumbstick(frame, knob)` | A frame+knob become a virtual thumbstick. |
| `Input:setContext(name?)` | Only actions with a matching/absent context are active. |
| `Input:rebind(action, input, device?)` / `getBinding(action, device)` | Runtime rebinding. |
