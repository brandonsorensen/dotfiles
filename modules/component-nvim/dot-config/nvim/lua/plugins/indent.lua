return {
  {
    "lukas-reineke/indent-blankline.nvim",
    main = "ibl",
    event = "BufReadPost",
    opts = {
      enabled = true,
      indent = {
        char = "|",
      },
    },
  },
}
