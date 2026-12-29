-- Select code, ask Claude about it, follow the answer around the codebase.
-- The code lives in lua/codereader/; answers run through CodeCompanion's chat (claude_code adapter).
local function cr(fn, ...)
    local args = { ... }
    return function()
        require('codereader')[fn](unpack(args))
    end
end

return {
    {
        dir = vim.fn.stdpath('config') .. '/lua/codereader', -- local module, nothing to install
        name = 'codereader',
        event = 'VeryLazy', -- note marks should be there before the first ask
        dependencies = { 'olimorris/codecompanion.nvim' },
        opts = {},
        config = function(_, opts)
            require('codereader').setup(opts)
        end,
        keys = {
            { '<leader>aa', cr('ask'), mode = { 'n', 'x' }, desc = 'Ask (quick answer inline)' },
            { '<leader>aA', cr('ask', 'chat'), mode = { 'n', 'x' }, desc = 'Ask (answer in chat)' },
            {
                '<leader>ae',
                cr('ask_preset', 'Explain what this code does and how it fits into the rest of the codebase.'),
                mode = { 'n', 'x' },
                desc = 'Explain block',
            },
            {
                '<leader>at',
                cr(
                    'ask_preset',
                    'Who calls this, and in what situations? Trace the main call paths back to where they start.'
                ),
                mode = { 'n', 'x' },
                desc = 'Trace: who calls this?',
            },
            { '<leader>ac', cr('collect'), mode = { 'n', 'x' }, desc = 'Add block to next question' },
            {
                '<leader>an',
                function()
                    require('codereader.notes').save()
                end,
                desc = 'Save answer as note',
            },
            {
                '<leader>al',
                function()
                    require('codereader.notes').list()
                end,
                desc = 'List notes',
            },
            {
                '<leader>aq',
                function()
                    require('codereader.answer').reopen()
                end,
                desc = 'Reopen quick answer',
            },
            {
                '<leader>ap',
                function()
                    require('codereader.answer').toggle_chat()
                end,
                desc = 'Toggle chat',
            },
            {
                '<leader>ar',
                function()
                    require('codereader.refs').open_qf()
                end,
                desc = 'Agent refs → quickfix',
            },
            {
                '<leader>av',
                function()
                    require('codereader.refs').toggle()
                end,
                desc = 'Toggle ref annotations',
            },
            {
                '<leader>ag',
                function()
                    require('codereader.tour').start()
                end,
                desc = 'Guided tour: walk me through…',
            },
            {
                '<leader>aG',
                function()
                    require('codereader.tour').resume()
                end,
                desc = 'Resume tour / back to the current stop',
            },
            {
                ']g',
                function()
                    require('codereader.tour').step(1)
                end,
                desc = 'Next tour stop',
            },
            {
                '[g',
                function()
                    require('codereader.tour').step(-1)
                end,
                desc = 'Previous tour stop',
            },
            {
                'go',
                function()
                    return require('codereader.tour').go_key()
                end,
                expr = true,
                desc = 'Tour outline (during a tour)',
            },
            {
                ']r',
                function()
                    require('codereader.refs').step(1)
                end,
                desc = 'Next agent ref',
            },
            {
                '[r',
                function()
                    require('codereader.refs').step(-1)
                end,
                desc = 'Previous agent ref',
            },
        },
    },
}
