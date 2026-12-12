return {
    'folke/noice.nvim',
    event = 'VeryLazy',
    dependencies = {
        'MunifTanjim/nui.nvim',
        {
            'rcarriga/nvim-notify',
            -- Use the ColorScheme event for nvim-notify's setup within the dependency definition
            event = 'ColorScheme',
            opts = {
                background_colour = '#000000',
                top_down = false,
            },
            config = function(_, opts)
                require('notify').setup(opts)
            end,
        },
    },
    config = function()
        require('noice').setup({
            lsp = {
                -- override markdown rendering so LSP hover/docs use **Treesitter**
                override = {
                    ['vim.lsp.util.convert_input_to_markdown_lines'] = true,
                    ['vim.lsp.util.stylize_markdown'] = true,
                },
                -- blink.cmp shows signature help itself
                signature = { enabled = false },
            },
            messages = {
                enabled = true,
                view_search = 'virtualtext',
            },
            routes = {
                {
                    filter = {
                        event = 'notify',
                        find = 'No information available',
                    },
                    opts = { skip = true },
                },
            },
            -- you can enable a preset for easier configuration
            presets = {
                bottom_search = true, -- use a classic bottom cmdline for search
                command_palette = true, -- position the cmdline and popupmenu together
                long_message_to_split = true, -- long messages will be sent to a split
                inc_rename = false, -- enables an input dialog for inc-rename.nvim
            },
            views = {
                cmdline_popup = {
                    position = {
                        row = 3,
                        col = '50%',
                    },
                    size = {
                        width = '60%', -- Set desired width here
                        height = 'auto',
                    },
                },
            },
        })

        vim.keymap.set('n', '<leader>dn', function()
            require('notify').dismiss({ silent = true, pending = true })
        end, { desc = '[d]ismiss [n]otification' })
    end,
}
