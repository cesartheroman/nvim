-- The ask prompt: a one-line float under the selection, with chips showing the context
-- that goes along automatically.
local context = require('codereader.context')

local M = {}

local ns = vim.api.nvim_create_namespace('codereader_prompt')

---@param ctx CodeReader.Ctx
---@param on_send fun(question: string)
---@param opts? { title?: string, footer?: string, text?: string }
function M.open(ctx, on_send, opts)
    opts = opts or {}
    local win = ctx.win
    local b = ctx.block
    local textoff = vim.fn.getwininfo(win)[1].textoff
    local width = math.max(40, math.min(90, vim.api.nvim_win_get_width(win) - textoff - 4))

    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = 'wipe'
    local cfg = {
        relative = 'win',
        win = win,
        width = width,
        height = 2,
        style = 'minimal',
        border = 'rounded',
        title = opts.title or ' Ask Claude · this context goes along automatically ',
        title_pos = 'left',
        footer = opts.footer or ' <CR> send · <C-x> drop last chip · q cancel ',
        footer_pos = 'right',
        zindex = 60,
    }
    local wtop = vim.fn.win_screenpos(win)[1]
    local endpos = vim.fn.screenpos(win, b.l2, 1)
    local room = endpos.row > 0 and (vim.api.nvim_win_get_height(win) - (endpos.row - wtop) - 3) or 0
    if room >= 5 then
        cfg.bufpos, cfg.row, cfg.col = { b.l2 - 1, 0 }, 1, 0
    elseif vim.fn.screenpos(win, b.l1, 1).row > 0 then
        cfg.bufpos, cfg.anchor, cfg.row, cfg.col = { b.l1 - 1, 0 }, 'SW', 0, 0
    else
        cfg.relative, cfg.row, cfg.col = 'cursor', 1, 0
    end
    local fwin = vim.api.nvim_open_win(buf, true, cfg)
    vim.wo[fwin].winhighlight = 'Normal:NormalFloat,FloatBorder:CodeReaderBorder,FloatTitle:CodeReaderTitle'
    vim.wo[fwin].wrap = false

    local closed = false
    local function close()
        if closed then
            return
        end
        closed = true
        vim.cmd('stopinsert')
        if vim.api.nvim_win_is_valid(fwin) then
            vim.api.nvim_win_close(fwin, true)
        end
        if vim.api.nvim_win_is_valid(win) then
            vim.api.nvim_set_current_win(win)
        end
    end

    local function draw()
        if closed or not vim.api.nvim_buf_is_valid(buf) then
            return
        end
        vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
        vim.api.nvim_buf_set_extmark(buf, ns, 0, 0, {
            virt_text = { { '› ', 'CodeReaderTitle' } },
            virt_text_pos = 'inline',
            right_gravity = false,
        })
        local rows, row, used = {}, {}, 0
        for _, chip in ipairs(context.chips(ctx)) do
            local text = ' ' .. chip.text .. ' '
            local w = vim.fn.strdisplaywidth(text) + 1
            if used + w > width - 1 and #row > 0 then
                table.insert(rows, row)
                row, used = {}, 0
            end
            table.insert(row, { text, chip.hl })
            table.insert(row, { ' ', 'NormalFloat' })
            used = used + w
        end
        if #row > 0 then
            table.insert(rows, row)
        end
        table.insert(rows, 1, { { '', 'NormalFloat' } }) -- a gap under the question
        vim.api.nvim_buf_set_extmark(buf, ns, 0, 0, { virt_lines = rows })
        if vim.api.nvim_win_is_valid(fwin) then
            vim.api.nvim_win_set_height(fwin, 1 + #rows)
        end
    end

    local function send()
        local question = vim.trim(table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), ' '))
        if question == '' then
            return vim.notify('Type a question first', vim.log.levels.INFO)
        end
        close()
        on_send(question)
    end

    local function drop()
        if context.drop_last(ctx) then
            draw()
        else
            vim.notify('Only the selection is left', vim.log.levels.INFO)
        end
    end

    local o = { buffer = buf, nowait = true }
    vim.keymap.set({ 'i', 'n' }, '<CR>', send, o)
    vim.keymap.set({ 'i', 'n' }, '<C-s>', send, o)
    vim.keymap.set({ 'i', 'n' }, '<C-x>', drop, o)
    vim.keymap.set('n', 'q', close, o)
    vim.keymap.set('n', '<Esc>', close, o)
    vim.api.nvim_create_autocmd('WinLeave', { buffer = buf, once = true, callback = close })

    if opts.text then
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, { opts.text })
    end
    draw()
    vim.cmd('startinsert!')
    return { redraw = draw, close = close }
end

return M
