-- Builds the context that goes along with a question: the selected code, the jump trail,
-- LSP callers and callees, and any extra blocks collected with <leader>ac.
local trail = require('codereader.trail')
local util = require('codereader.util')

local M = {}

---@class CodeReader.Block
---@field bufnr integer
---@field path string
---@field rel string
---@field ft string
---@field l1 integer 1-based, inclusive
---@field l2 integer
---@field lines string[]

---@class CodeReader.Ctx
---@field root string
---@field win integer
---@field block CodeReader.Block
---@field symbol? { name: string, row: integer, col: integer }
---@field trail CodeReader.TrailStop[]
---@field callers? { rel: string, lnum: integer, text: string }[] nil while loading
---@field callees? { name: string, rel: string, lnum: integer }[] nil while loading
---@field extra CodeReader.Block[]
---@field dropped table<string, boolean>
---@field tour? string set by a guided tour: where this question sits in the tour

---Blocks queued with <leader>ac for the next question.
---@type CodeReader.Block[]
M.pending = {}

---@param bufnr integer
---@param l1 integer
---@param l2 integer
---@return CodeReader.Block
function M.block(bufnr, l1, l2)
    local path = vim.api.nvim_buf_get_name(bufnr)
    return {
        bufnr = bufnr,
        path = path,
        rel = util.rel(path),
        ft = vim.bo[bufnr].filetype,
        l1 = l1,
        l2 = l2,
        lines = vim.api.nvim_buf_get_lines(bufnr, l1 - 1, l2, false),
    }
end

local file_cache = {}
local function file_line(path, lnum)
    local bufnr = vim.fn.bufnr(path)
    if bufnr > 0 and vim.api.nvim_buf_is_loaded(bufnr) then
        return util.line_text(bufnr, lnum - 1)
    end
    if not file_cache[path] then
        local ok, lines = pcall(vim.fn.readfile, path)
        file_cache[path] = ok and lines or {}
    end
    return vim.trim(file_cache[path][lnum] or '')
end

