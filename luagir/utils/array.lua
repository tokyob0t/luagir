local M = {}

---@generic T
---@param tbl T[]
---@param ... T
---@return number
M.push = function(tbl, ...)
    for _, value in ipairs { ... } do
        table.insert(tbl, value)
    end
    return #tbl
end

---@generic T
---@param tbl T[]
---@param ... T
---@return number
M.unshift = function(tbl, ...)
    local items = { ... }

    for i = #items, 1, -1 do
        table.insert(tbl, 1, items[i])
    end

    return #tbl
end

---@generic T
---@param tbl T[]
---@param ... T
---@return T[]
M.append = function(tbl, ...)
    local new_tbl = {}

    for _, value in ipairs(tbl) do
        table.insert(new_tbl, value)
    end

    for _, value in ipairs { ... } do
        table.insert(new_tbl, value)
    end

    return new_tbl
end

---@generic T
---@param tbl T[]
---@param ... T
---@return T[]
M.prepend = function(tbl, ...)
    local new_tbl = {}

    for _, value in ipairs { ... } do
        table.insert(new_tbl, value)
    end

    for _, value in ipairs(tbl) do
        table.insert(new_tbl, value)
    end

    return new_tbl
end

---@generic T, R
---@param tbl T[]
---@param fn fun(value: T, index: integer, tbl: T[]): R?
---@return R[]
M.map = function(tbl, fn)
    local new_tbl = {}
    for index, value in ipairs(tbl) do
        local result = fn(value, index, tbl)
        if result ~= nil then
            table.insert(new_tbl, result)
        end
    end
    return new_tbl
end

---@generic T
---@param tbl T[]
---@param fn fun(value: T, index: integer, tbl: T[]): boolean
---@return T?, integer?
M.find = function(tbl, fn)
    for index, value in ipairs(tbl) do
        if fn(value, index, tbl) then
            return value, index
        end
    end
end

---@generic T
---@param tbl T[]
---@param fn fun(value: T, index: integer, tbl: T[]): boolean?
---@return boolean
M.any = function(tbl, fn)
    for index, value in ipairs(tbl) do
        if fn(value, index, tbl) then
            return true
        end
    end
    return false
end

---@generic T
---@param tbl T[]
---@param fn fun(value: T, index: integer, tbl: T[])
M.iterate = function(tbl, fn)
    for index, value in ipairs(tbl) do
        fn(value, index, tbl)
    end
end

---@generic T
---@param tbl T[]
---@param fn fun(value: T, index: integer, tbl: T[]): boolean
---@return T[]
M.filter = function(tbl, fn)
    local new_tbl = {}
    for index, value in ipairs(tbl) do
        if fn(value, index, tbl) then
            table.insert(new_tbl, value)
        end
    end
    return new_tbl
end

---@param props { from?: number, to: number, interval?: number }
---@param fn? fun(i: number): any
---@return any[]
M.from = function(props, fn)
    local from = props.from or 1
    local to = props.to
    local interval = props.interval or 1

    if interval == 0 then
        error('array.from: interval must not be zero', 2)
    end

    fn = fn or function(i)
        return i
    end

    local tbl = {}

    for i = from, to, interval do
        table.insert(tbl, fn(i))
    end

    return tbl
end

---@param tbl table
---@param item any
---@return boolean
M.contains = function(tbl, item)
    for _, value in ipairs(tbl) do
        if value == item then
            return true
        end
    end
    return false
end

---@generic T
---@param tbl T[]
---@param n integer
---@param m? integer
---@return T[]
M.slice = function(tbl, n, m)
    local copy = {}

    m = m or #tbl
    m = math.min(m, #tbl)

    for i = n, m do
        table.insert(copy, tbl[i])
    end

    return copy
end

---@generic K, V
---@param tbl table<K, V>
---@return K[]
M.keys = function(tbl)
    local new_tbl = {}
    for key in pairs(tbl) do
        table.insert(new_tbl, key)
    end

    return new_tbl
end

return M
