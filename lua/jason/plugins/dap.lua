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
		-- 1. PYTHON & GO 設定
		---------------------------------------------------------------------------
		require("dap-python").setup("~/.local/share/nvim/mason/packages/debugpy/venv/bin/python")
		require("dap-go").setup({ delve = { path = "dlv", initialize_timeout_sec = 20 } })
		dap.configurations.go = {
			{ type = "go", name = "Debug App (DAP Console Fix)", request = "launch", program = "${file}", outputMode = "remote", console = "internalConsole" },
			{ type = "go", name = "Debug Test (DAP Console Fix)", request = "launch", mode = "test", program = "${file}", outputMode = "remote", console = "internalConsole" },
		}

		---------------------------------------------------------------------------
		-- 2. C / C++ / RUST — Host binaries (codelldb)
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
		-- 3. STM32 Embedded — cpptools + arm-none-eabi-gdb + st-util (Port 4242)
		---------------------------------------------------------------------------
		dap.adapters.cppdbg = {
			type = "executable",
			id = "cppdbg",
			command = vim.fn.stdpath("data") .. "/mason/bin/OpenDebugAD7",
		}

		local function find_elf(board, probe)
			local build_dir = vim.fn.getcwd() .. "/build/" .. board .. "-" .. probe
			local elf = vim.fn.glob(build_dir .. "/*.elf")
			if elf ~= "" then return elf end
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
				miDebuggerServerAddress = "localhost:4242", -- st-util 預設監聽 4242
				setupCommands = {
					{ text = "-enable-pretty-printing", ignoreFailures = true },
					{ text = "set remotetimeout 10", ignoreFailures = true },
				},
				postRemoteConnectCommands = {
					{ text = "monitor reset", ignoreFailures = true }, -- st-util 重設指令
					{ text = "load", ignoreFailures = false },
					{ text = "monitor reset", ignoreFailures = true },
					{ text = "delete breakpoints", ignoreFailures = true },
					{ text = "break Reset_Handler", ignoreFailures = false },
				},
			}
		end

		local arm_embedded_config = {
			make_stm32_config("STM32 Blue Pill — st-util", "blue", "stlink"),
			make_stm32_config("STM32 Black Pill — st-util", "black", "stlink"),
			make_stm32_config("STM32 Green Pill — st-util", "green", "stlink"),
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

		local configs = get_combined_configs()
		dap.configurations.c = configs
		dap.configurations.cpp = configs
		dap.configurations.rust = configs
		dap.configurations.asm = configs

		---------------------------------------------------------------------------
		-- 4. 關鍵防禦：阻斷 dapui 內部特殊虛窗引發的錯誤提示
    -- cmake -DBOARD=GREEN_PILL -DPROBE=stlink -DCMAKE_TOOLCHAIN_FILE=cmake/arm-none-eabi.cmake -DCMAKE_BUILD_TYPE=Debug -B build/green-stlink -DCMAKE_EXPORT_COMPILE_COMMANDS=ON  && cmake --build build/green-stlink
		---------------------------------------------------------------------------
		local dapui_types = { "dapui_console", "dapui_watches", "dapui_stacks", "dapui_breakpoints", "dapui_variables", "dap-repl" }
		for _, ft in ipairs(dapui_types) do dap.configurations[ft] = {} end

		---------------------------------------------------------------------------
		-- 5. 終極無敵：獨立 ASM 反組譯視窗渲染引擎
		---------------------------------------------------------------------------
		local asm_buf = nil
		local asm_win = nil

		local function get_or_create_asm_window()
			if asm_buf == nil or not vim.api.nvim_buf_is_valid(asm_buf) then
				asm_buf = vim.api.nvim_create_buf(false, true)
				vim.bo[asm_buf].filetype = "asm"
				vim.bo[asm_buf].buftype = "nofile"
			end

			if asm_win == nil or not vim.api.nvim_win_is_valid(asm_win) then
				vim.cmd("rightbelow vsplit")
				asm_win = vim.api.nvim_get_current_win()
				vim.api.nvim_win_set_buf(asm_win, asm_buf)
				vim.api.nvim_win_set_width(asm_win, 65) -- 微調寬度更適合看彙編
				vim.wo[asm_win].number = false
				vim.wo[asm_win].relativenumber = false
				vim.wo[asm_win].signcolumn = "no"
			end
			return asm_buf
		end

		local function update_asm_view()
			local session = dap.session()
			if not session then return end

			-- 純底層一體化發送，杜絕變數監聽，抓取目前 PC 周圍 30 行的反組譯
			session:request("evaluate", {
				expression = "-exec disassemble $pc-30, $pc+30",
				context = "repl",
			}, function(err, response)
				if err or not response or not response.result then return end
				
				local raw_text = response.result
				local lines = {}
				for line in string.gmatch(raw_text, "[^\r\n]+") do
					if not (line:find("-var-create") or line:find("unable to create") or line:find("%^done")) then
						table.insert(lines, line)
					end
				end

				vim.schedule(function()
					local buf = get_or_create_asm_window()
					vim.bo[buf].modifiable = true
					vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
					vim.bo[buf].modifiable = false
				end)
			end)
		end

		-- 全自動底層單步與刷新管道（徹底防止錯誤噴在 REPL 畫面上）
		local function step_asm_backend(gdb_cmd)
			local session = dap.session()
			if not session then return end

			-- 關鍵治本：不用 dap.repl.execute，直接發送底層 evaluate 執行單步
			session:request("evaluate", {
				expression = "-exec " .. gdb_cmd,
				context = "repl",
			}, function(_, _)
				-- 當除錯器單步完成後，延遲 30 毫秒立刻重繪右側組合語言視窗
				vim.defer_fn(update_asm_view, 30)
			end)
		end

		---------------------------------------------------------------------------
		-- KEYMAPS 面板快捷鍵
		---------------------------------------------------------------------------
		local keymap = vim.keymap

		keymap.set("n", "<leader>db", dap.toggle_breakpoint, { desc = "DAP: Toggle Breakpoint" })
		keymap.set("n", "<leader>dc", dap.continue, { desc = "DAP: Start/Continue" })
		keymap.set("n", "<leader>di", dap.step_into, { desc = "DAP: Step Into" })
		keymap.set("n", "<leader>do", dap.step_over, { desc = "DAP: Step Over" })
		keymap.set("n", "<leader>dt", function()
			dap.terminate()
			if asm_win and vim.api.nvim_win_is_valid(asm_win) then
				vim.api.nvim_win_close(asm_win, true)
			end
		end, { desc = "DAP: Terminate Session" })
		keymap.set("n", "<leader>du", dapui.toggle, { desc = "DAP: Toggle UI" })
		keymap.set("n", "<leader>dr", dap.repl.open, { desc = "DAP: Open REPL" })

		-- ── 【一鍵手動開啟/重新整理 ASM 視窗】 ──
		keymap.set("n", "<leader>da", function()
			local session = dap.session()
			if not session then print("沒有正在執行的除錯 Session！") return end
			get_or_create_asm_window()
			update_asm_view()
		end, { desc = "DAP: Open/Refresh ASM Window" })

		-- ── 【組合語言專用單步除錯（底層靜音快閃版）──
		keymap.set("n", "<leader>dsi", function()
			local session = dap.session()
			if session then
				if session.config.type == "codelldb" then
					dap.repl.execute("si")
					dap.repl.execute("disassemble --frame")
				else
					-- 走底層 evaluate 的 stepi，REPL 再也不會噴任何髒字
					step_asm_backend("stepi")
				end
			end
		end, { desc = "DAP ASM: Step Into Instruction" })

		keymap.set("n", "<leader>dso", function()
			local session = dap.session()
			if session then
				if session.config.type == "codelldb" then
					dap.repl.execute("ni")
					dap.repl.execute("disassemble --frame")
				else
					-- 走底層 evaluate 的 nexti，REPL 再也不會噴任何髒字
					step_asm_backend("nexti")
				end
			end
		end, { desc = "DAP ASM: Step Over Instruction" })

		-- Go 專用
		keymap.set("n", "<leader>dgt", function() require("dap-go").debug_test() end, { desc = "DAP Go: Debug Current Test" })
		keymap.set("n", "<leader>dgl", function() require("dap-go").debug_last_test() end, { desc = "DAP Go: Debug Last Test" })
	end,
}
