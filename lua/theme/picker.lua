local apply = require("theme.apply")
local colors = require("theme.colors")
local options = require("theme.options")
local prefs = require("theme.prefs")

local M = {}

local function telescope()
	return {
		pickers = require("telescope.pickers"),
		finders = require("telescope.finders"),
		conf = require("telescope.config").values,
		actions = require("telescope.actions"),
		action_state = require("telescope.actions.state"),
	}
end

--- Live-preview helper: apply on move, confirm keeps it, cancel restores snapshot.
--- Does not preview on open, so the current theme stays until the user moves.
local function attach_live_preview(prompt_bufnr, map, opts)
	local t = telescope()
	local snapshot = opts.snapshot
	local finished = false
	local last_key = opts.initial_key

	local function selected_entry()
		return t.action_state.get_selected_entry()
	end

	local function preview_now()
		if finished then
			return
		end
		local entry = selected_entry()
		if not entry or not entry.value or not opts.get_state then
			return
		end

		local state, key = opts.get_state(entry.value)
		if not state then
			return
		end
		if key ~= nil and key == last_key then
			return
		end
		last_key = key
		apply.apply(state, { persist = false, notify = false })
	end

	local function with_preview(move_action)
		return function(...)
			move_action(...)
			vim.schedule(preview_now)
		end
	end

	local function finish_cancel()
		if finished then
			return
		end
		finished = true
		if snapshot then
			apply.restore(snapshot)
		end
		if opts.on_cancel then
			opts.on_cancel(snapshot)
		end
	end

	map({ "i", "n" }, "<Down>", with_preview(t.actions.move_selection_next))
	map({ "i", "n" }, "<Up>", with_preview(t.actions.move_selection_previous))
	map({ "i", "n" }, "<C-n>", with_preview(t.actions.move_selection_next))
	map({ "i", "n" }, "<C-p>", with_preview(t.actions.move_selection_previous))
	map("n", "j", with_preview(t.actions.move_selection_next))
	map("n", "k", with_preview(t.actions.move_selection_previous))
	map({ "i", "n" }, "<C-j>", with_preview(t.actions.move_selection_next))
	map({ "i", "n" }, "<C-k>", with_preview(t.actions.move_selection_previous))

	t.actions.select_default:replace(function()
		if finished then
			return
		end
		local entry = selected_entry()
		finished = true
		t.actions.close(prompt_bufnr)
		if opts.on_confirm then
			opts.on_confirm(entry and entry.value or nil)
		end
	end)

	local function cancel()
		if finished then
			return
		end
		t.actions.close(prompt_bufnr)
		finish_cancel()
	end

	map({ "i", "n" }, "<Esc>", cancel)
	map("i", "<C-c>", cancel)

	vim.api.nvim_create_autocmd("BufLeave", {
		buffer = prompt_bufnr,
		once = true,
		callback = function()
			vim.schedule(finish_cancel)
		end,
	})

	return true
end

local function color_display(entry, current)
	local mark = entry.id == current and "*" or " "
	return string.format("%s %-12s  %-11s  %-6s  %s", mark, entry.family, entry.label, entry.kind, entry.desc)
end

