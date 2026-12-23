local M = {}

M.MIN_COUNT = 1
M.MAX_COUNT = 9
M.DEFAULT_COUNT = 4

local DESCRIPTIONS = {
	[1] = "1x1",
	[2] = "2 side-by-side",
	[3] = "1 left + 2 right",
	[4] = "2x2",
	[5] = "2 top + 3 bottom",
	[6] = "2x3",
	[7] = "1 left + 6 right (3x2)",
	[8] = "2 + 3 + 3 (3 rows)",
	[9] = "3x3",
}

function M.describe(count)
	return DESCRIPTIONS[count] or tostring(count)
end

local function split_win(win, cmd)
	vim.api.nvim_set_current_win(win)
	vim.cmd(cmd)
	return vim.api.nvim_get_current_win()
end

local function split_row_cols(first_win, cols)
	local row = { first_win }
	local cur = first_win
	for _ = 2, cols do
		cur = split_win(cur, "rightbelow vsplit")
		table.insert(row, cur)
	end
	return row
end

local function split_rows(first_win, row_counts)
	-- Create one anchor window per row first (top to bottom).
	local row_anchors = { first_win }
	local cur = first_win
	for _ = 2, #row_counts do
		cur = split_win(cur, "rightbelow split")
		table.insert(row_anchors, cur)
	end

	-- Split each row into its preset number of columns (left to right).
	local wins = {}
	for i, cols in ipairs(row_counts) do
		local row_wins = split_row_cols(row_anchors[i], cols)
		for _, w in ipairs(row_wins) do
			table.insert(wins, w)
		end
	end
	return wins
end

--- Build preset grid windows starting from a single anchor window on the current tabpage.
--- Returns an ordered array of window IDs `wins[1..count]`.
function M.build(count, anchor_win)
	if not anchor_win or not vim.api.nvim_win_is_valid(anchor_win) then
		anchor_win = vim.api.nvim_get_current_win()
	end
	vim.api.nvim_set_current_win(anchor_win)

	if count == 1 then
		return { anchor_win }
	elseif count == 2 then
		return split_row_cols(anchor_win, 2)
	elseif count == 3 then
		-- 1 full-height left + 2 stacked right
		local w1 = anchor_win
		local w2 = split_win(w1, "rightbelow vsplit")
		local w3 = split_win(w2, "rightbelow split")
		return { w1, w2, w3 }
	elseif count == 4 then
		return split_rows(anchor_win, { 2, 2 })
	elseif count == 5 then
		return split_rows(anchor_win, { 2, 3 })
	elseif count == 6 then
		return split_rows(anchor_win, { 3, 3 })
	elseif count == 7 then
		-- 1 full-height left + 6 small right (3 rows x 2 cols), inspired by layout 3
		local w1 = anchor_win
		local right_top = split_win(w1, "rightbelow vsplit")
		local right_wins = split_rows(right_top, { 2, 2, 2 })
		local wins = { w1 }
		for _, w in ipairs(right_wins) do
			table.insert(wins, w)
		end
		return wins
	elseif count == 8 then
		-- 3 rows: 2 top + 3 middle + 3 bottom, inspired by layout 5
		return split_rows(anchor_win, { 2, 3, 3 })
	elseif count == 9 then
		return split_rows(anchor_win, { 3, 3, 3 })
	end

	return { anchor_win }
end

local function set_row_widths(row_wins, total_w)
	local n = #row_wins
	if n <= 1 then
		return
	end
	local usable = math.max(n * 8, total_w - (n - 1))
	local base = math.floor(usable / n)
	local rem = usable - (base * n)
	for i = 1, n - 1 do
		local w = row_wins[i]
		if vim.api.nvim_win_is_valid(w) then
			local target = base + (i <= rem and 1 or 0)
			pcall(vim.api.nvim_win_set_width, w, math.max(8, target))
		end
	end
end

local function set_col_heights(row_anchors, total_h)
	local n = #row_anchors
	if n <= 1 then
		return
	end
	local usable = math.max(n * 3, total_h - (n - 1))
	local base = math.floor(usable / n)
	local rem = usable - (base * n)
	for i = 1, n - 1 do
		local w = row_anchors[i]
		if vim.api.nvim_win_is_valid(w) then
			local target = base + (i <= rem and 1 or 0)
			pcall(vim.api.nvim_win_set_height, w, math.max(3, target))
		end
	end
end

