local xml = require('luagir.utils.xml')

---@param ctx luagir.Context
---@param constants table[]?
return function(ctx, constants)
    local consts = {}

    if not constants then
        return consts
    end

    for _, const in ipairs(constants) do
        local attr = const._attr or {}
        local value
        local _type = xml.getXMLType(ctx, const.type or const.array, 'constant')

        if _type == 'string' then
            value = string.format('%q', attr.value)
        else
            value = attr.value
        end

        consts[#consts + 1] = {
            name = attr.name,
            value = value,
            doc = xml.extractDoc(const),
            ctype = attr['c:type'],
            version = attr.version,
            deprecated = attr.deprecated == '1',
            deprecated_version = attr['deprecated-version'],
        }
    end

    return consts
end
