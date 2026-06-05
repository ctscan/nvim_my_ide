return {
  "nvim-treesitter/nvim-treesitter",
  branch = "main", -- Ensure you are tracking the new 'main' branch, not the archived 'master'
  event = { "BufReadPre", "BufNewFile" },
  build = ":TSUpdate",
  dependencies = {
    "windwp/nvim-ts-autotag",
  },
  config = function()
    -- 1. Modern parser installation for 2026 main branch
    local ts_install = require("nvim-treesitter.install")
    
    ts_install.prefer_git = true
    ts_install.install({
      "json",
      "javascript",
      "typescript",
      "tsx",
      "yaml",
      "html",
      "css",
      "prisma",
      "markdown",
      "markdown_inline",
      "svelte",
      "graphql",
      "bash",
      "lua",
      "vim",
      "dockerfile",
      "gitignore",
      "query",
      "vimdoc",
      "c",
    })

    -- 2. Enable Native Highlighting & Indentation (replaces the old setup block)
    vim.api.nvim_create_autocmd("FileType", {
      pattern = "*",
      callback = function(args)
        local ft = vim.bo[args.buf].filetype

        -- Define an explicit list of plugin/UI filetypes to ignore
        local ignore_filetypes = {
          "lazy_backdrop",
          "NvimTree",
          "netrw",
          "help",
          "qf",
        }
    
        if vim.tbl_contains(ignore_filetypes, ft) then
          return
        end
    
        -- Wrap in pcall as a final safety net against unhandled UI buffers
        pcall(vim.treesitter.start) 
      end,
    })
    vim.opt.smartindent = true

    -- 3. Isolated modern setup for nvim-ts-autotag (v1.0+)
    require("nvim-ts-autotag").setup()

    -- 4. Native Incremental Selection
    vim.keymap.set("n", "<C-space>", function()
      -- Native incrementally selects or initiates standard selection maps
      -- Neovim 0.12 native treesitter supports node selection directly via API
      require("nvim-treesitter.incremental_selection").init_selection()
    end, { desc = "Init incremental selection" })
  end,
}