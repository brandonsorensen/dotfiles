---@diagnostic disable-next-line: undefined-global
local rex = rex

rex.bind("ctrl+a>ctrl+a", "pane.send_key", { key = "ctrl+a" })

local function session_blocks(session_id)
  local args = { session_id = session_id }
  local result = rex.session.list_blocks(args)
  -- A client may not have attached to this session yet.
  if not result and rex.session.attach(args) then
    result = rex.session.list_blocks(args)
  end
  return result and result.blocks or {}
end

local attention = { blocked = true, done = true, error = true }
rex.action({
  name = "jump_latest_activity",
  title = "Jump to Latest Activity",
  run = function(ctx)
    local latest, target, window_id
    for _, session in ipairs(assert(rex.call("session.list")).sessions or {}) do
      for _, block in ipairs(session_blocks(session.session_id)) do
        if block.window_id and block.block_id ~= ctx.block_id and block.creator_name == "com.superlogical.terminal" then
          local pane = { session_id = session.session_id, block_id = block.block_id }
          local status = rex.block.call(block.creator_name, "program_status", pane)
          for _, record in ipairs(status and status.records or {}) do
            -- All timestamps come from this server. Drop Z so fractional seconds sort correctly.
            local updated = record.updated_at:gsub("Z$", "")
            if attention[record.state] and (not latest or updated > latest) then
              latest, target, window_id = updated, pane, block.window_id
            end
          end
        end
      end
    end
    if not target then error("No other pane is blocked, done, or in error.", 0) end
    assert(rex.session.focus_block(target))
    if target.session_id ~= ctx.session_id then
      rex.client.queue("session.select", { session_id = target.session_id, window_id = window_id })
    end
  end,
})
rex.bind("cmd+j", "jump_latest_activity")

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

rex.action({
  name = "project_session",
  title = "Open Project Session",
  run = function(ctx)
    local home = os.getenv("HOME")
    -- The server's PATH may lack Homebrew (jq) and Rex's own CLI.
    local path = table.concat({
      os.getenv("PATH") or "/usr/bin:/bin",
      "/opt/homebrew/bin",
      "/usr/local/bin",
      home .. "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS",
    }, ":")
    local result, err = rex.exec(
      { home .. "/.local/bin/rdev", "-p", terminal_cwd(ctx) },
      { env = { PATH = path }, timeout = 25 }
    )
    if not result then error(err, 0) end
    if not result.ok then error(result.stderr ~= "" and result.stderr or "rdev failed or timed out.", 0) end
    -- Queued by the app that ran the action, so this doesn't need Remote Control.
    rex.client.queue("session.select", { session_id = (result.stdout:gsub("%s+$", "")) })
  end,
})
rex.bind("ctrl+a>p", "project_session")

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
