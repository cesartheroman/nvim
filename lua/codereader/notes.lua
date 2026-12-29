-- Private notes: saved Q&A threads pinned to a block of code. Stored outside the repo in
-- stdpath('data')/notes/<repo>-<hash>/<path>.md, one markdown file per source file.
local util = require('codereader.util')

local M = {}

local ns = vim.api.nvim_create_namespace('codereader_notes')

---@param root? string
---@return string
function M.dir(root)
    root = root or util.root()
    local name = vim.fn.fnamemodify(root, ':t')
    return vim.fn.stdpath('data') .. '/notes/' .. name .. '-' .. vim.fn.sha256(root):sub(1, 6)
end

---@class CodeReader.Note
---@field rel string
---@field l1 integer
---@field l2 integer
---@field symbol? string
---@field date string
---@field title string
---@field question string
---@field body string[]
---@field file string note file
---@field line integer header line in the note file
---@field tour? table a saved guided tour (replayed instead of jumping)

---Parse a note file into entries.
---@param file string
---@return CodeReader.Note[]
function M.read(file)
    local ok, lines = pcall(vim.fn.readfile, file)
    if not ok then
        return {}
    end
    local notes, cur = {}, nil
    for i, line in ipairs(lines) do
        local meta = line:match('^<!%-%- codereader: (.-) %-%->$')
        if line:match('^## ') then
            cur = { title = line:sub(4), body = { line }, file = file, line = i, question = '' }
            table.insert(notes, cur)
        elseif cur then
            table.insert(cur.body, line)
            if meta then
                local okj, m = pcall(vim.json.decode, meta)
                if okj then
                    cur.rel, cur.l1, cur.l2, cur.symbol, cur.date =
                        m.rel, m.l1, m.l2, m.symbol ~= vim.NIL and m.symbol or nil, m.date
                    cur.tour = type(m.tour) == 'table' and m.tour or nil
                end
            elseif cur.question == '' and line:match('^%*%*Q:%*%* ') then
                cur.question = line:gsub('^%*%*Q:%*%* ', '')
            end
        end
    end
    return vim.tbl_filter(function(n)
        return n.rel ~= nil
    end, notes)
end

---Every note for the repo.
---@param root? string
---@return CodeReader.Note[]
function M.all(root)
    local dir = M.dir(root)
    local out = {}
    for name, kind in vim.fs.dir(dir, { depth = 20 }) do
        if kind == 'file' and name:match('%.md$') then
            vim.list_extend(out, M.read(dir .. '/' .. name))
        end
    end
    table.sort(out, function(a, b)
        return (a.date or '') > (b.date or '')
    end)
    return out
end

