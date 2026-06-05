local autocmd = vim.api.nvim_create_autocmd

--Python & Go: Use 4 spaces
autocmd("FileType", {
  pattern = { "python", "go" },
  callback = function()
    vim.opt_local.shiftwidth = 4
    vim.opt_local.tabstop = 4
    vim.opt_local.softtabstop = 4
    vim.opt_local.expandtab = true
  end,
})

--Makefile: Use real tabs (noexpandtab)
autocmd("FileType", {
  pattern = "make",
  callback = function()
    vim.opt_local.expandtab = false
    --Optional: set tabstop to 4 or 8 depending on preference for visual width
    vim.opt_local.tabstop = 4
    vim.opt_local.shiftwidth = 4
  end,
})
