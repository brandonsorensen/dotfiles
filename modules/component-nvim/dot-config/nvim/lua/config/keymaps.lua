vim.g.mapleader = " " -- Make sure to set `mapleader` before lazy so your mappings are correct
vim.g.maplocalleader = "\\" -- Same for `maplocalleader`

local map = vim.keymap.set

map("n", "<leader>w", "<C-w>", {
  silent = true,
  desc = "window management modal",
})
map("n", "<leader>h", ":noh<CR>", {
  silent = true,
  desc = "Clear highlight",
})
map("n", "<leader>lg", ":LazyGit<CR>", {
  silent = true,
  desc = "Activate LazyGit window",
})
map("t", "<c-b>", "<c-\\><c-n>", {
  silent = true,
  desc = "Shortcut for scrolling in terminal",
})

map("n", "<leader>s", "<C-^>", {
  silent = true,
  desc = "Quickly switch to previous buffer",
})
map("n", "<leader>d", ":bp|bd #<CR>", {
  silent = true,
  desc = "Quickly switch to previous buffer",
})

map("n", "<leader>i", function()
  vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled())
end)

map("n", "<leader>cp", function()
  vim.fn.setreg("+", vim.fn.expand("%:p"))
end, { desc = "Copy buffer path to system clipboard" })

map("x", "<leader>cp", function()
  local mode = vim.fn.mode()
  if mode ~= "v" and mode ~= "V" then
    vim.notify("Select a snippet characterwise or linewise", vim.log.levels.WARN)
    return
  end

  local path = vim.fn.expand("%:p")
  if path == "" or vim.bo.buftype ~= "" then
    vim.notify("Cannot copy a snippet reference without a file path", vim.log.levels.WARN)
    return
  end

  local anchor, cursor = vim.fn.getpos("v"), vim.fn.getpos(".")
  local lines = vim.fn.getregion(anchor, cursor, { type = mode })
  local first = math.min(anchor[2], cursor[2])
  local last = first + #lines - 1
  local location = path .. ":" .. first .. (last > first and ("-" .. last) or "")

  local snippet = table.concat(lines, "\n")
  local fence_length = 3
  for run in snippet:gmatch("`+") do
    fence_length = math.max(fence_length, #run + 1)
  end
  local fence = string.rep("`", fence_length)
  local text = table.concat({ "Source: `" .. location .. "`", "", fence .. vim.bo.filetype, snippet, fence }, "\n")

  vim.fn.setreg("+", text)
  vim.cmd.normal({ args = { vim.keycode("<Esc>") }, bang = true })
end, { desc = "Copy snippet and file reference to system clipboard" })

-- lsp mappings
-- move them to LSP module?
map("n", "gd", function()
  vim.lsp.buf.definition()
end, { silent = true })
map("n", "gb", function()
  vim.lsp.buf.implementation()
end, { silent = true })

map("n", "gu", function()
  vim.lsp.buf.references()
end, { silent = true })

map("n", "<leader>R", function()
  vim.lsp.buf.rename()
end, { silent = true })
