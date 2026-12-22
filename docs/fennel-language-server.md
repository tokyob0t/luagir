# Fennel Language Server

## Overview

`fennel-language-server` is a fork of `fennel-ls` focused on editing Fennel
with LSP. It is not a type analyzer: it does not interpret LuaLS/EmmyLua
annotations, does not infer types, and does not validate assignments. Its
additional information about external APIs comes from **docsets**: metadata
tables containing names, documentation, argument lists, and nested fields.

For `luagir`, this means Fennel Language Server is a
**documentation/completion** backend, not a typing backend. The current LuaLS
output must not be sent as-is: the emitter must transform the GIR model into
docsets (and, optionally, Fennel stubs if `require` support is desired).

- Binary: `fennel-ls` (the project keeps that executable name).
- Configuration: `.flsproject.fnl` (takes precedence) or `flsproject.fnl`.
- Project docsets: `<project>/.fennel-ls/docsets/*.lua` or `*.fnl`
  (auto-discovered).
- Global docsets: `$XDG_DATA_HOME/fennel-ls/docsets/`, by default
  `~/.local/share/fennel-ls/docsets/`.
- Base documentation: `README.md`, `docs/manual.md`, `docs/docsets.md`,
  `docs/linting.md`, `docs/lints.md`, `docs/fork.md`.
- Docset implementation: `src/fennel-ls/docs.fnl`,
  `src/fennel-ls/analyzer.fnl`, `src/fennel-ls/formatter.fnl`,
  `src/fennel-ls/inlay-hints.fnl`.
- Reviewed revision: `23e28eab2468a758d330a92612266ba7513f7ce1` (2026-12-12).

## Features

### `fennel-ls` base

- Fennel compilation/analysis and compiler error diagnostics.
- Completion for locals, fields, builtin globals, cross-file symbols, builtins,
  and macros.
- Hover for locals, fields, globals, builtins, symbols from other files, and
  macros.
- Go to definition and references for locals/fields; hover and completion for
  embedded Lua and standard library docstrings.
- Unused-variable detection and built-in lints (for example
  `unknown-module-field`, `unnecessary-method`, `unnecessary-tset`,
  `unnecessary-do`, `redundant-do`, `match-should-case`, `bad-unpack`,
  `var-never-set`, `op-with-no-arguments`, `multival-in-middle-of-call`).
- Support for `--lint file...` and `--fix [-y] file...`.
- Extraction of signatures and docstrings from Fennel definitions
  `(fn name [args] "docstring" ...)`.
- Population of `fnl/arglist`/`fnl/docstring` in internal metadata for hover,
  signature help, and inlay hints.

### Fork additions

- **Macros**: documentation hover for imported macros before expansion,
  completion of macro modules and keys, and signature help for macro calls.
- **Advanced completion**: destructuring keys from the value being destructured,
  including macro modules; `fn`/`λ` skeletons when the client supports
  snippets; auto-imports for modules and macros.
- **Visual**: `documentColor`/`colorPresentation` for `love.graphics.setColor`
  and `love.graphics.setBackgroundColor`; inlay hints naming arguments from
  `fnl/arglist`, including method calls.
- **Workspace**: `workspace/symbol`, cross-file references, module-field
  rename, workspace diagnostics, and document links for `require` strings,
  backed by a lazy index. File watchers and `workspace/didRenameFiles` keep the
  index up to date.
- **Project-local docsets**: automatic loading from `.fennel-ls/docsets/`.
- **Formatting**: optional via `fnlfmt` (`:fnlfmt true`), disabled by default.
- **Plugins**: load Lua/Fennel files that add custom lints.
- **Lua versions**: built-in libraries for Lua 5.1–5.5; `lua-version` in the
  configuration selects the one used for globals and diagnostics.

### Advertised LSP capabilities

The server implements: `textDocumentSync`, `completionProvider`,
`hoverProvider`, `signatureHelpProvider`, `definitionProvider`,
`referencesProvider`, `documentHighlightProvider`, `documentSymbolProvider`,
`codeActionProvider`, `documentLinkProvider`, `colorProvider`,
`documentFormattingProvider` (only when `fnlfmt` is enabled), `renameProvider`
(with `prepareProvider`), `inlayHintProvider`, `diagnosticProvider` (workspace),
`workspaceSymbolProvider`, and `workspace.fileOperations.didRename` for `.fnl`
and `.fnlm`.

## Configuration and integration

Example `.flsproject.fnl` at the project root:

```fennel
{:fennel-path "./?.fnl;./?/init.fnl;./generated/fennel/?.fnl"
 :macro-path "./?.fnlm;./?/init.fnlm;./?.fnl;./?/init-macros.fnl"
 :lua-version "lua5.4"
 :libraries {}
 :extra-globals ""
 :fnlfmt false
 :auto-import true}
```

Relevant keys:

