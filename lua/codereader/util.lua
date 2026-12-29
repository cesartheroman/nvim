-- Shared helpers for codereader: repo paths and treesitter symbol lookup.
local M = {}

---Repo root for a buffer: the nearest .git, else the cwd.
---@param bufnr? integer
---@return string
function M.root(bufnr)
    return vim.fs.root(bufnr or 0, '.git') or vim.uv.cwd()
end

---Path relative to the repo root (falls back to the path as given).
---@param path string
---@param root? string
---@return string
function M.rel(path, root)
    root = root or M.root()
    path = vim.fs.normalize(vim.fn.fnamemodify(path, ':p'))
    local prefix = vim.fs.normalize(root) .. '/'
    if path:sub(1, #prefix) == prefix then
        return path:sub(#prefix + 1)
    end
    return vim.fn.fnamemodify(path, ':~:.')
end

---True for buffers that hold a real file (not chats, terminals, pickers).
---@param bufnr integer
---@return boolean
function M.is_file_buf(bufnr)
    return vim.api.nvim_buf_is_valid(bufnr) and vim.bo[bufnr].buftype == '' and vim.api.nvim_buf_get_name(bufnr) ~= ''
end

-- Node types that name a thing worth talking about: functions, methods, classes, types.
local NAMED =
    { 'function', 'method', 'class', 'interface', 'type_alias', 'struct', 'impl', 'enum', 'module', 'declarator' }

local function is_named_def(node)
    local t = node:type()
    for _, pat in ipairs(NAMED) do
        if t:find(pat, 1, true) then
            local name = node:field('name')[1]
            if name and pat == 'declarator' then
                -- `const foo = () => {}` counts; `const stats = {...}` does not
                local value = node:field('value')[1]
                local vt = value and value:type() or ''
                if not (vt:find('function', 1, true) or vt:find('lambda', 1, true) or vt:find('class', 1, true)) then
                    name = nil
                end
            end
            if name then
                return name
            end
        end
    end
end

local function root_node(bufnr)
    local ok, parser = pcall(vim.treesitter.get_parser, bufnr)
    if not ok or not parser then
        return nil
    end
    local trees = parser:parse()
    return trees and trees[1] and trees[1]:root()
end

---The named definition that best covers rows [r1, r2] (0-based): a definition inside the
---range (for `vaf`-style selections) or the one enclosing it.
---@param bufnr integer
---@param r1 integer
---@param r2? integer
---@return { name: string, row: integer, col: integer, srow: integer, erow: integer }|nil
function M.symbol(bufnr, r1, r2)
    r2 = r2 or r1
    local tree = root_node(bufnr)
    if not tree then
        return nil
    end
    local last = vim.api.nvim_buf_get_lines(bufnr, r2, r2 + 1, false)[1] or ''
    local node = tree:named_descendant_for_range(r1, 0, r2, #last)
    if not node then
        return nil
    end

    local function pack(def, name)
        local nr, nc = name:start()
        local sr, _, er = def:range()
        return { name = vim.treesitter.get_node_text(name, bufnr), row = nr, col = nc, srow = sr, erow = er }
    end

    -- A definition that starts inside the range (breadth-first, shallow)
    local queue, depth = { node }, 0
    while #queue > 0 and depth < 3 do
        local nextq = {}
        for _, n in ipairs(queue) do
            local name = is_named_def(n)
            local sr = n:range()
            if name and sr >= r1 and sr <= r2 then
                return pack(n, name)
            end
            for child in n:iter_children() do
                if child:named() then
                    table.insert(nextq, child)
                end
            end
        end
        queue, depth = nextq, depth + 1
    end

    -- Otherwise the definition that encloses it
    local n = node
    while n do
        local name = is_named_def(n)
        if name then
            return pack(n, name)
        end
        n = n:parent()
    end
end

---Rows of the definition around the cursor, for normal-mode asks without a selection.
---@param bufnr integer
---@param row integer 0-based
---@return integer|nil srow, integer|nil erow
function M.enclosing_range(bufnr, row)
    local sym = M.symbol(bufnr, row, row)
    if sym and sym.srow <= row and sym.erow >= row then
        return sym.srow, sym.erow
    end
end

---Where to put a float next to rows l1..l2 (1-based) of a window: under the block, above it,
---over the top of the window when neither side has room, or under the cursor when the block
---is off screen.
---@param win integer
---@param l1 integer
---@param l2 integer
---@return table cfg position fields for nvim_open_win, integer max_h rows available
function M.anchor(win, l1, l2)
    local wtop = vim.fn.win_screenpos(win)[1]
    local wh = vim.api.nvim_win_get_height(win)
    local endpos = vim.fn.screenpos(win, l2, 1)
    local startpos = vim.fn.screenpos(win, l1, 1)
    local textoff = vim.fn.getwininfo(win)[1].textoff
    local cfg = { relative = 'win', win = win }
    local max_h
    local below = endpos.row > 0 and (wh - (endpos.row - wtop) - 3) or 0
    local above = startpos.row > 0 and (startpos.row - wtop - 2) or 0
    if below >= 8 or below >= above then
        cfg.bufpos, cfg.row, cfg.col = { l2 - 1, 0 }, 1, 0
        max_h = math.max(3, below)
    else
        cfg.bufpos, cfg.anchor, cfg.row, cfg.col = { l1 - 1, 0 }, 'SW', 0, 0
        max_h = math.max(3, above)
    end
    if math.max(below, above) < 8 and wh >= 12 then
        -- Not enough room beside the block: float over the top of the window instead
        cfg.bufpos, cfg.anchor = nil, nil
        cfg.row, cfg.col = 0, textoff
        max_h = wh - 4
    elseif endpos.row == 0 and startpos.row == 0 then
        -- Block scrolled out of view: put it under the cursor instead
        cfg.bufpos, cfg.anchor = nil, nil
        cfg.relative, cfg.win, cfg.row, cfg.col = 'cursor', nil, 1, 0
        max_h = math.floor(wh / 2)
    end
    return cfg, max_h
end

---Trimmed line text, for short labels.
---@param bufnr integer
---@param row integer 0-based
---@param max? integer
---@return string
function M.line_text(bufnr, row, max)
    local text = vim.trim(vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or '')
    max = max or 80
    if #text > max then
        text = text:sub(1, max - 1) .. '…'
    end
    return text
end

return M
