local xml = require('luagir.utils.xml')

---@alias luagir.Member {
--- name: string,
--- value: number|string,
--- doc: string?,
--- nick: string?,
--- c_identifier: string?,
--- version: string?,
--- deprecated: boolean,
--- deprecated_version: string?
--- }

---@alias luagir.Enum {
--- name: string,
--- ctype: string?,
--- error_domain: string?,
--- type_name: string?,
--- get_type: string?,
--- version: string?,
--- deprecated: boolean,
--- doc: string?,
--- members: luagir.Member[]
--- }

---@param ctx luagir.Context
---@param enumerations table[]?
---@return luagir.Enum[]
return function(ctx, enumerations)
    local enums = {}

    if not enumerations then
        return enums
    end

    for _, enum in ipairs(enumerations) do
        local attr = enum._attr or {}
        local members = {}

        for _, member in pairs(enum.member or {}) do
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
            error_domain = attr['glib:error-domain'],
            type_name = attr['glib:type-name'],
            get_type = attr['glib:get-type'],
            version = attr.version,
            deprecated = attr.deprecated == '1',
            doc = xml.extractDoc(enum),
            members = members,
        }

        enums[#enums + 1] = parsed
        ctx:register('enum', parsed.name, parsed)
    end

    return enums
end
