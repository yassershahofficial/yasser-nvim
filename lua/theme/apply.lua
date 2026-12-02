local prefs = require("theme.prefs")
local colors = require("theme.colors")
local static = require("theme.static")

local M = {}

local last_catppuccin_opts = nil

local function copy(value)
	return vim.deepcopy(value)
end

local function options_equal(a, b)
	return vim.deep_equal(a, b)
end

function M.current()
	return prefs.load()
end

function M.current_color()
	return M.current().color
end

function M.current_flavour()
	return M.current().flavour
end

function M.snapshot()
	return copy(M.current())
end

function M.ensure_plugin(plugin_name)
	if not plugin_name then
		return true
	end

	local ok_lazy, lazy = pcall(require, "lazy")
	if ok_lazy and lazy.load then
		pcall(function()
			lazy.load({ plugins = { plugin_name } })
		end)
	end

	return true
end

function M.build_catppuccin_options(state)
	state = state or M.current()
	local entry = colors.get(state.color)
	local flavour = (entry and entry.flavour) or state.flavour or "mocha"

	return {
		flavour = flavour,
		background = copy(static.background),
		transparent_background = state.transparent_background and true or false,
		term_colors = state.term_colors and true or false,
		dim_inactive = {
			enabled = state.dim_inactive.enabled and true or false,
			shade = state.dim_inactive.shade or "dark",
			percentage = state.dim_inactive.percentage or 0.15,
		},
		float = {
			transparent = state.float.transparent and true or false,
			solid = state.float.solid and true or false,
		},
		no_italic = state.no_italic and true or false,
		no_bold = state.no_bold and true or false,
		no_underline = state.no_underline and true or false,
		custom_highlights = static.custom_highlights,
		integrations = copy(static.integrations),
	}
end

-- Backward-compatible alias.
M.build_options = M.build_catppuccin_options

local function without_flavour(built)
	local opts = copy(built)
	opts.flavour = nil
	return opts
end

local function apply_catppuccin(state, entry)
	M.ensure_plugin(entry.plugin)
	local catppuccin = require("catppuccin")
	local built = M.build_catppuccin_options(state)
	local compile_needed = last_catppuccin_opts == nil
		or not options_equal(without_flavour(built), without_flavour(last_catppuccin_opts))

	for key, value in pairs(built) do
		catppuccin.options[key] = value
	end

	if compile_needed then
		catppuccin.compile()
		last_catppuccin_opts = copy(built)
	end

	catppuccin.options.flavour = built.flavour
	if built.flavour == "auto" then
		vim.cmd.colorscheme("catppuccin")
	else
		vim.cmd.colorscheme("catppuccin-" .. built.flavour)
	end
end

local function apply_tokyonight(state, entry)
	M.ensure_plugin(entry.plugin)
	local ok, tokyonight = pcall(require, "tokyonight")
	if ok then
		tokyonight.setup({
			style = entry.style or "night",
			transparent = state.transparent_background and true or false,
			terminal_colors = state.term_colors ~= false,
		})
	end
	vim.cmd.colorscheme(entry.colorscheme)
end

local function apply_gruvbox(state, entry)
	M.ensure_plugin(entry.plugin)
	local ok, gruvbox = pcall(require, "gruvbox")
	if ok then
		gruvbox.setup({
			transparent_mode = state.transparent_background and true or false,
			italic = {
				strings = not state.no_italic,
				comments = not state.no_italic,
				operators = false,
				folds = not state.no_italic,
			},
			bold = not state.no_bold,
		})
	end
	vim.o.background = entry.kind == "Light" and "light" or "dark"
	vim.cmd.colorscheme(entry.colorscheme)
end

local function apply_rose_pine(state, entry)
	M.ensure_plugin(entry.plugin)
	local ok, rose = pcall(require, "rose-pine")
	if ok then
		rose.setup({
			variant = entry.variant or "main",
			dark_variant = entry.variant == "moon" and "moon" or "main",
			styles = {
				bold = not state.no_bold,
				italic = not state.no_italic,
				transparency = state.transparent_background and true or false,
			},
		})
	end
	vim.cmd.colorscheme(entry.colorscheme)
end

local providers = {
	catppuccin = apply_catppuccin,
	tokyonight = apply_tokyonight,
	gruvbox = apply_gruvbox,
	["rose-pine"] = apply_rose_pine,
}

function M.refresh_lualine(lualine_theme)
	local ok_lualine, lualine = pcall(require, "lualine")
	if not ok_lualine then
		return
	end

	local theme = lualine_theme or "auto"
	if type(theme) == "string" and theme ~= "auto" then
		package.loaded["lualine.themes." .. theme] = nil
		local ok_theme, loaded = pcall(require, "lualine.themes." .. theme)
		if ok_theme then
			theme = loaded
		else
			theme = "auto"
		end
	end

	local cfg = lualine.get_config()
	cfg.options.theme = theme
	lualine.setup(cfg)
end

--- Apply a full theme state across providers.
function M.apply(state, opts)
	opts = opts or {}
	state = vim.tbl_deep_extend("force", prefs.defaults(), state or {})

	if not colors.is_valid(state.color) then
		-- Legacy: colour id might still be a raw catppuccin flavour.
		state.color = colors.from_legacy_flavour(state.color or state.flavour)
	end

	local entry = colors.get(state.color)
	if not entry then
		vim.notify("Unknown color: " .. tostring(state.color), vim.log.levels.ERROR)
		return false
	end

	if entry.flavour then
		state.flavour = entry.flavour
	end

	local apply_fn = providers[entry.provider]
	if not apply_fn then
		vim.notify("No provider for color: " .. entry.id, vim.log.levels.ERROR)
		return false
	end

	local ok, err = pcall(apply_fn, state, entry)
	if not ok then
		vim.notify("Failed to apply theme: " .. tostring(err), vim.log.levels.ERROR)
		return false
	end

	M.refresh_lualine(entry.lualine)

	if opts.persist then
		prefs.save(state)
	end

	if opts.notify then
		vim.notify("Theme: " .. colors.display_name(entry), vim.log.levels.INFO)
	end

	return true
end

function M.restore(state, opts)
	opts = opts or {}
	return M.apply(state, {
		persist = opts.persist == true,
		notify = false,
	})
end

function M.apply_color(color_id, opts)
	opts = opts or {}
	local state = M.current()
	state.color = color_id
	return M.apply(state, {
		persist = opts.persist ~= false,
		notify = opts.notify ~= false,
	})
end

-- Backward-compatible alias.
function M.apply_flavour(flavour_or_color, opts)
	local color_id = colors.from_legacy_flavour(flavour_or_color)
	return M.apply_color(color_id, opts)
end

function M.setup_from_prefs()
	local state = M.current()
	local entry = colors.get(state.color)

	-- Pre-configure Catppuccin so first load is compiled even if another theme is active.
	local ok_cat, catppuccin = pcall(require, "catppuccin")
	if ok_cat then
		local built = M.build_catppuccin_options(state)
		catppuccin.setup(built)
		last_catppuccin_opts = copy(built)
	end

	M.apply(state, { persist = false, notify = false })

	vim.api.nvim_create_autocmd("User", {
		pattern = "VeryLazy",
		once = true,
		callback = function()
			local current = colors.get(M.current_color())
			M.refresh_lualine(current and current.lualine or "auto")
		end,
	})
end

return M
