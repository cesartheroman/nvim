-- codereader: select code, ask Claude about it, follow the answer around the codebase.
--
--   <leader>aa  ask about the selection (or the function under the cursor); answer floats at the code
--   <leader>aA  same, but the answer goes straight to the chat buffer
--   <leader>ae  explain the block            <leader>at  who calls this?
--   <leader>ac  add another block to the next question's context
--   <leader>an  save the last answer as a private note    <leader>al  list notes
--   <leader>aq  reopen the last quick answer               <leader>ap  toggle the chat
--   <leader>ar  agent refs in quickfix                     <leader>av  toggle ref annotations
--   ]r / [r     step through the refs in the last answer
--   <leader>ag  guided tour: ask how something works, walk the code stop by stop
--   ]g / [g     next / previous tour stop      go  tour outline     <leader>aG  resume the tour
local util = require('codereader.util')

local M = {}

M.config = {}

local function fg(name)
    return vim.api.nvim_get_hl(0, { name = name, link = false }).fg
end
local function bg(name)
    return vim.api.nvim_get_hl(0, { name = name, link = false }).bg
end

---Mix two 0xRRGGBB colors: `a` at weight w over `b`.
local function blend(a, b, w)
    if not a or not b then
        return nil
    end
    local out = 0
    for shift = 16, 0, -8 do
        local ca, cb = bit.band(bit.rshift(a, shift), 0xff), bit.band(bit.rshift(b, shift), 0xff)
        out = out + bit.lshift(math.floor(ca * w + cb * (1 - w) + 0.5), shift)
    end
    return out
end

local function highlights()
    local function set(name, val)
        val.default = true
        vim.api.nvim_set_hl(0, name, val)
    end
    local chip_bg = bg('Visual')
    set('CodeReaderChip', { fg = fg('Normal'), bg = chip_bg })
    set('CodeReaderChipTrail', { fg = fg('Type'), bg = chip_bg })
    set('CodeReaderChipCallers', { fg = fg('DiagnosticWarn'), bg = chip_bg })
    set('CodeReaderChipCalls', { fg = fg('Statement'), bg = chip_bg })
    set('CodeReaderChipDim', { fg = fg('Comment'), bg = chip_bg, italic = true })
    set('CodeReaderRefSign', { fg = fg('DiagnosticWarn') })
    set('CodeReaderRefText', { fg = fg('DiagnosticWarn'), italic = true })
    set('CodeReaderNoteText', { fg = fg('DiagnosticHint'), italic = true })
    set('CodeReaderAsked', { fg = fg('Statement') })
    set('CodeReaderFlash', { link = 'Visual' })
    set('CodeReaderBorder', { fg = fg('Function'), bg = bg('NormalFloat') })
    set('CodeReaderTitle', { fg = fg('Function'), bg = bg('NormalFloat'), bold = true })
    set('CodeReaderTourSign', { fg = fg('DiagnosticHint') })
    set('CodeReaderTourRisk', { fg = fg('DiagnosticWarn') })
    set('CodeReaderTourLine', { bg = blend(fg('DiagnosticHint'), bg('Normal'), 0.12) or bg('CursorLine') })
    set('CodeReaderTourBorder', { fg = fg('DiagnosticHint'), bg = bg('NormalFloat') })
    set('CodeReaderTourTitle', { fg = fg('DiagnosticHint'), bg = bg('NormalFloat'), bold = true })
end

---Rows to talk about: the visual selection, else the definition under the cursor, else the line.
---@return integer bufnr, integer win, integer l1, integer l2
function M.target()
    local bufnr, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
    if vim.fn.mode():match('[vV\22]') then
        local a, b = vim.fn.line('v'), vim.fn.line('.')
        vim.cmd('normal! \27')
        return bufnr, win, math.min(a, b), math.max(a, b)
    end
    local row = vim.api.nvim_win_get_cursor(win)[1] - 1
    local s, e = util.enclosing_range(bufnr, row)
    if s then
        return bufnr, win, s + 1, e + 1
    end
    return bufnr, win, row + 1, row + 1
end

local function check_buf()
    if not util.is_file_buf(vim.api.nvim_get_current_buf()) then
        vim.notify('codereader works in file buffers', vim.log.levels.INFO)
        return false
    end
    return true
end

---The running guided tour, if any.
local function touring()
    local tour = package.loaded['codereader.tour']
    return tour and tour.active() and tour or nil
end

---During a tour, a question carries the tour along, and its answer can add a detour stop.
---@param ctx CodeReader.Ctx
---@param opts table answer.ask options
---@return table
local function with_tour(ctx, opts)
    local tour = touring()
    if tour then
        ctx.tour = tour.context_text()
        opts.on_done = tour.on_answer
        opts.on_close = tour.on_answer_closed
        tour.hide_float()
    end
    return opts
end

---Ask about the selection. mode 'inline' (default) floats the answer; 'chat' opens the chat.
---@param mode? 'inline'|'chat'
function M.ask(mode)
    if not check_buf() then
        return
    end
    local bufnr, win, l1, l2 = M.target()
    local prompt
    local ctx = require('codereader.context').collect(bufnr, win, l1, l2, function()
        if prompt then
            prompt.redraw()
        end
    end)
    local tour = touring()
    prompt = require('codereader.prompt').open(ctx, function(question)
        require('codereader.answer').ask(ctx, question, with_tour(ctx, { mode = mode }))
    end, tour and { title = ' Ask Claude · about this tour stop (an answer can add a detour) ' } or nil)
end

---Ask a fixed question without the prompt.
---@param question string
function M.ask_preset(question)
    if not check_buf() then
        return
    end
    local bufnr, win, l1, l2 = M.target()
    local sent = false
    local ctx
    ctx = require('codereader.context').collect(bufnr, win, l1, l2, function()
        -- Wait for the LSP so callers/callees go along, then send once
        if not sent and ctx and ctx.callers ~= nil and ctx.callees ~= nil then
            sent = true
            require('codereader.answer').ask(ctx, question, with_tour(ctx, {}))
        end
    end)
    vim.defer_fn(function()
        if not sent then
            sent = true
            require('codereader.answer').ask(ctx, question, with_tour(ctx, {}))
        end
    end, 1500)
end

---Queue the selection as extra context for the next question.
function M.collect()
    if not check_buf() then
        return
    end
    local bufnr, _, l1, l2 = M.target()
    local context = require('codereader.context')
    local blk = context.block(bufnr, l1, l2)
    table.insert(context.pending, blk)
    vim.notify(('Added %s:%d-%d to the next question (%d queued)'):format(blk.rel, l1, l2, #context.pending))
end

---@param opts? table
function M.setup(opts)
    M.config = vim.tbl_extend('force', M.config, opts or {})
    highlights()
    vim.api.nvim_create_autocmd('ColorScheme', {
        group = vim.api.nvim_create_augroup('CodeReaderHl', { clear = true }),
        callback = highlights,
    })
    require('codereader.refs').setup()
    require('codereader.notes').setup()
end

return M
