-- macOS: the OAuth token from `claude setup-token`, if it's in the Keychain. Without it (and on
-- Linux) the bridge uses your normal `claude` login.
local function keychain_token()
    if vim.fn.has('mac') == 0 then
        return nil
    end
    local out = vim.fn.system({ 'security', 'find-generic-password', '-s', 'claude-code-oauth', '-w' })
    out = vim.trim(out)
    return vim.v.shell_error == 0 and out ~= '' and out or nil
end

local claude_env = {
    -- Claude Code prefers an API key from the environment over your subscription. An exported
    -- ANTHROPIC_API_KEY (for other tools) fails with "Invalid API key", so the bridge gets it empty.
    ANTHROPIC_API_KEY = function()
        return ''
    end,
    CLAUDE_CODE_OAUTH_TOKEN = keychain_token,
}

return {
    {
        'olimorris/codecompanion.nvim',
        cmd = {
            'CodeCompanion',
            'CodeCompanionActions',
            'CodeCompanionChat',
            'CodeCompanionCLI',
            'CodeCompanionCodeReview',
            'CodeCompanionHistory',
        },
        dependencies = {
            'nvim-lua/plenary.nvim', -- Required by CodeCompanion
            'nvim-treesitter/nvim-treesitter', -- Parsers (markdown, yaml) for chat + prompt library
            'ravitemer/codecompanion-history.nvim', -- Save and load conversation history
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
        },
        opts = {
            extensions = {
                history = {
                    enabled = true,
                    opts = {
                        keymap = 'gh',
                        save_chat_keymap = 'sc',
                        auto_save = true,
                        auto_generate_title = false, -- needs an HTTP (API-key) adapter; ACP agents can't do it
                        continue_last_chat = false,
                        delete_on_clearing_chat = false,
                        picker = 'telescope',
                        enable_logging = false,
                        dir_to_save = vim.fn.stdpath('data') .. '/codecompanion-history',
                    },
                },
            },
            display = {
                action_palette = {
                    provider = 'default',
                },
                chat = {
                    show_context = true,
                    show_header_separator = false,
                    show_settings = false,
                },
                -- Agent pane: vertical by default; <leader>cw toggles horizontal (height used then)
                cli = {
                    window = {
                        layout = 'vertical',
                        height = 0.4,
                    },
                },
            },
            adapters = {
                -- Subscription-backed agents over ACP (no API keys).
                -- Bridges: npm i -g @agentclientprotocol/claude-agent-acp @agentclientprotocol/codex-acp
                acp = {
                    -- Claude Pro. macOS: OAuth token from `claude setup-token` in the Keychain when it's
                    -- there (the bridge may not read the interactive login on macOS), else the `claude`
                    -- login. Linux: the `claude` login from ~/.claude/.credentials.json.
                    claude_code = function()
                        return require('codecompanion.adapters').extend('claude_code', {
                            env = claude_env,
                        })
                    end,
                    -- Same Claude login, pinned to Haiku: fast and light on Pro usage for inline edits
                    claude_haiku = function()
                        return require('codecompanion.adapters').extend('claude_code', {
                            name = 'claude_haiku',
                            formatted_name = 'Claude Haiku',
                            env = claude_env,
                            defaults = {
                                session_config_options = {
                                    model = 'haiku', -- Claude Code alias for the current Haiku
                                },
                            },
                        })
                    end,
                    -- ChatGPT/Codex Pro: reuses the `codex login` session in ~/.codex/auth.json
                    codex = function()
                        return require('codecompanion.adapters').extend('codex', {
                            defaults = {
                                auth_method = 'chat-gpt',
                            },
                        })
                    end,
                    opts = {
                        show_presets = false, -- only list the agents defined here in `ga`
                    },
                },
                http = {
                    -- API-key fallback for testing; pick it with `ga`
                    gemini = function()
                        return require('codecompanion.adapters').extend('gemini', {
                            env = {
                                api_key = 'GEMINI_API_KEY',
                            },
                        })
                    end,
                    opts = {
                        show_presets = false,
                    },
                },
            },
            interactions = {
                chat = {
                    adapter = 'claude_code',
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
                            opts = {
                                adapter = 'jina', -- v20 default is markitdown (needs a local install)
                            },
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
                    adapter = 'claude_haiku',
                    -- Inline only ships #{chat} and #{clipboard}; these mirror the chat buffer's items
                    editor_context = {
                        ['quickfix'] = {
                            description = 'Share the quickfix list',
                            callback = function()
                                local lines = {}
                                for _, item in ipairs(vim.fn.getqflist()) do
                                    local name = item.bufnr > 0 and vim.fn.bufname(item.bufnr) or ''
                                    local type = item.type ~= '' and (' [' .. item.type .. ']') or ''
                                    table.insert(
                                        lines,
                                        string.format('%s:%d:%s %s', name, item.lnum, type, vim.trim(item.text))
                                    )
                                end
                                if #lines == 0 then
                                    vim.notify('Quickfix list is empty', vim.log.levels.WARN)
                                    return nil
                                end
                                return 'My quickfix list:\n\n<quickfix>\n'
                                    .. table.concat(lines, '\n')
                                    .. '\n</quickfix>'
                            end,
                        },
                        ['diagnostics'] = {
                            description = 'Share the diagnostics for the current buffer',
                            callback = function(ec)
                                local bufnr = ec.inline.buffer_context.bufnr
                                local lines = {}
                                for _, d in ipairs(vim.diagnostic.get(bufnr)) do
                                    local source = d.source and (' (' .. d.source .. ')') or ''
                                    table.insert(
                                        lines,
                                        string.format(
                                            'line %d [%s] %s%s',
                                            d.lnum + 1,
                                            vim.diagnostic.severity[d.severity],
                                            d.message,
                                            source
                                        )
                                    )
                                end
                                if #lines == 0 then
                                    vim.notify('No diagnostics in this buffer', vim.log.levels.WARN)
                                    return nil
                                end
                                return 'Diagnostics for this buffer:\n\n<diagnostics>\n'
                                    .. table.concat(lines, '\n')
                                    .. '\n</diagnostics>'
                            end,
                        },
                    },
                },
                -- Claude Code / Codex in a terminal split, on their subscriptions.
                -- Run `:CodeCompanionCLI Install` once to add Claude's hooks to ~/.claude/settings.json
                cli = {
                    agent = 'claude_code',
                    agents = {
                        claude_code = {
                            cmd = 'claude', -- must be `claude` for the hooks to match
                            args = {},
                            resume_args = { '--continue' },
                            description = 'Claude Code (Pro)',
                        },
                        codex = {
                            cmd = 'codex',
                            args = {},
                            resume_args = { 'resume', '--last' },
                            description = 'Codex (ChatGPT Pro)',
                        },
                    },
                    opts = {
                        auto_insert = true, -- insert mode on entering the pane, normal mode on leaving
                    },
                },
            },
        },
        keys = {
            -- {
            --     '<leader>cc',
            --     '<cmd>CodeCompanionChat<CR>',
            --     desc = 'Toggle a chat buffer',
            --     mode = { 'n', 'v' },
            -- },
            -- {
            --     '<leader>ch',
            --     '<cmd>CodeCompanionHistory<CR>',
            --     desc = 'CodeCompanion chat history',
            --     mode = { 'n', 'v' },
            -- },
            -- {
            --     '<leader>cp',
            --     '<cmd>CodeCompanion<CR>',
            --     desc = 'CodeCompanion inline prompt',
            --     mode = { 'v' },
            -- },
            -- {
            --     '<leader>cp', -- was <C-a>, which shadowed Vim's increment-number
            --     '<cmd>CodeCompanionActions<CR>',
            --     desc = 'CodeCompanion action palette',
            --     mode = { 'n', 'v' },
            -- },
            {
                '<leader>ci',
                ':CodeCompanion<CR>', -- `:` (not <cmd>) so a visual selection becomes the range
                desc = 'Inline prompt (Claude Haiku)',
                mode = { 'n', 'v' },
                silent = true,
            },
            -- CLI agents (terminal split). ck/cs/cd go to the last agent used
            {
                '<leader>cl',
                '<cmd>CodeCompanionCLI<CR>',
                desc = 'Claude Code: open',
            },
            {
                '<leader>cr',
                '<cmd>CodeCompanionCLI Resume<CR>',
                desc = 'Claude Code: resume last session',
            },
            {
                '<leader>cx',
                '<cmd>CodeCompanionCLI agent=codex<CR>',
                desc = 'Codex: open',
            },
            {
                '<leader>cX',
                '<cmd>CodeCompanionCLI Resume agent=codex<CR>',
                desc = 'Codex: resume last session',
            },
            {
                '<leader>ck',
                function()
                    -- Normal mode: pre-fill #{buffer} (an @path to this file). Visual mode: the
                    -- selection is sent along automatically. `:w` sends, `:w!` sends and submits.
                    if vim.fn.mode():match('[vV\22]') then
                        require('codecompanion').cli({ prompt = true })
                    else
                        require('codecompanion').cli('#{buffer} ', { prompt = true })
                    end
                end,
                desc = 'CLI agent: prompt about this file/selection',
                mode = { 'n', 'v' },
            },
            {
                '<leader>cs',
                function()
                    local win = vim.api.nvim_get_current_win()
                    require('codecompanion').cli('#{this}', { focus = false })
                    -- focus = false never opens the pane, so the text would land in a hidden
                    -- (or brand-new) agent. Show it, keep the cursor here, and confirm.
                    local agent = require('codecompanion.interactions.cli').last_cli()
                    if not agent then
                        return
                    end
                    if not agent.ui:is_visible() then
                        agent.ui:open()
                        vim.api.nvim_set_current_win(win)
                        vim.cmd('stopinsert')
                    end
                    vim.notify('Sent to ' .. (agent.agent and agent.agent.description or 'CLI agent'))
                end,
                desc = 'CLI agent: send file/selection',
                mode = { 'n', 'v' },
            },
            {
                '<leader>cd',
                function()
                    require('codecompanion').cli('#{diagnostics} Can you fix these?', { focus = false, submit = true })
                end,
                desc = 'CLI agent: fix diagnostics',
            },
            {
                '<leader>cw',
                function()
                    local window = require('codecompanion.config').display.cli.window
                    local agent = require('codecompanion.interactions.cli').get_visible()
                    local from_win = vim.api.nvim_get_current_win()
                    local in_agent = agent and vim.api.nvim_get_current_buf() == agent.bufnr
                    if agent then
                        agent.ui:hide() -- hide with the current layout, before switching it
                    end
                    window.layout = window.layout == 'horizontal' and 'vertical' or 'horizontal'
                    if agent then
                        agent.ui:open()
                        if not in_agent and vim.api.nvim_win_is_valid(from_win) then
                            vim.api.nvim_set_current_win(from_win)
                            vim.cmd('stopinsert')
                        end
                    end
                    vim.notify('Agent pane: ' .. window.layout)
                end,
                desc = 'CLI agent: toggle vertical/horizontal pane',
            },
            {
                '<leader>cv',
                '<cmd>CodeCompanionCodeReview<CR>',
                desc = 'Review agent changes',
            },
        },
        init = function()
            -- In the agent pane, <Esc> (and <Esc><Esc>, which rewinds) belong to
            -- the agent, so leave terminal mode with <C-q> instead. Buffer-local only.
            vim.api.nvim_create_autocmd('User', {
                pattern = 'CodeCompanionCLICreated',
                callback = function(args)
                    local bufnr = args.data and args.data.bufnr
                    if bufnr then
                        vim.keymap.set('t', '<C-q>', [[<C-\><C-n>]], { buffer = bufnr, desc = 'Leave terminal mode' })
                        -- vim-tmux-navigator's terminal maps start with <C-w> (Vim-only), which Neovim
                        -- just types into the agent. Navigate splits/tmux panes directly instead.
                        for key, dir in pairs({ h = 'Left', j = 'Down', k = 'Up', l = 'Right' }) do
                            vim.keymap.set('t', '<C-' .. key .. '>', '<Cmd>TmuxNavigate' .. dir .. '<CR>', {
                                buffer = bufnr,
                                desc = 'Navigate ' .. dir:lower(),
                            })
                        end
                    end
                end,
            })
        end,
    },
}
