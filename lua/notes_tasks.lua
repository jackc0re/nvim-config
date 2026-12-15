-- Tasks and quick capture: tick with a done date, add to today's note from
-- anywhere, list what's unfinished and carry it over to today.
-- Keys are set in lua/plugins/obsidian.lua.
local M = {}

local WORK, HOME = "Work Tasks", "Home Tasks"

-- Ticking -------------------------------------------------------------------------

-- Add " ✅ 2026-12-15" to a finished task, like the app's Tasks plugin
local function with_done_date(line)
	if line:find("✅", 1, true) then
		return line
	end
	local text, block_id = line:match("^(.-)(%s%^[%w-]+)%s*$") -- a ^block-id stays last
	return (text or line):gsub("%s+$", "") .. " ✅ " .. os.date("%Y-%m-%d") .. (block_id or "")
end

-- Toggle the checkbox on this line; reopening a task removes its done date
function M.toggle()
	require("obsidian.actions").toggle_checkbox()
	local line = vim.api.nvim_get_current_line()
	local new = line
	if line:match("^%s*[-*+] %[x%]") or line:match("^%s*%d+[.)] %[x%]") then
		new = with_done_date(line)
	else
		new = line:gsub("%s*✅ %d%d%d%d%-%d%d%-%d%d", "")
	end
	if new ~= line then
		vim.api.nvim_set_current_line(new)
	end
end

-- Editing notes in the background -------------------------------------------------

-- Change a note without showing it, and save it. If it's open with unsaved
-- edits, the change is made but saving is left to you.
---@param change fun(buf: integer): boolean? return false if nothing was changed
---@return boolean changed, string? hint
local function edit_note(path, change)
	local open = vim.fn.bufloaded(path) == 1
	local buf = vim.fn.bufadd(path)
	vim.fn.bufload(buf)
	if open then
		vim.cmd.checktime(buf) -- pick up changes that sync made meanwhile
	end
	local unsaved = vim.bo[buf].modified
	local changed = change(buf) ~= false
	if changed and not unsaved then
		vim.api.nvim_buf_call(buf, function()
			vim.cmd("silent write")
		end)
	end
	if not open then
		vim.api.nvim_buf_delete(buf, {})
	end
	return changed, changed and unsaved and ". That note has unsaved changes, so save it yourself" or ""
end

local function todays_path()
	local note = require("obsidian.daily").today()
	if not note:exists() then
		note:write()
	end
	return tostring(note.path)
end

-- Put lines at the end of a section, or add the section if it's missing
local function add_to_section(buf, section, new)
	local lines, last = vim.api.nvim_buf_get_lines(buf, 0, -1, false), nil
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
		new = vim.list_extend({ "", "## " .. section }, new)
		return vim.api.nvim_buf_set_lines(buf, -1, -1, false, new)
	end
	-- The template leaves an empty "- [ ]" or "-" in each section: fill that
	local empty = lines[last]:find("^%- %[ %]%s*$") or lines[last]:find("^%-%s*$")
	vim.api.nvim_buf_set_lines(buf, empty and last - 1 or last, last, false, new)
end

-- Quick capture -------------------------------------------------------------------

local function capture(section, prefix)
	vim.ui.input({ prompt = "Add to " .. section }, function(text)
		text = vim.trim(text or "")
		if text == "" then
			return
		end
		local _, hint = edit_note(todays_path(), function(buf)
			add_to_section(buf, section, { prefix() .. text })
		end)
		vim.notify("Added to " .. section .. hint)
	end)
end

---@param section string heading in the daily note
function M.capture(section)
	capture(section, function()
		return "- [ ] "
	end)
end

-- A thought rather than a task: "- 17:05 text" under Notes
function M.capture_thought()
	capture("Notes", function()
		return os.date("- %H:%M ")
	end)
end

-- Finding tasks -------------------------------------------------------------------

local function tasks_in(file)
	local tasks, number, section = {}, 0, nil
	for line in io.lines(file) do
		number = number + 1
		section = line:match("^## (.*%S)") or section
		local indent, mark, text = line:match("^(%s*)[-*+] %[(.)%] (.*%S)")
		if mark then
			local key = text:gsub("%s*✅ %d%d%d%d%-%d%d%-%d%d", ""):gsub("[%[%]]", ""):lower()
			tasks[#tasks + 1] = {
				file = file,
				line = number,
				section = section,
				indent = #indent:gsub("\t", "    "),
				text = text,
				open = mark == " ",
				key = vim.trim(key),
			}
		end
	end
	-- Unfinished subtasks, so that they can follow their parent
	for i, task in ipairs(tasks) do
		task.children = {}
		for j = i + 1, #tasks do
			if tasks[j].indent <= task.indent or tasks[j].line - tasks[j - 1].line > 1 then
				break
			elseif tasks[j].open then
				table.insert(task.children, tasks[j])
			end
		end
	end
	return tasks
end

