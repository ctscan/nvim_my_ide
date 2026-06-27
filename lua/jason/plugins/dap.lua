return {
	"mfussenegger/nvim-dap",
	dependencies = {
		"rcarriga/nvim-dap-ui",
		"nvim-neotest/nvim-nio",
		"williamboman/mason.nvim",
		"mfussenegger/nvim-dap-python",
		"leoluz/nvim-dap-go",
	},
	config = function()
		local dap = require("dap")
		local dapui = require("dapui")

		-- ── UI 設定 ──────────────────────────────────────────────────────────────
		dapui.setup({
			layouts = {
				{
					elements = {
						{ id = "scopes", size = 0.25 },
						{ id = "breakpoints", size = 0.25 },
						{ id = "stacks", size = 0.25 },
						{ id = "watches", size = 0.25 },
					},
					position = "left",
					size = 40,
				},
				{
					elements = {
						{ id = "repl", size = 0.5 },
						{ id = "console", size = 0.5 },
					},
					position = "bottom",
					size = 12,
				},
			},
		})

		-- 自動開啟/關閉 UI 面板
		dap.listeners.after.event_initialized["dapui_config"] = function()
			dapui.open()
		end
		dap.listeners.before.event_terminated["dapui_config"] = function()
			dapui.close()
		end
		dap.listeners.before.event_exited["dapui_config"] = function()
			dapui.close()
		end

		vim.fn.sign_define("DapBreakpoint", { text = "🔴", texthl = "", linehl = "", numhl = "" })
		vim.fn.sign_define("DapStopped", { text = "▶️", texthl = "", linehl = "", numhl = "" })

		---------------------------------------------------------------------------
		-- 1. PYTHON
		---------------------------------------------------------------------------
		require("dap-python").setup("~/.local/share/nvim/mason/packages/debugpy/venv/bin/python")

		---------------------------------------------------------------------------
		-- 2. GO
		---------------------------------------------------------------------------
		require("dap-go").setup({
			delve = {
				path = "dlv",
				initialize_timeout_sec = 20,
			},
		})

		dap.configurations.go = {
			{
				type = "go",
				name = "Debug App (DAP Console Fix)",
				request = "launch",
				program = "${file}",
				outputMode = "remote",
				console = "internalConsole",
			},
			{
				type = "go",
				name = "Debug Test (DAP Console Fix)",
				request = "launch",
				mode = "test",
				program = "${file}",
				outputMode = "remote",
				console = "internalConsole",
			},
		}

		---------------------------------------------------------------------------
		-- 3. C / C++ / RUST — Host binaries (codelldb)
		---------------------------------------------------------------------------
		dap.adapters.codelldb = {
			type = "server",
			port = "${port}",
			executable = {
				command = vim.fn.stdpath("data") .. "/mason/bin/codelldb",
				args = { "--port", "${port}" },
			},
		}

		local compiled_lang_config = {
			{
				name = "Launch Host Compiled Binary",
				type = "codelldb",
				request = "launch",
				program = function()
					return vim.fn.input("Path to executable: ", vim.fn.getcwd() .. "/", "file")
				end,
				cwd = "${workspaceFolder}",
				stopOnEntry = false,
				args = {},
			},
		}

		---------------------------------------------------------------------------
		-- 4. STM32 Embedded — cpptools (OpenDebugAD7) + arm-none-eabi-gdb + OpenOCD
		---------------------------------------------------------------------------

		-- cpptools adapter（支援 MIMode gdb，可正確處理 ARM bare-metal）
		dap.adapters.cppdbg = {
			type = "executable",
			id = "cppdbg",
			command = vim.fn.stdpath("data") .. "/mason/bin/OpenDebugAD7",
		}

		-- 自動搜尋 build/<board>-<probe>/*.elf
		local function find_elf(board, probe)
			local build_dir = vim.fn.getcwd() .. "/build/" .. board .. "-" .. probe
			local elf = vim.fn.glob(build_dir .. "/*.elf")
			if elf ~= "" then
				return elf
			end
			return vim.fn.input("Path to ELF: ", build_dir .. "/", "file")
		end

		local function make_stm32_config(name, board, probe)
			return {
				name = name,
				type = "cppdbg",
				request = "launch",
				program = function()
					return find_elf(board, probe)
				end,
				cwd = "${workspaceFolder}",
				stopAtEntry = true,
				MIMode = "gdb",
				miDebuggerPath = "arm-none-eabi-gdb",
				miDebuggerServerAddress = "localhost:3333",
				setupCommands = {
					{
						text = "-enable-pretty-printing",
						ignoreFailures = true,
					},
					{
						text = "set remotetimeout 10",
						ignoreFailures = true,
					},
				},
				postRemoteConnectCommands = {
					{ text = "monitor reset halt", ignoreFailures = false },
					{ text = "load", ignoreFailures = false },
					{ text = "monitor reset halt", ignoreFailures = false },
					{ text = "delete breakpoints", ignoreFailures = true },
					{ text = "break Reset_Handler", ignoreFailures = false },
				},
			}
		end

		local arm_embedded_config = {
			-- ── Blue Pill (STM32F103C8T6, Cortex-M3) ──────────────────────────────
			make_stm32_config("STM32 Blue Pill — ST-Link", "blue", "stlink"),
			make_stm32_config("STM32 Blue Pill — J-Link", "blue", "jlink"),
			make_stm32_config("STM32 Blue Pill — J-Link OB", "blue", "jlink-ob"),
			-- ── Black Pill (STM32F411CEU6, Cortex-M4F) ────────────────────────────
			make_stm32_config("STM32 Black Pill — ST-Link", "black", "stlink"),
			make_stm32_config("STM32 Black Pill — J-Link", "black", "jlink"),
			make_stm32_config("STM32 Black Pill — J-Link OB", "black", "jlink-ob"),
			-- ── Green Pill (STM32F072CBT6, Cortex-M0) ─────────────────────────────
			make_stm32_config("STM32 Green Pill — ST-Link", "green", "stlink"),
			make_stm32_config("STM32 Green Pill — J-Link", "green", "jlink"),
			make_stm32_config("STM32 Green Pill — J-Link OB", "green", "jlink-ob"),
		}

		local function get_combined_configs()
			local result = {}
			for _, v in ipairs(compiled_lang_config) do
				table.insert(result, v)
			end
			for _, v in ipairs(arm_embedded_config) do
				table.insert(result, v)
			end
			return result
		end

		-- 將啟動設定指派給主要開發語言
		local configs = get_combined_configs()
		dap.configurations.c = configs
		dap.configurations.cpp = configs
		dap.configurations.rust = configs

		-- 【修正】ASM 檔案不需要獨立的 Launch 選單，除錯啟動通常從 C 的 main 開始。
		-- 如果你人在 .s / .asm 檔案想直接按下續接，讓它共用 C 的配置，避免重複詢問。
		dap.configurations.asm = configs

		---------------------------------------------------------------------------
		-- 5. 關鍵防禦：阻斷 dapui 內部特殊虛窗引發的錯誤提示
		---------------------------------------------------------------------------
		local dapui_types = {
			"dapui_console",
			"dapui_watches",
			"dapui_stacks",
			"dapui_breakpoints",
			"dapui_variables",
			"dap-repl",
		}
		for _, ft in ipairs(dapui_types) do
			dap.configurations[ft] = {}
		end

		---------------------------------------------------------------------------
		-- KEYMAPS
		---------------------------------------------------------------------------
		local keymap = vim.keymap

		keymap.set("n", "<leader>db", dap.toggle_breakpoint, { desc = "DAP: Toggle Breakpoint" })
		keymap.set("n", "<leader>dc", dap.continue, { desc = "DAP: Start/Continue" })
		keymap.set("n", "<leader>di", dap.step_into, { desc = "DAP: Step Into" })
		keymap.set("n", "<leader>do", dap.step_over, { desc = "DAP: Step Over" })
		keymap.set("n", "<leader>dt", dap.terminate, { desc = "DAP: Terminate Session" })
		keymap.set("n", "<leader>du", dapui.toggle, { desc = "DAP: Toggle UI" })
		keymap.set("n", "<leader>dr", dap.repl.open, { desc = "DAP: Open REPL" })

		-- ── 組合語言專用單步除錯（GDB / LLDB 原生指令版） ─────────────────────────────

		keymap.set("n", "<leader>dsi", function()
			local dap = require("dap")
			local session = dap.session()
			if session then
				local adapter_type = session.config.type
				if adapter_type == "codelldb" then
					-- LLDB 的指令級步進（Step Into Instruction）
					dap.repl.execute("si")
					-- 步進後自動刷新並印出最新 ASM
					dap.repl.execute("disassemble --frame")
				else
					-- GDB 的指令級步進（Step Into Instruction）
					dap.repl.execute("stepi")
					-- 步進後自動刷新並印出最新 ASM
					dap.repl.execute("disassemble $pc-20, $pc+20")
				end
			end
		end, { desc = "DAP ASM: Step Into Instruction" })

		keymap.set("n", "<leader>dso", function()
			local dap = require("dap")
			local session = dap.session()
			if session then
				local adapter_type = session.config.type
				if adapter_type == "codelldb" then
					-- LLDB 的指令級跳過（Step Over Instruction）
					dap.repl.execute("ni")
					-- 步進後自動刷新並印出最新 ASM
					dap.repl.execute("disassemble --frame")
				else
					-- GDB 的指令級跳過（Step Over Instruction）
					dap.repl.execute("nexti")
					-- 步進後自動刷新並印出最新 ASM
					dap.repl.execute("disassemble $pc-20, $pc+20")
				end
			end
		end, { desc = "DAP ASM: Step Over Instruction" })

		-- 【修正版】確保 LLDB/GDB 能正確辨識並執行反組譯指令
		keymap.set("n", "<leader>da", function()
			local session = dap.session()
			if not session then
				print("沒有正在執行的除錯 Session！")
				return
			end

			-- 確保 REPL 視窗是開啟的
			dap.repl.open()

			local adapter_type = session.config.type
			if adapter_type == "codelldb" then
				-- 在 codelldb 中，使用 `dap.repl.execute` 來強制執行除錯器原生指令
				-- 或者是透過在指令前加上 `?`（如 `?disassemble`）來告知它這是 CLI command
				dap.repl.execute("disassemble --frame")
			else
				-- GDB (STM32 cppdbg)
				dap.repl.execute("disassemble $pc-40, $pc+40")
			end
		end, { desc = "DAP: Send ASM Disassembly to REPL" })

		-- Go 專用
		keymap.set("n", "<leader>dgt", function()
			require("dap-go").debug_test()
		end, { desc = "DAP Go: Debug Current Test" })

		keymap.set("n", "<leader>dgl", function()
			require("dap-go").debug_last_test()
		end, { desc = "DAP Go: Debug Last Test" })
	end,
}
