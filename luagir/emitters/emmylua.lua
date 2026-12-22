local common = require('luagir.emitters.common')

return common.new({
    name = 'emmylua',
    meta = '---@meta _',
    return_mode = 'lines',
    field_access = 'plain',
})
