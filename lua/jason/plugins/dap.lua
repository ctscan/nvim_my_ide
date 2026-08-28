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

		-- 全局變數：用於追蹤背景 OpenOCD 的 Job ID
		local openocd_job_id = nil
		local st_util_job_id = nil

		-- 輔助函式：停止背景 OpenOCD & 強制清場
		local function stop_debug_servers()
			if openocd_job_id then
				vim.fn.jobstop(openocd_job_id)
				openocd_job_id = nil
				vim.notify("OpenOCD auto closed", vim.log.levels.INFO)
			end
			if st_util_job_id then
				vim.fn.jobstop(st_util_job_id)
				st_util_job_id = nil
				vim.notify("st-util auto closed", vim.log.levels.INFO)
			end
			-- 強制清空殘留的背景 OpenOCD，防止 Port 4242 被占用
			vim.fn.system("killall openocd st-util 2>/dev/null")
		end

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

		-- 自動開啟/關閉 UI 面板 & 自動清理 OpenOCD 進程
		dap.listeners.after.event_initialized["dapui_config"] = function()
			dapui.open()
		end

		local function cleanup_session()
			dapui.close()
			stop_debug_servers()
			if asm_win and vim.api.nvim_win_is_valid(asm_win) then
				pcall(vim.api.nvim_win_close, asm_win, true)
			end
		end

		dap.listeners.before.event_terminated["dapui_config"] = cleanup_session
		dap.listeners.before.event_exited["dapui_config"] = cleanup_session
		dap.listeners.before.event_disconnected["dapui_config"] = cleanup_session

		vim.api.nvim_create_autocmd("VimLeavePre", {
			group = vim.api.nvim_create_augroup("OpenOCDCleanupOnExit", { clear = true }),
			callback = function()
				stop_debug_servers()
			end,
		})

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
		-- 3. STM32 / ARM Embedded 設定與自動對應 (OpenOCD, st-util)
		---------------------------------------------------------------------------
		dap.adapters.cppdbg = {
			type = "executable",
			id = "cppdbg",
			command = vim.fn.stdpath("data") .. "/mason/bin/OpenDebugAD7",
		}

		-- 板子名稱與 OpenOCD Target Config 的映射表 (請依您的需求自由擴充)
		local board_target_map = {
			["stm32f0"]     = "target/stm32f0x.cfg",
			["stm32f072"]   = "target/stm32f0x.cfg",
			["stm32f103"]   = "target/stm32f1x.cfg",
			["stm32f1"]     = "target/stm32f1x.cfg",
			["stm32f4"]     = "target/stm32f4x.cfg",
			["stm32f401"]   = "target/stm32f4x.cfg",
			["stm32f411"]   = "target/stm32f4x.cfg",
			["stm32f407"]   = "target/stm32f4x.cfg",
			["stm32l4"]     = "target/stm32l4x.cfg",
			["esp32"]       = "target/esp32.cfg",
      ["rp2040"]      = "target/rp2040.cfg",  -- Added for Raspberry Pi Pico / RP2040
		}

		-- 掃描 build/ 目錄，若有多個則跳出選單
		local function get_target_board(default_board, callback)
			local build_dir = vim.fn.getcwd() .. "/build/"
			local dirs = vim.fn.glob(build_dir .. "*", false, true)
			local boards = {}

			for _, dir in ipairs(dirs) do
				if vim.fn.isdirectory(dir) == 1 then
					local bname = vim.fn.fnamemodify(dir, ":t")
					table.insert(boards, bname)
				end
			end

			if #boards == 0 then
				callback(default_board)
			elseif #boards == 1 then
				callback(boards[1])
			else
				vim.ui.select(boards, { prompt = "Select Target (Board Target):" }, function(choice)
					callback(choice or default_board)
				end)
			end
		end

		local function find_elf(board)
			local build_dir = vim.fn.getcwd() .. "/build/" .. board .. "/app"
			local matches = vim.fn.globpath(build_dir, "*.elf", false, true)

			if #matches > 0 then
				return vim.fs.normalize(matches[1])
			end

			local user_input = vim.fn.input("Path to ELF: ", build_dir .. "/", "file")
			return vim.fs.normalize(user_input)
		end

		-- 根據傳入的 Target Config 直接啟動 OpenOCD
		local function launch_openocd(probe, target_cfg, callback)
			stop_debug_servers()

			local interface_map = {
				dap = "interface/cmsis-dap.cfg",
				jlink = "interface/jlink.cfg",
			}
			local interface_cfg = interface_map[probe] or "interface/cmsis-dap.cfg"
			local is_f0 = target_cfg:find("stm32f0") ~= nil

			local cmd = { "openocd" }

			if probe == "jlink" then
				vim.list_extend(cmd, {
					"-f", interface_cfg,
					"-c", "transport select swd",
					"-c", "adapter speed 1000",
					"-f", target_cfg,
				})
			else
				vim.list_extend(cmd, {
					"-f", interface_cfg,
					"-f", target_cfg,
					"-c", "adapter speed 1000",
				})
			end

			if is_f0 then
				vim.list_extend(cmd, {
					"-c", "gdb_memory_map disable",
				})
			end

			vim.list_extend(cmd, {
				"-c", "reset_config none separate",
				"-c", "gdb_port 4242",
			})

			vim.notify(string.format("正在啟動 OpenOCD (%s + %s)...", interface_cfg, target_cfg), vim.log.levels.INFO)

			openocd_job_id = vim.fn.jobstart(cmd, {
				on_stdout = function() end, -- Mute stdout
				on_stderr = function() end, -- Mute stderr
				on_exit = function(_, code)
					if code ~= 0 and code ~= 143 then
						vim.notify("OpenOCD 異常退出，Exit code: " .. code, vim.log.levels.ERROR)
					end
				end,
			})

			vim.defer_fn(function()
				callback()
			end, 500)
		end

		-- 啟動 Debug Server (自動對應 Target，找不到才彈選單)
		local function start_debug_server(probe, board, callback)
			stop_debug_servers()

			-------------------------------------------------------------------------------------
			-- 情況 A：ST-Link 直接啟動 st-util
			-------------------------------------------------------------------------------------
			if probe == "stlink" then
				vim.notify("Starting st-util (GDB @ 4242)...", vim.log.levels.INFO)
				st_util_job_id = vim.fn.jobstart({ "st-util", "-p", "4242" }, {
					on_exit = function(_, code)
						if code ~= 0 and code ~= 143 then
							vim.notify("st-util 異常退出，Exit code: " .. code, vim.log.levels.ERROR)
						end
					end,
				})

				vim.defer_fn(function()
					callback()
				end, 800)
				return
			end

			-------------------------------------------------------------------------------------
			-- 情況 B：DAP-Link / J-Link 自動搜尋對應，找不到時才彈窗
			-------------------------------------------------------------------------------------
			local matched_target = nil

			-- 進行精準與模糊匹配 (例如 board 為 "stm32f103_evt" 能匹配 "stm32f103" 或 "stm32f1")
			for key, cfg in pairs(board_target_map) do
				if board:lower():find(key:lower(), 1, true) then
					matched_target = cfg
					break
				end
			end

			-- 1. 若找到對應檔，直接啟動 OpenOCD，免選單！
			if matched_target then
				launch_openocd(probe, matched_target, callback)
				return
			end

			-- 2. 若找不到對應，跳出 Target 手動選單
			vim.notify("未在預設 Map 找到對應 Target，請手動選擇", vim.log.levels.WARN)
			local target_options = {
				"target/stm32f0x.cfg (F07x Green Pill)",
				"target/stm32f1x.cfg (F103 Blue Pill)",
				"target/stm32f4x.cfg (F411 / F401 / F407 Black Pill)",
				"target/stm32l4x.cfg",
				"target/esp32.cfg",
				"✍️ 手動輸入 Target cfg 路徑",
				"🚫 不啟動 OpenOCD (使用目前已在背景執行的服務)",
			}

			vim.ui.select(target_options, { prompt = "請選擇 OpenOCD Target Config:" }, function(choice)
				if not choice or choice:find("不啟動") then
					callback()
					return
				end

				local target_cfg = ""
				if choice:find("手動輸入") then
					target_cfg = vim.fn.input("輸入 Target CFG (例如 target/stm32f4x.cfg): ", "target/")
				else
					target_cfg = choice:match("^(%S+)")
				end

				launch_openocd(probe, target_cfg, callback)
			end)
		end

		local function make_stm32_config(name, default_board, probe)
			return {
				name = name,
				type = "cppdbg",
				request = "launch",
				program = function()
					local co = coroutine.running()

					get_target_board(default_board, function(actual_board)
						start_debug_server(probe, actual_board, function()
							vim.notify(string.format("Board: %s", actual_board), vim.log.levels.INFO)

							vim.defer_fn(function()
								local elf = find_elf(actual_board)
								coroutine.resume(co, elf)
							end, 1000)
						end)
					end)

					return coroutine.yield()
				end,
				cwd = "${workspaceFolder}",
				stopAtEntry = true,
				MIMode = "gdb",
				miDebuggerPath = "arm-none-eabi-gdb",
				miDebuggerServerAddress = "localhost:4242",
				setupCommands = {
					{ text = "-enable-pretty-printing", ignoreFailures = true },
					{ text = "set remotetimeout 10", ignoreFailures = true },
					--{ text = "set gdb memory-map disable", ignoreFailures = true },
				},
				postRemoteConnectCommands = {
					{ text = "monitor reset halt", ignoreFailures = true },
					--{ text = "monitor flash protect 0 0 last off", ignoreFailures = true },
					--{ text = "monitor reset init", ignoreFailures = true },
					{ text = "monitor gdb_breakpoint_override hard", ignoreFailures = true },
					{ text = "load", ignoreFailures = false },
					{ text = "monitor reset halt", ignoreFailures = true },
					{ text = "delete breakpoints", ignoreFailures = true },
					--{ text = "break main", ignoreFailures = false },
				},
			}
		end

		local arm_embedded_config = {
			make_stm32_config("STM32 Auto-OpenOCD (CMSIS-DAP)", "stm32f103", "dap"),
			make_stm32_config("STM32 Auto-st-util (ST-Link)",   "stm32f103", "stlink"),
			make_stm32_config("STM32 Auto-OpenOCD (J-Link)",    "stm32f103", "jlink"),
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
		-- 4. 防禦：阻斷 dapui 特殊虛窗引發的錯誤提示
		---------------------------------------------------------------------------
		local dapui_types = { "dapui_console", "dapui_watches", "dapui_stacks", "dapui_breakpoints", "dapui_variables", "dap-repl" }
		for _, ft in ipairs(dapui_types) do dap.configurations[ft] = {} end

		---------------------------------------------------------------------------
		-- 5. 獨立 ASM 反組譯視窗渲染引擎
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
				vim.api.nvim_win_set_width(asm_win, 65)
				vim.wo[asm_win].number = false
				vim.wo[asm_win].relativenumber = false
				vim.wo[asm_win].signcolumn = "no"
			end
			return asm_buf
		end

		local function update_asm_view()
			local session = dap.session()
			if not session then return end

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

		local function step_asm_backend(gdb_cmd)
			local session = dap.session()
			if not session then return end

			session:request("evaluate", {
				expression = "-exec " .. gdb_cmd,
				context = "repl",
			}, function(_, _)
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
			stop_debug_servers()
			if asm_win and vim.api.nvim_win_is_valid(asm_win) then
				vim.api.nvim_win_close(asm_win, true)
			end
		end, { desc = "DAP: Terminate Session" })
		keymap.set("n", "<leader>du", dapui.toggle, { desc = "DAP: Toggle UI" })
		keymap.set("n", "<leader>dr", dap.repl.open, { desc = "DAP: Open REPL" })

		keymap.set("n", "<leader>da", function()
			local session = dap.session()
			if not session then print("沒有正在執行的除錯 Session！") return end
			get_or_create_asm_window()
			update_asm_view()
		end, { desc = "DAP: Open/Refresh ASM Window" })

		keymap.set("n", "<leader>dsi", function()
			local session = dap.session()
			if session then
				if session.config.type == "codelldb" then
					dap.repl.execute("si")
					dap.repl.execute("disassemble --frame")
				else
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
					step_asm_backend("nexti")
				end
			end
		end, { desc = "DAP ASM: Step Over Instruction" })

		keymap.set("n", "<leader>dgt", function() require("dap-go").debug_test() end, { desc = "DAP Go: Debug Current Test" })
		keymap.set("n", "<leader>dgl", function() require("dap-go").debug_last_test() end, { desc = "DAP Go: Debug Last Test" })
	end,
}