local function in_repo(root, path)
    return path:sub(1, #root + 1) == root .. '/' and not path:find('/node_modules/', 1, true)
end

local function position(bufnr, client, row, col)
    local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ''
    local ok, idx = pcall(vim.str_utfindex, line, client.offset_encoding or 'utf-16', col, false)
    return { line = row, character = ok and idx or col }
end

---Ask the LSP for callers (references) and callees (outgoing calls) of the symbol.
---@param ctx CodeReader.Ctx
---@param on_update fun()
local function fetch_lsp(ctx, on_update)
    local bufnr, sym = ctx.block.bufnr, ctx.symbol
    local uri = vim.uri_from_bufnr(bufnr)
    local root = vim.fs.normalize(ctx.root)

    local refs_client = sym and vim.lsp.get_clients({ bufnr = bufnr, method = 'textDocument/references' })[1]
    if not refs_client then
        ctx.callers = {}
    else
        local params = {
            textDocument = { uri = uri },
            position = position(bufnr, refs_client, sym.row, sym.col),
            context = { includeDeclaration = false },
        }
        refs_client:request('textDocument/references', params, function(err, result)
            local out = {}
            for _, loc in ipairs((not err and result) or {}) do
                local path = vim.fs.normalize(vim.uri_to_fname(loc.uri or loc.targetUri))
                local range = loc.range or loc.targetSelectionRange
                local lnum = range.start.line + 1
                local inside = path == vim.fs.normalize(ctx.block.path)
                    and lnum >= ctx.block.l1
                    and lnum <= ctx.block.l2
                local text = (not inside and in_repo(root, path)) and file_line(path, lnum) or ''
                local is_import = text:match('^import%s')
                    or text:match('^export%s*{')
                    or text:match('^from%s')
                    or text:find('require%(')
                if text ~= '' and not is_import and #out < 10 then
                    table.insert(out, { rel = util.rel(path, root), lnum = lnum, text = text })
                end
            end
            ctx.callers = out
            vim.schedule(on_update)
        end, bufnr)
    end

    local ch_client = sym and vim.lsp.get_clients({ bufnr = bufnr, method = 'textDocument/prepareCallHierarchy' })[1]
    if not ch_client then
        ctx.callees = {}
        return vim.schedule(on_update)
    end
    local prep = { textDocument = { uri = uri }, position = position(bufnr, ch_client, sym.row, sym.col) }
    ch_client:request('textDocument/prepareCallHierarchy', prep, function(err, items)
        if err or not items or not items[1] then
            ctx.callees = {}
            return vim.schedule(on_update)
        end
        ch_client:request('callHierarchy/outgoingCalls', { item = items[1] }, function(err2, calls)
            local out, seen = {}, {}
            for _, call in ipairs((not err2 and calls) or {}) do
                local to = call.to
                local path = vim.fs.normalize(vim.uri_to_fname(to.uri))
                if in_repo(root, path) and not seen[to.name] and #out < 8 then
                    seen[to.name] = true
                    table.insert(
                        out,
                        { name = to.name, rel = util.rel(path, root), lnum = to.selectionRange.start.line + 1 }
                    )
                end
            end
            ctx.callees = out
            vim.schedule(on_update)
        end, bufnr)
    end, bufnr)
end

---Collect context for rows l1..l2 (1-based) of bufnr. LSP results arrive later through on_update.
---@param bufnr integer
---@param win integer
---@param l1 integer
---@param l2 integer
---@param on_update? fun(ctx: CodeReader.Ctx)
---@return CodeReader.Ctx
function M.collect(bufnr, win, l1, l2, on_update)
    file_cache = {} -- files may have changed since the last ask
    ---@type CodeReader.Ctx
    local ctx = {
        root = util.root(bufnr),
        win = win,
        block = M.block(bufnr, l1, l2),
        symbol = util.symbol(bufnr, l1 - 1, l2 - 1),
        trail = trail.get(win),
        extra = M.pending,
        dropped = {},
    }
    M.pending = {}
    fetch_lsp(ctx, function()
        if on_update then
            on_update(ctx)
        end
    end)
    return ctx
end

---The chips shown in the prompt float, in order. `key` names what <C-x> drops.
---@param ctx CodeReader.Ctx
---@return { text: string, hl: string, key?: string }[]
function M.chips(ctx)
    local b = ctx.block
    local chips = {}
    local sel = vim.fn.fnamemodify(b.rel, ':t') .. ':' .. b.l1 .. '-' .. b.l2
    if ctx.symbol then
        sel = sel .. ' · ' .. ctx.symbol.name .. '()'
    end
    table.insert(chips, { text = sel, hl = 'CodeReaderChip' })

    if #ctx.trail > 0 and not ctx.dropped.trail then
        local last = ctx.trail[#ctx.trail]
        local more = #ctx.trail > 1 and (' +' .. (#ctx.trail - 1)) or ''
        table.insert(
            chips,
            { text = 'trail: ' .. trail.label(last) .. more .. ' → here', hl = 'CodeReaderChipTrail', key = 'trail' }
        )
    end
    if not ctx.dropped.callers then
        if ctx.callers == nil then
            table.insert(chips, { text = 'callers…', hl = 'CodeReaderChipDim', key = 'callers' })
        elseif #ctx.callers > 0 then
            local n = #ctx.callers
            table.insert(
                chips,
                {
                    text = ('+%d caller%s (LSP)'):format(n, n == 1 and '' or 's'),
                    hl = 'CodeReaderChipCallers',
                    key = 'callers',
                }
            )
        end
    end
    if not ctx.dropped.callees and ctx.callees and #ctx.callees > 0 then
        local names = vim.tbl_map(function(c)
            return c.name
        end, vim.list_slice(ctx.callees, 1, 3))
        local more = #ctx.callees > 3 and (' +' .. (#ctx.callees - 3)) or ''
        table.insert(
            chips,
            { text = 'calls ' .. table.concat(names, ', ') .. more, hl = 'CodeReaderChipCalls', key = 'callees' }
        )
    end
    for i, blk in ipairs(ctx.extra) do
        table.insert(
            chips,
            {
                text = '+' .. vim.fn.fnamemodify(blk.rel, ':t') .. ':' .. blk.l1 .. '-' .. blk.l2,
                hl = 'CodeReaderChip',
                key = 'extra' .. i,
            }
        )
    end
    return chips
end

---Drop the last droppable chip. Returns false when only the selection is left.
---@param ctx CodeReader.Ctx
---@return boolean
function M.drop_last(ctx)
    local chips = M.chips(ctx)
    for i = #chips, 1, -1 do
        local key = chips[i].key
        if key then
            local n = key:match('^extra(%d+)$')
            if n then
                table.remove(ctx.extra, tonumber(n))
            else
                ctx.dropped[key] = true
            end
            return true
        end
    end
    return false
end

local function fence(blk)
    local out = { ('%s lines %d-%d'):format(blk.rel, blk.l1, blk.l2), '```' .. blk.ft }
    local width = #tostring(blk.l2)
    for i, line in ipairs(blk.lines) do
        table.insert(out, ('%' .. width .. 'd  %s'):format(blk.l1 + i - 1, line))
    end
    table.insert(out, '```')
    return table.concat(out, '\n')
end

---The two user messages: instructions + full context (hidden in the chat), and the
---short context summary + question (visible in the chat).
---@param ctx CodeReader.Ctx
---@param question string
---@param opts? { brief?: boolean }
---@return string hidden, string visible
function M.render(ctx, question, opts)
    opts = opts or {}
    local b = ctx.block
    local sym = ctx.symbol and (' (' .. ctx.symbol.name .. ')') or ''
    local h = {
        "I'm reading an unfamiliar codebase in Neovim and want to understand this code.",
        '',
        'Repo root: ' .. ctx.root,
        'Selected code' .. sym .. ':',
        fence(b),
    }
    local v = {
        '> Context (sent automatically)',
        ('> - %s:%d-%d%s'):format(b.rel, b.l1, b.l2, ctx.symbol and (' ' .. ctx.symbol.name .. '()') or ''),
    }

    if #ctx.trail > 0 and not ctx.dropped.trail then
        local stops = vim.tbl_map(function(s)
            return s.rel .. ':' .. s.lnum .. (s.symbol and (' (' .. s.symbol .. ')') or '')
        end, ctx.trail)
        table.insert(h, '')
        table.insert(
            h,
            'How I got here (jump trail, oldest first): '
                .. table.concat(stops, ' → ')
                .. ' → '
                .. b.rel
                .. ':'
                .. b.l1
        )
        table.insert(v, '> - trail: ' .. table.concat(vim.tbl_map(trail.label, ctx.trail), ' → ') .. ' → here')
    end
    if ctx.callers and #ctx.callers > 0 and not ctx.dropped.callers then
        table.insert(h, '')
        table.insert(h, 'Callers (LSP references):')
        local short = {}
        for _, c in ipairs(ctx.callers) do
            table.insert(h, ('- %s:%d  `%s`'):format(c.rel, c.lnum, c.text))
            table.insert(short, c.rel .. ':' .. c.lnum)
        end
        table.insert(v, '> - callers: ' .. table.concat(short, ', '))
    end
    if ctx.callees and #ctx.callees > 0 and not ctx.dropped.callees then
        table.insert(h, '')
        table.insert(h, 'Calls out to (LSP call hierarchy):')
        local short = {}
        for _, c in ipairs(ctx.callees) do
            table.insert(h, ('- %s  %s:%d'):format(c.name, c.rel, c.lnum))
            table.insert(short, c.name)
        end
        table.insert(v, '> - calls: ' .. table.concat(short, ', '))
    end
    if ctx.tour then
        table.insert(h, '')
        table.insert(h, ctx.tour)
        table.insert(v, '> - tour: ' .. ctx.tour:match('^[^\n]*'):gsub('^I am on a guided tour: ', ''))
    end
    for _, blk in ipairs(ctx.extra) do
        table.insert(h, '')
        table.insert(h, 'Another block I want you to consider:')
        table.insert(h, fence(blk))
        table.insert(v, ('> - also: %s:%d-%d'):format(blk.rel, blk.l1, blk.l2))
    end

    table.insert(h, '')
    table.insert(h, 'How to answer:')
    if opts.brief ~= false then
        table.insert(
            h,
            '- Your first reply shows in a small float beside the code: answer directly in 2-5 sentences (a short list is fine), then stop. Follow-ups after that can be as long as they need.'
        )
    end
    table.insert(
        h,
        '- Cite every piece of code you mention as path:line with paths relative to the repo root, like `src/app.ts:21`. I jump to these from the answer.'
    )
    table.insert(h, "- Read whatever files you need to check your answer. Don't edit anything.")

    table.insert(v, '')
    table.insert(v, question)
    return table.concat(h, '\n'), table.concat(v, '\n')
end

M.fence = fence

return M
