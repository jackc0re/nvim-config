-- render-markdown.nvim — calm, minimal Markdown rendering.
-- Layout is here; colors are the "Markdown notes" section of lua/jackc0re/theme.lua.
-- The line under the cursor always shows the raw text. :RenderMarkdown toggle
-- turns rendering off, <leader>z shows the note in a centered column.

local query

-- Extra marks: dim the properties block, and give a heading some air when the
-- line above it isn't blank. Screen only, the file is never changed.
local function extras(ctx)
	query = query or vim.treesitter.query.parse("markdown", "(minus_metadata) @meta (atx_heading) @heading")
	local marks = {}
	for id, node in query:iter_captures(ctx.root, ctx.buf) do
		local row, _, end_row = node:range()
		if query.captures[id] == "meta" then
			marks[#marks + 1] = {
				conceal = false,
				start_row = row,
				start_col = 0,
				opts = { end_row = end_row, end_col = 0, hl_group = "NotesProperties", priority = 200 },
			}
		elseif row > 0 and vim.api.nvim_buf_get_lines(ctx.buf, row - 1, row, false)[1]:find("%S") then
			marks[#marks + 1] = {
				conceal = "virtual_lines",
				start_row = row,
				start_col = 0,
				opts = { virt_lines = { { { "" } } }, virt_lines_above = true },
			}
		end
	end
	return marks
end

return {
	"MeanderingProgrammer/render-markdown.nvim",
	ft = { "markdown" },
	dependencies = {
		"nvim-treesitter/nvim-treesitter", -- parsers: markdown, markdown_inline (already ensured)
	},
	init = function()
		vim.api.nvim_create_autocmd("BufWinEnter", {
			group = vim.api.nvim_create_augroup("markdown-calm", { clear = true }),
			pattern = "*.md",
			callback = function(ev)
				vim.b[ev.buf].snacks_indent = false -- no indent guides in prose
				vim.opt_local.cursorlineopt = "number"
				vim.opt_local.linebreak = true -- wrap at words
				vim.opt_local.list = false
			end,
		})
	end,
	opts = function()
		-- Links are marked by color alone, so blank every per-site icon
		local no_icons = {}
		for name in pairs(require("render-markdown.settings").link.default.custom) do
			no_icons[name] = { icon = "" }
		end

		return {
			sign = { enabled = false },
			heading = { position = "inline", icons = { "" }, backgrounds = {} },
			bullet = { icons = { "•", "◦" } },
			checkbox = {
				right_pad = 0,
				checked = { scope_highlight = "NotesTaskDone" },
			},
			dash = {
				width = function(ctx)
					return math.min(ctx.width, 60)
				end,
			},
			code = {
				width = "block",
				min_width = 60,
				left_pad = 2,
				right_pad = 2,
				position = "right",
				language_icon = false,
				language_border = " ",
				highlight_language = "RenderMarkdownCodeInfo",
			},
			quote = { icon = "▎", repeat_linebreak = true },
			link = { image = "", email = "", hyperlink = "", wiki = { icon = "" }, custom = no_icons },
			-- 2, not 3: level 3 would also hide the "_" that our highlight query puts back
			win_options = { conceallevel = { rendered = 2 } },
			latex = { enabled = false }, -- needs a parser and tools that aren't installed
			yaml = { enabled = false },
			custom_handlers = { markdown = { extends = true, parse = extras } },
		}
	end,
}
