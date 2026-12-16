-- Use a project's own tools (its flake's dev shell, through direnv) no matter
-- where Neovim was started. Entering a file loads the .envrc above it, before
-- the language server starts. An .envrc you haven't allowed is never run.
local M = {}

local warned = {}

-- direnv puts PATH back to what it was before Neovim added to it, so add
-- those again: Mason's tools and the Windows programs. Last, so a project's
-- own version of a tool wins.
local function keep_own_paths(before)
	local now = vim.split(vim.env.PATH or "", ":")
	for _, dir in ipairs(vim.split(before, ":")) do
		local ours = dir:find("/mason/bin$") or vim.startswith(dir, "/mnt/")
		if ours and not vim.tbl_contains(now, dir) then
			now[#now + 1] = dir
		end
	end
	vim.env.PATH = table.concat(now, ":")
end

local function apply(root, result)
	if result.code ~= 0 then
		if not warned[root] then
			warned[root] = true
			local blocked = (result.stderr or ""):find("is blocked", 1, true)
			vim.notify(
				blocked and ("This project's tools aren't loaded. If you trust it, run: direnv allow " .. root)
					or ("Loading the project's tools failed:\n" .. vim.trim(result.stderr or "")),
				vim.log.levels.WARN
			)
		end
		return
	end
	if vim.trim(result.stdout or "") == "" then
		return -- nothing to change
	end
	local path = vim.env.PATH or ""
	for name, value in pairs(vim.json.decode(result.stdout)) do
		vim.env[name] = value ~= vim.NIL and value or nil
	end
	keep_own_paths(path)
	if vim.env.NIX_DIRENV_DID_FALLBACK and not warned[root] then
		warned[root] = true
		vim.notify("The flake of this project has an error, so its tools may be missing or old:\n" .. root, vim.log.levels.WARN)
	end
end

---@param file string full path
function M.enter(file)
	local root = vim.fs.root(file, ".envrc")
	if not root or vim.env.DIRENV_DIR == "-" .. root or warned[root] then
		return
	end
	local result
	local late = false
	vim.system({ "direnv", "export", "json" }, { cwd = root, text = true }, function(r)
		result = r
		if late then
			vim.schedule(function()
				apply(root, r)
				if r.code == 0 then
					vim.notify("Project tools are ready, reopen the file with :e to use them")
				end
			end)
		end
	end)
	-- Normally takes under 0.1s; longer only when Nix has to build or download
	if vim.wait(3000, function() return result ~= nil end, 5, true) then
		apply(root, result)
	else
		late = true
		vim.notify("Preparing this project's tools in the background...")
	end
end

function M.setup()
	if vim.fn.executable("direnv") ~= 1 then
		return
	end
	vim.api.nvim_create_autocmd({ "BufReadPre", "BufNewFile", "BufEnter" }, {
		desc = "Load the project's tools through direnv",
		group = vim.api.nvim_create_augroup("project-tools", { clear = true }),
		callback = function(ev)
			if vim.bo[ev.buf].buftype == "" and vim.startswith(ev.match, "/") then
				M.enter(ev.match)
			end
		end,
	})
end

return M
