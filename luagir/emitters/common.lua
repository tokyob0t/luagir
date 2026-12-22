local array = require('luagir.utils.array')
local naming = require('luagir.utils.naming')

local Emitter = {}
Emitter.__index = Emitter

local M = {}

local function inlineDoc(doc, enabled)
    if not enabled or not doc then
        return ''
    end

    local text = doc:gsub('\n', ' '):gsub('%s+', ' ')
    if text == '' then
        return ''
    end
    return ' ' .. text
end

local function buildInherits(parent_classes, suffix)
    local inherits = {}
    for _, parent in ipairs(parent_classes) do
        inherits[#inherits + 1] = parent .. '.' .. suffix
    end
    return #inherits > 0 and ' : ' .. table.concat(inherits, ', ') or ''
end

local function emitCallable(ctx, owner, separator, name, params)
    local param_names = array.map(params, function(param)
        return param.name
    end)

    if naming.isIdentifier(name) then
        ctx:add(
            string.format(
                'function %s%s%s(%s) end',
                owner,
                separator,
                name,
                table.concat(param_names, ', ')
            )
        )
    else
        local all_params = {}
        if separator == ':' then
            all_params[#all_params + 1] = 'self'
        end
        for _, param_name in ipairs(param_names) do
            all_params[#all_params + 1] = param_name
        end
        ctx:add(
            string.format(
                '%s[%q] = function(%s) end',
                owner,
                name,
                table.concat(all_params, ', ')
            )
        )
    end
end

local function emitParameter(ctx, param, docs_enabled)
    local name = param.name
    if param.optional then
        name = name .. '?'
    end

    ctx:add(
        string.format(
            '---@param %s %s%s',
            name,
            param.type or 'any',
            inlineDoc(param.doc, docs_enabled)
        )
    )
end

function M.new(config)
    local self = setmetatable({}, Emitter)
    self.name = 'common'
    self.meta = '---@meta _'
    self.return_mode = 'comma'
    self.field_access = 'plain'

    for key, value in pairs(config or {}) do
        rawset(self, key, value)
    end

    return self
end

function Emitter:emitDoc(ctx, doc, indent)
    if not doc then
        return
    end

    for line in doc:gmatch('[^\n]+') do
        ctx:add(string.format('%s--- %s', indent or '', line))
    end
end

function Emitter:emitReturns(ctx, returns)
    if not returns or #returns == 0 then
        return
    end

    if self.return_mode == 'lines' then
        for _, ret in ipairs(returns) do
            ctx:add(string.format('---@return %s', ret.type or 'any'))
        end
        return
    end

    local types = {}
    for _, ret in ipairs(returns) do
        types[#types + 1] = ret.type or 'any'
    end

    ctx:add(string.format('---@return %s', table.concat(types, ', ')))
end

function Emitter:readonlyPrefix(prop)
    if self.field_access == 'luals' and prop.writable == false then
        return '(readonly) '
    end
    return ''
end

function Emitter:emitPropertyField(ctx, prop, docs_enabled, optional, with_access)
    local optional_suffix = optional and '?' or ''
    local access_prefix = with_access and self:readonlyPrefix(prop) or ''
    ctx:add(
        string.format(
            '---@field %s%s%s %s%s',
            access_prefix,
            prop.name,
            optional_suffix,
            prop.type or 'any',
            inlineDoc(prop.doc, docs_enabled)
        )
    )
end

function Emitter:header(namespace)
    return {
        self.meta,
        '',
        '-- Type Definitions for Lua-Lgi',
        '-- These type definitions are automatically generated, do not edit them by hand.',
        '-- If you found a bug create a bug report on https://github.com/tokyob0t/luagir',
        '-- made with <3',
        '',
        string.format('---@class %s', namespace),
        string.format('local %s = {}', namespace),
    }
end

---@param ctx luagir.Context
function Emitter:emitConstants(ctx, constants, docs_enabled)
    for _, const in ipairs(constants) do
        ctx:add()

        if docs_enabled then
            self:emitDoc(ctx, const.doc)
        end
        if const.deprecated then
            ctx:add('---@deprecated')
        end

        ctx:add(string.format('---@alias %s.%s %s', ctx.namespace, const.name, const.value))
        ctx:add(string.format('%s.%s = %s', ctx.namespace, const.name, const.value))
    end
end

---@param ctx luagir.Context
---@param bitfields luagir.Bitfield[]
function Emitter:emitBitfields(ctx, bitfields, docs_enabled)
    for _, bitfield in ipairs(bitfields) do
        local fullname = string.format('%s.%s', ctx.namespace, bitfield.name)
        local alias_prefix = fullname
        local input_alias = alias_prefix .. 'Input'
        local set_alias = alias_prefix .. 'Set'
        local name_alias = alias_prefix .. 'Name'

        ctx:add()

        if docs_enabled then
            self:emitDoc(ctx, bitfield.doc)
        end
        if bitfield.deprecated then
            ctx:add('---@deprecated')
        end

        ctx:add(string.format('---@class %s', fullname))

        for _, member in ipairs(bitfield.members) do
            if naming.isIdentifier(member.name) then
                if member.deprecated then
                    ctx:add('---@deprecated')
                end
                ctx:add(
                    string.format(
                        '---@field %s %s%s',
                        member.name,
                        member.value,
                        inlineDoc(member.doc, docs_enabled)
                    )
                )
            end
        end

        ctx:add(string.format('%s = {}', fullname))

        ctx:add()
        ctx:add(string.format('---@alias %s', name_alias))
        for _, member in ipairs(bitfield.members) do
            ctx:add(string.format('---| %q', member.name))
        end

        ctx:add()
        ctx:add(string.format('---@alias %s { [string]: boolean|number }', set_alias))

        ctx:add()
        ctx:add(string.format('---@alias %s', input_alias))
        ctx:add('---| ' .. name_alias)
        ctx:add('---| number')
        ctx:add('---| (' .. name_alias .. '|number)[]')
        ctx:add('---| ' .. set_alias)
    end
end

---@param ctx luagir.Context
function Emitter:emitCallbacks(ctx, callbacks, docs_enabled)
    for _, callback in ipairs(callbacks) do
        ctx:add()

        if docs_enabled then
            self:emitDoc(ctx, callback.doc)
        end
        if callback.deprecated then
            ctx:add('---@deprecated')
        end

        local params = {}
        for _, param in ipairs(callback.parameters) do
            params[#params + 1] = string.format('%s: %s', param.name, param.type or 'any')
        end

        local signature = string.format('fun(%s)', table.concat(params, ', '))

        if callback.returns and #callback.returns > 0 then
            local returns = {}
            for _, ret in ipairs(callback.returns) do
                returns[#returns + 1] = ret.type or 'any'
            end

            if #returns == 1 then
                signature = signature .. ': ' .. returns[1]
            else
                signature = signature .. ': (' .. table.concat(returns, ', ') .. ')'
            end
        end

        ctx:add(
            string.format('---@alias %s.%s %s', ctx.namespace, callback.name, signature)
        )
    end
end

---@param ctx luagir.Context
function Emitter:emitEnumerations(ctx, enumerations, docs_enabled)
    for _, enum in ipairs(enumerations) do
        local fullname = string.format('%s.%s', ctx.namespace, enum.name)

        ctx:add()

        if docs_enabled then
            self:emitDoc(ctx, enum.doc)
        end
        if enum.deprecated then
            ctx:add('---@deprecated')
        end

        ctx:add(string.format('---@enum (key) %s', fullname))
        ctx:add(string.format('%s = {', fullname))

        for _, member in ipairs(enum.members) do
            if docs_enabled then
                self:emitDoc(ctx, member.doc, '   ')
            end
            if member.deprecated then
                ctx:add('   ---@deprecated')
            end
            ctx:add(string.format('   %s = %s,', naming.luaKey(member.name), member.value))
        end

        ctx:add('}')
        ctx:add()
        ctx:add(string.format('---@alias %sValue %s|number', fullname, fullname))
    end
end

---@param ctx luagir.Context
function Emitter:emitFunctions(ctx, functions, docs_enabled)
    for _, fn in ipairs(functions) do
        ctx:add()

        if docs_enabled then
            self:emitDoc(ctx, fn.doc)
        end
        if fn.deprecated then
            ctx:add('---@deprecated')
        end

        for _, param in ipairs(fn.parameters) do
            emitParameter(ctx, param, docs_enabled)
        end

        self:emitReturns(ctx, fn.returns)
        emitCallable(ctx, ctx.namespace, '.', fn.name, fn.parameters)
    end
end

---@param ctx luagir.Context
function Emitter:emitClassProperties(ctx, ns_name, class, parent_classes, docs_enabled)
    local suffix = buildInherits(parent_classes, 'Properties')

    ctx:add()
    ctx:add(string.format('---@class %s.Properties%s', ns_name, suffix))

    for _, prop in ipairs(class.properties) do
        self:emitPropertyField(ctx, prop, docs_enabled, false, true)
    end
end

---@param ctx luagir.Context
function Emitter:emitClassNotifySignals(ctx, ns_name, class, parent_classes)
    local suffix = buildInherits(parent_classes, 'NotifySignals')

    ctx:add()
    ctx:add(string.format('---@class %s.NotifySignals%s', ns_name, suffix))

    ctx:add(
        string.format(
            '---@field connect fun(self, callback: fun(self: %s, pspec: GObject.ParamSpec), property?: string, after?: boolean): integer',
            ns_name
        )
    )

    local pspec_sig = string.format('fun(self: %s, pspec: GObject.ParamSpec)', ns_name)

    local field_type =
        string.format('%s | { connect: fun(self, callback: %s): integer }', pspec_sig, pspec_sig)

    for _, prop in ipairs(class.properties) do
        ctx:add(
            string.format(
                '---@field %s %s%s',
                prop.name,
                field_type,
                inlineDoc(prop.doc, true)
            )
        )
    end
end

---@param ctx luagir.Context
function Emitter:emitClassSignals(ctx, ns_name, class, parent_classes, docs_enabled)
    local suffix = buildInherits(parent_classes, 'Signals')

    ctx:add()
    ctx:add(string.format('---@class %s.Signals%s', ns_name, suffix))

    for _, signal in ipairs(class.signals) do
        local signal_field = string.format('on_%s', signal.name)
        local cb_params = { string.format('self: %s', ns_name) }
        for _, param in ipairs(signal.parameters or {}) do
            cb_params[#cb_params + 1] = string.format('%s: %s', param.name, param.type or 'any')
        end
        local cb_sig = string.format('fun(%s)', table.concat(cb_params, ', '))
        local field_type =
            string.format('%s | { connect: fun(self, callback: %s): integer }', cb_sig, cb_sig)

        ctx:add(
            string.format(
                '---@field %s %s%s',
                signal_field,
                field_type,
                inlineDoc(signal.doc, docs_enabled)
            )
        )
    end

    if #class.properties > 0 then
        ctx:add(string.format('---@field on_notify %s.NotifySignals', ns_name))
    end
end

---@param ctx luagir.Context
function Emitter:emitClassConstructorParams(ctx, ns_name, class, parent_classes, docs_enabled)
    local suffix = buildInherits(parent_classes, 'ConstructorParams')

    ctx:add()
    ctx:add(string.format('---@class %s.ConstructorParams%s', ns_name, suffix))

    for _, prop in ipairs(class.properties) do
        self:emitPropertyField(ctx, prop, docs_enabled, true, false)
    end
end

---@param ctx luagir.Context
function Emitter:emitClassMethods(ctx, ns_name, methods, docs_enabled)
    for _, method in ipairs(methods) do
        ctx:add()

        if docs_enabled then
            self:emitDoc(ctx, method.doc)
        end
        if method.deprecated then
            ctx:add('---@deprecated')
        end

        for _, param in ipairs(method.parameters) do
            emitParameter(ctx, param, docs_enabled)
        end

        self:emitReturns(ctx, method.returns)
        local separator = method.separator or ':'
        emitCallable(ctx, ns_name, separator, method.name, method.parameters)
    end
end

return M
