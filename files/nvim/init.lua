-- Neovim config, managed by snurppa-ansible.
-- This directory is symlinked to ~/.config/nvim. vim.pack writes
-- nvim-pack-lock.json next to this file, so commit it when it changes.
-- Plugins are installed with `nvim --headless +qa` (see roles/nvim).

-- Keep <Leader> at its default "\". <LocalLeader> is ",".
vim.g.maplocalleader = ","

local opt = vim.opt

-- Appearance
opt.termguicolors = true
opt.number = true
opt.signcolumn = "yes"
opt.ruler = true
opt.showcmd = true
opt.scrolloff = 8

-- Indentation: 2 spaces by default, filetype plugins may override
opt.expandtab = true
opt.shiftwidth = 2
opt.softtabstop = 2

-- Editing, search and history
opt.clipboard = "unnamedplus"
opt.undofile = true
opt.ignorecase = true
opt.smartcase = true
opt.history = 100
opt.mouse = "a"
opt.updatetime = 250

-- Splits open to the right and below
opt.splitright = true
opt.splitbelow = true

-- netrw (file browser)
vim.g.netrw_banner = 0
vim.g.netrw_winsize = 75
vim.g.netrw_liststyle = 3
vim.g.netrw_altv = 1
vim.g.netrw_browse_split = 4 -- open files in the previous window

-- Keymaps
local map = vim.keymap.set

-- Nordic keyboard cannot type <C-\>, so <C-w>n leaves terminal mode
map("t", "<C-w>n", [[<C-\><C-n>]], { desc = "Terminal: normal mode" })
map("n", "<Leader><Tab><Tab>", "<Cmd>set invlist<CR>", { desc = "Toggle list chars" })

-- Briefly highlight yanked text
vim.api.nvim_create_autocmd("TextYankPost", {
  group = vim.api.nvim_create_augroup("highlight-yank", { clear = true }),
  callback = function() vim.hl.on_yank() end,
})

-- :Mkdir creates the current file's missing parent directories (mkdir -p), then :w works
vim.api.nvim_create_user_command("Mkdir", function()
  vim.fn.mkdir(vim.fn.expand("%:p:h"), "p")
end, { desc = "mkdir -p the current file's directory" })

-- Plugins (vim.pack, built into Neovim 0.12+)
vim.pack.add({
  "https://github.com/rmehri01/onenord.nvim",
  "https://github.com/lewis6991/gitsigns.nvim",
  "https://github.com/ibhagwan/fzf-lua",
  "https://github.com/nvim-mini/mini.nvim",
  { src = "https://github.com/nvim-treesitter/nvim-treesitter", version = "main" },
}, { confirm = false })

require("onenord").setup({ theme = "dark" })
vim.cmd.colorscheme("onenord")

require("gitsigns").setup()

-- Use the fzf binary installed by the repo's fzf role, if present
local fzf_bin = vim.fn.expand("~/.fzf/bin/fzf")
require("fzf-lua").setup({
  fzf_bin = vim.fn.executable(fzf_bin) == 1 and fzf_bin or nil,
})
local fzf = require("fzf-lua")
map("n", "<Leader>ff", fzf.files, { desc = "Find files" })
map("n", "<Leader>fg", fzf.live_grep, { desc = "Live grep" })
map("n", "<Leader>fb", fzf.buffers, { desc = "Buffers" })
map("n", "<Leader>fh", fzf.helptags, { desc = "Help tags" })

require("mini.statusline").setup({ use_icons = false })

-- Treesitter: nvim-treesitter (main) only installs parsers, nvim does the rest.
-- Needs the tree-sitter CLI (brew tree-sitter-cli) and a C compiler.
-- Parser list lives in lua/ts_langs.lua (also used by the ansible nvim role).
local ts_langs = require("ts_langs")
local ts = require("nvim-treesitter")
ts.setup()
if vim.fn.executable("tree-sitter") == 1 then
  ts.install(ts_langs) -- async, no-op for parsers already installed
end

vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("treesitter-start", { clear = true }),
  callback = function(args)
    local lang = vim.treesitter.language.get_lang(args.match)
    -- Skip filetypes without an installed parser instead of erroring
    if lang and pcall(vim.treesitter.language.add, lang) then
      pcall(vim.treesitter.start, args.buf, lang)
    end
  end,
})
