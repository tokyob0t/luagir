# LuaGObject and lgi

## Overview

LuaGObject and lgi are dynamic Lua bindings to libraries that expose
GObject-Introspection metadata: GLib, GObject, Gio, Gtk, Adw, Pango, and
others. They do not parse `.gir` XML files. At runtime they load `.typelib`
information through GIRepository and create Lua tables, classes, methods,
properties, enums, and flags on demand.

- lgi is the older upstream project.
- LuaGObject is a fork of lgi that shares much of its implementation and API,
  but uses GIRepository 2.0 (`GIRepository >= 2.80`) and adds newer fixes and
  overrides.
- In most code, migrating from lgi means replacing `require('lgi')` with
  `require('LuaGObject')`.

For `luagir`, these projects define the runtime contract that generated
annotations should describe. GIR XML is only the input; the Lua value shapes,
naming rules, and helper APIs come from LuaGObject/lgi.

References:

- LuaGObject documentation:
  `https://github.com/vtrlx/LuaGObject/tree/master/docs`
- LuaGObject source:
  `https://github.com/vtrlx/LuaGObject/tree/master/LuaGObject`
- lgi user guide:
  `https://github.com/lgi-devs/lgi/blob/master/docs/guide.md`
- lgi source:
  `https://github.com/lgi-devs/lgi/tree/master/lgi`

## Importing namespaces

The module does not modify globals; callers use the returned table:

```lua
local LuaGObject = require('LuaGObject')

local GLib = LuaGObject.GLib
local GObject = LuaGObject.GObject
local Gio = LuaGObject.Gio
local Gtk = LuaGObject.Gtk
```

Accessing `LuaGObject.Gtk` loads the latest version found. Use
`LuaGObject.require` when a specific version is required:

```lua
local Gst = LuaGObject.require('Gst', '0.10')
```

Namespaces are lazy-loaded. A namespace or component has `_resolve(deep)` to
force eager loading; with `deep = true`, nested components are resolved too:

```lua
local Gtk = LuaGObject.Gtk
local widget = Gtk.Widget:_resolve(true)
local Gio = LuaGObject.Gio:_resolve(true)
```

### Namespace symbols

A namespace table exposes GI symbols and caches them in internal categories.
The relevant loader categories are:

| GI info type | Runtime representation |
| --- | --- |
| `function` | Lua callable |
| `constant` | Constant Lua value |
| `enum` | Table of symbolic name to numeric value, with enum metatable |
| `flags` | Table of symbolic name to numeric value, with bitflags metatable |
| `struct`, `union` | Lua proxy object with fields and methods |
| `interface` | Interface type with methods/properties |
| `object` | Class type with constructors, methods, properties, and signals |

Internally LuaGObject uses categories such as `_class`, `_interface`,
`_struct`, `_union`, `_enum`, `_function`, and `_constant`. Symbols can also be
loaded via a per-symbol `_precondition` hook used by namespace overrides.

## Type mapping

| GIR/GLib type | Lua representation | Notes |
| --- | --- | --- |
| `void` | No value | Ignored in returns and parameters. |
| `gboolean` | `boolean` | `true` or `false`. |
| Numeric types | `number` | Includes signed/unsigned and 64-bit integers as Lua numbers. |
| Enum | String symbolic name, or number | Primary form is the uppercased value name, e.g. `"START"`. Numeric values are also accepted. |
| Bitflags | String, number, or table of flags | Primary form is a list or set of uppercased flag names. Numeric values are also accepted. |
| String (`gchar *`, UTF-8) | `string` | UTF-8 encoded. |
| C arrays, `GArray`, `GList`, `GSList` | Lua array | Converted to 1-based arrays. |
| `GHashTable` | Lua table | Keys and values map directly to Lua table keys and values. |
| Byte arrays | `string` from C; `string` or table to C | 1-byte elements are treated as byte buffers. |
| Class, struct, union | LuaGObject proxy object | `nil` can pass `NULL` only where GI marks the value nullable/`allow-none`. |
| `gpointer` | `lightuserdata` | From Lua, strings, LuaGObject instances, and binary buffers can also be accepted. |
| Callback | Lua function, callable table/userdata, or coroutine | The associated `user_data` argument is hidden. |
| `GType` | String type name | E.g. `"GtkWindow"`; see `GObject.Type`. |
| Output parameters | Additional return values | In/out parameters are accepted as inputs and also returned. |

