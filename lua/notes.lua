-- Extra note actions on top of obsidian.nvim: follow links with a way back,
-- move a note to another folder, insert a template into an existing note,
-- tick tasks with a done date, add tasks to today's note from anywhere.
-- Keys are set in lua/plugins/obsidian.lua.
local M = {}

local function root()
	return tostring(Obsidian.dir)
end

local function in_note()
	if vim.b.obsidian_buffer then
		return true
	end
	vim.notify("Not in a vault note", vim.log.levels.WARN)
	return false
end

-- Follow / back ---------------------------------------------------------------

local trail = {} -- places links were followed from, newest last

---@param cmd? string "edit" (default) or "vsplit"
function M.follow(cmd)
	if not require("obsidian.api").cursor_link() then
		vim.notify("No link under the cursor", vim.log.levels.WARN)
		return
	end
	trail[#trail + 1] = {
		win = vim.api.nvim_get_current_win(),
		buf = vim.api.nvim_get_current_buf(),
		pos = vim.api.nvim_win_get_cursor(0),
	}
	require("obsidian.actions").follow_link(nil, { open_strategy = cmd or "edit" })
end

-- Return to the note (and split) the last link was followed from.
function M.back()
	while #trail > 0 do
		local from = table.remove(trail)
		local here = vim.api.nvim_get_current_buf() == from.buf
			and vim.deep_equal(vim.api.nvim_win_get_cursor(0), from.pos)
		if vim.api.nvim_buf_is_valid(from.buf) and not here then
			if vim.api.nvim_win_is_valid(from.win) then
				vim.api.nvim_set_current_win(from.win)
			end
			vim.cmd.buffer(from.buf)
			pcall(vim.api.nvim_win_set_cursor, 0, from.pos)
			return
		end
	end
	vim.notify("No earlier note to go back to")
end

-- Move ------------------------------------------------------------------------

