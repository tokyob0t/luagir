local types = require('luagir.utils.types')

local Context = {}
Context.__index = Context

---@class luagir.Context
---@field state table
---@field opts luagir.Options
---@field repo luagir.Repository
---@field registry table
---@field overrides luagir.Override
---@field namespace string
---@field version string
---@field docs_enabled boolean
---@field lines string[]

function Context.new(state, opts, repo, overrides)
    return setmetatable({
        state = state,
        opts = opts,
        repo = repo,
        registry = state.registry,
        overrides = overrides,
        namespace = repo.namespace._attr.name,
        version = repo.namespace._attr.version,
        docs_enabled = opts.docs,
        lines = {},
    }, Context)
end

function Context:add(line)
    self.lines[#self.lines + 1] = line or ''
end

function Context:extend(lines)
    for _, line in ipairs(lines or {}) do
        self:add(line)
    end
end

function Context:register(kind, name, data)
    return types.register(self.registry, self.namespace, kind, name, data)
end

return Context
