local xml = require('luagir.utils.xml')

---@alias luagir.Bitfield {
--- name: string,
--- ctype: string?,
--- type_name: string?,
--- get_type: string?,
--- version: string?,
--- deprecated: boolean,
--- doc: string?,
--- members: luagir.Member[]
--- }

---@param ctx luagir.Context
---@param bitfields table[]?
---@return luagir.Bitfield[]
return function(ctx, bitfields)
    local bfields = {}

    if not bitfields then
        return bfields
    end

    for _, bitfield in ipairs(bitfields) do
        local attr = bitfield._attr or {}
        local members = {}

        for _, member in pairs(bitfield.member or {}) do
            local member_attr = member._attr or {}
            members[#members + 1] = {
                name = member_attr.name:upper(),
                value = member_attr.value,
                doc = xml.extractDoc(member),
                nick = member_attr['glib:nick'],
                c_identifier = member_attr['c:identifier'],
                version = member_attr.version,
                deprecated = member_attr.deprecated == '1',
                deprecated_version = member_attr['deprecated-version'],
            }
        end

        local parsed = {
            name = attr.name,
            ctype = attr['c:type'],
            type_name = attr['glib:type-name'],
            get_type = attr['glib:get-type'],
            version = attr.version,
            deprecated = attr.deprecated == '1',
            doc = xml.extractDoc(bitfield),
            members = members,
        }

        bfields[#bfields + 1] = parsed
        ctx:register('flags', parsed.name, parsed)
    end

    return bfields
end