| Key | Default value | Purpose |
| --- | --- | --- |
| `:fennel-path` | `./?.fnl;./?/init.fnl;src/?.fnl;src/?/init.fnl` | Fennel module `require` resolution paths. |
| `:macro-path` | includes `./?.fnlm`, `./?/init.fnlm`, `./?.fnl`, etc. | Paths for macro modules. |
| `:lua-version` | `lua5.4` | Lua version for builtin globals; accepts aliases and `union`/`intersection` depending on the implementation. |
| `:libraries` | `{}` | Map `name true/false` for global docsets; `false` disables an auto-discovered local docset. |
| `:plugins` | `[]` | Custom plugin/lint files. |
| `:extra-globals` | `""` | Space-separated list of allowed globals (useful when there is no docset). |
| `:fnlfmt` | `false` | Enables whole-document formatting using `fnlfmt-command`. |
| `:fnlfmt-command` | `"fnlfmt"` | Formatting executable. |
| `:auto-import` | `true` | Offers `(local x (require :module))` and macro auto-imports. |
| `:compiler-instruction-limit` | `-1` | Instruction limit when compiling a form; `-1` means no limit. |
| `:search-step-limit` | `1000` | Analyzer step limit per search. |
| `:lints` | table of enabled/disabled lints | Enables or disables specific lints. |

Integration with `luagir`:

1. Generate the docset, for example
   `<project>/.fennel-ls/docsets/Gtk.lua`.
2. Restart the LSP client; project docsets load automatically and take
   precedence over global docsets with the same name.
3. There is no need to add `{:libraries {:Gtk true}}` for local docsets; it is
   only needed for docsets installed in `~/.local/share/fennel-ls/docsets/`.
4. So that docset names are not reported as unknown globals, the docset must
   expose them as top-level keys; the server extracts those keys in
   `docs.get-all-globals` and uses them as `allowedGlobals`.

## Docset format

A docset is a Lua or Fennel file that returns a table. Each top-level key is a
global symbol; its value is a **binding** with metadata and, optionally, nested
fields.

Structure:

```lua
return {
   Gtk = {
      binding = "Gtk",
      metadata = {
         ["fls/itemKind"] = "Module",
         ["fnl/docstring"] = "GTK toolkit",
      },
      fields = {
         Window = {
            binding = "Gtk.Window",
            metadata = {
               ["fls/itemKind"] = "Class",
               ["fnl/docstring"] = "A top-level window",
            },
            fields = {
               new = {
                  binding = "Gtk.Window.new",
                  metadata = {
                     ["fls/itemKind"] = "Function",
                     ["fnl/arglist"] = { "label" },
                     ["fnl/docstring"] = "Create a new window from a label.",
                  },
               },
               show = {
                  binding = "Gtk.Window.show",
                  metadata = {
                     ["fls/itemKind"] = "Method",
                     ["fnl/arglist"] = { "self" },
                     ["fnl/docstring"] = "Make the window visible.",
                  },
               },
            },
         },
         Orientation = {
            binding = "Gtk.Orientation",
            metadata = {
               ["fls/itemKind"] = "Enum",
               ["fnl/docstring"] = "Window orientation.",
            },
            fields = {
               HORIZONTAL = {
                  binding = "Gtk.Orientation.HORIZONTAL",
                  metadata = {
                     ["fls/itemKind"] = "EnumMember",
                     ["fnl/docstring"] = "Horizontal orientation (0).",
                  },
               },
               VERTICAL = {
                  binding = "Gtk.Orientation.VERTICAL",
                  metadata = {
                     ["fls/itemKind"] = "EnumMember",
                     ["fnl/docstring"] = "Vertical orientation (1).",
                  },
               },
            },
         },
      },
   },
}
```

Binding fields:

| Field | Type | Purpose |
| --- | --- | --- |
| `binding` | string | Full symbol name. If it contains dots, it usually represents a module member (`module.symbol`); the top-level name without dots is interpreted as a global for lookup/completion purposes. |
| `metadata` | table | Presentation metadata. |
| `fields` | optional table | Sub-symbols indexed by name; traversed for completion/hover of `symbol.field`. |

Metadata keys used by this implementation:

| Key | Format | Purpose |
| --- | --- | --- |
| `fls/itemKind` | string with a `CompletionItemKind` name | Kind shown in completion/hover. Values recognized in `formatter.fnl`: `Text`, `Method`, `Function`, `Constructor`, `Field`, `Variable`, `Class`, `Interface`, `Module`, `Property`, `Unit`, `Value`, `Enum`, `Keyword`, `Snippet`, `Color`, `File`, `Reference`, `Folder`, `EnumMember`, `Constant`, `Struct`, `Event`, `Operator`, `TypeParameter`. |
| `fnl/arglist` | array of strings/symbols | Argument list for signature help, inlay hints, and documentation. |
| `fnl/docstring` | string | Markdown documentation/hover text. |
| `fls/fntype` | string | Internal function-kind metadata used by the server for Fennel functions (`fn`, `λ`, `lambda`); it is not a static type. It does not need to be emitted in external docsets. |