Optional parameters at the end of a call may be omitted. Passing `nil` for a
boolean parameter is treated as `false`; in LuaGObject, `nil`/omitted enum and
bitflag parameters are treated as `0`.

## Functions and methods

Instance methods use Lua's colon syntax. Static functions and class
constructors use dot syntax:

```lua
local window = Gtk.Window()
window:present()

local title = Adw.WindowTitle.new('Window', 'made with LuaGObject')
```

Methods can also be invoked as functions on a type, though this bypasses
dynamic dispatch for overridden methods:

```lua
Gtk.Window.present(window)
```

### Return values and output parameters

A C return value appears first, followed by output parameters as additional Lua
return values. In/out parameters are passed as input and also returned.

Some GLib APIs return a boolean only to indicate whether an output argument was
filled. LuaGObject/lgi omit that "phantom" boolean and return `nil` for the
output arguments when the operation fails:

```lua
local iter = model:get_iter_first()
if not iter then
    -- failure
end
```

### Errors

Functions with `GError **` output parameters expose the error as a Lua return
value instead of raising it through Lua. The exact number and order of results
follow the generated callable; for example, a file operation may return a
result and a `GLib.Error` value.

LuaGObject provides helpers on `GLib.Error`:

```lua
local err = GLib.Error.new(
    GLib.FileError,
    'NOENT',
    'no such file or directory'
)

local bytes, _, err = file:load_bytes()
if err and err:matches(GLib.FileError, 'NOENT') then
    -- handle the error
end
```

An enum declared with `glib:error-domain` can be used as the error domain
instead of a numeric quark, and its error-code nicknames can be used as code
strings in LuaGObject.

### Callbacks and coroutines

A Lua function, or a callable table/userdata, can be passed where GI expects a
callback. The callback's `user_data` parameter is ignored automatically.

A coroutine can also be passed as a callback. It is resumed with the callback
arguments as the results of the suspended `coroutine.yield()`. The callback
finishes when the coroutine returns, or when it yields again; the yielded values
or final return values become the callback's return values.

Callback errors are not swallowed: they propagate into the caller's Lua stack,
so use `pcall` around calls that may trigger a callback if the error must be
handled.

## Objects, classes, and signals

Classes and interfaces support inheritance and interface methods. Runtime
object types are discovered from GType, so no explicit cast is needed:

```lua
local builder = Gtk.Builder()
builder:add_from_file('demo.ui')

local window = builder:get_object('window1')
window:present() -- actual runtime type is Gtk.Window

local action = builder:get_object('action1')
action.sensitive = false
```

Useful pseudo-properties and methods:

- `object._class`: the GObject class object.
- `object._type`: the runtime LuaGObject type, with `is_type_of`.
- `Type:is_type_of(value)`: checks whether a value is an instance of a type.
- `object._parent`: parent type used for subclassing.

### Constructing objects

Calling a class creates an instance. A table argument initializes properties,
fields, and signals. Property and signal names use underscores instead of
dashes:

```lua
local window = Adw.ApplicationWindow {
    title = 'Window made using LuaGObject',
    default_width = 640,
}
```

Nested table constructors can create widget trees where LuaGObject provides
container overrides:

```lua
local view = Adw.ToolbarView {
    content = Adw.StatusPage {
        description = 'Hello, LuaGObject!',
    },
    top_bars = Adw.HeaderBar {
        title_widget = Adw.WindowTitle.new('Window', 'LuaGObject'),
    },
}
```

### Accessing properties

Properties use `.`; `window.can-focus` in GObject becomes `window.can_focus` in
Lua:

```lua
window.can_focus = true
view.top_bar_style = Adw.ToolbarStyle.FLAT
view.top_bar_style = 'FLAT' -- same value as the enum constant
```

### Signals

A signal `name` is exposed as `on_name`, with dashes converted to underscores.
Assigning a function connects it. The emitting object is always the first
argument, and Lua's method syntax works too:

```lua
local window = Gtk.Window()

window.on_destroy = function(w)
    assert(w == window)
end

function window:on_destroy()
    assert(self == window)
end
```

Signal details use indexing:

```lua
window.on_notify['is-active'] = function(self, pspec)
    print(pspec.name, self.is_active)
end
```

For explicit connection options, use `:connect`:

```lua
local function handler(self, pspec)
    print(pspec.name)
end

window.on_notify:connect(handler, 'is-active', false)
```

For signals missing from the typelib, LuaGObject adds
`object:connect_signal(name, handler, detail, after)`; it returns a handler ID
that can be passed to `GObject.signal_handler_disconnect(object, id)`. To emit a
signal from Lua, call the slot as a method:

```lua
window:on_destroy()
```

### Subclassing

Create a namespace with `LuaGObject.package`, then a class with
`namespace:class(name, parent[, interfaces])`:

```lua
local MyApp = LuaGObject.package('MyApp')
local Gtk = LuaGObject.Gtk

MyApp:class('MyWidget', Gtk.Widget)

function MyApp.MyWidget:do_show()
    -- Override a virtual method with the do_ prefix.
    self.priv.visible = true
end
```

Each subclass has:

- `self.priv`: Lua table for instance state.
- `do_<method>`: overridable virtual methods. Overrides must be installed before
  the first instance is created.
- `_property`: table of `GObject.ParamSpec` instances for new properties.
- `_property_get`, `_property_set`: custom property accessors.

## Structs and unions

Structs and unions are constructed by calling their type. The result is
zero-initialized unless a table or constructor initializes it. If the struct
has a `new` constructor, calling the struct maps to that constructor:

```lua
local color = Gdk.RGBA { alpha = 1 }
color.green = 0.5
print(color.red, color.green, color.alpha)

local loop = GLib.MainLoop(nil, false)
loop:run()
```

Fields use `.field`; methods use `:`.

## Enums, bitflags, and constants

LuaGObject/lgi create a namespace table for every enum and bitflag type. The
table maps uppercase symbolic names to numeric values, and supports reverse
lookup by indexing with a number.

### Enums

Enum parameters primarily accept uppercase symbolic strings:

```lua
local label = Gtk.Label()
label.halign = 'START'
label.halign = Gtk.Align.START -- equivalent numeric constant
```

Numeric enum values are also accepted. Unknown numeric values when reverse
mapping return the number unchanged in the current LuaGObject/lgi source. Some
older lgi documentation shows `nil` for unknown values, so reverse lookup of
unknown values should not be relied upon:

```lua
assert(Gtk.Align[0] == 'FILL')
```

Enum values with an `error_domain` can be used to construct `GLib.Error`
objects:

```lua
local err = GLib.Error.new(GLib.FileError, 'NOENT', 'missing file')
```

### Bitflags

Bitflags accept a single name, a numeric value, or a table of names. In a table
with numeric keys, the values are flag names; in a set-style table, string keys
are also accepted. LuaGObject computes the bitwise OR of the values:

```lua
label:set_state_flags('INSENSITIVE')
label:set_state_flags { 'INSENSITIVE', 'BACKDROP' }
label:set_state_flags(32) -- numeric value, less readable
```

For cases where a list of names is ambiguous, use the bitflag table as a
pseudo-constructor with a mix of names and numbers:

```lua
label:set_state_flags(
    Gtk.StateFlags { 4, 'FOCUSED', Gtk.StateFlags.LINK }
)
```

Reverse lookup of a bitflag number returns a set-like table of active flags. In
the current implementation, active flag names are keys with value `true`; any
bits that cannot be decomposed into known flags are stored as a number at index
`1`. Presence checks use truthiness:

```lua
if Gtk.StateFlags[flags].SELECTED then
    -- selected flag is set
end

local active = Gtk.StateFlags[3]
-- active has ACTIVE/PRELIGHT entries; active[1] holds remaining bits if any
```

If a parameter is omitted or `nil` in LuaGObject, enum and flag parameters
default to `0`; booleans default to `false`.

## Gio.Async

