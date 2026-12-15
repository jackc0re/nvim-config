; extends

; Neovim ignores code block languages with symbols in the name, so map them here
((fenced_code_block
  (info_string
    (language) @_lang)
  (code_fence_content) @injection.content)
  (#any-of? @_lang "c#" "C#")
  (#set! injection.language "c_sharp"))

((fenced_code_block
  (info_string
    (language) @_lang)
  (code_fence_content) @injection.content)
  (#any-of? @_lang "c++" "C++")
  (#set! injection.language "cpp"))
