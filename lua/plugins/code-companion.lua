return {
    {
        'olimorris/codecompanion.nvim',
        cmd = { 'CodeCompanion', 'CodeCompanionChat', 'CodeCompanionActions' },
        dependencies = {
            'j-hui/fidget.nvim', -- Display status
            'ravitemer/codecompanion-history.nvim', -- Save and load conversation history
            {
                'Davidyz/VectorCode', -- Index and search code in your repositories
                version = '*',
                build = 'pipx upgrade vectorcode',
                dependencies = { 'nvim-lua/plenary.nvim' },
            },
            {
                'MeanderingProgrammer/render-markdown.nvim',
                ft = { 'markdown', 'codecompanion' },
                config = function()
                    require('render-markdown').setup({
                        heading = {
                            width = 'block',
                            left_pad = 2,
                            right_pad = 4,
                            sign = false,
                        },
                        code = {
                            sign = false,
                        },
                    })
                end,
            },
            {
                'echasnovski/mini.diff', -- Inline and better diff over the default
                config = function()
                    local diff = require('mini.diff')
                    diff.setup({
                        -- Disabled by default
                        source = diff.gen_source.none(),
                    })
                end,
            },
        },
        opts = {
            extensions = {
                history = {
                    enabled = true,
                    opts = {
                        keymap = 'gh',
                        save_chat_keymap = 'sc',
                        auto_save = true,
                        auto_generate_title = true,
                        continue_last_chat = false,
                        delete_on_clearing_chat = false,
                        picker = 'telescope',
                        enable_logging = false,
                        dir_to_save = vim.fn.stdpath('data') .. '/codecompanion-history',
                    },
                },
                vectorcode = {
                    opts = {
                        add_tool = true,
                    },
                },
            },
            display = {
                action_palette = {
                    provider = 'default',
                },
                chat = {
                    show_references = true,
                    show_header_separator = false,
                    show_settings = false,
                },
                diff = {
                    provider = 'mini_diff',
                },
            },
            adapters = {
                gemini = function()
                    return require('codecompanion.adapters').extend('gemini', {
                        env = {
                            api_key = 'GEMINI_API_KEY',
                        },
                        -- Omit to use the adapter's current default model, or pin one:
                        -- schema = { model = { default = '<model-id>' } },
                    })
                end,
            },
            strategies = {
                chat = {
                    adapter = 'gemini',
                    keymaps = {
                        send = {
                            modes = {
                                i = { '<C-CR>', '<C-s>' },
                            },
                        },
                    },
                    slash_commands = {
                        ['buffer'] = {
                            keymaps = {
                                modes = {
                                    i = '<C-b>',
                                },
                            },
                        },
                        ['fetch'] = {
                            keymaps = {
                                modes = {
                                    i = '<C-f>',
                                },
                            },
                        },
                        ['help'] = {
                            opts = {
                                max_lines = 1000,
                            },
                        },
                    },
                },
                inline = {
                    adapter = 'gemini',
                },
            },
        },
        keys = {
            {
                '<leader>cc',
                '<cmd>CodeCompanionChat<CR>',
                desc = 'Toggle a chat buffer',
                mode = { 'n', 'v' },
            },
            {
                '<leader>ch',
                '<cmd>CodeCompanionHistory<CR>',
                desc = 'CodeCompanion chat history',
                mode = { 'n', 'v' },
            },
            {
                '<leader>i',
                '<cmd>CodeCompanion<CR>',
                desc = 'CodeCompanion inline prompt',
                mode = { 'v' },
            },
            {
                '<leader>cp', -- was <C-a>, which shadowed Vim's increment-number
                '<cmd>CodeCompanionActions<CR>',
                desc = 'CodeCompanion action palette',
                mode = { 'n', 'v' },
            },
        },
        init = function()
            vim.cmd([[cab cc CodeCompanion]])
        end,
    },
}

