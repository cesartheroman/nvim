-- Bootstrap lazy.nvim
local lazypath = vim.fn.stdpath 'data' .. '/lazy/lazy.nvim'
if not (vim.uv or vim.loop).fs_stat(lazypath) then
  local lazyrepo = 'https://github.com/folke/lazy.nvim.git'
  local out = vim.fn.system { 'git', 'clone', '--filter=blob:none', '--branch=stable', lazyrepo, lazypath }
  if vim.v.shell_error ~= 0 then
    error('Error cloning lazy.nvim:\n' .. out)
  end
end

---@type vim.Option
local rtp = vim.opt.rtp
rtp:prepend(lazypath)

require 'config'
require('lazy').setup({
    { import = 'plugins' },
    { import = 'plugins.lsp' },
}, {
    rocks = { enabled = false },
    install = { colorscheme = { 'nightfly' } },
    change_detection = { notify = false }, -- don't pop a notification on every config save
    performance = {
        rtp = {
            -- Built-in plugins you don't use. netrw is kept so `nvim <dir>` still works.
            disabled_plugins = { 'gzip', 'tarPlugin', 'tohtml', 'tutor', 'zipPlugin' },
        },
    },
})
