; Robot Framework colours come from languages/robot_grammar.lua, a port of RobotCode's TextMate
; grammar, because the Tree-sitter grammar loses the rest of a file after syntax it does not know,
; such as single-star headers, nested variables and GROUP. This query only limits spell checking
; to comments and documentation.

[
  (comment)
  (extra_text)
] @spell

(setting_statement
  name: (setting_name) @_name
  (arguments
    (argument
      (text_chunk) @spell))
  (#any-of? @_name "Documentation" "documentation" "DOCUMENTATION"))

(setting_statement
  name: (setting_name) @_name
  (arguments
    (continuation
      (argument
        (text_chunk) @spell)))
  (#any-of? @_name "Documentation" "documentation" "DOCUMENTATION"))

(keyword_setting
  name: (keyword_setting_name) @_name
  (arguments
    (argument
      (text_chunk) @spell))
  (#any-of? @_name "Documentation" "documentation" "DOCUMENTATION"))

(keyword_setting
  name: (keyword_setting_name) @_name
  (arguments
    (continuation
      (argument
        (text_chunk) @spell)))
  (#any-of? @_name "Documentation" "documentation" "DOCUMENTATION"))

(test_case_setting
  name: (test_case_setting_name) @_name
  (arguments
    (argument
      (text_chunk) @spell))
  (#any-of? @_name "Documentation" "documentation" "DOCUMENTATION"))

(test_case_setting
  name: (test_case_setting_name) @_name
  (arguments
    (continuation
      (argument
        (text_chunk) @spell)))
  (#any-of? @_name "Documentation" "documentation" "DOCUMENTATION"))
