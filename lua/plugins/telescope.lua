return {
    -- The dependencies are proper plugin specifications as well - anything
    -- you do for a plugin at the top level, you can do for a dependency.
    --
    -- Use the `dependencies` key to specify the dependencies of a particular plugin
    -- Fuzzy Finder (files, lsp, etc)
    'nvim-telescope/telescope.nvim',
    cmd = 'Telescope',
    -- master (not 0.1.x): fixes the Neovim 0.11 LSP deprecation warnings
    -- Loaded on first use of any key below (or `require('telescope...')` from other plugins)
    -- stylua: ignore
    keys = {
        { '<leader>sh', function() require('telescope.builtin').help_tags() end, desc = '[S]earch [H]elp' },
        { '<leader>sk', function() require('telescope.builtin').keymaps() end, desc = '[S]earch [K]eymaps' },
        { '<leader>sf', function() require('telescope.builtin').find_files() end, desc = '[S]earch [F]iles' },
        { '<leader>st', function() require('telescope.builtin').builtin() end, desc = '[S]earch [T]elescope' },
        { '<leader>sw', function() require('telescope.builtin').grep_string() end, desc = '[S]earch current [W]ord' },
        { '<leader>sg', function() require('telescope.builtin').live_grep() end, desc = '[S]earch by [G]rep' },
        { '<leader>sd', function() require('telescope.builtin').diagnostics() end, desc = '[S]earch [D]iagnostics' },
        { '<leader>sr', function() require('telescope.builtin').resume() end, desc = '[S]earch [R]esume' },
        { '<leader>s.', function() require('telescope.builtin').oldfiles() end, desc = '[S]earch Recent Files ("." for repeat)' },
        { '<leader>/', function() require('telescope.builtin').buffers() end, desc = '[/] Find existing buffers' },
        { '<leader>gf', function() require('telescope.builtin').git_files() end, desc = '[G]it [F]iles' },
        {
            '<leader><space>',
            function()
                require('telescope.builtin').current_buffer_fuzzy_find(
                    require('telescope.themes').get_dropdown({ winblend = 10, previewer = false })
                )
            end,
            desc = '[ ] Fuzzily search in current buffer',
        },
        {
            '<leader>s/',
            function()
                require('telescope.builtin').live_grep({ grep_open_files = true, prompt_title = 'Live Grep in Open Files' })
            end,
            desc = '[S]earch [/] in Open Files',
        },
        {
            '<leader>sn',
            function() require('telescope.builtin').find_files({ cwd = vim.fn.stdpath('config') }) end,
            desc = '[S]earch [N]eovim files',
        },
        {
            '<leader>uc',
            function()
                -- Load the lazy-loaded colorschemes, then open the picker
                vim.cmd('doautocmd User LazyColorscheme')
                require('telescope.builtin').colorscheme({ enable_preview = true })
            end,
            desc = 'Colorscheme with preview',
        },
    },
    init = function()
        -- Telescope is lazy, so route the first vim.ui.select() call (e.g. code actions)
        -- through a stub that loads it; telescope-ui-select then replaces vim.ui.select.
        local original_select = vim.ui.select
        local stub
        stub = function(...)
            require('lazy').load({ plugins = { 'telescope.nvim' } })
            if vim.ui.select == stub then
                vim.ui.select = original_select -- ui-select failed to load; avoid recursion
            end
            return vim.ui.select(...)
        end
        vim.ui.select = stub
    end,
    dependencies = {
        'nvim-lua/plenary.nvim',
        { -- If encountering errors, see telescope-fzf-native README for installation instructions
            'nvim-telescope/telescope-fzf-native.nvim',

            -- `build` is used to run some command when the plugin is installed/updated.
            -- This is only run then, not every time Neovim starts up.
            build = 'make',

            -- `cond` is a condition used to determine whether this plugin should be
            -- installed and loaded.
            cond = function()
                return vim.fn.executable('make') == 1
            end,
        },
        { 'nvim-telescope/telescope-ui-select.nvim' },

        -- Useful for getting pretty icons, but requires a Nerd Font.
        { 'nvim-tree/nvim-web-devicons', enabled = vim.g.have_nerd_font },
    },
    config = function()
        -- Telescope is a fuzzy finder that comes with a lot of different things that
        -- it can fuzzy find! It's more than just a "file finder", it can search
        -- many different aspects of Neovim, your workspace, LSP, and more!
        --
        -- The easiest way to use Telescope, is to start by doing something like:
        --  :Telescope help_tags
        --
        -- After running this command, a window will open up and you're able to
        -- type in the prompt window. You'll see a list of `help_tags` options and
        -- a corresponding preview of the help.
        --
        -- Two important keymaps to use while in Telescope are:
        --  - Insert mode: <c-/>
        --  - Normal mode: ?
        --
        -- This opens a window that shows you all of the keymaps for the current
        -- Telescope picker. This is really useful to discover what Telescope can
        -- do as well as how to actually do it!

        -- [[ Configure Telescope ]]
        -- See `:help telescope` and `:help telescope.setup()`
        local actions = require('telescope.actions')
        require('telescope').setup({
            -- You can put your default mappings / updates / etc. in here
            --  All the info you're looking for is in `:help telescope.setup()`
            defaults = {
                path_display = { 'truncate' },
                mappings = {
                    i = {
                        ['<C-k>'] = actions.move_selection_previous,
                        ['<C-j>'] = actions.move_selection_next,
                        ['<C-q>'] = actions.send_selected_to_qflist + actions.open_qflist,
                    },
                },
                file_ignore_patterns = {
                    '%.git/',
                    '%.DS_Store', -- Exclude .DS_Store file
                    '%.cache/', -- Exclude .cache directory
                    '%.venv/', -- Exclude virtual environment directories (optional)
                    'dist/',
                    '%.png',
                    '%.jpg',
                    '%.jpeg',
                    '%.svg',
                    '%.gif',
                    '%.webp',
                    '%.mp4',
                    '%.pdf',
                    '%.zip',
                    '%.gz',
                    '%.woff',
                },
            },
            pickers = {
                find_files = {
                    hidden = true,
                },
            },
            extensions = {
                ['ui-select'] = {
                    require('telescope.themes').get_dropdown(),
                },
            },
        })

        -- Enable Telescope extensions if they are installed
        pcall(require('telescope').load_extension, 'fzf')
        pcall(require('telescope').load_extension, 'ui-select')

    end,
}
