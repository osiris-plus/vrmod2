---
name: vrmod-development
description: Develop and live-test VRMod2 lifecycle, legacy OpenVR backend, stereo rendering, bindings and scoped reloads in a running Garry's Mod listen server.
---

# VRMod2 Development

## Applies To

VRMod2 scaffold, local session, native contract, tracking validity, stereo render scope, SteamVR bindings, live loading and restart validation. For NxRP VGUI design use `ui-ux`; for custom shaders use `gmod-shaders` separately.

Read `VRMOD_ARCHITECTURE.md`, `VRMOD_REPOSITORY_ANALYSIS.md` and the current implementation. Architecture phases are not claims of completed features.

## Milestone Commits

The user requires a Git commit for every completed milestone in this project. This is standing authorization to commit the relevant completed work, not to push, amend, rewrite history or include unrelated changes. Later user restrictions take precedence.

- Define a milestone as a coherent, verified increment with recorded limitations, not every edit or tool call.
- Before declaring it complete, run relevant checks, inspect `git status`, `git diff` and `git log --oneline -10`, and review the staged diff for secrets and unintended files.
- Stage explicit intended paths only. Keep unrelated user files/settings out of the commit.
- Use a concise descriptive message; report the resulting commit hash and any remaining uncommitted work.
- Do not manufacture historical intermediate commits from unverified or broken snapshots. Commit the first verified baseline when no earlier commits exist.
- Follow-up fixes after a milestone commit receive new commits; do not amend the milestone unless explicitly requested.

## Prerequisites

- Call GTerm game status first; trust reachable realms. Stop on disconnection rather than retrying blindly.
- A native module is only needed on the client. Do not require it on server or ordinary addon include.
- SteamVR/HMD must be available before native initialization.
- Run in a controlled listen-server environment, not a public production server.
- Preserve existing source/settings and check runtime status before starting/stopping.

## Current Boundaries

Version 0.3 adds visual-only multiplayer presence on top of standard-command smooth locomotion. There is still no gameplay VR membership, avatar IK, pickup, damage or VR weapon actions. `vrmod.IsPlayerInVR` deliberately returns false for the existing NxRP gameplay consumer; `vrmod.IsActive()` reports the local session. See `VRMOD_ARCHITECTURE.md` section 26 for the wire and visibility contract. `vrmod2_share_poses 0` opts out of publishing without disabling local VR or observing other players.

Public commands: `vrmod2_probe`, `vrmod2_start`, `vrmod2_stop`, `vrmod2_recenter`, `vrmod2_status`. F8 and the controller exit action stop preview. A repeated start must be rejected; repeated stop must be safe.

## Smooth Locomotion

- Left stick moves relative to HMD yaw; right stick X turns continuously. Right A jumps on Touch/Index/Cosmos, right trackpad click on Vive/WMR.
- Use ordinary CUserCmd movement/buttons. Do not teleport the player, inject velocity, grant sprint/noclip or bypass gamemode permissions.
- Full walk input uses min(GetWalkSpeed,GetMaxSpeed). Radial deadzone caps diagonal speed. `vrmod2_deadzone` defaults .15; `vrmod2_turn_rate` defaults 90 degrees/sec.
- Turn origin around the actual HMD world pivot. A room-scale offset must not make the head orbit. Rebase cached world poses without advancing sample time/sequence, or turning can resurrect stale tracking.
- Apply turning once per nonzero command using simulation tick interval, not both render and CreateMove cadences. Held jump remains an ordinary IN_JUMP level.
- Gate input at sample and command time: window focus, closed GameUI/cursor, fresh HMD, alive/unfrozen player, no vehicle, MOVETYPE_WALK. Missing left/right controller tracking separately removes walk/turn+jump.
- A focused GMod window is required for movement; editor focus may leave HMD display active but intentionally suppress input.
- Stop removes the owned locomotion hook, clears all axes/button state and resets command deduplication. No controller inputs dispatch firing/use yet.

