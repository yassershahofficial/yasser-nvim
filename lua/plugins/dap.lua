return {
  "mfussenegger/nvim-dap",

  dependencies = {
    "rcarriga/nvim-dap-ui",
    "nvim-neotest/nvim-nio",
  },

  config = function()
    local dap = require("dap")
    local dapui = require("dapui")

    -- dap UI
    dapui.setup()

    dap.listeners.before.attach.dapui_config = function()
      dapui.open()
    end
    dap.listeners.before.launch.dapui_config = function()
      dapui.open()
    end
    dap.listeners.before.event_terminated.dapui_config = function()
      dapui.close()
    end
    dap.listeners.before.event_exited.dapui_config = function()
      dapui.close()
    end

    -- dap codelldb
    dap.adapters.codelldb = {
      type = "executable",
      command = vim.fn.stdpath("data") .. "/mason/bin/codelldb",
    }

    dap.configurations.cpp = {
      {
        name = "Codelldb: Current executable",
        type = "codelldb",
        request = "launch",

        program = function()
          return vim.fn.input("Executable: ")
        end,

        cwd = "${workspaceFolder}",
        stopOnEntry = false,
      },
    }

    vim.keymap.set("n", "<Leader>db", dap.toggle_breakpoint, {})
    vim.keymap.set("n", "<Leader>dc", dap.continue, {})
    vim.keymap.set("n", "<Leader>dn", dap.step_over, {})
    vim.keymap.set("n", "<Leader>dsi", dap.step_into, {})
    vim.keymap.set("n", "<Leader>dso", dap.step_out, {})
  end,
}
