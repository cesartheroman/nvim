return {
    'mfussenegger/nvim-lint',
    event = { 'BufReadPre', 'BufNewFile' },
    config = function()
        local lint = require('lint')

        -- JS/TS linting is handled by the eslint LSP (see lsp/lspconfig.lua)
        lint.linters_by_ft = {
            php = { 'phpstan' },
        }

        local lint_augroup = vim.api.nvim_create_augroup('lint', { clear = true })
        vim.api.nvim_create_autocmd({ 'BufReadPost', 'BufWritePost', 'InsertLeave' }, {
            group = lint_augroup,
            callback = function(event)
                if not lint.linters_by_ft[vim.bo[event.buf].filetype] then
                    return
                end
                lint.try_lint(nil, { ignore_errors = true })
            end,
        })

        vim.keymap.set('n', '<leader>li', function()
            lint.try_lint()
        end, { desc = 'trigger linting for current file' })
    end,
}
