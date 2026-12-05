local wezterm = require("wezterm")

local is_windows =
	(wezterm.target_triple and wezterm.target_triple:match("windows"))
	or package.config:sub(1, 1) == "\\"

local home
local run_shell

if is_windows then
	local _, wsl_home = wezterm.run_child_process({
		"wsl.exe",
		"-d",
		"Ubuntu",
		"--",
		"sh",
		"-lc",
		'printf "%s" "$HOME"',
	})
	home = wsl_home:gsub("%s+$", "")
	run_shell = function(command)
		return wezterm.run_child_process({
			"wsl.exe",
			"-d",
			"Ubuntu",
			"--",
			"sh",
			"-lc",
			command,
		})
	end
else
	home = os.getenv("HOME")
	run_shell = function(command)
		return wezterm.run_child_process({ "sh", "-lc", command })
	end
end

local tmux = home .. "/.nix-profile/bin/tmux"

local run_tmux = function(...)
	local arguments = { tmux, ... }
	if is_windows then
		local command = tmux
		for _, argument in ipairs({ ... }) do
			command = command .. " " .. argument
		end
		return run_shell(command)
	end
	return wezterm.run_child_process(arguments)
end

local read_file = function(path)
	if is_windows then
		local success, content = run_shell('cat "' .. path .. '"')
		if success then
			return content
		end
		return nil
	end

	local file = io.open(path, "r")
	if file then
		local content = file:read("*a")
		file:close()
		return content
	end
	return nil
end

local config = wezterm.config_builder()

config.use_ime = false
config.enable_scroll_bar = false
config.hide_tab_bar_if_only_one_tab = true
config.initial_cols = 180
config.initial_rows = 45
-- config.clean_exit_codes = { 140,141,142,143,144 }
-- config.exit_behavior_messaging = "Verbose"
-- config.exit_behavior = 'CloseOnCleanExit'

if is_windows then
	config.font = wezterm.font_with_fallback({
		"CaskaydiaMono Nerd Font Mono",
	})
	config.font_size = 12
	config.window_decorations = "NONE"
	config.window_background_opacity = 1
	config.window_padding = { left = 0, right = 0, top = 0, bottom = 0 }
else
	config.font = wezterm.font("ComicShannsMono Nerd Font")
	config.font_size = 16
	config.window_decorations = "RESIZE"
	config.window_background_opacity = 0.99
	config.window_padding = { left = 10, right = 10, top = 5, bottom = 0 }
end

config.macos_window_background_blur = 0
config.send_composed_key_when_left_alt_is_pressed = false
config.send_composed_key_when_right_alt_is_pressed = false

-- Read bg color from tmux colorscheme cache so the terminal background
-- is correct even before nvim starts.
local nvim_colors = read_file(home .. "/.config/tmux/styles/nvim-colors.conf")
if nvim_colors then
	local background = nvim_colors:match("@nvim_color_normal_lighter_bg '(#%x+)'")
	if background then
		config.colors = config.colors or {}
		config.colors.background = background
	end
end

config.mouse_bindings = {
	{
		-- Single-click opens hyperlinks (when cursor is a hand)
		event = { Up = { streak = 1, button = "Left" } },
		mods = "NONE",
		action = wezterm.action.OpenLinkAtMouseCursor,
	},
	{
		-- Pass middle-click through to apps (e.g. nvim bufferline close-tab)
		event = { Up = { streak = 1, button = "Middle" } },
		mods = "NONE",
		action = wezterm.action.DisableDefaultAssignment,
	},
}


