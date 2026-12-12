return {
    --  To check the current status of installed tools and/or manually install other tools, you can run
    --    :Mason
    --
    --  You can press `g?` for help in this menu.
    {
        'williamboman/mason.nvim',
        -- Loaded by nvim-lspconfig (as a dependency) or by these commands
        cmd = { 'Mason', 'MasonInstall', 'MasonUpdate' },
        opts = {
            ui = {
                icons = {
                    package_installed = '✓',
                    package_pending = '➜',
                    package_uninstalled = '✗',
                },
            },
        },
    },
    -- Formatters/linters. Depends on mason (not the other way around) to avoid a
    -- circular load between the two plugins.
    {
        'WhoIsSethDaniel/mason-tool-installer.nvim',
        dependencies = { 'williamboman/mason.nvim' },
        opts = {
            ensure_installed = {
                'stylua',
                'prettier',
                'blade-formatter', -- conform: blade
                'phpstan', -- nvim-lint: php
            },
        },
    },
}
