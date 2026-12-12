return {
    --  To check the current status of installed tools and/or manually install other tools, you can run
    --    :Mason
    --
    --  You can press `g?` for help in this menu.
    'williamboman/mason.nvim',
    -- Load Mason only when needed
    cmd = { 'Mason', 'MasonInstall', 'MasonUpdate' },
    dependencies = {
        'williamboman/mason-lspconfig.nvim',
        'WhoIsSethDaniel/mason-tool-installer.nvim',
    },
    config = function()
        -- Enable mason and configure icons
        require('mason').setup({
            ui = {
                icons = {
                    package_installed = '✓',
                    package_pending = '➜',
                    package_uninstalled = '✗',
                },
            },
        })

        -- For formatting
        require('mason-tool-installer').setup({
            ensure_installed = {
                'stylua',
                'prettier',
                'eslint_d',
                'isort',
                'black',
            },
        })
    end,
}
