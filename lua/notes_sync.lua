-- Obsidian Sync status for the statusline and a details popup.
-- Reads the log of `ob sync --continuous` (the obsidian-sync user service),
-- which writes "Fully synced" every 30s, so a quiet log means sync isn't running.
local M = {}

M.state_dir = vim.fn.expand("~/.config/obsidian-headless/sync")
M.quiet_after = 90 -- seconds without a log line before sync counts as stopped

local states = {
	synced = { text = "󰅠 synced", hl = "NotesFooter" },
	syncing = { text = "󰘿 syncing", hl = "DiagnosticInfo" },
	offline = { text = "󰅤 offline", hl = "DiagnosticWarn" },
	stopped = { text = "󰅤 sync stopped", hl = "DiagnosticError" },
}

local logs = {} -- vault path -> log file, or false when this vault isn't synced here

local function log_file(vault)
	if logs[vault] == nil then
		logs[vault] = false
		for _, config in ipairs(vim.fn.glob(M.state_dir .. "/*/config.json", true, true)) do
			local ok, data = pcall(function()
				return vim.json.decode(table.concat(vim.fn.readfile(config), "\n"))
			end)
			if ok and vim.tbl_contains(vim.tbl_values(data), vault) then
				logs[vault] = vim.fs.dirname(config) .. "/sync.log"
			end
		end
	end
	return logs[vault]
end

-- The last `bytes` of the log as { time = "2026-12-15T13:18:22", text = "..." }
local function tail(path, bytes)
	local entries, file = {}, io.open(path, "r")
	if file then
		file:seek("set", math.max(0, file:seek("end") - bytes))
		for line in file:lines() do
			local time, text = line:match("^%[(%d+%-%d+%-%d+T%d+:%d+:%d+)[^%]]*%] (.+)")
			if time then
				entries[#entries + 1] = { time = time, text = text }
			end
		end
		file:close()
	end
	return entries
end

local function state_of(path)
	local stat = vim.uv.fs_stat(path)
	if not stat or os.time() - stat.mtime.sec > M.quiet_after then
		return "stopped"
	end
	local entries = tail(path, 4096)
	local last = entries[#entries] and entries[#entries].text or ""
	if last == "Fully synced" then
		return "synced"
	end
	for _, word in ipairs({ "^Disconnected", "^Connecting", "^Waiting to connect", "^Unable to connect", "error" }) do
		if last:find(word) then
			return "offline"
		end
	end
	return "syncing"
end

local function current_log()
	local vault = vim.b.obsidian_buffer and vim.fs.root(0, ".obsidian")
	return vault and log_file(vault) or nil
end

local cache = { at = -math.huge }

local function current_state()
	local path = current_log()
	if not path then
		return
	end
	if cache.path ~= path or vim.uv.now() - cache.at > 2000 then
		cache = { path = path, at = vim.uv.now(), state = state_of(path) }
	end
	return cache.state
end

-- lualine component: only shown in notes of a synced vault
M.component = {
	function()
		return states[current_state()].text
	end,
	cond = function()
		return current_state() ~= nil
	end,
	color = function()
		return states[current_state() or "synced"].hl
	end,
}

local function local_time(utc)
	local y, mo, d, h, mi, s = utc:match("(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
	local sign, zh, zm = os.date("%z"):match("([+-])(%d%d)(%d%d)")
	local offset = (zh * 3600 + zm * 60) * (sign == "-" and -1 or 1)
	return os.date("%d %b %H:%M:%S", os.time({ year = y, month = mo, day = d, hour = h, min = mi, sec = s }) + offset)
end

-- Popup: the current state and the latest file changes, newest first
function M.details()
	local path = current_log()
	if not path then
		return vim.notify("This file isn't in a synced vault", vim.log.levels.WARN)
	end
	local state, entries = state_of(path), tail(path, 256 * 1024)
	local lines, last_ok, previous = {}, nil, nil
	for i = #entries, 1, -1 do
		local time, text = entries[i].time, entries[i].text
		if text == "Fully synced" then
			last_ok = last_ok or time
		elseif #lines < 12 and not text:find("^%u%l+ing") and not text:find("^Accepted") and not text:find("^[%w ]+: ") then
			text = text:gsub("^Upload complete", "↑"):gsub("^Downloaded", "↓"):gsub("^Connection successful.*", "Connected")
			if text ~= previous then -- several saves of one note in a row count once
				lines[#lines + 1] = ("  %s  %s"):format(local_time(time), text)
				previous = text
			end
		end
	end
	local header = {
		states[state].text .. (last_ok and ("   last full sync " .. local_time(last_ok)) or ""),
		"",
		"Recent activity (↑ sent, ↓ received)",
	}
	if state == "stopped" then
		table.insert(header, 2, "Restart it with: systemctl --user restart obsidian-sync")
	end
	local text = vim.list_extend(header, #lines > 0 and lines or { "  nothing recently" })
	Snacks.win({
		text = text,
		title = " Obsidian Sync ",
		border = "rounded",
		width = 0.6,
		height = #text,
		wo = { wrap = false },
		keys = { q = "close", ["<esc>"] = "close" },
	})
end

return M
