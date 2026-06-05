return {
	"williamboman/mason.nvim",
	dependencies = {
		"williamboman/mason-lspconfig.nvim",
		"WhoIsSethDaniel/mason-tool-installer.nvim",
	},
	config = function()
		-- import mason
		local mason = require("mason")

		-- import mason-lspconfig
		local mason_lspconfig = require("mason-lspconfig")

		local mason_tool_installer = require("mason-tool-installer")

		-- enable mason and configure icons
		mason.setup({
			ui = {
				icons = {
					package_installed = "✓",
					package_pending = "➜",
					package_uninstalled = "✗",
				},
			},
		})

		-- Configure LSP installations via mason-lspconfig
		mason_lspconfig.setup({
			-- list of servers for mason to install
			ensure_installed = {
				"ts_ls",
				"html",
				"cssls",
				"tailwindcss",
				"svelte",
				"lua_ls",
				"graphql",
				"emmet_ls",
				"prismals",
				"pyright",
				"clangd", -- Added: Crucial for C/C++ and Embedded ARM platforms
			},
		})

		-- Configure Formatters & Linters via mason-tool-installer
		mason_tool_installer.setup({
			ensure_installed = {
				"prettier", -- prettier formatter
				"stylua", -- lua formatter
				"isort", -- python formatter
				"black", -- python formatter
				--"pylint", -- python linter
				"ruff", -- python linter
				"eslint_d", -- js linter
				"debugpy", -- Python Debugger engine (for dap.lua)
				"delve", -- Go Debugger engine (for dap.lua)
				"codelldb", -- C, Rust, and ASM Debugger engine (for dap.lua)
			},
		})
	end,
}
