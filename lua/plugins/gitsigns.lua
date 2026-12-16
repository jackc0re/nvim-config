-- gitsigns.nvim — git changes next to the code, one change ("hunk") at a time.
-- Bigger jobs (commits, branches, history) stay in lazygit: <leader>gg
return {
	"lewis6991/gitsigns.nvim",
	event = { "BufReadPre", "BufNewFile" },
	opts = {
		on_attach = function(buf)
			local gs = require("gitsigns")
			local function map(mode, keys, fn, desc)
				vim.keymap.set(mode, keys, fn, { buffer = buf, desc = "Git: " .. desc })
			end
			-- The lines selected in visual mode, instead of the whole change
			local function selected(fn)
				return function()
					fn({ vim.fn.line("."), vim.fn.line("v") })
				end
			end
			map("n", "]h", function() gs.nav_hunk("next") end, "next change")
			map("n", "[h", function() gs.nav_hunk("prev") end, "previous change")
			map("n", "<leader>gp", gs.preview_hunk_inline, "preview change")
			map("n", "<leader>gu", gs.reset_hunk, "undo change")
			map("x", "<leader>gu", selected(gs.reset_hunk), "undo selected lines")
			map("n", "<leader>ga", gs.stage_hunk, "stage change (again to unstage)")
			map("x", "<leader>ga", selected(gs.stage_hunk), "stage selected lines")
			map("n", "<leader>gd", gs.diffthis, "compare file with last staged version")
			map("n", "<leader>gw", function() gs.blame_line({ full = true }) end, "who changed this line")
		end,
	},
}
