---@alias luagir.Override {
--- classes: table<string, string|table>,
--- functions: table<string, luagir.Function>,
--- records: table<string, luagir.Class>,
--- aliases: table<string, string>,
--- bitfields: table<string, luagir.Bitfield>,
--- callbacks: table<string, boolean|string>,
--- constants: table<string, luagir.Const>,
--- types: table<string, string>,
--- definitions: string[],
--- async: table<string, string> }

return {
    classes = {},
    functions = {},
    records = {},
    aliases = {},
    bitfields = {},
    callbacks = {},
    constants = {},
    types = {},
    definitions = {},
    async = {
        callback_type = 'Gio.AsyncReadyCallback<Gio.AsyncResult<%s>>',
    },
}