-- Unfinished tasks from the daily notes, newest first. Tasks get carried over
-- from day to day, so each one is listed once, as it stands in its latest note:
-- if it's ticked there, the older unticked copies don't count.
local function daily_tasks()
	local files = vim.fs.find(function(name)
		return name:match("^%d%d%d%d%-%d%d%-%d%d%.md$") ~= nil
	end, { path = tostring(Obsidian.dir) .. "/04.Journal", type = "file", limit = math.huge })
	table.sort(files, function(a, b)
		return vim.fs.basename(a) > vim.fs.basename(b)
	end)
	local seen, out, sections = {}, {}, {}
	for _, file in ipairs(files) do
		local here = {}
		for _, task in ipairs(tasks_in(file)) do
			if task.section == WORK or task.section == HOME then
				sections[task.key] = sections[task.key] or task.section
			end
			if not seen[task.key] and task.open and not here[task.key] then
				out[#out + 1] = task
				task.label = vim.fs.basename(file):sub(1, 10)
				here[task.key] = true
			end
			here[task.key] = here[task.key] or false
		end
		for key in pairs(here) do
			seen[key] = true
		end
	end
	-- "Next Day" tasks belong to whichever of work and home they were last under
	for _, task in ipairs(out) do
		task.target = sections[task.key] or WORK
	end
	return out
end

local function other_tasks()
	local vault, tasks = tostring(Obsidian.dir), {}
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
	return tasks
end

-- Pickers -------------------------------------------------------------------------

---@param find fun(): table[] called again whenever the list reloads
---@param opts { title: string, header: string, actions: table<string, any>, label?: fun(task: table): string }
local function pick(find, opts)
	if #find() == 0 then
		return vim.notify("No unfinished tasks")
	end
	local yellow = require("fzf-lua").utils.ansi_codes.yellow
	local by_place = {}
	local function chosen(fn)
		return function(selected)
			fn(vim.tbl_map(function(entry)
				return by_place[entry:match("^(.-:%d+):1:\t")]
			end, selected))
		end
	end
	local actions = { enter = require("fzf-lua.actions").file_edit }
	for key, action in pairs(opts.actions) do
		actions[key] = type(action) == "table" and { fn = chosen(action.fn), reload = true } or chosen(action)
	end
	require("fzf-lua").fzf_exec(function(add)
		for _, task in ipairs(find()) do
			local place = task.file .. ":" .. task.line
			by_place[place] = task
			-- The part before the tab is for jumping and isn't shown
			add(("%s:1:\t%s  %s"):format(place, yellow(opts.label and opts.label(task) or task.label), task.text))
		end
		add()
	end, {
		prompt = "> ",
		previewer = "builtin",
		actions = actions,
		fzf_opts = { ["--delimiter"] = "\t", ["--with-nth"] = "2", ["--multi"] = true, ["--header"] = opts.header },
		winopts = { title = opts.title, preview = { layout = "vertical", vertical = "down:40%" } },
	})
end

-- Tick tasks in their notes
function M.finish(tasks)
	local done, hints, last = 0, "", nil
	for _, task in ipairs(tasks) do
		if task.text:find("🔁", 1, true) then
			vim.notify("Repeating task, tick it in the app so the next one is made:\n" .. task.text, vim.log.levels.WARN)
		else
			local changed, hint = edit_note(task.file, function(buf)
				local line = vim.api.nvim_buf_get_lines(buf, task.line - 1, task.line, false)[1] or ""
				if line:match("^%s*[-*+] %[ %] (.*%S)") ~= task.text then
					return false -- the note changed since the list was made
				end
				line = with_done_date((line:gsub("%[ %]", "[x]", 1)))
				vim.api.nvim_buf_set_lines(buf, task.line - 1, task.line, false, { line })
			end)
			if changed then
				done, hints, last = done + 1, hint ~= "" and hint or hints, task.text
			else
				vim.notify("That note just changed, try again:\n" .. task.text, vim.log.levels.WARN)
			end
		end
	end
	if done > 0 then
		vim.notify((done == 1 and "Finished: " .. last or ("Finished %d tasks"):format(done)) .. hints)
	end
end

-- Pick from unfinished tasks: jump to one, or tick them right there
---@param everywhere? boolean all notes instead of just the daily ones
function M.tasks(everywhere)
	pick(function()
		return everywhere and vim.list_extend(daily_tasks(), other_tasks()) or daily_tasks()
	end, {
		title = everywhere and " Unfinished tasks: all notes " or " Unfinished tasks: daily notes ",
		header = "Enter: open | Ctrl-x: done | Tab: select several",
		actions = { ["ctrl-x"] = { fn = M.finish } },
	})
end

-- Copy tasks, with their unfinished subtasks, to today's note. The old notes
-- keep theirs, as a record of that day.
---@param section? string instead of each task's own section
function M.carry(tasks, section)
	local lists, taken, count = { [WORK] = {}, [HOME] = {} }, {}, 0
	for _, task in ipairs(tasks) do
		for _, child in ipairs(task.children) do
			taken[child.key] = true -- comes along with its parent
		end
	end
	for _, task in ipairs(tasks) do
		if not taken[task.key] then
			local list = lists[section or task.target]
			list[#list + 1] = "- [ ] " .. task.text
			for _, child in ipairs(task.children) do
				local depth = math.max(1, math.floor((child.indent - task.indent) / 4 + 0.5))
				list[#list + 1] = ("\t"):rep(depth) .. "- [ ] " .. child.text
			end
			count = count + 1
		end
	end
	local _, hint = edit_note(todays_path(), function(buf)
		for _, name in ipairs({ WORK, HOME }) do
			if #lists[name] > 0 then
				add_to_section(buf, name, lists[name])
			end
		end
	end)
	vim.notify(("Carried over %d task%s to today"):format(count, count == 1 and "" or "s") .. hint)
end

function M.carry_over()
	local today = os.date("%Y-%m-%d")
	pick(function()
		return vim.tbl_filter(function(task)
			return task.label ~= today
		end, daily_tasks())
	end, {
		title = " Carry over to today ",
		header = "Enter: add to the section shown | Alt-w: to Work | Alt-h: to Home | Tab: select several",
		label = function(task)
			return task.label .. "  " .. (task.target == HOME and "Home" or "Work")
		end,
		actions = {
			["enter"] = function(tasks) M.carry(tasks) end,
			["alt-w"] = function(tasks) M.carry(tasks, WORK) end,
			["alt-h"] = function(tasks) M.carry(tasks, HOME) end,
		},
	})
end

return M
