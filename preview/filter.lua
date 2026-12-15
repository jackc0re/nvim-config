-- pandoc filter: Obsidian's own syntax -> HTML. Used by lua/notes_preview.lua.
local images = pandoc.json.decode(os.getenv("NOTE_IMAGES") or "{}", false)
local links = pandoc.json.decode(os.getenv("NOTE_LINKS") or "{}", false) -- link target -> page
local note_title = os.getenv("NOTE_TITLE") or ""

-- Notes can hold HTML clipped from the web: keep harmless tags, drop the rest
local safe_tags = {}
for tag in ("br u mark kbd sub sup b i em strong s del small details summary center p div span"):gmatch("%a+") do
	safe_tags[tag] = true
end

local function clean(html, make)
	local out = {}
	for close, tag in html:gmatch("<(/?)(%a+)[^>]*>") do
		if safe_tags[tag:lower()] then
			out[#out + 1] = "<" .. close .. tag:lower() .. ">"
		end
	end
	return make("html", table.concat(out))
end

local function is_remote(src)
	return src:match("^https?:") ~= nil
end

local function image(src, caption, width)
	local attr = { loading = "lazy" }
	if width then
		attr.width = width
	end
	if is_remote(src) then
		attr["external"] = "1" -- let the browser load it, don't download it here
	end
	return pandoc.Image(caption or {}, src, "", pandoc.Attr("", {}, attr))
end

local function inlines(list)
	local out = pandoc.List()
	for _, el in ipairs(list) do
		local previous = out[#out]
		if el.t == "Link" and el.classes:includes("wikilink") then
			local text = pandoc.utils.stringify(el.content)
			if previous and previous.t == "Str" and previous.text:sub(-1) == "!" then -- ![[embed]]
				previous.text = previous.text:sub(1, -2)
				local path = images[el.target]
				if path and path:lower():match("%.(%a+)$") and not path:lower():match("%.pdf$") then
					out:insert(image(path, {}, text:match("^(%d+)x?%d*$")))
				else
					out:insert(pandoc.Span({ pandoc.Str(el.target) }, pandoc.Attr("", { "note-link" })))
				end
			else
				local content = el.content
				if text:find("`", 1, true) then -- [[Note|the `code` type]]
					content = pandoc.utils.blocks_to_inlines(pandoc.read(text, "commonmark").blocks)
				end
				out:insert(pandoc.Span(content, pandoc.Attr("", { "note-link" }, { title = el.target })))
			end
		else
			out:insert(el)
		end
	end
	return out
end

-- Obsidian keeps single line breaks. Text clipped from books and web pages is
-- often wrapped at a fixed width though; those breaks would only look ragged.
local function line_breaks(para)
	local lengths, current = {}, 0
	for _, el in ipairs(para.content) do
		if el.t == "SoftBreak" then
			lengths[#lengths + 1], current = current, 0
		else
			current = current + utf8.len(pandoc.utils.stringify(el))
		end
	end
	local wrapped, longest = #lengths > 0, 0
	for _, length in ipairs(lengths) do
		longest = math.max(longest, length)
		wrapped = wrapped and length >= 45 and length <= 100
	end
	if wrapped and longest >= 60 then
		return
	end
	return para:walk({ SoftBreak = function() return pandoc.LineBreak() end })
end

local function callout(quote)
	local first = quote.content[1]
	if not first or first.t ~= "Para" or first.content[1].t ~= "Str" then
		return
	end
	local kind, fold = first.content[1].text:match("^%[!([%w_-]+)%]([+-]?)$")
	if not kind then
		return
	end
	local title, body, in_body = pandoc.List(), pandoc.List(), false
	for i = 2, #first.content do
		local el = first.content[i]
		if not in_body and (el.t == "LineBreak" or el.t == "SoftBreak") then
			in_body = true
		else
			(in_body and body or title):insert(el)
		end
	end
	if #title > 0 and title[1].t == "Space" then
		title:remove(1)
	end
	if #title == 0 then
		title:insert(pandoc.Str(kind:sub(1, 1):upper() .. kind:sub(2)))
	end
	local blocks = pandoc.List({ pandoc.Div({ pandoc.Plain(title) }, pandoc.Attr("", { "callout-title" })) })
	if #body > 0 then
		blocks:insert(pandoc.Para(body))
	end
	for i = 2, #quote.content do
		blocks:insert(quote.content[i])
	end
	return pandoc.Div(blocks, pandoc.Attr("", { "callout", kind:lower() }))
end

local function tasks(list)
	for _, item in ipairs(list.content) do
		local block = item[1]
		if block and (block.t == "Plain" or block.t == "Para") and block.content[1] and block.content[1].t == "Str" then
			local c, done, drop = block.content, nil, 0
			if c[1].text == "[x]" or c[1].text == "[X]" or c[1].text == "☒" then
				done, drop = true, 1
			elseif c[1].text == "☐" then
				done, drop = false, 1
			elseif c[1].text == "[" and c[2] and c[2].t == "Space" and c[3] and c[3].text == "]" then
				done, drop = false, 3
			end
			if done ~= nil then
				for _ = 1, drop do
					c:remove(1)
				end
				c:insert(1, pandoc.RawInline("html", done and '<span class="box done"></span>' or '<span class="box"></span>'))
				block.content = c
			end
		end
	end
	return list
end

local has_mermaid = false

return {
	{ RawInline = function(el) return clean(el.text, pandoc.RawInline) end,
	  RawBlock = function(el) return clean(el.text, pandoc.RawBlock) end,
	  Image = function(el)
		-- "/logo.svg" in a clipped page meant that website, not this computer
		if is_remote(el.src) or el.src:match("^/") or el.src:match("^file:") then
			el.attributes["external"] = "1"
		end
		return el
	  end },
	{ Inlines = inlines },
	{ Para = line_breaks, Plain = line_breaks },
	{
		BlockQuote = callout,
		BulletList = tasks,
		OrderedList = tasks,
		Table = function(el) return pandoc.Div({ el }, pandoc.Attr("", { "table" })) end,
		CodeBlock = function(el)
			if el.classes[1] == "mermaid" then
				has_mermaid = true
			elseif el.classes[1] == "dataview" or el.classes[1] == "dataviewjs" or el.classes[1] == "tasks" then
				return pandoc.Div(
					{ pandoc.Para({ pandoc.Str("This list is generated by a plugin and only shows in the Obsidian app.") }) },
					pandoc.Attr("", { "app-only" })
				)
			end
		end,
	},
	{
		Pandoc = function(doc)
			-- The title goes in the template: the note's own, else its file name
			local first = doc.blocks[1]
			if first and first.t == "Header" and first.level == 1 then
				doc.meta.heading = pandoc.MetaInlines(first.content)
				doc.blocks:remove(1)
			else
				doc.meta.heading = pandoc.MetaString(note_title)
			end
			-- Links to a heading in this same note work; other notes have no page
			local ids = {}
			doc:walk({ Header = function(el) ids[pandoc.utils.stringify(el.content):lower()] = el.identifier end })
			doc = doc:walk({ Link = function(el) -- [text](Note.md)
				local target, anchor = el.target:match("^([^#]+)(#?.*)$")
				if target and links[target] then
					return pandoc.Link(el.content, links[target] .. anchor, "", pandoc.Attr("", { "note-link" }))
				end
			end, Span = function(el)
				local note, heading = (el.attributes.title or ""):match("^([^#]*)#(.+)$")
				local id = heading and (note == "" or note == note_title) and ids[heading:gsub("^.*#", ""):lower()]
				if id and el.classes:includes("note-link") then
					return pandoc.Link(el.content, "#" .. id)
				end
				local target = (el.attributes.title or ""):gsub("#.*$", "")
				local page = el.classes:includes("note-link") and links[target]
				if page then
					if heading then -- let pandoc name the anchor, as it did on that page
						local h = pandoc.read("# " .. heading:gsub("^.*#", ""), "gfm").blocks[1]
						page = page .. (h and h.identifier and "#" .. h.identifier or "")
					end
					return pandoc.Link(el.content, page, "", pandoc.Attr("", { "note-link" }))
				end
			end })
			local words, headings = 0, 0
			doc:walk({
				Str = function() words = words + 1 end,
				Header = function() headings = headings + 1 end,
			})
			doc.meta.minutes = pandoc.MetaString(tostring(math.max(1, math.floor(words / 220 + 0.5))))
			doc.meta.words = pandoc.MetaString(tostring(words))
			doc.meta["show-toc"] = headings > 2
			doc.meta.mermaid = has_mermaid
			return doc
		end,
	},
}
