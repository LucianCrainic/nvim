-- A Lua port of the Robot Framework rules in RobotCode's TextMate grammar
-- (syntaxes/robotframework.tmLanguage.json in the RobotCode VSCode extension).
--
-- TextMate reads a Robot file line by line. A section header sets the section, and the first line
-- of a setting, test, keyword or step opens a statement that continues across `...`, comment and
-- blank lines. Within a line, cells are separated by two spaces or a tab. tokenize() keeps the same
-- state, so a line is coloured exactly as RobotCode's grammar colours it in VSCode.
--
-- Spans are { start, end, group, depth } with 0-based, end-exclusive byte columns. Nested spans
-- (a variable inside a keyword name) have a greater depth and are drawn over their parent.
-- Only the English section and setting names are recognised; RobotCode's semantic tokens also
-- cover translated files once the language server attaches.
local M = {}

local SEP = { "  ", "\t" }

-- Group names. robot_syntax.lua gives each a colour.
local G = {
  comment = "@comment",
  header = "@markup.heading",
  header_comment = "@markup.heading.comment",
  header_unknown = "@keyword",
  setting = "@keyword",
  control = "@keyword",
  import = "@keyword.import",
  operator = "@operator",
  name = "@function",
  call = "@function.call",
  argument = "@string",
  escape = "@string.escape",
  variable = "@variable",
  punctuation = "@punctuation.special",
  number = "@number",
  constant = "@constant.builtin",
  builtin = "@function.builtin",
  type = "@type.builtin",
  bold = "@markup.strong",
  italic = "@markup.italic",
}

-- Position of the next cell separator at or after i: two spaces, or a tab with an optional space.
local function next_separator(line, i)
  local best
  for _, sep in ipairs(SEP) do
    local s = line:find(sep, i, true)
    if s and (not best or s < best) then best = s end
  end
  if best and line:sub(best, best) == " " and line:sub(best + 1, best + 1) == "\t" then return best end
  if best and best > i and line:sub(best, best) == "\t" and line:sub(best - 1, best - 1) == " " then return best - 1 end
  return best
end

