-- Extra note actions on top of obsidian.nvim: follow links with a way back,
-- move a note to another folder, insert a template into an existing note,
-- paste pictures. Tasks and quick capture are in lua/notes_tasks.lua.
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

-- Images ------------------------------------------------------------------------

-- Save the picture on the Windows clipboard to the attachments folder and link
-- it at the cursor, named the way the app does it.
function M.paste_image()
	if not in_note() then
		return
	end
	local name = os.date("Pasted image %Y%m%d%H%M%S.png")
	local dir = root() .. "/99.System/Attachments"
	vim.fn.mkdir(dir, "p")
	local windows_path = vim.trim(vim.fn.system({ "/bin/wslpath", "-w", dir })) .. "\\" .. name
	local script = ([[
		$ErrorActionPreference = "Stop"
		Add-Type -AssemblyName System.Windows.Forms, System.Drawing
		$image = [Windows.Forms.Clipboard]::GetImage()
		if ($null -eq $image) { exit 3 }
		$image.Save('%s', [System.Drawing.Imaging.ImageFormat]::Png)
	]]):format((windows_path:gsub("'", "''")))

	-- Starting PowerShell takes a second or two; remember the spot meanwhile
	local buf, ns = vim.api.nvim_get_current_buf(), vim.api.nvim_create_namespace("notes_paste")
	local row = vim.api.nvim_win_get_cursor(0)[1] - 1
	local mark = vim.api.nvim_buf_set_extmark(buf, ns, row, 0, {})
	vim.system({
		"/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe",
		"-NoProfile", "-STA", "-Command", script,
	}, { text = true }, vim.schedule_wrap(function(result)
		if result.code == 3 then
			return vim.notify("No picture on the clipboard. Take a screenshot first (Win+Shift+S)", vim.log.levels.WARN)
		elseif result.code ~= 0 or not vim.uv.fs_stat(dir .. "/" .. name) then
			return vim.notify("Pasting the picture failed:\n" .. vim.trim(result.stderr), vim.log.levels.ERROR)
		elseif not vim.api.nvim_buf_is_valid(buf) then
			return vim.notify("Saved as " .. name .. ", but the note was closed before it could be linked")
		end
		row = vim.api.nvim_buf_get_extmark_by_id(buf, ns, mark, {})[1]
		vim.api.nvim_buf_del_extmark(buf, ns, mark)
		local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
		local link = ("![[%s]]"):format(name)
		if line:find("%S") and not line:find("^%s*[-*+]%s*$") then
			vim.api.nvim_buf_set_lines(buf, row + 1, row + 1, false, { link })
		else -- an empty line or bullet
			vim.api.nvim_buf_set_lines(buf, row, row + 1, false, { (line:match("^%s*[-*+]") or "") .. (line:find("%S") and " " or "") .. link })
		end
		vim.notify("Saved " .. name)
	end))
end

-- Buffer-local keys, called for every vault note ----------------------------------

function M.attach(buf)
	vim.keymap.set("n", "<CR>", function()
		if require("obsidian.api").cursor_link() then
			return "<cmd>lua require('notes').follow()<cr>"
		end
		local action = require("obsidian.actions").smart_action()
		return action:find("toggle_checkbox") and "<cmd>lua require('notes_tasks').toggle()<cr>" or action
	end, { buffer = buf, expr = true, desc = "Obsidian: follow link / toggle checkbox" })
	vim.keymap.set("n", "<BS>", M.back, { buffer = buf, desc = "Obsidian: back to previous note" })
end

return M