Loading and precedence rules:

- `.lua` and `.fnl` are valid; for a project docset, `.lua` wins over `.fnl`
  for the same library name.
- Project docsets are auto-discovered and enabled unless `:libraries` contains
  `{:name false}`.
- Global docsets require `:libraries {:name true}`.
- A project docset wins over a global docset with the same name.
- The file must return a table; if loading fails, `not-found` is reported.
- The library name is the file base name (without extension), not necessarily
  the docset root key.

## Limitations for GIR metadata

- **No type system**: there are no `@class`, `@field`, generics, unions, typed
  `@param`, typed `@return`, inheritance, or assignment checking. Docsets cannot
  express “`Gtk.Window.new` returns `Gtk.Window`” or that a property is
  `boolean`.
- **Docsets do not link to `require`**: the analyzer resolves
  `(require :module)` by looking for real files in `fennel-path`; docsets only
  provide allowed globals, hover, and completion for global symbols and nested
  fields. Therefore, a `Gtk.lua` docset does not give completion for
  `(local Gtk (require :Gtk))` unless a resolvable module exists.
- **Return types are unknown**: `lgi.require`, metatables, GObject constructors,
  and objects returned by functions are not modeled; the server cannot infer
  available methods on a return value.
- **Docset fields are static**: a tree of names (`Gtk.Window.show`,
  `Gtk.Orientation.HORIZONTAL`) can be documented, but inheritance and dynamic
  GObject class members cannot be registered.
- **No access control or GObject properties**: `get/set`, `construct`,
  `readable`, `writable`, signals, and callback parameters can only be reflected
  as text in `fnl/docstring` and as names in `fields`.
- **The fork advertises `documentColor` only for `love.graphics`**, not for
  arbitrary GIR APIs.
- **Docsets are loaded at startup/restart**; changes to generated files require
  restarting the client or triggering a server reload.

## Proposed strategy for `luagir` with Fennel LS

1. **Docset emitter** (`emitters/fennel.lua`):
   - One docset per GIR namespace, for example
     `.fennel-ls/docsets/Gtk.lua`.
   - Root key `Gtk` with `binding = "Gtk"`, `fls/itemKind = "Module"`.
   - `fields` for the namespace's classes, interfaces, records, enums,
     bitfields, functions, and constants.
   - Each class as a `Gtk.Window` binding (`itemKind = "Class"` or `"Struct"`),
     with `fields` for constructors, methods, properties, signals, and static
     members.
   - Functions as `Function`; instance methods as `Method`; constructors as
     `Constructor` or `Function`; properties as `Property`; constants as
     `Constant`; enums as `Enum` and their members as `EnumMember`; bitfields as
     `Enum`/`Struct` and their flags as `EnumMember`/`Constant`.
   - Populate `fnl/arglist` from GIR parameters (including `self` on methods if
     the docset is shown as a colon call) and `fnl/docstring` with GIR
     documentation and type details as text.
2. **Optional Fennel stubs**:
   - If `(require :Gtk)` or `(lgi.require :Gtk :4.0)` needs to resolve, generate
     minimal `.fnl` files on a path included in `fennel-path` with `(fn ...)`
     definitions and Fennel docstrings. Fennel LS only extracts
     signatures/docstrings from real definitions, not from types.
   - This route does not provide static typing for values returned by `lgi`; it
     only improves navigation/completion for declared symbols.
3. **Do not emit LuaLS/EmmyLua syntax in `.fnl` or docsets**:
   `---@class`, `---@field`, `---@param`, etc. are comments with no meaning for
   Fennel LS and must not appear in this backend.
4. **Recommended configuration**: document `.flsproject.fnl` with
   `:fennel-path` pointing to generated stubs (if used) and do not require
   `:libraries` for local docsets.

## References

- `README.md`: fork scope, added features, and links.
- `docs/manual.md`: configuration, options, lints, macro files, and the feature
  table by symbol kind.
- `docs/docsets.md`: full docset format, installation, priorities, and the LÖVE
  example.
- `src/fennel-ls/docs.fnl`: docset loading, local discovery, `.lua`/`.fnl`
  precedence, `get-global`, `get-all-globals`, and Lua version validation.
- `src/fennel-ls/analyzer.fnl`: `require` resolution through files, definition
  and field search, and metadata usage.
- `src/fennel-ls/formatter.fnl`: valid `fls/itemKind` values and hover/signature
  help formatting.
- `src/fennel-ls/inlay-hints.fnl`: use of `fnl/arglist` for hints.
- `test/data/fennel-ls/docsets/external.lua`: minimal example docset.
- `test/docsets.fnl`: tests for local/global docset loading.
