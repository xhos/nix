local nix = require("nix")

-- to safely pull stuff like nwg-displays
local function require_optional(name)
  local dir = os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")
  local path = dir .. "/hypr/" .. name .. ".lua"
  local f = io.open(path, "r")

  if not f then
    return
  end

  f:close()
  -- not require(): the lua state survives reloads, so require would cache
  dofile(path)
end

--------------------------------------------------------------------------
-- look and feel
--------------------------------------------------------------------------

hl.config({
  general    = {
    gaps_in     = 5,
    gaps_out    = 10,
    border_size = 1,
    layout      = nix.dwindle and "dwindle" or "scrolling",

    col         = {
      active_border   = "rgba(262626aa)",
      inactive_border = "rgba(111111aa)",
    },

    snap        = {
      enabled        = true,
      window_gap     = 10,
      monitor_gap    = 10,
      border_overlap = true,
    },
  },

  decoration = {
    rounding         = nix.rounding,
    rounding_power   = 3,
    inactive_opacity = 1,
    dim_special      = 0,

    shadow           = {
      enabled      = true,
      range        = 20,
      render_power = 4,
      color        = "rgba(000000b3)",
    },

    blur             = {
      size       = nix.blur.size,
      passes     = nix.blur.passes,
      special    = false,
      popups     = true,
      noise      = 0.0117,
      contrast   = 1,
      brightness = 0.4172,
      vibrancy   = 0.1696,
    },
  },

  animations = { enabled = true },

  dwindle    = { preserve_split = true },

  scrolling  = {
    column_width           = 0.49,
    explicit_column_widths = "0.333, 0.49, 0.667, 1.0",
  },

  misc       = {
    vrr                      = 2, -- fullscreen only
    enable_swallow           = true, -- hide windows that spawn other windows
    swallow_regex            = nix.terminal.class,
    disable_hyprland_logo    = true,
    disable_splash_rendering = true,
    focus_on_activate        = true,
    force_default_wallpaper  = 0,
    key_press_enables_dpms   = true,
    mouse_move_enables_dpms  = true,
  },

  -- 300 (the default) throttles the wheel tape binds to ~3/sec
  binds      = { scroll_event_delay = nix.dwindle and 300 or 150 },

  ecosystem  = { no_update_news = true },
  cursor     = { no_hardware_cursors = true },
  -- fullscreen colour-managed clients (spotify/CEF) flipped the monitor into HDR, blanking it
  render     = { cm_auto_hdr = 0 },
  xwayland   = { force_zero_scaling = true },
})

--------------------------------------------------------------------------
-- animations
--------------------------------------------------------------------------

hl.curve("quart", { type = "bezier", points = { { 0.25, 1 }, { 0.5, 1 } } })

hl.animation({ leaf = "windows", enabled = true, speed = 2, bezier = "quart", style = "slide" })
hl.animation({ leaf = "border", enabled = true, speed = 2, bezier = "quart" })
hl.animation({ leaf = "borderangle", enabled = true, speed = 2, bezier = "quart" })
hl.animation({ leaf = "fade", enabled = true, speed = 2, bezier = "quart" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 2, bezier = "quart", style = "slidevert" })

--------------------------------------------------------------------------
-- input
--------------------------------------------------------------------------

hl.config({
  input = {
    kb_layout     = "us, ru",
    kb_options    = "caps:escape,grp:alt_shift_toggle",

    accel_profile = "adaptive",
    follow_mouse  = 1,

    touchpad      = {
      disable_while_typing = true,
      natural_scroll       = true,
      scroll_factor        = 0.5,
    },
  },

  gestures = { workspace_swipe_invert = true },
})

hl.gesture({ fingers = 3, direction = "vertical", action = "workspace" })

if not nix.dwindle then
  hl.gesture({ fingers = 3, direction = "horizontal", action = "scroll_move" })
end

hl.device({ name = "znt0001:00-14e5:650e-touchpad", sensitivity = 0.2 })
hl.device({ name = "razer-razer-mamba-elite-1", sensitivity = -0.3, accel_profile = "flat" })
hl.device({ name = "logitech-g305-1", sensitivity = -0.7, accel_profile = "flat" })
hl.device({ name = "dualsense-wireless-controller-touchpad", enabled = false })

--------------------------------------------------------------------------
-- the rest
--------------------------------------------------------------------------

hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })

require_optional("monitors")
require_optional("workspaces")

require("rules")
require("binds")

if nix.has_host_config then
  require("host")
end

--------------------------------------------------------------------------
-- autostart
--------------------------------------------------------------------------

hl.on("hyprland.start", function()
  for _, cmd in ipairs(nix.exec_once) do
    hl.exec_cmd(cmd)
  end
end)
