# Project Instructions

Follow `CODING_STYLE.txt` and the rules below. Preserve unrelated working-tree changes, including changes made by the user while a task is in progress.

## Architecture And Knowledge Maintenance

- Follow [VRMOD_ARCHITECTURE.md](VRMOD_ARCHITECTURE.md) when implementing or changing the addon scaffold, subsystem boundaries, lifecycle, networking, and integrations. It is a phased architecture plan, not a claim that the described code already exists.
- Consult [VRMOD_REPOSITORY_ANALYSIS.md](VRMOD_REPOSITORY_ANALYSIS.md) before borrowing from the existing VR repositories; its findings describe the inspected snapshots, not guaranteed current upstream behavior.
- When a workflow or finding is repeatedly reusable or highly specialized, create or improve the relevant `.kilo/skills/<skill-name>/SKILL.md` instead of accumulating detailed instructions in `AGENTS.md`. Check existing skills first and extend a suitable one rather than duplicating it.
- Skills should state when they apply, prerequisites, verified procedures, pitfalls, and validation steps. Distinguish confirmed behavior from hypotheses and historical experiments; keep them consistent with the current implementation.
- Keep `AGENTS.md` stable. Apart from explicit user-requested edits, change it only to address critical errors, omissions, or conflicts in the existing project instructions. Routine findings and specialized procedures belong in skills; architectural changes belong in the architecture document.

## Reference Repositories

VRMod by original author catse: C:\Users\usr\work\vrmod-addon
VRMod fork by pescorr: C:\Users\usr\work\vrmod-pescorr-repo
VRMod fork by metastruct (dead): C:\Users\usr\work\vrmod-addon-meta
VRMod module source files and binaries: C:\Users\usr\work\vrmod-module-master
VRMod with SlimeVR FBT patch (unknown compatibility): C:\Users\usr\work\slimevr_fix_vrmod_unofficial_fbt_patch_3704294590

Our DarkRP gamemode (NxRP): C:\Steam\steamapps\common\GarrysMod\garrysmod\gamemodes\DarkRP
Our libraries: C:\Steam\steamapps\common\GarrysMod\garrysmod\addons\misc_addons
Admin addon has some utilities too: C:\Steam\steamapps\common\GarrysMod\garrysmod\addons\RayAddon\lua
NikNaks, a pure Lua library with various features for Garry's Mod It features an adv BitBuffer, BSP Parser, BSP Objects , PVS/PAS, and more: C:\Steam\steamapps\common\GarrysMod\garrysmod\addons\NikNaks
Fishing Mod: C:\Steam\steamapps\common\GarrysMod\garrysmod\addons\fishingmod\lua
Weapon models and other RP addon assets: `C:\Steam\steamapps\common\GarrysMod\garrysmod\addons\rp_addons`. Inspect the actual model's attachments, bones, geometry, and the code's render transform when positioning weapon effects; do not assume the entity origin matches its custom render origin.
Our rockford map source files and compile tools: C:\Users\usr\work\rockford
Old concepts, addons, model/material source files: C:\Users\usr\work\rockford\_content\workspace\gmod_dev

Garry's Mod Shader Guide by meetric1: C:\Steam\steamapps\common\GarrysMod\garrysmod\addons\gmod_shader_guide
Standard Source Engine shaders: https://github.com/ValveSoftware/source-sdk-2013/tree/master/src/materialsystem/stdshaders

## Shaders And Skybox Skills

- For custom HLSL/VCS shaders, shader compilation/loading, water SSR, shoreline, depth textures, gamma, or material caching, load `gmod-shaders` from `.kilo/skills/gmod-shaders/SKILL.md`.
- For native 3D skybox near clipping, enclosure/FOV calculations, clip-plane lifecycle, the void/displacement guard, or the archived RT skybox renderer, load `skybox-nearclip` from `.kilo/skills/skybox-nearclip/SKILL.md`.
- Load both skills when changing interactions between water rendering and skybox nearclip. If a skill is unavailable through the skill tool, read its `SKILL.md` directly.
- Keep shader sources and build scripts in `content/`. Use `ShaderCompile.exe` from `PATH` and compile directly into `content/shaders/fxc/`, without intermediate deployment moves or copies.
- Read the current implementation and preserve current user settings; historical values and experimental findings in the skills are not instructions to restore old code or enable disabled effects.

