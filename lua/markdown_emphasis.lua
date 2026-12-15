-- Names like DMK_26701_UAV_A_01 are not italic. The Markdown parser takes an
-- underscore before a digit for emphasis, which hides it and slants the text.
-- This makes the highlight rules skip emphasis that starts or ends inside a
-- word, or that sits in a [[wiki link]].
local M = {}

local function is_word(char)
	return char ~= "" and char ~= "_" and vim.fn.charclass(char) >= 2 -- any script
end

local function is_real(node, buf)
	local emphasis
	local parent = node ---@type TSNode?
	while parent do
		local type = parent:type()
		if type == "shortcut_link" then
			return false
		end
		if not emphasis and (type == "emphasis" or type == "strong_emphasis") then
			emphasis = parent
		end
		parent = parent:parent()
	end
	if not emphasis or type(buf) ~= "number" then
		return true
	end
	local row, col, end_row, end_col = emphasis:range()
	local first = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ""
	if first:sub(col + 1, col + 1) ~= "_" then
		return true -- *stars* may be used inside words
	end
	local last = vim.api.nvim_buf_get_lines(buf, end_row, end_row + 1, false)[1] or ""
	local before = vim.fn.matchstr(first:sub(1, col), ".$")
	local after = vim.fn.matchstr(last:sub(end_col + 1), "^.")
	return not is_word(before) and not is_word(after)
end

function M.setup()
	local query = vim.treesitter.query
	query.add_predicate("real-emphasis?", function(match, _, buf, predicate)
		for _, node in ipairs(match[predicate[2]] or {}) do
			if not is_real(node, buf) then
				return false
			end
		end
		return true
	end, { force = true })

	local text = {}
	for _, file in ipairs(query.get_files("markdown_inline", "highlights")) do
		vim.list_extend(text, vim.fn.readfile(file))
	end
	local rules, changed = table.concat(text, "\n"), 0
	for from, to in pairs({
		["\n(emphasis) @markup.italic"] = "\n((emphasis) @markup.italic (#real-emphasis? @markup.italic))",
		["\n(strong_emphasis) @markup.strong"] = "\n((strong_emphasis) @markup.strong (#real-emphasis? @markup.strong))",
		["\n  (emphasis_delimiter)\n] @conceal"] = "\n] @conceal",
	}) do
		local n
		rules, n = rules:gsub(vim.pesc(from), (to:gsub("%%", "%%%%")))
		changed = changed + n
	end
	-- If an update rewords the original rules, leave them as they are
	if changed == 3 then
		rules = rules .. '\n((emphasis_delimiter) @conceal (#real-emphasis? @conceal) (#set! conceal ""))\n'
		query.set("markdown_inline", "highlights", rules)
	else
		vim.notify("markdown_emphasis: highlight rules changed upstream, fix not applied", vim.log.levels.WARN)
	end
end

return M
