-- which-key — keymap discovery popup
return {
	"folke/which-key.nvim",
	event = "VeryLazy",
	opts = {
		spec = {
			{ "<leader>b", group = "buffer" },
			{ "<leader>c", group = "code" },
			{ "<leader>d", group = "document" },
			{ "<leader>f", group = "find" },
			{ "<leader>g", group = "git" },
			{ "<leader>o", group = "obsidian" },
			{ "<leader>oa", group = "add to today" },
			{ "<leader>q", group = "session" },
			{ "<leader>t", group = "tabs / tv" },
			{ "<leader>u", group = "toggle" },
			{ "<leader>w", group = "window" },
		},
	},
	keys = {
		{
			"<leader>?",
			function()
				require("which-key").show({ global = false })
			end,
			desc = "Buffer Local Keymaps (which-key)",
		},
	},
}