## UI/UX

- For NxRP VGUI styling, shared Nx controls, headers, Esc navigation, tabs, text/numeric inputs, validation, localization, or UI regressions, load `ui-ux` from `.kilo/skills/ui-ux/SKILL.md`. If it is unavailable through the skill tool, read the file directly.
- Read the current implementation and follow the latest visual feedback; the skill's reference values are not instructions to overwrite newer user settings.
- New localization strings add to the end of strings.lua or qualifying existing section in that file

## Shared Utilities

- Prefer existing helpers from `C:\Steam\steamapps\common\GarrysMod\garrysmod\addons\misc_addons\Stuff\lua\postinit\util_sh.lua` when they meaningfully simplify the task or provide the required lifecycle behavior. Read the relevant implementation before using it; do not duplicate helpers or add generic replacements in the gamemode.
- Choose array-specific helpers for dense lists: `table.iEmpty`, `table.iHasValue`, `table.iKeyFromValue`, `table.iRemoveByValue`, `table.iKeyByMember`, `table.iRandom`, and `table.iCopyShallow`. Use `table.KeyByMember` or `table.CopyShallow` for keyed tables. Shallow copies intentionally retain references to nested values.
- Reuse `table.Shuffle`, `table.WeightedRandom`, and `table.WeightedRandomMul` for suitable random selections, and `table.filter`, `table.map`, or `table.reduce` when their semantics make the operation clearer. Check input requirements, return values, mutation, and allocations; do not replace a straightforward hot-path loop with extra temporary tables just to use a helper.
- Use `util.PlayerCache` for player-keyed caches that should be cleared on disconnect, `util.block` for matching player request cooldowns, and `ThinkDelta` for elapsed time between entity Think calls when those behaviors are needed.
- Consider `hook.AddRun` for initialization hooks that may already have fired, and `Entity:PushNoDraw`/`PopNoDraw` when multiple systems independently control visibility. Verify their exact behavior and available realm before use.
- Respect library load order: these are postinit utilities, so confirm they are available at the call site, especially during module initialization. Do not include the utility file again or add fallback implementations. Apply this guidance to the current task, not as authorization for unrelated bulk refactoring.

## Lua Style

- Use UTF-8 without Byte Order Mark (BOM), Unix line endings (`\n`, not `\r\n`), and one final newline.
- If you are an agent, do not convert CRLF to LF; preserve the current line endings in existing files.
- Indent with tabs, not spaces. Do not leave trailing whitespace or whitespace on empty lines.
- Prefer standard Lua syntax: `not`, `and`, `or`, `~=`, and `--` comments rather than C-style GLua alternatives. GLua `continue` is allowed.
- Use lowerCamelCase for local variables and helpers. Preserve engine callback names and established global/API names.
- Name player variables `pl`, not `ply`.
- Use meaningful loop variables, such as `ent`, `pl`, or `shipment`; avoid generic `k` and `v`. Use `_` for genuinely unused values.
- Write calls as `func(arg1, arg2)`, not `func ( arg1, arg2 )`.
- Split long or complex calls and expressions across lines rather than nesting everything on one line.
- Do not use Lua's deprecated `module()` function. Follow the existing explicit namespace/table pattern.
- Prefer the smallest correct change. Extract helpers for real reuse or a clear responsibility, not to fragment straightforward code.

## Array Iteration And Removal

