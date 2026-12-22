local default_overrides = require('luagir.overrides.default')
local array = require('luagir.utils.array')

local M = {}

local MAP_KEYS = {
    'classes',
    'functions',
    'records',
    'aliases',
    'bitfields',
    'callbacks',
    'constants',
    'types',
    'async',
}

local function copyMap(target, source)
    for key, value in pairs(source or {}) do
        target[key] = value
    end
end

local function mergeMap(defaults, custom)
    local merged = {}
    copyMap(merged, defaults)
    copyMap(merged, custom)
    return merged
end

local function appendLines(target, lines)
    for _, line in ipairs(lines or {}) do
        array.push(target, line)
    end
end

local function findOverrideChunk(namespace, version)
    local relative = string.format(
        'luagir/overrides/%s-%s',
        namespace,
        version
    )

    for template in package.path:gmatch('[^;]+') do
        local candidate = template:gsub('%?', relative)
        local handle = io.open(candidate, 'r')
        if handle then
            handle:close()
            local chunk, err = loadfile(candidate)
            if not chunk then
                error(err, 0)
            end
            return chunk
        end
    end

    return nil
end

function M.load(namespace, version)
    local custom
    local chunk = findOverrideChunk(namespace, version)

    if chunk then
        local ok, result = pcall(chunk)
        if not ok then
            error(result, 0)
        end
        custom = result
    else
        local modname = string.format('luagir.overrides.%s-%s', namespace, version)
        local ok, result = pcall(require, modname)
        if not ok then
            local expected = string.format("module '%s' not found", modname)
            if not tostring(result):find(expected, 1, true) then
                error(result, 0)
            end
            result = {}
        end
        custom = result
    end

    if type(custom) ~= 'table' then
        error(string.format('override %s must return a table', modname), 0)
    end

    local merged = {}

    for _, key in ipairs(MAP_KEYS) do
        merged[key] = mergeMap(default_overrides[key], custom[key])
    end

    merged.definitions = {}
    appendLines(merged.definitions, default_overrides.definitions)
    appendLines(merged.definitions, custom.definitions)

    return merged
end

return M
