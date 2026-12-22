# EmmyLua Analyzer Rust

## Overview

EmmyLua Analyzer Rust (`emmylua_ls`) is an independent language server written
in Rust that implements the EmmyLua ecosystem and is compatible with much of
Luacats/LuaLS annotation syntax. For `luagir` it is the second metadata backend:
use `luagir --lsp emmylua` to render through `luagir/emitters/emmylua.lua`.
It can reuse much of LuaLS's type model, but rendering stays isolated so it
emits EmmyLua-specific formatting without breaking LuaLS output.

- Binary: `emmylua_ls`.
- Configuration: `.emmyrc.json` (recommended), `.luarc.json` (compatibility), or
  `.emmyrc.lua` (dynamic configuration).
- Base documentation: `docs/emmylua_doc/annotations_EN/`,
  `docs/config/emmyrc_json_EN.md`, `docs/features/features_EN.md`.
- Tag parser: `crates/emmylua_parser/src/syntax/node/doc/tag.rs`.
- Reviewed revision: `1f9f1718d1f2ddedeaf39edba172ba4a9a8b13e7` (2026-12-21).

## Features

- Lua 5.1–5.5 and LuaJIT support (including JIT2/JIT3 variants according to the
  project documentation).
- EmmyLua/Luacats annotations: types, classes, interfaces, multiple inheritance,
  access-controlled fields, aliases, enums, generics, overloads, `@cast`,
  `@async`, `@nodiscard`, `@operator`, `@module`, `@meta`, etc.
- Smart completion: modules, auto-`require`, function tabs, aliases, enums,
  lambdas for function-typed parameters, namespaces, module paths, and file
  system paths, plus `@`/`.` postfix completion.
- Hover with type, calculated constant value, signature, documentation, and
  origin.
- Static diagnostics (50+), controllable via `---@diagnostic` and
  configuration.
- Navigation: document symbols, definition, references, rename, workspace
  search, call hierarchy, and other LSP operations.
- Refactoring and code actions, including auto-require and annotation
  association.
- External formatting (`luafmt`/`emmylua_formatter`), semantic tokens, inlay
  hints, document colors, inline values, and link support.
- Auxiliary tools: `emmylua_check` (lint/CI), `luafmt` (formatter),
  `emmylua_doc_cli` (HTML/Markdown/JSON documentation), and
  `schema_to_emmylua`.
- Loading generated libraries through `workspace.library`; also accepts
  `.luarc.json` to migrate existing LuaLS projects.

## Configuration and integration

Minimal `.emmyrc.json` example:

```json
{
  "runtime": {
    "version": "Lua5.4"
  },
  "workspace": {
    "workspaceRoots": ["./src"],
    "library": ["./generated/emmylua"]
  },
  "completion": {
    "autoRequire": true
  },
  "diagnostics": {
    "enable": true
  }
}
```

Configuration notes:

- `runtime.version`: documented values are `Lua5.1`, `LuaJIT`, `Lua5.2`,
  `Lua5.3`, `Lua5.4`, `Lua5.5`, and `LuaLatest`.
- `workspace.library`: accepts workspace-relative paths, `~/...`,
  `${workspaceFolder}`/`{workspaceFolder}`, environment variables, and
  `{luarocks}`.
- `workspace.workspaceRoots`: roots analyzed as project source code.
- `runtime.requirePattern`: `require` resolution patterns, by default equivalent
  to `?.lua` and `?/init.lua`.
- `diagnostics.disable`, `diagnostics.enables`, `diagnostics.severity`: filters
  and severities.
- `doc.syntax`: documentation syntax (`md`, etc.).
- If `.emmyrc.json` exists, it takes precedence over `.luarc.json`;
  `.emmyrc.lua` allows generating configuration dynamically.

Integration with `luagir`:

1. Generate the metadata files in `./generated/emmylua` (or the chosen folder).
2. Add that folder to `workspace.library`.
3. Restart/reindex the server.
4. Verify diagnostics with `emmylua_check` and output with `emmylua_ls`/editor.

## Type model and annotations

### Types

EmmyLua shares Luacats's basic type syntax, with these common forms:

```lua
---@type string | number
---@type string | nil
---@type string?
---@type string[]
---@type (string | number)[]
---@type [string, number, boolean]
---@type table<string, number>
---@type { name: string, age: number, email?: string }
---@type { readonly name: string, readonly id: number }
---@type fun(x: number, y: number): number
---@type fun(name: string, ...): boolean
---@type async fun(url: string): string
```

