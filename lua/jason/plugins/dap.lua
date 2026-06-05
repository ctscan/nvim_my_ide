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
		-- 明確設定佈局，讓底部同時顯示獨立的 repl 與 console 面板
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
						{ id = "repl", size = 0.5 }, -- 左半邊放 REPL 互動視窗
						{ id = "console", size = 0.5 }, -- 右半邊放獨立的應用程式輸出面板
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

		-- 徹底修復新版 dlv (Delve) 標準輸出流漏失的覆蓋設定
		dap.configurations.go = {
			{
				type = "go",
				name = "Debug App (DAP Console Fix)",
				request = "launch",
				program = "${file}",
				-- 關鍵修復一：強迫 Delve 把 stdout 透過 remote 封包發送回 DAP 客戶端
				outputMode = "remote",
				-- 關鍵修復二：引導回 nvim-dap-ui 的右側獨立 console 面板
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
					{ text = "monitor reset halt", ignoreFailures = false },
					{ text = "load", ignoreFailures = false },
					{ text = "monitor reset halt", ignoreFailures = false },
					{ text = "break Reset_Handler", ignoreFailures = false },
				},
			}
		end

		local arm_embedded_config = {
			make_stm32_config("STM32 Blue Pill — ST-Link", "blue", "stlink"),
			make_stm32_config("STM32 Blue Pill — J-Link", "blue", "jlink"),
			make_stm32_config("STM32 Blue Pill — J-Link OB", "blue", "jlink-ob"),
			make_stm32_config("STM32 Black Pill — ST-Link", "black", "stlink"),
			make_stm32_config("STM32 Black Pill — J-Link", "black", "jlink"),
			make_stm32_config("STM32 Black Pill — J-Link OB", "black", "jlink-ob"),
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

		dap.configurations.c = get_combined_configs()
		dap.configurations.cpp = get_combined_configs()
		dap.configurations.rust = get_combined_configs()
		dap.configurations.asm = get_combined_configs()

		---------------------------------------------------------------------------
		-- 按鍵對應 (KEYMAPS)
		---------------------------------------------------------------------------
		local keymap = vim.keymap

		keymap.set("n", "<leader>db", dap.toggle_breakpoint, { desc = "DAP: Toggle Breakpoint" })
		keymap.set("n", "<leader>dc", dap.continue, { desc = "DAP: Start/Continue" })
		keymap.set("n", "<leader>di", dap.step_into, { desc = "DAP: Step Into" })
		keymap.set("n", "<leader>do", dap.step_over, { desc = "DAP: Step Over" })
		keymap.set("n", "<leader>dt", dap.terminate, { desc = "DAP: Terminate Session" })
		keymap.set("n", "<leader>du", dapui.toggle, { desc = "DAP: Toggle UI" })
		keymap.set("n", "<leader>dr", dap.repl.open, { desc = "DAP: Open REPL" })

		-- Go 專用快捷鍵
		keymap.set("n", "<leader>dgt", function()
			require("dap-go").debug_test()
		end, { desc = "DAP Go: Debug Current Test" })

		keymap.set("n", "<leader>dgl", function()
			require("dap-go").debug_last_test()
		end, { desc = "DAP Go: Debug Last Test" })
	end,
}
