local types = require('luagir.utils.types')
local naming = require('luagir.utils.naming')

local M = {}

---@alias luagir.Parameter {
--- name: string,
--- type: string,
--- doc: string?,
--- optional: boolean,
--- nullable: boolean,
--- direction: string
--- }

---@alias luagir.Return { name?: string, type: string, doc?: string }

---@param element table?
---@return string?
function M.extractDoc(element)
    if not element or not element.doc or not element.doc[1] then
        return nil
    end

    local lines = {}

    for line in tostring(element.doc[1]):gmatch('[^\r\n]+') do
        line = line:gsub('%s+', ' ')
        if line:sub(1, 1) == ' ' then
            line = line:sub(2)
        end
        line = line:gsub('%s+$', '')
        if line ~= '' then
            lines[#lines + 1] = line
        end
    end

    if #lines == 0 then
        return nil
    end

    return table.concat(lines, '\n')
end

local function isByteArrayElement(node)
    local name = node and node._attr and node._attr.name
    return name == 'guint8' or name == 'guchar' or name == 'gint8' or name == 'gchar'
end

local function renderArrayType(ctx, array_node, usage)
    if isByteArrayElement(array_node.type) then
        if usage == 'return' then
            return 'string'
        end
        return 'string|number[]'
    end

    local element_type = M.getXMLType(ctx, array_node.type, usage)
    if not element_type then
        return 'any[]'
    end

    return element_type .. '[]'
end

---@param ctx luagir.Context
---@param node table?
---@param usage? 'input'|'return'|'property'|'constant'
---@return string?
function M.getXMLType(ctx, node, usage)
    if not node then
        return nil
    end

    if node._attr and node._attr.introspectable == '0' then
        return 'unknown'
    end

    if node.array then
        return renderArrayType(ctx, node.array, usage)
    end

    if node._attr and node._attr['c:type'] and not node._attr.name and node.type then
        return renderArrayType(ctx, node, usage)
    end

    if node._attr and node._attr.name then
        local base_type = types.getType(ctx, node._attr.name, usage)

        local child_types = {}
        if node.type then
            if node.type._attr or node.type.array then
                child_types[#child_types + 1] = M.getXMLType(ctx, node.type, usage)
            else
                for _, child in ipairs(node.type) do
                    child_types[#child_types + 1] = M.getXMLType(ctx, child, usage)
                end
            end
        end

        if #child_types > 0 then
            return string.format('%s<%s>', base_type, table.concat(child_types, ', '))
        end

        return base_type
    end

    if node.type then
        if node.type._attr or node.type.array then
            return M.getXMLType(ctx, node.type, usage)
        end
        if #node.type > 0 then
            return M.getXMLType(ctx, node.type[1], usage)
        end
    end

    return nil
end

function M.sanitizeName(name)
    return string.gsub(name, '%-', '_')
end

local function markHiddenLength(node, hidden)
    local attr = node and node._attr
    if attr and attr.length then
        local index = tonumber(attr.length)
        if index and index >= 0 then
            hidden[index] = true
        end
    end
end

local function scanHiddenIndexes(node, hidden)
    if type(node) ~= 'table' then
        return
    end

    markHiddenLength(node, hidden)

    if node.array then
        markHiddenLength(node.array, hidden)
        scanHiddenIndexes(node.array.type, hidden)
    end

    if node.type then
        if node.type._attr or node.type.array then
            scanHiddenIndexes(node.type, hidden)
        else
            for _, child in ipairs(node.type) do
                scanHiddenIndexes(child, hidden)
            end
        end
    end
end

local function applyNullability(type_name, attr, usage)
    if not type_name then
        return type_name
    end

    local nullable = attr.nullable == '1'
    if usage ~= 'return' then
        nullable = nullable or attr['allow-none'] == '1'
    end

    if nullable then
        return type_name .. '?'
    end
    return type_name
end

---@param ctx luagir.Context
---@param callable table
---@return luagir.Parameter[], luagir.Return[]
function M.getXMLParameters(ctx, callable)
    local inputs, outputs = {}, {}

    if not (callable.parameters and callable.parameters[1]) then
        return inputs, outputs
    end

    local params = callable.parameters[1].parameter
    if not params then
        return inputs, outputs
    end

    local hidden = {}

    for _, param in ipairs(params) do
        local attr = param._attr or {}
        if attr.closure then
            local index = tonumber(attr.closure)
            if index and index >= 0 then
                hidden[index] = true
            end
        end
        if attr.destroy then
            local index = tonumber(attr.destroy)
            if index and index >= 0 then
                hidden[index] = true
            end
        end

        scanHiddenIndexes(param.type or param.array, hidden)
    end

    for index, param in ipairs(params) do
        local zero_index = index - 1
        local attr = param._attr or {}

        if not hidden[zero_index] then
            local direction = attr.direction or 'in'
            local type_node = param.array and { array = param.array } or param.type

            if type_node then
                local name = attr.name
                local is_input = direction == 'in' or direction == 'inout'
                local is_output = direction == 'out' or direction == 'inout'
                local nullable = attr.nullable == '1' or attr['allow-none'] == '1'

                if is_input then
                    local input_type = attr.name == '...' and 'any'
                        or applyNullability(M.getXMLType(ctx, type_node, 'input'), attr, 'input')
                    inputs[#inputs + 1] = {
                        name = attr.name == '...' and '...' or naming.safeIdentifier(name),
                        type = input_type,
                        doc = M.extractDoc(param),
                        optional = attr.optional == '1',
                        nullable = nullable,
                        direction = direction,
                    }
                end

                if is_output then
                    local output_type = applyNullability(
                        M.getXMLType(ctx, type_node, 'return'),
                        attr,
                        'return'
                    )
                    outputs[#outputs + 1] = {
                        name = name,
                        type = output_type,
                        doc = M.extractDoc(param),
                    }
                end
            end
        end
    end

    return inputs, outputs
end

return M