NxRP's shared `fixes/sh_nosidesprint.lua` SetupMove observer (`SprintLimiter`) historically replaced every nonzero forward/side axis with a fixed directional speed. Live repro converted (12.5,37.5) into (247.49,101.82), despite fractional VR input reaching CUserCmd. The gamemode now caps each incoming magnitude without increasing it; original directional/diagonal limits and the legacy VR membership guard remain. Do not solve this by faking IsPlayerInVR, deleting movement buttons, or bypassing only client prediction. Per-axis caps can still clip high-amplitude direction ratios; this is not an isotropic movement-policy redesign.

The fix lives in the separate DarkRP repository, not the VR addon. Run `lua52 tests/sprint_limiter_test.lua` from that repository root (156 mocked client/server checks), and `lua52 tests/unit/locomotion_integration_test.lua` here for fractional stick circles through the real VR runtime. The live shared observer was recompiled from disk in each realm and retained (12.5,37.5) using mocked MoveData; VR stayed active without a fresh shared texture. This confirms observer behavior, not physical-controller sampling or engine movement prediction.

Bindings v2 migrates existing v1 files into a separate directory. Old files stay untouched; other mappings/parameters survive; the explicitly requested A/click jump replaces just that component. Existing valid v2 files stay untouched. Test duplicate jump sources, malformed legacy data, partial writes and repeated migration. Do not delete user DATA bindings as a debugging shortcut.

## Native Artifact Verification

### MetaStruct experimental (Windows x64, December 28, 2026)

