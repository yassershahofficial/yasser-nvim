-- Neo-tree git decorations: colors, per-file +/- line counts, folder summaries.
--
-- Baseline: the tip of the current branch (HEAD). Staged and unstaged changes
-- are both measured against it, so a commit makes the numbers disappear.
--
-- Parts:
--   1. highlights  : file/folder/ignored/new/added/modified/deleted colors,
--                    derived from the active theme so every theme works.
--   2. data cache  : async `git diff` + untracked scan per worktree, polled
--                    while a neo-tree window is visible.
--   3. components  : `git_stats` (right side numbers) and a `name` wrapper
--                    that colors names by git state.

local M = {}

local uv = vim.uv or vim.loop

local EMPTY_TREE = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"
local MAX_UNTRACKED_FILES = 500 -- untracked files whose lines are counted
local MAX_UNTRACKED_BYTES = 1024 * 1024
local POLL_MS = 4000

------------------------------------------------------------------------------
-- 1. highlights
------------------------------------------------------------------------------

local function fg_of(names, fallback)
	for _, name in ipairs(names) do
		local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = name, link = false })
		if ok and hl and hl.fg then
			return hl.fg
		end
	end
	return fallback
end

local function apply_highlights()
	local set = vim.api.nvim_set_hl

	local file = fg_of({ "Normal" }, 0xcdd6f4)
	local folder = fg_of({ "Directory" }, 0x89b4fa)
	local ignored = fg_of({ "Comment" }, 0x6c7086)
	local green = fg_of({ "GitSignsAdd", "Added", "DiagnosticOk" }, 0x5faf5f)
	local red = fg_of({ "GitSignsDelete", "Removed", "DiagnosticError" }, 0xff5900)
	local yellow = fg_of({ "DiagnosticWarn" }, 0xd7af5f)
	-- Modified files need a color distinct from folder (blue), new (yellow),
	-- added (green) and deleted (red). Change this one line to taste.
	local modified = fg_of({ "Number", "Constant" }, 0xfab387)

	-- 1. every file one color, every folder one color
	set(0, "NeoTreeFileName", { fg = file })
	set(0, "NeoTreeDotfile", { fg = file })
	set(0, "NeoTreeDirectoryName", { fg = folder })
	set(0, "NeoTreeDirectoryIcon", { fg = folder })

	-- 2. gitignored: grey
	set(0, "NeoTreeGitIgnored", { fg = ignored })
	set(0, "NeoTreeIgnored", { fg = ignored })

	-- 6. new (untracked): yellow, staged/added: green, plus the rest
	set(0, "NeoTreeGitUntracked", { fg = yellow })
	set(0, "NeoTreeGitAdded", { fg = green })
	set(0, "NeoTreeGitStaged", { fg = green })
	set(0, "NeoTreeGitModified", { fg = modified })
	set(0, "NeoTreeGitRenamed", { fg = modified })
	set(0, "NeoTreeGitDeleted", { fg = red })

	-- numbers on the right
	set(0, "NeoTreeGitStatsAdd", { fg = green })
	set(0, "NeoTreeGitStatsDel", { fg = red })
end

------------------------------------------------------------------------------
-- 2. data cache
------------------------------------------------------------------------------

-- cache[root] = {
--   sig   = string,
--   files = { [abs_path] = { kind = "A"|"M"|"U"|"D"|"?", add = n?, del = n?, bin = bool? } },
--   dirs  = { [abs_dir]  = { edit, del, orphan, new_tracked, new_untracked, modified } },
-- }
local cache = {}
local running = {}
local pending = {}
local timer

local function git(root, args, cb)
	local cmd = { "git", "-C", root }
	vim.list_extend(cmd, args)
	vim.system(cmd, { text = true, env = { GIT_OPTIONAL_LOCKS = "0" } }, cb)
end

