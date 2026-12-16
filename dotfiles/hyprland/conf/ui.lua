local ok, colors = pcall(dofile, (os.getenv("HOME") or "") .. "/.config/hypr/colors.lua")
if not ok or type(colors) ~= "table" then
  colors = {
    primary = "rgba(d2bcfdee)",
    accent = "rgba(4f3d74ee)",
    inactive = "rgba(49454eaa)",
  }
end


hl.config({
  general = {
    gaps_in = 3,
    gaps_out = 5,
    border_size = 1,
    ["col.active_border"] = colors.primary,
    ["col.inactive_border"] = colors.inactive,
    allow_tearing = false,
  },
  decoration = {
    rounding = 0,
    blur = { enabled = false },
    shadow = { enabled = false },
  },
  animations = { enabled = true },
  misc = { disable_hyprland_logo = true },
  cursor = {
    no_hardware_cursors = 1, -- 0: hw if possible, 1: disabled, 2: auto
    inactive_timeout = 0,
  },
  render = {
    direct_scanout = 0, -- 0: disabled, 1: enabled, 2: auto
  },
})

hl.curve("myBezier", { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.05 } } })

hl.animation({ leaf = "windows",     enabled = true, speed = 7,  bezier = "myBezier" })
hl.animation({ leaf = "windowsOut",  enabled = true, speed = 7,  bezier = "default", style = "popin 80%" })
hl.animation({ leaf = "border",      enabled = true, speed = 10, bezier = "default" })
hl.animation({ leaf = "borderangle", enabled = true, speed = 8,  bezier = "default" })
hl.animation({ leaf = "fade",        enabled = true, speed = 7,  bezier = "default" })
hl.animation({ leaf = "workspaces",  enabled = true, speed = 6,  bezier = "default" })


local pip_resize_enabled = false

hl.on("window.active", function(w)
  local is_pip = w ~= nil and (w.title == "Picture-in-Picture" or w.title == "Incrustation vidéo")
  if is_pip ~= pip_resize_enabled then
    pip_resize_enabled = is_pip
    hl.config({ general = { resize_on_border = is_pip } })
  end
end)