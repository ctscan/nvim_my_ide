vim.cmd("let g:netrw_liststyle = 3")

local opt = vim.opt -- for conciseness

-- line numbers
opt.relativenumber = true -- show relative line numbers
opt.number = true -- show absolute line number on cursor line when relative number is on

-- global defaults for tabs & indentation
opt.tabstop = 2 -- 2 spaces for tabs (prettier default)
opt.shiftwidth = 2 -- 2 spaces for ident width
opt.softtabstop = 2 -- 2 spaces while press tab at insert mode 
opt.expandtab = true -- expand tab to spaces
opt.autoindent = true -- copy indent from current line when starting new one

-- line wrapping
opt.wrap = false -- disable line wrapping

-- search settings
opt.ignorecase = true -- ignore case when searching
opt.smartcase = true -- if include mixed case in search, assume case-sensitive

-- cursor line
opt.cursorline = true -- highlinght the current cursor line


-- appearance

-- trun on termuicolors for nightfly colorscheme to work
opt.termguicolors = true
opt.background = "dark" -- colorscheme that can be light or dark
opt.signcolumn = "yes"  -- show sign color so that text doesn't shfit

-- backspace
opt.backspace = "indent,eol,start" -- allow backspace on indent, and of line or insert mode start position

-- clipboard
opt.clipboard:append("unnamedplus") -- use system clipboard as default register

-- split windows
opt.splitright = true -- split vertical window to the right`
opt.splitbelow = true -- split vertical window to the bottom`

-- turn off swapfile
opt.swapfile = false

-- hide list char
opt.listchars = { tab = "»·", trail = "·", nbsp = "✦" }
