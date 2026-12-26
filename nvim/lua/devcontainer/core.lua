-- Shared by the Dev Containers layer (and configs/remote-nvim.lua): the
-- remote-nvim handle, notifications, the DevPod binary, the container engine
-- and the dependency check that runs before anything needs them.
local M = {}

local proc = require "utils.proc"

-- configs/devcontainer.lua, with any setup() overrides
M.config = vim.deepcopy(require "configs.devcontainer")

function M.configure(opts)
  M.config = vim.tbl_deep_extend("force", vim.deepcopy(require "configs.devcontainer"), opts or {})
end

M.notify = require "utils.notify" "Dev Container"

-- nil on the remote side, where the plugin is off
function M.rn()
  local ok, rn = pcall(require, "remote-nvim")
  return ok and rn or nil
end

local PRIVATE = vim.fn.stdpath "data" .. "/devpod/bin/devpod"

-- Where DevPod should be: the isolated CLI under data/, then PATH, then
-- DevPod.app's bundled CLI on macOS
function M.devpod_path()
  if vim.fn.executable(PRIVATE) == 1 then
    return PRIVATE
  end
  return require("remote").bin("devpod", "/Applications/DevPod.app/Contents/MacOS/devpod-cli")
end

-- The DevPod binary to run now, or nil. Looked up again when the configured
-- one is missing, so a CLI installed after startup is picked up.
function M.devpod()
  local rn = M.rn()
  local bin = rn and rn.config.devpod.binary
  if bin and vim.fn.executable(bin) == 1 then
    return bin
  end
  bin = M.devpod_path()
  if vim.fn.executable(bin) ~= 1 then
    return nil
  end
  if rn then
    rn.config.devpod.binary = bin
  end
  return bin
end

-- The binary a session was started with, for commands about that session
function M.devpod_for(session)
  return session and session.binary or M.devpod() or "devpod"
end

