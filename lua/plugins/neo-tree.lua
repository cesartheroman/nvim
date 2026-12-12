return {
    'nvim-neo-tree/neo-tree.nvim',
    branch = 'v3.x',
    keys = {
        {
            '<leader>e',
            '<cmd>Neotree toggle<CR>',
            desc = 'Toggle Neotree',
        },
        {
            '<leader>ef',
            '<cmd>Neotree reveal_force_cwd<CR>',
            desc = 'Reveal file in Neotree (CWD)',
        },
    },
    dependencies = {
        'nvim-lua/plenary.nvim',
        'nvim-tree/nvim-web-devicons',
        'MunifTanjim/nui.nvim',
    },
}
