#!/usr/bin/env lua
-- Feature smoke tests for LuaGObject/lgi.
-- Run with: lua tests/luagobject_features.lua

local function repr(value)
    if type(value) == 'string' then
        return string.format('%q', value)
    end
    return tostring(value)
end

local function eq(actual, expected, label)
    if actual ~= expected then
        error(
            ('%s: expected %s, got %s'):format(
                label or 'assertion',
                repr(expected),
                repr(actual)
            ),
            2
        )
    end
end

local function check(condition, message)
    if not condition then
        error(message or 'assertion failed', 2)
    end
end

local function near(actual, expected, epsilon, label)
    epsilon = epsilon or 0.0001
    if type(actual) ~= 'number' or math.abs(actual - expected) > epsilon then
        error(
            ('%s: expected %s +/- %s, got %s'):format(
                label or 'assertion',
                repr(expected),
                repr(epsilon),
                repr(actual)
            ),
            2
        )
    end
end

local passed, failed, skipped = 0, 0, 0

local function skip(reason)
    error({ skip = reason or 'skipped' }, 0)
end

local function run_test(name, fn)
    io.write(string.format('%-54s ', name))
    io.flush()

    local ok, err = xpcall(fn, function(e)
        if type(e) == 'table' and e.skip then
            return e
        end
        return debug.traceback(tostring(e), 2)
    end)

    if ok then
        passed = passed + 1
        print('PASS')
    elseif type(err) == 'table' and err.skip then
        skipped = skipped + 1
        print('SKIP (' .. err.skip .. ')')
    else
        failed = failed + 1
        print('FAIL')
        print('  ' .. tostring(err):gsub('\n', '\n  '))
    end
end

local function shell_quote(value)
    return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

