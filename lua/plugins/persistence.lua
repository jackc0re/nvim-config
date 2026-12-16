-- persistence.nvim — reopen a folder's tabs and splits where you left off.
-- Saved on exit, per folder and git branch. Only restored when you ask.
return {
	"folke/persistence.nvim",
	event = "BufReadPre",
	keys = {
		{ "<leader>qs", function() require("persistence").load() end, desc = "Session: restore this folder's" },
		{ "<leader>ql", function() require("persistence").load({ last = true }) end, desc = "Session: restore the last one" },
		{ "<leader>qp", function() require("persistence").select() end, desc = "Session: pick one" },
		{ "<leader>qd", function() require("persistence").stop() end, desc = "Session: don't save this one" },
	},
	opts = {},
	init = function()
		vim.opt.sessionoptions = { "buffers", "curdir", "folds", "tabpages", "winsize", "skiprtp" }
		-- The file explorer can't be restored, so close it before saving
		vim.api.nvim_create_autocmd("User", {
			pattern = "PersistenceSavePre",
			callback = function()
				for _, explorer in ipairs(Snacks.picker.get({ source = "explorer" })) do
					explorer:close()
				end
			end,
		})
	end,
}
