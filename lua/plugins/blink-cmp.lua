return {
    -- See `:help blink-cmp`
    'saghen/blink.cmp',
    version = '1.*', -- release tags ship a prebuilt Rust fuzzy matcher
    event = { 'InsertEnter', 'CmdlineEnter' },
    dependencies = {
        {
            'L3MON4D3/LuaSnip',
            version = '2.*',
            build = (function()
                -- Build Step is needed for regex support in snippets.
                if vim.fn.has('win32') == 1 or vim.fn.executable('make') == 0 then
                    return
                end
                return 'make install_jsregexp'
            end)(),
            dependencies = {
                -- `friendly-snippets` contains a variety of premade snippets.
                {
                    'rafamadriz/friendly-snippets',
                    config = function()
                        require('luasnip.loaders.from_vscode').lazy_load()
                    end,
                },
            },
            opts = {},
        },
    },
    ---@module 'blink.cmp'
    ---@type blink.cmp.Config
    opts = {
        -- Same bindings as the previous nvim-cmp setup
        keymap = {
            preset = 'none',
            ['<C-j>'] = { 'select_next', 'fallback' },
            ['<C-k>'] = { 'select_prev', 'fallback' },
            ['<C-b>'] = { 'scroll_documentation_up', 'fallback' },
            ['<C-f>'] = { 'scroll_documentation_down', 'fallback' },
            -- Only accepts an item you explicitly selected (like cmp's `select = false`)
            ['<CR>'] = { 'accept', 'fallback' },
            ['<C-Space>'] = { 'show', 'show_documentation', 'hide_documentation' },
            ['<C-e>'] = { 'hide', 'fallback' },
            ['<Tab>'] = { 'select_next', 'snippet_forward', 'fallback' },
            ['<S-Tab>'] = { 'select_prev', 'snippet_backward', 'fallback' },
        },
        completion = {
            -- Nothing preselected, and selecting doesn't insert text until accepted
            list = { selection = { preselect = false, auto_insert = false } },
            documentation = { auto_show = true, window = { border = 'rounded' } },
            menu = { draw = { treesitter = { 'lsp' } } },
        },
        snippets = { preset = 'luasnip' },
        sources = {
            default = { 'lazydev', 'lsp', 'buffer', 'path', 'snippets' },
            providers = {
                -- Neovim API completions in Lua files; ranked above LuaLS
                lazydev = { name = 'LazyDev', module = 'lazydev.integrations.blink', score_offset = 100 },
            },
        },
        signature = { enabled = true },
    },
}
