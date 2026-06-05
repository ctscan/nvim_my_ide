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

		-- ── UI ────────────────────────────────────────────────────────────────────
		dapui.setup()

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

		dap.defaults.fallback.terminal_win_cmd = "belowright 12new"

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
			dap_configurations = {
				{
					type = "go",
					name = "Debug App (Console Output)",
					request = "launch",
					program = "${file}",
					console = "integratedTerminal",
				},
				{
					type = "go",
					name = "Debug Test (Console Output)",
					request = "launch",
					mode = "test",
					program = "${file}",
					console = "integratedTerminal",
				},
			},
		})

		---------------------------------------------------------------------------
		-- 3. C / C++ / RUST / ASM — Host binaries (codelldb)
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
				name = "Launch Compiled Binary",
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
		--
		-- 建構：
		--   cmake -DBOARD=BLUE_PILL  -DPROBE=stlink   -DCMAKE_TOOLCHAIN_FILE=cmake/arm-none-eabi.cmake -DCMAKE_BUILD_TYPE=Debug -B build/blue-stlink   && cmake --build build/blue-stlink
		--   cmake -DBOARD=BLUE_PILL  -DPROBE=jlink    -DCMAKE_TOOLCHAIN_FILE=cmake/arm-none-eabi.cmake -DCMAKE_BUILD_TYPE=Debug -B build/blue-jlink    && cmake --build build/blue-jlink
		--   cmake -DBOARD=BLUE_PILL  -DPROBE=jlink-ob -DCMAKE_TOOLCHAIN_FILE=cmake/arm-none-eabi.cmake -DCMAKE_BUILD_TYPE=Debug -B build/blue-jlink-ob && cmake --build build/blue-jlink-ob
		--   cmake -DBOARD=BLACK_PILL -DPROBE=stlink   -DCMAKE_TOOLCHAIN_FILE=cmake/arm-none-eabi.cmake -DCMAKE_BUILD_TYPE=Debug -B build/black-stlink  && cmake --build build/black-stlink
		--   cmake -DBOARD=BLACK_PILL -DPROBE=jlink    -DCMAKE_TOOLCHAIN_FILE=cmake/arm-none-eabi.cmake -DCMAKE_BUILD_TYPE=Debug -B build/black-jlink   && cmake --build build/black-jlink
		--   cmake -DBOARD=BLACK_PILL -DPROBE=jlink-ob -DCMAKE_TOOLCHAIN_FILE=cmake/arm-none-eabi.cmake -DCMAKE_BUILD_TYPE=Debug -B build/black-jlink-ob && cmake --build build/black-jlink-ob
		--
		-- 啟動 OpenOCD（先跑，再按 <leader>dc）：
		--   Blue Pill  stlink:    openocd -f debug/stlink.cfg   -f target/stm32f1x.cfg -c "init" -c "reset halt"
		--   Blue Pill  jlink:     openocd -f debug/jlink.cfg    -f target/stm32f1x.cfg -c "init" -c "reset halt"
		--   Black Pill jlink:     openocd -f debug/jlink.cfg    -f target/stm32f4x.cfg -c "init" -c "reset halt"
		--   Black Pill jlink-ob:  openocd -f debug/jlink-ob.cfg -f target/stm32f4x.cfg -c "init" -c "reset halt"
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
			local arch = (board == "black") and "armv7e-m" or "armv7-m"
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
						-- pretty printing
						text = "-enable-pretty-printing",
						ignoreFailures = false,
					},
					{
						-- 設定架構
						text = "set architecture " .. arch,
						ignoreFailures = true,
					},
				},
				-- 連上 OpenOCD 之後才執行 monitor 指令
				postRemoteConnectCommands = {
					{
						text = "monitor reset halt",
						ignoreFailures = false,
					},
					{
						text = "load",
						ignoreFailures = false,
					},
					{
						text = "monitor reset halt",
						ignoreFailures = false,
					},
					{
						text = "break Reset_Handler",
						ignoreFailures = false,
					},
				},
			}
		end

		local arm_embedded_config = {
			-- ── Blue Pill ──────────────────────────────────────────────────────────
			make_stm32_config("STM32 Blue Pill — ST-Link", "blue", "stlink"),
			make_stm32_config("STM32 Blue Pill — J-Link", "blue", "jlink"),
			make_stm32_config("STM32 Blue Pill — J-Link OB", "blue", "jlink-ob"),
			-- ── Black Pill ─────────────────────────────────────────────────────────
			make_stm32_config("STM32 Black Pill — ST-Link", "black", "stlink"),
			make_stm32_config("STM32 Black Pill — J-Link", "black", "jlink"),
			make_stm32_config("STM32 Black Pill — J-Link OB", "black", "jlink-ob"),
		}

		-- 合併 host 與 embedded 設定
		dap.configurations.c = vim.list_extend(compiled_lang_config, arm_embedded_config)
		dap.configurations.cpp = dap.configurations.c
		dap.configurations.rust = vim.list_extend(compiled_lang_config, arm_embedded_config)
		dap.configurations.asm = vim.list_extend(compiled_lang_config, arm_embedded_config)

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

		-- Go 專屬
		keymap.set("n", "<leader>dgt", function()
			require("dap-go").debug_test()
		end, { desc = "DAP Go: Debug Current Test" })

		keymap.set("n", "<leader>dgl", function()
			require("dap-go").debug_last_test()
		end, { desc = "DAP Go: Debug Last Test" })
	end,
}
