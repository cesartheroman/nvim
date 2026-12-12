-- Format-on-save only runs when the project opts in to the formatter (a config file or
-- a mention in its manifest). This avoids reformatting whole files with default settings
-- in repos that don't use prettier/stylua/ruff. `<leader>fo` always formats.
local prettier_files = {
    '.prettierrc',
    '.prettierrc.json',
    '.prettierrc.json5',
    '.prettierrc.yaml',
    '.prettierrc.yml',
    '.prettierrc.toml',
    '.prettierrc.js',
    '.prettierrc.cjs',
    '.prettierrc.mjs',
    '.prettierrc.ts',
    'prettier.config.js',
    'prettier.config.cjs',
    'prettier.config.mjs',
    'prettier.config.ts',
}

---@param bufnr integer
---@param markers string[] files whose presence (in any parent dir) means "project uses it"
---@param manifest? string a file to search for `needles` (e.g. package.json)
---@param needles? string[]
local function project_uses(bufnr, markers, manifest, needles)
    if vim.fs.root(bufnr, markers) then
        return true
    end
    if not manifest then
        return false
    end
    local root = vim.fs.root(bufnr, manifest)
    if not root then
        return false
    end
    local ok, lines = pcall(vim.fn.readfile, root .. '/' .. manifest)
    if not ok then
        return false
    end
    local content = table.concat(lines, '\n')
    for _, needle in ipairs(needles or {}) do
        if content:find(needle, 1, true) then
            return true
        end
    end
    return false
end

local function uses_prettier(bufnr)
    return project_uses(bufnr, prettier_files, 'package.json', { '"prettier"' })
end

-- filetype -> predicate deciding whether format-on-save should run
local save_gates = {
    javascript = uses_prettier,
    typescript = uses_prettier,
    javascriptreact = uses_prettier,
    typescriptreact = uses_prettier,
    html = uses_prettier,
    css = uses_prettier,
    lua = function(bufnr)
        return project_uses(bufnr, { '.stylua.toml', 'stylua.toml' })
    end,
    python = function(bufnr)
        return project_uses(bufnr, { 'ruff.toml', '.ruff.toml' }, 'pyproject.toml', { '[tool.ruff', '[tool.black' })
    end,
    -- go (gofmt) and blade have a single canonical style: always format
}

return {
    'stevearc/conform.nvim',
    event = { 'BufReadPre', 'BufNewFile' },
    cmd = 'ConformInfo',
    config = function()
        local conform = require('conform')

        conform.setup({
            formatters_by_ft = {
                lua = { 'stylua' },
                javascript = { 'prettier' },
                typescript = { 'prettier' },
                javascriptreact = { 'prettier' },
                typescriptreact = { 'prettier' },
                html = { 'prettier' },
                go = { 'gofmt' },
                python = { 'ruff_organize_imports', 'ruff_format' },
                css = { 'prettier' },
                blade = { 'blade-formatter' },
            },
            format_on_save = function(bufnr)
                if vim.g.disable_autoformat or vim.b[bufnr].disable_autoformat then
                    return
                end
                local gate = save_gates[vim.bo[bufnr].filetype]
                if gate and not gate(bufnr) then
                    return
                end
                return { timeout_ms = 500, lsp_format = 'fallback' }
            end,
        })

        vim.keymap.set({ 'n', 'v' }, '<leader>fo', function()
            conform.format({
                async = false,
                lsp_format = 'fallback',
            })
        end, { desc = '[fo]rmat file' })

        vim.keymap.set('n', '<leader>uf', function()
            vim.g.disable_autoformat = not vim.g.disable_autoformat
            vim.notify('Format on save ' .. (vim.g.disable_autoformat and 'disabled' or 'enabled'))
        end, { desc = 'Toggle [f]ormat on save' })
    end,
}
