local M = {}

-- Multi-repo color registry. `id` is what we persist in prefs.color.
M.list = {
	-- Catppuccin
	{
		id = "catppuccin-latte",
		label = "Latte",
		family = "Catppuccin",
		kind = "Light",
		desc = "Cream background with stronger accents",
		provider = "catppuccin",
		plugin = "catppuccin",
		colorscheme = "catppuccin-latte",
		lualine = "catppuccin-nvim",
		flavour = "latte",
	},
	{
		id = "catppuccin-frappe",
		label = "Frappe",
		family = "Catppuccin",
		kind = "Dark",
		desc = "Softest / most muted dark color",
		provider = "catppuccin",
		plugin = "catppuccin",
		colorscheme = "catppuccin-frappe",
		lualine = "catppuccin-nvim",
		flavour = "frappe",
	},
	{
		id = "catppuccin-macchiato",
		label = "Macchiato",
		family = "Catppuccin",
		kind = "Dark",
		desc = "Medium dark with clearer secondary text",
		provider = "catppuccin",
		plugin = "catppuccin",
		colorscheme = "catppuccin-macchiato",
		lualine = "catppuccin-nvim",
		flavour = "macchiato",
	},
	{
		id = "catppuccin-mocha",
		label = "Mocha",
		family = "Catppuccin",
		kind = "Dark",
		desc = "Deep classic Catppuccin look",
		provider = "catppuccin",
		plugin = "catppuccin",
		colorscheme = "catppuccin-mocha",
		lualine = "catppuccin-nvim",
		flavour = "mocha",
	},
	{
		id = "catppuccin-auto",
		label = "Auto",
		family = "Catppuccin",
		kind = "System",
		desc = "Follow vim background (light=latte, dark=mocha)",
		provider = "catppuccin",
		plugin = "catppuccin",
		colorscheme = "catppuccin",
		lualine = "catppuccin-nvim",
		flavour = "auto",
	},

	-- Tokyo Night
	{
		id = "tokyonight-night",
		label = "Night",
		family = "Tokyo Night",
		kind = "Dark",
		desc = "Classic Tokyo Night dark",
		provider = "tokyonight",
		plugin = "tokyonight.nvim",
		colorscheme = "tokyonight-night",
		lualine = "tokyonight",
		style = "night",
	},
	{
		id = "tokyonight-storm",
		label = "Storm",
		family = "Tokyo Night",
		kind = "Dark",
		desc = "Slightly lighter Tokyo Night dark",
		provider = "tokyonight",
		plugin = "tokyonight.nvim",
		colorscheme = "tokyonight-storm",
		lualine = "tokyonight",
		style = "storm",
	},
	{
		id = "tokyonight-moon",
		label = "Moon",
		family = "Tokyo Night",
		kind = "Dark",
		desc = "Cooler Tokyo Night dark",
		provider = "tokyonight",
		plugin = "tokyonight.nvim",
		colorscheme = "tokyonight-moon",
		lualine = "tokyonight",
		style = "moon",
	},
	{
		id = "tokyonight-day",
		label = "Day",
		family = "Tokyo Night",
		kind = "Light",
		desc = "Tokyo Night light variant",
		provider = "tokyonight",
		plugin = "tokyonight.nvim",
		colorscheme = "tokyonight-day",
		lualine = "tokyonight",
		style = "day",
	},

	-- Gruvbox
	{
		id = "gruvbox",
		label = "Gruvbox",
		family = "Gruvbox",
		kind = "Dark",
		desc = "Warm retro groove palette",
		provider = "gruvbox",
		plugin = "gruvbox.nvim",
		colorscheme = "gruvbox",
		lualine = "gruvbox",
	},

	-- Rose Pine
	{
		id = "rose-pine",
		label = "Main",
		family = "Rose Pine",
		kind = "Dark",
		desc = "Rose Pine default dark",
		provider = "rose-pine",
		plugin = "rose-pine",
		colorscheme = "rose-pine",
		lualine = "rose-pine",
		variant = "main",
	},
	{
		id = "rose-pine-moon",
		label = "Moon",
		family = "Rose Pine",
		kind = "Dark",
		desc = "Rose Pine softer dark",
		provider = "rose-pine",
		plugin = "rose-pine",
		colorscheme = "rose-pine-moon",
		lualine = "rose-pine",
		variant = "moon",
	},
	{
		id = "rose-pine-dawn",
		label = "Dawn",
		family = "Rose Pine",
		kind = "Light",
		desc = "Rose Pine light",
		provider = "rose-pine",
		plugin = "rose-pine",
		colorscheme = "rose-pine-dawn",
		lualine = "rose-pine",
		variant = "dawn",
	},
}

local by_id = {}
for _, entry in ipairs(M.list) do
	by_id[entry.id] = entry
end

function M.get(id)
	return by_id[id]
end

function M.is_valid(id)
	return by_id[id] ~= nil
end

function M.display_name(entry)
	if not entry then
		return "unknown"
	end
	return string.format("%s / %s", entry.family, entry.label)
end

--- Migrate legacy prefs.flavour values (mocha, latte, ...) to color ids.
function M.from_legacy_flavour(flavour)
	if not flavour or flavour == "" then
		return "catppuccin-mocha"
	end
	if by_id[flavour] then
		return flavour
	end
	local mapped = "catppuccin-" .. flavour
	if by_id[mapped] then
		return mapped
	end
	return "catppuccin-mocha"
end

return M
