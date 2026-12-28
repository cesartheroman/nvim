-- The trail: the last few files you jumped through to get here, read from the jumplist.
-- Shown in the winbar and sent to the agent with every question.
local util = require('codereader.util')

local M = {}

local MAX = 3

---@class CodeReader.TrailStop
---@field rel string
---@field lnum integer
---@field symbol? string

---Previous stops (oldest first), one per file, newest MAX files only. Excludes the current buffer.
---@param win? integer
---@return CodeReader.TrailStop[]
function M.get(win)
    win = win or vim.api.nvim_get_current_win()
    local cur = vim.api.nvim_win_get_buf(win)
    local jl = vim.fn.getjumplist(win)
    local list, idx = jl[1] or {}, jl[2] or 0
    local stops, seen = {}, { [cur] = true }
    local root = vim.fs.normalize(util.root(cur)) .. '/'
    for i = math.min(idx, #list), 1, -1 do
        local e = list[i]
        local name = e and vim.api.nvim_buf_is_valid(e.bufnr) and vim.fs.normalize(vim.api.nvim_buf_get_name(e.bufnr))
            or ''
        -- Only stops in this repo: the jumplist also holds old jumps from other projects (shada)
        if e and not seen[e.bufnr] and util.is_file_buf(e.bufnr) and name:sub(1, #root) == root then
            seen[e.bufnr] = true
            local stop = { rel = util.rel(vim.api.nvim_buf_get_name(e.bufnr)), lnum = e.lnum }
            if vim.api.nvim_buf_is_loaded(e.bufnr) then
                local sym = util.symbol(e.bufnr, e.lnum - 1)
                stop.symbol = sym and sym.name or nil
            end
            table.insert(stops, 1, stop)
            if #stops >= MAX then
                break
            end
        end
    end
    return stops
end

---@param stop CodeReader.TrailStop
---@return string
function M.label(stop)
    local base = vim.fn.fnamemodify(stop.rel, ':t') .. ':' .. stop.lnum
    return stop.symbol and (base .. ' ' .. stop.symbol) or base
end

local function esc(s)
    return (s:gsub('%%', '%%%%'))
end

---Refresh the winbar of one window.
---@param win integer
local function update(win)
    if not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_config(win).relative ~= '' then
        return
    end
    local buf = vim.api.nvim_win_get_buf(win)
    if not util.is_file_buf(buf) then
        return
    end
    local here = util.rel(vim.api.nvim_buf_get_name(buf))
    local row = vim.api.nvim_win_get_cursor(win)[1] - 1
    local sym = util.symbol(buf, row)
    local parts = {}
    for _, stop in ipairs(M.get(win)) do
        table.insert(parts, '%#CodeReaderTrail#' .. esc(M.label(stop)))
    end
    local cur = '%#CodeReaderTrailHere#' .. esc(here) .. (sym and ('%#CodeReaderTrail# › ' .. esc(sym.name)) or '')
    local bar
    if #parts > 0 then
        bar = '%#CodeReaderTrail# trail  '
            .. table.concat(parts, '%#CodeReaderTrailSep#  ›  ')
            .. '%#CodeReaderTrailSep#  ›  '
            .. cur
    else
        bar = ' ' .. cur
    end
    vim.wo[win].winbar = bar
end

function M.setup()
    local group = vim.api.nvim_create_augroup('CodeReaderTrail', { clear = true })
    vim.api.nvim_create_autocmd({ 'BufWinEnter', 'WinEnter', 'CursorHold' }, {
        group = group,
        callback = function()
            update(vim.api.nvim_get_current_win())
        end,
    })
end

return M
