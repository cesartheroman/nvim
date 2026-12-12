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

-- opts {
-- ...continued
-- prompt_library = {
--     ['Test workflow'] = {
--         strategy = 'workflow',
--         description = 'Use a workflow to test the plugin',
--         opts = {
--             index = 4,
--         },
--         prompts = {
--             {
--                 {
--                     role = 'user',
--                     content = 'Generate a Python class for managing a book library with methods for adding, removing, and searching books',
--                     opts = {
--                         auto_submit = false,
--                     },
--                 },
--             },
--             {
--                 {
--                     role = 'user',
--                     content = 'Write unit tests for the library class you just created',
--                     opts = {
--                         auto_submit = true,
--                     },
--                 },
--             },
--             {
--                 {
--                     role = 'user',
--                     content = 'Create a TypeScript interface for a complex e-commerce shopping cart system',
--                     opts = {
--                         auto_submit = true,
--                     },
--                 },
--             },
--             {
--                 {
--                     role = 'user',
--                     content = 'Write a recursive algorithm to balance a binary search tree in Java',
--                     opts = {
--                         auto_submit = true,
--                     },
--                 },
--             },
--             {
--                 {
--                     role = 'user',
--                     content = 'Generate a comprehensive regex pattern to validate email addresses with explanations',
--                     opts = {
--                         auto_submit = true,
--                     },
--                 },
--             },
--             {
--                 {
--                     role = 'user',
--                     content = 'Create a Rust struct and implementation for a thread-safe message queue',
--                     opts = {
--                         auto_submit = true,
--                     },
--                 },
--             },
--             {
--                 {
--                     role = 'user',
--                     content = 'Write a GitHub Actions workflow file for CI/CD with multiple stages',
--                     opts = {
--                         auto_submit = true,
--                     },
--                 },
--             },
--             {
--                 {
--                     role = 'user',
--                     content = 'Create SQL queries for a complex database schema with joins across 4 tables',
--                     opts = {
--                         auto_submit = true,
--                     },
--                 },
--             },
--             {
--                 {
--                     role = 'user',
--                     content = 'Write a Lua configuration for Neovim with custom keybindings and plugins',
--                     opts = {
--                         auto_submit = true,
--                     },
--                 },
--             },
--             {
--                 {
--                     role = 'user',
--                     content = 'Generate documentation in JSDoc format for a complex JavaScript API client',
--                     opts = {
--                         auto_submit = true,
--                     },
--                 },
--             },
--         },
--     },
-- },

-- adapters = {
--     anthropic = function()
--         return require('codecompanion.adapters').extend('anthropic', {
--             env = {
--                 api_key = 'cmd:op read op://personal/Anthropic_API/credential --no-newline',
--             },
--         })
--     end,
--     deepseek = function()
--         return require('codecompanion.adapters').extend('deepseek', {
--             env = {
--                 api_key = 'cmd:op read op://personal/DeepSeek_API/credential --no-newline',
--             },
--         })
--     end,
--     gemini = function()
--         return require('codecompanion.adapters').extend('gemini', {
--             env = {
--                 api_key = 'cmd:op read op://personal/Gemini_API/credential --no-newline',
--             },
--         })
--     end,
--     mistral = function()
--         return require('codecompanion.adapters').extend('mistral', {
--             env = {
--                 api_key = 'cmd:op read op://personal/Mistral_API/credential --no-newline',
--             },
--         })
--     end,
--     novita = function()
--         return require('codecompanion.adapters').extend('novita', {
--             env = {
--                 api_key = 'cmd:op read op://personal/Novita_API/credential --no-newline',
--             },
--             schema = {
--                 model = {
--                     default = function()
--                         return 'meta-llama/llama-3.1-8b-instruct'
--                     end,
--                 },
--             },
--         })
--     end,
--     ollama = function()
--         return require('codecompanion.adapters').extend('ollama', {
--             schema = {
--                 model = {
--                     default = 'qwen3:latest',
--                 },
--                 num_ctx = {
--                     default = 20000,
--                 },
--             },
--         })
--     end,
--     openai = function()
--         return require('codecompanion.adapters').extend('openai', {
--             opts = {
--                 stream = true,
--             },
--             env = {
--                 api_key = 'cmd:op read op://personal/OpenAI_API/credential --no-newline',
--             },
--             schema = {
--                 model = {
--                     default = function()
--                         return 'gpt-4.1'
--                     end,
--                 },
--             },
--         })
--     end,
--     xai = function()
--         return require('codecompanion.adapters').extend('xai', {
--             env = {
--                 api_key = 'cmd:op read op://personal/xAI_API/credential --no-newline',
--             },
--         })
--     end,
--     tavily = function()
--         return require('codecompanion.adapters').extend('tavily', {
--             env = {
--                 api_key = 'cmd:op read op://personal/Tavily_API/credential --no-newline',
--             },
--         })
--     end,
-- },

-- opts = {
--     log_level = 'DEBUG', -- Only for debugging purposes
-- },
--}
