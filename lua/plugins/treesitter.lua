return {
    -- Highlight, edit, and navigate code
    'nvim-treesitter/nvim-treesitter',
    -- The default branch is now `main`, a rewrite without nvim-treesitter.configs,
    -- get_parser_configs() or incremental_selection. This config uses that old API.
    branch = 'master',
    build = ':TSUpdate',
    event = { 'BufReadPre', 'BufNewFile' },
    dependencies = {
        -- The old treesitter `autotag` module was removed; it needs its own setup()
        { 'windwp/nvim-ts-autotag', opts = {} },
        {
            'nvim-treesitter/nvim-treesitter-context',
            config = function()
                require('treesitter-context').setup({
                    enable = true,
                    max_lines = 3,
                    trim_scope = 'inner',
                })
            end,
        },
    },
    opts = {
        ensure_installed = {
            'lua',
            'javascript',
            'typescript',
            'tsx',
            'go',
            'python',
            'html',
            'css',
            'json',
            'bash',
            'yaml',
            'dockerfile',
            'markdown',
            'vim',
            'vimdoc',
            'blade',
            'php',
            'php_only',
            'prisma',
            'jsdoc',
        },
        -- Autoinstall languages that are not installed
        auto_install = true,
        highlight = {
            enable = true,
            -- Some languages depend on vim's regex highlighting system (such as Ruby) for indent rules.
            --  If you are experiencing weird indenting issues, add the language to
            --  the list of additional_vim_regex_highlighting and disabled languages for indent.
            additional_vim_regex_highlighting = { 'ruby' },
        },
        indent = { enable = true, disable = { 'ruby' } },
        -- Incremental selection: Included, see `:help nvim-treesitter-incremental-selection-mod`
        incremental_selection = {
            enable = true,
            keymaps = {
                init_selection = '<C-space>',
                node_incremental = '<C-space>',
                scope_incremental = false,
                node_decremental = '<bs>',
            },
        },
    },
    init = function()
        -- Neovim 0.13 dropped the `all = false` option for query handlers: captures always arrive
        -- as node lists. This nvim-treesitter commit still registers single-node handlers that
        -- way, which breaks markdown code-block injections (#set-lang-from-info-string!) and with
        -- them CodeCompanion's chat after any answer that has a code block. Give those handlers
        -- the last node, as `all = false` used to. Safe to delete once nvim-treesitter is updated.
        local query = vim.treesitter.query
        for _, fname in ipairs({ 'add_directive', 'add_predicate' }) do
            local orig = query[fname]
            query[fname] = function(name, handler, opts)
                if type(opts) == 'table' and opts.all == false then
                    local single_node_handler = handler
                    handler = function(match, ...)
                        local single = setmetatable({}, {
                            __index = function(_, id)
                                local v = match[id]
                                return type(v) == 'table' and v[#v] or v
                            end,
                        })
                        return single_node_handler(single, ...)
                    end
                end
                return orig(name, handler, opts)
            end
        end
    end,
    config = function(_, opts)
        -- Configure the Blade parser
        local parser_config = require('nvim-treesitter.parsers').get_parser_configs()
        parser_config.blade = {
            install_info = {
                url = 'https://github.com/EmranMR/tree-sitter-blade',
                files = { 'src/parser.c' },
                branch = 'main',
            },
            filetype = 'blade',
        }

        vim.filetype.add({
            pattern = {
                ['.*%.blade%.php'] = 'blade',
            },
        })
        -- [[ Configure Treesitter ]] See `:help nvim-treesitter`
        require('nvim-treesitter.configs').setup(opts)

        -- There are additional nvim-treesitter modules that you can use to interact
        -- with nvim-treesitter. You should go explore a few and see what interests you:
        --    - Show your current context: https://github.com/nvim-treesitter/nvim-treesitter-context
        --    - Treesitter + textobjects: https://github.com/nvim-treesitter/nvim-treesitter-textobjects
    end,
}