---Where a note's block is now: its saved line, or the nearest line naming its symbol.
---@param bufnr integer
---@param note CodeReader.Note
---@return integer 1-based
local function locate(bufnr, note)
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local sym = note.symbol
    if not sym or (lines[note.l1] and lines[note.l1]:find(sym, 1, true)) then
        return math.min(note.l1, #lines)
    end
    local best
    for i, line in ipairs(lines) do
        if line:find(sym, 1, true) and (not best or math.abs(i - note.l1) < math.abs(best - note.l1)) then
            best = i
        end
    end
    return best or math.min(note.l1, #lines)
end

---Draw note marks into a buffer.
---@param bufnr integer
function M.apply(bufnr)
    if not util.is_file_buf(bufnr) then
        return
    end
    vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
    local root = util.root(bufnr)
    local rel = util.rel(vim.api.nvim_buf_get_name(bufnr), root)
    local file = M.dir(root) .. '/' .. rel .. '.md'
    if not vim.uv.fs_stat(file) then
        return
    end
    for _, note in ipairs(M.read(file)) do
        local q = note.question ~= '' and note.question or note.title
        if #q > 60 then
            q = q:sub(1, 59) .. '…'
        end
        vim.api.nvim_buf_set_extmark(bufnr, ns, locate(bufnr, note) - 1, 0, {
            sign_text = '✎',
            sign_hl_group = 'CodeReaderNoteText',
            virt_text = { { (note.tour and '✎ tour: ' or '✎ note: ') .. q, 'CodeReaderNoteText' } },
            virt_text_pos = 'eol',
            priority = 15,
        })
    end
end

local function strip_context(text)
    local out = {}
    for _, line in ipairs(vim.split(text, '\n')) do
        if not line:match('^>') then
            table.insert(out, line)
        end
    end
    return vim.trim(table.concat(out, '\n'))
end

---Append a note entry to the note file for a source file, and redraw its marks.
---@param root string
---@param rel string
---@param entry string[]
---@return string file
function M.append(root, rel, entry)
    local file = M.dir(root) .. '/' .. rel .. '.md'
    vim.fn.mkdir(vim.fn.fnamemodify(file, ':h'), 'p')
    local existing = vim.uv.fs_stat(file) and vim.fn.readfile(file) or {}
    if #existing > 0 and existing[#existing] ~= '' then
        table.insert(existing, '')
    end
    vim.list_extend(existing, entry)
    vim.fn.writefile(existing, file)
    local bufnr = vim.fn.bufnr(root .. '/' .. rel)
    if bufnr > 0 and vim.api.nvim_buf_is_loaded(bufnr) then
        M.apply(bufnr)
    end
    return file
end

---Save the latest ask's thread as a note pinned to its block. During a guided tour (with no
---answer open) this saves the tour instead.
function M.save()
    local tour = package.loaded['codereader.tour']
    if tour and tour.wants_save() then
        return tour.save_note()
    end
    local st = require('codereader.answer').state
    local chat, ctx = st.chat, st.ctx
    if not chat or not ctx then
        return vim.notify('Nothing to save yet: ask about some code first', vim.log.levels.INFO)
    end
    local b = ctx.block
    local body = {}
    local first_q
    for _, msg in ipairs(chat.messages or {}) do
        local hidden = msg.opts and msg.opts.visible == false
        if msg.role == 'user' and not hidden and type(msg.content) == 'string' then
            local q = strip_context(msg.content)
            if q ~= '' then
                first_q = first_q or q
                vim.list_extend(body, { '', '**Q:** ' .. q })
            end
        elseif msg.role == 'llm' and type(msg.content) == 'string' and msg.content ~= '' then
            vim.list_extend(body, { '' })
            vim.list_extend(body, vim.split(msg.content, '\n'))
        end
    end
    if not first_q then
        return vim.notify('No answer to save yet', vim.log.levels.INFO)
    end
    local refs = require('codereader.refs').state.refs
    if #refs > 0 then
        local r = vim.tbl_map(function(x)
            return x.rel .. ':' .. x.lnum
        end, refs)
        vim.list_extend(body, { '', 'Refs: ' .. table.concat(r, '  ') })
    end

    local title = (ctx.symbol and ctx.symbol.name or vim.fn.fnamemodify(b.rel, ':t'))
        .. ' · '
        .. first_q:gsub('\n.*', '')
    if #title > 90 then
        title = title:sub(1, 89) .. '…'
    end
    local meta = vim.json.encode({
        rel = b.rel,
        l1 = b.l1,
        l2 = b.l2,
        symbol = ctx.symbol and ctx.symbol.name or vim.NIL,
        date = os.date('%Y-%m-%d %H:%M'),
    })
    local entry = {
        '## ' .. title,
        '<!-- codereader: ' .. meta .. ' -->',
        '',
        ('`%s:%d-%d` · %s'):format(b.rel, b.l1, b.l2, os.date('%Y-%m-%d')),
    }
    vim.list_extend(entry, body)
    table.insert(entry, '')

    local file = M.append(ctx.root, b.rel, entry)
    if vim.api.nvim_buf_is_valid(b.bufnr) then
        M.apply(b.bufnr)
    end
    vim.notify('Saved note → ' .. vim.fn.fnamemodify(file, ':~') .. ' (private)')
end

local function jump(note, root)
    if note.tour then
        return require('codereader.tour').replay(note.tour, root)
    end
    local path = root .. '/' .. note.rel
    require('codereader.refs').jump({ path = path, rel = note.rel, lnum = note.l1, note = '' })
    local bufnr = vim.api.nvim_get_current_buf()
    local lnum = locate(bufnr, note)
    vim.api.nvim_win_set_cursor(0, { lnum, 0 })
    vim.cmd('normal! ^zz')
end

---Browse notes in Telescope (vim.ui.select without it).
function M.list()
    local root = util.root()
    local notes = M.all(root)
    if #notes == 0 then
        return vim.notify('No notes for this repo yet. <leader>an saves the last answer.', vim.log.levels.INFO)
    end
    local function label(n)
        return ('%s:%d  %s%s'):format(
            n.rel,
            n.l1,
            n.tour and '▶ tour: ' or '',
            n.question ~= '' and n.question or n.title
        )
    end
    local ok = pcall(require, 'telescope')
    if not ok then
        return vim.ui.select(notes, { prompt = 'Codebase notes', format_item = label }, function(n)
            if n then
                jump(n, root)
            end
        end)
    end
    local pickers, finders, conf =
        require('telescope.pickers'), require('telescope.finders'), require('telescope.config').values
    local previewers, actions, state =
        require('telescope.previewers'), require('telescope.actions'), require('telescope.actions.state')
    pickers
        .new({}, {
            prompt_title = 'Codebase notes',
            results_title = vim.fn.fnamemodify(M.dir(root), ':~'),
            finder = finders.new_table({
                results = notes,
                entry_maker = function(n)
                    return { value = n, display = label(n), ordinal = label(n) .. ' ' .. table.concat(n.body, ' ') }
                end,
            }),
            sorter = conf.generic_sorter({}),
            previewer = previewers.new_buffer_previewer({
                title = 'Note',
                define_preview = function(self, entry)
                    vim.api.nvim_buf_set_lines(
                        self.state.bufnr,
                        0,
                        -1,
                        false,
                        vim.tbl_filter(function(l)
                            return not l:match('^<!%-%- codereader:')
                        end, entry.value.body)
                    )
                    vim.bo[self.state.bufnr].filetype = 'markdown'
                end,
            }),
            attach_mappings = function(prompt_bufnr, map)
                actions.select_default:replace(function()
                    local entry = state.get_selected_entry()
                    actions.close(prompt_bufnr)
                    if entry then
                        jump(entry.value, root)
                    end
                end)
                local function edit()
                    local entry = state.get_selected_entry()
                    actions.close(prompt_bufnr)
                    if entry then
                        vim.cmd.edit(vim.fn.fnameescape(entry.value.file))
                        vim.api.nvim_win_set_cursor(0, { entry.value.line, 0 })
                    end
                end
                map({ 'i', 'n' }, '<C-e>', edit)
                return true
            end,
        })
        :find()
end

function M.setup()
    vim.api.nvim_create_autocmd('BufWinEnter', {
        group = vim.api.nvim_create_augroup('CodeReaderNotes', { clear = true }),
        callback = function(ev)
            M.apply(ev.buf)
        end,
    })
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_loaded(buf) then
            M.apply(buf)
        end
    end
end

return M
