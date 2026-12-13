-- See `:help vim.keymap.set()`
-- See `:help mapleader`
-- Must happen before plugins are loaded (otherwise wrong leader will be used)
vim.g.mapleader = ' '
vim.g.maplocalleader = ' '

-- Set to true if you have a Nerd Font installed
vim.g.have_nerd_font = true

-- Set highlight on search, but clear on pressing <Esc> in normal mode
vim.keymap.set('n', '<Esc>', '<cmd>nohlsearch<CR>')

-- Use 'jk' to exist Insert mode
vim.keymap.set('i', 'jk', '<ESC>')
vim.keymap.set('i', 'kj', '<ESC>')

-- Remap :W to :w
vim.cmd('cabbrev W w')
vim.cmd('cabbrev Q q')
vim.cmd('cabbrev Wq wq')

-- Copy all
vim.keymap.set('n', '<C-c>', '<cmd> %y+ <CR>')

-- Select all
vim.keymap.set('n', '<C-g>', 'gg<S-v>G', { desc = 'select all' })

-- Navigate next buffer
vim.keymap.set('n', '<leader>bn', ':bnext<CR>', { desc = 'Buffer next' })

-- Navigate previous buffer
vim.keymap.set('n', '<leader>bp', ':bprev<CR>', { desc = 'Buffer prev' })

-- Paste over a selection without yanking it (native visual `P`)
vim.keymap.set('x', 'p', 'P', { desc = 'Paste without yanking selection' })

-- Delete single char w/o copying into register
vim.keymap.set('n', 'x', '"_x', { noremap = true, silent = true })

-- Stay in indent mode
vim.keymap.set('v', '<', '<gv', { noremap = true, silent = true })
vim.keymap.set('v', '>', '>gv', { noremap = true, silent = true })

-- Up + Down Navigation
vim.keymap.set('n', '<C-u>', '<C-u>zz', { desc = 'Move up while keeping cursor in middle of page' })
vim.keymap.set('n', '<C-d>', '<C-d>zz', { desc = 'Move down while keeping cursor in middle of page' })

--allow search terms to stay in the middle
vim.keymap.set('n', 'n', 'nzzzv')
vim.keymap.set('n', 'N', 'Nzzzv')

-- Split navigation (<C-h/j/k/l>) is provided by vim-tmux-navigator

-- Window management
vim.keymap.set('n', '<leader>sv', '<C-w>v', { desc = 'Spit window vertically' })
vim.keymap.set('n', '<leader>sz', '<C-w>s', { desc = 'Spit window horizontally' })
vim.keymap.set('n', '<leader>se', '<C-w>=', { desc = 'Make splits equal size' })
vim.keymap.set('n', '<leader>sx', '<cmd>close<CR>', { desc = 'Close current split' })

-- Resize splits with Shift+arrows (macOS takes Ctrl+arrows for Spaces/Mission Control).
-- The arrow moves the split's border in that direction (like tmux), whichever pane you're in.
-- Also in terminal mode, so the CodeCompanion agent pane can be resized from inside it.
local function move_border(dir)
    local vertical = dir == 'left' or dir == 'right'
    local step = vertical and 4 or 2
    -- Use the right/bottom border if there's a split beyond it, otherwise the left/top one
    local has_next = vim.fn.winnr(vertical and 'l' or 'j') ~= vim.fn.winnr()
    local grow = (dir == 'right' or dir == 'down') == has_next
    vim.cmd((vertical and 'vertical ' or '') .. 'resize ' .. (grow and '+' or '-') .. step)
end
vim.keymap.set({ 'n', 't' }, '<S-Left>', function() move_border('left') end, { desc = 'Move split border left' })
vim.keymap.set({ 'n', 't' }, '<S-Right>', function() move_border('right') end, { desc = 'Move split border right' })
vim.keymap.set({ 'n', 't' }, '<S-Up>', function() move_border('up') end, { desc = 'Move split border up' })
vim.keymap.set({ 'n', 't' }, '<S-Down>', function() move_border('down') end, { desc = 'Move split border down' })

-- Diagnostic keymaps
vim.keymap.set('n', '[d', function()
    vim.diagnostic.jump({ count = -1, float = true })
end, { desc = 'Go to previous [D]iagnostic message' })
vim.keymap.set('n', ']d', function()
    vim.diagnostic.jump({ count = 1, float = true })
end, { desc = 'Go to next [D]iagnostic message' })
vim.keymap.set('n', '<leader>df', vim.diagnostic.open_float, { desc = 'Show [D]iagnostic [F]loat' })
vim.keymap.set('n', '<leader>q', vim.diagnostic.setloclist, { desc = 'Open diagnostic [Q]uickfix list' })

vim.keymap.set('n', ']t', function()
    require('todo-comments').jump_next()
end, { desc = 'Next todo comment' })

vim.keymap.set('n', '[t', function()
    require('todo-comments').jump_prev()
end, { desc = 'Previous todo comment' })

-- Keymaps for saving and quitting while working on laptop
-- <cmd> runs without leaving the current mode, so the cursor/selection don't move
vim.keymap.set({ 'n', 'i', 'x' }, '<C-s>', '<cmd>w<CR>', { desc = 'Save file' })
vim.keymap.set({ 'n', 'i', 'x' }, '<C-q>', '<cmd>q<CR>', { desc = 'Quit window' })

-- Git status (fugitive)
vim.keymap.set('n', '<leader>gg', '<cmd>Git<CR>', { desc = '[G]it Status' })

vim.keymap.set('n', '<leader>ux', function()
    -- Find the most recent buffer that is still ilsted but not curretnly visible
    local buffers = vim.fn.getbufinfo({ buflisted = 1 })
    for _, buf in ipairs(buffers) do
        if buf.hidden == 1 then
            -- Open the buffer in a new split
            vim.cmd('split')
            vim.cmd('buffer ' .. buf.bufnr)
            return
        end
    end
    vim.notify('No hidden buffers to reopen.', vim.log.levels.WARN)
end, { desc = 'Reopen Last Closed Split Buffer ' })

vim.keymap.set('n', '<leader>rl', function()
    vim.o.relativenumber = not vim.o.relativenumber
end, { desc = 'Toggle relative line numbers' })
