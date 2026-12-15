-- snacks.nvim — UI utilities, slimmed down for speed.
--
-- Removed vs. the old config:
--   * picker   (fzf-lua is THE picker now)
--   * scroll   (animated smooth scrolling caused jank on Windows Terminal)
--   * scope    (unused)
--   * words    (LSP document highlight already covers reference jumping)
-- Disabled animations in `indent` (static guides render much faster).
return {
	"folke/snacks.nvim",
	priority = 1000,
	lazy = false,

	---@type snacks.Config
	opts = {
		bigfile = { enabled = true },
		dashboard = { enabled = true },
		explorer = { enabled = true },
		-- Images in notes: a popup while the cursor is on the link
		image = {
			enabled = true,
			doc = { inline = false, float = true, max_width = 100, max_height = 30 },
			math = { enabled = false },
			-- ![[image.png]] -> the file in the vault's attachments folder
			resolve = function(file, src)
				local vault = vim.fs.root(file, ".obsidian")
				if not vault or src:find("^%a+://") then
					return
				end
				src = src:gsub("[|#].*$", "")
				local attachments = vault .. "/99.System/Attachments"
				for _, dir in ipairs({ attachments, vault, vim.fs.dirname(file) }) do
					if vim.fn.filereadable(dir .. "/" .. src) == 1 then
						return dir .. "/" .. src
					end
				end
				return vim.fs.find(vim.fs.basename(src), { path = attachments, type = "file" })[1]
			end,
		},
		indent = { enabled = true, animate = { enabled = false } },
		input = { enabled = true }, -- replaces dressing.nvim
		notifier = { enabled = true, timeout = 3000 },
		quickfile = { enabled = true },
		statuscolumn = { enabled = true },
	},

	keys = {
		-- Explorer
		{ "<leader>e", function() Snacks.explorer() end, desc = "File Explorer" },
		{ "<leader>E", function() Snacks.explorer.reveal() end, desc = "File Explorer (current buffer)" },
		-- Zen / zoom / scratch
		{ "<leader>z", function() Snacks.zen() end, desc = "Toggle Zen Mode" },
		{ "<leader>Z", function() Snacks.zen.zoom() end, desc = "Toggle Zoom" },
		{ "<leader>.", function() Snacks.scratch() end, desc = "Toggle Scratch Buffer" },
		{ "<leader>S", function() Snacks.scratch.select() end, desc = "Select Scratch Buffer" },

		-- Buffers / windows
		{ "<leader>bd", function() Snacks.bufdelete() end, desc = "Delete Buffer" },
		{ "<c-/>", function() Snacks.terminal() end, desc = "Toggle Terminal" },
		{ "<c-_>", function() Snacks.terminal() end, desc = "which_key_ignore" },

		-- Git
		{ "<leader>gg", function() Snacks.lazygit() end, desc = "Lazygit" },
		{ "<leader>gB", function() Snacks.gitbrowse() end, desc = "Git Browse", mode = { "n", "v" } },

		-- Notifications
		{ "<leader>un", function() Snacks.notifier.hide() end, desc = "Dismiss All Notifications" },
	},

	config = function(_, opts)
		-- Herdr draws images but needs three workarounds (herdr-app issue #1944):
		-- it can't open images by file path, it reports a window of 0x0 pixels,
		-- and big files (a 3 MB screenshot) leave the popup empty.
		if vim.env.HC_TERMINAL_ID then
			vim.env.SNACKS_SSH = "1" -- send the image data instead of its path
		end
		require("snacks").setup(opts)
		local terminal = require("snacks.image.terminal")
		local get_size = terminal.size
		terminal.size = function()
			local size = get_size()
			if size.cell_width > 0 and size.cell_height > 0 then
				return size
			end
			local w, h = 10, 20 -- cell size Herdr reports when asked directly
			return vim.tbl_extend("force", size, {
				width = size.columns * w,
				height = size.rows * h,
				cell_width = w,
				cell_height = h,
				scale = w / 8,
			})
		end

		-- Send big pictures as a small copy that just fills the popup
		local image = require("snacks.image.image")
		local send = image.send
		function image:send()
			if not vim.env.HC_TERMINAL_ID or self.shrunk or vim.fn.getfsize(self.file) < 500 * 1024 then
				return send(self)
			elseif self.shrinking then
				return
			end
			self.shrinking = true
			local stat = vim.uv.fs_stat(self.file)
			local key = vim.fn.sha256(self.file .. stat.size .. stat.mtime.sec):sub(1, 16)
			local small = Snacks.image.config.cache .. "/" .. key .. "-small.png"
			local function done()
				self.shrunk = true
				if vim.fn.getfsize(small) > 0 then
					self.file = small
				end
				send(self)
			end
			if vim.uv.fs_stat(small) then
				return done()
			end
			local doc = Snacks.image.config.doc
			local box = ("%dx%d>"):format(doc.max_width * 10, doc.max_height * 20)
			vim.system({ "magick", self.file, "-resize", box, "-colors", "256", "png8:" .. small }, {}, vim.schedule_wrap(done))
		end
	end,

	init = function()
		vim.api.nvim_create_autocmd("User", {
			pattern = "VeryLazy",
			callback = function()
				-- Setup some globals for debugging
				_G.dd = function(...) Snacks.debug.inspect(...) end
				_G.bt = function() Snacks.debug.backtrace() end
				vim.print = _G.dd

				-- Toggles
				Snacks.toggle.option("spell", { name = "Spelling" }):map("<leader>us")
				Snacks.toggle.option("wrap", { name = "Wrap" }):map("<leader>uw")
				Snacks.toggle.option("relativenumber", { name = "Relative Number" }):map("<leader>uL")
				Snacks.toggle.diagnostics():map("<leader>ud")
				Snacks.toggle.line_number():map("<leader>ul")
				Snacks.toggle
					.option("conceallevel", { off = 0, on = vim.o.conceallevel > 0 and vim.o.conceallevel or 2 })
					:map("<leader>uc")
				Snacks.toggle.treesitter():map("<leader>uT")
				Snacks.toggle
					.option("background", { off = "light", on = "dark", name = "Dark Background" })
					:map("<leader>ub")
				Snacks.toggle.inlay_hints():map("<leader>uh")
				Snacks.toggle.indent():map("<leader>ug")
			end,
		})
	end,
}
