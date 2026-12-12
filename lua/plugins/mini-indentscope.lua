return {
    'echasnovski/mini.indentscope',
    event = { 'BufReadPost', 'BufNewFile' },
    -- `init` is a lazy.nvim spec field (runs at startup), not a mini.indentscope option
    init = function()
        vim.api.nvim_create_autocmd('FileType', {
            group = vim.api.nvim_create_augroup('mini-indentscope-disable', { clear = true }),
            pattern = {
                'help',
                'alpha',
                'dashboard',
                'neo-tree',
                'Trouble',
                'trouble',
                'lazy',
                'mason',
                'notify',
                'toggleterm',
                'lazyterm',
                'codecompanion',
            },
            callback = function()
                vim.b.miniindentscope_disable = true
            end,
        })
    end,
    opts = {
        symbol = '│',
        options = { try_as_border = true },
    },
}
