-- Open the current note as a web page, for comfortable reading.
-- pandoc turns it into one self-contained HTML file (images included) in
-- Neovim's cache folder, never in the vault, so sync doesn't pick it up.
-- Look: preview/template.html. Obsidian syntax: preview/filter.lua.
local M = {}

local dir = vim.fn.stdpath("config") .. "/preview"
local out_dir = vim.fn.stdpath("cache") .. "/notes-preview"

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

-- Obsidian finds images by name anywhere in the vault, pandoc needs their path
local function find_images(lines, note_dir, vault)
	local found = vim.empty_dict()
	for _, line in ipairs(lines) do
		for target in line:gmatch("!%[%[([^%]|#]+)") do
			if not found[target] and target:find("%.%w+$") then
				for _, base in ipairs({ note_dir, vault, vault .. "/99.System/Attachments" }) do
					if vim.uv.fs_stat(base .. "/" .. target) then
						found[target] = base .. "/" .. target
						break
					end
				end
				found[target] = found[target]
					or vim.fs.find(vim.fs.basename(target), { path = vault, type = "file" })[1]
			end
		end
	end
	return found
end

local function open(file)
	if vim.fn.has("wsl") == 0 then
		return vim.ui.open(file)
	end
	local path = vim.trim(vim.fn.system({ "/bin/wslpath", "-w", file }))
	vim.system({ "explorer.exe", path }) -- its exit code is always 1, even when it works
end

---@param opts? { open?: boolean, done?: fun(file: string) }
function M.preview(opts)
	opts = opts or {}
	local name = vim.api.nvim_buf_get_name(0)
	if vim.bo.filetype ~= "markdown" or name == "" then
		return vim.notify("Open a note first", vim.log.levels.WARN)
	end
	local note_dir = vim.fs.dirname(name)
	local vault = vim.fs.root(0, ".obsidian") or note_dir
	local title = vim.fn.fnamemodify(name, ":t:r")
	local lines = prepare(vim.api.nvim_buf_get_lines(0, 0, -1, false)) -- includes unsaved edits
	vim.fn.mkdir(out_dir, "p", tonumber("700", 8))
	-- One page per note; the short hash separates notes that share a name
	local file = ("%s/%s-%s.html"):format(out_dir, title:gsub("[^%w%-_]+", "_"), vim.fn.sha256(name):sub(1, 8))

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
		"--resource-path=" .. table.concat({ dir, note_dir, vault }, ":"),
		"--metadata=pagetitle:" .. title,
		"--output=" .. file,
	})
	vim.system(cmd, {
		stdin = table.concat(lines, "\n"),
		text = true,
		env = { NOTE_TITLE = title, NOTE_IMAGES = vim.json.encode(find_images(lines, note_dir, vault)) },
	}, function(result)
		vim.schedule(function()
			if result.code ~= 0 then
				return vim.notify("Preview failed:\n" .. vim.trim(result.stderr), vim.log.levels.ERROR)
			end
			if opts.open ~= false then
				open(file)
			end
			if opts.done then
				opts.done(file)
			end
		end)
	end)
end

return M
