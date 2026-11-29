<div align="center">
  <img src="assets/cloudspy-banner.jpg" alt="CloudSpy Logo" width="240" />
  <h1>CloudSpy</h1>
  <p>Roblox Luau HTTP, Loadstring, Remote, and File Telemetry Inspector</p>
  <p>
    <a href="https://github.com/aztvn/CloudSpy/releases">Releases</a>
    &middot;
    <a href="https://aztvn.top">Website</a>
    &middot;
    <a href="https://discord.gg/Eys7XcQVQF">Discord</a>
  </p>
</div>

---

## Overview

CloudSpy is a Roblox Luau telemetry and runtime inspection utility built around a Cloudflare Logs-style dark interface. It intercepts HTTP requests, `loadstring` compile and execution flows, Remote diagnostics, and file operations while keeping inspection state isolated and configurable.

## Script Run

Execute the loader directly in a Roblox executor environment:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/aztvn/CloudSpy/refs/heads/main/main.lua"))()
```

Press `RightShift` to toggle window visibility.

## Features

### HTTP Telemetry
- Intercepts `game:HttpGet`, `game:HttpPost` (via `__namecall` with `setnamecallmethod` preservation and direct method hooks), global `HttpGet` / `HttpPost`, and `request`.
- Captures request URL, HTTP method, request headers/body, response status, response headers/body, elapsed time (`ms`), and request errors.
- Pairs duplicate `HttpGet` records emitted across global and `game` methods within a short sync window.
- Generates copyable Luau replay snippets in the `Spy Code` tab.

### Loadstring Tracking
- Intercepts `loadstring(source, chunkname)` compilation and execution (`fn(...)`).
- Preserves raw source code in the `File / Data` tab without injecting comment headers.
- Records call count, execution duration, formatted arguments, return values, and compile/runtime errors in `Metadata`, `Status`, `Extra`, and `Spy Code`.
- Synchronizes `getfenv` / `setfenv` environments on wrapped chunks and preserves nested HTTP/loadstring capture.

### Hook & Introspection Handling
- `debug.info` and `debug.getinfo` / `getinfo`: caches pre-hook metadata snapshots (`slnfa` and `getinfo` tables) and calibrates runtime stack-frame offsets (`DebugInfoStackOffset`, `GetInfoStackOffset`), bypassing cached snapshots automatically if a target is externally re-hooked.
- `isfunctionhooked` / `isfunctionhook` & `hookfunction` / `hookfunc`: hides CloudSpy's own hooks unless a target was pre-hooked or externally hooked afterward.
- `restorefunction` / `restorefunc`: mirrors the executor's unhooked behavior for CloudSpy-only hooks, and performs real restoration followed by automatic re-hooking when an external or pre-existing hook is present.

### UI, Toggles & Utilities
- **Sidebar Controls**:
  - `Quick Filters`: `All Events`, `HTTP Requests`, `File Data`, `Remotes`, `Loadstring`.
  - `Log Toggles`: independent `ON` / `OFF` toggles for `HTTP Log`, `Remote Log`, `File Log`, and `Loadstring Log`.
  - `Utilities`: `Anti AFK` toggle (clears existing `Idled` connections via `getconnections` and handles idle events with `VirtualInputManager`) and `Save Config` button.
  - `Captured Files` and `Capture Hooks` status panels.
- **Live Telemetry Graph**: time-bucket line chart tracking `Remotes / Info`, `Files / Warn`, and `HTTP / Events`.
- **Inspectors & Search**: real-time category and text search filtering, expandable per-row detail drawer (`File / Data`, `Spy Code`, `Metadata`), and clipboard copy support.

## Configuration

Settings are automatically persisted to `AZTConfig/CloudSpy.json` when executor filesystem APIs (`readfile`, `writefile`, `isfolder`, `makefolder`) are available:

```json
{
  "LogEnabled": {
    "HTTP": true,
    "Remotes": true,
    "Files": true,
    "Loadstring": true
  },
  "AntiAfkEnabled": false,
  "SidebarOpen": true,
  "GraphOpen": true,
  "ActiveFilterCategory": "ALL"
}
```

## Repository Structure

| Path | Role |
| :--- | :--- |
| `main.lua` | Main entry point |
| `APX/UIX/main.lua` | CloudSpy UI runtime module |
| `APX/API/main.lua` | Spy hook and introspection module |
| `assets/` | Project logo and banner assets |

## Links

- Releases: https://github.com/aztvn/CloudSpy/releases
- Website: https://aztvn.top
- Discord: https://discord.gg/Eys7XcQVQF
