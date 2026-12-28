return {
    'folke/which-key.nvim',
    event = 'VeryLazy',
    opts = {
        plugins = { spelling = { enabled = true } },
        -- Group labels (which-key v3 spec). Actual mappings live with their plugins.
        spec = {
            { '[', group = 'prev' },
            { ']', group = 'next' },
            { '<leader>a', group = 'ask (agent)' },
            { '<leader>b', group = 'buffer' },
            { '<leader>c', group = 'code / codecompanion' },
            { '<leader>d', group = 'document' },
            { '<leader>g', group = 'git' },
            { '<leader>h', group = 'harpoon' },
            { '<leader>l', group = 'lint / sessions' },
            { '<leader>r', group = 'rename / relnum' },
            { '<leader>s', group = 'search / splits' },
            { '<leader>u', group = 'ui' },
            { '<leader>v', group = 'vim maximize' },
            { '<leader>w', group = 'workspace' },
        },
    },
}