local function run_gtk3_child()
    local LuaGObject = require('LuaGObject')
    local Gtk = LuaGObject.require('Gtk', '3.0')

    eq(Gtk.get_major_version(), 3)
    Gtk.init_check()

    local win = Gtk.Window { title = 'Gtk3 feature test', default_width = 300 }
    local button = Gtk.Button { label = 'Click' }
    local grid = Gtk.Grid { { button, width = 2 } }
    win:add(grid)

    eq(grid.property[button].width, 2)
    check(win.child ~= nil)

    local box = Gtk.Box()
    box.width = 300
    eq(box.width_request, 300)

    local xml = [[
<interface>
  <object class="GtkButton" id="btn">
    <property name="label">Hello</property>
    <signal name="clicked" handler="on_clicked"/>
  </object>
</interface>
]]
    local builder = Gtk.Builder.new_from_string(xml, #xml)
    check(builder ~= nil)
    eq(builder.objects.btn:get_label(), 'Hello')

    local clicked = false
    builder:connect_signals {
        on_clicked = function()
            clicked = true
        end,
    }
    builder.objects.btn:clicked()
    eq(clicked, true)

    local toplevels = Gtk.Window.list_toplevels()
    check(type(toplevels) == 'table' and #toplevels >= 1)
end

if arg and arg[1] == '--gtk3-child' then
    local ok, err = xpcall(run_gtk3_child, debug.traceback)
    if not ok then
        io.stderr:write(tostring(err), '\n')
        os.exit(1)
    end
    os.exit(0)
end

local LuaGObject = require('LuaGObject')
local GLib = LuaGObject.GLib
local GObject = LuaGObject.GObject
local Gio = LuaGObject.Gio

local gtk4

local function ensure_gtk4()
    if gtk4 == nil then
        local ok, result = pcall(function()
            local Gtk = LuaGObject.Gtk
            local initialized = Gtk.init_check()
            if not initialized then
                return nil
            end
            return Gtk
        end)
        gtk4 = ok and result or false
    end
    if not gtk4 then
        skip('GTK 4 or display not available')
    end
    return gtk4
end

local function with_temp_file(contents, fn)
    local path = os.tmpname()
    local handle, err = io.open(path, 'w')
    if not handle then
        error('could not create temp file: ' .. tostring(err))
    end
    handle:write(contents)
    handle:close()

    local ok, result = pcall(fn, path)
    os.remove(path)
    if not ok then
        error(result, 0)
    end
    return result
end

local function async_read_file(path)
    local file = Gio.File.new_for_path(path)
    local info = file:async_query_info('standard::size', 'NONE')
    local stream = file:async_read()
    local bytes = stream:async_read_bytes(info:get_size())
    stream:async_close()
    return bytes.data
end

run_test('module import and versioned namespace require', function()
    eq(type(LuaGObject), 'table')
    eq(type(GLib), 'table')
    eq(type(Gio), 'table')
    eq(LuaGObject.require('Gio', '2.0'), Gio)
    eq(pcall(LuaGObject.require, 'Gio', '99.0'), false)
    eq(type(GLib._resolve), 'function')
    eq(GLib:_resolve(), GLib)
end)

run_test('scalar, string, and boolean type mapping', function()
    eq(GLib.ascii_tolower(65), 97)
    eq(GLib.ascii_strdown('HELLO', -1), 'hello')
    eq(GLib.utf8_strlen('héllo', -1), 5)
    eq(GLib.str_has_prefix('hello', 'he'), true)
    eq(GLib.str_has_prefix('hello', 'xx'), false)
end)

run_test('array and GList type mapping', function()
    local parts = GLib.strsplit_set('abc:def/ghi', ':/', -1)
    eq(type(parts), 'table')
    eq(#parts, 3)
    eq(parts[1], 'abc')
    eq(parts[2], 'def')
    eq(parts[3], 'ghi')

    local languages = GLib.get_language_names()
    eq(type(languages), 'table')
    check(#languages >= 1)

    local Gtk = ensure_gtk4()
    local win = Gtk.Window()
    local toplevels = Gtk.Window.list_toplevels()
    eq(type(toplevels), 'table')
    check(#toplevels >= 1)

    local found = false
    for _, item in ipairs(toplevels) do
        if item._native == win._native then
            found = true
            break
        end
    end
    eq(found, true, 'toplevel list contains window')
end)

run_test('struct fields, native pointers and record wrapping', function()
    local Gdk = LuaGObject.Gdk
    local color = Gdk.RGBA {
        red = 0.1,
        green = 0.2,
        blue = 0.3,
        alpha = 1,
    }

    near(color.red, 0.1)
    near(color.green, 0.2)
    near(color.blue, 0.3)
    near(color.alpha, 1)

    color.green = 0.5
    near(color.green, 0.5)

    local record = GObject.EnumValue()
    local pointer = record._native
    eq(type(pointer), 'userdata')
    eq(GObject.EnumValue(pointer), record)
end)

run_test('enum constants, strings, numbers and reverse lookup', function()
    eq(Gio.BusType.NONE, 0)
    eq(Gio.BusType.SYSTEM, 1)
    eq(Gio.BusType[0], 'NONE')
    eq(Gio.BusType[1], 'SYSTEM')
    eq(Gio.BusType[12345], 12345)

    local Gtk = ensure_gtk4()
    local label = Gtk.Label { label = 'enum-test' }

    label.halign = 'START'
    eq(label.halign, 'START')
    eq(label:get_halign(), 'START')

    label.halign = Gtk.Align.END
    eq(label.halign, 'END')
    eq(Gtk.Orientation[0], 'HORIZONTAL')
    eq(Gtk.Orientation[1], 'VERTICAL')
end)

run_test('bitflags input, reverse lookup, remainder and constructor', function()
    eq(GLib.AsciiType.ALNUM, 1)
    eq(GLib.AsciiType.ALPHA, 2)

    local flags = GLib.AsciiType[3]
    check(flags.ALNUM)
    check(flags.ALPHA)

    local with_remainder = GLib.AsciiType[2049]
    check(with_remainder.ALNUM)
    eq(with_remainder[1], 2048)

    eq(GLib.AsciiType { 1, 'ALPHA' }, 3)
    eq(GLib.AsciiType { ALPHA = true }, 2)
    eq(Gio.FileQueryInfoFlags { 'NOFOLLOW_SYMLINKS' }, 1)

    local file = Gio.File.new_for_path('/etc/hosts')
    local info = file:query_info('standard::size')
    check(info:get_size() > 0, 'omitted flag parameter defaults to 0')

    local reverse_flags = Gio.FileQueryInfoFlags[1]
    check(reverse_flags.NOFOLLOW_SYMLINKS)
end)

run_test('GObject.Value enum and flag boxing', function()
    local Gtk = ensure_gtk4()

    local enum_value = GObject.Value(Gtk.Orientation, 'VERTICAL')
    eq(enum_value.value, 'VERTICAL')
    eq(enum_value.gtype, 'GtkOrientation')

    local flags_value = GObject.Value(
        Gio.FileQueryInfoFlags,
        { 'NOFOLLOW_SYMLINKS' }
    )
    eq(flags_value.gtype, 'GFileQueryInfoFlags')
    eq(type(flags_value.value), 'table')
    check(flags_value.value.NOFOLLOW_SYMLINKS)
end)

run_test('objects, properties, methods and dynamic types', function()
    local action = Gio.SimpleAction.new('feature-object', nil)
    eq(action.enabled, true)
    check(Gio.SimpleAction:is_type_of(action))
    check(GObject.Object:is_type_of(action))
    check(not Gio.SimpleAction:is_type_of('not-an-object'))
    eq(action._type, Gio.SimpleAction)
    check(action._class ~= nil)

    local file = Gio.File.new_for_path('/etc/hosts')
    eq(file:get_path(), '/etc/hosts')
end)

run_test('signals, notify details, signal query and disconnect', function()
    local action = Gio.SimpleAction.new('feature-signal', nil)
    local direct_events = 0

    action.on_activate = function(self)
        if self == action then
            direct_events = direct_events + 1
        end
    end
    action:activate(nil)
    eq(direct_events, 1)

    local method_events = 0
    local action2 = Gio.SimpleAction.new('feature-signal-method', nil)
    function action2:on_activate()
        method_events = method_events + 1
    end
    action2:activate(nil)
    eq(method_events, 1)

    local pad_events = 0
    local handler_id = action2.on_activate:connect(function()
        pad_events = pad_events + 1
    end)
    action2:activate(nil)
    eq(pad_events, 1)

    GObject.signal_handler_disconnect(action2, handler_id)
    action2:activate(nil)
    eq(pad_events, 1)

    local notified
    action.on_notify['enabled'] = function(_, pspec)
        notified = pspec.name
    end
    action.enabled = false
    eq(notified, 'enabled')
    eq(action.enabled, false)

    local signal_id = GObject.signal_lookup('notify', GObject.Object)
    check(signal_id ~= 0)
    local query = GObject.signal_query(signal_id)
    eq(query.signal_name, 'notify')
    eq(query.n_params, 1)
    eq(query.param_types[1], GObject.Type.name(GObject.Type.PARAM))
end)

run_test('subclassing, priv, virtual methods and custom properties', function()
    local pkg = LuaGObject.package('LuagirFeatureTestPkg')
    pkg:class('CustomObject', GObject.Object)

    local constructed = false
    function pkg.CustomObject:do_constructed()
        constructed = true
        self.priv.ready = true
    end
    function pkg.CustomObject:doubled(value)
        return value * 2
    end

    local obj = pkg.CustomObject()
    eq(constructed, true)
    eq(obj.priv.ready, true)
    eq(obj:doubled(21), 42)
    check(pkg.CustomObject:is_type_of(obj))
    check(GObject.Object:is_type_of(obj))

    pkg:class('PropertyObject', GObject.Object)
    pkg.PropertyObject._property['my-label'] = GObject.ParamSpecString(
        'my-label',
        'My Label',
        'Feature test property',
        'default',
        { 'READABLE', 'WRITABLE', 'CONSTRUCT' }
    )

    local stored
    function pkg.PropertyObject._property_get:my_label()
        return stored
    end
    function pkg.PropertyObject._property_set:my_label(value)
        stored = value
    end

    local prop_obj = pkg.PropertyObject()
    prop_obj.my_label = 'first'
    eq(prop_obj.my_label, 'first')
    eq(stored, 'first')

    local notifications = {}
    prop_obj.on_notify['my-label'] = function(_, pspec)
        notifications[#notifications + 1] = pspec.name
    end
    prop_obj.my_label = 'second'
    eq(notifications[1], 'my-label')

    local manual_events = 0
    local handler_id = prop_obj:connect_signal(
        'notify',
        function()
            manual_events = manual_events + 1
        end,
        'my-label'
    )
    prop_obj.my_label = 'third'
    eq(manual_events, 1)

    GObject.signal_handler_disconnect(prop_obj, handler_id)
    prop_obj.my_label = 'fourth'
    eq(manual_events, 1)
end)

run_test('native pointer, GType construction and GObject.Type', function()
    local raw = GObject.Object()
    local pointer = raw._native
    eq(type(pointer), 'userdata')
    eq(GObject.Object(pointer), raw)

    local icon = GObject.Object.new(Gio.ThemedIcon, { name = 'feature-icon' })
    check(Gio.ThemedIcon:is_type_of(icon))
    eq(icon._type, Gio.ThemedIcon)

    eq(GObject.Type.NONE, 'void')
    eq(GObject.Type.STRING, 'gchararray')
    eq(GObject.Type.name(GObject.Type.INT), 'gint')
    eq(GObject.Type.type('GObject'), GObject.Object)
    eq(GObject.Type.is_a(GObject.Object, GObject.Type.OBJECT), true)
end)

run_test('GObject.Value boxing and GObject.Closure creation', function()
    local empty = GObject.Value()
    eq(empty.gtype, nil)
    eq(empty.value, nil)

    local value = GObject.Value(GObject.Type.INT, 42)
    eq(value.gtype, GObject.Type.INT)
    eq(value.value, 42)
    value.gtype = GObject.Type.STRING
    eq(value.gtype, GObject.Type.STRING)
    eq(value.value, '42')
    value.value = 'changed'
    eq(value.value, 'changed')

    local boolean_value = GObject.Value(GObject.Type.BOOLEAN, true)
    eq(boolean_value.value, true)

    local closure = GObject.Closure(function()
        return 1
    end)
    check(closure ~= nil)
    eq(type(closure), 'userdata')
end)

run_test('GLib Timer, logging domains and yield', function()
    local timer = GLib.Timer()
    GLib.usleep(1000)
    local first = timer:elapsed()
    GLib.usleep(1000)
    local second = timer:elapsed()
    check(type(first) == 'number' and type(second) == 'number')
    check(second > first)

    timer:stop()
    local stopped = timer:elapsed()
    check(timer:elapsed() == stopped)

    local log = LuaGObject.log.domain('luagir-feature-test')
    eq(type(log.message), 'function')
    eq(type(log.warning), 'function')
    eq(type(log.critical), 'function')
    eq(type(log.error), 'function')
    eq(type(log.debug), 'function')

    eq(pcall(LuaGObject.yield), true)
end)

run_test('GLib.Bytes, Gio streams, file contents and error return', function()
    local bytes = GLib.Bytes.new('hello')
    eq(#bytes, 5)
    eq(bytes.data, 'hello')

    local stream_input = Gio.MemoryInputStream.new_from_data('line')
    local data_stream = Gio.DataInputStream.new(stream_input)
    local line, length = data_stream:read_line()
    eq(line, 'line')
    eq(length, 4)
    local eof_line, eof_length = data_stream:read_line()
    eq(eof_line, nil)
    eq(eof_length, 0)

    with_temp_file('file contents', function(path)
        local file = Gio.File.new_for_path(path)
        local contents, etag = file:load_contents()
        eq(contents, 'file contents')
        eq(type(etag), 'string')
    end)

    local missing = Gio.File.new_for_path('/definitely/not/a/luagir/file')
    local success, err = missing:load_contents()
    eq(success, false)
    check(GLib.Error:is_type_of(err))
    check(err.message:find('No such file', 1, true) ~= nil)
end)

run_test('GLib.Error construction, domains and matches', function()
    local err = GLib.Error.new(GLib.FileError, 'NOENT', 'missing file')
    eq(err.message, 'missing file')
    eq(err.domain, GLib.FileError)
    eq(err.code, 'NOENT')
    eq(err:matches(GLib.FileError, 'NOENT'), true)
    eq(err:matches(GLib.FileError, GLib.FileError.NOENT), true)
    eq(err:matches(err), true)
end)

run_test('GLib.MarkupParser and MarkupParseContext overrides', function()
    local elements = {}
    local attributes = {}

    local parser = GLib.MarkupParser {
        start_element = function(_, name, attrs)
            elements[#elements + 1] = name
            attributes[#attributes + 1] = attrs
        end,
    }
    local context = GLib.MarkupParseContext(parser, {})
    local ok = context:parse(
        "<map><entry key='method' value='printf'/></map>"
    )
    eq(ok, true)
    eq(elements[1], 'map')
    eq(elements[2], 'entry')
    eq(attributes[2].key, 'method')
    eq(attributes[2].value, 'printf')

    local saved_error
    local error_parser = GLib.MarkupParser {
        error = function(_, err)
            saved_error = err
        end,
        start_element = function()
            error(GLib.MarkupError('UNKNOWN_ELEMENT', 'snafu %d', 1))
        end,
    }
    local error_context = GLib.MarkupParseContext(error_parser, {})
    local parsed, markup_error = error_context:parse('<e/>')
    eq(parsed, false)
    check(markup_error:matches(GLib.MarkupError, 'UNKNOWN_ELEMENT'))
    eq(markup_error.message, 'snafu 1')
    check(saved_error:matches(markup_error))
end)

run_test('GLib.SourceFuncs and GLib.Source table constructor', function()
    local called
    local source_funcs = GLib.SourceFuncs {
        prepare = function(source, timeout)
            called = source
            return true, 42
        end,
    }
    local source = GLib.Source(source_funcs)
    local result, timeout = source_funcs.prepare(source)
    eq(result, true)
    eq(timeout, 42)
    eq(called, source)
end)

run_test('GLib.Variant creation, access, pairs and serialization', function()
    local Variant = GLib.Variant

    local string_variant = Variant('s', 'Hello')
    eq(string_variant.type, 's')
    eq(string_variant.value, 'Hello')

    local dictionary = Variant('a{sd}', { pi = 3.14, one = 1 })
    eq(dictionary.type, 'a{sd}')
    eq(#dictionary, 2)
    near(dictionary.value.pi, 3.14)
    eq(dictionary.value.one, 1)

    local seen = {}
    for key, value in dictionary:pairs() do
        seen[key] = value
    end
    eq(seen.one, 1)
    near(seen.pi, 3.14)

    local array = Variant('as', { 'Hello', 'world' })
    eq(#array, 2)
    eq(array[1], 'Hello')
    eq(array[2], 'world')

    local maybe = Variant('mi', nil)
    eq(maybe.value, nil)
    eq(#maybe, 0)

    local tuple = Variant('(is)', { 100, 'title' })
    eq(tuple.value[1], 100)
    eq(tuple.value[2], 'title')
    eq(tuple[1], 100)
    eq(tuple[2], 'title')

    local bytes = Variant('ay', 'bytes')
    eq(bytes.value, 'bytes')

    local serialized = string_variant.data
    check(serialized ~= nil)
    local restored = Variant.new_from_data(string_variant.type, serialized)
    check(string_variant:equal(restored))
end)

run_test('callbacks hide user_data, coroutine callbacks and errors', function()
    local loop = GLib.MainLoop()
    local argc
    GLib.timeout_add(GLib.PRIORITY_DEFAULT, 5, function(...)
        argc = select('#', ...)
        loop:quit()
        return false
    end)
    loop:run()
    eq(argc, 0)

    local suspended_loop = GLib.MainLoop()
    local suspended = coroutine.create(function()
        coroutine.yield()
        coroutine.yield(true)
        suspended_loop:quit()
    end)
    coroutine.resume(suspended)
    GLib.timeout_add(GLib.PRIORITY_DEFAULT, 5, suspended)
    suspended_loop:run()

    local idle_loop = GLib.MainLoop()
    local idle_fired = false
    local idle_coroutine = coroutine.create(function()
        idle_fired = true
        idle_loop:quit()
        return false
    end)
    GLib.idle_add(GLib.PRIORITY_DEFAULT, idle_coroutine)
    idle_loop:run()
    eq(idle_fired, true)

    local error_loop = GLib.MainLoop()
    local error_coroutine = coroutine.create(function()
        error('feature callback boom', 0)
    end)
    GLib.idle_add(GLib.PRIORITY_DEFAULT, error_coroutine)
    local ok, err = pcall(error_loop.run, error_loop)
    eq(ok, false)
    check(tostring(err):find('feature callback boom', 1, true) ~= nil)
end)

run_test('Gio.Async.call and async context values', function()
    eq(type(Gio.async_bus_get), 'function')

    local contents = 'async call contents'
    with_temp_file(contents, function(path)
        local result = Gio.Async.call(async_read_file)(path)
        eq(result, contents)
    end)

    local cancellable = Gio.Cancellable()
    local priority, context_cancellable = Gio.Async.call(function()
        return Gio.Async.io_priority, Gio.Async.cancellable
    end, cancellable, GLib.PRIORITY_HIGH)()

    eq(priority, GLib.PRIORITY_HIGH)
    check(Gio.Cancellable:is_type_of(context_cancellable))
end)

run_test('Gio.Async.start background operation', function()
    local contents = 'async start contents'

    with_temp_file(contents, function(path)
        local loop = GLib.MainLoop()
        local result, timed_out = nil, false

        local starter = Gio.Async.start(function(filename)
            result = async_read_file(filename)
            loop:quit()
        end)

        local timeout_id = GLib.timeout_add(
            GLib.PRIORITY_DEFAULT,
            3000,
            function()
                timed_out = true
                loop:quit()
                return false
            end
        )

        local resumed, resume_error = starter(path)
        eq(resumed, true, 'coroutine started')
        eq(resume_error, nil)

        loop:run()
        if not timed_out then
            GLib.source_remove(timeout_id)
        end

        check(not timed_out, 'Gio.Async.start timed out')
        eq(result, contents)
    end)
end)

run_test('GTK 4 widgets, layout, CSS, state flags and toplevels', function()
    local Gtk = ensure_gtk4()

    local label = Gtk.Label { label = 'Hello' }
    eq(label.label, 'Hello')

    local minimum, natural = label:measure(Gtk.Orientation.HORIZONTAL, -1)
    check(type(minimum) == 'number' and type(natural) == 'number')
    check(minimum > 0 and natural >= minimum)

    local win = Gtk.Window {
        title = 'GTK4 feature test',
        default_width = 320,
        default_height = 200,
    }
    eq(win.title, 'GTK4 feature test')
    eq(win.default_width, 320)
    eq(win.default_height, 200)

    local box = Gtk.Box {
        orientation = 'VERTICAL',
        label,
    }
    eq(box.orientation, 'VERTICAL')
    eq(box.children[1], label)

    box.width = 320
    box.height = 240
    eq(box.width_request, 320)
    eq(box.height_request, 240)

    local css_box = Gtk.Box {
        orientation = 'VERTICAL',
        extra_css_classes = { 'linked' },
    }
    check(css_box:has_css_class('linked'))
    check(css_box:has_css_class('vertical'))

    check(not label:get_state_flags().INSENSITIVE)
    label:set_state_flags('INSENSITIVE')
    check(label:get_state_flags().INSENSITIVE)

    local toplevels = Gtk.Window.list_toplevels()
    local found = false
    for _, item in ipairs(toplevels) do
        if item._native == win._native then
            found = true
            break
        end
    end
    eq(found, true)
end)

run_test('GTK 4 widget constructor child overrides', function()
    local Gtk = ensure_gtk4()

    local function label_pair()
        return Gtk.Label { label = 'a' }, Gtk.Label { label = 'b' }
    end

    local a, b = label_pair()
    local flowbox = Gtk.FlowBox { a, b }
    eq(flowbox.children[1].child, a)
    eq(flowbox.children[2].child, b)

    a, b = label_pair()
    local listbox = Gtk.ListBox { a, b }
    eq(listbox.children[1].child, a)
    eq(listbox.children[2].child, b)

    a, b = label_pair()
    local stack = Gtk.Stack { a, b }
    eq(stack.children[1], a)
    eq(stack.children[2], b)

    a, b = label_pair()
    local grid = Gtk.Grid {
        { a, column = 1, row = 1 },
        { b, column = 2, row = 1 },
    }
    eq(grid:get_child_at(1, 1), a)
    eq(grid:get_child_at(2, 1), b)

    a, b = label_pair()
    local notebook = Gtk.Notebook {
        { a, tab_label = 'Tab A' },
        { b, tab_label = Gtk.Label { label = 'Tab B' } },
    }
    eq(notebook:get_nth_page(0), a)
    eq(notebook:get_nth_page(1), b)
end)

run_test('Adw container and pseudo-property overrides', function()
    local Gtk = ensure_gtk4()
    local ok, Adw = pcall(function()
        return LuaGObject.Adw
    end)
    if not ok then
        skip('libadwaita not available')
    end
    eq(Adw.get_major_version(), 1)

    local function label_pair()
        return Gtk.Label { label = 'a' }, Gtk.Label { label = 'b' }
    end

    local a, b = label_pair()
    local carousel = Adw.Carousel { a, b }
    eq(carousel:get_nth_page(0), a)
    eq(carousel:get_nth_page(1), b)

    a, b = label_pair()
    local tab_view = Adw.TabView {
        a,
        { b, title = 'Tab B' },
    }
    eq(tab_view:get_nth_page(0).child, a)
    eq(tab_view:get_nth_page(1).child, b)

    a, b = label_pair()
    local view_stack = Adw.ViewStack {
        { a, name = 'view1' },
        { b, name = 'view2', title = 'View 2' },
    }
    eq(view_stack:get_child_by_name('view1'), a)
    eq(view_stack:get_child_by_name('view2'), b)

    local dialog = Adw.PreferencesDialog {
        title = 'Dialog',
        Adw.PreferencesPage {
            title = 'Page',
            Adw.PreferencesGroup {
                title = 'Group',
                Adw.ActionRow {
                    title = 'Row',
                    prefixes = Gtk.Button.new_with_label('prefix'),
                    suffixes = Gtk.Button.new_with_label('suffix'),
                },
            },
        },
    }
    check(Adw.PreferencesPage:is_type_of(dialog.visible_page))

    local toolbar_view = Adw.ToolbarView {
        content = Adw.StatusPage { description = 'content' },
        top_bars = Adw.HeaderBar {
            start_packs = Gtk.Button.new_with_label('start'),
            end_packs = Gtk.Button.new_with_label('end'),
        },
        bottom_bars = Adw.HeaderBar(),
    }
    check(toolbar_view ~= nil)
end)

run_test('Cairo and Pango bindings and overrides', function()
    local cairo = LuaGObject.cairo
    local surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, 10, 10)
    eq(surface:get_width(), 10)
    eq(surface:get_height(), 10)

    local cr = cairo.Context(surface)
    cr.line_width = 3
    eq(cr.line_width, 3)
    cr:move_to(0, 0)
    cr:line_to(5, 5)

    local path = cr:copy_path()
    local path_parts = 0
    for _, points in path:pairs() do
        path_parts = path_parts + 1
        check(type(points) == 'table' and #points >= 1)
    end
    eq(path_parts, 2)
    check(cairo.ImageSurface:is_type_of(cr.target))

    local Pango = LuaGObject.Pango
    local layout = Pango.Layout.new(Pango.Context.new())
    layout:set_text('hello')
    eq(layout.text, 'hello')
    eq(layout.character_count, 5)
end)

run_test('GTK 3 overrides (isolated child process)', function()
    local lua_binary = arg and arg[-1] or 'lua'
    local script = arg and arg[0] or 'tests/luagobject_features.lua'
    local command = string.format(
        '%s %s --gtk3-child',
        shell_quote(lua_binary),
        shell_quote(script)
    )
    local status = os.execute(command)
    check(status == 0 or status == true, 'GTK 3 child failed: ' .. tostring(status))
end)

print()
print(string.format('%d passed, %d failed, %d skipped', passed, failed, skipped))

if failed > 0 then
    os.exit(1)
end