- For lists such as active entities that are traversed frequently, prefer a dense array and `ipairs`/`backipairs` over an entity-keyed table and `pairs` when direct keyed lookup is not needed.
- When removing entries during traversal, use the project's `backipairs` with `table.remove(list, index)`. Iterating from the end prevents shifted entries from being skipped and preserves the remaining order.
- Use `table.insert` to append, `table.iRemoveByValue` to remove a known value, and `table.iHasValue` when an array membership check is needed. These helpers are provided by our libraries; do not reimplement them or substitute manual swap-removal.
- Keep arrays dense, without holes. `backipairs` makes in-loop removal safe; it does not make `table.remove` constant-time or eliminate its element shifting.

```lua
for entId, ent in backipairs(entities) do
	if not IsValid(ent) then table.remove(entities, entId) end
end
```

## Conditions And Newlines

- A short `if` with one action belongs on one line: `if not IsValid(ent) then return end`.
- A long or complex condition/action may use a multiline block even when it has only one action.
- Separate multiline `if` blocks from surrounding code with a blank line before and after the block.
- Keep related one-line checks together, with a blank line above and below the group. Do not insert blank lines between checks in the same group.
- Do not add blank lines immediately after a function declaration or anonymous callback opening.
- Do not add blank lines immediately before a function/callback's closing `end` or `end)`.
- Function-boundary rules take precedence when an `if` or a group of checks is the first or last part of a function.
- Prefer early returns when an operation or rendering should stop. Avoid deeply nested `if` pyramids.

Example of grouped guards:

```lua
function ENT:DrawTranslucent()
	local pl = LocalPlayer()

	if not IsValid(pl) then return end
	if not pl:InVehicle() then return end

	self:DrawModel()
end
```

Example of callback boundaries and a multiline condition:

```lua
self:NetworkVarNotify("Refueling", function(ent, _, old, new)
	if old == new then return end

	if new then
		ent:InitFuelSound()
		ent.fuelSound:Play()
		return
	end

	if ent.fuelSound then ent.fuelSound:FadeOut(.2) end
end)
```

## Module Loading

- `GAMEMODE` can be nil while modules are being included during gamemode initialization. Use `DarkRP.Config` for module-level configuration access, not `GAMEMODE.Config`: `init.lua` and `cl_init.lua` assign `DarkRP.Config = GM.Config` and load `gamemode/config/config.lua` before loading modules.
- Mock module initialization with `GAMEMODE = nil` and `DarkRP.Config` populated so tests catch load-order errors rather than assuming runtime globals are already available.

## Realms And State

- Keep authoritative gameplay, money, trigger membership, eligibility, and resource changes on the server.
- For entities using the `rp_fuelstation` layout, keep server code in `init.lua` and shared definitions plus client visuals in `shared.lua`. Send/include `shared.lua` from `init.lua`, and guard its client-only section with `if not CLIENT then return end`.
- Preserve the established layout of other entities and weapons; do not convert everything to two files unnecessarily.
- Declare data tables in shared `SetupDataTables()` so both realms have the same variables. Register server-only notifications under `if SERVER then`.
- Send the relevant actor and state through data tables instead of recalculating authoritative trigger bounds, fuel, or affordability in client rendering.
- Register transition-driven behavior with `NetworkVarNotify`. Repeated assignments of the same value must not repeatedly start sounds or effects.
- Client drawing should mostly check visibility, choose a presentation state, and draw. Keep early exits near the top.

## Client Entity Lifecycle

- Clientside `ENTITY:OnRemove(fullUpdate)` can run during a full update (including `record a; stop` or network recovery) without the entity being removed on the server. When it returns to the client's PVS, `Initialize` may not run again. Do not assume `OnRemove` means permanent removal or that `Initialize` will always follow.
- Make cleanup idempotent and clear references to disposed client resources. Restore required resources from `Think` or `NotifyShouldTransmit` when the entity returns; do not reuse a dead `CsManager`, removed game instance, model, or sound channel.
- For game tables, clear cached client session/configuration and sync cooldown on cleanup so the same server session can recreate the client game and receive current public/private state through the existing throttled, distance-checked sync path. Never restart or reconfigure the authoritative match to restore its interface.
- Cover repeated full updates without another `Initialize`, duplicate cleanup, same-session recovery, distance/cooldown limits, and preservation of the server game and private hand in regression tests. Distinguish mocked lifecycle checks from live `record a; stop` or `cl_fullupdate` verification.

