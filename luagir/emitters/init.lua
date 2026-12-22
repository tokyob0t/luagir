local M = {}

local aliases = {
    ['lua-language-server'] = 'luals',
    ['lua_ls'] = 'luals',
    ['luals'] = 'luals',
    ['emmylua'] = 'emmylua',
    ['emmylua-ls'] = 'emmylua',
    ['emmylua_ls'] = 'emmylua',
    ['emmylua-analyzer-rust'] = 'emmylua',
}

local order = { 'luals', 'emmylua' }
local known = { luals = true, emmylua = true }
local loaded = {}

local function normalize(name)
    if not name then
        return M.default()
    end
    local normalized = tostring(name):lower()
    return aliases[normalized] or normalized
end

function M.default()
    return 'luals'
end

function M.list()
    local result = {}
    for _, name in ipairs(order) do
        result[#result + 1] = name
    end
    return result
end

function M.register(name, emitter)
    local key = normalize(name)
    loaded[key] = emitter
    if not known[key] then
        known[key] = true
        order[#order + 1] = key
    end
    return emitter
end

function M.get(name)
    local key = normalize(name)
    if loaded[key] then
        return loaded[key]
    end

    local modname = string.format('luagir.emitters.%s', key)
    local ok, emitter = pcall(require, modname)
    if not ok then
        local expected = string.format("module '%s' not found", modname)
        if not tostring(emitter):find(expected, 1, true) then
            error(emitter, 0)
        end
        error(
            string.format(
                "unknown lsp '%s' (available: %s)",
                tostring(name),
                table.concat(M.list(), ', ')
            ),
            0
        )
    end

    loaded[key] = emitter
    return emitter
end

return M
