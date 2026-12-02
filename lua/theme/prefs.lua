local colors = require("theme.colors")

local M = {}

local path = vim.fn.stdpath("state") .. "/ynvim-theme.json"

local defaults = {
	color = "catppuccin-mocha",
	-- Kept for migration / Catppuccin helpers; prefer `color`.
	flavour = "mocha",
	transparent_background = false,
	term_colors = true,
	dim_inactive = {
		enabled = true,
		shade = "dark",
		percentage = 0.15,
	},
	float = {
		transparent = false,
		solid = false,
	},
	no_italic = false,
	no_bold = false,
	no_underline = false,
}

local function normalize(prefs)
	local merged = vim.tbl_deep_extend("force", M.defaults(), prefs or {})

	if (not merged.color or merged.color == "") and merged.flavour then
		merged.color = colors.from_legacy_flavour(merged.flavour)
	end

	if not colors.is_valid(merged.color) then
		merged.color = "catppuccin-mocha"
	end

	local entry = colors.get(merged.color)
	if entry and entry.flavour then
		merged.flavour = entry.flavour
	end

	return merged
end

function M.path()
	return path
end

function M.defaults()
	return vim.deepcopy(defaults)
end

function M.load()
	local ok, data = pcall(vim.fn.readfile, path)
	if not ok or not data or #data == 0 then
		return M.defaults()
	end

	local decoded_ok, prefs = pcall(vim.json.decode, table.concat(data, "\n"))
	if not decoded_ok or type(prefs) ~= "table" then
		return M.defaults()
	end

	return normalize(prefs)
end

function M.save(prefs)
	local merged = normalize(prefs or {})
	local encoded = vim.json.encode(merged)
	vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
	vim.fn.writefile({ encoded }, path)
	return merged
end

return M
