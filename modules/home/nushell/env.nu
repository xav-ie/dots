# Nushell Environment Config File

# Absolute: ssh execs ProxyCommand via `$SHELL -c` with no PATH lookup.
$env.SHELL = $nu.current-exe

# Multiplexer servers (herdr, tmux) hand panes the env of whoever started them:
# one launched over ssh has no WAYLAND_DISPLAY, one that outlived a compositor
# restart points at a dead socket. Either way wl-copy/wl-paste (and image paste
# in Claude) break, so repoint at the live socket.
if ($env.XDG_RUNTIME_DIR? | is-not-empty) {
  let current = $env.WAYLAND_DISPLAY? | default ""
  if $current == "" or not ($env.XDG_RUNTIME_DIR | path join $current | path exists) {
    let live = glob $"($env.XDG_RUNTIME_DIR)/wayland-*" | where $it !~ '\.lock$' | first 1
    if ($live | is-not-empty) { $env.WAYLAND_DISPLAY = $live.0 | path basename }
  }
}

def get_time []: nothing -> string {
  date now | format date '%m/%d %H:%M'
}

def make_prompt_indicator [symbol: string]: nothing -> string {
  let color = if $env.LAST_EXIT_CODE == 0 { (ansi gb) } else { (ansi rb) }
  $"(ansi reset)($color)($symbol)(ansi reset) "
}

$env.PROMPT_COMMAND_RIGHT = ""

# ↓ implied from ↑
# $env.TRANSIENT_PROMPT_COMMAND_RIGHT = ""

$env.PROMPT_INDICATOR = ""

# ↓ implied from ↑
# $env.TRANSIENT_PROMPT_INDICATOR = ""

# prompt-render comes from nu_plugin_prompt — in-process, no subprocess
$env.PROMPT_COMMAND = {|| prompt-render }
# timestamps the prompt line after running
$env.TRANSIENT_PROMPT_COMMAND = {||
  prompt-render | str replace "\n" $" (ansi wi)(get_time)(ansi reset)\n"
}

$env.PROMPT_INDICATOR_VI_INSERT = {|| make_prompt_indicator "" }
# maintain the same prompt
$env.TRANSIENT_PROMPT_INDICATOR_VI_NORMAL = null

$env.PROMPT_INDICATOR_VI_NORMAL = {|| make_prompt_indicator "" }
# maintain the same prompt
$env.TRANSIENT_PROMPT_INDICATOR_VI_INSERT = null

$env.PROMPT_MULTILINE_INDICATOR = "⟶ "
# simplify the prompts after running and remove indicators
$env.TRANSIENT_PROMPT_MULTILINE_INDICATOR = ""

# Specifies how environment variables are:
# - converted from a string to a value on Nushell startup (from_string)
# - converted from a value back to a string when running external commands
#   (to_string)
# Note: The conversions happen *after* config.nu is loaded
def from_string_simple [s] {
  $s | split row (char esep) | path expand --no-symlink
}
def to_string_simple [v] {
  $v | path expand --no-symlink | str join (char esep)
}
let SIMPLE_ENV_CONVERTER = {
  from_string: {|s| from_string_simple $s }
  to_string: {|v| to_string_simple $v }
}

# Path expansion breaks some envs
def from_string_simpler [s] {
  $s | split row (char esep)
}
def to_string_simpler [v] {
  $v | str join (char esep)
}
let SIMPLER_ENV_CONVERTER = {
  from_string: {|s| from_string_simpler $s }
  to_string: {|v| to_string_simpler $v }
}

# add simple env conversions here
let simple_envs = [
  "XDG_CONFIG_DIRS"
  "XDG_DATA_DIRS"
  "PATH"
  "Path"
  "TERMINFO_DIRS"
]

let simpler_envs = ["NIX_PATH"]

let simple_env_conversions = $simple_envs
| each {|it| {($it): $SIMPLE_ENV_CONVERTER} }
| into record

let simpler_env_conversions = $simpler_envs
| each {|it| {($it): $SIMPLER_ENV_CONVERTER} }
| into record

$env.ENV_CONVERSIONS = $simple_env_conversions
| merge $simpler_env_conversions
| merge {
                           # add complicated env conversions here
                       }

# Directories to search for scripts when calling source or use
# The default for this is $nu.default-config-dir/scripts
$env.NU_LIB_DIRS = [
  # add <nushell-config-dir>/scripts
  ($nu.default-config-dir | path join 'scripts')
  # default home for nushell completions
  ($nu.data-dir | path join 'completions')
]

# Directories to search for plugin binaries when calling register
# The default for this is $nu.default-config-dir/plugins
$env.NU_PLUGIN_DIRS = [
  ($nu.current-exe | path dirname)
  # add <nushell-config-dir>/plugins
  ($nu.default-config-dir | path join 'plugins')
]

# Custom dotenv (KEY=value) deserializer. Named `from env` so nushell also
# auto-dispatches it for `open *.env`, not just the explicit loader below.
# The regex drops comments, blanks, and an optional `export ` in one pass.
def "from env" []: string -> record {
  lines
  | parse --regex '^\s*(?:export\s+)?(?<key>[A-Za-z_]\w*)=(?<value>.*)$'
  | update value {
      str trim                       # whitespace around the value
      | str trim --char '"'          # unwrap "double" quotes
      | str trim --char "'"          # unwrap 'single' quotes
      | str replace --all '\n' (char newline)
      | str replace --all '\r' (char cr)
      | str replace --all '\t' (char tab)
    }
  | transpose --header-row --as-record
}

# Secrets decrypted by sops-nix at activation (see lib/common/sops.nix).
# Use --raw + `from env` since the rendered file has no .env extension.
try {
  open --raw /run/secrets/shell-env | from env | load-env
}
# Root-only on Linux (ai-broker holds it), so this fails quietly there.
try {
  open --raw /run/secrets/ai-broker-env | from env | load-env
}
