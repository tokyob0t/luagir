local xml = require('luagir.utils.xml')

---@alias luagir.Function {
--- name: string,
--- parameters: luagir.Parameter[],
--- returns: luagir.Return[],
--- doc?: string,
--- version?: string,
--- deprecated: boolean,
--- deprecated_version?: string,
--- finish_func?: string,
--- async_func?: string,
--- sync_func?: string
--- }

local M = {}

local function copyParameter(param)
    local copy = {}
    for key, value in pairs(param) do
        copy[key] = value
    end
    return copy
end

---@param ctx luagir.Context
---@param node table
---@return luagir.Function?
function M.parseCallable(ctx, node)
    if not node or (node._attr and node._attr.introspectable == '0') then
        return nil
    end

    local attr = node._attr or {}
    local parameters, output_params = xml.getXMLParameters(ctx, node)
    local returns = {}

    if node['return-value'] then
        local return_node = node['return-value']
        local return_type = xml.getXMLType(ctx, return_node, 'return')
        local return_attr = return_node._attr or {}
        local raw_name = return_node.type
            and return_node.type._attr
            and return_node.type._attr.name

        if return_type and return_type ~= 'nil' and return_type ~= 'unknown' then
            if return_attr.nullable == '1' or return_attr['allow-none'] == '1' then
                return_type = return_type .. '?'
            end

            if not (#output_params > 0 and raw_name == 'gboolean') then
                returns[#returns + 1] = {
                    type = return_type,
                    doc = xml.extractDoc(return_node),
                }
            end
        end
    end

    for _, output in ipairs(output_params) do
        returns[#returns + 1] = {
            name = output.name,
            type = output.type,
            doc = output.doc,
        }
    end

    return {
        name = attr.name,
        parameters = parameters,
        returns = returns,
        doc = xml.extractDoc(node),
        version = attr.version,
        deprecated = attr.deprecated == '1',
        deprecated_version = attr['deprecated-version'],
        finish_func = attr['glib:finish-func'],
        async_func = attr['glib:async-func'],
        sync_func = attr['glib:sync-func'],
    }
end

local function updateCallbackType(ctx, initiator, finish)
    local template = ctx.overrides.async and ctx.overrides.async.callback_type
    if not template or not finish.returns or #finish.returns == 0 then
        return
    end

    local result_type = finish.returns[1].type

    for _, param in ipairs(initiator.parameters) do
        if param.name == 'callback' then
            local nullable = param.type and param.type:sub(-1) == '?'
            param.type = string.format(template, result_type) .. (nullable and '?' or '')
            break
        end
    end
end

local function buildAsyncWrapper(initiator, finish)
    local params = {}

    for _, param in ipairs(initiator.parameters) do
        if
            param.name ~= 'callback'
            and param.name ~= 'user_data'
            and param.name ~= 'cancellable'
            and param.name ~= 'io_priority'
        then
            params[#params + 1] = copyParameter(param)
        end
    end

    local root = initiator.name
    if root:sub(-6) == '_async' then
        root = root:sub(1, -7)
    end

    local returns = {}
    for _, ret in ipairs(finish.returns or {}) do
        returns[#returns + 1] = {
            name = ret.name,
            type = ret.type,
            doc = ret.doc,
        }
    end

    return {
        name = 'async_' .. root,
        parameters = params,
        returns = returns,
        doc = initiator.doc,
        deprecated = initiator.deprecated,
        deprecated_version = initiator.deprecated_version,
        version = initiator.version,
    }
end

---@param ctx luagir.Context
---@param functions table[]?
---@return luagir.Function[]
function M.parse(ctx, functions)
    local fns = {}

    if not functions then
        return fns
    end

    local by_name = {}
    for _, node in ipairs(functions) do
        local parsed = M.parseCallable(ctx, node)
        if parsed then
            fns[#fns + 1] = parsed
            by_name[parsed.name] = parsed
        end
    end

    local pairs_seen = {}
    local async_pairs = {}

    local function addAsyncPair(initiator, finish)
        if not initiator or not finish or initiator.name == finish.name then
            return
        end
        if pairs_seen[initiator.name] then
            return
        end
        pairs_seen[initiator.name] = true
        async_pairs[#async_pairs + 1] = {
            initiator = initiator,
            finish = finish,
        }
    end

    for _, fn in ipairs(fns) do
        if fn.finish_func and fn.name:sub(-7) ~= '_finish' then
            addAsyncPair(fn, by_name[fn.finish_func])
        end
    end

    for _, finish in ipairs(fns) do
        if finish.name:sub(-7) == '_finish' then
            local root = finish.name:sub(1, -8)
            local async_fn = by_name[root .. '_async']

            if async_fn then
                addAsyncPair(async_fn, finish)
            else
                local root_fn = by_name[root]
                if root_fn and not root_fn.async_func then
                    addAsyncPair(root_fn, finish)
                end
            end
        end
    end

    for _, pair in ipairs(async_pairs) do
        updateCallbackType(ctx, pair.initiator, pair.finish)
        fns[#fns + 1] = buildAsyncWrapper(pair.initiator, pair.finish)
    end

    return fns
end

M.parseCallable = M.parseCallable

return M
