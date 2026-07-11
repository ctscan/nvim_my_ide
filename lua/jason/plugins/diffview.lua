return {
  "sindrets/diffview.nvim",
  dependencies = { "nvim-tree/nvim-web-devicons" }, -- 顯示檔案圖示
  cmd = { "DiffviewOpen", "DiffviewClose", "DiffviewToggle", "DiffviewFileHistory" },
  keys = {
    -- 使用 <leader>gd 切換（Toggle）Diffview 視窗
    {
      "<leader>gd",
      function()
        if next(require("diffview.lib").views) == nil then
          vim.cmd("DiffviewOpen")
        else
          vim.cmd("DiffviewClose")
        end
      end,
      desc = "Toggle Git Diffview",
    },
    -- 查看目前檔案的 Git 提交歷史紀錄
    { "<leader>gh", "<cmd>DiffviewFileHistory %<cr>", desc = "Git File History" },
    -- 查看整個專案的 Git 提交歷史紀錄
    { "<leader>gH", "<cmd>DiffviewFileHistory<cr>", desc = "Git Project History" },
  },
  opts = {
    enhanced_diff_hl = true, -- 開啟更細緻的字元級差異高亮
    use_icons = true,        -- 使用檔案圖示
    icons = {
      folder_closed = "",
      folder_open = "",
    },
    view = {
      -- 設定預設的佈局（可選擇 3-way, 4-way 或是單一視窗差異）
      default = {
        layout = "diff2_horizontal",
      },
      merge_tool = {
        layout = "diff3_horizontal", -- 處理衝突時預設開啟 3-way diff
        disable_diagnostics = true,  -- 在對比視窗中禁用 LSP 錯誤提示以保持畫面乾淨
      },
    },
    file_panel = {
      listing_style = "tree", -- 檔案清單呈現樣式："tree" (樹狀) 或 "list" (列表)
      tree_max_depth = 3,
      win_config = {
        position = "left",    -- 檔案面板靠左側開啟
        width = 35,
      },
    },
  },
}
