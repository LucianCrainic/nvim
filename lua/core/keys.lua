local M = {}
local entries = {}
local expanded = {}
local filetype_group

local groups = {
  a = { "Actions", "󱐋" },
  b = { "Buffers", "󰈔" },
  c = { "Code", "" },
  d = { "Debug", "" },
  e = { "Explorer", "󰉋" },
  f = { "Find", "" },
  g = { "Git", "󰊢" },
  h = { "Help", "󰋖" },
  l = { "Language server", "󰘦" },
  m = { "Build and run", "󰙅" },
  o = { "Documents and previews", "󰈙" },
  p = { "Projects", "󰏖" },
  q = { "Sessions and quit", "󰗼" },
  r = { "Replace", "󰛔" },
  s = { "Search text", "󰱼" },
  t = { "Tests", "󰙨" },
  u = { "Interface", "󰔎" },
  v = { "Terminal", "" },
  w = { "Windows and tabpages", "󱂬" },
  x = { "Diagnostics and quickfix", "󰒡" },
  z = { "Folds", "▸" },
}

local function normalize(key) return vim.api.nvim_replace_termcodes(key, true, true, true) end

local function modes_of(modes)
  local result = {}
  for _, mode in ipairs(type(modes) == "string" and { modes } or modes) do
    vim.list_extend(result, mode == "v" and { "x", "s" } or { mode })
  end
  return result
end

function M.map(modes, lhs, rhs, desc, opts)
  assert(type(desc) == "string" and desc ~= "", "Missing description for " .. lhs)
  opts = vim.tbl_extend("force", { silent = true, desc = desc }, opts or {})
  local filetypes = type(opts.ft) == "string" and { opts.ft } or opts.ft
  opts.ft = nil
  local key = normalize(lhs)
  local entry = { modes = modes_of(modes), lhs = lhs, key = key, desc = desc, filetypes = filetypes }
  local prefix = key:match "^ ([^ ])"
  assert(not prefix or groups[prefix], "Unregistered leader group for " .. lhs)

  for _, mode in ipairs(entry.modes) do
    local id = mode .. key
    for _, old in ipairs(entries) do
      if vim.tbl_contains(old.modes, mode) then
        local old_key = old.key
        local overlaps = not filetypes
          or not old.filetypes
          or vim.iter(filetypes):any(function(ft) return vim.tbl_contains(old.filetypes, ft) end)
        if overlaps and (vim.startswith(key, old_key) or vim.startswith(old_key, key)) then
          error(("Conflicting mappings %s and %s (%s): %s / %s"):format(lhs, old.lhs, mode, old.desc, desc))
        end
      end
    end
    expanded[id] = expanded[id] or {}
    table.insert(expanded[id], entry)
  end
  table.insert(entries, entry)

  if filetypes then
    filetype_group = filetype_group or vim.api.nvim_create_augroup("IdeFiletypeKeys", { clear = true })
    vim.api.nvim_create_autocmd("FileType", {
      group = filetype_group,
      pattern = filetypes,
      callback = function(event) vim.keymap.set(modes, lhs, rhs, vim.tbl_extend("force", opts, { buffer = event.buf })) end,
    })
  else
    vim.keymap.set(modes, lhs, rhs, opts)
  end
end

function M.lookup(lhs, mode)
  local candidates = expanded[(mode or "n") .. normalize(lhs)] or {}
  for _, entry in ipairs(candidates) do
    if not entry.filetypes or vim.tbl_contains(entry.filetypes, vim.bo.filetype) then return entry end
  end
end

function M.which_key(opts)
  local wk = require "which-key"
  wk.setup(opts)
  for key, group in pairs(groups) do
    wk.add { "<leader>" .. key, group = group[1], icon = group[2], mode = { "n", "x" } }
  end
end

function M.audit()
  local issues, scopes = {}, {}
  for _, mode in ipairs { "n", "x", "s", "o", "i", "t" } do
    scopes[mode] = { global = {}, buffer = {} }
    for scope, maps in pairs {
      global = vim.api.nvim_get_keymap(mode),
      buffer = vim.api.nvim_buf_get_keymap(0, mode),
    } do
      for _, map in ipairs(maps) do
        local key = normalize(map.lhs)
        scopes[mode][scope][key] = map
        local prefix = key:match "^ ([^ ])"
        if prefix then
          local entry = M.lookup(map.lhs, mode)
          if not groups[prefix] or not map.desc or map.desc == "" then
            table.insert(issues, ("%s (%s) lacks a group or description"):format(map.lhs, mode))
          elseif
            (not entry or (scope == "buffer") ~= (entry.filetypes ~= nil))
            and not vim.startswith(map.desc, "which-key-trigger")
          then
            table.insert(issues, ("%s (%s) is outside the shortcut registry"):format(map.lhs, mode))
          end
        end
      end
    end
  end
  for _, entry in ipairs(entries) do
    if not entry.filetypes or vim.tbl_contains(entry.filetypes, vim.bo.filetype) then
      for _, mode in ipairs(entry.modes) do
        local scope = scopes[mode]
        local actual = scope and scope[entry.filetypes and "buffer" or "global"][entry.key]
        if not actual or actual.desc ~= entry.desc then
          table.insert(issues, ("%s (%s) is missing or overwritten"):format(entry.lhs, mode))
        end
      end
    end
  end
  return issues
end

function M.write_reference(path)
  local lines = {
    "# Shortcuts",
    "",
    "Generated from the configuration with `:IdeKeyDocs`. Space is the leader.",
    "",
    "| Key | Mode | Scope | Action |",
    "| --- | --- | --- | --- |",
  }
  local ordered = vim.list_extend({}, entries)
  table.sort(ordered, function(a, b)
    if a.lhs == b.lhs then return table.concat(a.modes) < table.concat(b.modes) end
    return normalize(a.lhs) < normalize(b.lhs)
  end)
  local function cell(value) return (value:gsub("|", "\\|")) end
  for _, entry in ipairs(ordered) do
    local lhs = entry.lhs:gsub("^<[Ll]eader>", "Space ")
    table.insert(
      lines,
      ("| `%s` | %s | %s | %s |"):format(
        cell(lhs),
        table.concat(entry.modes, ", "),
        entry.filetypes and table.concat(entry.filetypes, ", ") or "All buffers",
        cell(entry.desc)
      )
    )
  end
  vim.fn.writefile(lines, path)
end

return M
