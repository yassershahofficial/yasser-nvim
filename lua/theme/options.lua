local M = {}

-- Advanced options shown in the theme picker.
-- path: dotted path into prefs
-- type: "bool" | "enum"
-- providers: nil = all, or list of provider ids that support the option
M.list = {
	{
		id = "transparent_background",
		label = "Transparent background",
		desc = "Disable editor background color",
		type = "bool",
		path = { "transparent_background" },
		providers = { "catppuccin", "tokyonight", "gruvbox", "rose-pine" },
	},
	{
		id = "term_colors",
		label = "Terminal colors",
		desc = "Set g:terminal_color_* from the palette",
		type = "bool",
		path = { "term_colors" },
		providers = { "catppuccin", "tokyonight" },
	},
	{
		id = "dim_inactive_enabled",
		label = "Dim inactive windows",
		desc = "Shade inactive split backgrounds",
		type = "bool",
		path = { "dim_inactive", "enabled" },
		providers = { "catppuccin" },
	},
	{
		id = "dim_inactive_shade",
		label = "Dim shade",
		desc = "Darken or lighten inactive windows",
		type = "enum",
		path = { "dim_inactive", "shade" },
		providers = { "catppuccin" },
		values = {
			{ id = "dark", label = "Dark" },
			{ id = "light", label = "Light" },
		},
	},
	{
		id = "dim_inactive_percentage",
		label = "Dim amount",
		desc = "How strong inactive dimming is",
		type = "enum",
		path = { "dim_inactive", "percentage" },
		providers = { "catppuccin" },
		values = {
			{ id = 0.10, label = "10%" },
			{ id = 0.15, label = "15%" },
			{ id = 0.25, label = "25%" },
			{ id = 0.35, label = "35%" },
		},
	},
	{
		id = "float_transparent",
		label = "Transparent floats",
		desc = "Floating windows use no background",
		type = "bool",
		path = { "float", "transparent" },
		providers = { "catppuccin" },
	},
	{
		id = "float_solid",
		label = "Solid floats",
		desc = "Use solid float styling (winborder)",
		type = "bool",
		path = { "float", "solid" },
		providers = { "catppuccin" },
	},
	{
		id = "no_italic",
		label = "Disable italics",
		desc = "Force no italic highlight styles",
		type = "bool",
		path = { "no_italic" },
		providers = { "catppuccin", "gruvbox", "rose-pine" },
	},
	{
		id = "no_bold",
		label = "Disable bold",
		desc = "Force no bold highlight styles",
		type = "bool",
		path = { "no_bold" },
		providers = { "catppuccin", "gruvbox", "rose-pine" },
	},
	{
		id = "no_underline",
		label = "Disable underline",
		desc = "Force no underline highlight styles",
		type = "bool",
		path = { "no_underline" },
		providers = { "catppuccin" },
	},
}

function M.for_provider(provider)
	local filtered = {}
	for _, option in ipairs(M.list) do
		if not option.providers then
			filtered[#filtered + 1] = option
		else
			for _, allowed in ipairs(option.providers) do
				if allowed == provider then
					filtered[#filtered + 1] = option
					break
				end
			end
		end
	end
	return filtered
end

local function get_path(tbl, path)
	local cur = tbl
	for _, key in ipairs(path) do
		if type(cur) ~= "table" then
			return nil
		end
		cur = cur[key]
	end
	return cur
end

local function set_path(tbl, path, value)
	local cur = tbl
	for i = 1, #path - 1 do
		local key = path[i]
		if type(cur[key]) ~= "table" then
			cur[key] = {}
		end
		cur = cur[key]
	end
	cur[path[#path]] = value
end

function M.get(state, option)
	return get_path(state, option.path)
end

function M.set(state, option, value)
	set_path(state, option.path, value)
end

function M.toggle_bool(state, option)
	M.set(state, option, not M.get(state, option))
end

function M.format_value(option, value)
	if option.type == "bool" then
		return value and "on" or "off"
	end

	if option.values then
		for _, item in ipairs(option.values) do
			if item.id == value then
				return item.label
			end
		end
	end

	return tostring(value)
end

return M
