local file = require('luagir.utils.file')
local print_utils = require('luagir.utils.print')
local repository = require('luagir.utils.repository')
local Context = require('luagir.utils.context')
local overrides_loader = require('luagir.utils.overrides')
local types = require('luagir.utils.types')

local parseBitfields = require('luagir.handlers.parseBitfields')
local parseCallbacks = require('luagir.handlers.parseCallbacks')
local parseClasses = require('luagir.handlers.parseClasses')
local parseConstants = require('luagir.handlers.parseConstants')
local parseEnumerations = require('luagir.handlers.parseEnumerations')
local parseFunctions = require('luagir.handlers.parseFunctions')

local emit = require('luagir.emitters')

---@param ctx luagir.Context
local function generateAnnotations(ctx)
    local docs_enabled = ctx.docs_enabled

    for _, definition in ipairs(ctx.overrides.definitions) do
        ctx:add()
        ctx:add(definition)
    end

    local bitfields = parseBitfields(ctx, ctx.repo.namespace.bitfield)
    local enumerations = parseEnumerations(ctx, ctx.repo.namespace.enumeration)
    local callbacks = parseCallbacks(ctx, ctx.repo.namespace.callback)
    local constants = parseConstants(ctx, ctx.repo.namespace.constant)
    local functions = parseFunctions.parse(ctx, ctx.repo.namespace['function'])
    local classes = parseClasses(ctx, ctx.repo.namespace.class, 'class')
    local interfaces = parseClasses(ctx, ctx.repo.namespace.interface, 'interface')
    local records = parseClasses(ctx, ctx.repo.namespace.record, 'record')

    emit.emitConstants(ctx, constants, docs_enabled)
    emit.emitBitfields(ctx, bitfields, docs_enabled)
    emit.emitEnumerations(ctx, enumerations, docs_enabled)
    emit.emitCallbacks(ctx, callbacks, docs_enabled)
    emit.emitFunctions(ctx, functions, docs_enabled)

    local all_classes = {}

    for _, list in ipairs { records, classes, interfaces } do
        for _, item in ipairs(list) do
            all_classes[#all_classes + 1] = item
        end
    end

    for _, class in ipairs(all_classes) do
        local ns_name = ctx.namespace .. '.' .. class.name
        local parent_classes = {}

        for _, parent in ipairs(class.inherits) do
            if parent:find('%.') then
                parent_classes[#parent_classes + 1] = parent
            else
                parent_classes[#parent_classes + 1] =
                    string.format('%s.%s', ctx.namespace, parent)
            end
        end

        local has_props = #class.properties > 0
        local has_signals = #class.signals > 0

        if has_props then
            emit.emitClassProperties(ctx, ns_name, class, parent_classes, docs_enabled)
            emit.emitClassNotifySignals(ctx, ns_name, class, parent_classes)
        end

        if has_signals or has_props then
            emit.emitClassSignals(ctx, ns_name, class, parent_classes, docs_enabled)
        end

        emit.emitClassConstructorParams(ctx, ns_name, class, parent_classes, docs_enabled)

        local all_inherits = {}
        for _, parent in ipairs(parent_classes) do
            table.insert(all_inherits, 1, parent)
        end

        if has_props then
            table.insert(all_inherits, 1, string.format('%s.Properties', ns_name))
        end

        if has_signals or has_props then
            table.insert(all_inherits, 1, string.format('%s.Signals', ns_name))
        end

        local inherits_str = ''
        if #all_inherits > 0 then
            inherits_str = ' : ' .. table.concat(all_inherits, ', ')
        end

        ctx:add()

        if docs_enabled then
            emit.emitDoc(ctx, class.doc)
        end
        if class.deprecated then
            ctx:add('---@deprecated')
        end

        ctx:add(string.format('---@class %s%s', ns_name, inherits_str))
        ctx:add(
            string.format('---@overload fun(args: %s.ConstructorParams): %s', ns_name, ns_name)
        )
        ctx:add(string.format('%s.%s = {}', ctx.namespace, class.name))

        for _, method in ipairs(class.methods) do
            method.separator = ':'
        end
        emit.emitClassMethods(ctx, ns_name, class.methods, docs_enabled)

        for _, fn in ipairs(class.class_methods) do
            fn.separator = '.'
        end
        emit.emitClassMethods(ctx, ns_name, class.class_methods, docs_enabled)
    end

    local all_lines = {
        '---@meta _',
        '',
        '-- Type Definitions for Lua-Lgi',
        '-- These type definitions are automatically generated, do not edit them by hand.',
        '-- If you found a bug create a bug report on https://github.com/tokyob0t/luagir',
        '-- made with <3',
        '',
        string.format('---@class %s', ctx.namespace),
        string.format('local %s = {}', ctx.namespace),
    }

    for _, line in ipairs(ctx.lines) do
        all_lines[#all_lines + 1] = line
    end

    return all_lines
end

---@param state table
---@param repo luagir.Repository
---@param opts luagir.Options
local function writeRepository(state, repo, opts)
    local namespace = repo.namespace._attr.name
    local version = repo.namespace._attr.version
    local overrides = overrides_loader.load(namespace, version)

    repo.override = overrides

    local ctx = Context.new(state, opts, repo, overrides)
    local lines = generateAnnotations(ctx)
    local path = string.format('%s/%s-%s.lua', opts.dest_directory, ctx.namespace, ctx.version)

    file.writeFile(path, table.concat(lines, '\n'))
end

---@param state table
---@param gir string
---@param opts luagir.Options
---@param generated table<string, boolean>
---@param branches boolean[]?
local function generateRepository(state, gir, opts, generated, branches)
    branches = branches or {}

    local repo = repository.loadRepository(gir, {
        include_paths = opts.include_paths,
    })

    if not repo then
        return
    end

    local namespace = repo.namespace._attr.name
    local version = repo.namespace._attr.version
    local key = string.format('%s-%s', namespace, version)

    if generated[key] then
        return
    end

    generated[key] = true

    print(string.format('%s%s', print_utils.treePrefix(branches), gir))

    if opts.dependencies ~= false then
        local includes = repo.include or {}

        for i, include in ipairs(includes) do
            local dep = string.format('%s-%s', include._attr.name, include._attr.version)
            local next_branches = {}

            for j, value in ipairs(branches) do
                next_branches[j] = value
            end

            next_branches[#next_branches + 1] = i < #includes

            generateRepository(state, dep, opts, generated, next_branches)
        end
    end

    writeRepository(state, repo, opts)
end

---@param girs string[]
---@param opts luagir.Options
return function(girs, opts)
    opts = opts or {}

    opts.docs = not not opts.docs
    opts.dependencies = opts.dependencies ~= false
    assert(opts.dest_directory, 'dest_directory is required')
    assert(
        os.execute(string.format('mkdir -p %q', opts.dest_directory)),
        string.format('Failed to create destination directory: %s', opts.dest_directory)
    )

    local generated = {}
    local state = {
        registry = types.newRegistry(),
    }

    for _, gir in ipairs(girs) do
        generateRepository(state, gir, opts, generated)
    end
end
