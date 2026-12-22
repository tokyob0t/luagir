local M = {}

local KEYWORDS = {
    ['and'] = true,
    ['break'] = true,
    ['do'] = true,
    ['else'] = true,
    ['elseif'] = true,
    ['end'] = true,
    ['false'] = true,
    ['for'] = true,
    ['function'] = true,
    ['goto'] = true,
    ['if'] = true,
    ['in'] = true,
    ['local'] = true,
    ['nil'] = true,
    ['not'] = true,
    ['or'] = true,
    ['repeat'] = true,
    ['return'] = true,
    ['then'] = true,
    ['true'] = true,
    ['until'] = true,
    ['while'] = true,
}

function M.isIdentifier(name)
    return type(name) == 'string'
        and name:match('^[%a_][%w_]*$') ~= nil
        and not KEYWORDS[name]
end

function M.safeIdentifier(name)
    local value = tostring(name):gsub('[^%w_]', '_')
    if value:match('^%d') then
        value = '_' .. value
    end
    if KEYWORDS[value] then
        value = value .. '_'
    end
    return value
end

function M.luaKey(name)
    if M.isIdentifier(name) then
        return name
    end
    return string.format('[%q]', name)
end

return M
