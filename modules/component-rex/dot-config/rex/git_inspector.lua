-- Rex Lua block plugin (verified on server 1.1.0-preview.4).
---@diagnostic disable-next-line: undefined-global
local rex = rex

local heading = rex.tui.style({ fg = "#88c0d0", bold = true })
local marked = rex.tui.style({ fg = "#a3be8c" })
local warning = rex.tui.style({ fg = "#ebcb8b" })
local conflict = rex.tui.style({ fg = "#bf616a" })
local highlight = rex.tui.style({ fg = "#eceff4", bg = "#434c5e", bold = true })
local range_highlight = rex.tui.style({ fg = "#e5e9f0", bg = "#3b4252" })
local divider = rex.tui.style({ fg = "#4c566a" })

local unmerged = { DD = true, AU = true, UD = true, UA = true, DU = true, AA = true, UU = true }
local opposite_side = { Staged = "Unstaged", Unstaged = "Staged" }

local function display(text)
  return (text:gsub("%c", function(c)
    return string.format("\\x%02x", c:byte())
  end))
end

local function git(cwd, args, opts)
  if not cwd or cwd == "" then
    return nil, "No working directory was supplied."
  end
  opts = opts or {}
  local argv = { "git", "--no-pager", "--no-optional-locks", "-c", "core.fsmonitor=false", "-c", "apply.ignoreWhitespace=no" }
  for _, arg in ipairs(args) do argv[#argv + 1] = arg end
  -- The plugin process waits for Git, but Rex stays responsive. Clean filters
  -- such as Git LFS can be slow, and a timeout during a write can strand
  -- .git/index.lock, so writes get extra time.
  local timeout = opts.timeout or 10
  local result, err = rex.exec(argv, { cwd = cwd, timeout = timeout, stdin = opts.stdin, text = false })
  if not result then
    return nil, err or "Could not run Git."
  elseif result.timed_out then
    return nil, "Git " .. args[1] .. " timed out."
  elseif not result.ok and not (opts.accept_changes and result.code == 1) then
    return nil, result.stderr:match("[^\r\n]+") or ("Git " .. args[1] .. " failed.")
  end
  return result.stdout
end

local function status(cwd)
  local output, err = git(cwd, {
    "status", "--porcelain=v1", "--branch", "--renames", "--untracked-files=all", "-z",
  })
  if not output then return nil, err end

  local records = output:gmatch("([^%z]+)%z")
  local branch = (records() or ""):match("^## (.+)$")
  if not branch or output:sub(-1) ~= "\0" then
    return nil, "Unexpected Git status output."
  end

  local staged, changed, untracked, conflicts = {}, {}, {}, {}
  for entry in records do
    local xy, path = entry:match("^(..)%s(.+)$")
    if not xy then
      return nil, "Unexpected Git status entry."
    end
    local x, y = xy:sub(1, 1), xy:sub(2, 2)
    -- With -z, rename/copy records have the destination first and source next.
    local source
    if xy:find("[RC]") then
      source = records()
      if not source then return nil, "Missing Git rename source." end
    end
    local function add(entries, kind, code)
      local name = display(source and (source .. " → " .. path) or path)
      entries[#entries + 1] = {
        text = code .. (#code == 1 and "  " or " ") .. name,
        file = { kind = kind, code = code, path = path, source = code:find("[RC]") and source or nil, name = name },
      }
    end
    if xy == "??" then
      add(untracked, "Untracked", "?")
    elseif unmerged[xy] then
      add(conflicts, "Conflict", xy)
    else
      if x ~= " " then add(staged, "Staged", x) end
      if y ~= " " then add(changed, "Unstaged", y) end
    end
  end

  local rows = {}
  local function section(title, entries, style)
    if #entries == 0 then return end
    if #rows > 0 then rows[#rows + 1] = { text = "" } end
    rows[#rows + 1] = { text = title .. " (" .. #entries .. ")", style = style }
    for _, entry in ipairs(entries) do rows[#rows + 1] = entry end
  end
  section("Conflicts", conflicts, conflict)
  section("Staged", staged, marked)
  section("Changes", changed, warning)
  section("Untracked", untracked, heading)
  if #rows == 0 then rows[1] = { text = "Working tree clean", style = marked } end
  return {
    title = "Git · " .. display(branch), rows = rows,
    has_staged = #staged > 0, has_conflicts = #conflicts > 0,
  }
end

local roots = {}
local function worktree_root(cwd)
  if roots[cwd] then return roots[cwd] end
  local root, err = git(cwd, { "rev-parse", "--show-toplevel" })
  if not root then return nil, err end
  roots[cwd] = root:gsub("\n$", "")
  return roots[cwd]
end
local write_timeout = 60

local function diff(cwd, file)
  local args = {
    "diff", "--patch", "--no-color", "--no-ext-diff", "--no-textconv",
    "--src-prefix=a/", "--dst-prefix=b/", "--output-indicator-new=+", "--output-indicator-old=-", "--output-indicator-context= ",
  }
  if file.kind == "Untracked" then
    local root, err = worktree_root(cwd)
    if not root then return nil, err end
    args[#args + 1] = "--no-index"
    args[#args + 1] = "--"
    args[#args + 1] = "/dev/null"
    args[#args + 1] = root .. "/" .. file.path
    return git(cwd, args, { accept_changes = true }) -- --no-index returns 1 when there are differences.
  end
  args[#args + 1] = "--no-relative"
  args[#args + 1] = "--find-renames"
  if file.kind == "Staged" then args[#args + 1] = "--cached" end
  args[#args + 1] = "--"
  -- Porcelain paths are relative to the worktree root, even from a subdirectory.
  if file.source then args[#args + 1] = ":(top,literal)" .. file.source end
  args[#args + 1] = ":(top,literal)" .. file.path
  return git(cwd, args)
end

local function refresh(block)
  local previous = block.cache.snapshot
  local selected = previous and previous.selected and previous.rows[previous.selected].file
  local view, err = status(block.options.cwd)
  view = view or { title = "Git Inspector", rows = { { text = display(err), style = conflict } } }
  view.subtitle = display(block.options.cwd or "")
  local same_path
  for i, row in ipairs(view.rows) do
    local file = row.file
    if file then
      view.selected = view.selected or i
      if selected and file.path == selected.path then
        if file.kind == selected.kind then
          same_path = i
          view.top = previous.top
          break
        end
        same_path = same_path or i
      end
    end
  end
  view.selected = same_path or view.selected
  block.cache.snapshot = view
  return view, err
end

local function find_file(view, kind, path)
  for _, row in ipairs(view.rows) do
    local file = row.file
    if file and file.kind == kind and file.path == path then return file end
  end
end

local function file_targets(view, file)
  local paths = { file.path }
  -- A rename changes both paths; a copy only changes its destination.
  if file.code == "R" and file.source then paths[#paths + 1] = file.source end
  local targets = {}
  for _, path in ipairs(paths) do
    if path:sub(-1) == "/" then return nil, "Directory entries cannot be staged here." end
    targets[path] = true
  end
  local function overlaps(path)
    if not path then return false end
    path = path:gsub("/$", "")
    if targets[path] then return false end
    for _, target in ipairs(paths) do
      if path:sub(1, #target + 1) == target .. "/" or target:sub(1, #path + 1) == path .. "/" then return true end
    end
    return false
  end
  -- Literal Git pathspecs can still recurse when a file is replaced by a directory.
  for _, row in ipairs(view.rows) do
    local other = row.file
    if other and (overlaps(other.path) or (other.code == "R" and overlaps(other.source))) then
      return nil, "File/directory replacement: use Git to stage or unstage these paths together."
    end
  end
  return paths
end

local function apply_file(block, file)
  if file.kind == "Conflict" then
    block.cache.snapshot.notice = "Resolve the conflict before staging this file."
    return
  end
  local view, status_error = refresh(block)
  if status_error then
    view.notice = display(status_error)
    return
  end
  local current = find_file(view, file.kind, file.path)
  if not current or current.code ~= file.code or current.source ~= file.source then
    view.notice = "Status changed. Review the file and try again."
    return
  end
  local paths, scope_error = file_targets(view, current)
  if not paths then
    view.notice = scope_error
    return
  end
  local root, root_error = worktree_root(block.options.cwd)
  if not root then
    view.notice = display(root_error)
    return
  end

  local unstage = file.kind == "Staged"
  -- Path-only reset touches the index, not HEAD or the worktree, and works
  -- even before the first commit.
  local args = unstage and { "reset", "--quiet", "--" } or { "add", "-A", "--no-ignore-errors", "--" }
  for _, path in ipairs(paths) do args[#args + 1] = ":(top,literal)" .. path end
  local result, err = git(root, args, { timeout = write_timeout })
  if not result then
    view.notice = display(err)
    return
  end
  local updated, refresh_error = refresh(block)
  if not refresh_error then
    local remaining = find_file(updated, file.kind, file.path)
    updated.notice = remaining and "Changes remain for this file." or (unstage and "File unstaged." or "File staged.")
  end
end

local function resolve_block(id, origin)
  local response, err = rex.call("target.resolve", {
    kinds = { "block" }, queries = { id }, context = { block_id = origin },
  })
  return response and response.results[1], err
end

local function open_commit(block)
  local view, status_error = refresh(block)
  if status_error then
    view.notice = display(status_error)
    return
  elseif block.cache.commit_block then
    view.notice = "The Git Commit terminal is already open."
    return
  elseif view.has_conflicts then
    view.notice = "Resolve the conflicts before committing."
    return
  elseif not view.has_staged then
    view.notice = "No staged changes to commit."
    return
  end

  block.cache.commit_block = true -- Reserve the launch before any further callbacks can start it again.
  local root, root_error = worktree_root(block.options.cwd)
  local origin, resolve_error = resolve_block(block.id, block.id)
  local target = origin and origin.target
  if not root or not target or not target.window_id then
    block.cache.commit_block = nil
    view.notice = display(root_error or resolve_error or "Cannot locate the inspector's window.")
    return
  end
  local layer, err = rex.session.new_layer({
    session_id = target.session_id,
    window_id = target.window_id,
    bounds = { 0.12, 0.12, 0.76, 0.76 },
    focus = true,
    layout = rex.layout.block({
      flavor = "com.superlogical.terminal.shell",
      label = "Git Commit",
      options = {
        command = { "git", "-C", root, "commit", "--edit" },
        cwd = root,
        interactive = true,
        -- Keep failures visible even if the editor or hooks took time.
        exit = { quick_exit_threshold_ms = 86400000 },
      },
    }),
  })
  if not layer then
    block.cache.commit_block = nil
    view.notice = display(err or "Could not open the Git Commit terminal.")
    return
  end

  local id = layer.block_ids[1]
  block.cache.commit_block = id
  view.notice = "Commit open in a terminal."
  -- Plugins can hear block_closed, but a redraw from that handler does not
  -- repaint (server 1.1.0-preview.4), so poll from the block's own timer.
  local failures = 0
  local function watch_commit()
    local match = resolve_block(id, block.id)
    failures = match and 0 or failures + 1
    if match and match.status == "not_found" or failures >= 8 then
      block.cache.commit_block = nil
      local current = refresh(block)
      if failures > 0 then current.notice = "Lost track of the Git Commit terminal." end
      block:redraw()
    else
      block:after(0.75, watch_commit)
    end
  end
  block:after(0.75, watch_commit)
end

-- Only a single, regular text file with no mode or path changes can be patched.
local function patch_header(file, output, first_hunk)
  if file.code ~= "M" or not first_hunk or output:sub(-1) ~= "\n" or output:find("\0", 1, true) then return end
  if output:find("\ndiff --git ", first_hunk, true) then return end
  local header = output:sub(1, first_hunk - 1)
  local mode = header:match("^diff %-%-git [^\n]+\nindex %x+%.%.%x+ (%d+)\n%-%-%- [^\n]+\n%+%+%+ [^\n]+\n$")
  if mode == "100644" or mode == "100755" then return header end
end

local function patch_row(text)
  local first = text:sub(1, 1)
  local style = first == "+" and marked or first == "-" and conflict or first == "@" and heading
  return { text = display((text:gsub("\t", "    "))), style = style }
end

local function empty_diff(file)
  local message = opposite_side[file.kind] and ("No " .. file.kind:lower() .. " changes for this file.")
  return { text = message or "No patch to display.", style = warning }
end

local function open_diff(block, file, top)
  local output, err = diff(block.options.cwd, file)
  local rows, hunks = {}, {}
  local truncated = false
  if not output then
    rows[1] = { text = display(err), style = conflict }
  elseif output == "" then
    rows[1] = empty_diff(file)
  else
    for offset, text in (output:gsub("\n$", "") .. "\n"):gmatch("()([^\n]*)\n") do
      if #rows == 4000 then
        rows[#rows + 1] = { text = "[Diff truncated after 4000 lines]", style = warning }
        truncated = true
        break
      end
      -- Both ordinary (@@) and combined conflict (@@@) diffs have hunk headers.
      if text:match("^@@+ ") then hunks[#hunks + 1] = { row = #rows + 1, offset = offset } end
      rows[#rows + 1] = patch_row(text)
    end
  end
  local header = output and not truncated and patch_header(file, output, hunks[1] and hunks[1].offset)
  local title = file.kind .. " diff"
  if opposite_side[file.kind] then
    local tabs = file.kind == "Staged" and "[Staged]  Unstaged" or "Staged  [Unstaged]"
    title = tabs .. "   Tab to switch"
  end
  block.cache.diff = {
    title = title, subtitle = file.name, rows = rows, hunks = hunks, file = file, top = top,
    header = header, raw = header and output or nil,
  }
end

local function reopen_diff(block, file, kind, top)
  local view = refresh(block)
  local candidate = find_file(view, kind, file.path)
  -- The other side can be empty. Without a matching status row this view
  -- cannot stage hunks, but it can still display the result of Git's diff.
  open_diff(block, candidate or { kind = kind, path = file.path, name = file.name }, top)
end

local function jump_hunk(patch, direction)
  local target
  if patch.hunk then
    target = patch.hunk + direction
  else
    local first, last = 1, #patch.hunks
    if direction < 0 then first, last = last, first end
    local top = patch.top or 1
    for i = first, last, direction do
      if direction * (patch.hunks[i].row - top) >= 0 then
        target = i
        break
      end
    end
  end
  if target and patch.hunks[target] then
    patch.hunk = target
    patch.top = patch.hunks[target].row
  end
end

local function read_hunk(patch)
  local entry = patch.hunks[patch.hunk]
  local following = patch.hunks[patch.hunk + 1]
  local finish = following and following.offset - 1 or #patch.raw
  local newline = patch.raw:find("\n", entry.offset, true)
  local old, old_count, new, new_count, context = patch.raw:sub(entry.offset, newline - 1)
    :match("^@@ %-(%d+)(,?%d*) %+(%d+)(,?%d*) (@@.*)$")
  if not old then return nil end
  return {
    row = entry.row, old = tonumber(old), old_count = old_count, new = tonumber(new), new_count = new_count,
    context = context, body = patch.raw:sub(newline + 1, finish),
  }
end

local function hunk_text(patch, reverse)
  local hunk = read_hunk(patch)
  if not hunk then return nil end
  -- Omit the line offset introduced by earlier hunks. Git apply uses the
  -- destination coordinate to search for context, even when reversing a patch.
  local empty_adjustment = (hunk.old_count == ",0" and 1 or 0) - (hunk.new_count == ",0" and 1 or 0)
  local old, new = hunk.old, hunk.new
  if reverse then old = new - empty_adjustment else new = old + empty_adjustment end
  local header = string.format("@@ -%d%s +%d%s %s\n", old, hunk.old_count, new, hunk.new_count, hunk.context)
  return patch.header .. header .. hunk.body
end

local function select_lines(patch)
  patch.notice = nil
  if patch.selection then
    local selection = patch.selection
    if selection.anchor then selection.anchor = nil else selection.anchor = selection.cursor end
    return
  end
  if not patch.raw then
    patch.notice = "Line staging needs a complete diff for a regular modified file."
    return
  end
  if not patch.hunk then jump_hunk(patch, -1) end
  if not patch.hunk then jump_hunk(patch, 1) end
  local hunk = patch.hunk and read_hunk(patch)
  if not hunk then
    patch.notice = "No text hunk to select."
    return
  end

  local lines, changed = {}, {}
  for text in hunk.body:gmatch("([^\n]*)\n") do
    local prefix = text:sub(1, 1)
    if prefix == "+" or prefix == "-" then
      changed[#changed + 1] = #lines + 1
    elseif prefix ~= " " and text ~= "" then
      -- Retaining only part of a replacement at an unterminated EOF could join lines.
      patch.notice = "Line staging needs newline-terminated hunks. Use s for the whole hunk."
      return
    end
    lines[#lines + 1] = text
  end
  if #changed > 0 then
    patch.selection = { hunk = hunk, lines = lines, changed = changed, cursor = 1 }
  end
end

local function selection_bounds(selection)
  local anchor = selection.anchor or selection.cursor
  local first, last = math.min(anchor, selection.cursor), math.max(anchor, selection.cursor)
  return selection.changed[first], selection.changed[last], last - first + 1
end

local function move_lines(selection, step)
  local start = selection.changed[selection.cursor]
  local direction = step < 0 and -1 or 1
  local last = step < 0 and 1 or #selection.changed
  for i = selection.cursor + direction, last, direction do
    selection.cursor = i
    if math.abs(selection.changed[i] - start) >= math.abs(step) then break end
  end
end

local function line_patch(patch, reverse)
  local selection = patch.selection
  local first, last = selection_bounds(selection)
  local body, old_count, new_count = {}, 0, 0
  for i, text in ipairs(selection.lines) do
    local op = text == "" and " " or text:sub(1, 1)
    -- In both directions, transform from the current index. Keep skipped
    -- removals as context; skip additions entirely if they're not selected.
    if reverse then op = op == "+" and "-" or op == "-" and "+" or op end
    local selected = first <= i and i <= last
    if op == "-" and not selected then op = " " end
    if op ~= "+" or selected then
      if op ~= "+" then old_count = old_count + 1 end
      if op ~= "-" then new_count = new_count + 1 end
      body[#body + 1] = op .. text:sub(2) .. "\n"
    end
  end
  local hunk = selection.hunk
  local old = reverse and hunk.new or hunk.old
  local original_count = reverse and hunk.new_count or hunk.old_count
  if old_count ~= (tonumber(original_count:sub(2)) or 1) then return nil end
  local new = old + (old_count == 0 and 1 or 0) - (new_count == 0 and 1 or 0)
  local header = string.format("@@ -%d,%d +%d,%d @@\n", old, old_count, new, new_count)
  -- A partial patch no longer produces the blob named in the original index line.
  return patch.header:gsub("\nindex [^\n]+\n", "\n", 1) .. header .. table.concat(body)
end

local function apply_patch(block, patch, input, reverse, label)
  local cwd = block.options.cwd
  local root, err = worktree_root(cwd)
  if not root then
    patch.notice = display(err)
    return
  end
  local current, diff_error = diff(root, patch.file)
  if not current then
    patch.notice = display(diff_error)
    return
  elseif current ~= patch.raw then
    reopen_diff(block, patch.file, patch.file.kind)
    local target = patch.selection and "lines" or "hunk"
    block.cache.diff.notice = "Diff changed. Review and select the " .. target .. " again."
    return
  end

  local args = { "apply", "--cached", "--whitespace=nowarn", "-p1" }
  if reverse then args[#args + 1] = "--reverse" end
  args[#args + 1] = "-"
  local result, apply_error = git(root, args, { stdin = input, timeout = write_timeout })
  if not result then
    patch.notice = display(apply_error)
    return
  end
  reopen_diff(block, patch.file, patch.file.kind)
  local message = patch.file.kind == "Staged" and " unstaged.  Tab to view Unstaged." or " staged.  Tab to view Staged."
  block.cache.diff.notice = label .. message
end

local function apply_hunk(block, patch)
  if not patch.raw then
    patch.notice = "Hunk staging needs a complete diff for a regular modified file."
    return
  elseif not patch.hunk then
    patch.notice = "Select a hunk with ]c or [c first."
    return
  end

  local reverse = patch.file.kind == "Staged"
  local input, label
  if patch.selection then
    local _, _, count = selection_bounds(patch.selection)
    input, label = line_patch(patch, reverse), count == 1 and "Line" or (count .. " lines")
    reverse = false -- line_patch already uses the index as its source.
  else
    input, label = hunk_text(patch, reverse), "Hunk"
  end
  if not input then
    patch.notice = "Could not read the selected changes."
    return
  end
  apply_patch(block, patch, input, reverse, label)
end

local function preview_rows(cwd, file)
  local output, err = diff(cwd, file)
  if not output then return { { text = display(err), style = conflict } } end
  if output == "" then return { empty_diff(file) } end

  local rows, in_hunk = {}, false
  for text in (output:gsub("\n$", "") .. "\n"):gmatch("([^\n]*)\n") do
    if text:match("^@@+ ") then in_hunk = true end
    -- Keep rename, mode, and binary notices, but skip boilerplate before the first hunk.
    local boilerplate = not in_hunk and (
      text:match("^diff ") or text:match("^index ") or text:match("^%-%-%- ") or text:match("^%+%+%+ ")
    )
    if not boilerplate then
      if #rows == 120 then
        rows[#rows + 1] = { text = "… Enter for full diff", style = heading }
        break
      end
      rows[#rows + 1] = patch_row(text)
    end
  end
  if #rows == 0 then rows[1] = { text = "No preview lines. Enter for full diff.", style = warning } end
  return rows
end

local function request_preview(block, view, file)
  if not view.preview or view.preview.file ~= file then
    local request = { file = file }
    view.preview = request
    -- Rex draws synchronously. Defer Git to a block callback and skip over
    -- rows the user has already moved past.
    block:after(0.05, function()
      if block.cache.snapshot ~= view or view.preview ~= request then return end
      request.rows = preview_rows(block.options.cwd, file)
      block:redraw()
    end)
  end
  return view.preview.rows
end

local function draw(block, frame)
  local patch, snapshot = block.cache.diff, block.cache.snapshot
  local view = patch or snapshot
  local function line(y, text, style, x, width)
    text = rex.text.truncate(text, width or frame.width)
    frame:print(x or 1, y, style and style(text) or text)
  end

  if not view then
    line(1, "Loading Git status…", heading)
    return
  end
  line(1, view.title, heading)
  if frame.height < 2 then return end
  local header = frame.height >= 4 and 2 or 1
  if header == 2 then line(2, view.subtitle) end

  local footer = frame.height >= 3 and 1 or 0
  local visible = frame.height - header - footer
  local preview_file
  if not patch and view.selected and frame.width >= 96 and visible >= 5 then
    preview_file = view.rows[view.selected].file
  elseif snapshot.preview and not snapshot.preview.rows then
    snapshot.preview = nil
  end
  local list_width = preview_file and math.min(56, math.floor(frame.width * 0.42)) or frame.width
  view.half_page = math.max(1, math.floor(visible / 2))
  local from = view.top or 1
  local active_row = view.selected or (patch and patch.hunk and patch.hunks[patch.hunk].row)
  local selection = patch and patch.selection
  local first, last, count
  if selection then
    first, last, count = selection_bounds(selection)
    local header_row = selection.hunk.row
    first, last = first + header_row, last + header_row
    active_row = header_row + selection.changed[selection.cursor]
  end
  if active_row then
    from = math.max(active_row - visible + 1, math.min(from, active_row))
  end
  from = math.max(1, math.min(from, #view.rows - visible + 1))
  view.top = from
  for i = from, math.min(#view.rows, from + visible - 1) do
    local row = view.rows[i]
    local selected = i == active_row
    local ranged = selection and first <= i and i <= last and row.text:match("^[+-]")
    local prefix = row.file and (selected and "› " or "  ") or ""
    local style = selected and highlight or ranged and range_highlight or row.style
    line(header + i - from + 1, prefix .. row.text, style, 1, list_width)
  end
  if preview_file then
    local rows = request_preview(block, view, preview_file)
    for y = header + 1, header + visible do
      line(y, "│", divider, list_width + 2, 1)
    end
    local x = list_width + 4
    local width = frame.width - x + 1
    line(header + 1, preview_file.kind .. " preview · " .. preview_file.name, heading, x, width)
    if not rows then
      line(header + 2, "Loading preview…", nil, x, width)
    else
      local preview_visible = visible - 1
      local more = #rows > preview_visible
      for i = 1, math.min(#rows, preview_visible - (more and 1 or 0)) do
        local row = rows[i]
        line(header + i + 1, row.text, row.style, x, width)
      end
      if more then line(header + visible, "… Enter for full diff", heading, x, width) end
    end
  end
  if footer == 1 then
    local hints = patch and "[c/]c hunk · j/k scroll · u/d half-page · g/G top/end · r refresh · q back"
      or "j/k select · u/d half-page · g/G top/end · Enter diff · r refresh · q close"
    local actionable = patch and patch.raw and patch.file or not patch and view.selected and view.rows[view.selected].file
    if selection then
      local mark = selection.anchor and "clear mark" or "mark range"
      local action = patch.file.kind == "Staged" and "unstage" or "stage"
      hints = string.format("LINE · %d selected · j/k move · v %s · s %s · Esc cancel", count, mark, action)
    elseif actionable and actionable.kind ~= "Conflict" and actionable.path:sub(-1) ~= "/" then
      local action = actionable.kind == "Staged" and "s unstage · " or "s stage · "
      hints = action .. (patch and "v lines · " or "") .. hints
    end
    if not patch and view.has_staged and not view.has_conflicts then hints = "c commit · " .. hints end
    if #view.rows > visible then
      hints = from .. "–" .. math.min(#view.rows, from + visible - 1) .. "/" .. #view.rows .. "  " .. hints
    end
    line(frame.height, view.notice or hints, heading)
  end
end

rex.block_type({
  name = "local.git.inspector",
  title = "Git Inspector",
  description = "Git status, preview, staging, and interactive commits",
  options = { cwd = "string" },
  create = refresh,
  draw = draw,
  key = function(block, event)
    local key = event.key
    local patch, snapshot = block.cache.diff, block.cache.snapshot
    if not snapshot then return end
    local prefix = patch and patch.hunk_prefix
    if patch then
      patch.hunk_prefix = not patch.selection and (key == "[" or key == "]") and key or nil
      if patch.hunk_prefix then return end
    end
    local half_page = (patch or snapshot).half_page or 1
    local step = (key == "j" or key == "down") and 1 or (key == "k" or key == "up") and -1
    if key == "d" then step = half_page end
    if key == "u" then step = -half_page end
    if key == "q" or key == "esc" or key == "escape" then
      if not patch then
        block:close()
        return
      end
      if patch.selection then
        patch.selection, patch.notice = nil, nil
      else
        block.cache.diff = nil
      end
    elseif key == "r" then
      if patch then reopen_diff(block, patch.file, patch.file.kind, patch.top) else refresh(block) end
    elseif patch and key == "tab" and opposite_side[patch.file.kind] then
      reopen_diff(block, patch.file, opposite_side[patch.file.kind])
    elseif key == "enter" and not patch and snapshot.selected then
      open_diff(block, snapshot.rows[snapshot.selected].file)
    elseif patch and key == "v" then
      select_lines(patch)
    elseif key == "s" then
      if patch then
        apply_hunk(block, patch)
      elseif snapshot.selected then
        apply_file(block, snapshot.rows[snapshot.selected].file)
      end
    elseif patch and key == "c" and prefix then
      patch.notice = nil
      jump_hunk(patch, prefix == "]" and 1 or -1)
    elseif not patch and key == "c" then
      open_commit(block)
    elseif key == "g" or key == "G" then -- Rex reports shift+g as "G".
      local to_end = key == "G"
      if patch and patch.selection then
        patch.selection.cursor = to_end and #patch.selection.changed or 1
      elseif patch then
        patch.notice, patch.hunk = nil, nil
        patch.top = to_end and #patch.rows or 1 -- draw() clamps to the last page.
      else
        snapshot.notice = nil
        for i, row in ipairs(snapshot.rows) do
          if row.file then
            snapshot.selected = i
            if not to_end then break end
          end
        end
      end
    elseif step and patch then
      patch.notice = nil
      if patch.selection then
        move_lines(patch.selection, step)
      else
        patch.hunk = nil
        patch.top = (patch.top or 1) + step
      end
    elseif step and snapshot.selected then
      snapshot.notice = nil
      local start = snapshot.selected
      local direction, last = 1, #snapshot.rows
      if step < 0 then direction, last = -1, 1 end
      for i = start + direction, last, direction do
        if snapshot.rows[i].file then
          snapshot.selected = i
          if math.abs(i - start) >= math.abs(step) then break end
        end
      end
    else
      return
    end
    block:redraw()
  end,
})
