return {
  "nvim-treesitter/nvim-treesitter",
  branch = "main",
  event = "BufReadPost",
  build = ":TSUpdate",
  config = function()
    -- markdown_inline has no filetype of its own; it's pulled in via injection
    -- once the markdown parser is installed, so it's only needed in `install`.
    require("nvim-treesitter").install({
      "rust",
      "python",
      "vim",
      "vimdoc",
      "lua",
      "json",
      "markdown",
      "markdown_inline",
      "hcl",
      "terraform",
    })

    local fts = { "rust", "python", "vim", "help", "lua", "json", "markdown", "hcl", "terraform" }

    vim.api.nvim_create_autocmd("FileType", {
      -- vimdoc's parser attaches to the `help` filetype
      pattern = fts,
      callback = function()
        vim.treesitter.start()
        vim.bo.indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
      end,
    })

    -- FileType already fired for the first buffer before this plugin loaded
    if vim.tbl_contains(fts, vim.bo.filetype) then
      vim.treesitter.start()
      vim.bo.indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
    end
  end,
}
