-- Tab bar at the top: every open file is a tab, like in a browser or Obsidian.
-- (Vim's own "tabs" are whole window layouts; this config doesn't use them.)
local keys = {
	{ "L", "<cmd>BufferLineCycleNext<cr>", desc = "Next tab" },
	{ "H", "<cmd>BufferLineCyclePrev<cr>", desc = "Previous tab" },
	{ "<leader>x", function() Snacks.bufdelete() end, desc = "Close tab" },
	{ "<leader>X", "<cmd>BufferLineCloseOthers<cr>", desc = "Close all other tabs" },
	{ "<leader>to", "<cmd>enew<cr>", desc = "New empty tab" },
	{ "<leader>tn", "<cmd>BufferLineCycleNext<cr>", desc = "Next tab" },
	{ "<leader>tp", "<cmd>BufferLineCyclePrev<cr>", desc = "Previous tab" },
	{ "<leader>tx", function() Snacks.bufdelete() end, desc = "Close tab" },
}
for i = 1, 9 do
	keys[#keys + 1] = { "<leader>" .. i, ("<cmd>BufferLineGoToBuffer %d<cr>"):format(i), desc = "Go to tab " .. i }
end

return {
	"akinsho/bufferline.nvim",
	version = "*",
	dependencies = { "nvim-tree/nvim-web-devicons" },
	event = "UIEnter",
	keys = keys,
	opts = function()
		local p = require("jackc0re.palette")
		local other, current = { fg = p.fg_disabled }, { fg = p.fg_accent, bold = true, italic = false }
		return {
			-- The tab you're on is amber, the rest are dimmed
			highlights = {
				background = other,
				numbers = other,
				close_button = other,
				buffer_visible = other,
				numbers_visible = other,
				buffer_selected = current,
				numbers_selected = current,
			},
			options = {
				mode = "buffers",
				numbers = "ordinal", -- the number to press after <leader>
				separator_style = "slant",
				close_command = function(buf) Snacks.bufdelete(buf) end,
				offsets = { { filetype = "snacks_layout_box" } }, -- don't draw over the file explorer
			},
		}
	end,
}
