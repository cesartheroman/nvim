-- See `:help lua-guide-autocommands`

-- Highlight when yanking (copying) text
--  See `:help vim.hl.on_yank()`
vim.api.nvim_create_autocmd('TextYankPost', {
    desc = 'Highlight when yanking (copying) text',
    group = vim.api.nvim_create_augroup('kickstart-highlight-yank', { clear = true }),
    callback = function()
        vim.hl.on_yank()
    end,
})

-- Indentation:
--  - Go/Python defaults live in after/ftplugin/{go,python}.lua
--  - Per-project indentation comes from .editorconfig (built into Neovim) and
--    guess-indent.nvim (detects tabs/spaces/width from the file's contents)
