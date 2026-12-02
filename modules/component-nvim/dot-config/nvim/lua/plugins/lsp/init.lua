return {
  "neovim/nvim-lspconfig",
  event = { "BufReadPre", "BufNewfile" },
  config = function(_, opts)
    vim.lsp.inlay_hint.enable(true)
    vim.lsp.config("*", {})
    vim.lsp.config("rust_analyzer", {
      settings = {
        ["rust-analyzer"] = {
          cargo = {
            allFeatures = true,
            allTargets = true,
          },
          check = {
            command = "clippy",
          },
          checkOnSave = true,
        },
      },
    })

    vim.lsp.config("bashls", {
      opts = {
        filetypes = {
          "sh",
          "zsh",
        },
      },
    })
    vim.lsp.config("lua_ls", {
      settings = {
        Lua = {
          workspace = {
            -- Make the server aware of Neovim runtime files
            library = vim.api.nvim_get_runtime_file("", true),
          },
          diagnostics = {
            -- Get the language server to recognize the `vim` global
            globals = {
              "vim",
              "require",
            },
          },
        },
      },
    })
    vim.lsp.config("basedpyright", {
      settings = {
        basedpyright = {
          disableOrganizeImports = true, -- Using Ruff
          analysis = {
            -- ignore = { "*" }, -- Using Ruff
            -- typeCheckingMode = "off", -- Using mypy
            diagnosticSeverityOverrides = {
              -- https://github.com/microsoft/pyright/blob/main/docs/configuration.md#type-check-diagnostics-settings
              reportUndefinedVariable = "none",
              reportUnusedVariable = "none",
              reportUnusedImport = "none",
            },
          },
        },
      },
    })
    vim.lsp.config("ty", {
      settings = {
        ty = {
          configuration = {
            rules = {
              ["unresolved-reference"] = "ignore", -- Using Ruff
            },
          },
        },
      },
    })
    vim.lsp.config("ts_ls", {
      settings = {
        format = {
          enable = false,
          insertSpaceAfterOpeningAndBeforeClosingEmptyBraces = false,
          insertSpaceAfterOpeningAndBeforeClosingNonemptyBraces = false,
        },
        inlayHints = {
          parameterNames = { enabled = "literals" },
          parameterTypes = { enabled = true },
          variableTypes = { enabled = true },
          propertyDeclarationTypes = { enabled = true },
          functionLikeReturnTypes = { enabled = true },
          enumMemberValues = { enabled = true },
        },
      },
    })
    vim.lsp.config("yamlls", {
      settings = {
        yaml = {
          schemas = {
            ["https://json.schemastore.org/github-workflow.json"] = "/.github/workflows/*",
          },
          keyOrdering = false,
          hover = true,
          completion = true,
          validate = true,
        },
      },
    })
    vim.lsp.config("helm_ls", {
      settings = {
        ["helm-ls"] = {
          yamlls = {
            path = "yaml-language-server",
          },
        },
      },
    })
    vim.lsp.enable({
      "rust_analyzer",
      "lua_ls",
      "bashls",
      "just",
      "ty",
      "ruff",
      "terraformls",
      "ts_ls",
      "yamlls",
      "helm_ls",
      "docker_language_server",
    })
  end,
}
