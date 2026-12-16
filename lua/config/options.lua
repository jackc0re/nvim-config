-- Indentation: 4 spaces, converted from tabs
vim.opt.expandtab = true
vim.opt.shiftwidth = 4
vim.opt.softtabstop = 4
vim.opt.tabstop = 4
vim.opt.smarttab = true
vim.opt.smartindent = true
vim.opt.autoindent = true

-- Wrap existing lines nicely
vim.opt.breakindent = true

-- Line numbers: absolute + relative
vim.opt.number = true
vim.opt.relativenumber = true

vim.opt.cursorline = true

-- Persist undo history across sessions
vim.opt.undofile = true

-- Mouse support (resizable splits, scrolling)
vim.opt.mouse = "a"

-- Mode is shown by the statusline
vim.opt.showmode = false

-- Case-insensitive search unless \C or a capital letter is used
vim.opt.ignorecase = true
vim.opt.smartcase = true

-- Keep the signcolumn always open (avoids layout shifts from diagnostics)
vim.opt.signcolumn = "yes"

vim.opt.splitright = true
vim.opt.splitbelow = true

-- Show invisible whitespace characters
vim.opt.list = true
vim.opt.listchars = { tab = "» ", trail = "⋅", nbsp = "␣" }

-- Delay before other uses of the word under the cursor light up (default: 4s)
vim.opt.updatetime = 250

-- Context lines around the cursor
vim.opt.scrolloff = 10

-- True colors (required by virtually every modern theme)
vim.opt.termguicolors = true

-- Clipboard: the 'clipboard' option stays empty on purpose. With "unnamedplus"
-- every x, dd and c starts win32yank.exe and waits for it (~40ms), so holding x
-- lags. Instead only yanks are copied to the system (lua/config/autocmds.lua),
-- and <leader>p pastes from it (lua/config/keymaps.lua).

-- WSL: shells opened over ssh (Herdr) don't get the Windows PATH, so Neovim can't
-- find win32yank.exe (clipboard) or explorer.exe (opening web links). Add both folders.
if vim.fn.has("wsl") == 1 then
	for exe, dir in pairs({
		["win32yank.exe"] = "/mnt/c/Program Files/Neovim/bin",
		["explorer.exe"] = "/mnt/c/Windows",
	}) do
		if vim.fn.executable(exe) ~= 1 then
			vim.env.PATH = vim.env.PATH .. ":" .. dir
		end
	end
end

if vim.fn.has("win32") == 1 and vim.fn.executable("win32yank.exe") ~= 1 then
	vim.notify(
		[[
win32yank.exe not found — clipboard operations will be SLOW
(powershell fallback spawns a shell for every yank/paste).
Fix: scoop install win32yank   (or download from github.com/equalsraf/win32yank)]],
		vim.log.levels.WARN
	)
end
