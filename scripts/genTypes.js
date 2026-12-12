#!/usr/bin/env node

/**
 * Aether Type Generator — rewritten from scratch
 *
 * Walks src/, pkg/, and server-pkg/, finds every user-facing ModuleScript,
 * parses its exported API, and writes types/globalTypes.d.luau with fully
 * typed shared() overloads that luau-lsp accepts without errors.
 *
 * Usage:
 *   node scripts/genTypes.js
 *   node scripts/genTypes.js --watch
 */

"use strict"
const fs = require("fs")
const path = require("path")

// ─── Config ───────────────────────────────────────────────────────────────────

const ROOT = process.cwd()
const CONFIG_PATH = path.join(ROOT, "aether.config.json")

const DEFAULT_CONFIG = {
    moduleDirs: ["src", "pkg", "server-pkg"],
    output: "types/globalTypes.d.luau",
    extensions: [".luau", ".lua"],
    ignore: ["init.meta", "jest.config", "spec"],
    maxFileSize: 60000,
    schemaModule: "Schema",
    networkModule: "Network",
    services: [
        "ReplicatedStorage", "ServerScriptService", "ServerStorage",
        "StarterGui", "StarterPlayerScripts", "StarterPack",
        "Workspace", "Players", "RunService", "TweenService",
        "UserInputService", "HttpService", "SoundService",
        "CollectionService", "PathfindingService", "MarketplaceService",
        "TextService", "ContentProvider", "DataStoreService",
    ],
}

function loadConfig() {
    if (!fs.existsSync(CONFIG_PATH)) return DEFAULT_CONFIG
    try {
        return { ...DEFAULT_CONFIG, ...JSON.parse(fs.readFileSync(CONFIG_PATH, "utf8")) }
    } catch {
        console.warn("[genTypes] Failed to parse aether.config.json — using defaults")
        return DEFAULT_CONFIG
    }
}

// ─── File walking ─────────────────────────────────────────────────────────────

function walk(dir, exts, out = []) {
    if (!fs.existsSync(dir)) return out
    for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
        const full = path.join(dir, e.name)
        if (e.isDirectory()) walk(full, exts, out)
        else if (exts.some(x => e.name.endsWith(x))) out.push(full)
    }
    return out
}

function moduleName(filePath) {
    const base = path.basename(filePath, path.extname(filePath))
    return (base === "init") ? path.basename(path.dirname(filePath)) : base
}

// ─── Type-safety helpers ──────────────────────────────────────────────────────

const LUAU_PRIMITIVES = new Set([
    "string", "number", "boolean", "nil", "any", "never",
    "thread", "buffer", "vector", "void",
])

// All types available in a global definition file that uses the Roblox type pack.
const ROBLOX_GLOBAL_TYPES = new Set([
    "Instance", "Player", "Players", "Model", "Part", "BasePart", "MeshPart",
    "Script", "LocalScript", "ModuleScript", "Folder",
    "Frame", "GuiObject", "ScreenGui", "SurfaceGui", "BillboardGui",
    "TextLabel", "TextButton", "TextBox", "ImageLabel", "ImageButton",
    "Workspace", "RunService", "TweenService", "Tween",
    "UserInputService", "HttpService", "SoundService",
    "CollectionService", "PathfindingService", "MarketplaceService",
    "TextService", "ContentProvider", "DataStoreService", "DataStore",
    "ReplicatedStorage", "ServerScriptService", "ServerStorage",
    "StarterGui", "StarterPlayer", "StarterPlayerScripts", "StarterPack",
    "CFrame", "Vector2", "Vector3", "Vector2int16", "Vector3int16",
    "Color3", "UDim", "UDim2", "Rect", "Ray", "Region3", "Region3int16",
    "BrickColor", "TweenInfo", "NumberRange", "RaycastParams", "RaycastResult",
    "RBXScriptConnection", "RBXScriptSignal", "Random", "Enum", "EnumItem",
    "Font", "Axis", "Axes", "Faces",
    "Attachment", "Bone",
])

/**
 * Returns a type string safe for use in a global definition file.
 * Unknown local types (non-primitive, non-Roblox, or generic) are collapsed to `any`.
 */
function isKnownType(name) {
    return LUAU_PRIMITIVES.has(name) || ROBLOX_GLOBAL_TYPES.has(name)
}

/**
 * Replace every bare identifier in a type expression that isn't a known
 * primitive or Roblox global with `any`. Works on complex expressions like
 * `SignalLike | RBXScriptSignal` or `T & Instance` or `() -> Connection`.
 * Skips identifiers that are part of string literals ("coins") or keywords.
 */
function sanitizeTypeExpr(t) {
    // Replace unknown type identifiers with `any` — but only in TYPE positions,
    // not in parameter NAME positions (before a colon).
    // We do this by replacing identifiers after type-introducing tokens:
    // `->`, `|`, `&`, `:` (after param name), or at start of type annotation.
    // 
    // Simple approach: replace all bare PascalCase identifiers that aren't known,
    // but preserve lowercase param names by only replacing things that look like types
    // (start with uppercase, are generic markers like T/A, or are known to be type-like).
    // First pass: replace `Word...` variadic type packs with `...any`
    // before the identifier replacement so `T...` -> `...any` not `any...`
    let result = t.replace(/\b([A-Z][A-Za-z_]*)\.\.\./g, "...any")
    // Second pass: replace unknown identifiers
    result = result.replace(/\b([A-Za-z_]\w*)\b/g, (match, _, offset) => {
        if (match === "self" || match === "any" || match === "never" ||
            match === "true" || match === "false" || match === "nil" ||
            match === "string" || match === "number" || match === "boolean" ||
            match === "buffer" || match === "thread" || match === "void") return match
        if (isKnownType(match)) return match
        // Preserve parameter names: a word followed by `:` is a param name, not a type
        const after = result.slice(offset + match.length).trimStart()
        if (after.startsWith(":") && !after.startsWith("::")) return match
        // Preserve lowercase param names
        if (/^[a-z]/.test(match)) return match
        // Replace unknown PascalCase types and generic params
        return "any"
    })
    return result
}