local function nul_split(s)
	local parts = vim.split(s or "", "\0", { plain = true })
	if parts[#parts] == "" then
		parts[#parts] = nil
	end
	return parts
end

-- Returns number of lines, "bin", or nil when unknown.
local function count_lines(path)
	local st = uv.fs_stat(path)
	if not st or st.type ~= "file" then
		return nil
	end
	if st.size == 0 then
		return 0
	end
	if st.size > MAX_UNTRACKED_BYTES then
		return nil
	end
	local fd = uv.fs_open(path, "r", 438)
	if not fd then
		return nil
	end
	local data = uv.fs_read(fd, st.size, 0)
	uv.fs_close(fd)
	if not data then
		return nil
	end
	if data:find("\0", 1, true) then
		return "bin"
	end
	local n = select(2, data:gsub("\n", ""))
	if data:sub(-1) ~= "\n" then
		n = n + 1
	end
	return n
end

local function ancestor_dirs(root, rel)
	local list = {}
	local dir = rel:match("^(.*)/[^/]+$")
	while dir do
		list[#list + 1] = root .. "/" .. dir
		dir = dir:match("^(.*)/[^/]+$")
	end
	list[#list + 1] = root
	return list
end

local function build(root, out)
	local files = {}

	-- name-status: kind per path (M, A, D, T, U)
	local ns = nul_split(out.name_status)
	for i = 1, #ns - 1, 2 do
		local code, rel = ns[i], ns[i + 1]
		local kind = "M"
		if code:sub(1, 1) == "A" then
			kind = "A"
		elseif code:sub(1, 1) == "D" then
			kind = "D"
		elseif code:sub(1, 1) == "U" then
			kind = "U"
		end
		files[root .. "/" .. rel] = { kind = kind, rel = rel }
	end

	-- numstat: line counts per path
	for _, rec in ipairs(nul_split(out.numstat)) do
		local a, d, rel = rec:match("^(%S+)\t(%S+)\t(.*)$")
		if rel then
			local f = files[root .. "/" .. rel]
			if f then
				if a == "-" then
					f.bin = true
				else
					f.add = tonumber(a)
					f.del = tonumber(d)
				end
			end
		end
	end

	-- untracked: new files, every line counts as an addition
	local counted = 0
	for _, rel in ipairs(nul_split(out.untracked)) do
		local path = root .. "/" .. rel
		if not files[path] then
			local f = { kind = "?", rel = rel }
			if counted < MAX_UNTRACKED_FILES then
				counted = counted + 1
				local lines = count_lines(path)
				if lines == "bin" then
					f.bin = true
				elseif lines then
					f.add = lines
					f.del = 0
				end
			end
			files[path] = f
		end
	end

	-- folder aggregates
	local dirs = {}
	local exists = {}
	local function dir_entry(dir)
		local d = dirs[dir]
		if not d then
			d = { edit = 0, del = 0, orphan = 0, new_tracked = 0, new_untracked = 0, modified = 0 }
			dirs[dir] = d
		end
		return d
	end
	local function dir_exists(dir)
		if exists[dir] == nil then
			exists[dir] = uv.fs_stat(dir) ~= nil
		end
		return exists[dir]
	end

	local sig = {}
	for path, f in pairs(files) do
		sig[#sig + 1] = table.concat({ path, f.kind, tostring(f.add), tostring(f.del), tostring(f.bin) }, ":")
		local chain = ancestor_dirs(root, f.rel)
		if f.kind == "D" then
			for _, dir in ipairs(chain) do
				dir_entry(dir).del = dir_entry(dir).del + 1
			end
			-- nearest folder that still exists carries the "deleted, now invisible" marker
			for _, dir in ipairs(chain) do
				if dir_exists(dir) then
					dir_entry(dir).orphan = dir_entry(dir).orphan + 1
					break
				end
			end
		else
			for _, dir in ipairs(chain) do
				local d = dir_entry(dir)
				d.edit = d.edit + 1
				if f.kind == "?" then
					d.new_untracked = d.new_untracked + 1
				elseif f.kind == "A" then
					d.new_tracked = d.new_tracked + 1
				else
					d.modified = d.modified + 1
				end
			end
		end
	end
	table.sort(sig)

	return { sig = table.concat(sig, "\n"), files = files, dirs = dirs }
end

local function redraw_trees()
	vim.schedule(function()
		pcall(function()
			require("neo-tree.sources.manager").refresh("filesystem")
		end)
	end)
end

local fetch

local function finish(root, out)
	local ok, data = pcall(build, root, out)
	running[root] = false
	if ok then
		local old = cache[root]
		cache[root] = data
		if not old or old.sig ~= data.sig then
			redraw_trees()
		end
	end
	if pending[root] then
		pending[root] = false
		fetch(root)
	end
end

fetch = function(root)
	if running[root] then
		pending[root] = true
		return
	end
	running[root] = true
	git(root, { "rev-parse", "--verify", "-q", "HEAD" }, function(r)
		local base = r.code == 0 and "HEAD" or EMPTY_TREE
		local out = {}
		local left = 3
		local function done()
			left = left - 1
			if left == 0 then
				vim.schedule(function()
					finish(root, out)
				end)
			end
		end
		local common = { "--no-renames", "--no-ext-diff", "-z" }
		git(root, vim.list_extend({ "diff", base, "--numstat" }, vim.list_extend(vim.deepcopy(common), { "--" })), function(res)
			out.numstat = res.code == 0 and res.stdout or ""
			done()
		end)
		git(root, vim.list_extend({ "diff", base, "--name-status" }, vim.list_extend(vim.deepcopy(common), { "--" })), function(res)
			out.name_status = res.code == 0 and res.stdout or ""
			done()
		end)
		git(root, { "ls-files", "--others", "--exclude-standard", "-z" }, function(res)
			out.untracked = res.code == 0 and res.stdout or ""
			done()
		end)
	end)
end

local function neotree_visible()
	for _, win in ipairs(vim.api.nvim_list_wins()) do
		if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "neo-tree" then
			return true
		end
	end
	return false
end

local function refresh_all()
	for root in pairs(cache) do
		fetch(root)
	end
end

local function ensure_timer()
	if timer then
		return
	end
	timer = uv.new_timer()
	timer:start(
		POLL_MS,
		POLL_MS,
		vim.schedule_wrap(function()
			if neotree_visible() then
				refresh_all()
			end
		end)
	)
end

local debounce_timer
local function refresh_soon()
	if debounce_timer then
		debounce_timer:stop()
	else
		debounce_timer = uv.new_timer()
	end
	debounce_timer:start(
		150,
		0,
		vim.schedule_wrap(function()
			refresh_all()
		end)
	)
end

local function lookup(node)
	local ok, nt_git = pcall(require, "neo-tree.git")
	if not ok then
		return nil
	end
	-- find_existing_worktree only looks strictly upward, so for folders probe a
	-- child path; that also lets the worktree root itself resolve.
	local probe = node.type == "directory" and (node.path .. "/_") or node.path
	local root = nt_git.find_existing_worktree(probe)
	if not root then
		return nil
	end
	local data = cache[root]
	if not data then
		if not running[root] then
			fetch(root)
		end
		ensure_timer()
		return nil
	end
	ensure_timer()
	return data
end

------------------------------------------------------------------------------
-- 3. components
------------------------------------------------------------------------------

local HL_ADD = "NeoTreeGitStatsAdd"
local HL_DEL = "NeoTreeGitStatsDel"
local HL_DIM = "NeoTreeDimText"

-- `unit_files` = true marks the numbers as file counts (folders): a dim
-- "files" word follows so they are not mistaken for line counts.
local function numbers(add, del, unit_files)
	local parts = {}
	if add and add > 0 then
		parts[#parts + 1] = { text = " +" .. add, highlight = HL_ADD }
	end
	if del and del > 0 then
		parts[#parts + 1] = { text = " -" .. del, highlight = HL_DEL }
	end
	if #parts > 0 then
		if unit_files then
			local total = (add or 0) + (del or 0)
			parts[#parts + 1] = { text = total == 1 and " file " or " files ", highlight = HL_DIM }
		else
			parts[#parts + 1] = { text = " ", highlight = HL_DIM }
		end
	end
	return parts
end

-- Right side numbers. Files: +lines -lines. Closed folders: +files -files.
-- Open folders only show files that were deleted and are no longer visible.
local function git_stats(_, node, _)
	if require("settings.apply").get("ui", "neotree_git_stats") == false then
		return {}
	end
	if node.type == "message" then
		return {}
	end
	local data = lookup(node)
	if not data then
		return {}
	end

	if node.type == "directory" then
		local d = data.dirs[node.path]
		if not d then
			return {}
		end
		if node:is_expanded() then
			return numbers(0, d.orphan, true)
		end
		return numbers(d.edit, d.del, true)
	end

	local f = data.files[node.path]
	if not f or f.kind == "D" then
		return {}
	end
	if f.bin then
		return { { text = " bin ", highlight = HL_DIM } }
	end
	return numbers(f.add, f.del)
end

-- Wraps neo-tree's name component so tracked changes get a color too.
-- Ignored and untracked items keep neo-tree's own handling.
local function name(config, node, state)
	local res = require("neo-tree.sources.common.components").name(config, node, state)
	if node:get_depth() == 1 or node.type == "message" then
		return res
	end
	local hl = require("neo-tree.ui.highlights")
	if res.highlight == hl.GIT_IGNORED or res.highlight == hl.IGNORED or res.highlight == hl.GIT_UNTRACKED then
		return res
	end

	if node.type == "directory" then
		-- folders keep one color; the numbers on the right carry the detail.
		-- Exception: a folder holding only new files is yellow (any untracked)
		-- or green (all staged).
		res.highlight = hl.DIRECTORY_NAME
		local data = lookup(node)
		local d = data and data.dirs[node.path]
		if d and d.edit > 0 and d.del == 0 and d.modified == 0 then
			res.highlight = d.new_untracked > 0 and hl.GIT_UNTRACKED or hl.GIT_ADDED
		end
		return res
	end

	local data = lookup(node)
	if not data then
		return res
	end

	local f = data.files[node.path]
	if f then
		if f.kind == "A" then
			res.highlight = hl.GIT_ADDED
		elseif f.kind == "?" then
			res.highlight = hl.GIT_UNTRACKED
		elseif f.kind == "U" then
			res.highlight = hl.GIT_CONFLICT
		elseif f.kind == "M" then
			res.highlight = hl.GIT_MODIFIED
		end
	end
	return res
end

function M.components()
	return {
		git_stats = git_stats,
		name = name,
	}
end

-- Same as neo-tree defaults, with `git_stats` added on the right.
function M.renderers()
	return {
		directory = {
			{ "indent" },
			{ "icon" },
			{ "current_filter" },
			{
				"container",
				content = {
					{ "name", zindex = 10 },
					{ "symlink_target", zindex = 10, highlight = "NeoTreeSymbolicLinkTarget" },
					{ "clipboard", zindex = 10 },
					{ "diagnostics", errors_only = true, zindex = 20, align = "right", hide_when_expanded = true },
					{ "git_stats", zindex = 25, align = "right" },
					{ "git_status", zindex = 10, align = "right", hide_when_expanded = true },
					{ "file_size", zindex = 10, align = "right" },
					{ "type", zindex = 10, align = "right" },
					{ "last_modified", zindex = 10, align = "right" },
					{ "created", zindex = 10, align = "right" },
				},
			},
		},
		file = {
			{ "indent" },
			{ "icon" },
			{
				"container",
				content = {
					{ "name", zindex = 10 },
					{ "symlink_target", zindex = 10, highlight = "NeoTreeSymbolicLinkTarget" },
					{ "clipboard", zindex = 10 },
					{ "bufnr", zindex = 10 },
					{ "modified", zindex = 20, align = "right" },
					{ "diagnostics", zindex = 20, align = "right" },
					{ "git_stats", zindex = 25, align = "right" },
					{ "git_status", zindex = 10, align = "right" },
					{ "file_size", zindex = 10, align = "right" },
					{ "type", zindex = 10, align = "right" },
					{ "last_modified", zindex = 10, align = "right" },
					{ "created", zindex = 10, align = "right" },
				},
			},
		},
	}
end

-- Neo-tree events that should trigger a fresh git scan.
function M.event_handlers()
	local events = require("neo-tree.events")
	local handlers = {}
	for _, ev in ipairs({
		events.FILE_ADDED,
		events.FILE_DELETED,
		events.FILE_MOVED,
		events.FILE_RENAMED,
		events.GIT_EVENT,
	}) do
		handlers[#handlers + 1] = { event = ev, handler = refresh_soon }
	end
	return handlers
end

function M.setup()
	apply_highlights()
	local group = vim.api.nvim_create_augroup("NeotreeGitStats", { clear = true })
	vim.api.nvim_create_autocmd("ColorScheme", {
		group = group,
		callback = function()
			vim.schedule(apply_highlights)
		end,
	})
	vim.api.nvim_create_autocmd({ "BufWritePost", "FocusGained", "ShellCmdPost", "TermClose" }, {
		group = group,
		callback = refresh_soon,
	})
end

return M
