; extends

; Underscores in a wiki link ([[MOE_26164_UAV]]) are part of the name, not
; emphasis. Priority 110 beats the default rules, which hide them.
((shortcut_link
  (link_text
    (emphasis) @notes.link))
  (#set! priority 110))

((shortcut_link
  (link_text
    (emphasis
      (emphasis_delimiter) @notes.link)))
  (#set! priority 110)
  (#set! conceal "_"))
