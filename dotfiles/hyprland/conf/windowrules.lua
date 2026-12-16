hl.window_rule({
  name = "windowrule-1",
  match = { title = "^(Picture-in-Picture|Incrustation vidéo)$" },
  float = true,
  pin = true,
  keep_aspect_ratio = true,
  size = { "(monitor_w*0.3)", "(monitor_h*0.3)" },
  move = { "(monitor_w*0.69)", "(monitor_h*0.69)" },
  suppress_event = "fullscreen maximize fullscreenoutput",
})

hl.window_rule({
  name = "windowrule-2",
  match = { class = "^(mpv)$" },
  float = true,
  pin = true,
  keep_aspect_ratio = true,
  size = { "(monitor_w*0.3)", "(monitor_h*0.3)" },
  move = { "(monitor_w*0.69)", "(monitor_h*0.69)" },
  no_initial_focus = true,
})

hl.config({
  binds = {
    allow_pin_fullscreen = true,
  },
})