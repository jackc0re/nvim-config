-- Open the current note as a web page, for comfortable reading.
-- Neovim serves the pages itself, to this computer only, and pandoc makes each
-- one when it's asked for. So links between notes work, and refreshing a page
-- shows the latest text. The pages are gone once Neovim is closed.
-- Look: preview/template.html. Obsidian syntax: preview/filter.lua.
local M = {}

local dir = vim.fn.stdpath("config") .. "/preview"

-- Plain CommonMark plus what Obsidian supports
local format = "commonmark_x+wikilinks_title_after_pipe+autolink_bare_uris"
	.. "-alerts-attributes-bracketed_spans-definition_lists-fenced_divs-raw_attribute"
	.. "-subscript-superscript-yaml_metadata_block-smart"

-- Drop the frontmatter and %%comments%%, turn ==text== into <mark>; code is left alone
local function prepare(lines)
	local out, fence, first = {}, nil, 1
	if lines[1] == "---" then
		for i = 2, #lines do
			if lines[i] == "---" then
				first = i + 1
				break
			end
		end
	end
	for i = first, #lines do
		local line = lines[i]
		local ticks = line:match("^[%s>]*(```+)") or line:match("^[%s>]*(~~~+)")
		if fence then
			if ticks and ticks:sub(1, #fence) == fence then
				fence = nil
			end
		elseif ticks then
			fence = ticks
		else
			local parts = vim.split(line, "`", { plain = true })
			for p = 1, #parts, 2 do -- every second part is inline code
				parts[p] = parts[p]:gsub("%%%%.-%%%%", ""):gsub("==([^=%s][^=]*)==", "<mark>%1</mark>")
			end
			line = table.concat(parts, "`")
		end
		out[#out + 1] = line
	end
	return out
end

-- Every file in the vault by lower-case name and by path, since links use either
local function index(vault)
	local files = {}
	local list = vim.system({ "rg", "--files", "--sort=path" }, { cwd = vault, text = true }):wait().stdout or ""
	for path in list:gmatch("[^\n]+") do
		local lower = vim.fn.tolower(path)
		files[lower] = { path }
		local name = vim.fs.basename(lower)
		if name ~= lower then
			files[name] = files[name] or {}
			table.insert(files[name], path)
		end
	end
	return files
end

-- Resolve a link the way Obsidian does: full path, else by name, nearest first
local function resolve(files, target, folder)
	target = vim.fn.tolower(target)
	local found = files[vim.fs.normalize(vim.fn.tolower(folder) .. "/" .. target)] or files[target]
	if not found then -- [[Folder/Note]] may leave out the folders above it
		for _, path in ipairs(files[vim.fs.basename(target)] or {}) do
			if vim.endswith(vim.fn.tolower(path), "/" .. target) then
				return path
			end
		end
		return
	end
	for _, path in ipairs(found) do
		if vim.fs.dirname(path) == folder then
			return path
		end
	end
	return found[1]
end

-- What the links and images in a note point to, for the filter
local function find_targets(lines, vault, note)
	local images, links = vim.empty_dict(), vim.empty_dict()
	local files, folder = index(vault), vim.fs.dirname(note)
	for _, line in ipairs(lines) do
		for target in line:gmatch("%[%[([^%]|#]+)") do
			target = target:gsub("\\$", "") -- "\|" inside tables
			local path = resolve(files, target .. ".md", folder)
			if path then
				links[target] = path
			else
				path = resolve(files, target, folder)
				if path and path:sub(-3) == ".md" then
					links[target] = path
				elseif path then
					images[target] = vault .. "/" .. path
				end
			end
		end
		for target in line:gmatch("%]%(<?([^)>#]+%.md)") do -- [text](Note.md)
			links[target] = resolve(files, vim.uri_decode(target), folder)
		end
	end
	return images, links
end

local function encode(path)
	return (vim.uri_encode(path, "rfc2396"):gsub("%%2[fF]", "/"))
end

---@param done fun(html?: string, err?: string)
local function render(vault, note, token, done)
	local file = vault .. "/" .. note
	-- Prefer what's open in Neovim, it may have unsaved edits
	local lines
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.api.nvim_buf_is_loaded(buf) and vim.api.nvim_buf_get_name(buf) == file then
			lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
		end
	end
	lines = lines or vim.split((table.concat(vim.fn.readfile(file), "\n"):gsub("\r", "")), "\n")
	lines = prepare(lines)
	local images, links = find_targets(lines, vault, note)
	for target, path in pairs(links) do
		links[target] = ("/%s/%s"):format(token, encode(path))
	end

	local title = vim.fn.fnamemodify(note, ":t:r")
	local cmd = vim.fn.executable("pandoc") == 1 and { "pandoc" }
		or { "nix", "shell", "nixpkgs#pandoc", "-c", "pandoc" }
	vim.list_extend(cmd, {
		"--from=" .. format,
		"--to=html5",
		"--standalone",
		"--embed-resources",
		"--mathml",
		"--toc",
		"--toc-depth=3",
		"--template=" .. dir .. "/template.html",
		"--lua-filter=" .. dir .. "/filter.lua",
		"--resource-path=" .. table.concat({ dir, vim.fs.dirname(file), vault }, ":"),
		"--metadata=pagetitle:" .. title,
	})
	vim.system(cmd, {
		stdin = table.concat(lines, "\n"),
		env = { NOTE_TITLE = title, NOTE_IMAGES = vim.json.encode(images), NOTE_LINKS = vim.json.encode(links) },
	}, function(result)
		if result.code == 0 then
			done(result.stdout)
		else
			done(nil, vim.trim(result.stderr))
		end
	end)
end

-- Server ----------------------------------------------------------------------

local server ---@type { port: integer, token: string, handle: uv.uv_tcp_t, vaults: table<string, string> }?

local function respond(client, status, body, kind)
	client:write(table.concat({
		"HTTP/1.1 " .. status,
		"Content-Type: " .. (kind or "text/plain") .. "; charset=utf-8",
		"Content-Length: " .. #body,
		"Cache-Control: no-store",
		"Referrer-Policy: no-referrer",
		"X-Content-Type-Options: nosniff",
		"X-Frame-Options: DENY",
		"Connection: close",
		"",
		body,
	}, "\r\n"), function()
		if not client:is_closing() then
			client:close()
		end
	end)
end

local function handle(client, request)
	local path = request:match("^GET (%S+) HTTP/1")
	local host = request:match("\r\n[Hh]ost: ([^\r\n]+)")
	-- The random token keeps other programs and web pages from reading notes
	local token, vault_id, note = (path or ""):match("^/(%x+)%-(%d+)/([^?#]+)")
	if host ~= "localhost:" .. server.port or token ~= server.token then
		return respond(client, "404 Not Found", "Not found")
	end
	vim.schedule(function()
		local vault = server.vaults[tonumber(vault_id)]
		note = vim.uri_decode(note)
		local file = vault and vim.uv.fs_realpath(vault .. "/" .. note)
		-- Only notes, and only from inside the vault
		if not file or file:sub(-3) ~= ".md" or not vim.startswith(file, vim.uv.fs_realpath(vault) .. "/") then
			return respond(client, "404 Not Found", "This note doesn't exist any more")
		end
		local ok, err = pcall(render, vault, note, server.token .. "-" .. vault_id, function(html, problem)
			if html then
				respond(client, "200 OK", html, "text/html")
			else
				respond(client, "500 Internal Server Error", "The preview failed:\n" .. problem)
			end
		end)
		if not ok then
			respond(client, "500 Internal Server Error", "The preview failed:\n" .. err)
		end
	end)
end

local function start()
	if server then
		return
	end
	local tcp = assert(vim.uv.new_tcp())
	assert(tcp:bind("127.0.0.1", 0)) -- any free port, this computer only
	server = {
		handle = tcp,
		port = tcp:getsockname().port,
		token = vim.uv.random(16):gsub(".", function(c)
			return ("%02x"):format(c:byte())
		end),
		vaults = {},
	}
	assert(tcp:listen(16, function(err)
		if err then
			return
		end
		local client, request = assert(vim.uv.new_tcp()), ""
		tcp:accept(client)
		client:read_start(function(read_err, data)
			request = request .. (data or "")
			if read_err or not data or #request > 16384 then
				if not client:is_closing() then
					client:close()
				end
			elseif request:find("\r\n\r\n", 1, true) then
				client:read_stop()
				handle(client, request)
			end
		end)
	end))
end

-- The address of the current note's page
---@return string? url
function M.url()
	local name = vim.api.nvim_buf_get_name(0)
	if name:sub(-3) ~= ".md" or not vim.uv.fs_stat(name) then
		return
	end
	start()
	local vault = vim.fs.root(0, ".obsidian") or vim.fs.dirname(name) -- other Markdown files work too
	local id
	for i, known in ipairs(server.vaults) do
		id = known == vault and i or id
	end
	if not id then
		id = #server.vaults + 1
		server.vaults[id] = vault
	end
	return ("http://localhost:%d/%s-%d/%s"):format(
		server.port, server.token, id, encode(name:sub(#vault + 2)))
end

function M.preview()
	local url = M.url()
	if not url then
		return vim.notify("Open a saved note first", vim.log.levels.WARN)
	end
	if vim.fn.has("wsl") == 1 then
		vim.system({ "explorer.exe", url }) -- its exit code is always 1, even when it works
	else
		vim.ui.open(url)
	end
end

return M