config.keys = {
	{
		-- Toggle transparency
		key = "u",
		mods = is_windows and "CTRL|SHIFT" or "SUPER",
		action = wezterm.action.EmitEvent("toggle-transparency"),
	},
	-- Cmd+W / Cmd+Shift+T / Cmd+S → F1/F2/F3 so they don't shadow Ctrl-W, Alt-T, or get swallowed
	{ key = "w", mods = "SUPER", action = wezterm.action.SendKey({ key = "F1" }) },
	{ key = "t", mods = "SUPER|SHIFT", action = wezterm.action.SendKey({ key = "F2" }) },
	{ key = "s", mods = "SUPER", action = wezterm.action.SendKey({ key = "F3" }) },
	{ key = "f", mods = "SUPER|SHIFT", action = wezterm.action.SendKey({ key = "F4" }) },
	-- Disable WezTerm's default Alt+Arrow bindings so they pass through to tmux/nvim
	{ key = "LeftArrow", mods = "ALT", action = wezterm.action.SendKey({ key = "LeftArrow", mods = "ALT" }) },
	{ key = "RightArrow", mods = "ALT", action = wezterm.action.SendKey({ key = "RightArrow", mods = "ALT" }) },
	{ key = "UpArrow", mods = "ALT", action = wezterm.action.SendKey({ key = "UpArrow", mods = "ALT" }) },
	{ key = "DownArrow", mods = "ALT", action = wezterm.action.SendKey({ key = "DownArrow", mods = "ALT" }) },
	-- Send CSI-u encoded Shift+Enter so tmux/pi can distinguish it from plain Enter
	{ key = "Enter", mods = "SHIFT", action = wezterm.action.SendString("\x1b[13;2u") },
}

if is_windows then
	table.insert(config.keys, {
		-- Toggle the Windows title bar
		key = "w",
		mods = "ALT|SHIFT",
		action = wezterm.action.EmitEvent("toggle-window-decorations"),
	})
end

-- Don't include trailing ), . ` or } in URLs, e.g. "(https://example.com)" should
-- only link "https://example.com", and "Visit https://example.com." should
-- only link "https://example.com". URLs that contain paired () still work,
-- e.g. "https://example.com/page_(section)" links the full URL.
--
-- Characters (besides whitespace/parens) to always exclude from URLs.
-- Dot is already stripped from the trailing end. To exclude more trailing
-- characters, just append them here, e.g. [=[`}]']=]
local url_excl = [=[`}"']=]
local url_regex = ([=[\b\w+://(?:[^\s()EXCL]*\([^\s()EXCL]*\))*[^\s().EXCL]*(?:\.[^\s().EXCL]+)*]=]):gsub(
	"EXCL",
	url_excl
)

config.hyperlink_rules = {
	{ regex = url_regex, format = "$0" },
	{ regex = [=[\b\w+@[\w-]+(\.[\w-]+)+\b]=], format = "mailto:$0" },
}

config.set_environment_variables = { BOOTSTRAP = "1" }

if is_windows then
	config.default_prog = {
		"wsl.exe",
		"-d",
		"Ubuntu",
		"--",
		"sh",
		"-c",
		'BOOTSTRAP=1 exec "$HOME/.config/wezterm/bootstrap.sh"',
	}
else
	config.default_prog = { wezterm.config_dir .. "/bootstrap.sh" }
end

wezterm.on("toggle-transparency", function(window)
	local overrides = window:get_config_overrides() or {}
	local _, current = run_tmux("show", "-gv", "@transparent")
	local is_on = current:gsub("%s+$", "") == "on"

	if is_on then
		overrides.window_background_opacity = is_windows and 1 or 0.99
		overrides.macos_window_background_blur = 0
		run_tmux("set", "-g", "@transparent", "off")
	else
		overrides.window_background_opacity = 0.4
		overrides.macos_window_background_blur = is_windows and 0 or 10
		run_tmux("set", "-g", "@transparent", "on")
	end

	run_tmux("source", home .. "/.config/tmux/styles/main.conf")
	window:set_config_overrides(overrides)
end)

if is_windows then
	wezterm.on("toggle-window-decorations", function(window)
		local overrides = window:get_config_overrides() or {}
		local decorations = overrides.window_decorations or config.window_decorations or "NONE"
		local with_title = decorations:match("TITLE")
		overrides.window_decorations = with_title and "NONE" or "TITLE | RESIZE"
		window:set_config_overrides(overrides)
	end)
end

return config
