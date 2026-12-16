
local ok, kb = pcall(dofile, (os.getenv("HOME") or "") .. "/.config/hypr/keyboard.lua")
if not ok or type(kb) ~= "table" then
  kb = { layout = "us,fr", variant = "intl,azerty" }
end

hl.config({
  input = {
    kb_layout = kb.layout,
    kb_variant = kb.variant,
    kb_options = "grp:win_space_toggle",
    numlock_by_default = true,
    repeat_delay = 500,
    repeat_rate = 35,
    follow_mouse = 1,
    touchpad = {
      natural_scroll = true,
      disable_while_typing = true,
      scroll_factor = 0.5,
    },
    sensitivity = 0,
  },
})
