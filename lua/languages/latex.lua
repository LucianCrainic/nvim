-- LaTeX builds with Tectonic and a small local server that shows the PDF in the browser.
local M = {}
local uv = vim.uv
local ns = vim.api.nvim_create_namespace "IdeLatexBuild"
local jobs = {}
local server

M.filetypes = { "tex", "plaintex" }

local function read(path, limit)
  local file = io.open(path, "r")
  if not file then return "" end
  local text = file:read(limit or "*a") or ""
  file:close()
  return text
end

local function declares_document(text)
  for line in text:gmatch "[^\n]+" do
    if line:gsub("%%.*$", ""):find("\\documentclass", 1, true) then return true end
  end
  return false
end

-- The document to compile for `buf`: a `% !TEX root = main.tex` comment, the buffer itself when it
-- has \documentclass, or the nearest ancestor directory's main file for an \input or \include part.
local function main_file(buf)
  local file = vim.api.nvim_buf_get_name(buf)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, 200, false)
  for index = 1, math.min(5, #lines) do
    local root = lines[index]:match "^%%%s*!%s*[Tt][Ee][Xx]%s+root%s*=%s*(.-)%s*$"
    if root and root ~= "" then return vim.fs.normalize(vim.fs.joinpath(vim.fs.dirname(file), root)) end
  end
  if declares_document(table.concat(lines, "\n")) then return file end
  local stop = vim.fs.root(buf, ".git") or uv.os_homedir()
  local stem = vim.fs.basename(file):gsub("%.tex$", "")
  for dir in vim.fs.parents(file) do
    local candidates = {}
    for name, kind in vim.fs.dir(dir) do
      local path = vim.fs.joinpath(dir, name)
      if kind == "file" and name:match "%.tex$" and path ~= file then
        local text = read(path, 1024 * 1024)
        if declares_document(text) then table.insert(candidates, { path = path, text = text }) end
      end
    end
    table.sort(candidates, function(a, b) return a.path < b.path end)
    for _, candidate in ipairs(candidates) do
      if candidate.text:find(stem, 1, true) then return candidate.path end
    end
    if candidates[1] then return candidates[1].path end
    if dir == stop then break end
  end
end

local function newest_pdf(dir)
  local best, best_time
  for _, path in ipairs(vim.fs.find(function(name) return name:match "%.pdf$" end, { path = dir, limit = math.huge })) do
    local stat = uv.fs_stat(path)
    if stat and (not best_time or stat.mtime.sec > best_time) then
      best, best_time = path, stat.mtime.sec
    end
  end
  return best
end

-- A Tectonic.toml project builds every output under build/; a lone file becomes a PDF beside it.
local function target(buf)
  local project = vim.fs.root(buf, "Tectonic.toml")
  if project then
    return {
      key = project,
      cwd = project,
      cmd = { "tectonic", "-X", "build" },
      pdf = function() return newest_pdf(vim.fs.joinpath(project, "build")) end,
    }
  end
  local main = main_file(buf)
  if not main then return nil end
  local pdf = main:gsub("%.[^./]*$", "") .. ".pdf"
  return {
    key = main,
    cwd = vim.fs.dirname(main),
    cmd = { "tectonic", "-X", "compile", vim.fs.basename(main) },
    pdf = function() return pdf end,
  }
end

local function report(build, result)
  vim.diagnostic.reset(ns)
  local output = (result.stdout or "") .. "\n" .. (result.stderr or "")
  local by_buf, loose, seen = {}, {}, {}
  for line in output:gmatch "[^\n]+" do
    local kind, file, row, message = line:match "^(%a+): (.-):(%d+): (.*)$"
    local severity = kind == "error" and vim.diagnostic.severity.ERROR
      or kind == "warning" and vim.diagnostic.severity.WARN
    -- Box warnings are layout hints, not problems; TeX also repeats them for every rerun.
    if kind == "warning" and (message:match "^Overfull" or message:match "^Underfull") then
      severity = vim.diagnostic.severity.HINT
    end
    if severity and not seen[line] then
      seen[line] = true
      -- \input{chapters/intro} is reported without the .tex extension it was resolved to.
      local path = vim.fs.normalize(vim.fs.joinpath(build.cwd, file))
      local buf = vim.iter(vim.api.nvim_list_bufs()):find(function(b)
        local name = vim.api.nvim_buf_get_name(b)
        return name == path or name == path .. ".tex"
      end)
      if buf then
        by_buf[buf] = by_buf[buf] or {}
        table.insert(by_buf[buf], {
          lnum = tonumber(row) - 1,
          col = 0,
          severity = severity,
          message = message,
          source = "tectonic",
        })
      end
      if kind == "error" then table.insert(loose, line) end
    elseif not severity and line:match "^error:" then
      table.insert(loose, line)
    end
  end
  for buf, items in pairs(by_buf) do
    vim.diagnostic.set(ns, buf, items)
  end
  if result.code == 0 then
    if build.verbose then vim.notify("LaTeX build finished", vim.log.levels.INFO, { title = "Tectonic" }) end
  else
    local detail = #loose > 0 and table.concat(loose, "\n") or vim.trim(output)
    vim.notify("LaTeX build failed\n" .. detail, vim.log.levels.ERROR, { title = "Tectonic" })
  end
end

--- Build the document that owns `buf`. A save during a running build queues one more build.
function M.build(buf, opts)
  buf = buf or vim.api.nvim_get_current_buf()
  opts = opts or {}
  if vim.fn.executable "tectonic" == 0 then
    vim.notify("tectonic not found; install it with your package manager", vim.log.levels.WARN)
    return
  end
  local build = target(buf)
  if not build then
    -- A shared preamble or style file is not a document; saving it should stay quiet.
    if opts.verbose then
      vim.notify(
        "No LaTeX document with \\documentclass includes this file. Add `% !TEX root = main.tex` to choose one.",
        vim.log.levels.WARN
      )
    end
    return
  end
  build.verbose = opts.verbose
  build.on_done = opts.on_done
  local running = jobs[build.key]
  if running then
    running.again = build
    return
  end
  jobs[build.key] = build
  vim.system(
    build.cmd,
    { cwd = build.cwd, text = true },
    vim.schedule_wrap(function(result)
      jobs[build.key] = nil
      report(build, result)
      if build.on_done then build.on_done(result.code == 0, build.pdf()) end
      if build.again then M.build(buf, { verbose = build.again.verbose, on_done = build.again.on_done }) end
    end)
  )
end

local page = [[<!doctype html>
<html><head><meta charset="utf-8"><title>PDF preview</title>
<style>html,body{margin:0;height:100%;background:#282828}iframe{display:block;border:0;width:100%;height:100%}</style>
</head><body><iframe id="pdf"></iframe><script>
const frame = document.getElementById("pdf");
let shown = null, seen = null;
async function poll() {
  try {
    const state = await (await fetch("/version", { cache: "no-store" })).json();
    document.title = state.name + " - PDF preview";
    // Reload only once two polls agree, so a PDF that is still being written is never shown.
    if (state.version && state.version === seen && state.version !== shown) {
      shown = state.version;
      frame.src = "/document.pdf?v=" + encodeURIComponent(shown);
    }
    seen = state.version;
  } catch (error) {
    document.title = "PDF preview (Neovim disconnected)";
  }
  setTimeout(poll, 400);
}
poll();
</script></body></html>]]

local function respond(client, status, content_type, body)
  local head = ("HTTP/1.1 %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"):format(
    status,
    content_type,
    #body
  )
  client:write(head .. body, function() client:close() end)
end

local function version(path)
  local stat = path and uv.fs_stat(path)
  if not stat then return nil end
  return ("%d.%d.%d"):format(stat.mtime.sec, stat.mtime.nsec, stat.size)
end

local function serve(client, path)
  path = path:gsub("%?.*$", "")
  if path == "/" then return respond(client, "200 OK", "text/html; charset=utf-8", page) end
  if path == "/version" then
    server.polled = uv.now()
    local body = vim.json.encode { version = version(server.pdf) or vim.NIL, name = vim.fs.basename(server.pdf) }
    return respond(client, "200 OK", "application/json", body)
  end
  if path == "/document.pdf" then
    local file = io.open(server.pdf, "rb")
    if file then
      local body = file:read "*a"
      file:close()
      return respond(client, "200 OK", "application/pdf", body)
    end
  end
  respond(client, "404 Not Found", "text/plain", "Not found")
end

local function start_server()
  if server then return server end
  local tcp = assert(uv.new_tcp())
  -- Port 0 lets the OS choose a free port, so this never collides with the Markdown preview.
  assert(tcp:bind("127.0.0.1", 0))
  server = { tcp = tcp, port = tcp:getsockname().port }
  tcp:listen(16, function(err)
    if err then return end
    local client = uv.new_tcp()
    tcp:accept(client)
    local request = ""
    client:read_start(function(read_err, chunk)
      if read_err or not chunk then return client:close() end
      request = request .. chunk
      if request:find "\r\n\r\n" then
        client:read_stop()
        local path = request:match "^GET (%S+)"
        if path and server then
          serve(client, path)
        else
          respond(client, "405 Method Not Allowed", "text/plain", "Only GET is supported")
        end
      end
    end)
  end)
  return server
end

function M.stop()
  if not server then return end
  server.tcp:close()
  server = nil
end

local function show(pdf)
  local active = start_server()
  active.pdf = pdf
  -- A page that polled recently picks up the new document itself; otherwise open a tab.
  if active.polled and uv.now() - active.polled < 2000 then
    vim.notify("Preview switched to " .. vim.fs.basename(pdf), vim.log.levels.INFO)
    return
  end
  vim.ui.open(("http://127.0.0.1:%d/"):format(active.port))
end

--- Open the current document's PDF in the browser, building it first when it is missing or stale.
function M.preview(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local build = target(buf)
  if not build then return M.build(buf, { verbose = true }) end
  local pdf = build.pdf()
  local pdf_stat = pdf and uv.fs_stat(pdf)
  local source = uv.fs_stat(vim.api.nvim_buf_get_name(buf))
  local stale = not pdf_stat or (source and source.mtime.sec > pdf_stat.mtime.sec) or vim.bo[buf].modified
  if not stale then return show(pdf) end
  if vim.bo[buf].modified then vim.api.nvim_buf_call(buf, function() vim.cmd "silent update" end) end
  M.build(buf, {
    verbose = true,
    on_done = function(ok, built)
      if ok and built then show(built) end
    end,
  })
end

local definers = {
  newcommand = true,
  renewcommand = true,
  providecommand = true,
  DeclareRobustCommand = true,
  NewDocumentCommand = true,
  RenewDocumentCommand = true,
  DeclareDocumentCommand = true,
}

-- Position of the brace that closes the group opened at `open`, skipping escaped characters.
local function group_end(text, open)
  local depth, index = 0, open
  while index <= #text do
    local char = text:sub(index, index)
    if char == "\\" then
      index = index + 1
    elseif char == "{" then
      depth = depth + 1
    elseif char == "}" then
      depth = depth - 1
      if depth == 0 then return index end
    end
    index = index + 1
  end
end

-- The braced body of a definition: after the name, any [n] and [default] groups and, for
-- \NewDocumentCommand, the argument specification.
local function definition_body(text, definer, after)
  local position = after
  while true do
    local _, stop = text:find("^%s*%b[]", position)
    if not stop then break end
    position = stop + 1
  end
  local groups = definer:match "DocumentCommand$" and 2 or 1
  for _ = 1, groups do
    local open = text:match("^%s*(){", position)
    local close = open and group_end(text, open)
    if not close then return "" end
    if _ == groups then return text:sub(open, close) end
    position = close + 1
  end
end

-- Classify user macros such as \newcommand{\secref}[1]{...\ref*{#1}} by what their body calls.
local function scan_definitions(text, found)
  for definer, name, after in text:gmatch "\\(%a+)%*?%s*{?%s*\\([%a@]+)%s*}?()" do
    if definers[definer] then
      local body = definition_body(text, definer, after)
      local references = vim
        .iter(body:gmatch "\\(%a*ref)%*?%s*[{%[]")
        :any(function(command) return command ~= "href" end)
      local kind = body:find "\\label%s*{" and "labelDefinitionCommands"
        or references and "labelReferenceCommands"
        or body:find "\\%a*cite%a*%*?%s*[{%[]" and "citationCommands"
      if kind then found[kind][name] = true end
    end
  end
end

--- Custom label and citation macros defined anywhere in the project, in texlab's setting format.
function M.custom_commands(root)
  local found = { labelDefinitionCommands = {}, labelReferenceCommands = {}, citationCommands = {} }
  if not root then return {} end
  local budget = 2000
  local skip = function(dir)
    local name = vim.fs.basename(dir)
    return not name:match "^%." and name ~= "node_modules" and name ~= "build"
  end
  for name, kind in vim.fs.dir(root, { depth = 6, skip = skip }) do
    if kind == "file" and (name:match "%.tex$" or name:match "%.sty$" or name:match "%.cls$") then
      scan_definitions(read(vim.fs.joinpath(root, name), 1024 * 1024), found)
      budget = budget - 1
      if budget == 0 then break end
    end
  end
  local result = {}
  for kind, names in pairs(found) do
    result[kind] = vim.tbl_keys(names)
    table.sort(result[kind])
  end
  return result
end

function M.lsp_config()
  return {
    before_init = function(_, config)
      -- texlab only knows \ref-style commands; teach it the project's own wrappers so labels,
      -- go-to-definition and completion work inside \secref{...} and similar macros.
      config.settings.texlab.experimental = M.custom_commands(config.root_dir)
    end,
    settings = {
      texlab = {
        -- :LspTexlabBuild uses Tectonic too; Neovim owns build-on-save so diagnostics are not duplicated.
        build = { executable = "tectonic", args = { "-X", "compile", "%f" }, onSave = false },
        latexFormatter = "none",
      },
    },
  }
end

function M.setup()
  vim.g.tex_flavor = "latex"
  vim.g.ide_latex_build_on_save = vim.g.ide_latex_build_on_save ~= false
  local group = vim.api.nvim_create_augroup("IdeLatex", { clear = true })
  vim.api.nvim_create_autocmd("BufWritePost", {
    group = group,
    pattern = "*.tex",
    callback = function(event)
      if vim.g.ide_latex_build_on_save then M.build(event.buf) end
    end,
  })
  vim.api.nvim_create_autocmd("VimLeavePre", { group = group, callback = M.stop })
  local map = require("core.keys").map
  local ft = { ft = M.filetypes }
  -- texlab resolves \input, \include, labels, citations and macros; Vim's gd only searches text.
  map("n", "gd", vim.lsp.buf.definition, "Go to LaTeX definition or included file", ft)
  map("n", "<leader>ob", function() M.build(0, { verbose = true }) end, "Build LaTeX document with Tectonic", ft)
  map("n", "<leader>op", function() M.preview(0) end, "Preview PDF in browser", ft)
  map("n", "<leader>oa", function()
    vim.g.ide_latex_build_on_save = not vim.g.ide_latex_build_on_save
    vim.notify("LaTeX build on save " .. (vim.g.ide_latex_build_on_save and "enabled" or "disabled"))
  end, "Toggle LaTeX build on save", ft)
  map("n", "<leader>os", M.stop, "Stop PDF preview server", ft)
end

return M