The installed module and OpenVR dependency matched the `windows-modules` artifact from [Actions run 52208594078](https://github.com/Metastruct/vrmod-addon/actions/runs/52208594078). See [the repository analysis](../../../VRMOD_REPOSITORY_ANALYSIS.md#metastruct-experimental-branches) for both local checkouts, pinned revisions, and SHA-256 values. For a new build, compare the downloaded ZIP to the run's artifact digest, then compare each installed DLL to the corresponding archive entry. The checkout's `release/` binaries are not the experimental build.

This was a disk and source check, not an in-game probe. On the first live check, expect `vrmod2_probe` to report base version 20, not 103. The optional `GetSemiVersion()` and `GetModuleInfo()` describe the extension API. Do not identify a particular build from either version number alone. Verify tracking, actions, and both eye passes separately. On Windows, `SetThreadedFrames` returns false, and the bounded GPU query loop does not bound `WaitGetPoses`. Keep the existing multicore precaution and fresh texture budget.

### Historical baseline

The previous Windows x64 module reported 21 in-game and matched the bundled reference artifact:

```text
SHA256 38795D7CA9A25ECD34BBBB557ACDBB3CA947B241DBFA6E554CA6B54C8EFA4155
166912 bytes
```

The provided reference C++ source returns 23. Artifact identity does not establish that the DLL was built from this source. Optional Pescorr v103 wrappers do not implement missing native exports.

Verified v21 bounds order, also matching the inspected v23 and MetaStruct experimental sources:

```text
left.uMin, left.vMin, left.uMax, left.vMax,
right.uMin, right.vMin, right.uMax, right.vMax
```

Do not infer support for an unknown module from a larger version number. Check actual exports and a known contract. Probe may load the DLL and call version/HMD-presence functions but must not sample poses/display before Init.

## Live Loading

New addon folders/files are not necessarily visible in the running Lua search path. Check `gterm_check_game_file` before include. Disk presence under addons is not proof of mounting.

For a folder created after the game started, a temporary GMA can be built with the installed `bin/win64/gmad.exe`, excluding tests/config/docs via addon metadata. Verify the output parent directory first. In the inspected environment `game.MountGMA` failed for an absolute Temp path but succeeded for `data/vrmod2_stage_ab_02.gma`. This is an observed path behavior, not a universal filesystem guarantee.

Mounted updates may leave `include` executing a cached old chunk even while `file.Read(path, "LUA")` returns current source. This was reproduced for `sh_api.lua`. Do not repeatedly claim the fix is live based only on file.Read equality.

An explicit local-only development fixture loads current disk code without a global include detour:

```lua
local source = file.Read("addons/vrmod2/tests/engine/load_from_disk.lua", "MOD")
assert(source)
local chunk = CompileString(source, "vrmod2_dev_load", false)
assert(type(chunk) == "function", tostring(chunk))
chunk()
```

Run separately in each reachable realm when testing realm initialization. It is not a runtime downloader, autorun or production fallback. Do not ship a general filesystem execution feature.

## Legacy Texture Sharing

Private state in `debug.getregistry()` must use **rawget/rawset**. GMod replaces it with a facade in `lua/includes/util.lua`: indexed reads fall back to `FindMetaTable`, and string/table writes call `RegisterMetaTable`. A normal write of an owner token registers it as a metatable; setting its raw key to nil then leaves the fallback visible, falsely blocking the next native Init. Standalone mocks with ordinary tables do not reproduce this. Test with the registry's retained-metatable fallback semantics; do not bypass a real native owner or failed-Shutdown lock to fix a ghost lookup.

- Only a genuinely fresh allocation is allowed between ShareTextureBegin/Finish. A cached GetRenderTarget lookup does not consume the hook.
- No yields, callbacks or unrelated allocations inside this bracket.
- Do not loop RT names or reset the ledger on addon reload. Current implementation budgets four attempts per client Lua lifetime and gives each lifetime one namespace.
- Reserve an attempt before Begin, including failures. At exhaustion stop before native initialization and require process restart.
- If hook consumption is uncertain, mark restart-required. Source Shutdown does not prove hook disarming.
- Dropping Lua references does not release engine RTs. Read actual texture Width/Height; Source can round requested dimensions.
- Unlimited bounded-memory restarts require a native API/resource-lifecycle change.
- Lua pcall cannot interrupt a native hang. Native wait/busy-loop timeouts are not established by successful Lua tests.

## Tracking And Rendering

### Screenshot Bounds And Symmetric Overscan

A SteamVR screenshot crash was recorded at 2026-10-24 22:05:14 in `C:\Steam\logs\vrcompositor.txt`: screenshot texture bounds included `uMin=-0.138`, `vMax=1.107`; `CreateTexture2D` failed with `0x80070057`, reported `w=-2047,h=2048`, and compositor raised `c0000005` (UI error -203). The log establishes this failure sequence, not the compositor's internal arithmetic. Do not reproduce an already crashing capture blindly.

Never encode lens projection offsets by moving Submit UVs outside the actual texture. Each submitted rectangle stays inside its own atlas half, but need not occupy the whole half. Platform V inversion stays separate. Backend validates finite, nonempty `[0,1]` rectangles; renderer additionally rejects crops smaller than one actual pixel per axis. Do not clamp old shifted UVs: that changes optics.

For standard OpenVR matrix entries `a=P11,b=P22,c=P13,d=P23`, enclose the complete eye frustum in a conservative symmetric base. Define `sx=1+abs(c)`, `sy=1+abs(d)`, `tanX=sx/a`, `tanY=sy/b`, then `fov=2*atan(tanX)`, `aspect=tanX/tanY`. Render this **symmetric view without ViewData.offcenter**. Select the original asymmetric frustum using bounded UVs:

```lua
local left = .5 + (c - 1) / (2 * sx)
local right = .5 + (c + 1) / (2 * sx)
local lowY = .5 + (d - 1) / (2 * sy)
local highY = .5 + (d + 1) / (2 * sy)
-- atlasX is 0 for left eye, .5 for right. Windows/image UV coordinates:
local uv = { atlasX + left * .5, 1 - highY, atlasX + right * .5, 1 - lowY }
```

The vertical inversion is essential: tangent-space Y grows upward, image UV V downward. Linux submission flips these image V endpoints separately. Desktop mirror samples the same image UV crop without the backend-specific V flip. Keep using actual allocation sizes for viewports and sample-resolution diagnostics. The historical 0.2.2/0.2.3 cap of 2048 per eye sampled only 1648x1716 on the inspected Quest; it was addon policy, not a hardware limit. Version 0.2.4 replaces it with crop-compensated sizing and an explicit pixel budget, described below.

### Resolution And Antialiasing

`vrmod2_resolution` scales the final useful image relative to SteamVR's recommendation, not the larger symmetric envelope. Multiply recommended width/height by the largest per-eye `1+abs(P13/P23)` before budgeting, and round upward when unbounded so no eye loses a recommended pixel to truncation. Uniformly reduce dimensions for hardware limits and the per-atlas `vrmod2_max_megapixels` budget (default 32, range 4..128 million pixels). Check the actual allocation against these limits too. `resolutionLimited` reports when the request was reduced. All size changes require a new VR start.

Use `GetRenderTargetEx` with `RT_SIZE_LITERAL`, separate depth and the default GetRenderTarget flags/format (258, BGRA8888). In the inspected Windows engine a 640x400 probe remained exactly 640x400. The production atlas then allocated exactly 7596x3928, submitting 3056x3292 per eye at resolution 1, matching SteamVR. `render.MaxTextureWidth/Height` reported 16384; still respect queried hardware limits rather than assuming this elsewhere. The atlas contains about 29.84 million pixels, 113.82 MiB of color alone, 3.56 times the old color pixel count. Depth, retained previous attempts and compositor allocations are additional. The budget is per atlas, not a process-wide VRAM cap; never reset the four-attempt native ledger.

Setting `resolution > 1` supplies supersampled images to the runtime, subject to the same budget. Example for this inspected recommendation: resolution 1.25 needs about 47 million atlas pixels, so a 48-megapixel budget accommodates it. This is not native MSAA. Desktop `mat_antialias=8` was already set and is not evidence of 8x MSAA on custom RTs. The documented Lua RT interface exposes no sample count; the inspected legacy D3D9-to-D3D11 shared-texture path does not implement a separate MSAA surface/resolve stage. Do not force global AA/HDR or claim sharpening is AA.

Stock `Engine_Post` has an older spatial AA filter, but source-derived configuration still reads global color-correction state. It is not a verified AA-only replacement. No FXAA/SMAA implementation was found in the inspected stock Lua/shader inventory. A dedicated spatial shader or native multisample/resolve pipeline needs separate validation; none is enabled by 0.2.4.

At the full 7596x3928 production allocation, a temporary RenderView observer sampled 15 left-eye RGB points after the left pass and after the corresponding right pass: zero changed. It forwarded the original rendering unchanged, restored its wrapper with a watchdog, and did not allocate another shared target. This is a limited eye-overwrite test, not GPU timing, a whole-image comparison, or headset comfort verification.

`tests/engine/projection_probe.lua` verifies symmetric engine rendering plus the submitted UV crop: with `c=.2,d=.1` the effective center shifts from `(.5W,.5H)` to `(.4W,.55H)` without vertical inversion. It must run with stereo stopped and `gmod_mcore_test=0`; preserve and restore the user's value. This verifies optics, not SteamVR screenshot recovery or headset comfort. The fixture also retains an identity-offcenter comparison strictly as a diagnostic.

### Frustum And Portal Visibility

Do not restore the original narrow-base parameterization `fov=2*atan(1/a), aspect=b/a, window=c/2..1+c/2`. It produces the right pixel projection, but nonzero optical offsets extend beyond the nominal symmetric frustum. Visibility/culling paths using nominal FOV can reject required geometry. GMod's ViewData docs explicitly recommend increasing FOV rather than extending offcenter beyond the viewport; Valve's native VR path also widens its FOV for culling (`client_virtualreality.cpp`, `OverrideStereoView` / `CalcFovFromProjection`).

The bounded envelope plus UV crop preserves exact tangent limits `(c-1)/a .. (c+1)/a` and `(d-1)/b .. (d+1)/b`; headset optics do not change. Test final NDC after image cropping, vertical orientation, nominal-frustum containment and in-range per-eye UVs.

On 2026-11-06 UTC, a user reported different level geometry in each eye while turning. Live matrices had `P11=.90273827`, `P22=.83547884`, `P13=±.24251264`, `P23=-.19318742`, giving old offcenter roughly 12% beyond a viewport horizontally. Both reported eye origins were outside solid contents. The engine projection probe confirmed eye-relative offcenter also works with a nonzero right-eye atlas x; do not add atlas x to its pixel values as a speculative fix.

`tests/engine/visibility_probe.lua` accepts captured display/HMD/scale and renders old/envelope/old offscreen at yaw -30/0/+30 for each eye. A 32x32 sample grid compares significant RGB differences (sum >12); repeated old images were stable (0 differences), while old/envelope differed in 5–45 samples out of 1024 on the inspected Rockford pose. Optional PNG output showed differences behind windows with otherwise matched optical alignment. These measurements establish a visibility/rendering difference, not exhaustive proof of every BSP/PVS path or hardware comfort.

That fixture compares historical 0.2.0/0.2.1 offcenter paths, not the current production path. A subsequent door-specific repro proved that even a bounded offcenter window still rejects visible prop doors in this engine. `tests/engine/door_view_probe.lua` fixes the camera position/direction and compares offcenter versus symmetric views at -15/0/+15 degrees for both eyes. Doors 1153/1154 had zero callbacks when aimed directly with offcenter, but both drew in every symmetric case. Main and monitor view IDs gave the same controlled result. Do not infer a view-ID fix from uncontrolled head-turn comparisons.

`tests/engine/door_visibility_probe.lua` temporarily instruments the engine's own RenderOverride calls, preserving flags and existing overrides. It does not force-render culled doors. NoDraw=false, dormant=false, an on-screen center and a clear collision trace are necessary diagnostic clues, not proof of render-list inclusion. Separate tests aligning CalcView and disabling r_occlusion did not repair this repro; both were restored. Do not ship these as presumed cures.

`r_PortalTestEnts` is cheat-protected in the inspected engine. Do not require sv_cheats or disable portal/PVS culling as a production workaround. Current production avoids the broken offcenter entity path entirely. Diagnostic calls must restore overrides, hooks, cvars and any saved registry probe data.

For nested eye-view diagnostics use **`render.GetViewSetup(true)`**. The default false argument returns the player view rather than the active nested view, so filtering by its viewport silently misses both eyes. Live readback after the fix showed x=0/2048, size2048x2048, nominal FOV108 and aspect .963753 for both eyes. Readback offcenter fields are normalized engine values, not the input Lua pixel table; do not write them back as pixel coordinates.

Capture desktop ScrW/ScrH before entering an RT when normalizing Vector:ToScreen output. In the inspected engine ToScreen used desktop dimensions while ScrW/ScrH inside RenderView reported the RT dimensions; mixing them produced a false optical-offset failure in a diagnostic. Compare texture names rather than assuming separately retrieved ITexture userdata compare equal.

Keep `r_novis`, `r_occlusion`, `r_lockpvs` and portal settings unchanged for the projection correction. No evidence established same-viewid world-list reuse: the public SDK keys its world-list cache using view and offcenter parameters. Shared pixel-visibility history is a separate issue affecting glows, not proof that BSP requires different view IDs. If symptoms persist, investigate actual eye origin/contents, per-view PVS and portal state separately instead of disabling visibility globally.

### Frame Ownership

Clear the previous borrowed outer pose table immediately before GetPoses, then transform current entries into addon-owned world state. Native per-pose references remain separate in the inspected implementation. This prevents stale keys but does not repair native unchecked API errors.

Distinguish raw runtime, world tracking, visual and server gameplay poses. Never mutate one into another. Invalid/nonfinite/stale values must not remain eligible. Snapshot scale consistently per session.

One renderer owns eye passes and the RT stack. Input hooks and render hooks can synchronously call Stop: recheck session generation after external callback boundaries. Do not push a disposed target or let a stale frame fault a later session. Reject synchronous restart/reload while rendering and unwind an active render scope before advertising it idle.

The successful outer `RenderScene` must return true, including repeated outer calls in the same engine frame. Nested/secondary RT calls must not be hijacked. Compose the desktop mirror within the owned scene rather than depending on a third default desktop world pass. Both eye views explicitly disable `dopostprocess` and `bloomtone`; shared temporal postprocessing has no established stereo-safe history.

Match Catse's `gmod_mcore_test=0` precaution during stereo rendering. A user report of severe flicker occurred with the initial preview while this setting was 1; that preview also lacked the outer return true. These are corrected compatibility differences, not independently proven sole causes of all HMD flicker. Preserve/restore the original setting, wait for a queued override to actually apply before submitting/rendering, and restore even if stop occurs while the override is pending. Do not force `mat_queue_mode`, HDR, MSAA or unrelated effects globally without separate evidence.

`tests/engine/stereo_isolation.lua` is an explicit offscreen eye-overwrite probe that requires stopped VR and never initializes/submits to the HMD. The initial 1024x512 probe found no changes in 25 sampled left-eye pixels after the right pass, with or without scissor/postprocessing flags. This is limited evidence for that target/view, not proof of every full-resolution or temporal path. Do not claim a single mirror screenshot validates temporal stability in both eyes.

Window focus gates ordinary logical input, not the headset image; otherwise the display blanks when the editor/SteamVR is focused. Exit remains available. Preview must not fire/use through a desktop menu.

## Validation

Run all current standalone suites under `tests/unit/` using lua52: `session_test.lua`, `actions_test.lua`, `pipeline_test.lua`, `renderer_test.lua`, `runtime_test.lua`, `input_axes_test.lua`, `locomotion_test.lua`, `locomotion_integration_test.lua`. These cover scoped cleanup, input/storage, loader/backend, render reentrancy, disposed-runtime/native ownership and command locomotion. Add a regression when finding a lifecycle bug rather than trusting one successful start.

Live checks:

1. Load client/server; server status ready without native require.
2. Probe, start, inspect status and current HMD/hand poses.
3. Confirm eyePasses advances by two per complete valid stereo frame.
4. Verify recenter, duplicate-start rejection and stop removing only owned hooks.
5. Restart within the remaining texture budget; inspect cleanupErrors and notificationErrors.
6. Check lost-sample invalidation and recovery. An injected empty sample is a simulation, not a physical-disconnect test.
7. Use a screenshot region only for genuinely visual output questions. Counters do not prove RT image correctness; a desktop mirror image does not prove in-headset comfort.

Native Init may take longer than a short GTerm capture. One observed call reported a delivery timeout despite console subsequently showing running. Read recent console output and current state before retrying; do not consume another texture slot blindly.

Keep Stop and a subsequent reload/Start in separate live tool calls, and verify the queued `gmod_mcore_test` restoration has applied before starting. A combined Stop/load/Start command reproduced a stale restoration overwriting the new session's override; its threading watchdog stopped the session before any eyes rendered. This consumes a texture attempt, not evidence of missing HMD tracking.

### NxRP Mapenv Streaming

`nature/cl_mapenv.lua` streams ordinary clientside models from `RenderScene.csprops`, not a custom model-drawing pass. Returning true from the owned VR scene can starve this observer: the inspected live session had zero calls in two seconds and 46 of 94 nearby chunks unloaded. Production 0.2.3 injects `integrations/cl_mapenv.lua` as an optional scene-update callback, using HMD center before both eyes, without replaying the hook chain or changing mapenv distances/pooling. It looks up the current observer rather than caching a potentially stale closure. Renderer checks generation again after the external call and handles failures through frame rollback. This adapter does not repair/override NxRP's separate `RenderScene.Eye` camera cache.

For diagnostics, `mapenv.chunks` is keyed by chunk tables with boolean values; iterate `for chunk in pairs(mapenv.chunks)`. Compare nearby loaded chunks after allowing the existing incremental streaming budget to advance. Live verification found one mapenv update per owned stereo frame (256/256), all 101 currently nearby chunks loaded, and 76 models with engine draw callbacks in both eyes. Preserve lighting RenderOverride callbacks when instrumenting models, register a cleanup watchdog before mutation, and restore only callbacks still owned by the probe. Use `render.GetViewSetup(true).width`, not `.w`, when recognizing the nested eye viewport. Do not force-draw pooled or culled models as a fix.

Document what was actually checked: mocked behavior, engine state, mirror pixels and hardware experience are different levels of evidence.
