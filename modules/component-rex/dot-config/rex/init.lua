---@diagnostic disable-next-line: undefined-global
local rex = rex

rex.bind("ctrl+a>ctrl+a", "pane.send_key", { key = "ctrl+a" })

local function terminal_cwd(ctx)
  local process = rex.block.call("com.superlogical.terminal", "process", { block_id = ctx.block_id })
  local cwd = process and ((process.foreground or {}).cwd or (process.child or {}).cwd)
  if not cwd then error("Focus a terminal to use this action.", 0) end
  return cwd
end

rex.action({
  name = "lazygit",
  title = "Open Lazygit",
  run = function(ctx)
    local cwd = terminal_cwd(ctx)
    local layout = rex.layout.block({
      flavor = "com.superlogical.terminal.shell",
      -- Load the interactive shell's PATH so Homebrew tools are available.
      options = { command = { "lazygit" }, cwd = cwd, interactive = true },
    })
    return assert(rex.session.new_layer({
      layout = layout,
      bounds = { 0.075, 0.075, 0.85, 0.85 },
      focus = true,
    }))
  end,
})
rex.bind("ctrl+a>g", "lazygit")
rex.bind("cmd+shift+i", "lazygit")

-- The Lua block API is experimental; keep this config usable on Stable.
if rex.plugin then
  local git_inspector = "local.git.inspector"
  rex.plugin({ name = git_inspector, module = "git_inspector" })
  rex.action({
    name = "git_inspector",
    title = "Toggle Git Inspector",
    run = function(ctx)
      local focused = assert(rex.session.describe_block({ block_id = ctx.block_id })).block
      -- The same shortcut dismisses a focused inspector.
      if focused.flavor == git_inspector then
        return assert(rex.call("block.close", { session_id = ctx.session_id, block_id = ctx.block_id }))
      end
      local cwd = terminal_cwd(ctx)
      return assert(rex.session.new_layer({
        window_id = focused.window_id,
        layout = rex.layout.block({ flavor = git_inspector, options = { cwd = cwd } }),
        bounds = { 0.075, 0.075, 0.85, 0.85 },
        focus = true,
      }))
    end,
  })
  rex.bind("cmd+i", "git_inspector")
end

rex.mode("repeat", { exclusive = true })
rex.bind("ctrl+a>r", "client.mode.enter", { name = "repeat" })
rex.bind("repeat/enter", "client.mode.exit")
rex.bind("repeat/escape", "client.mode.exit")