function safeType(raw) {
    if (!raw) return "any"
    let t = raw.trim().replace(/\s*--.*$/, "").trim()
    if (!t || t.length > 300) return "any"

    // Strip trailing brace that leaked from function body
    t = t.replace(/\s*\{$/, "").trim()
    if (!t) return "any"

    // Reject dot-access types like Foo.Bar (module-qualified)
    if (/^\w+\.\w+/.test(t)) return "any"
    if (/\b[A-Z]\w*\.[A-Z]\w*/.test(t)) return "any"

    // Strip generics like <T> from the start (e.g. <T>(self: T) -> T)
    t = t.replace(/^<[^>]*>\s*/, "")

    // Validate brace/paren balance
    let depth = 0
    for (const ch of t) {
        if (ch === "(" || ch === "{") depth++
        else if (ch === ")" || ch === "}") depth--
        if (depth < 0) return "any"
    }
    if (depth !== 0) return "any"

    // Bare variadic like `...any` or `...T` (variadic type pack) -> collapse to `any`
    // These are not valid as standalone return types in definition files
    if (t.startsWith("...")) return "any"

    // Multi-return tuple like `(boolean, ...any)` -> collapse to `any`
    // These are type packs and can't be used as a single return type annotation
    if (/^\(.*,/.test(t)) return "any"

    // Bare single-word: only allow known types
    if (/^\w+$/.test(t)) return isKnownType(t) ? t : "any"

    // Optional bare single-word: `string?` etc.
    const optMatch = t.match(/^(\w+)\?$/)
    if (optMatch) return isKnownType(optMatch[1]) ? t : "any"

    // Simple array type like {string}
    const arrayMatch = t.match(/^\{(\w+)\}$/)
    if (arrayMatch) return isKnownType(arrayMatch[1]) ? t : "any"

    // Complex expression — sanitize unknown identifiers within it
    let sanitized = sanitizeTypeExpr(t)
    // If sanitization left behind generic syntax like `any<any, any...>`, collapse it
    if (sanitized.includes("<")) return "any"
    // Fix `any...` -> `...any` (leftover from non-PascalCase variadic packs)
    sanitized = sanitized.replace(/\bany\.\.\./g, "...any")
    // If the whole sanitized result is a variadic pack, collapse to `any`
    if (sanitized.startsWith("...")) return "any"
    // Fix variadic return types `-> ...any` -> `-> any` (invalid in definition files)
    sanitized = sanitized.replace(/->\s*\.\.\.any/g, "-> any")
    // Fix `(any...)` param packs -> `(...any)`
    sanitized = sanitized.replace(/\(any\.\.\./g, "(...any")
    return sanitized
}

function safeName(raw) {
    if (!raw) return null
    if (/^__/.test(raw)) return null   // skip metamethods
    return /^\w+$/.test(raw) ? raw : null
}

// ─── Bracket-balanced helpers ─────────────────────────────────────────────────

/** Split `str` at top-level occurrences of `sep` (not inside brackets). */
function splitTopLevel(str, sep) {
    const parts = []
    let depth = 0, angleDepth = 0, start = 0
    for (let i = 0; i < str.length; i++) {
        const ch = str[i]
        if (ch === "(" || ch === "{" || ch === "[") depth++
        else if (ch === ")" || ch === "}" || ch === "]") depth--
        else if (ch === "<" && depth === 0) angleDepth++
        else if (ch === ">" && depth === 0 && angleDepth > 0) angleDepth--
        else if (ch === sep && depth === 0 && angleDepth === 0) {
            parts.push(str.slice(start, i))
            start = i + 1
        }
    }
    parts.push(str.slice(start))
    return parts
}

/** Find the balanced end of a `{` block starting at `openIdx`. */
function findClosingBrace(content, openIdx) {
    let depth = 0
    for (let i = openIdx; i < content.length; i++) {
        if (content[i] === "{") depth++
        else if (content[i] === "}") {
            if (--depth === 0) return i
        }
    }
    return -1
}

/** Scan from an open paren and return { params, ret } */
function extractSig(content, openParenIdx) {
    let depth = 0, end = -1
    for (let i = openParenIdx; i < content.length; i++) {
        if (content[i] === "(") depth++
        else if (content[i] === ")") { if (--depth === 0) { end = i; break } }
    }
    if (end === -1) return { params: "", ret: "" }
    const params = content.slice(openParenIdx + 1, end)
    const after = content.slice(end + 1)
    const retM = after.match(/^\s*:\s*([^\n{]+)/)
    return { params, ret: retM ? retM[1].trim() : "" }
}

// ─── Parameter sanitiser ──────────────────────────────────────────────────────

/**
 * Clean up a raw parameter list into something safe for the definition file.
 * - Drops `self` / `self:T` params
 * - Variadic `...` → `...any`
 * - Unknown type annotations → `: any`
 * - Generic params like `<T>` are stripped
 */
function safeParams(raw) {
    if (!raw || raw.trim() === "") return ""
    return splitTopLevel(raw, ",")
        .map(p => {
            p = p.trim()
            if (!p || p === "self" || p.startsWith("self:") || p.startsWith("self :")) return null
            if (p.startsWith("...")) return "...any"
            if (!p.includes(":")) {
                // bare name with no type
                if (/^\w+$/.test(p)) return `${p}: any`
                return null
            }
            const colon = p.indexOf(":")
            const name = p.slice(0, colon).trim()
            const typ = safeType(p.slice(colon + 1).trim())
            if (!safeName(name)) return null
            return `${name}: ${typ}`
        })
        .filter(Boolean)
        .join(", ")
}

// ─── Module parser ────────────────────────────────────────────────────────────

/**
 * Parse a Luau module file and return its public API as a list of members.
 * Returns { members: Member[], hasNew: boolean } where Member is:
 *   { kind: "function"|"method"|"field", name, params?, ret?, luauType? }
 *
 * Strategy (in priority order):
 *   1. `export type ModuleName = { ... }` + `return ModuleName`
 *      → use explicit type block
 *   2. Inline return table `return { key = ... }` or `return table.freeze({ ... })`
 *      → infer from function/field defs for each key
 *   3. `return X` where X is a table variable
 *      → scan `function X.method` / `X.field =` assignments
 */
function parseModule(content, name) {
    // Strip single-line comments to avoid false matches
    // (Keep this minimal — don't strip block comments, they're rare and complex)
    const stripped = content.replace(/--[^\n]*/g, "")

    // ── 1. Explicit export type block — always preferred ──────────────────────
    // If the file has `export type Name = { ... }`, trust it — don't infer.
    const explicitBlock = findExportTypeBlock(stripped, name)
    if (explicitBlock) {
        return parseExplicitTypeBody(explicitBlock, name)
    }

    // ── 2. Inline return table ────────────────────────────────────────────────
    const inlineKeys = extractInlineReturnKeys(stripped)
    if (inlineKeys.length > 0) {
        const members = []
        for (const key of inlineKeys) {
            if (!safeName(key)) continue
            const funcRe = new RegExp(
                `\\bfunction\\s+\\w+[.:]${key}(?:<[^>]*>)?\\s*`,
                "gm"
            )
            const fm = funcRe.exec(stripped)
            if (fm) {
                const openParen = stripped.indexOf("(", fm.index + fm[0].length - 1)
                if (openParen !== -1) {
                    const { params, ret } = extractSig(stripped, openParen)
                    members.push({ kind: "function", name: key, params: safeParams(params), ret: safeType(ret) })
                    continue
                }
            }
            const valRe = new RegExp(`\\b${key}\\s*=\\s*([^\\n,{]+)`)
            const vm = valRe.exec(stripped)
            if (vm) {
                const v = vm[1].trim()
                let luauType = "any"
                if (v === "true" || v === "false") luauType = "boolean"
                else if (v !== "" && !isNaN(Number(v))) luauType = "number"
                else if (v.startsWith('"') || v.startsWith("'")) luauType = "string"
                members.push({ kind: "field", name: key, luauType })
            } else {
                members.push({ kind: "field", name: key, luauType: "any" })
            }
        }
        return { members, hasNew: members.some(m => m.name === "new") }
    }

    // ── 3. Simple `return X` ─────────────────────────────────────────────────
    const simpleReturnM = stripped.match(/\breturn\s+(\w+)\s*$/)
    const returnedVar = simpleReturnM ? simpleReturnM[1] : null
    if (returnedVar) {
        return parseTableVar(stripped, returnedVar)
    }

    return { members: [], hasNew: false }
}

/** Find `export type Name = { ... }` and return the body string or null. */
function findExportTypeBlock(content, name) {
    const re = new RegExp(`\\bexport\\s+type\\s+${name}(?:<[^>]*>)?\\s*=\\s*\\{`)
    const m = re.exec(content)
    if (!m) return null
    const openIdx = content.indexOf("{", m.index + m[0].length - 1)
    const closeIdx = findClosingBrace(content, openIdx)
    if (closeIdx === -1) return null
    return content.slice(openIdx + 1, closeIdx)
}

/**
 * Parse an explicit type body (the content inside `export type Name = { ... }`)
 * and return members that are safe for the definition file.
 */
function parseExplicitTypeBody(body, moduleName) {
    const members = []
    // Split on commas at top level (field separators)
    for (const entry of splitTopLevel(body, ",")) {
        const line = entry.trim()
        if (!line) continue

        const nameM = line.match(/^(\w+)\s*:/)
        if (!nameM) continue
        const fname = nameM[1]
        if (!safeName(fname)) continue

        const rest = line.slice(nameM[0].length).trim()

        // Is this a function type?  `(params) -> ret` or `(self: T, ...) -> ret`
        const isFn = /^(?:<[^>]*>)?\s*\(/.test(rest)
        if (isFn) {
            // Strip leading generic params like `<T...>(...)`
            const noGeneric = rest.replace(/^<[^>]*>\s*/, "")
            const openParen = noGeneric.indexOf("(")
            if (openParen === -1) { members.push({ kind: "field", name: fname, luauType: "any" }); continue }
            // Find the closing paren
            let depth = 0, parenEnd = -1
            for (let i = openParen; i < noGeneric.length; i++) {
                if (noGeneric[i] === "(") depth++
                else if (noGeneric[i] === ")") { if (--depth === 0) { parenEnd = i; break } }
            }
            const rawParams = parenEnd !== -1 ? noGeneric.slice(openParen + 1, parenEnd) : ""
            const afterParen = parenEnd !== -1 ? noGeneric.slice(parenEnd + 1) : ""
            const retM = afterParen.match(/^\s*->\s*(.+)/)
            const rawRet = retM ? retM[1].trim().replace(/,\s*$/, "") : ""

            members.push({
                kind: "function",
                name: fname,
                params: safeParams(rawParams),
                ret: safeType(rawRet),
            })
        } else {
            members.push({ kind: "field", name: fname, luauType: safeType(rest.replace(/,$/, "").trim()) })
        }
    }
    const hasNew = members.some(m => m.name === "new")
    return { members, hasNew }
}

/** Extract named keys from `return { key = ... }` or `return table.freeze({ ... })`.
 *  Only matches a `return` at column 0 (module-level, not inside a function).
 */
function extractInlineReturnKeys(content) {
    // Only match `return` at column 0 to avoid local function returns
    const m = content.match(/^return\s+(?:table\.freeze\s*\(\s*)?\{/m)
    if (!m) return []
    const braceStart = content.indexOf("{", m.index + m[0].lastIndexOf("{"))
    const braceEnd = findClosingBrace(content, braceStart)
    if (braceEnd === -1) return []
    const body = content.slice(braceStart + 1, braceEnd)
    // Match `key =` at top level only
    const keys = []
    for (const part of splitTopLevel(body, ",")) {
        const km = part.trim().match(/^(\w+)\s*=/)
        if (km) keys.push(km[1])
    }
    return keys
}

/** Parse members from `function Tv:method` / `function Tv.func` / `Tv.field =`. */
function parseTableVar(content, tv) {
    const members = new Map()
    const tvEsc = tv.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")

    // Methods: `function Tv:name(`
    const methodRe = new RegExp(`^function\\s+${tvEsc}:(\\w+)\\s*`, "gm")
    let mh
    while ((mh = methodRe.exec(content)) !== null) {
        const name = safeName(mh[1])
        if (!name) continue
        const openParen = content.indexOf("(", mh.index + mh[0].length)
        if (openParen === -1) continue
        const { params, ret } = extractSig(content, openParen)
        members.set(name, { kind: "method", name, params: safeParams(params), ret: safeType(ret) })
    }

    // Static funcs: `function Tv.name(`
    const staticRe = new RegExp(`^function\\s+${tvEsc}\\.(\\w+)\\s*`, "gm")
    let sh
    while ((sh = staticRe.exec(content)) !== null) {
        const name = safeName(sh[1])
        if (!name || members.has(name)) continue
        const openParen = content.indexOf("(", sh.index + sh[0].length)
        if (openParen === -1) continue
        const { params, ret } = extractSig(content, openParen)
        members.set(name, { kind: "function", name, params: safeParams(params), ret: safeType(ret) })
    }

    // Fields: `Tv.key = <literal>`
    const fieldRe = new RegExp(`^${tvEsc}\\.(\\w+)\\s*=\\s*([^\\n,{]+)`, "gm")
    for (const [, name, val] of content.matchAll(fieldRe)) {
        const sname = safeName(name)
        if (!sname || members.has(sname)) continue
        const v = val.trim()
        if (v.startsWith("function") || v.startsWith("{") || v.startsWith("(")) continue
        let luauType = "any"
        if (v === "true" || v === "false") luauType = "boolean"
        else if (v !== "" && !isNaN(Number(v))) luauType = "number"
        else if (v.startsWith('"') || v.startsWith("'")) luauType = "string"
        members.set(sname, { kind: "field", name: sname, luauType })
    }

    const arr = [...members.values()]
    return { members: arr, hasNew: arr.some(m => m.name === "new") }
}

// ─── Type emitter ─────────────────────────────────────────────────────────────

/**
 * Emit `type {Name}Type = { ... }` from the parsed module members.
 * Methods get a leading `self: {Name}Type` param inserted automatically.
 */
function emitTypeBlock(name, members) {
    const typeName = `${name}Type`
    const lines = [`type ${typeName} = {`]
    for (const m of members) {
        if (m.kind === "field") {
            lines.push(`\t${m.name}: ${m.luauType},`)
        } else if (m.kind === "method") {
            const self = `self: ${typeName}`
            const params = m.params ? `${self}, ${m.params}` : self
            lines.push(`\t${m.name}: (${params}) -> ${m.ret},`)
        } else {
            // plain function
            lines.push(`\t${m.name}: (${m.params || ""}) -> ${m.ret},`)
        }
    }
    lines.push("}")
    return lines.join("\n")
}

// ─── Schema parser ────────────────────────────────────────────────────────────

/**
 * Parse a Schema file to extract player data fields.
 * Supports both:
 *   - Top-level `key = Schema.int(...)` assignments
 *   - Inline `Schema.define({ key = Schema.int(...), ... })` block
 */
function parseSchemaFile(content) {
    const fields = []
    const typeMap = { int: "number", float: "number", string: "string", bool: "boolean" }

    // Restrict search to inside Schema.define({ ... }) when present, to avoid
    // false matches on Schema.int() calls inside comments or function bodies.
    const defineM = content.match(/\bSchema\.define\s*\(\s*\{/)
    let searchContent = content
    if (defineM) {
        const braceStart = content.indexOf("{", defineM.index + defineM[0].lastIndexOf("{"))
        const braceEnd = findClosingBrace(content, braceStart)
        if (braceEnd !== -1) searchContent = content.slice(braceStart + 1, braceEnd)
    }

    // Match `fieldName = Schema.type(` then use balanced-paren extraction for args.
    // This is correct even when the default value contains `)`, `{`, `{}`, etc.
    // e.g.  Schema.array("string", {})  or  Schema.int(math.max(0, 1))
    const headerRe = /(\w+)\s*=\s*Schema\.(int|float|string|bool|array)\s*\(/g
    let m
    while ((m = headerRe.exec(searchContent)) !== null) {
        const fname = m[1]
        const stype = m[2]
        // Walk from the open paren to its balanced close paren
        const openIdx = m.index + m[0].length - 1
        let depth = 0, argsEnd = -1
        for (let i = openIdx; i < searchContent.length; i++) {
            if (searchContent[i] === "(") depth++
            else if (searchContent[i] === ")") { if (--depth === 0) { argsEnd = i; break } }
        }
        if (argsEnd === -1) continue
        const args = searchContent.slice(openIdx + 1, argsEnd)

        // Detect :serverOnly() chain after the closing paren
        const afterCall = searchContent.slice(argsEnd + 1, argsEnd + 30)
        const serverOnly = /^\s*:\s*serverOnly\s*\(/.test(afterCall)

        let luauType
        if (stype === "array") {
            // First argument is the item type string, e.g. "string" or "number"
            // Use splitTopLevel so a comma inside nested braces doesn't trip us up
            const firstArg = splitTopLevel(args, ",")[0] || ""
            const inner = firstArg.trim().replace(/^["']|["']$/g, "").trim()
            luauType = (inner && (LUAU_PRIMITIVES.has(inner) || ROBLOX_GLOBAL_TYPES.has(inner)))
                ? `{${inner}}`
                : "{any}"
        } else {
            luauType = typeMap[stype] || "any"
        }
        fields.push({ name: fname, luauType, isServerOnly: serverOnly })
    }
    return fields
}

// ─── Schema type emitter ──────────────────────────────────────────────────────

function buildIntersection(overloads, fallback) {
    const ols = overloads.filter(Boolean)
    if (ols.length === 0) return fallback
    if (ols.length === 1) return ols[0]
    return ols[0] + "\n\t\t" + ols.slice(1).map(o => `& ${o}`).join("\n\t\t")
}

function emitSchemaTypes(fields) {
    if (!fields || fields.length === 0) {
        return {
            wrappedPlayer: `type WrappedPlayer = {
\tUserId: number,
\tName: string,
\tdata: { [string]: any },
\tget: (self: WrappedPlayer, key: string) -> any,
\tgive: (self: WrappedPlayer, key: string, n: number) -> (),
\ttake: (self: WrappedPlayer, key: string, n: number) -> (),
\tset: (self: WrappedPlayer, key: string, value: any) -> (),
\tpush: (self: WrappedPlayer, key: string, value: any) -> (),
\tpull: (self: WrappedPlayer, key: string, value: any) -> (),
\ttoggle: (self: WrappedPlayer, key: string) -> (),
\tobserve: (self: WrappedPlayer, key: string, fn: (value: any) -> ()) -> () -> (),
\tgetInstance: (self: WrappedPlayer) -> Player,
}`,
            playerType: `type PlayerType = {
\tget: (self: PlayerType, userId: number) -> WrappedPlayer?,
\tgetAll: (self: PlayerType) -> { WrappedPlayer },
\tonReady: (self: PlayerType, fn: (player: WrappedPlayer) -> ()) -> (),
\tonLeaving: (self: PlayerType, fn: (player: WrappedPlayer) -> ()) -> (),
}`,
            meType: `type MeType = {
\tget: (self: MeType, key: string) -> any,
\tobserve: (self: MeType, key: string, fn: (value: any, source: "predict" | "server") -> ()) -> (),
\tpredict: (self: MeType, key: string, valueOrFn: any) -> (),
}`,
        }
    }

    const pub = fields.filter(f => !f.isServerOnly)
    const nums = fields.filter(f => f.luauType === "number")
    const bools = fields.filter(f => f.luauType === "boolean")
    const arrs = fields.filter(f => f.luauType.startsWith("{"))

    const getOls = fields.map(f => `((self: WrappedPlayer, key: "${f.name}") -> ${f.luauType})`)
    const numOls = nums.map(f => `((self: WrappedPlayer, key: "${f.name}", n: number) -> ())`)
    const setOls = fields.map(f => `((self: WrappedPlayer, key: "${f.name}", value: ${f.luauType}) -> ())`)
    const pushOls = arrs.map(f => `((self: WrappedPlayer, key: "${f.name}", value: any) -> ())`)
    const toggleOls = bools.map(f => `((self: WrappedPlayer, key: "${f.name}") -> ())`)
    const obsWPOls = fields.map(f => `((self: WrappedPlayer, key: "${f.name}", fn: (${f.luauType}) -> ()) -> () -> ())`)

    const wpLines = [
        "type WrappedPlayer = {",
        "\tUserId: number,",
        "\tName: string,",
        "\tdata: { [string]: any },",
        `\tget: ${buildIntersection(getOls, "(self: WrappedPlayer, key: string) -> any")},`,
        `\tgive: ${buildIntersection(numOls, "(self: WrappedPlayer, key: string, n: number) -> ()")},`,
        `\ttake: ${buildIntersection(numOls, "(self: WrappedPlayer, key: string, n: number) -> ()")},`,
        `\tset: ${buildIntersection(setOls, "(self: WrappedPlayer, key: string, value: any) -> ()")},`,
        `\tpush: ${buildIntersection(pushOls, "(self: WrappedPlayer, key: string, value: any) -> ()")},`,
        `\tpull: ${buildIntersection(pushOls, "(self: WrappedPlayer, key: string, value: any) -> ()")},`,
        `\ttoggle: ${buildIntersection(toggleOls, "(self: WrappedPlayer, key: string) -> ()")},`,
        `\tobserve: ${buildIntersection(obsWPOls, "(self: WrappedPlayer, key: string, fn: (value: any) -> ()) -> () -> ()")},`,
        "\tgetInstance: (self: WrappedPlayer) -> Player,",
        "}",
    ]

    const playerType = `type PlayerType = {
\tget: (self: PlayerType, userId: number) -> WrappedPlayer?,
\tgetAll: (self: PlayerType) -> { WrappedPlayer },
\tonReady: (self: PlayerType, fn: (player: WrappedPlayer) -> ()) -> (),
\tonLeaving: (self: PlayerType, fn: (player: WrappedPlayer) -> ()) -> (),
}`

    const getMeOls = pub.map(f => `((self: MeType, key: "${f.name}") -> ${f.luauType})`)
    const obsMeOls = pub.map(f => `((self: MeType, key: "${f.name}", fn: (value: ${f.luauType}, source: "predict" | "server") -> ()) -> ())`)
    const predOls = pub.map(f => `((self: MeType, key: "${f.name}", valueOrFn: ${f.luauType}) -> ())`)

    const meLines = [
        "type MeType = {",
        `\tget: ${buildIntersection(getMeOls, "(self: MeType, key: string) -> any")},`,
        `\tobserve: ${buildIntersection(obsMeOls, '(self: MeType, key: string, fn: (value: any, source: "predict" | "server") -> ()) -> ()')},`,
        `\tpredict: ${buildIntersection(predOls, "(self: MeType, key: string, valueOrFn: any) -> ()")},`,
        "}",
    ]

    return {
        wrappedPlayer: wpLines.join("\n"),
        playerType,
        meType: meLines.join("\n"),
    }
}

// ─── Network parser & emitter ──────────────────────────────────────────────────

function parseNetworkFile(content) {
    const stripped = content.replace(/--[^\n]*/g, "")

    // Collect namespace variable declarations
    const nsMap = new Map()
    const nsRe = /\blocal\s+(\w+)\s*=\s*Net\.(?:Namespace|Server|Client)\s*\(\s*["']([^"']+)["']\s*\)/g
    let m
    while ((m = nsRe.exec(stripped)) !== null) {
        nsMap.set(m[1], m[2])
    }

    if (nsMap.size === 0) return {}

    // Find the return table
    const retM = stripped.match(/\breturn\s*\{/)
    if (!retM) return {}
    const retBraceStart = stripped.indexOf("{", retM.index)
    const retBraceEnd = findClosingBrace(stripped, retBraceStart)
    if (retBraceEnd === -1) return {}
    const returnBody = stripped.slice(retBraceStart, retBraceEnd + 1)

    const namespaces = {}

    // Match namespace blocks: `NsVar = { ... }`
    const nsBlockRe = /(\w+)\s*=\s*\{([^}]*)\}/g
    let nb
    while ((nb = nsBlockRe.exec(returnBody)) !== null) {
        const nsVar = nb[1]
        const nsName = nsMap.get(nsVar) || nsVar
        const block = nb[2]
        const eps = {}

        // Match endpoints: `key = nsVar:Event(...) :: Net.ServerEvent<T>`
        const epRe = /(\w+)\s*=\s*\w+\s*:\s*(?:Event|UnreliableEvent|Rpc|Function|State)\s*\([^)]*\)\s*::\s*Net\.(ServerEvent|ClientEvent|Rpc|NetState)<([^>]+)>/g
        let ep
        while ((ep = epRe.exec(block)) !== null) {
            eps[ep[1]] = { netType: ep[2], typeParam: ep[3].trim() }
        }
        if (Object.keys(eps).length > 0) namespaces[nsName] = eps
    }
    return namespaces
}

function emitNetworkType(namespaces) {
    if (!namespaces || Object.keys(namespaces).length === 0) {
        return "type NetworkType = { [string]: any }"
    }
    const TYPE_MAP = {
        ServerEvent: "NetServerEvent",
        ClientEvent: "NetClientEvent",
        Rpc: "NetRpc",
        NetState: "NetNetState",
    }
    const lines = ["type NetworkType = {"]
    for (const [nsName, endpoints] of Object.entries(namespaces)) {
        lines.push(`\t${nsName}: {`)
        for (const [key, { netType, typeParam }] of Object.entries(endpoints)) {
            lines.push(`\t\t${key}: ${TYPE_MAP[netType] || `Net${netType}`}<${typeParam}>,`)
        }
        lines.push(`\t},`)
    }
    lines.push("}")
    return lines.join("\n")
}

// ─── Aether builtins ──────────────────────────────────────────────────────────

const BUILTINS = `type ChronoType = {
\tnow: () -> number,
\tready: () -> boolean,
\tping: () -> number,
\tlatency: () -> number,
\tconfidence: () -> number,
}

type NetPromise = {
\tandThen: (self: NetPromise, fn: (result: any) -> ()) -> NetPromise,
\tcatch: (self: NetPromise, fn: (reason: string, data: any) -> ()) -> NetPromise,
}

type NetEvent = {
\tFire: (self: NetEvent, ...any) -> (),
\tFireAll: (self: NetEvent, ...any) -> (),
\tFireExcept: (self: NetEvent, player: Player, ...any) -> (),
\tOn: (self: NetEvent, fn: (...any) -> ()) -> NetEvent,
\tUse: (self: NetEvent, ...any) -> NetEvent,
}

type NetRpcSimple = {
\tOnRequest: (self: NetRpcSimple, fn: (player: Player, ...any) -> any) -> (),
\tRequest: (self: NetRpcSimple, ...any) -> NetPromise,
\tUse: (self: NetRpcSimple, ...any) -> NetRpcSimple,
}

type NetState = {
\tget: (self: NetState) -> any,
\tset: (self: NetState, value: any) -> (),
\tonChange: (self: NetState, fn: (value: any) -> ()) -> (),
}

type NetNamespace = {
\tEvent: (self: NetNamespace, name: string) -> NetEvent,
\tUnreliableEvent: (self: NetNamespace, name: string) -> NetEvent,
\tRpc: (self: NetNamespace, name: string) -> NetRpcSimple,
\tFunction: (self: NetNamespace, name: string) -> NetRpcSimple,
\tState: (self: NetNamespace, name: string, initial: any) -> NetState,
\tUse: (self: NetNamespace, ...any) -> NetNamespace,
}

type NetType = {
\tServer: (name: string) -> NetNamespace,
\tClient: (name: string) -> NetNamespace,
\tNamespace: (name: string) -> NetNamespace,
\tUse: (self: NetType, ...any) -> NetType,
\tmiddleware: { [string]: any },
}

type NetServerEvent<T> = {
\tOn: (self: NetServerEvent<T>, fn: (player: Player, data: T) -> ()) -> NetServerEvent<T>,
\tFire: (self: NetServerEvent<T>, player: Player, data: T) -> (),
\tFireAll: (self: NetServerEvent<T>, data: T) -> (),
\tFireExcept: (self: NetServerEvent<T>, except: Player, data: T) -> (),
\tUse: (self: NetServerEvent<T>, ...any) -> NetServerEvent<T>,
}

type NetClientEvent<T> = {
\tOn: (self: NetClientEvent<T>, fn: (data: T) -> ()) -> NetClientEvent<T>,
\tFire: (self: NetClientEvent<T>, player: Player, data: T) -> (),
\tFireAll: (self: NetClientEvent<T>, data: T) -> (),
\tFireExcept: (self: NetClientEvent<T>, except: Player, data: T) -> (),
\tUse: (self: NetClientEvent<T>, ...any) -> NetClientEvent<T>,
}

type NetRpc<TArgs, TReturn> = {
\tOnRequest: (self: NetRpc<TArgs, TReturn>, fn: (player: Player, args: TArgs) -> TReturn) -> (),
\tRequest: (self: NetRpc<TArgs, TReturn>, args: TArgs) -> NetPromise,
\tInvoke: (self: NetRpc<TArgs, TReturn>, player: Player, args: TArgs) -> NetPromise,
\tUse: (self: NetRpc<TArgs, TReturn>, ...any) -> NetRpc<TArgs, TReturn>,
}

type NetNetState<T> = {
\tGet: (self: NetNetState<T>) -> T,
\tSet: (self: NetNetState<T>, value: T, player: Player?) -> (),
\tUpdate: (self: NetNetState<T>, fn: (current: T) -> T, player: Player?) -> (),
\tObserve: (self: NetNetState<T>, fn: (new: T, old: T) -> ()) -> { Disconnect: () -> () },
}

type AetherService = {
\tPriority: number?,
\tName: string?,
\tonInit: ((self: AetherService) -> ())?,
\tonStart: ((self: AetherService) -> ())?,
\tonPlayerReady: ((self: AetherService, player: WrappedPlayer) -> ())?,
\tonPlayerLeaving: ((self: AetherService, player: WrappedPlayer) -> ())?,
}

type AetherController = {
\tPriority: number?,
\tName: string?,
\tonInit: ((self: AetherController) -> ())?,
\tonStart: ((self: AetherController) -> ())?,
}`

// ─── Directory depth heuristic ────────────────────────────────────────────────

/**
 * Returns true if a file is a "top-level" module — i.e. directly inside one of
 * the configured module dirs (depth 1) or is an init.luau one level deep (depth 2).
 *
 * Sub-modules like `pkg/Net/context/Client.luau` (depth 3) are internal and
 * should NOT be registered as shared() entries.
 */
function isTopLevelModule(filePath, rootDir) {
    const rel = path.relative(rootDir, filePath)
    const parts = rel.split(path.sep)
    // depth 1: `pkg/Signal.luau`
    // depth 2: `pkg/Net/init.luau`  (the init file represents Net, not a sub-module)
    if (parts.length === 1) return true
    if (parts.length === 2 && path.basename(filePath, path.extname(filePath)) === "init") return true
    return false
}

// ─── Main generator ───────────────────────────────────────────────────────────

// These names should NEVER be registered — they clash with Aether internals,
// Luau/Roblox builtins, or are hand-written in BUILTINS above.
const ALWAYS_SKIP = new Set([
    // Aether internals (hand-written above or handled specially)
    "Aether", "CycleMetatable", "Player", "Me", "Chrono", "Net",
    // Luau built-in globals
    "string", "number", "boolean", "nil", "buffer", "vector", "table", "math",
    "os", "coroutine", "task", "debug", "utf8",
    // Roblox built-in types/globals (would shadow the Roblox type pack)
    "Instance", "CFrame", "Vector2", "Vector3", "Vector2int16", "Vector3int16",
    "Color3", "UDim", "UDim2", "Rect", "Ray", "Region3", "Region3int16",
    "BrickColor", "ColorSequence", "ColorSequenceKeypoint", "NumberSequence",
    "NumberSequenceKeypoint", "NumberRange", "Faces", "Axes",
    "TweenInfo", "PhysicalProperties", "FloatCurveKey", "RotationCurveKey",
    "PathWaypoint", "RaycastParams", "RaycastResult", "RBXScriptConnection",
    "RBXScriptSignal", "OverlapParams", "Random", "Enum", "EnumItem", "Enums",
    "SharedTable", "Font", "Content", "Secret", "ValueCurveKey",
    "CatalogSearchParams", "DockWidgetPluginGuiInfo", "Path2DControlPoint",
])

function generate(config) {
    const schemaModName = config.schemaModule || "Schema"
    const networkModName = config.networkModule || "Network"

    const ignoreList = Array.isArray(config.ignore)
        ? config.ignore
        : Object.keys(config.ignore || {})

    function isIgnored(name) {
        for (const pat of ignoreList) {
            if (name === pat || name.endsWith("." + pat)) return true
        }
        return false
    }

    const skip = new Set([...ALWAYS_SKIP, schemaModName, networkModName])

    // ── Collect all candidate files ───────────────────────────────────────────
    // Only include files that are "top-level" relative to their configured dir.
    const scanned = new Map()   // name → filePath

    for (const dir of config.moduleDirs) {
        const absDir = path.join(ROOT, dir)
        for (const file of walk(absDir, config.extensions)) {
            const name = moduleName(file)
            if (name.includes(".")) continue              // e.g. init.server, foo.spec
            if (isIgnored(name)) continue
            if (skip.has(name)) continue
            if (!isTopLevelModule(file, absDir)) continue // skip sub-modules
            if (!scanned.has(name)) scanned.set(name, file)
        }
    }

    // ── Parse Schema ──────────────────────────────────────────────────────────
    let schemaFields = []
    outer:
    for (const dir of config.moduleDirs) {
        for (const file of walk(path.join(ROOT, dir), config.extensions)) {
            if (moduleName(file) === schemaModName) {
                try { schemaFields = parseSchemaFile(fs.readFileSync(file, "utf8")) }
                catch (e) { console.warn(`[genTypes] Schema parse error: ${e.message}`) }
                break outer
            }
        }
    }

    // ── Parse Network ─────────────────────────────────────────────────────────
    let networkNs = {}
    outer2:
    for (const dir of config.moduleDirs) {
        for (const file of walk(path.join(ROOT, dir), config.extensions)) {
            if (moduleName(file) === networkModName) {
                try { networkNs = parseNetworkFile(fs.readFileSync(file, "utf8")) }
                catch (e) { console.warn(`[genTypes] Network parse error: ${e.message}`) }
                break outer2
            }
        }
    }

    // ── Build overloads ───────────────────────────────────────────────────────
    const typeBlocks = []
    const overloads = [
        `\t((name: "Player") -> PlayerType)`,
        `\t& ((name: "Me") -> MeType)`,
        `\t& ((name: "Chrono") -> ChronoType)`,
        `\t& ((name: "Net") -> NetType)`,
        `\t& ((name: "Network") -> NetworkType)`,
    ]

    for (const [name, file] of scanned) {
        let content
        try {
            const stat = fs.statSync(file)
            if (stat.size > config.maxFileSize) {
                overloads.push(`\t& ((name: "${name}") -> any)`)
                continue
            }
            content = fs.readFileSync(file, "utf8")
        } catch {
            overloads.push(`\t& ((name: "${name}") -> any)`)
            continue
        }

        let parsed
        try { parsed = parseModule(content, name) }
        catch (e) {
            console.warn(`[genTypes] Parse error for ${name}:`, e.message)
            overloads.push(`\t& ((name: "${name}") -> any)`)
            continue
        }

        const { members, hasNew } = parsed

        if (members.length === 0) {
            overloads.push(`\t& ((name: "${name}") -> any)`)
            continue
        }

        // Filter out private members (those starting with _)
        const publicMembers = members.filter(m => !m.name.startsWith("_"))

        if (publicMembers.length === 0) {
            overloads.push(`\t& ((name: "${name}") -> any)`)
            continue
        }

        // Emit the instance type block
        const instanceBlock = emitTypeBlock(name, publicMembers.filter(m => m.name !== "new"))
        const instanceHasMembers = publicMembers.some(m => m.name !== "new")

        // Check if the module has a constructor (`new`) either in the parsed
        // members OR defined anywhere in the source (catches the case where the
        // export type doesn't include `new` but the module table does, e.g. Trove).
        const hasNewInSource = hasNew ||
            /\bfunction\s+\w+\.new\s*\(/.test(content) ||
            /\bnew\s*=\s*\w+\.new\b/.test(content)

        if (hasNewInSource && instanceHasMembers) {
            // Factory pattern: shared("Name") -> NameModuleType { new: () -> NameType }
            typeBlocks.push(instanceBlock)
            typeBlocks.push(`type ${name}ModuleType = {\n\tnew: () -> ${name}Type,\n}`)
            overloads.push(`\t& ((name: "${name}") -> ${name}ModuleType)`)
        } else if (hasNewInSource) {
            // Only a constructor, no other instance members
            typeBlocks.push(`type ${name}ModuleType = {\n\tnew: () -> any,\n}`)
            overloads.push(`\t& ((name: "${name}") -> ${name}ModuleType)`)
        } else {
            // Pure static/table module
            typeBlocks.push(instanceBlock)
            overloads.push(`\t& ((name: "${name}") -> ${name}Type)`)
        }
    }

    // Append Roblox services
    for (const svc of config.services) {
        overloads.push(`\t& ((name: "${svc}") -> ${svc})`)
    }
    overloads.push(`\t& ((name: string) -> any)`)

    // Deduplicate (first wins)
    const seen = new Set()
    const deduped = []
    for (const o of overloads) {
        const m = o.match(/name: "([^"]+)"/)
        if (!m) { deduped.push(o); continue }
        if (!seen.has(m[1])) { seen.add(m[1]); deduped.push(o) }
    }

    // ── Assemble the output ───────────────────────────────────────────────────
    const { wrappedPlayer, playerType, meType } = emitSchemaTypes(schemaFields)

    const parts = [
        `-- GENERATED by scripts/genTypes.js — do not edit by hand`,
        `-- Run: node scripts/genTypes.js`,
        ``,
        BUILTINS,
        ``,
        wrappedPlayer,
        ``,
        playerType,
        ``,
        meType,
        ``,
        emitNetworkType(networkNs),
    ]

    if (typeBlocks.length > 0) {
        parts.push(``, typeBlocks.join("\n\n"))
    }

    const [first, ...rest] = deduped
    parts.push(
        ``,
        `type SharedFn =`,
        `\t${first.trimStart()}`,
        ...rest.map(o => `\t${o.trimStart()}`),
        ``,
        `-- Teach luau-lsp that shared() is a typed overloaded function.`,
        `-- The Roblox type pack declares shared as { [any]: any };`,
        `-- this definition overrides it with proper call signatures.`,
        `declare shared: SharedFn`,
        ``,
    )

    const output = parts.join("\n")
    const outPath = path.join(ROOT, config.output)
    fs.mkdirSync(path.dirname(outPath), { recursive: true })

    const existing = fs.existsSync(outPath) ? fs.readFileSync(outPath, "utf8") : ""
    if (existing !== output) {
        fs.writeFileSync(outPath, output, { encoding: "utf8", flag: "w" })
        console.log(`[genTypes] Written ${path.relative(ROOT, outPath)}`)
        console.log(`[genTypes] ${scanned.size} modules scanned, ${deduped.length} overloads`)
    } else {
        console.log(`[genTypes] No changes`)
    }
}

// ─── Watch ────────────────────────────────────────────────────────────────────

function watchMode(config) {
    console.log("[genTypes] Watching for changes…")
    generate(config)
    let debounce = null
    for (const dir of config.moduleDirs) {
        const absDir = path.join(ROOT, dir)
        if (!fs.existsSync(absDir)) continue
        fs.watch(absDir, { recursive: true }, (_, filename) => {
            if (!filename) return
            if (!config.extensions.some(e => filename.endsWith(e))) return
            clearTimeout(debounce)
            debounce = setTimeout(() => {
                console.log(`[genTypes] Change detected: ${filename}`)
                generate(config)
            }, 200)
        })
    }
}

// ─── Entry ────────────────────────────────────────────────────────────────────

const config = loadConfig()
const isWatch = process.argv.includes("--watch")
isWatch ? watchMode(config) : generate(config)