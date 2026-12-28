-- Sends a question to a CodeCompanion chat and shows the answer.
-- Quick asks run in a hidden chat whose reply streams into a float at the code; <CR> reveals
-- that same chat, so the thread (question, context, answer) carries over as is.
local context = require('codereader.context')
local refs = require('codereader.refs')

local M = {}

M.state = {
    chat = nil, ---@type CodeCompanion.Chat|nil
    ctx = nil, ---@type CodeReader.Ctx|nil
    question = nil, ---@type string|nil
    text = '', -- latest answer text shown in the float
    done = false,
    float = nil, ---@type { win: integer, buf: integer, max_h: integer, width: integer }|nil
    timer = nil,
}

local SPIN = { '⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏' }
local FOOTER = ' <CR> continue in chat · gF jump · ]r next ref · <leader>an save note · q close '

local function user_header()
    local ok, cfg = pcall(require, 'codecompanion.config')
    local role = ok
        and cfg.interactions
        and cfg.interactions.chat
        and cfg.interactions.chat.roles
        and cfg.interactions.chat.roles.user
    return '## ' .. (type(role) == 'string' and role or 'Me')
end

---The latest LLM section of a chat buffer, as lines (nil before the reply starts).
---@param bufnr integer
---@return string[]|nil
local function latest_reply(bufnr)
    if not vim.api.nvim_buf_is_valid(bufnr) then
        return nil
    end
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local me = user_header()
    local start
    for i = #lines, 1, -1 do
        if lines[i]:match('^## ') and lines[i]:sub(1, #me) ~= me then
            start = i + 1
            break
        end
    end
    if not start then
        return nil
    end
    local out = {}
    for i = start, #lines do
        if lines[i]:match('^## ') then
            break
        end
        table.insert(out, lines[i])
    end
    while out[1] and vim.trim(out[1]) == '' do
        table.remove(out, 1)
    end
    while out[#out] and vim.trim(out[#out]) == '' do
        table.remove(out)
    end
    return out
end

---All LLM text in a chat, for parsing refs across the whole thread.
---@param chat CodeCompanion.Chat
---@return string
local function all_llm_text(chat)
    local parts = {}
    for _, msg in ipairs(chat.messages or {}) do
        if msg.role == 'llm' and type(msg.content) == 'string' and msg.content ~= '' then
            table.insert(parts, msg.content)
        end
    end
    return table.concat(parts, '\n')
end

local function float_valid()
    local f = M.state.float
    return f and vim.api.nvim_win_is_valid(f.win)
end

local function stop_timer()
    if M.state.timer then
        M.state.timer:stop()
        M.state.timer:close()
        M.state.timer = nil
    end
end

function M.close_float()
    stop_timer()
    if float_valid() then
        vim.api.nvim_win_close(M.state.float.win, true)
    end
    M.state.float = nil
end

local function set_title(title)
    if float_valid() then
        vim.api.nvim_win_set_config(M.state.float.win, { title = ' ' .. title .. ' ', title_pos = 'left' })
    end
end

-- ACP tool calls are rendered in the chat as one line, "**Kind** detail" (CodeCompanion's
-- ui/tool_calls.lua), with Kind from the ACP tool kinds. They belong in the chat, not the float.
local TOOL_KINDS = {
    Read = true,
    Edit = true,
    Delete = true,
    Move = true,
    Search = true,
    Execute = true,
    Think = true,
    Fetch = true,
    ['Switch mode'] = true,
    Other = true,
    Tool = true,
}

---Drop tool-call lines (and the blank lines they leave) from a reply.
---@param lines string[]
---@return string[] prose, string|nil last_tool label of the last tool call, without markdown
local function strip_tool_calls(lines)
    local out, last_tool = {}, nil
    for _, l in ipairs(lines) do
        local kind, rest = l:match('^%*%*([%a ]+)%*%*(.*)$')
        if kind and TOOL_KINDS[kind] then
            last_tool = vim.trim(kind .. ' ' .. rest:gsub('\\(.)', '%1'))
        elseif not (vim.trim(l) == '' and (#out == 0 or vim.trim(out[#out]) == '')) then
            table.insert(out, l)
        end
    end
    while out[#out] and vim.trim(out[#out]) == '' do
        table.remove(out)
    end
    return out, last_tool
end

local function render(lines)
    local f = M.state.float
    if not float_valid() then
        return
    end
    vim.bo[f.buf].modifiable = true
    vim.api.nvim_buf_set_lines(f.buf, 0, -1, false, lines)
    vim.bo[f.buf].modifiable = false
    local h = 0
    for _, l in ipairs(lines) do
        h = h + math.max(1, math.ceil(vim.fn.strdisplaywidth(l) / f.width))
    end
    vim.api.nvim_win_set_config(f.win, { height = math.max(1, math.min(h, f.max_h)) })
end

local function map_float(buf)
    local function map(lhs, rhs, desc)
        vim.keymap.set('n', lhs, rhs, { buffer = buf, nowait = true, desc = desc })
    end
    map('q', M.close_float, 'Close quick answer')
    map('<Esc>', M.close_float, 'Close quick answer')
    map('<CR>', M.continue_in_chat, 'Continue in chat')
    map('gF', function()
        if not refs.jump_under_cursor() then
            vim.notify('No file:line under the cursor', vim.log.levels.INFO)
        end
    end, 'Jump to the ref under the cursor')
    map(']r', function()
        refs.step(1)
    end, 'Next agent ref')
    map('[r', function()
        refs.step(-1)
    end, 'Previous agent ref')
    map('<leader>an', function()
        require('codereader.notes').save()
    end, 'Save answer as note')
end

---Open the answer float next to the asked block.
---@param ctx CodeReader.Ctx
local function open_float(ctx)
    M.close_float()
    local win = ctx.win
    if not vim.api.nvim_win_is_valid(win) then
        return
    end
    local b = ctx.block
    local wtop = vim.fn.win_screenpos(win)[1]
    local wh = vim.api.nvim_win_get_height(win)
    local endpos = vim.fn.screenpos(win, b.l2, 1)
    local startpos = vim.fn.screenpos(win, b.l1, 1)
    local textoff = vim.fn.getwininfo(win)[1].textoff
    local width = math.max(40, math.min(100, vim.api.nvim_win_get_width(win) - textoff - 4))

    local cfg = {
        relative = 'win',
        win = win,
        width = width,
        height = 1,
        style = 'minimal',
        border = 'rounded',
        title = ' Claude · thinking… ',
        title_pos = 'left',
        footer = FOOTER,
        footer_pos = 'right',
        zindex = 60,
    }
    local max_h
    local below = endpos.row > 0 and (wh - (endpos.row - wtop) - 3) or 0
    local above = startpos.row > 0 and (startpos.row - wtop - 2) or 0
    if below >= 8 or below >= above then
        cfg.bufpos = { b.l2 - 1, 0 }
        cfg.row, cfg.col = 1, 0
        max_h = math.max(3, below)
    else
        cfg.bufpos = { b.l1 - 1, 0 }
        cfg.anchor = 'SW'
        cfg.row, cfg.col = 0, 0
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
        cfg.relative, cfg.row, cfg.col = 'cursor', 1, 0
        max_h = math.floor(wh / 2)
    end

    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = 'wipe'
    vim.bo[buf].filetype = 'markdown'
    local fwin = vim.api.nvim_open_win(buf, true, cfg)
    vim.wo[fwin].wrap = true
    vim.wo[fwin].linebreak = true
    vim.wo[fwin].conceallevel = 2
    vim.wo[fwin].winhighlight = 'Normal:NormalFloat,FloatBorder:CodeReaderBorder,FloatTitle:CodeReaderTitle'
    M.state.float = { win = fwin, buf = buf, max_h = math.min(max_h, 24), width = width }
    map_float(buf)
    render({ '' })

    local i = 0
    M.state.timer = vim.uv.new_timer()
    M.state.timer:start(
        0,
        100,
        vim.schedule_wrap(function()
            if not float_valid() or M.state.done then
                return stop_timer()
            end
            i = i % #SPIN + 1
            set_title(('Claude · %s %s'):format(SPIN[i], M.state.text == '' and 'thinking' or 'answering'))
        end)
    )
end

local function refresh_from_buffer()
    local chat = M.state.chat
    if not chat or not float_valid() then
        return
    end
    local lines = latest_reply(chat.bufnr)
    if lines and #lines > 0 then
        local prose, last_tool = strip_tool_calls(lines)
        M.state.text = table.concat(prose, '\n')
        if #prose == 0 and last_tool then
            -- Still looking around: show what the agent is doing instead of an empty float
            prose = { '_' .. last_tool .. '…_' }
        end
        render(prose)
    end
end

local function on_completed(chat, data)
    if chat ~= M.state.chat then
        -- A follow-up in an older chat: still refresh that thread's refs
        refs.set(refs.parse(all_llm_text(chat), M.state.ctx and M.state.ctx.root or vim.uv.cwd()))
        return
    end
    M.state.done = true
    stop_timer()
    local root = M.state.ctx and M.state.ctx.root or vim.uv.cwd()
    refs.set(refs.parse(all_llm_text(chat), root))
    if float_valid() then
        refresh_from_buffer()
        if data and data.status == 'error' then
            set_title('Claude · error, <CR> opens the chat for details')
        else
            local n = #refs.state.refs
            set_title(('Claude · quick answer · %d ref%s'):format(n, n == 1 and '' or 's'))
        end
    end
end

---Ask a question about the context.
---@param ctx CodeReader.Ctx
---@param question string
---@param opts? { mode?: 'inline'|'chat' }
function M.ask(ctx, question, opts)
    opts = opts or {}
    local inline = opts.mode ~= 'chat'
    local ok_cc, cc = pcall(require, 'codecompanion')
    if not ok_cc then
        return vim.notify('codecompanion.nvim is not available', vim.log.levels.ERROR)
    end

    refs.state.win = ctx.win
    refs.state.root = ctx.root
    refs.mark_asked(ctx.block.bufnr, ctx.block.l1, ctx.block.l2)

    local hidden, visible = context.render(ctx, question, { brief = inline })
    if vim.api.nvim_win_is_valid(ctx.win) then
        vim.api.nvim_set_current_win(ctx.win) -- CodeCompanion reads its buffer context from here
    end

    M.close_float()
    M.state.ctx, M.state.question, M.state.text, M.state.done = ctx, question, '', false

    local chat = cc.chat({
        messages = {
            { role = 'user', content = hidden, opts = { visible = false }, _meta = { tag = 'codereader_context' } },
            { role = 'user', content = visible, opts = { visible = true }, _meta = {} },
        },
        hidden = inline,
        auto_submit = true,
        stop_context_insertion = true,
    })
    if not chat then
        return vim.notify(
            'Could not start a CodeCompanion chat (check :checkhealth codecompanion)',
            vim.log.levels.ERROR
        )
    end
    M.state.chat = chat
    chat:add_callback('on_completed', on_completed)

    -- gF in the chat buffer jumps to a ref in your code window
    vim.keymap.set('n', 'gF', function()
        if not refs.jump_under_cursor() then
            vim.cmd('normal! gF')
        end
    end, { buffer = chat.bufnr, desc = 'Jump to the file:line under the cursor' })

    if inline then
        open_float(ctx)
        local pending = false
        vim.api.nvim_buf_attach(chat.bufnr, false, {
            on_lines = function()
                if chat ~= M.state.chat then
                    return true -- detach: a newer ask took over
                end
                if not pending then
                    pending = true
                    vim.defer_fn(function()
                        pending = false
                        refresh_from_buffer()
                    end, 60)
                end
            end,
        })
    end
end

---Reveal the chat behind the quick answer.
function M.continue_in_chat()
    local chat = M.state.chat
    if not chat then
        return vim.notify('Nothing asked yet', vim.log.levels.INFO)
    end
    M.close_float()
    chat.hidden = false
    chat.ui:open()
end

---Show or hide the latest chat.
function M.toggle_chat()
    local chat = M.state.chat
    if chat and vim.api.nvim_buf_is_valid(chat.bufnr) then
        if chat.ui:is_visible() then
            return chat.ui:hide()
        end
        chat.hidden = false
        return chat.ui:open()
    end
    vim.cmd('CodeCompanionChat Toggle')
end

---Reopen the last quick answer float.
function M.reopen()
    if not M.state.ctx or M.state.text == '' then
        return vim.notify('No quick answer to show yet', vim.log.levels.INFO)
    end
    local text, done = M.state.text, M.state.done
    open_float(M.state.ctx)
    M.state.text, M.state.done = text, done
    render(vim.split(text, '\n'))
    if done then
        stop_timer()
        local n = #refs.state.refs
        set_title(('Claude · quick answer · %d ref%s'):format(n, n == 1 and '' or 's'))
    end
end

return M