- `?` marks optionality (`T?` is equivalent to `T | nil`).
- `|` is union, `&` is intersection; fields from an intersection are combined.
- `T[]` is an array; `[A, B]` is a tuple; `{ field: Type }` is a table literal.
- `table<K, V>` represents a dictionary.
- Function types use `fun(...): ...` and can be `async`.

### Classes and interfaces

```lua
---@class Animal
---@field name string
---@field age number
local Animal = {}

---@class Flyable
---@field maxAltitude number

---@class Duck : Animal, Flyable
---@field private featherColor string
---@field public quack fun(self: Duck): string
local Duck = {}
```

Syntax and attributes:

- `---@class Name` defines a class or interface.
- Single inheritance: `---@class Dog : Animal`.
- Multiple inheritance: `---@class Duck : Animal, Flyable, Swimmable`.
- Generic class: `---@class Container<T>`; the pattern `---@generic T` followed
  by `---@class Stack<T>` is also documented.
- `---@class (exact) Point`: forbids dynamically added fields.
- `---@class (partial) Animal`: allows extending an existing class.
- Interfaces are defined with `@class` and used as bases.

Fields:

```lua
---@class User
---@field public id number
---@field private cache table
---@field protected token? string
---@field [string] any
```

- Access modifiers: `public`, `private`, `protected`, `package`.
- Optional field: `name? Type`.
- Index signature: `---@field [string] any` or `[key_type] value_type`.
- In table types, `readonly` before a field is also recognized.

### Aliases and enums

```lua
---@alias ID number
---@alias HTTPMethod
---| 'GET'    # HTTP GET
---| 'POST'   # HTTP POST
---| 'DELETE' # HTTP DELETE

---@alias Result<T, E> { success: boolean, data: T, error: E }
---@alias Callback<T> fun(value: T): boolean
```

- `@alias Name Type` is a simple alias.
- `@alias Name` followed by `---| 'value' # desc` lines is an enum-style alias.
- `@alias Name<T> Type` allows generic aliases.

Enums based on a table:

```lua
---@enum HTTPStatus
local HTTPStatus = {
   OK = 200,
   NOT_FOUND = 404,
}

---@enum (key) Permission
local Permission = {
   READ = true,
   WRITE = true,
}
```

- `@enum Name`: the table values form the enum.
- `@enum (key) Name`: the table keys form the enum; it is the closest
  equivalent to the `@enum (key)` that `luagir` already emits.

### Functions and generics

```lua
---@generic T
---@param value T
---@return T
function identity(value) return value end

---@generic T : table
---@param obj T
---@return T
function clone(obj) return obj end
```

- `@generic T` declares a generic; `T : Constraint` adds a constraint.
- `@param name Type [description]` and `@param name? Type`.
- `@param ... any` for variadic parameters.
- `@return Type [name] [description]`; multiple consecutive `@return` tags
  represent multiple values.
- `@return_overload` declares correlated rows of multiple returns:
  `---@return_overload true, T` and `---@return_overload false, E`.
- `@overload fun(...): ...` adds alternative signatures.
- `@async` marks a function as asynchronous.
- `@nodiscard [reason]` indicates that the return value must not be ignored.

### Documentation and metadata

| Tag | Purpose |
| --- | --- |
| `---@meta [name]` | Marks the file as definitions/metadata only. |
| `---@module [name]` | Declares module information and exported types. |
| `---@type Type` | Forces the type of a variable/expression. |
| `---@cast variable [+/-]Type[, ...]` | Adds or removes types from a union. |
| `---@deprecated [reason]` | Marks as deprecated. |
| `---@diagnostic action: code[, ...]` | Disables/enables diagnostics (`disable`, `disable-next-line`, `disable-line`, `enable`). |
| `---@operator name(types): return` | Operator overloading (`add`, `sub`, `mul`, `div`, `mod`, `pow`, `unm`, `band`, `bor`, `bxor`, `bnot`, `shl`, `shr`, `concat`, `len`, `eq`, `lt`, `le`, `call`). |
| `---@see reference` | Reference to another symbol or URL. |
| `---@source path` | Origin of generated/imported code. |
| `---@version condition` | Lua version requirement. |

The parser also recognizes tags that may appear in generated code or metadata:
`@namespace`, `@using`, `@readonly`, `@as`, `@visibility`, `@language`,
`@schema`, `@attribute`, and `@return_cast`. Not all of them have extensive
public documentation; check
`crates/emmylua_parser/src/syntax/node/doc/tag.rs` before emitting them.

## Output contract for `luagir` (GIR → EmmyLua)

Most of the LuaLS emitter is portable to EmmyLua, but there are differences
that justify a separate emitter:

| GIR concept | Current LuaLS output | Proposed EmmyLua output | Difference |
| --- | --- | --- | --- |
| Header | `---@meta _` | `---@meta` or `---@meta <name>` | EmmyLua does not require the special `_` name; use the library/namespace name if association is desired. |
| Namespace | `---@class Gtk` + `local Gtk = {}` | Same; optionally `---@module Gtk` | `@module` is EmmyLua-specific. |
| Class | `---@class Gtk.Window : Gtk.Widget` | Same | Compatible. |
| Exact/partial class | `(shape)`/`(exact)` | `(exact)`/`(partial)` | EmmyLua documents `(partial)`; LuaLS does not use it the same way. Avoid backend-specific attributes if output is shared. |
| Properties | `---@field name type` | Add `public`/`private`/`protected` visibility if GIR provides it | EmmyLua supports explicit access control. |
| Methods | `function Class:method(...) end` | Same | Compatible. |
| Constructor | `---@overload fun(args: Class.ConstructorParams): Class` | Same, or `---@overload fun(...): Class` | Compatible; keep the current `ConstructorParams` type. |
| Key-based enum | `---@enum (key) Gtk.Orientation` | `---@enum (key) Gtk.Orientation` | Identical syntax; table values. |
| Bitfield | `---@alias Gtk.Flags { ... }` | Same or enum-style `@alias` | Compatible as a record/alias. |
| Callback | `fun(...)` / alias | Same | Compatible. |
| Namespace function | `---@param`, `---@return`, `function Gtk.fn()` | Same | Compatible. |
| Generics | `---@class Gio.AsyncResult<T>` or `---@generic T` | Same; EmmyLua supports both patterns | Keep `<T>` in the class name. |
| Constants | `---@alias Gtk.NAME value` | Same | Compatible. |
| Diagnostics | Not applicable | `---@diagnostic disable-next-line` only if stubs with suppressions are generated | Do not emit by default. |

Reduced EmmyLua output example:

```lua
---@meta Gtk

---@class Gtk
local Gtk = {}

---@enum (key) Gtk.Orientation
Gtk.Orientation = {
   HORIZONTAL = 0,
   VERTICAL = 1,
}

---@alias Gtk.Align 'fill' | 'center'

---@class Gtk.Widget : GObject.InitiallyUnowned
---@field public width_request integer
---@field public visible boolean
---@field private _child Gtk.Widget

---@param label? string
---@return Gtk.Widget
function Gtk.Widget.new(label) end
```

Compatibility notes:

- If the goal is for one file to work in both LuaLS and EmmyLua, stick to the
  common subset: `@meta`, `@class`, `@field`, `@enum (key)`, `@alias`, `@param`,
  `@return`, `@overload`, `@generic`, `fun(...)`, `T[]`, `table<K,V>`, and
  `{ ... }`.
- Avoid backend-specific attributes in shared output, such as LuaLS `(shape)`
  or EmmyLua `(partial)`.
- EmmyLua `@enum` is associated with an executable/declared Lua table; the
  current `luagir` pattern (`Gtk.Name = { ... }`) fits well.
- `@module` is not equivalent to `@meta`: if used, it must be accompanied by a
  coherent declaration/return so module resolution works.
- The EmmyLua emitter should parameterize visibility, the `@meta` header,
  `@module`, and alias/enum styles instead of duplicating all parsing logic.

## Limitations and considerations

- EmmyLua has a different analysis model from LuaLS; some Luacats annotations
  may parse but not behave exactly the same.
- The official EmmyLua documentation does not cover every tag recognized by the
  parser; treat undocumented tags as optional and do not emit them without
  validation.
- Diagnostics verification should be done with `emmylua_check`; do not assume
  that no errors in LuaLS implies compatibility.
- The current `@enum (key)` is portable; if `@enum` without `(key)` is emitted
  in the future, remember that it uses the table values as members.
- `workspace.library` loads the metadata, but ordering/precedence and `require`
  resolution may depend on `runtime.requirePattern` and the generated folder
  structure.

## References

- `docs/emmylua_doc/annotations_EN/README.md` and the files in
  `annotations_EN/`: official reference for each tag.
- `docs/config/emmyrc_json_EN.md`: `.emmyrc.json` keys, compatibility with
  `.luarc.json`, path rules, and full configuration.
- `docs/features/features_EN.md`: server feature overview.
- `crates/emmylua_parser/src/syntax/node/doc/tag.rs`: list and parsing of
  recognized tags.
- `README.md`: installation, auxiliary binaries, CLI, and LSP configuration.
