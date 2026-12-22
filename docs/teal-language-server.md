# Teal Language Server

## Overview

`teal-language-server` is the Language Server Protocol implementation for
[Teal](https://github.com/teal-language/tl), a typed dialect of Lua. Unlike
LuaLS and EmmyLua, it does **not** analyze `---@` comments or LuaCATS-style
annotations. Teal types are part of the `.tl` source language and third-party
libraries are described with Teal declaration files (`.d.tl`).

The server is itself written in Teal and compiled to Lua under `gen/`. It uses
the Teal compiler (`tl`) as the type checker and lexer/parser, and uses
`tree-sitter-teal` through `ltreesitter` to identify tokens around the cursor
for completion, hover, definitions, and signature help.

For `luagir`, Teal is therefore a **separate emitter target**, not another
consumer of the existing LuaLS/EmmyLua output. A Teal backend must generate
`.d.tl` declaration files and module/global records rather than `---@class`
comments.

- Binary: `teal-language-server`.
- Current repository version: `0.3.0`.
- Reviewed revision: `87f2a958bafc6e8dc1e492977221e283e8b36a54`
  (2026-11-04).
- Teal compiler dependency: `tl == 0.24.8`.
- Runtime dependencies: `lua-cjson`, `argparse`, `luv == 1.52.1`,
  `lusc_luv >= 4.0`, `ltreesitter == 0.3.0`, and the bundled
  `tree-sitter-teal` C parser.
- Base documentation: `README.md`, `docs/type_report_lookups.md`, and the Teal
  book declaration/compiler documentation.
- Source layout: `src/teal_language_server/`; generated Lua is under `gen/`.

## Installation and running

Install from LuaRocks:

```bash
luarocks install teal-language-server
```

Windows release binaries are available on the GitHub Releases page. Building
from source uses `luarocks make` and requires a C compiler/toolchain capable of
building the bundled tree-sitter C sources.

The server speaks LSP over standard input/output. The documented CLI is:

```text
teal-language-server [--verbose=true] [--log-mode=none|by_proj_path|by_date]
```

The argument parser also exposes `-d/--debug` (`TRACE`, `DEBUG`, `INFO`, or
`WARNING`), `-L/--log-mode`, and a hidden `-C/--coverage` option used by the
test suite. Logging is disabled by default; when enabled, logs are written to
`~/.cache/teal-language-server`. `--verbose` is deprecated and sets the level to
`TRACE`.

Neovim with `lspconfig`:

```lua
local lspconfig = require("lspconfig")
lspconfig.teal_ls.setup({})
```

The platform process reads `rootUri` (or `rootPath` from older clients), changes
to the project directory, and loads `tlconfig.lua` from that directory.

## Features

- Go to definition (`textDocument/definition`).
- Go to type definition (`textDocument/typeDefinition`).
- Hover (`textDocument/hover`).
- Completion (`textDocument/completion`) with `.` and `:` triggers.
- Signature help (`textDocument/signatureHelp`) with `(` trigger.
- Diagnostics (`textDocument/publishDiagnostics`): lex/parse errors, Teal type
  errors, and configured warnings.
- Document synchronization: full-text changes on `didChange`; save triggers a
  debounced full environment rebuild and re-check of open documents.

### Advertised LSP capabilities

The server advertises:

```lua
textDocumentSync = {
   openClose = true,
   change = sync_kind.Full,
   save = { includeText = true },
}
hoverProvider = true
definitionProvider = true
typeDefinitionProvider = true
completionProvider = { triggerCharacters = { ".", ":" } }
signatureHelpProvider = { triggerCharacters = { "(" } }
```

It does not implement references, document highlights, rename, document or
workspace symbols, code actions, formatting, semantic tokens, or pull
diagnostics.

## How analysis works

### Document lifecycle

- `didOpen`: creates a `Document`, parses it with `tl.lex`/`tl.parse_program`,
  parses it with tree-sitter-teal, runs `tl.check` against the current Teal
  environment, and publishes diagnostics.
- `didChange`: full-text update; clears cached tokens/AST/type result and
  re-checks the open document against the existing environment.
- `didSave`: updates the document text and schedules a full environment rebuild.
  The updater waits for a short debounce window (about 100 ms) so batches of
  saves produce one rebuild, then recreates the `tl.Env`, clears every open
  document cache, and republishes diagnostics.
- `didClose`: removes the document from the open-document manager.

The server only keeps type-check results for open documents; closed workspace
files are loaded on demand through Teal's module loader and the generated type
environment.

### Teal environment construction

`ServerState` loads and validates `tlconfig.lua` at the project root. The
environment updater then:

1. Resets `package.path` and `package.cpath` to the original process values.
2. Prepends `include_dir` entries and `source_dir` to the Lua module search
   paths.
3. Discovers Lua paths by locating a local `<workspace>/*/bin/lua[.exe]` binary
   (or falling back to system `lua`) and running a small inline Lua script that
   activates `luarocks.loader` when available and prints `package.path` and
   `package.cpath`.
4. Creates a Teal environment with `tl.new_env` using `gen_compat`/`gen_target`
   defaults and `global_env_def` as `predefined_modules`.
5. Enables `env.report_types = true` and runs an initial check on
   `bootstrap.tl`.

Each document is checked with:

```lua
tl.check(ast, path, {
   feat_lax = is_lua_file and "on" or "off",
   feat_arity = "on",
}, env)
```

`.lua` files are checked in lax mode; unknown-variable warnings are also
suppressed for `.lua` files. The compiler's `TypeReport` populates `types`,
`globals`, `by_pos`, and `symbols_by_file` and provides the type information
used by the language features.

### Lookups used by features

- Hover: resolves the token's `TypeInfo` and renders function signatures,
  polymorphic function signatures, records, and enums as Markdown `teal` code
  blocks.
- Completion: resolves in-scope symbols, field chains, `self` methods for `:`,
  enum-keyed map keys, table-constructor fields, and type names in annotation
  positions. It uses `.`/`:` trigger characters and supports explicit completion
  requests.
- Definition: base symbols resolve to their declaration position; field
  accesses resolve to the field's type declaration when available, falling back
  to the enclosing record.
- Type definition: jumps to the declaration of the symbol's type.
- Signature help: resolves the called object, including chained calls, and uses
  AST argument names when available.
- Tree-sitter supplies node ranges and preceding expressions where the Teal
  report alone does not record call-result positions or whitespace inside table
  constructors.

## Type model and declarations

### Basic types and constructors

Teal types are written directly in `.tl` source and `.d.tl` declaration files:

- Primitives: `nil`, `boolean`, `integer`, `number`, `string`, `thread`, `any`.
  `integer` is a subtype of `number`.
- Arrays: `{number}`, `{{number}}`.
- Tuples: `{number, string, boolean}`.
- Maps: `{string:number}`.
- Functions: `function(a: number, b?: string): boolean, string`.
  Optional parameters use `b?`; variadic parameters use `...: T`; variadic
  returns use `T...`.
- Unions: `string | number | MyRecord`, narrowed with `is`.
- Records, interfaces, and enums are declared with `local` or `global`.
- Type aliases/nominal types use `local type Name = ...` or
  `global type Name = ...`.
- Generics use angle brackets: `record<T>`, `function<T>(...)`, and constraints
  such as `function<T is Shape>(...)`.

### Records, interfaces, and enums

```teal
local interface WidgetLike
   title: string
   present: function(self: WidgetLike)
end

local record Window is WidgetLike
   title: string
   width: integer
   present: function(self: Window)
   new: function(label?: string): Window
end

local enum Orientation
   "HORIZONTAL"
   "VERTICAL"
end
```

- Records are nominal: a table with matching fields does not automatically
  become a record; use `as` to cast.
- Records can implement one or more interfaces with `is`; records cannot inherit
  other records.
- Records can have a `where` clause, metamethod fields (`metamethod __call:
  ...`), nested records/enums/type declarations, and an array interface
  (`is {T}`).
- Interfaces are abstract records and may contain fields and function
  signatures.
- Enums are sets of **string** literals. Numeric runtime enum values are not part
  of Teal's enum type system.

### Declaration files (`.d.tl`)

Declaration files describe third-party Lua modules. They contain type
definitions, are resolved by module name through the project/LuaRocks search
paths, and are not executed.

Module-style declaration:

```teal
-- gtk.d.tl
local record Gtk
   enum Orientation
      "HORIZONTAL"
      "VERTICAL"
   end

   record Widget
      title: string
      orientation: Orientation
      present: function(self: Widget)
   end

   record Window
      title: string
      present: function(self: Window)
      new: function(label?: string): Window
   end
end

return Gtk
```

Consumers type the module through `require`:

```teal
local Gtk = require("gtk")

local window = Gtk.Window.new("Hello")
window:present()
```

Global declaration files use `global record`, `global interface`, `global
enum`, or `global type`:

```teal
-- luagobject.d.tl
global record GLib
   record List<T>
      data: T
      next: List<T>
   end
end

global record Gtk
   enum Orientation
      "HORIZONTAL"
      "VERTICAL"
   end

   record Widget
      title: string
      present: function(self: Widget)
   end
end
```

`global_env_def` in `tlconfig.lua` loads a declaration module into the compiler
environment so its `global` declarations are available without an explicit
`require`.

## Configuration (`tlconfig.lua`)

The server looks for `tlconfig.lua` in the initialized project root. It must
return a table. Validation errors abort initialization; unknown keys produce a
warning but do not abort.

```lua
return {
   source_dir = "src",
   build_dir = "gen",
   include_dir = { "generated/teal", "types" },
   global_env_def = "luagobject",
   gen_compat = "optional",
   gen_target = "5.3",
   disable_warnings = {},
   warning_error = {},
}
```

| Key | Type | Used by the LSP | Purpose |
| --- | --- | --- | --- |
| `source_dir` | string (relative) | Yes | Added to the Teal module search path. |
| `build_dir` | string (relative) | Validated only | Kept for `tlconfig.lua` compatibility with `tl`/Cyan. |
| `include_dir` | `{string}` | Yes | Additional module/declaration search paths, prepended to Lua paths. |
| `global_env_def` | string | Yes | Module name of a declaration file whose `global` entries are predefined in the environment. |
| `gen_compat` | `"off"`, `"optional"`, or `"required"` | Passed to Teal defaults | Compatibility code mode used by `tl`. |
| `gen_target` | `"5.1"` or `"5.3"` (server validator) | Passed to Teal defaults | Code-generation target passed to the Teal environment. |
| `disable_warnings` | `{string}` | Yes | Warning tags hidden from published diagnostics. |
| `warning_error` | `{string}` | Yes | Warning tags promoted to error severity. |
| `include` | `{string}` | Validated only | Accepted for `tlconfig.lua` compatibility; not used by this LSP snapshot. |
| `exclude` | `{string}` | Validated only | Accepted for `tlconfig.lua` compatibility; not used by this LSP snapshot. |
| `module_name` | string | Validated only | Accepted for `tlconfig.lua` compatibility. |
| `scripts` | `{string:{string}}` | Validated only | Accepted for `tlconfig.lua` compatibility. |
| `externals` | table | Ignored | Reserved for external tools; must be a table if present. |

`no_stdlib` is supported by the `tl` CLI but is not in this server's validated
config keys, so it should not be relied upon for language-server configuration.

## Output contract for `luagir` (GIR → Teal)

| GIR concept | Teal declaration representation | Notes |
| --- | --- | --- |
| Namespace | `local record Namespace ... end` + `return Namespace` in a module-named `.d.tl`, or `global record Namespace` with `global_env_def` | The file name/module path determines `require` resolution; generated `Gtk-4.0.d.tl` is not the same module name as `Gtk.d.tl`. |
| Class/interface | `record` for concrete objects; `interface` for abstract interfaces | Teal records are nominal and cannot inherit records; parent fields/methods must be flattened or modeled through interfaces. |
| Property | Record field `name: Type` | Dash-to-underscore naming applies; Teal has no per-field `(readonly)` access modifier comparable to LuaLS. |
| Method | `function(self: Class, ...): ...` field or record method declaration | Instance methods use explicit `self`; static methods use `Class.method` fields/functions. |
| Constructor | Function field returning the class, e.g. `new: function(...): Widget` | Use optional argument markers (`arg?`) where GIR permits omission. |
| Signal | Field such as `on_destroy: function(self: Widget)?` or a callable interface/record | Teal does not have LuaLS-style union of function shapes; dynamic `on_*` assignment may require `any` or explicit helper types. |
| Enum | `enum Name` with string members | Teal enums are string-only; numeric GIR values and numeric inputs need separate `number`/`integer` fields or unions. |
| Bitflags | String-enum/union/record composition with `number` and table forms | Teal has no native bitflag type; model accepted names, numeric values, and tables explicitly or fall back to `any` where exact runtime shapes cannot be represented. |
| Callback | `function(...): ...` or `local type Callback = function(...): ...` | Optional parameters use `?:`; multiple returns are a return list; `user_data` is omitted. |
| Async wrapper | Ordinary function returning finish results | Teal has no `@async`/coroutine annotation semantics; document `Gio.Async` context in comments and use normal return types. |
| Error/output returns | Multiple return types on function types | Teal has no `GError` special type or correlated `@return_overload` syntax. |
| Docs/overrides | Declaration file comments and explicit record fields | Teal comments are not a LuaCATS annotation system; overrides must be represented as declaration fields/functions. |

Reduced Teal declaration example for a LuaGObject-like namespace:

```teal
-- gtklike.d.tl
local record GtkLike
   enum Orientation
      "HORIZONTAL"
      "VERTICAL"
   end

   record Widget
      title: string
      orientation: Orientation
      present: function(self: Widget)
   end

   record Window
      title: string
      present: function(self: Window)
      new: function(title?: string): Window
   end
end

return GtkLike
```

For a global API (such as runtime globals provided by the embedding
environment), declare globals in a module referenced by `global_env_def` and
place the directory in `include_dir` or `source_dir`.

## Integration steps for generated Teal declarations

1. Generate `.d.tl` files whose names match the module names used by
   `require` (or a `global_env_def` module for globals).
2. Put the generated directory in `tlconfig.lua` under `include_dir` (or
   `source_dir` for modules inside the project).
3. When using global declarations, set `global_env_def` to the declaration
   module name.
4. Open the project in an editor using `teal-language-server`; save/reindex so
   the environment is rebuilt.
5. Run `tl check` in CI as an independent compiler check; the language server
   and `tl` share the Teal type model.

## Limitations and considerations

- Teal Language Server does not read `---@` comments or LuaLS/EmmyLua
  annotations. Existing `luagir --lsp luals`/`emmylua` output cannot be used as
  Teal typing metadata without a dedicated `.d.tl` emitter.
- Teal is nominal for records; GObject class inheritance and dynamic runtime
  types do not map directly to record inheritance (records cannot inherit
  records). Flatten fields or use interfaces as appropriate.
- Enum types are limited to string literals, while GIR enums/flags carry numeric
  runtime values. Numeric constants and bitflag sets need separate fields or
  broader types.
- There is no annotation-tag overload system equivalent to LuaLS `@overload`
  or EmmyLua `@return_overload`; use function types, unions, and multiple
  returns. The Teal compiler has limited polymorphic-function handling for Lua
  module interoperability, but it is not the annotation-driven overload model of
  the other servers.
- The server's advertised capability set is intentionally small compared with
  LuaLS and EmmyLua: no references, rename, workspace symbols, formatting, code
  actions, or semantic tokens.
- Diagnostics are published for open documents; full dependency/environment
  updates occur on save and are debounced. Large projects may need to save
  changes before dependent files reflect updated types.
- Type report lookups have known limitations documented in the repository:
  some tree-sitter token contexts and table-literal field definitions do not
  resolve to a precise location, and generic returns that resolve to a bare
  type variable can require a fallback lookup.
- `.lua` files are supported in lax mode, but Teal's checker is designed for
  typed `.tl` code; unknown-variable warnings are suppressed for `.lua` files.

## References

- `README.md`: installation, editor setup, CLI flags, and features.
- `docs/type_report_lookups.md`: `tl.TypeReport` structures and lookup behavior.
- `src/teal_language_server/server_state.tl`: capabilities and `tlconfig.lua`
  validation.
- `src/teal_language_server/analysis/document.tl`: lexing/parsing, diagnostics,
  type report lookup, and tree-sitter document helpers.
- `src/teal_language_server/analysis/env_updater.tl`: environment creation,
  path discovery, and debounced updates.
- `src/teal_language_server/handlers/language_features.tl`: completion, hover,
  and signature help.
- `src/teal_language_server/handlers/definitions.tl`: definition and type
  definition.
- `src/teal_language_server/handlers/document_sync.tl`: open/change/save/close
  lifecycle.
- `types/*.d.tl`: examples of Teal declaration files.
- Teal book: declaration files, compiler options, records, interfaces, enums,
  generics, functions, and union types (`https://teal-language.org/book/`).