-- Current color first so the picker opens on it even if sorting shifts indexes.
local function colors_for_picker(current)
	local ordered = {}
	local current_entry = colors.get(current)
	if current_entry then
		ordered[#ordered + 1] = current_entry
	end
	for _, entry in ipairs(colors.list) do
		if entry.id ~= current then
			ordered[#ordered + 1] = entry
		end
	end
	return ordered
end

local function current_provider(state)
	local entry = colors.get(state.color)
	return entry and entry.provider or "catppuccin"
end

local function advanced_rows(working)
	local provider = current_provider(working)
	local rows = {
		{
			kind = "action",
			id = "save",
			label = "Save & close",
			desc = "Keep current advanced settings",
		},
		{
			kind = "action",
			id = "reset",
			label = "Reset advanced defaults",
			desc = "Restore default option values (live)",
		},
		{
			kind = "info",
			id = "provider",
			label = "Provider",
			desc = provider .. "  (options filtered to this theme family)",
		},
	}

	for _, option in ipairs(options.for_provider(provider)) do
		local value = options.get(working, option)
		rows[#rows + 1] = {
			kind = "option",
			option = option,
			label = option.label,
			desc = string.format("[%s]  %s", options.format_value(option, value), option.desc),
		}
	end

	return rows
end

local function entry_maker(entry)
	return {
		value = entry,
		display = string.format("%-28s  %s", entry.label, entry.desc or ""),
		ordinal = table.concat({ entry.label, entry.desc or "", entry.id or "" }, " "),
	}
end

local function reset_advanced(working)
	local defaults = prefs.defaults()
	working.transparent_background = defaults.transparent_background
	working.term_colors = defaults.term_colors
	working.dim_inactive = vim.deepcopy(defaults.dim_inactive)
	working.float = vim.deepcopy(defaults.float)
	working.no_italic = defaults.no_italic
	working.no_bold = defaults.no_bold
	working.no_underline = defaults.no_underline
end

local function reopen_advanced(next_state, root_snapshot)
	vim.schedule(function()
		M.open_advanced(next_state, root_snapshot)
	end)
end

local function enum_index(option, current_value)
	for i, entry in ipairs(option.values or {}) do
		if entry.id == current_value then
			return i
		end
	end
	return 1
end

local function open_enum_picker(option, working, root_snapshot)
	local t = telescope()
	local current_value = options.get(working, option)
	local enum_snapshot = vim.deepcopy(working)

	t.pickers
		.new({}, {
			prompt_title = option.label .. " (live preview)",
			default_selection_index = enum_index(option, current_value),
			finder = t.finders.new_table({
				results = option.values,
				entry_maker = function(entry)
					local mark = entry.id == current_value and "*" or " "
					return {
						value = entry,
						display = string.format("%s %s", mark, entry.label),
						ordinal = entry.label .. " " .. tostring(entry.id),
					}
				end,
			}),
			sorter = t.conf.generic_sorter({}),
			attach_mappings = function(prompt_bufnr, map)
				return attach_live_preview(prompt_bufnr, map, {
					snapshot = enum_snapshot,
					initial_key = tostring(current_value),
					get_state = function(value_entry)
						local state = vim.deepcopy(working)
						options.set(state, option, value_entry.id)
						return state, tostring(value_entry.id)
					end,
					on_confirm = function(value_entry)
						local state = vim.deepcopy(working)
						if value_entry then
							options.set(state, option, value_entry.id)
							apply.apply(state, { persist = false, notify = false })
						else
							state = enum_snapshot
							apply.restore(enum_snapshot)
						end
						reopen_advanced(state, root_snapshot)
					end,
					on_cancel = function(restored)
						reopen_advanced(restored or enum_snapshot, root_snapshot)
					end,
				})
			end,
		})
		:find()
end

function M.open_colors()
	local t = telescope()
	local snapshot = apply.snapshot()
	local base = apply.current()
	local current = base.color

	t.pickers
		.new({}, {
			prompt_title = "Color (live preview across theme packs)",
			default_selection_index = 1,
			finder = t.finders.new_table({
				results = colors_for_picker(current),
				entry_maker = function(entry)
					return {
						value = entry,
						display = color_display(entry, current),
						ordinal = table.concat({
							entry.id,
							entry.family,
							entry.label,
							entry.kind,
							entry.desc,
							entry.provider,
						}, " "),
					}
				end,
			}),
			sorter = t.conf.generic_sorter({}),
			attach_mappings = function(prompt_bufnr, map)
				return attach_live_preview(prompt_bufnr, map, {
					snapshot = snapshot,
					initial_key = current,
					get_state = function(color_entry)
						local state = vim.deepcopy(base)
						state.color = color_entry.id
						if color_entry.flavour then
							state.flavour = color_entry.flavour
						end
						return state, color_entry.id
					end,
					on_confirm = function(color_entry)
						if not color_entry then
							apply.restore(snapshot, { persist = true })
							return
						end
						local state = vim.deepcopy(base)
						state.color = color_entry.id
						if color_entry.flavour then
							state.flavour = color_entry.flavour
						end
						apply.apply(state, { persist = true, notify = true })
					end,
				})
			end,
		})
		:find()
end

M.open_flavours = M.open_colors

function M.open_advanced(working, snapshot)
	local t = telescope()
	working = vim.deepcopy(working or apply.current())
	snapshot = snapshot or vim.deepcopy(working)

	local picker
	local handed_off = false
	local finished = false

	local function refresh()
		picker:refresh(
			t.finders.new_table({
				results = advanced_rows(working),
				entry_maker = entry_maker,
			}),
			{ reset_prompt = false }
		)
	end

	picker = t.pickers.new({}, {
		prompt_title = "Advanced Theme (live apply, Esc cancels)",
		finder = t.finders.new_table({
			results = advanced_rows(working),
			entry_maker = entry_maker,
		}),
		sorter = t.conf.generic_sorter({}),
		attach_mappings = function(prompt_bufnr, map)
			local function cancel()
				if finished or handed_off then
					return
				end
				finished = true
				t.actions.close(prompt_bufnr)
				apply.restore(snapshot)
			end

			t.actions.select_default:replace(function()
				if finished then
					return
				end

				local entry = t.action_state.get_selected_entry()
				if not entry or not entry.value then
					return
				end

				local row = entry.value
				if row.kind == "info" then
					return
				end

				if row.kind == "action" and row.id == "save" then
					finished = true
					t.actions.close(prompt_bufnr)
					apply.apply(working, { persist = true, notify = true })
					return
				end

				if row.kind == "action" and row.id == "reset" then
					reset_advanced(working)
					apply.apply(working, { persist = false, notify = false })
					refresh()
					return
				end

				if row.kind == "option" and row.option.type == "bool" then
					options.toggle_bool(working, row.option)
					apply.apply(working, { persist = false, notify = false })
					refresh()
					return
				end

				if row.kind == "option" and row.option.type == "enum" then
					handed_off = true
					finished = true
					t.actions.close(prompt_bufnr)
					open_enum_picker(row.option, working, snapshot)
				end
			end)

			map({ "i", "n" }, "<Esc>", cancel)
			map("i", "<C-c>", cancel)

			vim.api.nvim_create_autocmd("BufLeave", {
				buffer = prompt_bufnr,
				once = true,
				callback = function()
					vim.schedule(function()
						if not finished and not handed_off then
							finished = true
							apply.restore(snapshot)
						end
					end)
				end,
			})

			return true
		end,
	})

	picker:find()
end

function M.open()
	local t = telescope()
	local current = apply.current()
	local current_meta = colors.get(current.color)
	local current_label = current_meta and colors.display_name(current_meta) or current.color

	local items = {
		{
			id = "colors",
			label = "Choose color",
			desc = "Current: " .. current_label .. "  (live preview)",
			action = function()
				M.open_colors()
			end,
		},
		{
			id = "advanced",
			label = "Advanced customization",
			desc = "Options for the active theme family  (live apply)",
			action = function()
				local state = apply.current()
				M.open_advanced(state, vim.deepcopy(state))
			end,
		},
	}

	t.pickers
		.new({}, {
			prompt_title = "Theme",
			finder = t.finders.new_table({
				results = items,
				entry_maker = function(entry)
					return {
						value = entry,
						display = string.format("%-24s  %s", entry.label, entry.desc),
						ordinal = entry.label .. " " .. entry.desc,
					}
				end,
			}),
			sorter = t.conf.generic_sorter({}),
			attach_mappings = function(prompt_bufnr)
				t.actions.select_default:replace(function()
					local selection = t.action_state.get_selected_entry()
					t.actions.close(prompt_bufnr)
					if selection and selection.value and selection.value.action then
						selection.value.action()
					end
				end)
				return true
			end,
		})
		:find()
end

return M
