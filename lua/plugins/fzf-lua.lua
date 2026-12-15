-- fzf-lua — THE picker (snacks.picker was removed to end the keymap conflicts)
--
-- Requires on PATH: fzf (binary) and ripgrep (for grep/live_grep)
--   scoop install fzf ripgrep
return {
	"ibhagwan/fzf-lua",
	dependencies = { "echasnovski/mini.icons" },
	opts = function()
		-- Every file already opens as a tab, so ctrl-t does the same as enter
		return { actions = { files = { true, ["ctrl-t"] = require("fzf-lua.actions").file_edit } } }
	end,
	keys = {
		{ "<leader>ff", function() require("fzf-lua").files() end, desc = "Find Files in project directory" },
		{ "<leader>fg", function() require("fzf-lua").live_grep() end, desc = "Live grep in project directory" },
		{ "<leader>fc", function() require("fzf-lua").files({ cwd = vim.fn.stdpath("config") }) end, desc = "Find in neovim configuration" },
		{ "<leader>fh", function() require("fzf-lua").helptags() end, desc = "[F]ind [H]elp" },
		{ "<leader>fk", function() require("fzf-lua").keymaps() end, desc = "[F]ind [K]eymaps" },
		{ "<leader>fb", function() require("fzf-lua").builtin() end, desc = "[F]ind [B]uiltin FZF" },
		{ "<leader>fw", function() require("fzf-lua").grep_cword() end, desc = "[F]ind current [W]ord" },
		{ "<leader>fW", function() require("fzf-lua").grep_cWORD() end, desc = "[F]ind current [W]ORD" },
		{ "<leader>fd", function() require("fzf-lua").diagnostics_document() end, desc = "[F]ind [D]iagnostics" },
		{ "<leader>fr", function() require("fzf-lua").resume() end, desc = "[F]ind [R]esume" },
		{ "<leader>fo", function() require("fzf-lua").oldfiles() end, desc = "[F]ind [O]ld Files" },
		{ "<leader><leader>", function() require("fzf-lua").buffers() end, desc = "[,] Find existing buffers" },
		{ "<leader>/", function() require("fzf-lua").lgrep_curbuf() end, desc = "[/] Live grep the current buffer" },
		-- git
		{ "<leader>gs", function() require("fzf-lua").git_status() end, desc = "Git Status" },
		{ "<leader>gb", function() require("fzf-lua").git_branches() end, desc = "Git Branches" },
		{ "<leader>gl", function() require("fzf-lua").git_commits() end, desc = "Git Commits" },
	},
}
