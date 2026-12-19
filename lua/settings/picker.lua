local apply = require("settings.apply")
local options = require("settings.options")
local prefs = require("settings.prefs")
local theme_apply = require("theme.apply")
local theme_colors = require("theme.colors")
local theme_picker = require("theme.picker")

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

local function category_rows(cat, working)
	local rows = {
		{
			kind = "action",
			id = "save",
			label = "Save & close",
			desc = "Persist current " .. cat.label .. " settings",
		},
		{
			kind = "action",
			id = "reset",
			label = "Reset " .. cat.label .. " defaults",
			desc = "Restore default values for this section (live)",
		},
	}

	for _, option in ipairs(cat.items) do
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
		display = string.format("%-30s  %s", entry.label, entry.desc or ""),
		ordinal = table.concat({ entry.label, entry.desc or "", entry.id or "" }, " "),
	}
end

local function enum_index(option, current_value)
	for i, entry in ipairs(option.values or {}) do
		if entry.id == current_value then
			return i
		end
	end
	return 1
end

local function reopen_category(cat_id, next_state, root_snapshot)
	vim.schedule(function()
		M.open_category(cat_id, next_state, root_snapshot)
	end)
end

local function open_enum_picker(cat_id, option, working, root_snapshot)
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
						reopen_category(cat_id, state, root_snapshot)
					end,
					on_cancel = function(restored)
						reopen_category(cat_id, restored or enum_snapshot, root_snapshot)
					end,
				})
			end,
		})
		:find()
end

function M.open_category(cat_id, working, snapshot)
	local cat = options.category(cat_id)
	if not cat then
		return
	end

	local t = telescope()
	working = vim.deepcopy(working or apply.current())
	snapshot = snapshot or vim.deepcopy(working)

	local picker
	local handed_off = false
	local finished = false

	local function refresh()
		picker:refresh(
			t.finders.new_table({
				results = category_rows(cat, working),
				entry_maker = entry_maker,
			}),
			{ reset_prompt = false }
		)
	end

	picker = t.pickers.new({}, {
		prompt_title = cat.label .. " (live apply, Esc cancels)",
		finder = t.finders.new_table({
			results = category_rows(cat, working),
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

				if row.kind == "action" and row.id == "save" then
					finished = true
					t.actions.close(prompt_bufnr)
					apply.apply(working, { persist = true, notify = cat.label .. " settings saved" })
					return
				end

				if row.kind == "action" and row.id == "reset" then
					local defaults = prefs.defaults()
					working[cat.id] = vim.deepcopy(defaults[cat.id])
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
					open_enum_picker(cat.id, row.option, working, snapshot)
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

local function open_reset_confirm()
	local t = telescope()
	local items = {
		{
			id = "cancel",
			label = "Cancel",
			desc = "Keep current settings and return",
			action = function()
				vim.schedule(M.open)
			end,
		},
		{
			id = "confirm",
			label = "Reset all settings",
			desc = "Restore default theme and all settings immediately",
			action = function()
				apply.reset_all()
			end,
		},
	}

	t.pickers
		.new({}, {
			prompt_title = "Reset all settings?",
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

function M.open()
	local t = telescope()
	local current_theme = theme_apply.current()
	local theme_meta = theme_colors.get(current_theme.color)
	local theme_label = theme_meta and theme_colors.display_name(theme_meta) or current_theme.color

	local items = {
		{
			id = "theme",
			label = "Theme",
			desc = "Current: " .. theme_label .. "  (color & appearance)",
			action = function()
				theme_picker.open()
			end,
		},
	}

	for _, cat in ipairs(options.categories) do
		items[#items + 1] = {
			id = cat.id,
			label = cat.label,
			desc = cat.desc,
			action = function()
				local state = apply.current()
				M.open_category(cat.id, state, vim.deepcopy(state))
			end,
		}
	end

	items[#items + 1] = {
		id = "reset_all",
		label = "Reset all settings",
		desc = "Restore default theme and all settings",
		action = function()
			open_reset_confirm()
		end,
	}

	t.pickers
		.new({}, {
			prompt_title = "Settings",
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