-- { bin, ..., "--log-output=raw" } for `devpod <verb> <id>`-style calls
function M.devpod_cmd(session, ...)
  local cmd = { M.devpod_for(session), ... }
  cmd[#cmd + 1] = "--log-output=raw"
  return cmd
end

local ENGINES = { "docker", "podman" }

-- `cb(installed, running)`: the installed engines' names and the binary of the
-- first that answers. Asked off the main loop, so a slow or stopped daemon
-- never freezes the editor; a running engine is remembered for PROBE_TTL_MS.
local PROBE_TTL_MS = 30000
local probe = {}

local function engines(cb)
  if probe.running and vim.uv.now() - probe.at < PROBE_TTL_MS then
    return cb(probe.installed, probe.running)
  end
  local installed, bins = {}, {}
  for _, name in ipairs(ENGINES) do
    local bin = vim.fn.exepath(name)
    if bin ~= "" then
      installed[#installed + 1] = name
      bins[#bins + 1] = bin
    end
  end
  local function try(i)
    if not bins[i] then
      probe = {}
      return cb(installed, nil)
    end
    proc.run({ bins[i], "info", "--format", "{{.ServerVersion}}" }, { timeout = 5000 }, function(out)
      if out.code ~= 0 then
        return try(i + 1)
      end
      probe = { installed = installed, running = bins[i], at = vim.uv.now() }
      cb(installed, bins[i])
    end)
  end
  try(1)
end

-- "pacman" | "dnf" | "apt" | "brew"
local function package_manager()
  if vim.fn.has "mac" == 1 then
    return "brew"
  end
  local ok, lines = pcall(vim.fn.readfile, "/etc/os-release")
  local text = "\n" .. (ok and table.concat(lines, "\n") or "")
  -- ID plus ID_LIKE, so derivatives (EndeavourOS, Rocky, ...) match their base
  local ids = (text:match '\nID="?([^"\n]*)' or "") .. " " .. (text:match '\nID_LIKE="?([^"\n]*)' or "")
  if ids:find("arch", 1, true) or ids:find("manjaro", 1, true) then
    return "pacman"
  elseif ids:find("fedora", 1, true) or ids:find("rhel", 1, true) then
    return "dnf"
  end
  return "apt"
end

local INSTALL = {
  pacman = { docker = "sudo pacman -S --needed docker", podman = "sudo pacman -S --needed podman" },
  dnf = { docker = "sudo dnf install docker", podman = "sudo dnf install podman" },
  apt = { docker = "sudo apt install docker.io", podman = "sudo apt install podman" },
  brew = { docker = "brew install --cask docker", podman = "brew install podman" },
}

local START = {
  docker = vim.fn.has "mac" == 1 and "open -a Docker" or "sudo systemctl enable --now docker",
  podman = vim.fn.has "mac" == 1 and "podman machine init; podman machine start"
    or "systemctl --user enable --now podman.socket",
}

local DEVPOD_VERSION = "v0.6.15"
local DEVPOD_SHA256 = {
  ["linux-amd64"] = "cc50bce09229d5a6d448ac1d4494327f4b8f7a20321e5fcee3bfec1aef0d20c5",
  ["linux-arm64"] = "9226161e0c9f5a45d0f8d1778f940498e787b650f0e0fcf3c29f1f67e7a3f272",
  ["darwin-amd64"] = "1205fc8626d9daa011479ded3ce7271359714f0d011acfcf739adf90901a6ee8",
  ["darwin-arm64"] = "0c50934f4199732ff37e89708bc5c028ecda75d854a151cb2644e4ba39f4d7f7",
}

local function devpod_platform()
  local machine = vim.uv.os_uname().machine or ""
  local os_name = vim.fn.has "mac" == 1 and "darwin" or "linux"
  local arch = (machine == "aarch64" or machine == "arm64") and "arm64" or "amd64"
  return os_name, arch, os_name .. "-" .. arch
end

local function devpod_install()
  local os_name, _, platform = devpod_platform()
  local asset = "devpod-" .. platform
  local sha = DEVPOD_SHA256[platform]
  local bin = vim.fn.shellescape(PRIVATE)
  local check_cmd = os_name == "darwin" and "shasum -a 256 -c -" or "sha256sum -c -"
  return {
    "mkdir -p " .. vim.fn.shellescape(vim.fs.dirname(PRIVATE)),
    ("curl -fL https://github.com/loft-sh/devpod/releases/download/%s/%s -o %s"):format(DEVPOD_VERSION, asset, bin),
    ("printf '%%s  %%s\\n' '%s' %s | %s && chmod +x %s"):format(sha, bin, check_cmd, bin),
  }
end

-- `cb(what)`: what's missing for a DevPod action,
-- { devpod = true, engine = true, daemon = "docker" }. On success the running
-- engine becomes remote-nvim's docker_binary.
function M.missing(needs_engine, cb)
  local what = {}
  if not M.devpod() then
    what.devpod = true
  end
  if not needs_engine then
    return cb(what)
  end
  engines(function(installed, running)
    if running then
      local rn = M.rn()
      if rn then
        rn.config.devpod.docker_binary = running
      end
    elseif #installed == 0 then
      what.engine = true
    else
      what.daemon = installed[1]
    end
    cb(what)
  end)
end

function M.install_text(what)
  local lines = {}
  local function section(title, cmds)
    vim.list_extend(lines, { title })
    vim.list_extend(lines, cmds)
    lines[#lines + 1] = ""
  end
  if what.devpod then
    section("DevPod CLI", devpod_install())
  end
  if what.engine then
    local pm = INSTALL[package_manager()]
    section("Docker (or Podman: " .. pm.podman .. ")", { pm.docker, START.docker })
  elseif what.daemon then
    section(("%s isn't running (or isn't accessible)"):format(what.daemon), { START[what.daemon] })
  end
  return table.concat(lines, "\n")
end

local function show_missing(what)
  local text = M.install_text(what)
  vim.notify(text, vim.log.levels.WARN, { title = "Remote: missing dependencies" })
end

--- Check GitHub for a newer DevPod release and print the upgrade command and
--- published SHA-256 digest (if available) for manual review.
function M.upgrade_devpod()
  local os_name, _, platform = devpod_platform()
  local asset_name = "devpod-" .. platform
  M.notify("Checking GitHub for the latest DevPod release…")
  proc.run(
    { "curl", "-fsSL", "--max-time", "15", "https://api.github.com/repos/loft-sh/devpod/releases/latest" },
    function(out)
      if out.code ~= 0 then
        return M.notify("Couldn't check DevPod releases: " .. proc.error_text(out), vim.log.levels.ERROR)
      end
      local ok, release = pcall(vim.json.decode, out.stdout or "")
      if not ok or type(release) ~= "table" or not release.tag_name then
        return M.notify("Unexpected GitHub release response for DevPod", vim.log.levels.ERROR)
      end
      local latest = release.tag_name
      if latest == DEVPOD_VERSION then
        return M.notify(("DevPod pin is up to date (%s)."):format(DEVPOD_VERSION))
      end
      local digest
      for _, asset in ipairs(release.assets or {}) do
        if asset.name == asset_name and type(asset.digest) == "string" then
          digest = asset.digest:match "^sha256:(%x+)$"
          break
        end
      end
      local bin = vim.fn.shellescape(PRIVATE)
      local check_cmd = os_name == "darwin" and "shasum -a 256 -c -" or "sha256sum -c -"
      local lines = {
        ("DevPod update available: pinned %s -> latest %s"):format(DEVPOD_VERSION, latest),
        "",
        ("curl -fL https://github.com/loft-sh/devpod/releases/download/%s/%s -o %s"):format(latest, asset_name, bin),
      }
      if digest then
        lines[#lines + 1] = ("printf '%%s  %%s\\n' '%s' %s | %s && chmod +x %s"):format(digest, bin, check_cmd, bin)
        lines[#lines + 1] = ""
        lines[#lines + 1] = ('core.lua pin: DEVPOD_VERSION = "%s", ["%s"] = "%s"'):format(latest, platform, digest)
      else
        lines[#lines + 1] = "(No SHA-256 digest published on GitHub for this release; verify checksum before chmod +x.)"
      end
      vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO, { title = "DevPod Upgrade" })
    end
  )
end

-- DevPod's docker provider runs whichever engine answered (DOCKER_PATH), so
-- Podman works too. Done once per engine per Neovim; remote-nvim then finds
-- the provider and doesn't add its own.
local provider_ready = {}

local run = proc.run
M.run = run
M.error_text = proc.error_text

function M.ensure_provider(cb)
  local rn = M.rn()
  local engine = rn and rn.config.devpod.docker_binary
  if not engine or provider_ready[engine] then
    return cb(true)
  end
  local bin = M.devpod()
  run({ bin, "provider", "list", "--output", "json" }, function(list)
    local ok, providers = pcall(vim.json.decode, list.stdout or "")
    local verb = ok and type(providers) == "table" and providers.docker and { "provider", "set-options" }
      or { "provider", "add" }
    run(vim.list_extend({ bin }, vim.list_extend(verb, { "docker", "-o", "DOCKER_PATH=" .. engine })), function(out)
      if out.code ~= 0 then
        M.notify("Couldn't set up DevPod's docker provider: " .. M.error_text(out), vim.log.levels.ERROR)
        return cb(false)
      end
      provider_ready[engine] = true
      cb(true)
    end)
  end)
end

-- Wraps `action` so it only runs once DevPod (and, when `needs_engine`, a
-- running Docker/Podman with DevPod's provider set up) are there; otherwise
-- shows copyable install/start commands.
function M.guard(needs_engine, action)
  return function(...)
    local args = { n = select("#", ...), ... }
    M.missing(needs_engine, function(what)
      if next(what) then
        return show_missing(what)
      end
      if not needs_engine then
        return action(unpack(args, 1, args.n))
      end
      M.ensure_provider(function(ok)
        if ok then
          action(unpack(args, 1, args.n))
        end
      end)
    end)
  end
end

return M