## Rendering And Effects

- For distance-faded markers, use `render.SetBlend(fade)` before drawing and `render.SetBlend(1)` afterward. Do not add `render.GetBlend()` bookkeeping without a concrete need.
- Preserve the existing translucent appearance when adding distance fading. A smooth distance curve is enough; do not introduce unnecessary animation state.
- The checkpoint cylinder model has its origin at the bottom. Flatten it around that origin, and keep render bounds consistent with the scaled mesh.
- Native effects such as `watersplash` can include their own sound and motion. For a silent, directional splash, use a dedicated Lua effect with `ParticleEmitter` and velocity along the supplied normal.
- Handle emitter/particle creation failure and call `emitter:Finish()` after creating a finite burst. A particle-only effect can return `false` from `Think()` and leave `Render()` empty.

## Sound Lifecycle

- Use `entities/entities/noiwex_vehicle_lights_police.lua` as the project's reference for state-driven looping sound lifecycle.
- Create a fresh `CSoundPatch` when entering the active state; stop the previous patch before replacing it. Do not rely on a patch created once at entity initialization for every later session.
- Use `FadeOut(.2)` once when leaving the refueling state, rather than restarting the fade on every idle `Think()`.
- Use `Stop()` for final cleanup when the entity is removed.
- Do not periodically stop and replay a continuous sound on every resource/payment tick; this interrupts the loop.
- The third argument of standard `CreateSound` is an optional server-side `CRecipientFilter`, not an entity index or a sound channel. Do not blindly copy `self:EntIndex()` into that argument.
- Client `stopsound` and server-side sound state can diverge. A fresh patch on the next activation avoids permanently reusing the old session's state; this is not a promise of immediate recovery within the muted session.
- Verify actual looping, audibility, fading, and recovery in Garry's Mod. Mocked sound calls do not establish that the sound works in the engine.

## Vehicle Geometry And Triggers

- Vehicle model bounds in this setup are approximately twice the actual body width along local X. For body-side calculations, compensate with `mins.x * .5` and `maxs.x * .5`; do not halve Y or Z, or apply this correction to arbitrary non-vehicle models.
- Current TDM vehicle calculations use local X for the sides and local Y for the length. Compare candidate attachment points in world space when choosing the side nearest a pump.
- Do not require the center of a large vehicle, such as `models/tdmcars/bus.mdl`, to be inside a small refueling marker. Check overlap with the corrected, rotated vehicle body on the server.
- A square broad-phase trigger can include corners outside a circular marker. Keep effective circular membership and displayed state consistent, and revalidate membership rather than trusting a stale `StartTouch` alone.
- Prevent simultaneous service through multiple triggers with ownership and cooldown state on the recipient, not only on each trigger.
- Clean up ropes, sound patches, and other attached resources on departure, target removal, and station removal. Repeated cleanup must not duplicate disconnect effects.
- Resolve named map entities after map entities have spawned; creation order must not determine whether references work.

## Validation

- Keep test scripts and test fixtures in the repository-root `tests/` directory, not in `misc/`. Run standalone tests from the repository root, for example `lua52 tests/holdem_rules_test.lua`. When moving tests, update launch instructions, documentation references, and self-inspection paths; keep engine-only fixtures separate from standalone test execution.
- Use `lua52` available in PATH environment for standard Lua syntax checks and mocked Lua tests.
- Check syntax, whitespace, and the specific behavior changed. Preserve current user changes rather than restoring outdated test expectations into production code.
- Test state transitions, repeated calls, removal, overlapping triggers, and rotated/large vehicles where relevant.
- Standard Lua interpreters do not understand all GLua extensions, including `continue`; account for this when choosing validation tools.
- Clearly distinguish mocked Lua tests from live Garry's Mod checks. Do not claim engine physics, rendering, particle appearance, or audible sound was verified when only mocks were run.