Gio-style asynchronous functions normally exist in pairs: `<name>_async` or
`<name>` starts an operation, and `<name>_finish` retrieves the result inside a
callback. LuaGObject's `Gio` override scans all namespaces for these pairs and
synthesizes an `async_<name>` function that wraps the pair with Lua
coroutines.

The synthesized function must be called inside a `Gio.Async` context. It is
not available as a normal namespace function outside that context.

- `Gio.Async.call(func[, cancellable[, io_priority]])`: returns a function that
  runs `func` with a private GLib main loop and returns the coroutine's results
  synchronously.
- `Gio.Async.start(func[, cancellable[, io_priority]])`: returns a function that
  starts `func` in the background and returns when the coroutine is resumed.
- `Gio.Async.cancellable` and `Gio.Async.io_priority`: context-default values,
  inherited from the enclosing async coroutine when not explicitly supplied.
  The default priority is `GLib.PRIORITY_DEFAULT`.

Inside the async context, calls to `async_<name>` do not take `cancellable` or
`io_priority`; those values come from the context. The wrapper also fills in
the callback argument and resumes the coroutine when the operation completes.

Example using `Gio.Async.call`:

```lua
local function read_config(path)
    local file = Gio.File.new_for_path(path)
    local info = file:async_query_info('standard::size', 'NONE')
    local stream = file:async_read()
    local bytes = stream:async_read_bytes(info:get_size())
    stream:async_close()
    return bytes.data
end

local data = Gio.Async.call(read_config)('/etc/hosts')
print(data)
```

Starting the same operation in the background from a signal handler:

```lua
local function dump_file(filename)
    local file = Gio.File.new_for_path(filename)
    local info = file:async_query_info('standard::size', 'NONE')
    local stream = file:async_read()
    local bytes = stream:async_read_bytes(info:get_size())
    print(bytes.data)
    stream:async_close()
end

function window.child.button:on_clicked()
    Gio.Async.start(dump_file)('/etc/passwd')
end
```

LuaGObject 0.10.0 added support for pairs where the async initiator has no
`_async` suffix: `<name>` together with `<name>_finish`. The wrapper generation
is runtime behavior and does not appear as ordinary GIR functions.

For a single low-level async call, it is also possible to call the original
`_async` method with a coroutine as callback, but `Gio.Async` is preferred
because it handles the main-loop and cancellation details.

## Namespace overrides

LuaGObject adds APIs that are not present in `.gir`/`.typelib` data. These are
loaded per namespace (and lazily for some symbols):

- `Gio.Async`: synthetic async wrappers described above.
- `Gio.Initable` / `Gio.AsyncInitable`: initialization helpers.
- `Gio.InputStream`: compatibility handling for older GI metadata.
- `GLib.Error` and `GLib.Error:matches`: symbolic error domains/codes.
- `GLib.Bytes`: `#bytes` returns length; `.data` returns bytes.
- `GLib.MarkupParser` / `GLib.MarkupParseContext`: safer parser API; markup
  start-element attributes are passed as one key/value table; `len` arguments
  are optional where documented.
- `GLib.Source` / `GLib.SourceFuncs`: `.prepare` pseudo-property and table
  constructor for callback functions.
- `GLib.Timer`: lifecycle/memory management fixes.
- `GLib.Variant`: extensive convenience overrides.
- `Gtk.Widget` (GTK 4): `.width`, `.height`, `.children`, and
  `.extra_css_classes` pseudo-properties.
- GTK 4 container constructors (`Gtk.Box`, `Gtk.FlowBox`, `Gtk.ListBox`,
  `Gtk.Stack`, `Gtk.Notebook`, `Gtk.Grid`): accept child widgets in the table
  constructor.
- Adw container constructors and pseudo-properties (for example
  `Adw.HeaderBar.start_packs`, `Adw.ActionRow.prefixes`, and
  `Adw.ToolbarView.top_bars`).
- GTK 3 overrides: `GTK_CONTAINER_ADD_WITH_PROPERTIES`-style constructors,
  `window.property[child]`, `builder.objects`, `Gtk.Builder` signal helpers,
  `Gtk.TreeModel` indexing and `pairs`, and related TreeView helpers.

### GObject basics

