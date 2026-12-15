-- obsidian.nvim — daily notes, templates and links for the RuesLaTete vault
-- Docs: https://github.com/obsidian-nvim/obsidian.nvim  (:Obsidian lists all commands)
-- In a note: <CR> follows a link / toggles a checkbox, <BS> goes back,
-- ]o and [o jump between links. Custom actions live in lua/notes.lua.

-- First existing path wins: a local synced copy, then the Windows drive.
local function vault_path()
	local candidates = {
		"~/vaults/RuesLaTete", -- local copy kept in sync by obsidian-headless
		"/mnt/d/RuesLaTete/RuesLaTete", -- WSL, the Windows app's vault
		"D:/RuesLaTete/RuesLaTete", -- native Windows
		"~/Documents/RuesLaTete", -- Arch
	}
	for _, path in ipairs(candidates) do
		path = vim.fn.expand(path)
		if vim.uv.fs_stat(path .. "/99.System/Templates/Daily Note.md") then
			return path
		end
	end
end

local vault = vault_path()

return {
	"obsidian-nvim/obsidian.nvim",
	version = "*",
	enabled = vault ~= nil,
	ft = "markdown",
	cmd = "Obsidian",
	keys = {
		{ "<leader>ot", "<cmd>Obsidian today<cr>", desc = "Obsidian: today's note" },
		{ "<leader>oy", "<cmd>Obsidian yesterday<cr>", desc = "Obsidian: yesterday's note" },
		{ "<leader>od", "<cmd>Obsidian dailies<cr>", desc = "Obsidian: recent daily notes" },
		{ "<leader>on", "<cmd>Obsidian new_from_template<cr>", desc = "Obsidian: new note from template" },
		{ "<leader>oN", "<cmd>Obsidian new<cr>", desc = "Obsidian: new blank note" },
		{ "<leader>oi", function() require("notes").insert_template() end, desc = "Obsidian: insert template here" },
		{ "<leader>oo", "<cmd>Obsidian quick_switch<cr>", desc = "Obsidian: open note" },
		{ "<leader>os", "<cmd>Obsidian search<cr>", desc = "Obsidian: search text" },
		{ "<leader>ob", "<cmd>Obsidian backlinks<cr>", desc = "Obsidian: backlinks" },
		{ "<leader>ol", "<cmd>Obsidian links<cr>", desc = "Obsidian: links in this note" },
		{ "<leader>ol", ":Obsidian link<cr>", mode = "x", desc = "Obsidian: link selection to a note" },
		{ "<leader>oT", function() require("notes").follow() end, desc = "Obsidian: open link in new tab" },
		{ "<leader>ov", function() require("notes").follow("vsplit") end, desc = "Obsidian: open link in split" },
		{ "<leader>om", function() require("notes").move() end, desc = "Obsidian: move note to folder" },
		{ "<leader>or", "<cmd>Obsidian rename<cr>", desc = "Obsidian: rename note and its links" },
		{ "<leader>oc", function() require("notes_tasks").toggle() end, desc = "Obsidian: toggle checkbox" },
		{ "<leader>op", function() require("notes_preview").preview() end, desc = "Obsidian: preview note in browser" },
		{ "<leader>ou", function() require("notes_tasks").tasks() end, desc = "Obsidian: unfinished tasks (daily notes)" },
		{ "<leader>oU", function() require("notes_tasks").tasks(true) end, desc = "Obsidian: unfinished tasks (all notes)" },
		{ "<leader>oS", function() require("notes_sync").details() end, desc = "Obsidian: sync status" },
		{ "<leader>oP", function() require("notes").paste_image() end, desc = "Obsidian: paste picture from clipboard" },
		{ "<leader>oac", function() require("notes_tasks").carry_over() end, desc = "Obsidian: carry over unfinished tasks to today" },
		{ "<leader>oai", function() require("notes_tasks").capture_thought() end, desc = "Obsidian: add a thought to today's notes" },
		{ "<leader>oaw", function() require("notes_tasks").capture("Work Tasks") end, desc = "Obsidian: add work task for today" },
		{ "<leader>oah", function() require("notes_tasks").capture("Home Tasks") end, desc = "Obsidian: add home task for today" },
		{ "<leader>oan", function() require("notes_tasks").capture("Next Day Tasks") end, desc = "Obsidian: add next-day task" },
	},
	dependencies = { "nvim-lua/plenary.nvim" },
	init = function()
		-- The plugin's file watcher scans every vault folder when the first note opens.
		-- On a Windows drive that froze Neovim for ~7s, and change events don't arrive
		-- there reliably anyway, so replace the module that registers it with a no-op.
		if vault and vim.startswith(vault, "/mnt/") then
			package.preload["obsidian.lsp.handlers.initialized"] = function()
				return function() end
			end
		end
	end,
	opts = {
		legacy_commands = false,
		workspaces = { { name = "RuesLaTete", path = vault } },

		-- Same default as the app's "new notes" folder
		notes_subdir = "01. Source Notes",
		new_notes_location = "notes_subdir",

		-- Filename = the title you type, minus characters Windows rejects
		note_id_func = function(title)
			if title == nil or title == "" then
				return os.date("%Y-%m-%d %H%M%S")
			end
			return vim.trim((title:gsub('[<>:"/\\|?*]', "-"):gsub("%s+", " ")))
		end,

		-- The templates own the frontmatter; never rewrite it on save
		frontmatter = { enabled = false },

		daily_notes = {
			folder = "04.Journal",
			date_format = "YYYY/YYYY-MM-DD",
			template = "Daily Note.md",
			workdays_only = false,
		},

		templates = {
			folder = "99.System/Templates",
			date_format = "YYYY-MM-DD",
			time_format = "HH:mm",
			substitutions = {
				-- In a daily note {{date}} is that note's day (like the app), not always today
				date = function(ctx, format)
					local id = ctx.partial_note and tostring(ctx.partial_note.id) or ""
					local y, m, d = id:match("^(%d%d%d%d)-(%d%d)-(%d%d)$")
					local time = y and os.time({ year = y, month = m, day = d, hour = 12 }) or os.time()
					return require("obsidian.date").format(time, format or "YYYY-MM-DD")
				end,
			},
			-- Template name -> folder the new note goes to (others use notes_subdir)
			customizations = {
				["Zettel"] = { notes_subdir = "02. Zettels" },
				["MOC"] = { notes_subdir = "03.MOC" },
				["Project Note"] = { notes_subdir = "05. Projects" },
				["Weekly Inspiration Log"] = { notes_subdir = "05. Projects/Weekly Motion & Trailer Inspiration" },
				["Weekly UA Creative Log"] = { notes_subdir = "05. Projects" },
			},
		},

		attachments = { folder = "99.System/Attachments" },
		checkbox = { order = { " ", "x" } },
		picker = { name = "fzf-lua" },
		callbacks = {
			enter_note = function()
				require("notes").attach(vim.api.nvim_get_current_buf())
			end,
		},
		footer = {
			format = "{{backlinks}} backlinks  {{words}} words",
			hl_group = "NotesFooter",
			separator = "",
		},
		ui = { enable = false }, -- render-markdown.nvim does the rendering
	},
}
