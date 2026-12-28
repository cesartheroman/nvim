-- Agent refs: file:line citations parsed from answers. They become gutter marks with short
-- virtual-text notes, a quickfix list, and stops for ]r / [r.
local util = require('codereader.util')

local M = {}

local ns = vim.api.nvim_create_namespace('codereader_refs')
local ns_asked = vim.api.nvim_create_namespace('codereader_asked')
local ns_flash = vim.api.nvim_create_namespace('codereader_flash')

---@class CodeReader.Ref
---@field path string absolute
---@field rel string
---@field lnum integer
---@field note string

M.state = {
    refs = {}, ---@type CodeReader.Ref[]
    idx = 0,
    show = true,
    qf_id = nil, ---@type integer|nil
    win = nil, ---@type integer|nil window to jump in
    asked = nil, ---@type { bufnr: integer, l1: integer, l2: integer }|nil
}

local resolve_cache = {}

---Turn a cited path into an absolute path that exists, or nil.
---@param cited string
---@param root string
---@return string|nil
function M.resolve(cited, root)
    local key = root .. '\0' .. cited
    if resolve_cache[key] ~= nil then
        return resolve_cache[key] or nil
    end
    local found
    local candidates = { vim.fn.expand(cited), root .. '/' .. cited, vim.uv.cwd() .. '/' .. cited }
    for _, c in ipairs(candidates) do
        if c:sub(1, 1) == '/' and vim.uv.fs_stat(c) and vim.fn.isdirectory(c) == 0 then
            found = vim.fs.normalize(c)
            break
        end
    end
    if not found then
        -- Agents sometimes cite a path relative to a subfolder: match on the tail
        local tail = cited:gsub('^%./', '')
        local hits = vim.fs.find(vim.fn.fnamemodify(tail, ':t'), { path = root, type = 'file', limit = 20 })
        table.sort(hits, function(a, b)
            return #a < #b
        end)
        for _, h in ipairs(hits) do
            if not h:find('/node_modules/', 1, true) and h:sub(-#tail - 1) == '/' .. tail then
                found = vim.fs.normalize(h)
                break
            end
        end
    end
    resolve_cache[key] = found or false
    return found
end

local PATTERNS = {
    '()([%w_%.%-/~]+%.%w+)#L(%d+)()', -- src/a.ts#L12
    '()([%w_%.%-/~]+%.%w+):(%d+)()', -- src/a.ts:12 (and :12-30, the range end is ignored)
}

---All citations in one line of text, with their byte spans.
---@param line string
---@return { s: integer, e: integer, cited: string, lnum: integer }[]
local function scan(line)
    local out = {}
    for _, pat in ipairs(PATTERNS) do
        local init = 1
        while true do
            local s, cited, lnum, e = line:match(pat, init)
            if not s then
                break
            end
            local dup = false
            for _, o in ipairs(out) do
                if s >= o.s and s < o.e then
                    dup = true
                end
            end
            if not dup then
                table.insert(out, { s = s, e = e, cited = cited, lnum = tonumber(lnum) })
            end
            init = e
        end
    end
    table.sort(out, function(a, b)
        return a.s < b.s
    end)
    return out
end

-- Punctuation left at the edges once the citation is cut out (multi-byte ones as whole strings)
local EDGE = { ' ', ':', ',', ';', '-', '(', ')', '.', '–', '—', '→', '•' }

local function trim_edges(text)
    local changed = true
    while changed and text ~= '' do
        changed = false
        for _, tok in ipairs(EDGE) do
            if text:sub(1, #tok) == tok then
                text, changed = text:sub(#tok + 1), true
            end
            if text:sub(-#tok) == tok and tok ~= '.' and tok ~= ')' then
                text, changed = text:sub(1, -#tok - 1), true
            end
        end
    end
    return text
end

local function note_for(line, hits)
    local text = line
    for i = #hits, 1, -1 do
        local tail = text:sub(hits[i].e):gsub('^%-%d+', '') -- the end of a path:12-30 range
        text = text:sub(1, hits[i].s - 1) .. tail
    end
    text = text
        :gsub('%[([^%]]*)%]%([^%)]*%)', '%1') -- [label](target) → label
        :gsub('[`*_%[%]]', '')
        :gsub('%(%s*%)', '')
        :gsub('^%s*%d+%.%s+', '')
        :gsub('%s+', ' ')
    -- "used only at `a.ts:18`, where …" leaves "used only at , where …": drop the orphaned word
    for _, w in ipairs({ 'at', 'in', 'on', 'see', 'by', 'from', 'via' }) do
        text = text:gsub('%f[%a]' .. w .. '%s*([,;%.%)])', '%1'):gsub('%f[%a]' .. w .. '%s*$', '')
    end
    text = text:gsub('%s+([,;%.%)])', '%1')
    text = trim_edges(vim.trim(text))
    if text:sub(-1) == ')' and not text:find('(', 1, true) then
        text = text:sub(1, -2)
    end
    if #text > 64 then
        text = text:sub(1, 63) .. '…'
    end
    return text
end

-- Where a clause ends: sentence punctuation followed by a space, or a spaced dash
local BREAKS = { '%. ', '; ', ': ', ' — ', ' – ', ' %- ', ', so ', ', and ', ', but ', ', which ' }

local LEAD = { 'and ', 'but ', 'so ', 'which ', 'then ' }
local TRAIL = { ' at', ' in', ' see', ' by', ' from', ' on', ' via', ' and' }

---The clause around citation i of a line, as its note. A line that cites several places
---(a.ts:4 does X. b.ts:15 does Y) gives each citation its own clause.
---@param line string
---@param hits table
---@param i integer
---@return string
local clause_note
clause_note = function(line, hits, i)
    local hit = hits[i]
    local left = hits[i - 1] and hits[i - 1].e or 1
    local right = hits[i + 1] and hits[i + 1].s or #line + 1
    for _, pat in ipairs(BREAKS) do
        local init = left
        while true do
            local s, e = line:find(pat, init)
            if not s or s >= hit.s then
                break
            end
            left = math.max(left, e + 1)
            init = e + 1
        end
        local s = line:find(pat, hit.e)
        if s and s < right then
            right = s
        end
    end
    -- Between two citations, ' and ' starts the next one's clause
    if hits[i + 1] and right == hits[i + 1].s then
        local s = line:find(' and ', hit.e, true)
        if s and s < right then
            right = s
        end
    end
    local split_by_and = false
    if hits[i - 1] and left == hits[i - 1].e then
        local init = left
        while true do
            local s, e = line:find(' and ', init, true)
            if not s or s >= hit.s then
                break
            end
            left, init, split_by_and = e + 1, e + 1, true
        end
    end
    local seg_hits = { { s = hit.s - left + 1, e = hit.e - left + 1 } }
    local note = note_for(line:sub(left, right - 1), seg_hits)
    if #note < 8 then
        if split_by_and then
            -- "the tests at a.ts:29 and a.ts:33": the second shares the first one's clause
            return clause_note(line, hits, i - 1)
        end
        note = note_for(line, hits) -- too little around it: fall back to the whole line
    end
    for _, w in ipairs(LEAD) do
        if note:sub(1, #w):lower() == w then
            note = note:sub(#w + 1)
        end
    end
    note = trim_edges(note:gsub('%s*%.$', ''))
    for _, w in ipairs(TRAIL) do
        if note:sub(-#w) == w then
            note = note:sub(1, -#w - 1)
        end
    end
    return trim_edges(vim.trim(note))
end

---Parse every citation out of an answer, de-duplicated by file:line.
---@param text string
---@param root string
---@return CodeReader.Ref[]
function M.parse(text, root)
    local refs, seen = {}, {}
    local in_code = false
    for line in (text .. '\n'):gmatch('(.-)\n') do
        if line:match('^%s*```') then
            in_code = not in_code
        elseif not in_code then
            local hits = scan(line)
            for i, hit in ipairs(hits) do
                local path = M.resolve(hit.cited, root)
                local key = path and (path .. ':' .. hit.lnum)
                if path and not seen[key] then
                    seen[key] = true
                    local note = clause_note(line, hits, i)
                    table.insert(refs, { path = path, rel = util.rel(path, root), lnum = hit.lnum, note = note })
                end
            end
        end
    end
    return refs
end

---Draw ref marks into one buffer.
---@param bufnr integer
function M.apply(bufnr)
    if not vim.api.nvim_buf_is_valid(bufnr) then
        return
    end
    vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
    if not M.state.show then
        return
    end
    local name = vim.fs.normalize(vim.api.nvim_buf_get_name(bufnr))
    local count = vim.api.nvim_buf_line_count(bufnr)
    local done = {}
    for _, ref in ipairs(M.state.refs) do
        if ref.path == name and ref.lnum <= count and not done[ref.lnum] then
            done[ref.lnum] = true
            local opts = { sign_text = '◆', sign_hl_group = 'CodeReaderRefSign', priority = 20 }
            if ref.note ~= '' then
                opts.virt_text = { { '◆ ' .. ref.note, 'CodeReaderRefText' } }
                opts.virt_text_pos = 'eol'
            end
            vim.api.nvim_buf_set_extmark(bufnr, ns, ref.lnum - 1, 0, opts)
        end
    end
end

local function apply_all()
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_loaded(buf) and util.is_file_buf(buf) then
            M.apply(buf)
        end
    end
end

---Replace the current refs (marks, quickfix list, ]r position).
---@param refs CodeReader.Ref[]
function M.set(refs)
    M.state.refs = refs
    M.state.idx = 0
    apply_all()
    local items = vim.tbl_map(function(r)
        return { filename = r.path, lnum = r.lnum, col = 1, text = r.note }
    end, refs)
    local title = ('Agent refs (%d)'):format(#refs)
    local existing = M.state.qf_id and vim.fn.getqflist({ id = M.state.qf_id }).id or 0
    if existing ~= 0 then
        vim.fn.setqflist({}, 'r', { id = existing, title = title, items = items })
    else
        vim.fn.setqflist({}, ' ', { title = title, items = items })
        M.state.qf_id = vim.fn.getqflist({ id = 0 }).id
    end
end

local function draw_asked()
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_loaded(buf) then
            vim.api.nvim_buf_clear_namespace(buf, ns_asked, 0, -1)
        end
    end
    local a = M.state.asked
    if not (a and vim.api.nvim_buf_is_loaded(a.bufnr)) then
        return
    end
    -- Hidden: plain marks with no sign still track the block through edits
    local last = vim.api.nvim_buf_line_count(a.bufnr)
    for l = math.max(1, a.l1), math.min(a.l2, last) do
        vim.api.nvim_buf_set_extmark(
            a.bufnr,
            ns_asked,
            l - 1,
            0,
            M.state.show and { sign_text = '▎', sign_hl_group = 'CodeReaderAsked', priority = 5 } or {}
        )
    end
end

---Where the asked bar sits now: its extmarks follow edits, the stored lines don't.
local function sync_asked()
    local a = M.state.asked
    if not (a and vim.api.nvim_buf_is_loaded(a.bufnr)) then
        return
    end
    local marks = vim.api.nvim_buf_get_extmarks(a.bufnr, ns_asked, 0, -1, {})
    if #marks > 0 then
        a.l1, a.l2 = marks[1][2] + 1, marks[#marks][2] + 1
    end
end

---Mark the block that was asked about with a bar in the sign column.
---@param bufnr integer
---@param l1 integer
---@param l2 integer
function M.mark_asked(bufnr, l1, l2)
    M.state.asked = { bufnr = bufnr, l1 = l1, l2 = l2 }
    draw_asked()
end

---A normal window to open refs in (never a float or a chat buffer).
---@return integer
function M.target_win()
    local function ok(win)
        if not win or not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_config(win).relative ~= '' then
            return false
        end
        return vim.bo[vim.api.nvim_win_get_buf(win)].buftype == ''
    end
    if ok(vim.api.nvim_get_current_win()) then
        return vim.api.nvim_get_current_win()
    end
    if ok(M.state.win) then
        return M.state.win
    end
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if ok(win) then
            return win
        end
    end
    return vim.api.nvim_get_current_win()
end

---Open a ref in the target window and flash its line.
---@param ref CodeReader.Ref
---@param label? string
function M.jump(ref, label)
    pcall(require('codereader.answer').close_float)
    local win = M.target_win()
    vim.api.nvim_set_current_win(win)
    if vim.fs.normalize(vim.api.nvim_buf_get_name(0)) ~= ref.path then
        vim.cmd.edit(vim.fn.fnameescape(ref.path))
    end
    local last = vim.api.nvim_buf_line_count(0)
    vim.api.nvim_win_set_cursor(win, { math.min(ref.lnum, last), 0 })
    vim.cmd('normal! ^zz')
    local buf = vim.api.nvim_get_current_buf()
    local mark = vim.api.nvim_buf_set_extmark(
        buf,
        ns_flash,
        math.min(ref.lnum, last) - 1,
        0,
        { line_hl_group = 'CodeReaderFlash', priority = 200 }
    )
    vim.defer_fn(function()
        pcall(vim.api.nvim_buf_del_extmark, buf, ns_flash, mark)
    end, 600)
    if label then
        vim.api.nvim_echo({ { label, 'Comment' } }, false, {})
    end
end

---Step to the next (dir = 1) or previous (dir = -1) ref.
---@param dir integer
function M.step(dir)
    local refs = M.state.refs
    if #refs == 0 then
        return vim.notify('No agent refs yet: ask about some code first', vim.log.levels.INFO)
    end
    M.state.idx = ((M.state.idx - 1 + dir) % #refs) + 1
    local ref = refs[M.state.idx]
    if M.state.qf_id then
        pcall(vim.fn.setqflist, {}, 'a', { id = M.state.qf_id, idx = M.state.idx })
    end
    M.jump(ref, ('Agent ref %d of %d%s'):format(M.state.idx, #refs, ref.note ~= '' and (': ' .. ref.note) or ''))
end

---Jump to the citation under the cursor in any buffer (answer float, chat). Returns false if none.
---@return boolean
function M.jump_under_cursor()
    local line = vim.api.nvim_get_current_line()
    local col = vim.api.nvim_win_get_cursor(0)[2] + 1
    local hits = scan(line)
    if #hits == 0 then
        return false
    end
    local best = hits[1]
    for _, h in ipairs(hits) do
        if col >= h.s and col < h.e then
            best = h
            break
        end
        if math.abs(h.s - col) < math.abs(best.s - col) then
            best = h
        end
    end
    local root = M.state.root or util.root()
    local path = M.resolve(best.cited, root)
    if not path then
        vim.notify('Could not find ' .. best.cited, vim.log.levels.WARN)
        return true
    end
    for i, r in ipairs(M.state.refs) do
        if r.path == path and r.lnum == best.lnum then
            M.state.idx = i
        end
    end
    M.jump({ path = path, rel = util.rel(path, root), lnum = best.lnum, note = '' })
    return true
end

function M.open_qf()
    if #M.state.refs == 0 then
        return vim.notify('No agent refs yet', vim.log.levels.INFO)
    end
    local nr = vim.fn.getqflist({ id = M.state.qf_id, nr = 0 }).nr
    local cur = vim.fn.getqflist({ nr = 0 }).nr
    if nr and nr > 0 and nr ~= cur then
        vim.cmd(('silent %s %d'):format(nr > cur and 'cnewer' or 'colder', math.abs(nr - cur)))
    end
    vim.cmd('botright copen')
end

function M.toggle()
    sync_asked()
    M.state.show = not M.state.show
    apply_all()
    draw_asked()
    vim.notify('Agent ref annotations ' .. (M.state.show and 'on' or 'off'))
end

function M.setup()
    vim.api.nvim_create_autocmd('BufWinEnter', {
        group = vim.api.nvim_create_augroup('CodeReaderRefs', { clear = true }),
        callback = function(ev)
            if #M.state.refs > 0 and util.is_file_buf(ev.buf) then
                M.apply(ev.buf)
            end
        end,
    })
end

return M
