# Language Server Emitters

`luagir` parses GIR metadata into an intermediate model and renders annotation
files through a language-server-specific emitter. Parsers and handlers do not
target a specific LSP. The CLI selects the emitter with `--lsp`.

## Supported backends

| Name | Aliases | Module | Default |
| --- | --- | --- | --- |
| `luals` | `lua-language-server`, `lua_ls` | `luagir.emitters.luals` | Yes |
| `emmylua` | `emmylua-ls`, `emmylua_ls`, `emmylua-analyzer-rust` | `luagir.emitters.emmylua` | No |

```bash
luagir --lsp luals -D @luagir Gio-2.0 Gtk-4.0
luagir --lsp emmylua -D @luagir/emmylua Gio-2.0 Gtk-4.0
```

The same setting is available through the Lua API:

```lua
require('luagir')({ 'Gio-2.0', 'Gtk-4.0' }, {
    lsp = 'emmylua',
    docs = true,
    dependencies = true,
    include_paths = {},
    dest_directory = 'generated/emmylua',
})
```

An unknown backend fails before creating output files and lists the available
backends.

## Module layout

- `luagir/emitters/init.lua`: backend registry (`get`, `list`, `register`,
  `default`), aliases, and lazy loading of `luagir.emitters.<name>`.
- `luagir/emitters/common.lua`: shared renderer and configurable behavior used
  by the built-in backends.
- `luagir/emitters/luals.lua`: LuaLS configuration.
- `luagir/emitters/emmylua.lua`: EmmyLua configuration.

The generic generation flow lives in `luagir/init.lua`:

1. Load the GIR repository and its dependency graph.
2. Build a per-repository `Context` and shared type registry.
3. Parse constants, bitfields, enums, callbacks, functions, classes,
   interfaces, and records.
4. Render through the selected emitter.

Overrides (`luagir/overrides/<Namespace>-<Version>.lua`) are merged with
`luagir.overrides.default` and loaded before parsing. Local source checkouts
are searched first; the installed LuaRocks module path is used as fallback.

## Emitter interface

A backend is a table with these methods:

```lua
emitter:header(namespace) -> string[]
emitter:emitDoc(ctx, doc, indent?)
emitter:emitConstants(ctx, constants, docs_enabled)
emitter:emitBitfields(ctx, bitfields, docs_enabled)
emitter:emitCallbacks(ctx, callbacks, docs_enabled)
emitter:emitEnumerations(ctx, enumerations, docs_enabled)
emitter:emitFunctions(ctx, functions, docs_enabled)
emitter:emitClassProperties(ctx, ns_name, class, parent_classes, docs_enabled)
emitter:emitClassNotifySignals(ctx, ns_name, class, parent_classes)
emitter:emitClassSignals(ctx, ns_name, class, parent_classes, docs_enabled)
emitter:emitClassConstructorParams(ctx, ns_name, class, parent_classes, docs_enabled)
emitter:emitClassMethods(ctx, ns_name, methods, docs_enabled)
```

`common.new(config)` creates an emitter with the shared implementation. The
current configuration fields are:

| Field | Values | Purpose |
| --- | --- | --- |
| `name` | string | Backend name. |
| `meta` | string | Meta header line, currently `---@meta _`. |
| `return_mode` | `comma` or `lines` | Multiple returns on one tag or one `@return` per value. |
| `field_access` | `luals` or `plain` | Emit `(readonly)` field access in LuaLS. |

Backend-specific differences currently rendered:

- `luals`: multiple returns use `---@return T1, T2`; read-only GIR fields use
  `---@field (readonly)`.
- `emmylua`: multiple returns use consecutive `---@return` tags; fields are
  emitted without LuaLS access modifiers.

Both use the same portable annotations for classes, fields, generic aliases and
classes, `@enum (key)`, multiline enum aliases, callback function types,
`@overload` constructors, and `@meta _`.

## Adding a backend

1. Create `luagir/emitters/<name>.lua`. It can reuse `common.new` or implement
   the interface directly.
2. Add aliases to `aliases` in `luagir/emitters/init.lua` if needed.
3. Add the module to `luagir-0.1.1-3.rockspec`.
4. If the backend is a new canonical name rather than a module loaded through
   `get('<name>')`, add it to the default `order` list in
   `luagir/emitters/init.lua` or call `emitters.register('<name>', backend)`.
5. Add generation checks that validate the output with the target server's
   parser or checker.

`emitters.get` already attempts to load `luagir.emitters.<normalized-name>` for
unknown names, so a drop-in backend module works with
`luagir --lsp <normalized-name>` without changing the orchestration code.

## Validation

When changing an emitter, regenerate both backends and inspect syntax at least:

```bash
luagir --lsp luals -D /tmp/luagir-luals Gio-2.0
luagir --lsp emmylua -D /tmp/luagir-emmylua Gio-2.0
for file in /tmp/luagir-luals/*.lua /tmp/luagir-emmylua/*.lua; do luac -p "$file"; done
```

For the full workspace generation used during development:

```bash
luagir --lsp luals -D @luagir Gtk-4.0 Adw-1
luagir --lsp emmylua -D /tmp/luagir-emmylua Gtk-4.0 Adw-1
```

The runtime feature smoke test is independent of emitters:

```bash
lua tests/luagobject_features.lua
```

See `docs/lua-language-server.md` and `docs/emmylua-analyzer-rust.md` for the
annotation and analysis differences between the supported servers.
