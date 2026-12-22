local xml = require('luagir.utils.xml')
local parseFunctions = require('luagir.handlers.parseFunctions')

---@alias luagir.Method luagir.Function
---@alias luagir.Property {
--- name: string,
--- type: string?,
--- doc: string?,
--- writable: boolean,
--- construct: boolean,
--- default_value: string?
--- }
---@alias luagir.Signal { name: string, parameters: luagir.Parameter[], doc: string? }
---@alias luagir.Class {
--- name: string,
--- kind: string,
--- inherits: string[],
--- methods: luagir.Method[],
--- constructors: luagir.Method[],
--- class_methods: luagir.Function[],
--- properties: luagir.Property[],
--- signals: luagir.Signal[],
--- doc: string?
--- }

---@return string[]
local function getClassParents(class)
    local inherits = {}

    if class._attr.parent then
        inherits[#inherits + 1] = class._attr.parent
    end

    if class.implements then
        for _, impl in ipairs(class.implements) do
            inherits[#inherits + 1] = impl._attr.name
        end
    end

    if class.prerequisite then
        for _, prereq in ipairs(class.prerequisite) do
            inherits[#inherits + 1] = prereq._attr.name
        end
    end

    return inherits
end

---@return luagir.Property[]
local function getClassProps(ctx, class)
    local properties = {}

    if class.field then
        for _, field in ipairs(class.field) do
            local attr = field._attr or {}
            if attr.readable ~= '0' and not field.callback then
                local field_type = xml.getXMLType(ctx, field.type or field.array, 'property')
                if field_type and (attr.nullable == '1' or attr['allow-none'] == '1') then
                    field_type = field_type .. '?'
                end
                properties[#properties + 1] = {
                    name = xml.sanitizeName(attr.name),
                    type = field_type,
                    doc = xml.extractDoc(field),
                    writable = attr.writable == '1',
                    construct = attr.construct == '1',
                    default_value = attr['default-value'],
                }
            end
        end
    end

    if class.property then
        for _, prop in ipairs(class.property) do
            local attr = prop._attr or {}
            local prop_type = xml.getXMLType(ctx, prop.type or prop.array, 'property')
            if prop_type and (attr.nullable == '1' or attr['allow-none'] == '1') then
                prop_type = prop_type .. '?'
            end
            properties[#properties + 1] = {
                name = xml.sanitizeName(attr.name),
                type = prop_type,
                doc = xml.extractDoc(prop),
                writable = attr.writable == '1',
                construct = attr.construct == '1',
                default_value = attr['default-value'],
            }
        end
    end

    return properties
end

---@return luagir.Signal[]
local function getClassSignals(ctx, class)
    local signals = {}

    if class['glib:signal'] then
        for _, signal in ipairs(class['glib:signal']) do
            local attr = signal._attr or {}
            local parameters = xml.getXMLParameters(ctx, signal)
            signals[#signals + 1] = {
                name = xml.sanitizeName(attr.name),
                parameters = parameters,
                doc = xml.extractDoc(signal),
            }
        end
    end

    return signals
end

---@return luagir.Function[]
local function getClassFunctions(ctx, class)
    local nodes = {}

    if class.constructor then
        for _, ctor in ipairs(class.constructor) do
            nodes[#nodes + 1] = ctor
        end
    end

    if class['function'] then
        for _, fn in ipairs(class['function']) do
            nodes[#nodes + 1] = fn
        end
    end

    return parseFunctions.parse(ctx, nodes)
end

---@param ctx luagir.Context
---@param classes table[]?
---@param kind string
---@return luagir.Class[]
return function(ctx, classes, kind)
    local klasses = {}

    if not classes then
        return klasses
    end

    for _, class in ipairs(classes) do
        local attr = class._attr or {}
        local name = attr.name

        local parsed = {
            name = name,
            kind = kind,
            methods = parseFunctions.parse(ctx, class.method),
            class_methods = getClassFunctions(ctx, class),
            inherits = getClassParents(class),
            properties = getClassProps(ctx, class),
            signals = getClassSignals(ctx, class),
            doc = xml.extractDoc(class),
            version = attr.version,
            deprecated = attr.deprecated == '1',
            deprecated_version = attr['deprecated-version'],
        }

        klasses[#klasses + 1] = parsed
        ctx:register(kind, name, parsed)
    end

    return klasses
end