local function available_grid_size(opts)
	opts = opts or {}
	local left_used = 0
	if opts.left_win and vim.api.nvim_win_is_valid(opts.left_win) then
		left_used = (opts.left_width or vim.api.nvim_win_get_width(opts.left_win)) + 1
	end
	local right_used = 0
	if opts.right_win and vim.api.nvim_win_is_valid(opts.right_win) then
		right_used = (opts.right_width or vim.api.nvim_win_get_width(opts.right_win)) + 1
	end

	local tab_count = #vim.api.nvim_list_tabpages()
	local tabline_h = (vim.o.showtabline == 2 or (vim.o.showtabline == 1 and tab_count > 1)) and 1 or 0
	local status_h = (vim.o.laststatus >= 2) and 1 or 0

	local avail_w = math.max(20, vim.o.columns - left_used - right_used)
	local avail_h = math.max(6, vim.o.lines - vim.o.cmdheight - tabline_h - status_h)
	return avail_w, avail_h
end

--- Apply exact proportional widths and heights to grid windows `wins[1..count]`,
--- preserving pinned widths for optional left/right sidebars.
function M.equalize(count, wins, opts)
	opts = opts or {}
	if not wins or #wins < count then
		return
	end
	for i = 1, count do
		if not wins[i] or not vim.api.nvim_win_is_valid(wins[i]) then
			return
		end
	end

	-- Pin sidebar widths first (and keep winfixwidth on them).
	if opts.left_win and vim.api.nvim_win_is_valid(opts.left_win) and opts.left_width then
		vim.wo[opts.left_win].winfixwidth = true
		pcall(vim.api.nvim_win_set_width, opts.left_win, opts.left_width)
	end
	if opts.right_win and vim.api.nvim_win_is_valid(opts.right_win) and opts.right_width then
		vim.wo[opts.right_win].winfixwidth = true
		pcall(vim.api.nvim_win_set_width, opts.right_win, opts.right_width)
	end

	local avail_w, avail_h = available_grid_size(opts)

	if count == 2 then
		set_row_widths({ wins[1], wins[2] }, avail_w)
	elseif count == 3 then
		local left_w = math.max(12, math.floor((avail_w - 1) / 2))
		pcall(vim.api.nvim_win_set_width, wins[1], left_w)
		set_col_heights({ wins[2], wins[3] }, avail_h)
	elseif count == 4 then
		set_col_heights({ wins[1], wins[3] }, avail_h)
		set_row_widths({ wins[1], wins[2] }, avail_w)
		set_row_widths({ wins[3], wins[4] }, avail_w)
	elseif count == 5 then
		set_col_heights({ wins[1], wins[3] }, avail_h)
		set_row_widths({ wins[1], wins[2] }, avail_w)
		set_row_widths({ wins[3], wins[4], wins[5] }, avail_w)
	elseif count == 6 then
		set_col_heights({ wins[1], wins[4] }, avail_h)
		set_row_widths({ wins[1], wins[2], wins[3] }, avail_w)
		set_row_widths({ wins[4], wins[5], wins[6] }, avail_w)
	elseif count == 7 then
		-- 3 equal columns total: pane 1 gets 1/3 width (full height), right 2x3 shares remaining 2/3.
		local col_w = math.max(10, math.floor((avail_w - 2) / 3))
		local right_w = math.max(20, avail_w - col_w - 1)
		pcall(vim.api.nvim_win_set_width, wins[1], col_w)
		set_col_heights({ wins[2], wins[4], wins[6] }, avail_h)
		set_row_widths({ wins[2], wins[3] }, right_w)
		set_row_widths({ wins[4], wins[5] }, right_w)
		set_row_widths({ wins[6], wins[7] }, right_w)
	elseif count == 8 then
		set_col_heights({ wins[1], wins[3], wins[6] }, avail_h)
		set_row_widths({ wins[1], wins[2] }, avail_w)
		set_row_widths({ wins[3], wins[4], wins[5] }, avail_w)
		set_row_widths({ wins[6], wins[7], wins[8] }, avail_w)
	elseif count == 9 then
		set_col_heights({ wins[1], wins[4], wins[7] }, avail_h)
		set_row_widths({ wins[1], wins[2], wins[3] }, avail_w)
		set_row_widths({ wins[4], wins[5], wins[6] }, avail_w)
		set_row_widths({ wins[7], wins[8], wins[9] }, avail_w)
	end

	-- Re-pin sidebars after grid adjustments in case Neovim borrowed columns.
	if opts.left_win and vim.api.nvim_win_is_valid(opts.left_win) and opts.left_width then
		pcall(vim.api.nvim_win_set_width, opts.left_win, opts.left_width)
	end
	if opts.right_win and vim.api.nvim_win_is_valid(opts.right_win) and opts.right_width then
		pcall(vim.api.nvim_win_set_width, opts.right_win, opts.right_width)
	end
end

return M
