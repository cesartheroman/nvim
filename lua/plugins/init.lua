--  For plugins that are <= 10 lines of config
return {
    'christoomey/vim-tmux-navigator',
    {
        'tpope/vim-fugitive',
        cmd = { 'Git', 'G', 'Gdiffsplit', 'Gvdiffsplit', 'Gread', 'Gwrite', 'Ggrep', 'GMove', 'GDelete', 'GBrowse', 'Gedit' },
    },
    { 'folke/tokyonight.nvim', event = 'User LazyColorscheme' },
    { 'catppuccin/nvim', event = 'User LazyColorscheme' },
    { 'Shatur/neovim-ayu', event = 'User LazyColorscheme' },
    {
        'szw/vim-maximizer',
        keys = {
            { '<leader>vm', '<cmd>MaximizerToggle<CR>', desc = '[v]im [m]aximize split' },
        },
    },
    -- Moved out of codecompanion's dependencies so they load independently
    { 'folke/ts-comments.nvim', event = 'VeryLazy', opts = {} },
    { 'kylechui/nvim-surround', event = 'VeryLazy', opts = {} },
    {
        'folke/todo-comments.nvim',
        event = 'BufReadPost',
        dependencies = { 'nvim-lua/plenary.nvim' },
        opts = { signs = false },
    },
    {
        'bluz71/vim-nightfly-colors',
        priority = 1000,
        init = function()
            vim.cmd.colorscheme('nightfly')
        end,
    },
}
