return {
    'rmagatti/auto-session',
    event = 'VimEnter',
    keys = {
        {
            '<leader>ls',
            function()
                require('auto-session.session-lens').search_session({})
            end,
            desc = '[l]ist [s]essions',
        },
        {
            '<leader>ss',
            function()
                require('auto-session').SaveSession()
            end,
            desc = '[s]ession [s]ave',
        },
    },
    config = function()
        require('auto-session').setup({
            log_level = 'error',
            auto_save = false,
            session_lens = {
                buftypes_to_ignore = {},
                load_on_setup = false, -- true would load Telescope at startup; the picker loads it on demand
                mappings = {
                    alternate_session = { 'i', '<C-S>' },
                    copy_session = { 'i', '<C-Y>' },
                    delete_session = { 'i', '<C-D>' },
                },
                previewer = false,
                theme_conf = {
                    border = true,
                },
            },
            suppressed_dirs = { '~/', '~/Projects', '~/Downloads', '/' },
        })

        -- For better auto-session experience
        vim.opt.sessionoptions = 'blank,buffers,curdir,folds,help,tabpages,winsize,winpos,terminal,localoptions'
    end,
}