-- Rewrite links that spell out the old folder ([[old folder/Note]]).
local function update_links(old, new)
	local note = require("obsidian.note").from_file(new)
	local opts = { old_path = old, new_path = new, include_file_rename = false, include_stem_refs = false, dir = root() }
	note:build_rename_edit(vim.fn.fnamemodify(new, ":t:r"), opts, function(edit, meta)
		if not edit or not meta or meta.count == 0 then
			return
		end
		-- Save the notes we changed, except ones with your own unsaved edits
		local clean = {}
		for path in pairs(meta.path_lookup) do
			local buf = vim.fn.bufadd(tostring(path))
			vim.fn.bufload(buf)
			if not vim.bo[buf].modified then
				clean[#clean + 1] = buf
			end
		end
		vim.lsp.util.apply_workspace_edit(edit, "utf-8")
		for _, buf in ipairs(clean) do
			vim.api.nvim_buf_call(buf, function()
				vim.cmd("silent update")
			end)
		end
		vim.notify(("Updated %d link(s) to the moved note"):format(meta.count))
	end)
end

---@param folder string path relative to the vault, created if missing
function M.move_to(folder)
	local buf = vim.api.nvim_get_current_buf()
	local old = vim.api.nvim_buf_get_name(buf)
	local dir = vim.fs.normalize(root() .. "/" .. folder)
	local new = dir .. "/" .. vim.fs.basename(old)
	if new == old then
		return vim.notify("The note is already in that folder")
	end
	if vim.uv.fs_stat(new) then
		return vim.notify("A note with that name already exists in " .. folder, vim.log.levels.ERROR)
	end
	vim.cmd("silent update")
	vim.fn.mkdir(dir, "p")
	local ok, err = vim.uv.fs_rename(old, new)
	if not ok then
		return vim.notify("Move failed: " .. tostring(err), vim.log.levels.ERROR)
	end
	vim.api.nvim_buf_set_name(buf, new)
	vim.cmd("silent write!") -- tie the buffer to the new file
	vim.notify("Moved to " .. folder)
	update_links(old, new)
end

function M.move()
	if not in_note() then
		return
	end
	local folders = {}
	for path, kind in
		vim.fs.dir(root(), {
			depth = math.huge,
			skip = function(p)
				return not vim.startswith(vim.fs.basename(p), ".")
			end,
		})
	do
		if kind == "directory" and not vim.startswith(vim.fs.basename(path), ".") then
			folders[#folders + 1] = path
		end
	end
	table.sort(folders)
	require("fzf-lua").fzf_exec(folders, {
		prompt = "Move to> ",
		winopts = { title = " Enter: move here | Ctrl-n: create the typed folder ", height = 0.5, width = 0.6 },
		actions = {
			["default"] = function(selected)
				if selected[1] then
					M.move_to(selected[1])
				end
			end,
			["ctrl-n"] = function(_, opts)
				local name = vim.trim(opts.last_query or "")
				if name == "" or name:find("..", 1, true) then
					return vim.notify("Type a folder name first", vim.log.levels.WARN)
				end
				M.move_to(name)
			end,
		},
	})
end

-- Templates ---------------------------------------------------------------------

-- Insert at the cursor. If the note already has properties, the template's are
-- left out so the note never ends up with two property blocks.
---@param path string
function M.insert_template_file(path)
	local buf = vim.api.nvim_get_current_buf()
	local ctx = {
		type = "insert_template",
		template_name = path,
		partial_note = require("obsidian.note").from_buffer(buf),
	}
	local text = table.concat(vim.fn.readfile(path), "\n"):gsub("\r", "")
	local lines = vim.split(require("obsidian.templates").substitute_template_variables(text, ctx), "\n")

	local props = {}
	if lines[1] == "---" then
		for i = 2, #lines do
			if lines[i] == "---" then
				props = vim.list_slice(lines, 1, i)
				lines = vim.list_slice(lines, i + 1)
				break
			end
		end
	end

	local row = vim.api.nvim_win_get_cursor(0)[1]
	local first = vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
	local on_blank = vim.api.nvim_get_current_line() == ""
	vim.api.nvim_buf_set_lines(buf, on_blank and row - 1 or row, row, false, lines)
	if first ~= "---" then
		vim.api.nvim_buf_set_lines(buf, 0, 0, false, props)
	end
end

function M.insert_template()
	if not in_note() then
		return
	end
	local dir = root() .. "/" .. Obsidian.opts.templates.folder
	require("fzf-lua").files({
		cwd = dir,
		prompt = "Insert template> ",
		actions = {
			["default"] = function(selected, opts)
				if selected[1] then
					M.insert_template_file(require("fzf-lua").path.entry_to_file(selected[1], opts).path)
				end
			end,
		},
	})
end

-- Tasks -------------------------------------------------------------------------

-- Toggle the checkbox on this line. Like the app's Tasks plugin, finishing a
-- task adds " ✅ 2026-12-15" and reopening it removes that again.
function M.toggle()
	require("obsidian.actions").toggle_checkbox()
	local line = vim.api.nvim_get_current_line()
	local done = line:match("^%s*[-*+] %[x%]") or line:match("^%s*%d+[.)] %[x%]")
	local new = line
	if done and not line:find("✅", 1, true) then
		local text, block_id = line:match("^(.-)(%s%^[%w-]+)%s*$") -- a ^block-id stays last
		new = vim.trim((text or line):gsub("^%s+", "")) .. " ✅ " .. os.date("%Y-%m-%d") .. (block_id or "")
		new = line:match("^%s*") .. new
	elseif not done then
		new = line:gsub("%s*✅ %d%d%d%d%-%d%d%-%d%d", "")
	end
	if new ~= line then
		vim.api.nvim_set_current_line(new)
	end
end

-- Put a task at the end of a section, or add the section if it's missing.
---@param lines string[]
---@return integer start, integer stop, string[] replacement (for nvim_buf_set_lines)
local function place_task(lines, section, task)
	local last
	for i, line in ipairs(lines) do
		if last then
			if line:find("^#+%s") or line:find("^%-%-%-+%s*$") then
				break
			elseif line:find("%S") then
				last = i
			end
		elseif vim.trim(line) == "## " .. section then
			last = i
		end
	end
	if not last then
		return #lines, #lines, { "", "## " .. section, task }
	elseif lines[last]:find("^%- %[ %]%s*$") then
		return last - 1, last, { task } -- fill the template's empty checkbox
	end
	return last, last, { task }
end

---@param section string heading in the daily note
function M.capture(section)
	vim.ui.input({ prompt = "Add to " .. section }, function(text)
		text = vim.trim(text or "")
		if text == "" then
			return
		end
		local note = require("obsidian.daily").today()
		if not note:exists() then
			note:write()
		end
		local path = tostring(note.path)
		local open = vim.fn.bufloaded(path) == 1
		local buf = vim.fn.bufadd(path)
		vim.fn.bufload(buf)
		if open then
			vim.cmd.checktime(buf) -- pick up changes that sync made meanwhile
		end
		local unsaved = vim.bo[buf].modified
		local start, stop, new = place_task(vim.api.nvim_buf_get_lines(buf, 0, -1, false), section, "- [ ] " .. text)
		vim.api.nvim_buf_set_lines(buf, start, stop, false, new)
		if unsaved then
			return vim.notify("Added to " .. section .. ". Today's note has unsaved changes, so save it yourself")
		end
		vim.api.nvim_buf_call(buf, function()
			vim.cmd("silent write")
		end)
		if not open then
			vim.api.nvim_buf_delete(buf, {})
		end
		vim.notify("Added to " .. section)
	end)
end

local function tasks_in(file)
	local tasks, number = {}, 0
	for line in io.lines(file) do
		number = number + 1
		local mark, text = line:match("^%s*[-*+] %[(.)%] (.*%S)")
		if mark then
			local key = text:gsub("%s*✅ %d%d%d%d%-%d%d%-%d%d", ""):gsub("[%[%]]", ""):lower()
			tasks[#tasks + 1] = { file = file, line = number, text = text, open = mark == " ", key = vim.trim(key) }
		end
	end
	return tasks
end

-- Unfinished tasks from the daily notes, newest first. Tasks get carried over
-- from day to day, so each one is listed once, as it stands in its latest note:
-- if it's ticked there, the older unticked copies don't count.
local function daily_tasks(journal)
	local files = vim.fs.find(function(name)
		return name:match("^%d%d%d%d%-%d%d%-%d%d%.md$") ~= nil
	end, { path = journal, type = "file", limit = math.huge })
	table.sort(files, function(a, b)
		return vim.fs.basename(a) > vim.fs.basename(b)
	end)
	local seen, out = {}, {}
	for _, file in ipairs(files) do
		local today = {}
		for _, task in ipairs(tasks_in(file)) do
			if not seen[task.key] and task.open and not today[task.key] then
				out[#out + 1] = task
				task.label = vim.fs.basename(file):sub(1, 10)
				today[task.key] = true
			end
			today[task.key] = today[task.key] or false
		end
		for key in pairs(today) do
			seen[key] = true
		end
	end
	return out
end

-- Pick from unfinished tasks and jump to the one chosen
---@param everywhere? boolean all notes instead of just the daily ones
function M.tasks(everywhere)
	local vault = tostring(Obsidian.dir)
	local tasks = daily_tasks(vault .. "/04.Journal")
	if everywhere then
		-- Run inside the vault: the folders to skip are relative to it
		local found = vim.system({
			"rg", "--files-with-matches", "--sort=path", "-g", "*.md",
			"-g", "!04.Journal/**", "-g", "!98.Agent/backups/**", "-g", "!99.System/**",
			[[^\s*[-*+] \[ \] \S]], ".",
		}, { cwd = vault, text = true }):wait()
		for file in found.stdout:gmatch("[^\n]+") do
			file = vim.fs.normalize(vault .. "/" .. file)
			for _, task in ipairs(tasks_in(file)) do
				if task.open then
					task.label = vim.fn.fnamemodify(file, ":t:r")
					tasks[#tasks + 1] = task
				end
			end
		end
	end
	if #tasks == 0 then
		return vim.notify("No unfinished tasks")
	end
	local utils, actions = require("fzf-lua").utils, require("fzf-lua.actions")
	require("fzf-lua").fzf_exec(vim.tbl_map(function(task)
		-- The part before the tab is for jumping and isn't shown
		return ("%s:%d:1:\t%s  %s"):format(task.file, task.line, utils.ansi_codes.yellow(task.label), task.text)
	end, tasks), {
		prompt = "> ",
		previewer = "builtin",
		actions = { enter = actions.file_edit },
		fzf_opts = { ["--delimiter"] = "\t", ["--with-nth"] = "2", ["--no-multi"] = true },
		winopts = {
			title = everywhere and " Unfinished tasks: all notes " or " Unfinished tasks: daily notes ",
			preview = { layout = "vertical", vertical = "down:40%" },
		},
	})
end

-- Buffer-local keys, called for every vault note ----------------------------------

function M.attach(buf)
	vim.keymap.set("n", "<CR>", function()
		if require("obsidian.api").cursor_link() then
			return "<cmd>lua require('notes').follow()<cr>"
		end
		local action = require("obsidian.actions").smart_action()
		return action:find("toggle_checkbox") and "<cmd>lua require('notes').toggle()<cr>" or action
	end, { buffer = buf, expr = true, desc = "Obsidian: follow link / toggle checkbox" })
	vim.keymap.set("n", "<BS>", M.back, { buffer = buf, desc = "Obsidian: back to previous note" })
end

return M
