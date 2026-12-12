return {
    'lewis6991/gitsigns.nvim',
    event = { 'BufReadPre', 'BufNewFile' },
    opts = {
        -- See `:help gitsigns.txt`
        signs = {
            add = { text = '+' },
            change = { text = '~' },
            delete = { text = '_' },
            topdelete = { text = '‾' },
            changedelete = { text = '~' },
        },
        -- Buffer-local hunk maps; runs for every buffer gitsigns attaches to.
        -- Global git maps (<leader>gg, <leader>gf) live in keymaps.lua / telescope.lua.
        on_attach = function(bufnr)
            local gitsigns = require('gitsigns')
            local map = function(lhs, rhs, desc)
                vim.keymap.set('n', lhs, rhs, { buffer = bufnr, desc = desc })
            end

            map('<leader>gp', gitsigns.preview_hunk, '[G]it [P]review Hunk')
            map('<leader>gb', gitsigns.toggle_current_line_blame, '[G]it [B]lame (toggle inline)')
            map('<leader>gbp', gitsigns.blame_line, 'Show [G]it [B]lame [P]op-up')
            map('<leader>gsh', gitsigns.stage_hunk, '[G]it [S]tage [H]unk (toggle)')
            map('<leader>gsu', gitsigns.reset_hunk, '[G]it reset hunk (discards changes)')
            map('<leader>gsb', gitsigns.stage_buffer, '[G]it [S]tage [B]uffer')
            map('<leader>gl', function()
                gitsigns.nav_hunk('prev')
            end, '[G]it [L]ast Hunk')
            map('<leader>gn', function()
                gitsigns.nav_hunk('next')
            end, '[G]it [N]ext Hunk')
        end,
    },
}