-- The cell starting at i ends before the next separator or at the end of the line.
local function cell_end(line, i)
  local sep = next_separator(line, i)
  local e = (sep or #line + 1) - 1
  while e >= i and line:sub(e, e):match "%s" do
    e = e - 1
  end
  return e
end

local function skip_space(line, i) return line:find("%S", i) or #line + 1 end

local function is_separator_before(line, i)
  return i == 1
    or line:sub(1, i - 1):match "^%s*$" ~= nil
    or line:sub(i - 2, i - 1) == "  "
    or line:sub(i - 1, i - 1) == "\t"
end

local Tokens = {}
Tokens.__index = Tokens

local function new_tokens() return setmetatable({ spans = {} }, Tokens) end

-- s and e are 1-based inclusive Lua positions.
function Tokens:add(s, e, group, depth)
  if e >= s then table.insert(self.spans, { s - 1, e, group, depth or 0 }) end
end

-- #escape: Python escape sequences, then a backslash with any character. Returns the last position.
local function escape_end(line, i, stop)
  if line:sub(i, i) ~= "\\" or i >= stop then return end
  local rest = line:sub(i + 1, stop)
  for _, pattern in ipairs { "^x%x%x", "^u%x%x%x%x", "^U%x%x%x%x%x%x%x%x", "^N{[^}]*}", "^[0-7][0-7]?[0-7]?" } do
    local _, e = rest:find(pattern)
    if e then return i + e end
  end
  return i + 1
end

local variable -- forward declaration, variables nest

-- Simple braces inside a variable name, such as ${dict}{key} in old syntax or ${x{1}}.
local function curly_braces(line, i, stop, t, depth)
  t:add(i, i, G.punctuation, depth)
  local j = i + 1
  while j <= stop do
    local c = line:sub(j, j)
    local esc = escape_end(line, j, stop)
    if esc then
      t:add(j, esc, G.escape, depth)
      j = esc + 1
    elseif c:match "[$@&%%]" and line:sub(j + 1, j + 1) == "{" then
      j = variable(line, j, stop, t, depth) + 1
    elseif c == "{" then
      j = curly_braces(line, j, stop, t, depth) + 1
    elseif c == "}" then
      t:add(j, j, G.punctuation, depth)
      return j
    else
      t:add(j, j, G.variable, depth)
      j = j + 1
    end
  end
  return stop
end

-- #variable_item_access: [index] parts after a variable, with one level of nested brackets.
local function item_access(line, i, stop, t, depth)
  while line:sub(i, i) == "[" do
    local level, j = 0, i
    while j <= stop do
      local c = line:sub(j, j)
      if c == "\t" or line:sub(j, j + 1) == "  " then return i - 1 end
      if c == "[" then
        level = level + 1
      elseif c == "]" then
        level = level - 1
        if level == 0 then break end
      end
      j = j + 1
    end
    if j > stop or level ~= 0 then return i - 1 end
    t:add(i, i, G.punctuation, depth)
    t:add(i + 1, j - 1, G.argument, depth)
    local k = i + 1
    while k < j do
      local esc = escape_end(line, k, j - 1)
      if esc then
        t:add(k, esc, G.escape, depth + 1)
        k = esc + 1
      elseif line:sub(k, k):match "[$@&%%]" and line:sub(k + 1, k + 1) == "{" then
        k = variable(line, k, j - 1, t, depth + 1) + 1
      else
        k = k + 1
      end
    end
    t:add(j, j, G.punctuation, depth)
    i = j + 1
  end
  return i - 1
end

local python -- forward declaration

-- #variables at i: ${{ expression }}, ${name}[index] and %{ENV=default}. Returns the last position.
function variable(line, i, stop, t, depth)
  depth = depth or 0
  local sigil = line:sub(i, i)
  if sigil == "%" then
    -- #env_var with #env_key_value_pair
    t:add(i, i + 1, G.punctuation, depth)
    local j = i + 2
    local key_end = j - 1
    while
      key_end + 1 <= stop
      and not line:sub(key_end + 1, key_end + 1):match "[=}\t]"
      and line:sub(key_end + 1, key_end + 2) ~= "  "
    do
      key_end = key_end + 1
    end
    while key_end >= j and line:sub(key_end, key_end) == " " do
      key_end = key_end - 1
    end
    t:add(j, key_end, G.variable, depth)
    j = key_end + 1
    if line:sub(j, j) == "=" then
      t:add(j, j, G.operator, depth)
      j = j + 1
      local value_start = j
      while j <= stop and line:sub(j, j) ~= "}" and line:sub(j, j + 1) ~= "  " and line:sub(j, j) ~= "\t" do
        if line:sub(j, j):match "[$@&%%]" and line:sub(j + 1, j + 1) == "{" then
          t:add(value_start, j - 1, G.argument, depth)
          j = variable(line, j, stop, t, depth + 1) + 1
          value_start = j
        else
          j = j + 1
        end
      end
      t:add(value_start, j - 1, G.argument, depth)
    end
    if line:sub(j, j) == "}" then
      t:add(j, j, G.punctuation, depth)
      return j
    end
    return j - 1
  end
  if line:sub(i + 2, i + 2) == "{" then
    -- #expression_var: Python between ${{ and }}
    t:add(i, i + 2, G.punctuation, depth)
    local close = python(line, i + 3, stop, t, depth, true)
    if line:sub(close, close + 1) == "}}" then
      t:add(close, close + 1, G.punctuation, depth)
      return close + 1
    end
    return close - 1
  end
  -- #simple_var
  t:add(i, i + 1, G.punctuation, depth)
  local j = i + 2
  while j <= stop do
    local c = line:sub(j, j)
    if c == "\t" or line:sub(j, j + 1) == "  " then return j - 1 end
    local esc = escape_end(line, j, stop)
    if esc then
      t:add(j, esc, G.escape, depth)
      j = esc + 1
    elseif c:match "[$@&%%]" and line:sub(j + 1, j + 1) == "{" then
      j = variable(line, j, stop, t, depth + 1) + 1
    elseif c == "{" then
      j = curly_braces(line, j, stop, t, depth) + 1
    elseif c == "}" then
      t:add(j, j, G.punctuation, depth)
      return item_access(line, j + 1, stop, t, depth)
    else
      t:add(j, j, G.variable, depth)
      j = j + 1
    end
  end
  return stop
end

local function starts_variable(line, i) return line:sub(i, i):match "[$@&%%]" and line:sub(i + 1, i + 1) == "{" end

-- Escapes and variables inside a cell whose own colour is already set.
local function cell_contents(line, s, e, t, depth)
  local i = s
  while i <= e do
    local esc = escape_end(line, i, e)
    if esc then
      t:add(i, esc, G.escape, depth)
      i = esc + 1
    elseif starts_variable(line, i) then
      i = variable(line, i, e, t, depth) + 1
    else
      i = i + 1
    end
  end
end

-- The Python subset of RobotCode's #expression rules, for conditions and ${{ }}.
local python_words = {
  ["and"] = G.control,
  ["or"] = G.control,
  ["not"] = G.control,
  ["in"] = G.control,
  ["is"] = G.control,
  ["for"] = G.control,
  ["if"] = G.control,
  ["else"] = G.control,
  ["await"] = G.control,
  ["True"] = G.constant,
  ["False"] = G.constant,
  ["None"] = G.constant,
  ["NotImplemented"] = G.constant,
  ["Ellipsis"] = G.constant,
}
for word in
  ([[abs aiter all any anext ascii bin breakpoint callable chr compile copyright credits delattr dir divmod
  enumerate eval exec exit filter format getattr globals hasattr hash help hex id input isinstance issubclass iter
  len license locals map max memoryview min next oct open ord pow print quit range reload repr reversed round
  setattr sorted sum vars zip __import__]]):gmatch "%S+"
do
  python_words[word] = G.builtin
end
for word in
  ([[bool bytearray bytes classmethod complex dict float frozenset int list object property set slice
  staticmethod str super tuple type]]):gmatch "%S+"
do
  python_words[word] = G.type
end
local python_operators = {
  "**",
  "//",
  "==",
  "!=",
  ">=",
  "<=",
  "<<",
  ">>",
  ":=",
  "+",
  "-",
  "*",
  "/",
  "%",
  "@",
  "<",
  ">",
  "&",
  "|",
  "^",
  "~",
  "=",
}

-- Tokenizes Python from i to stop. With in_braces, stops at the }} that closes ${{ and returns
-- its position. Otherwise returns stop + 1.
function python(line, i, stop, t, depth, in_braces)
  local braces = 0
  while i <= stop do
    local c = line:sub(i, i)
    if in_braces and braces == 0 and line:sub(i, i + 1) == "}}" then return i end
    if in_braces and (c == "\t" or line:sub(i, i + 1) == "  ") then return i end
    local word = line:match("^[%a_][%w_]*", i)
    local number = line:match("^%d[%w_]*%.?%d*", i) or line:match("^%.%d+", i)
    if c:match "%s" then
      i = i + 1
    elseif starts_variable(line, i) then
      i = variable(line, i, stop, t, depth) + 1
    elseif c == "$" and line:match("^[%a_]", i + 1) then
      local name = line:match("^[%a_][%w_]*", i + 1)
      t:add(i, i, G.punctuation, depth)
      t:add(i + 1, i + #name, G.variable, depth)
      i = i + 1 + #name
    elseif c == "'" or c == '"' then
      local j = i + 1
      while j <= stop and line:sub(j, j) ~= c do
        local esc = escape_end(line, j, stop)
        if esc then
          t:add(j, esc, G.escape, depth + 1)
          j = esc + 1
        else
          j = j + 1
        end
      end
      t:add(i, i, G.punctuation, depth)
      t:add(i + 1, j - 1, G.argument, depth)
      if j <= stop then t:add(j, j, G.punctuation, depth) end
      i = j + 1
    elseif number then
      t:add(i, i + #number - 1, G.number, depth)
      i = i + #number
    elseif word then
      local group = python_words[word]
      if not group and (word:match "Error$" or word:match "Exception$" or word:match "Warning$") then group = G.type end
      if group and line:sub(i - 1, i - 1) ~= "." then t:add(i, i + #word - 1, group, depth) end
      i = i + #word
    elseif c:match "[%(%)%[%]{},%.:;]" then
      if c == "{" then braces = braces + 1 end
      if c == "}" then braces = braces - 1 end
      t:add(i, i, G.punctuation, depth)
      i = i + 1
    else
      local matched
      for _, op in ipairs(python_operators) do
        if line:sub(i, i + #op - 1) == op then
          matched = op
          break
        end
      end
      if matched then t:add(i, i + #matched - 1, G.operator, depth) end
      i = i + (matched and #matched or 1)
    end
  end
  return stop + 1
end

-- #comment (after a separator) and #comment_line run to the end of the line.
local function comment_at(line, i) return line:sub(i, i) == "#" and is_separator_before(line, i) end

-- #line_continuation: `...` as the first cell of the line.
local function continuation_at(line, i)
  return line:sub(i, i + 2) == "..."
    and line:sub(1, i - 1):match "^%s*$" ~= nil
    and (i + 3 > #line or line:sub(i + 3, i + 3):match "%s")
end

-- #argument_items from i to the end of the line. A hook can claim a cell first.
local function arguments(line, i, t, hook, mode)
  while i <= #line do
    i = skip_space(line, i)
    if i > #line then break end
    if comment_at(line, i) then
      t:add(i, #line, G.comment)
      break
    end
    local e = cell_end(line, i)
    if continuation_at(line, i) then
      t:add(i, i + 2, G.operator)
    elseif not (hook and hook(line, i, e, t)) then
      if mode == "doc" then
        M.documentation_cell(line, i, e, t)
      else
        t:add(i, e, G.argument)
        cell_contents(line, i, e, t, 1)
        if mode == "argdef" then
          -- #argument_definition: `=` right after a variable separates the default value.
          local close = line:find("}=", i, true)
          if close and close < e then t:add(close + 1, close + 1, G.operator, 2) end
        end
      end
    end
    i = e + 1
  end
end

-- #documentation_bold and #documentation_italic: markers open after whitespace and close before
-- whitespace, the other marker or a full stop.
local function doc_markup(line, s, e, t)
  for _, marker in ipairs { { "*", G.bold, "[%s_%.]" }, { "_", G.italic, "[%s%*%.]" } } do
    local char, group, after = marker[1], marker[2], marker[3]
    local i = s
    while i <= e do
      local open = line:find(char, i, true)
      if not open or open > e then break end
      local before = open == 1 or line:sub(open - 1, open - 1):match "%s"
      local close = line:find(char, open + 2, true)
      local follows = close and (close == #line or line:sub(close + 1, close + 1):match(after))
      if
        before
        and close
        and line:sub(open + 1, open + 1):match "%S"
        and line:sub(close - 1, close - 1):match "%S"
        and follows
      then
        t:add(open, open, G.punctuation, 1)
        t:add(open + 1, close - 1, group, 1)
        t:add(close, close, G.punctuation, 1)
        i = close + 1
      else
        i = open + 1
      end
    end
  end
end

-- #documentation_argument: plain text with markup, escapes and variables.
function M.documentation_cell(line, s, e, t)
  doc_markup(line, s, e, t)
  cell_contents(line, s, e, t, 2)
end

-- #variable_assignment for the first cell of a Variables line, VAR, or `${a}    ${b}=`.
local function assignment(line, s, e, t)
  local i = s
  while i <= e do
    if starts_variable(line, i) and line:sub(i, i) ~= "%" then
      t:add(i, i + 1, G.punctuation)
      local j = i + 2
      local level = 1
      while j <= e do
        local c = line:sub(j, j)
        local esc = escape_end(line, j, e)
        if esc then
          t:add(j, esc, G.escape, 1)
          j = esc + 1
        elseif starts_variable(line, j) then
          j = variable(line, j, e, t, 1) + 1
        elseif c == "{" then
          level = level + 1
          j = j + 1
        elseif c == "}" then
          level = level - 1
          if level == 0 then break end
          j = j + 1
        else
          t:add(j, j, G.variable)
          j = j + 1
        end
      end
      if j > e then return end
      t:add(j, j, G.punctuation)
      j = j + 1
      -- #variable_assignment_index
      while line:sub(j, j) == "[" do
        local close = line:find("]", j, true)
        if not close or close > e then break end
        t:add(j, j, G.punctuation)
        t:add(j + 1, close - 1, G.argument)
        cell_contents(line, j + 1, close - 1, t, 1)
        t:add(close, close, G.punctuation)
        j = close + 1
      end
      local equals = line:match("^ ?=", j)
      if equals then t:add(j + #equals - 1, j + #equals - 1, G.operator) end
      i = j + (equals and #equals or 0)
    else
      i = i + 1
    end
  end
end

-- A complete assignment target: ${name}, @{list}[0] or &{dict} with an optional `=`.
local function assignment_target(cell)
  local sigil_end = cell:match "^[$@&]{()"
  if not sigil_end then return false end
  local level, j = 1, sigil_end
  while j <= #cell and level > 0 do
    local c = cell:sub(j, j)
    if c == "{" then level = level + 1 end
    if c == "}" then level = level - 1 end
    j = j + 1
  end
  if level ~= 0 then return false end
  local rest = cell:sub(j):gsub("%b[]", "")
  return rest == "" or rest == "=" or rest == " ="
end

-- #keyword_usage: the keyword cell, with escapes and variables inside.
local function keyword_cell(line, s, e, t)
  t:add(s, e, G.call)
  cell_contents(line, s, e, t, 1)
end

local sections = {
  settings = { "setting", "settings" },
  variables = { "variable", "variables" },
  testcases = { "test case", "test cases" },
  tasks = { "task", "tasks" },
  keywords = { "keyword", "keywords" },
  comments = { "comment", "comments" },
}
local section_of = {}
for section, names in pairs(sections) do
  for _, name in ipairs(names) do
    section_of[name] = section
  end
end
-- Sections whose header regex captures the rest of the line as a comment.
local header_tail = { settings = true, testcases = true, tasks = true, comments = true }
local header_group = {
  settings = G.header,
  variables = G.header,
  testcases = G.header,
  tasks = G.header,
  keywords = G.header,
  comments = G.header_comment,
}

local function header(line, t)
  local stars = line:match "^%*+%s*"
  local rest = line:sub(#stars + 1)
  -- The name runs to trailing stars, a separator or the end of the line.
  local name = rest:match "^(.-) ?%*+" or rest:match "^(.-)  " or rest:match "^(.-)\t" or rest
  local section = section_of[name:lower()]
  local header_end = #stars + #name
  local trailing = line:match("^ ?%*+", header_end + 1)
  if trailing then header_end = header_end + #trailing end
  if section and not header_tail[section] then
    local after = line:sub(header_end + 1)
    if after ~= "" and not after:match "^  " and not after:match "^ ?\t" then section = nil end
  end
  if not section then
    -- #section: an unknown header, whose contents have no colour.
    t:add(1, cell_end(line, 1), G.header_unknown)
    return "unknown"
  end
  t:add(1, header_end, header_group[section])
  if header_tail[section] and header_end < #line then t:add(header_end + 1, #line, G.comment) end
  return section
end

-- Whether a line keeps the current statement open: `...`, a comment line or a blank line.
local function continues(line)
  local after = line:match "^%s*%.%.%.(.*)$"
  if after then return after:match "^%s*$" or after:match "^  %s*%S" or after:match "^ ?\t%s*%S" end
  return line:match "^%s*#" or line:match "^%s*$"
end

local function exact_cell(line, i, e, words)
  local cell = line:sub(i, e)
  for _, word in ipairs(words) do
    if cell == word then return true end
  end
  return false
end

-- Arguments of an open statement on a continuation line, and the hooks that move it on.
local modes = {}

modes.args = function(line, i, t) arguments(line, i, t) end
modes.doc = function(line, i, t) arguments(line, i, t, nil, "doc") end
modes.argdef = function(line, i, t) arguments(line, i, t, nil, "argdef") end

-- #library_alias: AS or WITH NAME followed by exactly one more cell.
modes.library = function(line, i, t)
  arguments(line, i, t, function(l, s, e, tokens)
    if not exact_cell(l, s, e, { "AS", "WITH NAME" }) or not is_separator_before(l, s) then return false end
    local next_cell = skip_space(l, e + 1)
    if next_cell > #l or l:sub(next_cell, next_cell) == "#" then return false end
    local after = skip_space(l, cell_end(l, next_cell) + 1)
    if after <= #l and l:sub(after, after) ~= "#" then return false end
    tokens:add(s, e, G.import)
    return true
  end)
end

-- #for_values: the first IN, IN RANGE, IN ENUMERATE or IN ZIP.
modes["for"] = function(line, i, t, state)
  arguments(line, i, t, function(l, s, e, tokens)
    if state.mode ~= "for" or not exact_cell(l, s, e, { "IN", "IN RANGE", "IN ENUMERATE", "IN ZIP" }) then
      return false
    end
    if not is_separator_before(l, s) then return false end
    tokens:add(s, e, G.operator)
    state.mode = "args"
    return true
  end)
end

-- #except_variable: the first AS.
modes.except = function(line, i, t, state)
  arguments(line, i, t, function(l, s, e, tokens)
    if state.mode ~= "except" or l:sub(s, e) ~= "AS" or not is_separator_before(l, s) then return false end
    tokens:add(s, e, G.import)
    state.mode = "args"
    return true
  end)
end

local control_flow = { "GROUP", "END", "ELSE", "TRY", "FINALLY", "BREAK", "CONTINUE", "RETURN" }

-- #block_statements: an indented line in a test, task or keyword.
local function block_statement(line, t, state)
  local i = skip_space(line, 1)
  local e = cell_end(line, i)
  local cell = line:sub(i, e)
  local lower = cell:lower()
  if lower == "[documentation]" then
    t:add(i, e, G.setting)
    state.mode = "doc"
  elseif lower == "[arguments]" then
    t:add(i, e, G.setting)
    state.mode = "argdef"
  elseif cell:match "^%[.*%]$" then
    t:add(i, e, G.setting)
    state.mode = "args"
  elseif cell == "IF" or cell == "ELSE IF" or cell == "WHILE" then
    -- #control_flow_expression_statements: the next cell is a Python expression.
    t:add(i, e, G.control)
    state.mode = "args"
    local expr = skip_space(line, e + 1)
    if expr <= #line and not comment_at(line, expr) then
      local expr_end = cell_end(line, expr)
      python(line, expr, expr_end, t, 0)
      e = expr_end
    end
  elseif cell == "FOR" then
    t:add(i, e, G.control)
    state.mode = "for"
  elseif cell == "EXCEPT" then
    t:add(i, e, G.control)
    state.mode = "except"
  elseif exact_cell(line, i, e, control_flow) then
    t:add(i, e, G.control)
    state.mode = "args"
  elseif cell == "VAR" then
    -- #var_statement: the next cell is the variable being created.
    t:add(i, e, G.control)
    state.mode = "args"
    local target = skip_space(line, e + 1)
    if target <= #line then
      local target_end = cell_end(line, target)
      assignment(line, target, target_end, t)
      e = target_end
    end
  else
    -- #returning_keyword_call: `${a}    ${b}=    Keyword`, otherwise #keyword_call.
    local s = i
    while assignment_target(cell) do
      local after = skip_space(line, e + 1)
      if after > #line then break end
      local separator = line:sub(e + 1, after - 1)
      if not (separator:find("  ", 1, true) or separator:find "\t") then break end
      assignment(line, s, e, t)
      s = after
      e = cell_end(line, s)
      cell = line:sub(s, e)
    end
    keyword_cell(line, s, e, t)
    state.mode = "args"
  end
  modes[state.mode](line, e + 1, t, state)
end

-- #testcase_name_def and #keyword_name_def: a cell in the first column.
local function name_definition(line, t, state)
  local e = cell_end(line, 1)
  t:add(1, e, G.name)
  if state.section == "keywords" then
    -- #embedded_argument: ${name} or ${name:pattern} inside a keyword name.
    local i = 1
    while i <= e do
      local esc = escape_end(line, i, e)
      if esc then
        t:add(i, esc, G.escape, 1)
        i = esc + 1
      elseif line:sub(i, i + 1) == "${" then
        t:add(i, i + 1, G.punctuation, 1)
        local j = i + 2
        local key_end = j - 1
        while key_end + 1 <= e and not line:sub(key_end + 1, key_end + 1):match "[=:}]" do
          key_end = key_end + 1
        end
        t:add(j, key_end, G.variable, 1)
        j = key_end + 1
        if line:sub(j, j) == ":" then
          t:add(j, j, G.operator, 1)
          j = j + 1
          local pattern_start, level = j, 0
          while j <= e do
            local c = line:sub(j, j)
            if c == "\\" then
              j = j + 1
            elseif c == "{" then
              level = level + 1
            elseif c == "}" then
              if level == 0 then break end
              level = level - 1
            end
            j = j + 1
          end
          t:add(pattern_start, j - 1, G.argument, 1)
        end
        if line:sub(j, j) == "}" then t:add(j, j, G.punctuation, 1) end
        i = j + 1
      else
        i = i + 1
      end
    end
  else
    cell_contents(line, 1, e, t, 1)
  end
  state.mode = "args"
  modes.args(line, e + 1, t, state)
end

-- #settings_section: Documentation, Library, other settings, and indented unknown settings.
local function setting(line, t, state)
  local indented = line:match "^%s+"
  local i = indented and #indented + 1 or 1
  local e = cell_end(line, i)
  local name = line:sub(i, e):lower()
  if indented then
    t:add(i, e, G.comment)
    state.mode = "args"
  elseif name == "documentation" then
    t:add(i, e, G.setting)
    state.mode = "doc"
  elseif name == "library" then
    t:add(i, e, G.setting)
    state.mode = "library"
  else
    t:add(i, e, G.setting)
    state.mode = "args"
  end
  modes[state.mode](line, e + 1, t, state)
end

-- #variable_setting: the first cell is assigned, the rest are values.
local function variable_definition(line, t, state)
  local e = cell_end(line, 1)
  assignment(line, 1, e, t)
  state.mode = "args"
  modes.args(line, e + 1, t, state)
end

-- State is { section, mode }. section is nil before the first header, and mode names the open
-- statement whose arguments continue on `...` lines.
function M.initial_state() return { section = nil, mode = nil } end

function M.state_key(state) return (state.section or "") .. "|" .. (state.mode or "") end

-- Tokenizes one line. Returns its spans and the state for the next line.
function M.tokenize(line, state)
  local t = new_tokens()
  state = { section = state.section, mode = state.mode }

  if state.mode and not line:match "^%*" and continues(line) then
    if line:match "^%s*#" then
      t:add(skip_space(line, 1), #line, G.comment)
    elseif state.section ~= "comments" and state.section ~= nil and state.section ~= "unknown" then
      modes[state.mode](line, 1, t, state)
    end
    return t.spans, state
  end
  state.mode = nil

  if line:match "^%*" then
    state.section = header(line, t)
  elseif state.section == nil or state.section == "comments" then
    -- #block_comment before the first section and in the Comments section.
    if line ~= "" then t:add(1, #line, G.comment) end
  elseif state.section == "unknown" then
    return t.spans, state
  elseif line:match "^%s*#" then
    t:add(skip_space(line, 1), #line, G.comment)
  elseif state.section == "settings" then
    if line:match "%S" then setting(line, t, state) end
  elseif state.section == "variables" then
    variable_definition(line, t, state)
  elseif line:match "^ ?%S" then
    name_definition(line, t, state)
  elseif line:match "%S" then
    block_statement(line, t, state)
  end
  return t.spans, state
end

return M
