local M = {}

local LUA_TYPES = {
    gboolean = 'boolean',
    gint = 'number',
    guint = 'number',
    gint8 = 'number',
    guint8 = 'number',
    gint16 = 'number',
    guint16 = 'number',
    gint32 = 'number',
    guint32 = 'number',
    gint64 = 'number',
    guint64 = 'number',
    none = 'nil',
    gchar = 'string',
    guchar = 'string',
    ['gchar*'] = 'string',
    ['guchar*'] = 'string',
    glong = 'number',
    gulong = 'number',
    glong64 = 'number',
    gulong64 = 'number',
    gfloat = 'number',
    gdouble = 'number',
    gshort = 'number',
    gushort = 'number',
    gunichar = 'number',
    gsize = 'number',
    gssize = 'number',
    goffset = 'number',
    gintptr = 'number',
    guintptr = 'number',
    time_t = 'number',
    uid_t = 'number',
    pid_t = 'number',
    ['long double'] = 'number',
    string = 'string',
    GString = 'string',
    utf8 = 'string',
    gpointer = 'any',
    filename = 'string',
    ['GObject.Callback'] = 'function',
}

M.LUA_TYPES = LUA_TYPES

function M.newRegistry()
    return {
        symbols = {},
    }
end

function M.register(registry, namespace, kind, name, data)
    local fullname = namespace .. '.' .. name

    registry.symbols[fullname] = {
        kind = kind,
        namespace = namespace,
        name = name,
        data = data or {},
    }

    return fullname
end

function M.lookup(ctx, raw_name)
    if not raw_name or not ctx.registry then
        return nil
    end

    if raw_name:find('%.') then
        return ctx.registry.symbols[raw_name]
    end

    return ctx.registry.symbols[ctx.namespace .. '.' .. raw_name]
end

function M.fullName(ctx, raw_name)
    if raw_name:find('%.') then
        return raw_name
    end

    return ctx.namespace .. '.' .. raw_name
end

function M.isStringType(ctype)
    return LUA_TYPES[ctype] == 'string'
end

---@param ctx luagir.Context
---@param ctype string
---@param usage? 'input'|'return'|'property'|'constant'
---@return string?
function M.getType(ctx, ctype, usage)
    if not ctype then
        return nil
    end

    local builtin = LUA_TYPES[ctype]
    if builtin then
        return builtin
    end

    local symbol = M.lookup(ctx, ctype)
    local fullname

    if symbol then
        fullname = symbol.namespace .. '.' .. symbol.name
    else
        fullname = M.fullName(ctx, ctype)
    end

    local overrides = ctx.overrides
    if overrides then
        local override = overrides.types and overrides.types[fullname]
        if override == nil and overrides.classes then
            override = overrides.classes[fullname]
        end
        if type(override) == 'string' then
            fullname = override
        end
    end

    if symbol then
        if symbol.kind == 'enum' then
            return fullname .. 'Value'
        elseif symbol.kind == 'flags' then
            if usage == 'return' then
                return fullname .. 'Set'
            end
            return fullname .. 'Input'
        end
    end

    return fullname
end

return M
