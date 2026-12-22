local parseFunctions = require('luagir.handlers.parseFunctions')

---@param ctx luagir.Context
---@param callbacks table[]?
---@return luagir.Function[]
return function(ctx, callbacks)
    local parsed_callbacks = {}

    if not callbacks then
        return parsed_callbacks
    end

    for _, callback in ipairs(callbacks) do
        local parsed = parseFunctions.parseCallable(ctx, callback)
        if parsed then
            local fullname = ctx.namespace .. '.' .. parsed.name
            local overridden = ctx.overrides.callbacks and ctx.overrides.callbacks[fullname]
            if not overridden then
                parsed.kind = 'callback'
                parsed_callbacks[#parsed_callbacks + 1] = parsed
                ctx:register('callback', parsed.name, parsed)
            end
        end
    end

    return parsed_callbacks
end
