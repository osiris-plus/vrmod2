# VRMod Source Code Analysis

Original review: October 24, 2026. See the [December 28 addendum](#metastruct-experimental-branches) for the newer MetaStruct branches and the verified Windows x64 package.

## Conclusion

For a custom version of VRMod, it makes more sense to start with Catse's original Lua code and borrow individual subsystems from the other projects. The source trees cannot be merged wholesale: the projects differ in their network protocols, binding generation, input handling, and resource lifecycles.

The original also needs fixes before it can be used on a public RP server. The priorities are server-side validation, reliable startup and shutdown, and a consistent contract with the native module.

This analysis was limited to a static review of the local source code provided. No DLLs were run, no builds were performed, and no tests were conducted with a headset or in the game. Code inspection confirmed the defects listed here, but their effects were not reproduced in the engine. The review did not establish whether the supplied binaries match the source code.

## Projects examined

All repository paths listed below are under `C:\Users\usr\work\`.

| Directory | Snapshot examined | Role |
| --- | --- | --- |
| `vrmod-addon` | `d9580f4fcf0889e44d172dbd9f974e10db01585e`, Lua 134 | Catse's base implementation |
| `vrmod-pescorr-repo` | `a04547ebd7003e3a09e8a86e788692ee8a5c86a5`, Lua 133 | Pescorr's extended fork |
| `vrmod-addon-meta` | `89fc805638ec847da004d46313ab76893117961a`, Lua 131 | A small set of patches from MetaStruct |
| `vrmod-module-master` | The source code reports native version 23; Git SHA not recorded | Native OpenVR bridge |
| `slimevr_fix_vrmod_unofficial_fbt_patch_3704294590` | Extracted package with no Git history | Additional SlimeVR bindings |

The local copy of the original project uses `osiris-plus/vrmod-addon` as its remote. MetaStruct is a worktree of the same Git repository. The directory names do not guarantee that these copies match the latest upstream versions. The findings apply to the snapshots examined. Git commands did not confirm that the MetaStruct working tree was entirely clean.

The paths in the references below are relative to the respective repositories. Line numbers refer to the code as it stood on the date of the analysis.

## 1. Catse's original VRMod

### Architecture

- The native module retrieves display parameters, tracking data, and SteamVR actions and submits the texture to the compositor.
- Lua converts tracking data to world coordinates and handles input and movement.
- The stereo renderer calls `render.RenderView` twice, once for each eye.
- Client-side IK uses the received poses to position the body and arms.
- The server receives VR state and pose data, handles interactions, and relays the data.

Key files under `lua/vrmod/`: `vrmod.lua`, `vrmod_network.lua`, `vrmod_locomotion.lua`, `vrmod_character.lua`, `vrmod_character_fbt.lua`.

The loader in `lua/autorun/vrmod_init.lua:1–15` includes files from the numbered subdirectories first, then from the root directory. It is a simple include loader, not a system for managing dependencies or unloading code.

### What to keep

- The public `vrmod` namespace and commonly used hooks for compatibility.
- The separation between the native backend and the Lua gameplay and presentation code.
- Relative coordinates for network updates and interpolation for remote players.
- A single IK calculation per frame, with the result reused for both eyes.
- Offset profiles for standard weapons.
- Mass, physics, and CPPI checks in the standard pickup logic.

The weapon code adapts standard SWEPs by positioning the viewmodel at the player's hand and aligning the firing direction with the muzzle. It is not a general-purpose system for two-handed weapons and physical reloading.

The original already supports FBT, with tracking for the pelvis and both feet, calibration, and a dedicated solver. Seated mode, the spatial HUD, VR menus, the flashlight, and SRanipal are also part of the shared baseline, not unique advantages of the forks.

### Issues

**Server-side security:**

- `lua/vrmod/vrmod_climbing.lua:999–1002`: `vrmod_ladderteleport` calls `SetPos` directly with a client-supplied vector without checking VR state, the ladder, distance, or permissions.
- `vrmod_climbing.lua:978–997`: The client can change the shared state of climbing and map ladders without adequate authorization.
- `vrmod_network.lua:576–596`: Spatial checks on pose and muzzle data are insufficient.
- `vrmod_pickup.lua:195–203`: The server trusts client-supplied hand transforms and throw velocities.
- `1/vrmod_doors.lua:211–215`: The handler's own checks on the entity, its class, and the distance before calling `Use` are insufficient.
- `vrmod_character_fbt.lua:7–37`: The calibration handlers need to check the state, entity, request contents, and request rate.

**Lifecycle:**

- Local resource management is not always independent of the presence of remote VR players. The `VRMod_Start/Exit` hooks are not limited to LocalPlayer.
- `vrmod_character_hands.lua:99–104`: Cleanup for floating hands does not check whether the player is local.
- `vrmod_character_fbt.lua:512–516,545–551`: Cleanup removes all of the player's `BuildBonePositions` callbacks, potentially including ones registered by other code.
- There is no common rollback mechanism for errors that occur partway through startup.
- A central mechanism is needed to release held input actions on exit or when tracking is lost.

**Scalability:** `vrmod_network.lua:592–596` forwards the pose stream to everyone except the sender without filtering recipients by interest or visibility.

Verdict: This is the easiest Lua codebase to follow, but it is not a secure, ready-to-use server core.

## 2. Pescorr

Pescorr offers the widest range of additional features, but quality varies. Fully developed tools sit alongside experiments, duplicate implementations, and unsafe server-side mechanics.

The main code is under `lua/vrmodunoffcial/`.

### Subsystems worth reusing

| Subsystem | Existing implementation | How to port it |
| --- | --- | --- |
| Input remapping | Raw actions, walking and driving mappings, setup wizard | Integrate into a single input pipeline |
| Calibration | Height calibration wizard, seated offsets, presets for each player model | A good candidate for an early phase |
| Weapon profiles | Muzzle direction, foregrip and magazine bones | Use as a starting point for configuring different SWEPs |
| Two-handed grip | Foregrip detection, proximity checks, hold/toggle modes, rotation parameters | Use a single weapon pose solver |
| VR interfaces | Favorites, quick menu, keyboard, clipboard | Port separately from the core |
| Vehicles | LVS, Glide, simfphys, input batching | Select the required adapters and standardize them |
| IK guards | Clamping inputs to `acos`, checking denominators and matrices | Port as small, independent patches |

Representative files: `vrmod_lua_keybinding.lua`, `vrmod_keybinding_wizard.lua`, `vrmod_playermodel_presets.lua`, `vrmod_muzzle_bone_override.lua`, `3/vrmod_foregripmode.lua`.

Porting raw input remapping requires revisiting how releases work. If several physical buttons map to one action, their states must be combined. Switching between walking and driving mappings must release inputs held under the previous mapping. An explicit stage in the input pipeline would be preferable to global detours on native input functions.

### What not to port wholesale

- Loader: File toggles do not provide a dependency graph, unloading, or rollback. Additional autorun paths may include the original code a second time.
- Locomotion: Several variants duplicate the same mechanism and use overlapping hooks. A single configurable controller is needed.
- Blanket optimization presets: These change global cvars and objects without fully restoring their original state. The effect on FPS was not measured.
- Automatic restart workarounds: These are no substitute for proper ownership of native and RT resources.
- Physical reloading as a ready-to-use multiplayer system: In `4/vrmod_magbonesystem.lua:12–14,278–291,345–395`, the server block is nested inside a client-only section and is unreachable. The client changes the ammo and clip counts.

There is no fully multithreaded stereo renderer. The active rendering path still makes two sequential calls to `RenderView`.

`19/vrmod_desktop_mirror_cl.lua` captures the Garry's Mod framebuffer and displays it in VR. This is a fallback for VGUI, not a capture of the Windows desktop.

### Server-side blockers

- `9/vrmod_test_pickup_entspawn.lua:3–34`: The code creates entities using a client-supplied classname and transform without checking an allowlist, permissions, or the usual spawn limits. Having `test` in the filename does not prevent the file from loading.
- `5/vrmod_melee_global.lua:494–552`: The client specifies the damage and target, and the server does not adequately reconstruct the hit.
- `16/vrmod_ragdoll_grab_sv.lua:54–90,103–125`: NPCs can be turned into ragdolls without adequate proximity or permission checks.
- `2/vrmod_holster_dupe.lua:113–178,212–244`: Duplication and storage lack thorough ownership checks.
- `9/vrmod_test_pickup_entteleport.lua:47–75`: Entities are moved without a consistent server-side CPPI policy.
- `vrmod_pickup.lua:172–195`: The default mode bypasses the CPPI check because it runs only in another configuration branch.

The protocol also differs from that of the original version 134: the join message omits two floating-point avatar parameters. The networking files are not interchangeable.

Verdict: Pescorr is a source of ideas and specific components to reuse, not a codebase to adopt wholesale for production.

## 3. MetaStruct

The October `vrmod-addon-meta` snapshot is based on the older version 131 and includes a small set of changes. The historical diff examined touched eight Lua files. It did not substantially rework the stereo renderer, the main IK system, or the frame codec. These findings do not describe the later `experimental` branch.

### Useful changes

- `lua/vrmod/1/vrmod_doors.lua:208–236`: A door whitelist and checks for VR membership, PVS, and distance.
- `vrmod_locomotion.lua:2–30`: Teleport destination restrictions and `VRMod_CanTeleport`.
- `vrmod_pickup.lua:195–210`: An initial check of the hand position.
- `vrmod_ui_chat.lua:8–35`: A hook for replacing the default name tags.
- `vrmod_sranipal.lua:467–486`: An `IsValid` check on the player during cleanup.

### Limitations

- A PVS check is no substitute for checking line of sight or whether the hand can reach the target.
- Distance limits of 512, 1024, or 2048 units alone do not ensure natural interactions.
- The teleport code checks neither clearance for the player hull nor the validity of the route.
- Teleport permissions work differently: in some places, the code checks only that teleportation is not explicitly denied rather than requiring explicit permission. This is not uniformly stricter.
- `vrmod_pickup.lua:219–230`: Additional failure paths return `nil`, but the caller blocks the action only on `false`.
- `vrmod_character_hands.lua:103–114`: Cleanup introduces a regression in how `RenderOverride` is restored.
- The chat panel dimensions, RT dimensions, and input field position are inconsistent with one another.
- The old join payload is incompatible with the parameters added in the original version 134.

Verdict: Rework and port selected security and API patches. The source code does not confirm any gains in FPS or stereo rendering or any benefits from a new IK system.

## 4. Native module

All the core native code is in `src/vrmod.cpp`.

### Capabilities

- OpenVR, not OpenXR.
- Windows: D3D9 game texture → shared resource → D3D11 → OpenVR compositor.
- Linux: Intercepts OpenGL texture creation via ToGL.
- Poses for the HMD, controllers, and trackers, plus SteamVR actions and haptics.
- Five finger curl values per hand; no full skeletal bone API.
- No native implementation of body IK, networking, or the SlimeVR protocol.
- No native Vulkan backend.

### Version mismatch

| Component | Contract |
| --- | --- |
| Original Lua code | Module 20–21 |
| C++ code examined | `GetVersion()` returns 23 |
| Pescorr | Base version and optional `GetSemiVersion`; wrappers for version 103 extensions |

Evidence: `vrmod-addon/lua/vrmod/0/vrmod_api.lua:1–3,38–53` and `vrmod-module-master/src/vrmod.cpp:119–122`.

The unmodified original Lua code would reject a build of this C++ source as an unknown version. Pescorr's optional wrappers for overlays, events, frame timing, and the full skeleton API do not prove that the corresponding native exports exist. The C++ code examined does not provide them.

### Fixes needed before shipping a custom build

- `src/vrmod.cpp:237–256`: The code accumulates action sets without adequately checking total capacity and copies the name unsafely.
- `179–233`: The manifest parser is fragile, and the code handles repeat registration of the manifest incorrectly.
- `316–355`: Missing or invalid poses are not removed from the reused table.
- `312–321,359–399`: The code uses some OpenVR API results without checking whether the calls succeeded or the results are valid.
- `444–449,505–512`: Not all COM references are released.
- `416–434`: The code modifies executable bytes to intercept texture creation and depends on internal engine structures.
- `477–483`: The code busy-waits for the GPU without a timeout.
- `491–516,607–609`: Rollback, shutdown, and unloading are incomplete.

Pescorr's extended manifest with raw input can contain 73 actions, but this module handles at most 64. This is a separate incompatibility that a version number alone cannot resolve.

The build scripts pin dependency revisions, but they do not guarantee fully reproducible builds or establish the provenance of every bundled DLL. The supplied binaries cannot be assumed to match this source code.

Verdict: This is a reference backend that needs safety fixes in the native code, API alignment, and a verifiable build and distribution process.

## 5. SlimeVR FBT patch

Only one Lua file differs from the original version provided: `lua/vrmod/vrmod_steamvr_bindings.lua`.

Added controller types:

- `slimevr_tracker_waist`
- `slimevr_tracker_left_foot`
- `slimevr_tracker_right_foot`

These use the existing waist and foot pose actions. The patch adds no new solver, calibration fix, or drift compensation.

Port support for these controller types, not the entire addon. Binding migration must account for the version of the target generator. Pescorr's generator already has a higher version number, so simply copying the condition from the patch may not generate new files. Preserve raw actions and all reset and regeneration paths.

No separate LICENSE file or authorship history was found in the package. The origin of the additions therefore remains unclear. The omission of the upstream notice also needs attention when distributing the package.

## Reuse matrix

| Area | Source |
| --- | --- |
| Base Lua API and an easy-to-follow core | Catse |
| Server-side interaction policy | Custom implementation informed by MetaStruct |
| Calibration and model presets | Pescorr |
| Input remapping and wizard | Pescorr, after reworking the pipeline |
| Foregrip and weapon settings | Pescorr |
| VR keyboard, quick menu, favorites | Pescorr |
| Vehicle adapters | Selected Pescorr adapters for the vehicle bases in use |
| SlimeVR controller bindings | The approach used in the SlimeVR patch |
| Native backend | The module examined, after fixes |
| Authoritative physical reload | Design separately |

## Development sequence

1. Align the native module and Lua code on a common contract: versions, capabilities, action limits, and tracking validity.
2. Make VR sessions reliable: support startup with rollback, reentry, shutdown, and release of inputs and resources.
3. Secure the server boundary: validate poses, reach, pickups and drops, door interactions, teleportation, and muzzle data. Keep NxRP permissions on the server.
4. Version the network protocol and send poses only to the recipients who need them.
5. Stabilize the origin and locomotion: use one owner for the transform, one movement controller, and explicit vehicle adapters.
6. Add Pescorr features: calibration and input first, then weapons and interfaces.
7. Test FBT and complex physics separately, including tracker loss and recovery.

## Checks for the future implementation

- Test repeated starts and stops, failures partway through startup, loss of focus, and loss of tracking.
- Test death and respawn, reconnecting, changing models and weapons, and entering and exiting vehicles.
- When a remote VR player leaves, local resources remain intact.
- A full update and recovery of network state do not restart authoritative gameplay.
- All held input actions are released when switching mappings, on exit, and on error.
- The server rejects invalid poses, reach, damage, spawns, teleports, and throw velocities.
- FBT removes only its own callbacks and correctly handles tracker loss and recovery.
- Binding migration preserves user settings and survives resets and regeneration.
- Measure performance in the game. The presence of a preset or guard does not prove that FPS improves.

## Licenses

- Original project and MetaStruct: BSD-3-Clause.
- Pescorr and the native module: zlib-style terms.
- When combining projects, retain the applicable upstream notices and attribution, and identify modified versions as such.
- The license for the Lua code does not automatically cover DLLs, SDKs, or third-party assets.
- The provenance and terms of the SlimeVR package and the HTC/SRanipal payload require separate clarification.

## Final decision

Catse provides the foundation, Pescorr contributes feature implementations, and MetaStruct illustrates some approaches to security. The native module needs dedicated engineering support. The main value of a custom fork should come from well-integrated subsystems, server-side security, and a reliable lifecycle, not simply from adding more features.

## MetaStruct experimental branches

December 28, 2026. Both clean local checkouts matched the corresponding branch tips in `Metastruct/vrmod-addon` at the time of review. Paths are relative to `C:\Users\usr\work\`.

| Directory | Branch and revision | Scope |
| --- | --- | --- |
| `__gmod\vrmod-meta-experimental-module` | [experimental-module: e231154](https://github.com/Metastruct/vrmod-addon/tree/e231154bfbd93c69ecdb545a64e55c7d7b1ac0d7) | OpenVR module based on Pescorr's semiofficial v103 |
| `__gmod\vrmod-meta-experimental` | [experimental: 56e6691](https://github.com/Metastruct/vrmod-addon/tree/56e6691287242613c3c6fc9d6394ab3a0fdf873e) | Python1320's experimental Lua addon, still reporting addon version 131 |

### Windows x64 package

The downloaded `windows-modules.zip` matched the [published artifact digest](https://api.github.com/repos/Metastruct/vrmod-addon/actions/runs/52208594078/artifacts) for [Build Modules #4](https://github.com/Metastruct/vrmod-addon/actions/runs/52208594078). Both installed x64 DLLs matched their entries in that ZIP. The native checkout's `release/` directory contains the earlier v103 binaries, not this build.

| Artifact or path relative to `GarrysMod/` | SHA-256 |
| --- | --- |
| `windows-modules.zip` | `ea6be6b130ac15b666ccd9bd32f4e7674c9f1e7353765844efbfd9eb1362cf27` |
| `garrysmod/lua/bin/gmcl_vrmod_win64.dll` | `54c5680459fc1606779c731a023fbef594c49107cddc8a7408f677043553e994` |
| `bin/win64/openvr_api.dll` | `bab8ac6ef64e68a9ca53315b0014d131088584b2efdfa6db511d67ec03cfcb4a` |

This verifies the installed files against the CI package, not runtime behavior. The Windows workflow uses OpenVR 2.15.6 without SRanipal. It checks DLL loading and the two GMod entry points, not a VR session. No DLL was loaded locally during this review.

### Compatibility with VRMod2

- `src/vrmod.cpp:378-386,1751-1845` exposes all 14 functions required by `lua/vrmod2/backend/cl_openvr.lua`. `GetVersion()` returns **20** for the base API, while `GetSemiVersion()` returns **103** for the extensions. VRMod2 accepts base 20. Its current probe reports the legacy limit of 64 actions, not the 128 actions and 16 action sets advertised by this module's `GetModuleInfo()`.
- `src/vrmod.cpp:761-854,916-990` retains the display matrices, reused pose table, fresh texture allocation between `ShareTextureBegin` and `ShareTextureFinish`, and `uMin, vMin, uMax, vMax` order per eye. Keep the existing pose clearing, bounded UV crops, and four-attempt allocation budget. The module does not expose a way to register an existing RT.
- `src/vrmod.cpp:1135-1195` returns `false` from `SetThreadedFrames` on Windows. The D3D9 query loop now makes at most 100 attempts, but that is not a wall-clock deadline for the whole frame or for `WaitGetPoses`. The Linux submission path does not establish Windows multicore support.
- Unlike the version 23 source in section 4, this module implements `IsDashboardVisible`, `GetFrameTiming`, and `GetSkeletalBoneData`. They are not active VRMod2 features. Skeletal data requires a skeleton action in the manifest.

### Lua references

The experimental addon uses symmetric overscan and per-eye UV crops rather than `ViewData.offcenter`. Its restart path still allocates a fresh stereo RT. See `lua/vrmod/core/session.lua:423-484,510-513,575-592`. Other useful references are action release handling in `core/session.lua:332-366` and player rebinding after a full update in `core/state.lua:76-166`, both under `lua/vrmod/`.

The LuaJIT harness in `tests/lib/world.lua`, `tests/lib/harness.lua`, and `tests/run.lua` simulates clients, poses, and actions offline. It mocks module 21 and texture submission. It is not an interactive headset emulator and cannot validate the new DLL, GPU synchronization, or headset output.
