return {
	"nvimdev/dashboard-nvim",
	lazy = false, -- As https://github.com/nvimdev/dashboard-nvim/pull/450, dashboard-nvim shouldn't be lazy-loaded to properly handle stdin.
	opts = function()
		-- dos_rebel figlet "Ynvim"; pad lines so doom theme centers the block as one unit
		local logo = [[
 █████ █████                         ███                 
░░███ ░░███                         ░░░                  
 ░░███ ███   ████████   █████ █████ ████  █████████████  
  ░░█████   ░░███░░███ ░░███ ░░███ ░░███ ░░███░░███░░███ 
   ░░███     ░███ ░███  ░███  ░███  ░███  ░███ ░███ ░███ 
    ░███     ░███ ░███  ░░███ ███   ░███  ░███ ░███ ░███ 
    █████    ████ █████  ░░█████    █████ █████░███ █████
   ░░░░░    ░░░░ ░░░░░    ░░░░░    ░░░░░ ░░░░░ ░░░ ░░░░░ 
]]

		logo = string.rep("\n", 8) .. logo .. "\n\n"

		local header = vim.split(logo, "\n")
		local header_width = 0
		for _, line in ipairs(header) do
			header_width = math.max(header_width, vim.fn.strdisplaywidth(line))
		end
		for i, line in ipairs(header) do
			local pad = header_width - vim.fn.strdisplaywidth(line)
			if pad > 0 then
				header[i] = line .. string.rep(" ", pad)
			end
		end

		local opts = {
			theme = "doom",
			hide = {
				-- this is taken care of by lualine
				-- enabling this messes up the actual laststatus setting after loading a file
				statusline = false,
			},
			config = {
				header = header,
        -- stylua: ignore
        center = {
          { action = "Telescope find_files", desc = " Find File", icon = " ", key = "f" },
          { action = "ene | startinsert", desc = " New File", icon = " ", key = "n" },
          { action = "Telescope oldfiles", desc = " Recent Files", icon = " ", key = "r" },
          { action = "Telescope live_grep", desc = " Find Text", icon = " ", key = "g" },
          { action = "Telescope find_files cwd=" .. vim.fn.stdpath("config"), desc = " Config", icon = " ", key = "c" },
          { action = function() require("settings.picker").open() end, desc = " Settings  <leader>th", icon = " ", key = "s" },
          { action = "Lazy", desc = " Lazy", icon = "󰒲 ", key = "l" },
          { action = function() vim.api.nvim_input("<cmd>qa<cr>") end, desc = " Quit", icon = " ", key = "q" },
        },
				footer = function()
					local stats = require("lazy").stats()
					local ms = (math.floor(stats.startuptime * 100 + 0.5) / 100)
					return { "⚡ Neovim loaded " .. stats.loaded .. "/" .. stats.count .. " plugins in " .. ms .. "ms" }
				end,
			},
		}

		for _, button in ipairs(opts.config.center) do
			button.desc = button.desc .. string.rep(" ", math.max(1, 32 - #button.desc))
			button.key_format = "  %s"
		end

		-- Re-center dashboard when splits (e.g. Neo-tree, Cursor Agent) open/close,
		-- and restore window-local options when that window switches to a normal buffer.
		local last_dash_width = {}
		local dash_wins = {}
		local dash_group = vim.api.nvim_create_augroup("ynvim_dashboard_resize", { clear = true })

		vim.api.nvim_create_autocmd("FileType", {
			group = dash_group,
			pattern = "dashboard",
			callback = function()
				local win = vim.api.nvim_get_current_win()
				dash_wins[win] = true
			end,
		})

		vim.api.nvim_create_autocmd("BufWinEnter", {
			group = dash_group,
			callback = function(ev)
				local win = vim.api.nvim_get_current_win()
				if not dash_wins[win] then
					return
				end
				if vim.bo[ev.buf].filetype == "dashboard" or vim.bo[ev.buf].buftype ~= "" then
					return
				end
				dash_wins[win] = nil
				last_dash_width[win] = nil

				local ok, settings = pcall(require, "settings.apply")
				local editor = ok and settings.current().editor or nil
				local wo = vim.wo[win]
				if editor then
					wo.number = editor.line_numbers ~= "off"
					wo.relativenumber = editor.line_numbers == "relative"
					wo.wrap = editor.wrap
					wo.linebreak = editor.wrap
					wo.cursorline = editor.cursorline
				else
					wo.number = vim.go.number
					wo.relativenumber = vim.go.relativenumber
					wo.wrap = vim.go.wrap
					wo.linebreak = vim.go.linebreak
					wo.cursorline = vim.go.cursorline
				end
				wo.signcolumn = "auto"
			end,
		})

		vim.api.nvim_create_autocmd("WinResized", {
			group = dash_group,
			callback = function()
				vim.schedule(function()
					local prev_win = vim.api.nvim_get_current_win()
					for _, win in ipairs(vim.api.nvim_list_wins()) do
						if vim.api.nvim_win_is_valid(win) then
							local buf = vim.api.nvim_win_get_buf(win)
							if vim.bo[buf].filetype == "dashboard" then
								dash_wins[win] = true
								local w = vim.api.nvim_win_get_width(win)
								if last_dash_width[win] ~= w then
									last_dash_width[win] = w
									vim.api.nvim_win_call(win, function()
										vim.wo[win].wrap = false
										vim.wo[win].number = false
										vim.wo[win].relativenumber = false
										vim.wo[win].cursorline = false
										vim.wo[win].signcolumn = "no"
										pcall(vim.cmd, "Dashboard")
									end)
								end
							end
						end
					end
					if vim.api.nvim_win_is_valid(prev_win) then
						vim.api.nvim_set_current_win(prev_win)
					end
				end)
			end,
		})

		-- open dashboard after closing lazy
		if vim.o.filetype == "lazy" then
			vim.api.nvim_create_autocmd("WinClosed", {
				pattern = tostring(vim.api.nvim_get_current_win()),
				once = true,
				callback = function()
					vim.schedule(function()
						vim.api.nvim_exec_autocmds("UIEnter", { group = "dashboard" })
					end)
				end,
			})
		end

		return opts
	end,
}
