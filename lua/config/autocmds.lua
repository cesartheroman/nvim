-- See `:help lua-guide-autocommands`
--Autocmds are automatically loaded on the VeryLazy event

-- Highlight when yanking (copying) text
--  See `:help vim.highlight.on_yank()`
vim.api.nvim_create_autocmd('TextYankPost', {
    desc = 'Highlight when yanking (copying) text',
    group = vim.api.nvim_create_augroup('kickstart-highlight-yank', { clear = true }),
    callback = function()
        vim.hl.on_yank()
    end,
})

-- Dynamic tab formatting for Go and Python
vim.api.nvim_create_autocmd('FileType', {
    pattern = { 'go', 'python' },
    callback = function()
        vim.opt_local.tabstop = 4
        vim.opt_local.shiftwidth = 4
        vim.opt_local.softtabstop = 4
        vim.opt_local.expandtab = vim.bo.filetype == 'python'
    end,
})

-- Create an augroup to avoid duplicate autocommands
local work_project_indent_group = vim.api.nvim_create_augroup('WorkProjectIndent', { clear = true })
local work_dir = vim.fn.expand('~/code/projects/work'):gsub('/+$', '')
local config_path_cache = {}
local prettier_config_cache = {}

local function find_prettier_config(current_dir)
    if config_path_cache[current_dir] ~= nil then
        local cached_path = config_path_cache[current_dir]
        return cached_path ~= false and cached_path or nil
    end

    local config_path = vim.fn.findfile('.prettierrc', current_dir .. ';')
    if config_path == '' then
        config_path_cache[current_dir] = false
        return nil
    end

    config_path = vim.fn.fnamemodify(config_path, ':p')
    config_path_cache[current_dir] = config_path

    if prettier_config_cache[config_path] ~= nil then
        local cached_config = prettier_config_cache[config_path]
        return cached_config ~= false and cached_config or nil
    end

    local content = table.concat(vim.fn.readfile(config_path), '\n')
    local ok, config = pcall(vim.fn.json_decode, content)
    if not ok or type(config) ~= 'table' then
        vim.notify('Failed to parse ' .. config_path, vim.log.levels.ERROR)
        prettier_config_cache[config_path] = false
        return nil
    end

    prettier_config_cache[config_path] = config
    return config
end

-- Autocommand to override any js/ts indent settings to favor project settings
vim.api.nvim_create_autocmd({ 'BufReadPost', 'BufNewFile' }, {
    group = work_project_indent_group,
    pattern = { '*.js', '*.ts', '*.jsx', '*.tsx' },
    callback = function(event)
        local bufname = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(event.buf), ':p')
        if bufname == '' or bufname:sub(1, #work_dir + 1) ~= work_dir .. '/' then
            return
        end

        local current_dir = vim.fn.fnamemodify(bufname, ':p:h')
        local config = find_prettier_config(current_dir)
        if not config then
            return -- No configuration file found, so keep your defaults
        end

        local tab_width = config.tabWidth or 2
        vim.bo[event.buf].tabstop = tab_width
        vim.bo[event.buf].shiftwidth = tab_width
        vim.bo[event.buf].softtabstop = tab_width
        vim.bo[event.buf].expandtab = not config.useTabs
    end,
})

-- Refresh cached Prettier settings if the project config changes during this session.
vim.api.nvim_create_autocmd('BufWritePost', {
    group = work_project_indent_group,
    pattern = '.prettierrc',
    callback = function(event)
        local config_path = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(event.buf), ':p')
        prettier_config_cache[config_path] = nil
        config_path_cache = {}
    end,
})
