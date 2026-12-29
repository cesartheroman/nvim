-- Guided tours: ask how something works and Claude plans a walk through the code in the order
-- it runs. The entry file opens with a float at the first stop; ]g / [g move between stops,
-- go shows the outline, <leader>aa asks about the stop you're on (an answer can add a detour).
local answer = require('codereader.answer')
local context = require('codereader.context')
local util = require('codereader.util')

local M = {}

local ns = vim.api.nvim_create_namespace('codereader_tour')
local ns_outline = vim.api.nvim_create_namespace('codereader_tour_outline')
local group = vim.api.nvim_create_augroup('CodeReaderTour', { clear = true })

local SPIN = { '⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏' }
local FOOTER = ' ]g next · [g prev · <leader>aa ask here · <CR> chat · go outline · q end tour '
local FOOTER_SHORT = ' ]g/[g · <leader>aa ask · go outline · q end '
local OUTLINE_W = 40
local MAX_STOPS = 8

---@class CodeReader.TourStop
---@field rel string path relative to the repo root
---@field path string
---@field l1 integer first line to highlight, 1-based
---@field l2 integer
---@field symbol string
---@field body string
---@field din string what comes in
---@field dout string what goes out
---@field flow string a few words for the outline and the summary
---@field risk boolean worth a closer look
---@field detour boolean added by an answer, not part of the plan
---@field seen? boolean

---@class CodeReader.Tour
---@field title string
---@field question string
---@field root string
---@field stops CodeReader.TourStop[]
---@field idx integer current stop; #stops + 1 is the end-of-tour summary
---@field from string where the data comes from
---@field to string where it ends up
---@field summary string
---@field finding string
---@field win integer the window the tour runs in
---@field chat? CodeCompanion.Chat the planning chat (nil for a replayed tour)
---@field float? { win: integer, buf: integer }
---@field outline? { win: integer, buf: integer, rows: table<integer, integer> }
---@field show_outline boolean
---@field maps table<integer, table> buffer → mappings we replaced there
---@field hl_buf? integer
---@field moving? boolean

---@type CodeReader.Tour|nil
M.tour = nil
---@type CodeReader.Tour|nil the last tour that ended, for <leader>aG
M.last = nil
---@type { chat: CodeCompanion.Chat, win: integer, buf: integer, timer: uv.uv_timer_t }|nil
M.planning = nil

local function valid_win(w)
    return w and vim.api.nvim_win_is_valid(w)
end

local function truncate(s, max)
    if vim.fn.strdisplaywidth(s) <= max then
        return s
    end
    return vim.fn.strcharpart(s, 0, max - 1) .. '…'
end

local function str(v)
    return type(v) == 'string' and vim.trim(v) or (type(v) == 'number' and tostring(v) or '')
end

------------------------------------------------------------------------------------------------
-- The plan: what we ask for and how we read it back

---@param ctx? CodeReader.Ctx what you were looking at when you asked
---@param question string
---@param root string
---@return string hidden, string visible
local function plan_prompt(ctx, question, root)
    local h = {
        "I'm reading an unfamiliar codebase in Neovim. Plan a guided tour that answers my question by walking me through the code in the order it runs, following the data.",
        '',
        'Repo root: ' .. root,
        'My question: ' .. question,
    }
    local v = { '> Guided tour (context sent automatically)' }
    if ctx then
        local b = ctx.block
        local sym = ctx.symbol and (' (' .. ctx.symbol.name .. ')') or ''
        vim.list_extend(h, { '', 'I was looking at this when I asked' .. sym .. ':', context.fence(b) })
        table.insert(v, ('> - looking at: %s:%d-%d%s'):format(b.rel, b.l1, b.l2, sym))
        for _, blk in ipairs(ctx.extra) do
            vim.list_extend(h, { '', 'Another block I want you to consider:', context.fence(blk) })
            table.insert(v, ('> - also: %s:%d-%d'):format(blk.rel, blk.l1, blk.l2))
        end
    end
    vim.list_extend(h, {
        '',
        "Read whatever files you need, and don't edit anything. Then reply with only a JSON object in a ```json fence, no other text:",
        '',
        '```json',
        '{',
        '  "title": "short title, at most 6 words",',
        '  "from": "where the data comes from, e.g. SQS queue orders.created (empty if it starts in this code)",',
        '  "to": "where it ends up, e.g. SNS topic orders.paid (empty if it ends in this code)",',
        '  "stops": [',
        '    {',
        '      "file": "path relative to the repo root",',
        '      "start": 12,',
        '      "end": 30,',
        '      "symbol": "the function or part, like handle() or createConsumer() › handle()",',
        '      "body": "2-4 sentences: what happens here and why it matters for my question. Cite other code as path:line.",',
        '      "in": "the data that comes in, a few words",',
        '      "out": "the data that goes out, a few words",',
        '      "flow": "at most 6 words, for the outline",',
        '      "risk": false',
        '    }',
        '  ],',
        '  "summary": "1-2 sentences that tie the whole flow together",',
        '  "finding": "the one thing most worth a closer look (a bug, a trap), or empty"',
        '}',
        '```',
        '',
        'Rules:',
        '- Stop 1 is the entry point: where execution starts (a main, a route, a worker, a CLI command, a test). Then follow the data in order.',
        ('- 3 to %d stops. Pick the ones that matter for the question; skip trivial helpers.'):format(MAX_STOPS),
        '- start/end are the exact lines to highlight (at most about 25). Read each file to check them.',
        '- Set "risk" to true only where something looks like a bug or a trap.',
    })
    table.insert(v, '')
    table.insert(v, question)
    return table.concat(h, '\n'), table.concat(v, '\n')
end

---The last JSON object in a reply: a ```json fence, else the outermost braces.
---@param text string
---@return table|nil
function M.extract_json(text)
    local body
    for b in text:gmatch('```json%s*\n(.-)\n%s*```') do
        body = b
    end
    if not body then
        local s = text:find('{', 1, true)
        local e = text:reverse():find('}', 1, true)
        if s and e then
            body = text:sub(s, #text - e + 1)
        end
    end
    if not body then
        return nil
    end
    local ok, data = pcall(vim.json.decode, body, { luanil = { object = true, array = true } })
    return ok and type(data) == 'table' and data or nil
end

---The identifier a stop is about: the last `name(` in the symbol, else a bare identifier.
---@param symbol string
---@return string|nil
function M.sym_name(symbol)
    local last
    for name in (symbol or ''):gmatch('([%a_$][%w_$]*)%s*%(') do
        last = name
    end
    return last or (symbol or ''):match('^%s*([%a_$][%w_$.:]*)%s*$')
end

local DEF_PATTERNS = { 'function%s+NAME', 'def%s+NAME', 'func%s+NAME', 'fn%s+NAME', 'NAME%s*[=:]', '^%s*NAME%s*%(' }

---Agents sometimes cite lines a little off. If the symbol isn't at the start of the range,
---move the range to the nearest line that defines it, keeping its length. A definition a little
---above the range is left alone: the range is probably a part of that function.
---@param lines string[]
---@param l1 integer
---@param l2 integer
---@param name string|nil
---@return integer, integer
function M.snap(lines, l1, l2, name)
    if not name or name == '' then
        return l1, l2
    end
    for i = math.max(1, l1 - 3), math.min(#lines, l1 + 2) do
        if lines[i]:find(name, 1, true) then
            return l1, l2
        end
    end
    local esc = vim.pesc(name)
    local best
    for i, line in ipairs(lines) do
        for _, pat in ipairs(DEF_PATTERNS) do
            if line:find((pat:gsub('NAME', esc))) then
                if not best or math.abs(i - l1) < math.abs(best - l1) then
                    best = i
                end
                break
            end
        end
    end
    if not best or (best < l1 and l1 - best <= 40) then
        return l1, l2
    end
    return best, math.min(#lines, best + (l2 - l1))
end

---Turn a stop from the plan into a CodeReader.TourStop, or nil if its file isn't there.
---@param s table
---@param root string
---@return CodeReader.TourStop|nil
local function resolve_stop(s, root)
    local rel = str(s.file):gsub('^%./', '')
    if rel == '' then
        return nil
    end
    local path = rel:sub(1, 1) == '/' and rel or vim.fs.normalize(root .. '/' .. rel)
    local ok, lines = pcall(vim.fn.readfile, path)
    if not ok or #lines == 0 then
        return nil
    end
    local l1 = math.max(1, math.min(tonumber(s.start) or 1, #lines))
    local l2 = math.max(l1, math.min(tonumber(s['end']) or l1, #lines))
    local symbol = str(s.symbol)
    l1, l2 = M.snap(lines, l1, l2, M.sym_name(symbol))
    return {
        rel = util.rel(path, root),
        path = path,
        l1 = l1,
        l2 = l2,
        symbol = symbol ~= '' and symbol or vim.fn.fnamemodify(rel, ':t'),
        body = str(s.body),
        din = str(s['in']),
        dout = str(s.out),
        flow = str(s.flow),
        risk = s.risk == true,
        detour = s.detour == true,
    }
end

---@param data table the plan (from the agent, or a saved note)
---@param root string
---@param question string
---@return CodeReader.Tour|nil, integer dropped stops whose file wasn't found
local function build(data, root, question)
    local stops, dropped = {}, 0
    for _, s in ipairs(type(data.stops) == 'table' and data.stops or {}) do
        local stop = type(s) == 'table' and resolve_stop(s, root)
        if stop then
            table.insert(stops, stop)
        else
            dropped = dropped + 1
        end
    end
    if #stops == 0 then
        return nil, dropped
    end
    return {
        title = str(data.title) ~= '' and str(data.title) or question,
        question = str(data.question) ~= '' and str(data.question) or question,
        root = root,
        stops = stops,
        idx = 0,
        from = str(data.from),
        to = str(data.to),
        summary = str(data.summary),
        finding = str(data.finding),
        show_outline = true,
        maps = {},
    },
        dropped
end

---The tour as plain data, in the same shape the agent sends (for notes and replays).
---@param t CodeReader.Tour
---@return table
local function serialize(t)
    local stops = {}
    for _, s in ipairs(t.stops) do
        table.insert(stops, {
            file = s.rel,
            start = s.l1,
            ['end'] = s.l2,
            symbol = s.symbol,
            body = s.body,
            ['in'] = s.din,
            out = s.dout,
            flow = s.flow,
            risk = s.risk,
            detour = s.detour or nil,
        })
    end
    return {
        title = t.title,
        question = t.question,
        from = t.from,
        to = t.to,
        summary = t.summary,
        finding = t.finding,
        stops = stops,
    }
end

------------------------------------------------------------------------------------------------
-- Drawing: the highlighted lines, the stop float, the outline

local function clear_highlight()
    local t = M.tour
    if t and t.hl_buf and vim.api.nvim_buf_is_valid(t.hl_buf) then
        vim.api.nvim_buf_clear_namespace(t.hl_buf, ns, 0, -1)
    end
end

local function highlight(bufnr, s)
    clear_highlight()
    for l = s.l1, s.l2 do
        vim.api.nvim_buf_set_extmark(bufnr, ns, l - 1, 0, {
            sign_text = '▎',
            sign_hl_group = s.risk and 'CodeReaderTourRisk' or 'CodeReaderTourSign',
            line_hl_group = 'CodeReaderTourLine',
            priority = 6,
        })
    end
    M.tour.hl_buf = bufnr
end

function M.hide_float()
    local t = M.tour
    if t and t.float then
        if valid_win(t.float.win) then
            vim.api.nvim_win_close(t.float.win, true)
        end
        t.float = nil
    end
end

local function float_keys(buf)
    local function map(lhs, rhs, desc)
        vim.keymap.set('n', lhs, rhs, { buffer = buf, nowait = true, desc = desc })
    end
    map('q', M.stop, 'End the tour')
    map('<CR>', M.chat, 'Continue the tour in chat')
    map('go', M.toggle_outline, 'Toggle the tour outline')
    map(']g', function()
        M.step(1)
    end, 'Next tour stop')
    map('[g', function()
        M.step(-1)
    end, 'Previous tour stop')
    map('<Esc>', function()
        if M.tour and valid_win(M.tour.win) then
            vim.api.nvim_set_current_win(M.tour.win)
        end
    end, 'Back to the code')
end

---Open a markdown float in the tour window.
---@param lines string[]
---@param cfg table position fields, plus title and footer
---@param max_h integer
local function open_float(lines, cfg, max_h)
    local t = M.tour
    M.hide_float()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = 'wipe'
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].filetype = 'markdown'
    local h = 0
    for _, l in ipairs(lines) do
        h = h + math.max(1, math.ceil(vim.fn.strdisplaywidth(l) / cfg.width))
    end
    cfg = vim.tbl_extend('force', cfg, {
        height = math.max(1, math.min(h, max_h, 24)),
        style = 'minimal',
        border = 'rounded',
        title_pos = 'left',
        footer_pos = 'right',
        zindex = 50,
        focusable = true,
    })
    local win = vim.api.nvim_open_win(buf, false, cfg)
    vim.wo[win].wrap = true
    vim.wo[win].linebreak = true
    vim.wo[win].conceallevel = 2
    vim.wo[win].winhighlight = 'Normal:NormalFloat,FloatBorder:CodeReaderTourBorder,FloatTitle:CodeReaderTourTitle'
    float_keys(buf)
    t.float = { win = win, buf = buf }
end

local function float_width(win)
    local textoff = vim.fn.getwininfo(win)[1].textoff
    return math.max(40, math.min(100, vim.api.nvim_win_get_width(win) - textoff - 4))
end

---Show the float for the current stop (only while its file is in the tour window).
function M.show_float()
    local t = M.tour
    if not t or t.idx < 1 or t.idx > #t.stops or not valid_win(t.win) then
        return
    end
    local s = t.stops[t.idx]
    if vim.api.nvim_win_get_buf(t.win) ~= vim.fn.bufnr(s.path) then
        return M.hide_float()
    end
    local lines = {}
    vim.list_extend(lines, s.body ~= '' and vim.split(s.body, '\n') or { '_(no notes for this stop)_' })
    if s.din ~= '' or s.dout ~= '' then
        table.insert(lines, '')
        if s.din ~= '' then
            table.insert(lines, '**in**   ' .. s.din)
        end
        if s.dout ~= '' then
            table.insert(lines, '**out**  ' .. s.dout)
        end
    end
    local nxt = t.stops[t.idx + 1]
    table.insert(lines, '')
    table.insert(
        lines,
        nxt and ('next → `%s` %s:%d'):format(nxt.symbol, nxt.rel, nxt.l1)
            or 'next → end of tour: the whole flow on one screen'
    )
    local tags = (s.detour and ' · detour' or '') .. (s.risk and ' · ⚠ worth a look' or '')
    local cfg, max_h = util.anchor(t.win, s.l1, s.l2)
    cfg.width = float_width(t.win)
    cfg.title = (' Tour %d/%d · %s%s '):format(t.idx, #t.stops, s.symbol, tags)
    cfg.footer = vim.fn.strdisplaywidth(FOOTER) + 2 <= cfg.width and FOOTER or FOOTER_SHORT
    open_float(lines, cfg, max_h)
end

---The end-of-tour screen: every stop in order, with what happens to the data at each.
local function show_done()
    local t = M.tour
    local win = t.win
    local textoff = vim.fn.getwininfo(win)[1].textoff
    local width = math.max(50, math.min(120, vim.api.nvim_win_get_width(win) - textoff - 2))
    local sym_w, where_w = 0, 0
    local rows = {}
    for i, s in ipairs(t.stops) do
        local sym = (s.detour and '↳ ' or '') .. i .. '  ' .. s.symbol
        local where = ('%s:%d'):format(s.rel, s.l1)
        sym_w = math.max(sym_w, vim.fn.strdisplaywidth(sym))
        where_w = math.max(where_w, vim.fn.strdisplaywidth(where))
        table.insert(rows, { sym, where, (s.risk and '⚠ ' or '') .. s.flow })
    end
    sym_w, where_w = math.min(sym_w, 36), math.min(where_w, 44)
    local lines = {}
    if t.from ~= '' then
        table.insert(lines, '**from** ' .. t.from)
    end
    for _, r in ipairs(rows) do
        local sym = truncate(r[1], sym_w)
        local where = truncate(r[2], where_w)
        table.insert(
            lines,
            sym
                .. string.rep(' ', sym_w - vim.fn.strdisplaywidth(sym) + 2)
                .. where
                .. string.rep(' ', where_w - vim.fn.strdisplaywidth(where) + 2)
                .. r[3]
        )
    end
    if t.to ~= '' then
        table.insert(lines, '**to**   ' .. t.to)
    end
    if t.summary ~= '' then
        vim.list_extend(lines, { '', t.summary })
    end
    if t.finding ~= '' then
        vim.list_extend(lines, { '', '**Worth a look:** ' .. t.finding })
    end
    t.idx = #t.stops + 1
    clear_highlight()
    open_float(lines, {
        relative = 'win',
        win = win,
        row = 0,
        col = textoff,
        width = width,
        title = (' End of tour · %s · %d stops '):format(t.title, #t.stops),
        footer = ' [g revisit stops · <leader>an save as note · <CR> chat · q end tour ',
    }, vim.api.nvim_win_get_height(win) - 3)
    vim.wo[t.float.win].wrap = false -- keep the columns lined up
end

local function outline_valid()
    local t = M.tour
    return t and t.outline and valid_win(t.outline.win) and vim.api.nvim_win_get_buf(t.outline.win) == t.outline.buf
end

local function draw_outline()
    local t = M.tour
    if not outline_valid() then
        return
    end
    local o = t.outline
    local w = vim.api.nvim_win_get_width(o.win)
    local lines, marks, rows = {}, {}, {}
    local function add(text, hls, stop_idx)
        table.insert(lines, text)
        marks[#lines] = hls
        rows[#lines] = stop_idx
    end
    add(truncate('TOUR · ' .. t.title, w - 1), { { 0, 4, 'CodeReaderTourTitle' }, { 4, -1, 'Comment' } })
    add('', {})
    for i, s in ipairs(t.stops) do
        local cur = i == t.idx
        local mark = cur and '▸' or (s.seen and '✓' or ' ')
        local indent = s.detour and '  ↳ ' or ' '
        local head = mark .. indent .. i .. ' '
        local sym = truncate(s.symbol, w - vim.fn.strdisplaywidth(head) - (s.risk and 3 or 1))
        local text = head .. sym .. (s.risk and ' ⚠' or '')
        add(text, {
            { 0, #mark, cur and 'CodeReaderTourSign' or 'CodeReaderNoteText' },
            {
                #head,
                #head + #sym,
                cur and 'CodeReaderTourTitle' or (s.seen and 'Comment' or 'Function'),
            },
            s.risk and { #head + #sym, -1, 'CodeReaderTourRisk' } or nil,
        }, i)
        local pad = string.rep(' ', vim.fn.strdisplaywidth(head))
        add(pad .. truncate(vim.fn.fnamemodify(s.rel, ':t') .. ':' .. s.l1 .. '  ' .. s.flow, w - #pad - 1), {
            { 0, -1, 'Comment' },
        }, i)
    end
    add('', {})
    local done = t.idx > #t.stops
    add(
        (done and '▸' or ' ') .. ' End of tour',
        { { 0, -1, done and 'CodeReaderTourTitle' or 'Comment' } },
        #t.stops + 1
    )
    add('', {})
    add(' <CR> go to stop · q close', { { 0, -1, 'Comment' } })

    vim.bo[o.buf].modifiable = true
    vim.api.nvim_buf_set_lines(o.buf, 0, -1, false, lines)
    vim.bo[o.buf].modifiable = false
    vim.api.nvim_buf_clear_namespace(o.buf, ns_outline, 0, -1)
    for lnum, hls in pairs(marks) do
        for _, hl in ipairs(hls) do
            if hl then
                local e = hl[2] == -1 and #lines[lnum] or hl[2]
                vim.api.nvim_buf_set_extmark(o.buf, ns_outline, lnum - 1, hl[1], {
                    end_col = math.min(e, #lines[lnum]),
                    hl_group = hl[3],
                })
            end
        end
    end
    o.rows = rows
    for lnum, idx in pairs(rows) do
        if idx == t.idx and o.win ~= vim.api.nvim_get_current_win() then
            pcall(vim.api.nvim_win_set_cursor, o.win, { lnum, 0 })
            break
        end
    end
end

local function open_outline()
    local t = M.tour
    if outline_valid() then
        return draw_outline()
    end
    local back = vim.api.nvim_get_current_win()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = 'wipe'
    vim.bo[buf].filetype = 'codereader-tour'
    vim.cmd(('botright %dvsplit'):format(OUTLINE_W))
    local win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(win, buf)
    for opt, val in pairs({
        number = false,
        relativenumber = false,
        signcolumn = 'no',
        foldcolumn = '0',
        wrap = false,
        cursorline = true,
        winfixwidth = true,
        spell = false,
        list = false,
        statuscolumn = '',
    }) do
        vim.wo[win][opt] = val
    end
    t.outline = { win = win, buf = buf, rows = {} }
    local function map(lhs, rhs, desc)
        vim.keymap.set('n', lhs, rhs, { buffer = buf, nowait = true, desc = desc })
    end
    map('<CR>', function()
        local idx = M.tour and M.tour.outline.rows[vim.fn.line('.')]
        if idx then
            M.go(idx)
        end
    end, 'Go to this stop')
    map('q', M.toggle_outline, 'Close the outline')
    map('go', M.toggle_outline, 'Close the outline')
    if valid_win(back) then
        vim.api.nvim_set_current_win(back)
    end
    draw_outline()
end

local function close_outline()
    local t = M.tour
    if t and outline_valid() then
        local tabwins = vim.api.nvim_tabpage_list_wins(0)
        if #tabwins > 1 then
            vim.api.nvim_win_close(t.outline.win, true)
        end
    end
    if t then
        t.outline = nil
    end
end

function M.toggle_outline()
    local t = M.tour
    if not t then
        return vim.notify('No tour running. <leader>ag starts one.', vim.log.levels.INFO)
    end
    t.show_outline = not outline_valid()
    if t.show_outline then
        open_outline()
    else
        close_outline()
    end
end

------------------------------------------------------------------------------------------------
-- Moving around

---Buffer-local q (end tour) and <CR> (chat) in buffers the tour visits, put back afterwards.
local function map_buffer(bufnr)
    local t = M.tour
    if t.maps[bufnr] then
        return
    end
    local saved = {}
    vim.api.nvim_buf_call(bufnr, function()
        for _, lhs in ipairs({ 'q', '<CR>' }) do
            local m = vim.fn.maparg(lhs, 'n', false, true)
            saved[lhs] = m.buffer == 1 and m or false
        end
    end)
    t.maps[bufnr] = saved
    vim.keymap.set('n', 'q', M.stop, { buffer = bufnr, nowait = true, desc = 'End the tour' })
    vim.keymap.set('n', '<CR>', M.chat, { buffer = bufnr, desc = 'Continue the tour in chat' })
end

local function unmap_buffers(t)
    for bufnr, saved in pairs(t.maps) do
        if vim.api.nvim_buf_is_valid(bufnr) then
            for lhs, m in pairs(saved) do
                pcall(vim.keymap.del, 'n', lhs, { buffer = bufnr })
                if m then
                    vim.api.nvim_buf_call(bufnr, function()
                        pcall(vim.fn.mapset, 'n', false, m)
                    end)
                end
            end
        end
    end
    t.maps = {}
end

---A normal window for the tour: the one it started in, else the current one, else any file window.
local function tour_win()
    local t = M.tour
    if valid_win(t.win) and vim.api.nvim_win_get_config(t.win).relative == '' then
        return t.win
    end
    local function ok(w)
        return valid_win(w)
            and vim.api.nvim_win_get_config(w).relative == ''
            and not (t.outline and w == t.outline.win)
            and vim.bo[vim.api.nvim_win_get_buf(w)].buftype == ''
    end
    local cur = vim.api.nvim_get_current_win()
    if not ok(cur) then
        cur = nil
        for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
            if ok(w) then
                cur = w
                break
            end
        end
    end
    if not cur then
        vim.cmd('topleft vnew')
        cur = vim.api.nvim_get_current_win()
    end
    t.win = cur
    return cur
end

---Go to stop i (#stops + 1 shows the end-of-tour summary).
---@param i integer
function M.go(i)
    local t = M.tour
    if not t then
        return vim.notify('No tour running. <leader>ag starts one.', vim.log.levels.INFO)
    end
    local n = #t.stops
    if i < 1 then
        return vim.notify('This is the first stop', vim.log.levels.INFO)
    end
    local win = tour_win()
    vim.api.nvim_set_current_win(win)
    if i > n then
        show_done()
        draw_outline()
        return
    end
    local s = t.stops[i]
    t.moving = true
    local ok, err = pcall(function()
        if vim.api.nvim_win_get_buf(win) ~= vim.fn.bufnr(s.path) then
            vim.cmd.edit(vim.fn.fnameescape(s.path))
        else
            vim.cmd("normal! m'")
        end
    end)
    t.moving = false
    if not ok then
        return vim.notify('Could not open ' .. s.rel .. ': ' .. tostring(err), vim.log.levels.ERROR)
    end
    local bufnr = vim.api.nvim_get_current_buf()
    local last = vim.api.nvim_buf_line_count(bufnr)
    s.l1 = math.min(s.l1, last)
    s.l2 = math.max(s.l1, math.min(s.l2, last))
    t.idx, s.seen = i, true
    vim.api.nvim_win_set_cursor(win, { s.l1, 0 })
    vim.fn.winrestview({ topline = math.max(1, s.l1 - 3) })
    vim.cmd('normal! ^')
    highlight(bufnr, s)
    map_buffer(bufnr)
    if t.show_outline then
        open_outline()
    end
    M.show_float()
    draw_outline()
end

---@param dir integer 1 or -1
function M.step(dir)
    local t = M.tour
    if not t then
        local hint = M.last and ' (<leader>aG resumes the last one)' or ''
        return vim.notify('No tour running. <leader>ag starts one' .. hint .. '.', vim.log.levels.INFO)
    end
    if dir > 0 and t.idx > #t.stops then
        return vim.notify('End of the tour. [g goes back, q ends it.', vim.log.levels.INFO)
    end
    M.go(math.max(1, t.idx + dir))
end

---Back to the current stop, or bring back the last tour that ended.
function M.resume()
    if not M.tour then
        if not M.last then
            return vim.notify('No tour to resume. <leader>ag starts one.', vim.log.levels.INFO)
        end
        local t = M.last
        M.last = nil
        M.begin(t, math.max(1, t.idx))
        return
    end
    M.go(math.max(1, M.tour.idx))
end

---Reveal the planning chat, to keep talking about the tour.
function M.chat()
    local t = M.tour or M.last
    local chat = t and t.chat
    if not chat or not vim.api.nvim_buf_is_valid(chat.bufnr) then
        return vim.notify(
            'This tour has no chat (it was replayed from a note). Ask with <leader>aa.',
            vim.log.levels.INFO
        )
    end
    chat.hidden = false
    chat.ui:open()
end

---End the tour.
---@param quiet? boolean
function M.stop(quiet)
    local t = M.tour
    if not t then
        return
    end
    M.hide_float()
    clear_highlight()
    close_outline()
    unmap_buffers(t)
    vim.api.nvim_clear_autocmds({ group = group })
    t.float, t.outline, t.hl_buf = nil, nil, nil
    M.tour, M.last = nil, t
    if not quiet then
        vim.notify('Tour ended. <leader>aG brings it back.')
    end
end

---Start a tour that's ready (planned or replayed) at stop i.
---@param t CodeReader.Tour
---@param i? integer
function M.begin(t, i)
    if M.tour then
        M.stop(true)
    end
    t.maps, t.show_outline = {}, t.show_outline ~= false
    M.tour = t
    vim.api.nvim_create_autocmd('BufEnter', {
        group = group,
        callback = function()
            local cur = M.tour
            if not cur or cur.moving or vim.api.nvim_get_current_win() ~= cur.win then
                return
            end
            if cur.idx >= 1 and cur.idx <= #cur.stops then
                M.show_float() -- shows it on the stop's file, hides it anywhere else
            end
        end,
    })
    vim.api.nvim_create_autocmd('WinResized', {
        group = group,
        callback = function()
            if M.tour and M.tour.float then
                if M.tour.idx > #M.tour.stops then
                    show_done()
                else
                    M.show_float()
                end
            end
        end,
    })
    M.go(i or 1)
end

------------------------------------------------------------------------------------------------
-- Planning

local function stop_planning(cancel)
    local p = M.planning
    if not p then
        return
    end
    M.planning = nil
    if p.timer then
        p.timer:stop()
        p.timer:close()
    end
    if valid_win(p.win) then
        vim.api.nvim_win_close(p.win, true)
    end
    if cancel and p.chat then
        pcall(function()
            p.chat:stop()
        end)
    end
end

local function planning_float(win, question)
    local textoff = vim.fn.getwininfo(win)[1].textoff
    local width = math.max(40, math.min(80, vim.api.nvim_win_get_width(win) - textoff - 4))
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = 'wipe'
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { truncate(question, width - 2), '' })
    local fwin = vim.api.nvim_open_win(buf, false, {
        relative = 'win',
        win = win,
        row = 0,
        col = textoff,
        width = width,
        height = 2,
        style = 'minimal',
        border = 'rounded',
        title = ' Claude · planning a tour ',
        title_pos = 'left',
        footer = ' the first stop opens by itself · <leader>ag again cancels ',
        footer_pos = 'right',
        zindex = 50,
        focusable = false,
    })
    vim.wo[fwin].winhighlight = 'Normal:NormalFloat,FloatBorder:CodeReaderTourBorder,FloatTitle:CodeReaderTourTitle'
    vim.api.nvim_buf_set_extmark(
        buf,
        ns_outline,
        0,
        0,
        { end_col = #vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1], hl_group = 'Comment' }
    )
    return fwin, buf, width
end

---Show the agent's tool calls (Read …, Search …) in the planning float as it works.
local function refresh_planning()
    local p = M.planning
    if not p or not valid_win(p.win) then
        return
    end
    local lines = answer.latest_reply(p.chat.bufnr) or {}
    local tools = {}
    for _, l in ipairs(lines) do
        local kind, rest = l:match('^%*%*([%a ]+)%*%*(.*)$')
        if kind and answer.TOOL_KINDS[kind] then
            table.insert(tools, { kind, vim.trim((rest:gsub('\\(.)', '%1'):gsub('`', ''))) })
        end
    end
    local shown = vim.list_slice(tools, math.max(1, #tools - 5))
    local out = { vim.api.nvim_buf_get_lines(p.buf, 0, 1, false)[1] or '' }
    for _, tl in ipairs(shown) do
        table.insert(out, truncate(tl[1] .. ' ' .. tl[2], p.width - 1))
    end
    if #shown == 0 then
        table.insert(out, 'reading the code…')
    end
    vim.api.nvim_buf_set_lines(p.buf, 0, -1, false, out)
    vim.api.nvim_buf_clear_namespace(p.buf, ns_outline, 0, -1)
    vim.api.nvim_buf_set_extmark(p.buf, ns_outline, 0, 0, { end_col = #out[1], hl_group = 'Comment' })
    for i, tl in ipairs(shown) do
        vim.api.nvim_buf_set_extmark(p.buf, ns_outline, i, 0, { end_col = #tl[1], hl_group = 'Statement' })
    end
    vim.api.nvim_win_set_config(p.win, { height = #out })
end

---Ask Claude for a tour plan, then open the first stop.
---@param question string
---@param ctx? CodeReader.Ctx
---@param win integer
local function plan(question, ctx, win)
    local ok_cc, cc = pcall(require, 'codecompanion')
    if not ok_cc then
        return vim.notify('codecompanion.nvim is not available', vim.log.levels.ERROR)
    end
    local root = ctx and ctx.root or util.root()
    local hidden, visible = plan_prompt(ctx, question, root)
    if valid_win(win) then
        vim.api.nvim_set_current_win(win)
    end
    local chat = cc.chat({
        messages = {
            { role = 'user', content = hidden, opts = { visible = false }, _meta = { tag = 'codereader_tour' } },
            { role = 'user', content = visible, opts = { visible = true }, _meta = {} },
        },
        hidden = true,
        auto_submit = true,
        stop_context_insertion = true,
    })
    if not chat then
        return vim.notify(
            'Could not start a CodeCompanion chat (check :checkhealth codecompanion)',
            vim.log.levels.ERROR
        )
    end
    local fwin, fbuf, width = planning_float(win, question)
    M.planning = { chat = chat, win = fwin, buf = fbuf, width = width }

    local i = 0
    local timer = vim.uv.new_timer()
    M.planning.timer = timer
    timer:start(
        0,
        100,
        vim.schedule_wrap(function()
            local p = M.planning
            if not p or p.chat ~= chat or not valid_win(p.win) then
                return
            end
            i = i % #SPIN + 1
            vim.api.nvim_win_set_config(
                p.win,
                { title = (' Claude · %s planning a tour '):format(SPIN[i]), title_pos = 'left' }
            )
        end)
    )

    local pending = false
    vim.api.nvim_buf_attach(chat.bufnr, false, {
        on_lines = function()
            if not M.planning or M.planning.chat ~= chat then
                return true
            end
            if not pending then
                pending = true
                vim.defer_fn(function()
                    pending = false
                    refresh_planning()
                end, 80)
            end
        end,
    })

    chat:add_callback('on_completed', function(c, data)
        if not M.planning or M.planning.chat ~= c then
            return -- cancelled, or a follow-up in the chat later on
        end
        stop_planning(false)
        local function show_chat(msg)
            vim.notify(msg, vim.log.levels.WARN)
            c.hidden = false
            c.ui:open()
        end
        if data and data.status == 'error' then
            return show_chat('Planning the tour failed; the chat has the details.')
        end
        local parsed = M.extract_json(answer.all_llm_text(c))
        if not parsed then
            return show_chat("Couldn't read a tour plan from Claude's answer; it's in the chat.")
        end
        local t, dropped = build(parsed, root, question)
        if not t then
            return show_chat('The tour plan had no stops in files that exist; see the chat.')
        end
        t.chat, t.win = c, win
        M.begin(t, 1)
        if dropped > 0 then
            vim.notify(
                ('Skipped %d stop%s whose file was not found'):format(dropped, dropped == 1 and '' or 's'),
                vim.log.levels.WARN
            )
        end
    end)
end

---<leader>ag: ask what to trace, plan a tour, open stop 1.
function M.start()
    if M.planning then
        stop_planning(true)
        return vim.notify('Cancelled the tour that was being planned')
    end
    local bufnr, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
    local function go(question, ctx)
        question = vim.trim(question or '')
        if question == '' then
            return
        end
        plan(question, ctx, win)
    end
    if not util.is_file_buf(bufnr) then
        return vim.ui.input({ prompt = 'Guide me through: ' }, function(q)
            go(q, nil)
        end)
    end
    local _, _, l1, l2 = require('codereader').target()
    local prompt
    local ctx = context.collect(bufnr, win, l1, l2, function()
        if prompt then
            prompt.redraw()
        end
    end)
    prompt = require('codereader.prompt').open(ctx, function(q)
        go(q, ctx)
    end, {
        title = ' Guide me · Claude plans a tour from the entry point and opens the first stop ',
        footer = ' <CR> plan the tour · <C-x> drop last chip · q cancel ',
    })
end

------------------------------------------------------------------------------------------------
-- Asking at a stop, detours, notes

function M.active()
    return M.tour ~= nil
end

---Extra context for a question asked during a tour.
---@return string
function M.context_text()
    local t = M.tour
    local cur = t.stops[t.idx]
    local first = cur
            and ('I am on a guided tour: %s, stop %d of %d (%s, %s:%d-%d).'):format(
                t.title,
                t.idx,
                #t.stops,
                cur.symbol,
                cur.rel,
                cur.l1,
                cur.l2
            )
        or ('I am on a guided tour: %s, at the end.'):format(t.title)
    local lines = { first, 'The tour answers: "' .. t.question .. '"', 'Its stops:' }
    for i, s in ipairs(t.stops) do
        table.insert(
            lines,
            ('%d. %s %s:%d-%d%s'):format(i, s.symbol, s.rel, s.l1, s.l2, i == t.idx and '  ← I am here' or '')
        )
    end
    vim.list_extend(lines, {
        'If your answer points to code that the tour should visit next and is not one of these stops, end your answer with one line exactly like this:',
        '+ Detour: path/to/file.ts:40-52 nameOfFunction() — why it matters, in one sentence',
        'Only add a detour when it really helps follow the flow.',
    })
    return table.concat(lines, '\n')
end

---Read a `+ Detour:` line from an answer.
---@param text string
---@return { file: string, start: integer, end: integer, symbol: string, body: string }|nil
function M.parse_detour(text)
    for line in text:gmatch('[^\n]+') do
        local l = line:gsub('[*`_]', '')
        local spec, rest = l:match('^%s*%+?%s*[Dd]etour:%s*(%S+)%s*(.*)$')
        if spec then
            local file, a, b = spec:match('^(.-):(%d+)%-(%d+)$')
            if not file then
                file, a = spec:match('^(.-):(%d+)$')
                b = a
            end
            if file then
                local sym, why = rest:match('^(.-)%s+[—–-]+%s+(.*)$')
                sym, why = vim.trim(sym or rest), vim.trim(why or '')
                return { file = file, start = tonumber(a), ['end'] = tonumber(b), symbol = sym, body = why, flow = why }
            end
        end
    end
end

---After an answer at a stop: add the detour it suggests, right after the current stop.
---@param text string
function M.on_answer(text)
    local t = M.tour
    local d = t and M.parse_detour(text)
    if not d then
        return
    end
    d.detour = true
    if #d.flow > 40 then
        d.flow = truncate(d.flow, 40)
    end
    local stop = resolve_stop(d, t.root)
    if not stop then
        return
    end
    for _, s in ipairs(t.stops) do
        if s.path == stop.path and s.l1 == stop.l1 then
            return -- already on the tour
        end
    end
    local at = math.min(t.idx, #t.stops) + 1
    table.insert(t.stops, at, stop)
    draw_outline()
    vim.notify(('+ Detour added after this stop: %s (%s). ]g goes there.'):format(stop.symbol, stop.rel))
end

---After the answer float closes: bring the stop float back.
function M.on_answer_closed()
    vim.schedule(function()
        if M.tour then
            M.show_float()
        end
    end)
end

---<leader>an during a tour (with no answer float open) saves the tour instead of the answer.
function M.wants_save()
    local f = answer.state.float
    return M.tour ~= nil and not (f and valid_win(f.win))
end

---Save the tour as a private note on its entry point; <leader>al replays it.
function M.save_note()
    local t = M.tour or M.last
    if not t then
        return vim.notify('No tour to save', vim.log.levels.INFO)
    end
    local entry = t.stops[1]
    for _, s in ipairs(t.stops) do
        if not s.detour then
            entry = s
            break
        end
    end
    local meta = vim.json.encode({
        rel = entry.rel,
        l1 = entry.l1,
        l2 = entry.l2,
        symbol = M.sym_name(entry.symbol) or vim.NIL,
        date = os.date('%Y-%m-%d %H:%M'),
        tour = serialize(t),
    })
    local lines = {
        '## Tour · ' .. t.title,
        '<!-- codereader: ' .. meta .. ' -->',
        '',
        ('`%s:%d-%d` · %s · replay it from <leader>al'):format(entry.rel, entry.l1, entry.l2, os.date('%Y-%m-%d')),
        '',
        '**Q:** ' .. t.question,
        '',
    }
    if t.from ~= '' then
        table.insert(lines, '**From:** ' .. t.from)
        table.insert(lines, '')
    end
    for i, s in ipairs(t.stops) do
        table.insert(
            lines,
            ('%d. **%s** `%s:%d-%d`%s%s'):format(
                i,
                s.symbol,
                s.rel,
                s.l1,
                s.l2,
                s.detour and ' (detour)' or '',
                s.flow ~= '' and (' · ' .. s.flow) or ''
            )
        )
        if s.body ~= '' then
            table.insert(lines, '   ' .. s.body:gsub('\n', ' '))
        end
    end
    if t.to ~= '' then
        vim.list_extend(lines, { '', '**To:** ' .. t.to })
    end
    if t.summary ~= '' then
        vim.list_extend(lines, { '', t.summary })
    end
    if t.finding ~= '' then
        vim.list_extend(lines, { '', '**Worth a look:** ' .. t.finding })
    end
    table.insert(lines, '')
    local file = require('codereader.notes').append(t.root, entry.rel, lines)
    vim.notify('Saved the tour → ' .. vim.fn.fnamemodify(file, ':~') .. ' (private, replay from <leader>al)')
end

---Replay a saved tour (no chat behind it).
---@param data table
---@param root string
function M.replay(data, root)
    local t, dropped = build(data, root, str(data.question))
    if not t then
        return vim.notify('None of the files in this tour exist any more', vim.log.levels.WARN)
    end
    t.win = vim.api.nvim_get_current_win()
    M.begin(t, 1)
    if dropped > 0 then
        vim.notify(
            ('Skipped %d stop%s whose file is gone'):format(dropped, dropped == 1 and '' or 's'),
            vim.log.levels.WARN
        )
    end
end

---For a statusline: "tour 2/7", or '' when no tour is running.
---@return string
function M.status()
    local t = M.tour
    if not t then
        return ''
    end
    return t.idx > #t.stops and 'tour: end' or ('tour %d/%d'):format(t.idx, #t.stops)
end

---`go` shows the outline during a tour and keeps its usual meaning otherwise.
---@return string
function M.go_key()
    if M.tour then
        vim.schedule(M.toggle_outline)
        return ''
    end
    return 'go'
end

return M