- `GObject.Type`: GType values are represented as type-name strings. Fundamental
  constants are available as `GObject.Type.INT`, `GObject.Type.STRING`, etc.
  `GObject.Type.type(name)` returns the loaded LuaGObject type for a GType name.
- `GObject.Value`: wrappers around `GValue`; call
  `GObject.Value([gtype[, value]])` and use `.gtype` and `.value` for access.
  Reading `.value` performs unboxing, writing performs boxing.
- `GObject.Closure`: create with `GObject.Closure(callable)`. When invoked, it
  receives and returns `GObject.Value` instances.

## Threading, logging, and native interoperability

- LuaGObject uses an internal Lua-state lock when callbacks or signals arrive
  from other threads. With a GLib main loop this is normally automatic. When
  using another main loop, call `LuaGObject.yield()` to temporarily release the
  lock so queued callbacks/signals can run.
- Logging uses `LuaGObject.log.domain(name)`, returning functions `message`,
  `warning`, `critical`, `error`, and `debug` that use Lua `string.format`
  conventions.
- `object._native` returns a lightuserdata pointer. A lightuserdata pointer from
  C can be passed to the corresponding constructor to wrap the native object.

## LGI and LuaGObject differences to keep in mind

- LGI is the older upstream; LuaGObject is the maintained fork with
  GIRepository 2.0.
- LuaGObject adds explicit default-to-zero handling for omitted/nil enum and
  bitflag arguments, `connect_signal`, broader GTK 4/Adw overrides, and the
  `<name>`/`<name>_finish` async-pair style.
- Both use the same uppercase symbolic naming and Lua value conversion model for
  the core types described above.
- The reverse lookup implementation in both returns the original number when an
  enum value has no known name, even though older lgi guide examples show `nil`.
- The actual bitflag reverse lookup result uses `true` entries for active flag
  names and `[1]` for unmatched numeric bits; do not depend on a particular
  numeric value being stored under a flag name.

## Type model for `luagir`

The following GIR declarations need special handling when generating metadata
for LuaGObject/lgi:

| GIR declaration | LuaGObject runtime behavior | Metadata implication |
| --- | --- | --- |
| `<enumeration>` | Table `Namespace.Enum` maps uppercase names to numbers; values are strings or numbers; reverse lookup by number; `nil` defaults to `0`; optional error domain. | Generate enum constant table plus value type that reflects symbolic names (and numeric compatibility). Include member docs/deprecation when available. |
| `<bitfield>` | Table `Namespace.Flags` maps uppercase names to numbers; inputs accept name, number, list, or set; output is a set table with `[1]` remainder; reverse lookup returns a set; `nil` defaults to `0`. | Do not model flags as simple arrays. Distinguish the namespace constant table, accepted input forms, and returned set shape. |
| `<function>` / `<method>` | Input args become Lua args; return value comes first; output/in-out args are added as extra returns; `user_data` hidden; phantom booleans omitted. | Parameter/return annotations must account for output values and hidden callback data. |
| Async `<name>_async` + `<name>_finish` pair | Synthesizes `async_<name>` inside `Gio.Async` context; may also use `<name>` + `<name>_finish`. | Generate documented async wrappers in addition to the raw GIR functions, without confusing them with ordinary globals. |
| Callback parameter | Accepts Lua function/callable/coroutine; context parameter hidden. | Callback parameter types should omit `user_data` and use a callable function type. |
| `<class>` / `<interface>` | Constructors, properties (dash-to-underscore), methods, signals (`on_` prefix), dynamic runtime type. | Generate classes, constructor params, properties, signals, and pseudo-properties from overrides. |
| `<record>` / `<union>` | Callable constructors, fields, and methods; table initialization; `.new` may map to call. | Generate struct/union classes with fields and constructors. |
| Override APIs | Extra methods, pseudo-properties, constructors, and helpers not in GIR. | Keep namespace overrides declarative and merge them with generated types; do not hardcode namespace behavior in emitters. |

This is the reference for the pending `luagir` refactor: parsers should retain
the GIR metadata needed to preserve the runtime distinctions above, and the
LuaLS/EmmyLua emitters should render the appropriate annotations for the target
backend.
