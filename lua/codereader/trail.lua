-- The trail: the last few files you jumped through to get here, read from the jumplist.
-- Sent to the agent with every question and shown as a chip in the prompt.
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

return M
