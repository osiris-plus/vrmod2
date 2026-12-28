# VRMod2 Architecture

Date: October 24, 2026.
Status: Sections 1 through 18 describe the proposed architecture and implementation phases, not a list of existing features. Sections 19 through 27 record what was implemented and tested at each milestone.

References: [repository analysis](VRMOD_REPOSITORY_ANALYSIS.md), `AGENTS.md`, `CODING_STYLE.txt`.

## 1. Goals and Scope

VRMod2 is a modular monolith for Garry's Mod: a single addon with explicitly connected subsystems, small interfaces, and ordinary Lua tables and functions. It is not a general-purpose addon framework.

Priorities, in order:

1. Secure server-side actions that respect gamemode rules.
2. Reliable startup, shutdown, and recovery, with clear resource ownership.
3. Predictable tracking, input, and stereo rendering.
4. Code that is easy to navigate and changes that stay local to the relevant subsystem.
5. Compatibility with the required SWEPs, vehicles, and user interfaces.
6. Additional VR features and optimizations backed by measurements.

The VRMod2 core must not require DarkRP, NxRP, ARC9, or a particular vehicle system. Adapters provide those integrations. Only a client running VR needs the native VR backend. Non-VR clients and dedicated servers must be able to load their parts of the addon without the DLL or SteamVR.

Initial support covers one verified OpenVR backend. The design does not assume that OpenXR, a second renderer, or a general-purpose physical reloading system is already available.

## 2. Design Principles

| Principle | How to apply it | What to avoid |
| --- | --- | --- |
| SRP | Give each file or subsystem one reason to change, such as session management, input, encoding, or pickup | A class for every function |
| OCP | Add an adapter for each new weapon or vehicle base | A plugin framework for a single implementation |
| LSP | Make backends and adapters return the documented results and errors | Reporting success when an unsupported operation did nothing |
| ISP | Keep the contracts for tracking, display, haptics, and settings small | Giving every component a shared context with access to every service |
| DIP | Pass high-level logic the dependencies it needs at construction time | Looking up services through a global locator |
| KISS/YAGNI | Use direct calls and an explicit load order | Automatic module discovery, a DI container, an ECS, or an internal event bus |
| Composition | Use ordinary tables and functions, and prefer adapters to inheritance | Chains of base classes and general-purpose metatable hierarchies |

Use a composition root, adapters, a facade, small state machines, and scoped cleanup. Use the strategy pattern only where there is a real choice, such as how to determine movement direction or which vehicle adapter to activate. A simple JSON file does not need the repository pattern.

SOLID defines boundaries of responsibility. It does not require object-oriented Lua. If a function expresses the solution more clearly than an object, use the function.

## 3. Dependency Direction

```text
public API / commands / GMod callbacks
                  |
                  v
         session orchestration
                  |
                  v
      tracking / input / locomotion
      avatar / weapons / interactions
                  |
                  v
       focused external adapters
     native / net / storage / gamemode
```

Keep math, schemas, and state transitions independent of hooks, net, VGUI, and SteamVR wherever possible. Engine integration code can call the GMod API directly. There is no need to wrap every engine function.

Rules:

- The backend knows nothing about VGUI, DarkRP, pickup, or SWEPs.
- The renderer consumes prepared state. It does not change money, ammunition, or permissions.
- The UI issues commands to subsystems without modifying their internal tables.
- The codec serializes data. It does not make authorization decisions.
- The transport layer enforces message limits and delivers messages. The gameplay service authorizes the action.
- The NxRP adapter depends on the core API. The core does not depend on the NxRP adapter.
- Circular dependencies are not allowed. Move shared responsibilities to the component that owns them, not to another `utils.lua`.

## 4. File Layout

This is the target layout, not a list of files to create immediately. Do not create empty directories or placeholders in advance. Split a file when it takes on distinct responsibilities or defines a separate contract.

```text
vrmod2/
|-- AGENTS.md
|-- CODING_STYLE.txt
|-- VRMOD_REPOSITORY_ANALYSIS.md
|-- VRMOD_ARCHITECTURE.md
|-- addon.json                         # before distribution
|-- LICENSE                            # once we choose a license for our code
|-- THIRD_PARTY_NOTICES.md             # when first importing third-party code
|-- lua/
|   |-- autorun/
|   |   `-- vrmod2_init.lua            # single entry point
|   `-- vrmod2/
|       |-- sh_manifest.lua            # explicit paths, realms, and load order
|       |-- sh_bootstrap.lua           # includes and dependency wiring
|       |-- sh_api.lua                 # stable public facade
|       |-- core/
|       |   |-- sh_version.lua         # separate contract versions
|       |   |-- sh_config.lua          # settings definitions and validation
|       |   |-- sh_scope.lua           # cleanup tracking only
|       |   |-- cl_session.lua         # local VR session
|       |   `-- sv_sessions.lua        # server-side player presence
|       |-- backend/
|       |   `-- cl_openvr.lua          # DLL loading and API normalization
|       |-- tracking/
|       |   |-- sh_pose.lua            # values, validity, and transforms
|       |   |-- cl_tracking.lua
|       |   `-- cl_origin.lua          # sole owner of the playspace
|       |-- input/
|       |   |-- cl_actions.lua         # logical actions and releases
|       |   `-- cl_bindings.lua        # manifest, mappings, and migrations
|       |-- locomotion/
|       |   |-- cl_locomotion.lua      # single CreateMove controller
|       |   `-- sv_teleport.lua        # server-side request validation
|       |-- network/
|       |   |-- sh_protocol.lua        # schema and codec
|       |   |-- cl_replication.lua     # interpolation / resync
|       |   `-- sv_replication.lua     # validation / interest / relay
|       |-- render/
|       |   `-- cl_renderer.lua        # sole owner of the stereo pipeline
|       |-- avatar/
|       |   |-- cl_avatar.lua          # models and bone callbacks
|       |   `-- cl_ik.lua              # solver; separate FBT as it is ported
|       |-- weapons/
|       |   |-- cl_weapons.lua         # single visual weapon pose solver
|       |   `-- sh_profiles.lua        # validated data, not executable configuration
|       |-- interaction/
|       |   |-- cl_interaction.lua     # target selection / presentation
|       |   |-- sv_pickup.lua          # ownership and physics lifecycle
|       |   `-- sv_doors.lua
|       |-- ui/
|       |   |-- cl_menu.lua            # cursor, focus, and world-space panels
|       |   `-- cl_settings.lua
|       |-- storage/
|       |   `-- cl_profiles.lua        # schema, migration, and backup
|       |-- integrations/
|       |   |-- sv_nxrp.lua            # gamemode permissions and rules
|       |   |-- cl_arc9.lua            # only if needed
|       |   `-- sh_glide.lua
|       |-- compat/
|       |   `-- sh_legacy_api.lua      # confirmed consumers only
|       `-- diagnostics/
|           `-- sh_status.lua          # status, errors, and bounded counters
|-- tests/
|   |-- unit/                          # standalone lua52
|   |-- fixtures/
|   `-- engine/                        # explicitly invoked in-game scenarios
|-- content/                           # shader sources and build scripts if needed
|-- materials/                         # runtime assets
|-- models/
`-- native/                            # only if the native source moves here
```

Use ASCII names, lowercase or snake_case paths, and the realm prefixes `cl_`, `sv_`, and `sh_`. Local Lua names use lowerCamelCase per the project style guide. The `sh_` prefix indicates that both realms intentionally load the file. It does not mean client and server responsibilities can be mixed.

The native module can stay in a separate repository. In that case, record the compatible source revision (SHA), build instructions, and release hashes rather than copying an arbitrary DLL into this tree.

## 5. Loading and Dependency Wiring

Use one autorun script and one explicit manifest. Do not rely on the order of `file.Find` results, numbered directories, or `!` characters in filenames to set load priority.

The manifest lists file paths and realms in load order. The bootstrap checks for duplicates and unknown realms. The server calls `AddCSLuaFile` for shared and client files but includes only shared and server files. The client includes shared and client files. The server also explicitly sends the manifest and bootstrap to the client.

Each subsystem file returns a table of functions or a factory. Including it must not start VR, create models or render targets (RTs), or activate gameplay. Register handlers with the engine during explicit initialization after wiring the subsystems. The addon owns long-lived network receivers. Each session owns its own hooks.

The composition root passes dependencies explicitly, as in `createTracking(backend, origin)`, rather than passing a table of all services. Create objects only where there is state or a resource to own. Stateless functions do not need a factory.

Order: load definitions → construct the backend and services → wire dependencies → initialize the realm → expose the public API. Discover dependencies that load later through appropriate engine events or explicit registration, not a one-time check for a global during include.

If a required subsystem fails, stop and roll back initialization. An optional integration may remain unavailable if it reports a clear reason. Never continue with a partially initialized core.

Arbitrary hot reloads are not guaranteed to work. During development, explicitly stop and dispose of the old instance, then perform a controlled reload or reload the map. AutoRefresh must not silently create a second runtime. A repeated bootstrap must detect the previous instance and either shut it down cleanly or require a restart.

## 6. State Ownership

| State | Sole owner |
| --- | --- |
| Native handles, native capability mapping | Backend |
| Local startup, shutdown, and session generation | Client session |
| Raw tracking data and freshness of device samples | Tracking |
| Playspace origin and recentering | Origin controller |
| Logical buttons and pending releases | Input |
| Stereo RT and render passes | Renderer |
| Visual hand and weapon transforms | Weapon solver |
| Avatar models and bone callbacks | Avatar |
| Server-side VR membership and session identifiers | Server sessions |
| Validated gameplay poses | Server replication |
| Held entities and physics ownership | Server pickup |
| Cursor, focus, and UI input capture | UI coordinator |

Do not introduce another shared, mutable `g_VR` table. Expose only the `vrmod` facade, not the internal services. If a third-party consumer needs specific legacy `g_VR` fields, provide a narrow compatibility layer with targeted tests. Keep a single source of truth for the underlying state.

## 7. Lifecycle

Manage three separate lifecycles rather than a single Start/Exit pair:

1. Addon runtime: realm-specific services and long-lived registrations.
2. Local VR session: headset (HMD), input, rendering, and local resources.
3. Remote and server-side presence: separate state for each networked player.

Local session states: `stopped → starting → running → stopping → stopped`. If startup fails, roll back and return to `stopped` with `lastError` intact. Do not leave the session partially active. A repeated start returns a clear result, and a repeated stop is safe.

Each startup step registers cleanup as soon as it acquires a resource. Rollback and shutdown run cleanup handlers in reverse order, record errors, and continue even if a handler fails. An operation that fails partway through must release any resources it has not yet handed over to the scope.

The `scope` stores cleanup callbacks. It is not a general-purpose resource framework and cannot release resources for which the engine provides no release API. Name and reuse RTs and materials across a bounded set of configurations. Do not generate an unlimited number of names with `SysTime`.

Tie every timer and asynchronous callback to a session generation. Callbacks from an earlier session do nothing after a stop or restart. Include the owner in timer names. Cleanup removes only the owner's hooks, callbacks, and models.

Release input actions, held interactions, and cursor focus before exiting. Local cleanup does not wait for a network acknowledgment. A remote player leaving must not stop the local session.

Request server membership asynchronously. The local renderer continues while waiting for a response, but gameplay requests are prohibited until the server acknowledges membership. If the server denies multiplayer VR, stop the local session and report the reason. Offline and single-player modes also have a server realm and must enforce server authorization.

## 8. Backend and Error Handling

The minimum backend contract covers probing and capability discovery, initialization and shutdown, display information, pose and action sampling, texture registration and submission, and haptics. Choose the exact names during implementation. Use one small adapter rather than a set of abstract classes.

The backend normalizes native return values and Lua errors. Public operations return `ok, valueOrError`. An error includes a stable `code` and diagnostic context. Do not represent the same expected failure with a mix of `nil`, `false`, strings, and exceptions. Never report success to hide a programming error.

Negotiate capabilities separately from the version number. Check for a known contract, the required exports, and explicitly declared capabilities. A higher version number alone does not make an unknown module compatible. Optional wrappers do not implement missing native features.

Lua `pcall/xpcall` cannot protect against native crashes or indefinite waits inside the native module. These require C++ fixes, timeouts where possible, and in-engine testing.

## 9. Tracking and the Frame Pipeline

Keep four representations separate: the raw runtime pose, the world-space tracking pose, the visual pose after inverse kinematics (IK) or weapon adjustments, and the gameplay pose accepted by the server. None may overwrite another.

The pose contract specifies the coordinate space, units, sample sequence number and time, and validity. Convert native measurements in meters to Source units in one place. The server must not treat the client's clock as authoritative.

Invalidate a device's pose when the device disappears. Never keep its last valid pose indefinitely. The visual layer may briefly hold the last pose, but that must never extend gameplay eligibility. Full-body tracking (FBT) requires fresh samples from all required devices, not just entries in a table.

One coordinator sets the frame order: tracking → logical input → transforms → visual state → stereo rendering. The engine calls `CreateMove` at its own rate. It reads a consistent, up-to-date sample without assuming that render frames and simulation ticks coincide.

Use the verified backend contract and measurements to establish the order of native waits, submission, and rendering. This order affects latency and GPU synchronization. Do not change it just to simplify a diagram.

Both eyes use consistent frame state. Avoid repeating IK and other expensive calculations unnecessarily. Document tables borrowed from the native module as such and copy them only at boundaries that require a snapshot. Do not deep-copy every frame.

## 10. Input and User Interfaces

Input flow: physical controls and runtime actions → mapping → logical actions → context arbitration → gameplay and commands. Menus, locomotion, and weapons must not each read inconsistent snapshots of raw input.

Combine all buttons mapped to the same action. Releasing one button must not release the action while another is still held. Process releases even after a focus or context change. Release all actions on shutdown, a control scheme change, device disconnection, or an error.

Separate held state from press and release events. Consumers must know whether they are reading a snapshot or consuming an event. This prevents repeated use or teleport actions when rendering and simulation run at different rates.

One component owns the cursor and input focus, with explicit modes for the world, menus, and text input. Input routing must prevent an unintended shot through an open menu. Native or OS-level keyboard injection is not required in the core.

The UI displays state and submits commands for validation. The NxRP presentation layer follows the `ui-ux` skill. The core UI must not acquire an implicit dependency on Nx controls.

## 11. Networking and Server Security

Version the addon release, public API, wire protocol, storage schema, and native contract separately. Changing one version number does not replace compatibility checks for the others.

The handshake negotiates the protocol and features. The server then issues a session identifier. Starting a new session invalidates packets from the previous one. The identifier is neither a secret nor proof that the player has a headset. Reject incompatible clients before gameplay starts and explain why.

Use unreliable delivery for the pose stream, with limits on payload size and frequency. Use reliable delivery as needed for session start and end, authoritative transitions, and snapshots. Define how sequence numbers wrap around. Late or duplicate packets must not roll state back.

Validate the following on every incoming request:

- The actual sender, session membership, and whether the current session state permits the request.
- Message length and schema, finite numeric values, allowed enum values, and ranges.
- Rate, overall budget, and freshness. A malformed payload must not trigger unbounded allocation.
- Head and hand positions relative to the server-authoritative body, maximum speed, and reach.
- Whether the player is alive, plus any weapon, vehicle, ownership, CPPI, and gamemode permission checks relevant to the action.
- Server-side traces, hull checks, and obstacles where the mechanic requires them.

The client sends intent and a bounded set of observations. It does not dictate final damage, ammunition, prices, arbitrary class names, or which positions are allowed. Pose validation limits abuse but cannot prove that the user physically made the reported movements.

For pickup, validate the initial grip, movement while held, and release. For teleportation, check the destination hull, surface, route, distance, and permissions. A client-side `IsInWorld` check on the muzzle alone cannot authorize a shot through a wall.

Use interest management for pose relay. Send a baseline snapshot when an observer enters the area of interest and clear stale visual state when they leave. Rate-limit resynchronization. An entity that is invalid when a player first joins must not cause permanent loss of presence. Recover from session state rather than relying on spawn order.

Gameplay checks fail closed. Neither rate limiting nor VR membership replaces authorization. Namespace network registrations, for example `vrmod2_*`. Do not register `net.Receive` handlers again on every local start.

## 12. Rendering, Avatars, and Weapons

Give the stereo pipeline a single owner and define extension points before and after specific passes. Direct calls determine the order of core stages. Do not rely on hook IDs to imply execution order.

On a Lua error, rendering code restores the state it changed and closes any scopes it opened. Error handling must leave blending, depth, and stencil state intact. It cannot guarantee recovery from arbitrary state corruption caused by third-party native code.

The avatar subsystem records the IDs of its bone callbacks and removes only those callbacks. Changing the model invalidates measurements and caches. FBT is a mode of the same avatar coordinator, not a second independent owner of the same bones.

Use one weapon solver: model and profile → one- or two-handed pose → visual muzzle transform. Integrations supply parameters and constraints without installing competing pre-render hooks. The cache key must account for the model and relevant attachment or configuration changes, not just the class name.

Override a console variable only when there is a demonstrated need. Record its original value and undo only the addon's own change. If the user or another system has since changed the value, do not overwrite it with the old snapshot. Report conflicts through diagnostics instead of reapplying the override every frame.

## 13. Settings and Persistence

Keep client preferences, server policy, calibration and profile data, and bindings separate. Client settings cannot increase the pickup reach or damage allowed by the server.

Every saved configuration has a schema version, defaults, and range checks. Older code must not overwrite an unfamiliar newer schema. Back up the configuration before migration. A failed write must leave the last working configuration intact. Do not assume `file.Rename` is atomic without verifying how the engine and filesystem behave.

Generated bindings and user edits have different owners. Migrations must be idempotent and add missing mappings without resetting everything to defaults. A destructive reset requires an explicit request. JSON configuration must not execute Lua.

## 14. API and Integrations

The `vrmod` facade exposes only start, stop, status, capabilities, documented pose getters, and registration for the required extension points. The public API distinguishes local sessions from remote presence, raw poses from visual and gameplay poses, and the client realm from the server realm.

Use unambiguous, namespaced events in the new API, such as `VRMod2_LocalStarted` and `VRMod2_PlayerJoined`. If needed, a legacy adapter preserves the original semantics of `VRMod_Start/Exit`. Add compatibility for confirmed consumers rather than copying all globals and detours from historical forks.

Use direct calls for mandatory internal steps. Reserve hooks for external notifications and explicitly documented points where a consumer can veto an action. Define exactly what `nil/false/true` mean at each veto point. Security must not depend on the order of third-party hooks.

Each integration defines how to detect, attach, detach, and clean up its dependencies and which API it supports. An unavailable optional addon must not break the core. Activate only one suitable adapter per vehicle session. The server-side NxRP adapter checks permissions through the gamemode's existing mechanisms.

Read the implementation and verify the load order before using shared project utilities. Do not make `misc_addons` a hidden requirement of the portable core. If an integration requires those helpers, declare that dependency explicitly. Do not duplicate the library or include postinit manually.

## 15. Maintenance and Diagnostics

The file path and status output should identify which subsystem owns a problem without forcing a maintainer to trace a dozen hooks.

- Document each boundary's contract: realm, ownership, units, expected errors, and lifecycle.
- Explain reasons and constraints in comments rather than restating the Lua code.
- Avoid names like `misc`, `helpers2`, and `fix_final`, numbered directories, and functions with a dozen boolean flags.
- Introduce an abstraction or helper only for actual repetition or a clearly separate responsibility.
- Do not impose an arbitrary line limit. Separate mixed responsibilities rather than splitting a cohesive function to meet a metric.
- When borrowing code, record its source path, revision, license, and intentional changes in the notices or change history.
- Update architectural decisions and limitations in this document alongside the implementation. Do not maintain duplicate manuals.

The status command reports local, session, native, and protocol state, the last error, and unavailable integrations. Keep bounded counters for rejected packets and frame timing. Rate-limit logs, avoid continuous per-frame messages, and do not record personal data by default. Production code must not install global detours for `hook.Call`, `net`, or `debug.sethook`.

## 16. Testing and Acceptance Criteria

Run the standalone tests in `tests/unit/` with `lua52` from the repository root. Keep in-engine scenarios separate in `tests/engine/`. Do not claim that standard Lua has validated engine-only GLua syntax. Mocks cannot verify rendering, native interoperability, physics, or sound.

Required test coverage:

- Loader: realm isolation, load order, server and non-VR client startup without a DLL, and repeated bootstrap.
- Session: repeated start and stop, failure at each startup step, cleanup errors, stale timers, and remote exit.
- Input: multiple sources for one action, focus and driving-state changes, releasing all actions, and different render and tick rates.
- Tracking: coordinate transforms, stale poses, device loss, and FBT recovery.
- Protocol: schema and version mismatches, finite-value checks, limits, replay, sequence wraparound, reconnects, and resynchronization.
- Gameplay: permission denials, walls and reach, pickup ownership and cleanup, teleport destination hulls, and invalid weapons or muzzle positions.
- Storage: old, new, and corrupt schemas, failed writes, repeated migrations, and preservation of custom bindings.
- In-game lifecycle: death, respawn, model changes, vehicles, disconnection, and full updates.
- Native module: build and ABI smoke tests, repeated initialization and shutdown, texture sharing failures, tracking loss, and bounded waits.
- Performance: frame time, allocations, and network fan-out under a defined load, not just average FPS.

Define acceptance criteria for each feature before implementing it. A change is complete when the implementation and relevant checks are in place, any affected contract is up to date, and untested scenarios are explicitly listed. Run live tests in a controlled environment, not on a public server.

## 17. Implementation Phases

After running the relevant checks, record each completed milestone in a separate Git commit before moving on to the next one. Include only changes that belong to that milestone and explicitly list known limitations and untested hardware scenarios. This is a standing project rule requested by the user. See `.kilo/skills/vrmod-development/SKILL.md` for the detailed procedure. The rule does not authorize pushing commits or rewriting history.

### Phase A. Minimal Scaffold

Build a single entry point, manifest, bootstrap, API facade, version and configuration definitions, cleanup scope, session management, and diagnostics. Do not import Catse's entire source tree or create empty feature modules.

Acceptance criteria: the server and client load without the native module, the status clearly reports when the backend is unavailable, and a fake backend supports testing rollback and repeated start/stop cycles. Enable the fake backend explicitly for tests and development only. It must never serve as a silent production fallback.

### Phase B. End-to-End VR Session

Integrate a verified OpenVR adapter, tracking that checks pose validity, the playspace origin, basic input, and a stereo renderer. Correct and document the native contract in parallel. Do not accept unverified DLLs.

Acceptance criteria: complete a controlled VR session, re-enter VR, handle tracking loss, exit cleanly, and restore settings. Do not port complex weapons or physics until these checks pass.

### Phase C. Multiplayer Foundation

Implement the handshake, server sessions, a bounded pose codec, validation, interpolation, baseline snapshots, resynchronization, and interest management. Then add an avatar system that cleans up only its own resources.

Acceptance criteria: non-VR and VR clients coexist, stale and invalid packets are rejected, remote lifecycle changes do not disrupt the local session, and remote visuals recover after a full update.

### Phase D. Core Gameplay

Implement one locomotion controller, safe door and pickup interactions, basic SWEP profiles, and NxRP permission checks. Enable teleportation only after implementing dedicated server-side validation. Do not copy the old `SetPos` receiver.

Acceptance criteria: verify ownership, reach, obstacles, state transitions, and cleanup. The VR channel must not bypass gameplay rules.

### Phase E. Selected Extensions

Add calibration and presets, a control remapping wizard, foregrip support, the required vehicle and SWEP adapters, UI, and FBT. Implement and verify each extension separately.

Physical reloading, melee, climbing, and a physics-based avatar remain separate tasks. Each needs its own server contract and threat model. Do not bundle them together just to match Pescorr's feature set.

## 18. Managing Architectural Complexity

Before adding a subsystem, answer these questions:

1. What specific problem does it solve today?
2. Who owns its state and resources?
3. Who may call it, and from which realm?
4. What happens on failure, shutdown, reconnection, or a repeated call?
5. How can we test it without a headset, and what must we verify in the game?
6. Can we simplify it without sacrificing correctness?

If a single feature needs a container, a registry, a factory hierarchy, and its own event bus, simplify the design first. Reliability comes from explicit contracts, clear ownership, and verification, not the number of architectural layers.

## 19. Phases A and B: Initial Implementation

The initial implementation added an explicit manifest and bootstrap, a public facade, configuration and version definitions, scoped cleanup, a local session, a legacy OpenVR adapter, tracking and origin management, basic SteamVR bindings and logical input, and a stereo renderer. At this stage, the server realm loaded only the shared definitions and facade. It did not require the native module.

Version 0.1 was a **local rendering preview** without a handshake, networked poses, avatar IK, locomotion, or gameplay interactions. Section 20 covers the addition of standard movement in 0.2. That change did not complete phases C or D. The preview suppresses desktop button input and does not translate VR actions into `+attack` or `+use`. Until the server implements gameplay membership, the compatibility function `vrmod.IsPlayerInVR` returns `false` in both realms for the existing NxRP SprintLimiter. Use `vrmod.IsActive()` to check local activity.

### Commands

- `vrmod2_probe`: load and check native exports without calling native Init.
- `vrmod2_start`: start the local preview.
- `vrmod2_stop`: stop the preview. Repeated calls are safe.
- `vrmod2_recenter`: align the HMD's horizontal position and heading with the player.
- `vrmod2_status`: print the current state, errors, tracking information, and render counters.
- `F8` or the controller's exit action: emergency exit. The controller action works even when the game window is not focused.

`vrmod2_scale` and `vrmod2_resolution` take effect on the next start. `vrmod2_nearz`, `vrmod2_mirror`, and `vrmod2_markers` control the current display. The initial preview capped each eye at 2048 pixels per axis. The viewport uses the actual dimensions of the allocated RT, which Source may round. The cap was a precaution, not an optimal setting for every headset. Section 24 describes its replacement.

### Native Backend Limitations

The Windows x64 module tested in-game reported version 21, SHA-256 `38795D7CA9A25ECD34BBBB557ACDBB3CA947B241DBFA6E554CA6B54C8EFA4155`. It matched the supplied reference binary. That does not establish that the current version 23 source can reproduce the binary. No other platforms or binaries were tested in-game.

The legacy API requires a new texture for each initialization/shutdown cycle and cannot register an existing RT. The addon therefore allows at most **four texture sharing attempts per client Lua realm lifetime**, including failed attempts. The attempt counter survives controlled addon reloads. A new realm gets its own namespace to avoid picking up an old cached RT. Once the budget is exhausted, Garry's Mod must restart. Supporting unlimited restarts with bounded memory requires a native API change, not a Lua workaround.

If a sharing error leaves it unclear whether the texture hook fired, the backend reports that a restart is required. There is no proof that `Shutdown` disarms the hook. Native waits and GPU busy-waits have no guaranteed timeout, and Lua cannot resolve a hang inside the DLL. These remain limitations of the native module, not reliability guarantees.

Before calling `GetPoses` again, clear the outer table returned by the previous call. The module repopulates valid entries, so lost devices no longer leave stale keys. This fixes stale entries on the tested path but does not replace fixes to the native error and validity API. Losing the HMD clears the image and releases input. The session ends if the HMD remains unavailable for five seconds.

### Verification and Maintenance

Run the standalone suites from the repository root:

```text
lua52 tests/unit/session_test.lua
lua52 tests/unit/actions_test.lua
lua52 tests/unit/pipeline_test.lua
lua52 tests/unit/renderer_test.lua
lua52 tests/unit/runtime_test.lua
```

In-game tests covered client and server loading, the absence of a native module load on the server, startup, shutdown, restart, the HMD and both controllers, both eye passes, recentering, and removal of session hooks. The desktop mirror confirmed image output, not headset comfort or calibration. The brief pose loss and recovery test injected empty samples at the backend boundary rather than physically disconnecting devices.

A disposed facade rejects calls that modify state. The native session has a single owner, and a failed Shutdown retains ownership until the process restarts. Restarting or unloading inside an active render callback is prohibited. Stop may invalidate a session, but the current RT stack must unwind before the renderer becomes idle. In-game tests also confirmed that a stale facade could not modify a new running instance and that rejecting a disposal request during a session transition notification did not prevent cleanup.

After a user reported flicker, the missing `return true` was restored in the outer RenderScene callback. The renderer now owns the scene and draws the desktop mirror itself, avoiding a third, ordinary world pass. Both eye passes explicitly disable engine postprocessing and bloomtone. As in Catse's original implementation, the preview sets `gmod_mcore_test=0`. The renderer waits for the command to take effect. Cleanup restores the original value even if the override is still queued. These fixes address specific pipeline differences. Neither standalone tests nor a single mirror screenshot can establish that flicker in the headset is gone.

Investigation of a SteamVR screenshot crash found submitted UVs outside `[0,1]`, followed by a compositor crash during texture creation. The initial fix moved projection asymmetry into `RenderView.offcenter` and mapped the UVs to the two exact halves of the atlas. The backend also rejects unsafe bounds. Mathematical checks and the offscreen engine fixture `tests/engine/projection_probe.lua` verify optical equivalence without starting VR. They do not confirm that a SteamVR screenshot succeeded after runtime recovery. Section 22 describes the later replacement for offcenter rendering.

For listen-server development, run `tests/engine/load_from_disk.lua` explicitly. It compiles local Lua files in a scoped environment without replacing the global `include` function. This works around a confirmed cache issue with mounted GMAs: `file.Read` sees the new file while the ordinary `include` still executes an old chunk. The fixture is not part of autorun and does not ship as a production loader. See `.kilo/skills/vrmod-development/SKILL.md` for the verified procedure and native module pitfalls.

## 20. Basic Locomotion (0.2)

At the user's request, standard movement was implemented as a separate milestone before the addon had its own pose networking. Movement uses standard CUserCmd commands. The server and gamemode still control speed, acceleration, collisions, and whether the player can jump. This implementation does not call `SetPos`, force velocity, enable client-side noclip, or grant VR membership.

- Left stick: smooth analog movement relative to the HMD's horizontal heading. Diagonal input magnitude is capped at 1.
- Right stick X: smooth turning. Positive X turns right. `vrmod2_turn_rate` sets the speed, which defaults to 90 degrees per second.
- `vrmod2_deadzone` defaults to 0.15. Walking uses a radial deadzone and turning uses a one-dimensional deadzone.
- The A button on the right Touch, Index, or Cosmos controller sends a standard `IN_JUMP`. On Vive and WMR, click the right trackpad instead.
- At full stick deflection, movement speed is the lower of the player's `GetWalkSpeed()` and `GetMaxSpeed()`. Server settings do not change.
- The origin rotates around the current HMD position rather than the player's feet. Rebasing tracking preserves the original sample time. Turning uses the tick interval. Duplicate and zero-numbered commands do not apply another turn.
- Input cannot move the player if the window loses focus, GameUI is open, the cursor is visible, the HMD sample is stale, the player is dead or frozen, or the movement type is unsupported. Losing left-hand tracking stops walking. Losing right-hand tracking stops turning and jumping.
- Only standard `MOVETYPE_WALK` is supported. There are no vehicle or noclip adapters. Room-scale body following and collision handling, sprinting, teleportation, weapons, and interactions remain separate tasks.

Check the input context both when sampling and in CreateMove. The logical input subsystem owns independent axis snapshots. Consumers do not retain borrowed native tables. Exiting clears axis and button state, removes only the session's own CreateMove hook, and resets command deduplication.

Bindings v2 adds an eighth action, `boolean_jump`. Migration preserves the v1 files and other custom mappings while deliberately assigning the selected A button or trackpad click to jump, as requested. It does not overwrite valid existing v2 files or silently reset invalid legacy configurations. New defaults leave joystick deadzone handling to the locomotion code. Migration preserves custom deadzones.

Additional tests:

```text
lua52 tests/unit/input_axes_test.lua
lua52 tests/unit/locomotion_test.lua
lua52 tests/unit/locomotion_integration_test.lua
```

The math tests and mocked CreateMove calls cannot verify a physical A button press or the comfort of smooth turning in the headset. The in-game results for the native manifest and actions, command masks, and server-side movement are recorded separately below.

The live session on October 24, 2026 verified that 0.2 loaded on both client and server, the server did not load the native module, VR started successfully, and the HMD and both hands were tracked. It also confirmed eight native actions including boolean jump, and the right A binding on Touch. `vrclient_gmod.txt` confirmed that SetActionManifest used bindings v2. During a three-second window, the server received 200 nonzero commands. The movement vector peaked at about 180 units/sec with walk and maximum speed both set to 180. The body moved about 525 units. No attack, use, or jump commands appeared during that window. The test did not verify a physical A button press or turning comfort. All eight standalone suites passed.

## 21. Culling Frustum Fix (0.2.1)

On November 6, 2026, a user reported that the two eyes showed different geometry during head turns. The fix replaced the narrow symmetric frustum underlying the offcenter projection. The old image was mathematically consistent with the headset matrices, but some rays extended beyond the nominal `fov/aspect` used by parts of Source's visibility and culling code.

Version 0.2.1 set the base tangent-space half-extents to `(1+abs(P13))/P11` and `(1+abs(P23))/P22`. Offcenter selected the original asymmetric frustum inside this symmetric envelope, preserving its normalized device coordinates (NDC) and optical bounds. All normalized edges fell within `[0,1]`. Submission UVs, eye offsets, near and far planes, and viewport dimensions stayed unchanged, preserving the atlas bounds used to protect screenshot capture.

The engine fixture also checks the projection with a nonzero x coordinate for the right viewport. An offscreen A/B/A test using fixed matrices and a fixed position produced consistent results on repeated renders of the old view. The envelope view differed, including behind windows. This did not verify every areaportal or what the user perceived in the headset. The fix left `r_novis`, occlusion, and portal settings unchanged. The VRMod development skill describes further diagnostics.

All eight standalone suites passed. In a live 0.2.1 session, `render.GetViewSetup(true)` confirmed both eye viewports: x=0/2048, size 2048x2048, base FOV 108, aspect ratio approximately 0.963753, and a bounded offcenter window. The default `GetViewSetup()` returns the player view and cannot verify nested eye views. VR was left running after loading the update. The diagnostic hooks were removed and the VIS and occlusion settings preserved.

## 22. Portal Entity Culling Fix (0.2.2)

A follow-up test with two `prop_door_rotating` entities showed that widening the nominal frustum was not enough. In the GMod build tested, even a bounded `ViewData.offcenter` excluded the doors from the draw list when viewed head-on. With the camera position and geometry fixed, the test compared yaw angles of -15/0/+15 degrees for both eyes. With offcenter enabled, neither door rendered head-on. Without offcenter, both rendered in every case. Switching between VIEW_MAIN and VIEW_MONITOR did not change the controlled result. Neither a temporary HMD-based CalcView nor `r_occlusion=0` fixed the problem.

Each eye now renders a symmetric overscan view without offcenter. OpenVR receives a bounded UV rectangle that selects the corresponding asymmetric projection. Converting the V bounds from tangent space to image space inverts the vertical axis. The Linux submission flip is applied separately. The desktop mirror uses the same optical crop. Tests verify matching final NDC, correct image orientation, UVs confined to each eye's half of the atlas, and a minimum of one texel per axis.

Version 0.2.2 retained the raw viewport cap of 2048 pixels per axis. On the tested configuration, the effective crop was about 1648x1716 per eye. This was a deliberate quality tradeoff to avoid silently increasing GPU memory use. PVS, occlusion, and portal controls remained unchanged. Neither `r_PortalTestEnts` nor sv_cheats was required. The fix does not draw doors manually. The engine fixtures use RenderOverride only to observe draw calls and restore the previous callback afterward.

After loading 0.2.2, the in-game probe recorded draw calls for both doors (1153/1154) in 29 of 29 eligible frames for each eye. Previously, there were no callbacks when looking straight at the doors. All eight standalone suites and the offscreen check of the final optical projection passed. Cleanup removed the diagnostic hooks, overrides, and saved probe data and restored the temporary cvar changes. SteamVR screenshot capture was not retested.

## 23. Mapenv Scene Observer (0.2.3)

NxRP mapenv creates and hides ordinary client-side models in `RenderScene.csprops`. The stereo scene owner returns `true`, so later observers of that hook may not run. In a live VR session, the observer did not run once in two seconds, leaving 46 of 94 nearby chunks unloaded.

The client adapter `integrations/cl_mapenv.lua` looks up the current observer on each call and passes it the HMD center before either eye renders. The composition root supplies the renderer with an optional scene update callback, so the renderer does not depend on NxRP or mapenv. The adapter does not recursively replay RenderScene, force DrawModel, or change the model pool, fade distances, or VIS. If mapenv or its observer is missing, the adapter does nothing. After the external callback, the renderer checks the session generation before accessing the RT. Exceptions trigger normal frame rollback. The adapter does not replace other RenderScene observers, including the NxRP Eye cache.

The live 0.2.3 test recorded 256 mapenv updates over 256 stereo frames. All 101 chunks within the current radius loaded. A temporary RenderOverride observer recorded 8809 left-eye and 8808 right-eye draw calls across 76 distinct mapenv models without drawing outside the engine callback. The original callbacks were restored. This verified streaming and engine draw calls, not image quality in the headset. All eight standalone suites passed. New renderer tests cover a missing adapter or HMD, observer replacement, update frequency, and both Stop and errors during the scene callback.

## 24. Crop-Compensated Density (0.2.4)

A report of low resolution exposed a preview limitation. SteamVR recommended 3056x3292 per eye, but the old 2048-pixel cap on the overscan envelope left only 1648x1716 after cropping. The addon imposed the limit, not the GPU. Sizing now starts from the usable image. For each axis, multiply the recommended dimension by `vrmod2_resolution` and the larger of the two eyes' optical extents. The FOV, UV bounds, and fix for offcenter culling are unchanged.

The 2048-pixel cap was replaced by the hardware limits reported by `render.MaxTextureWidth/Height`, a maximum atlas size of 16384x8192, and an explicit per-atlas budget, `vrmod2_max_megapixels` (default 32, range 4 to 128). If a request exceeds a limit, the renderer applies a common scale factor to both dimensions and sets `resolutionLimited`. Using `GetRenderTargetEx` with `RT_SIZE_LITERAL`, a separate depth buffer, and the original BGRA8888 format and flags (258) prevents implicit resizing to powers of two. The renderer rechecks the actual allocation. All starts still share four native texture sharing attempts per Lua realm lifetime, and the engine retains earlier RTs. The pixel budget does not cap total process VRAM usage.

In-game, 0.2.4 allocated exactly 7596x3928 and submitted 3056x3292 per eye at resolution=1 without hitting the budget. The atlas contained about 29.84 million pixels, 3.56 times the previous pixel count, and used 113.82 MiB for color alone. Depth and earlier allocations consumed additional memory. None of the 15 sampled left-eye RGB values changed after the right-eye pass. Shared texture submission worked on the installed v21 module. The test did not measure headset image quality or GPU timing. All eight standalone suites passed, including new regression tests for cropped image density, scaling, hardware and pixel limits, and actual allocations exceeding the budget.

`vrmod2_resolution > 1` now increases sample density for supersampling if the pixel budget allows it. For example, a multiplier of 1.25 requires about 47 million pixels at the tested SteamVR recommendation. This does not add MSAA. Desktop MSAA was already set to 8, but the Lua allocator exposes no sample count, and the shared texture path has no separate multisample resolve step. The built-in Engine_Post AA filter remains disabled because it may apply color correction implicitly. FXAA, SMAA, or native MSAA with a resolve step require separate work. Increasing resolution alone is not guaranteed to eliminate all shimmer.

## 25. NxRP Analog Movement Limits

Movement felt restricted to discrete directions because of the shared `gamemode/modules/fixes/sh_nosidesprint.lua` in the separate DarkRP repository, not because the VR pipeline lost floating-point precision. SetupMove/SprintLimiter replaced each nonzero component with a fixed speed. In a live reproduction, (12.5, 37.5) became (247.49, 101.82). The limiter now uses min/max/Clamp to reduce only components that exceed their limits. The existing forward, backward, sideways, and diagonal caps and the legacy VR membership check remain in place. `IsPlayerInVR` does not grant unwarranted permissions. The movement rules are still direction-dependent: high input values can be capped independently on each axis.

The 156 standalone checks in DarkRP's `tests/sprint_limiter_test.lua` cover both realms, fractional axis values around a circle, stick deflection magnitude, maximum keyboard speeds, and exemptions. The VR integration suite now traces fractional X/Y values around circles of three radii from action snapshots to CUserCmd. The corrected handler was loaded separately on the client and server. Both preserved the test input (12.5, 37.5) with mock MoveData. This did not verify physical controls or movement prediction. VR 0.2.4 kept running without a restart or another texture sharing attempt. The fix did not change production VR code. The DarkRP fix and test are in commit `76f3921b` in the gamemode repository.

## 26. Multiplayer Presentation (0.3.0)

In the first phase C milestone, a client can subscribe to other players' poses without starting VR or loading the native module. A client running VR publishes head and hand poses by default. `vrmod2_share_poses 0` stops publication without interrupting observation or local VR. The local session continues if the server does not support the protocol or does not acknowledge the subscription. `vrmod2_status` reports network state in both realms. The legacy `IsPlayerInVR` behavior is unchanged: subscribing and publishing grant no gameplay permissions, and networked poses do not affect collisions, weapons, or movement.

Protocol 1 uses a reliable handshake and heartbeat every 2 seconds, an 8-second subscription lease, a server-issued publishing token, and a client request revision. Pose uploads and full snapshots for observers use unreliable delivery at up to 10 Hz. The server binds the token to the actual sender and rate-limits uploads before decoding. It checks the exact message length, sequence numbers including wraparound, value ranges, changes in pose offsets between samples, and player state. Positions are offsets from `GetPos()` in increments of 1/8 of a Source unit. Angles use 0.01° increments. A mask indicates missing tracking rather than a zero pose. Poses expire after 0.55 seconds on each side. A single lost packet does not require a resync request.

Each observer receives at most the 16 nearest actors within the potentially visible set (PVS) and a radius of 1536 units. Every snapshot is a new baseline that replaces the previous one. An empty snapshot clears the list on receipt. If it is lost, the entries expire instead. At render time, the client resolves the entity index again and checks the UserID. The token prevents interpolation across publishing sessions. Version 0.3.0 drew depth-tested, colored head and hand markers without changing the bones or base model. The runtime scope owns all handlers, so they are not registered again on each Start.

Live listen-server testing confirmed that a non-VR client could subscribe, switch to publishing when VR started, and send the server a fresh frame containing all three tracked poses. After a server-only reload, the client automatically resumed publishing without restarting VR. Turning publication off and back on also left VR running. In a live two-client test, the non-VR observer saw markers for the head and both hands. The user confirmed that the display recovered after an engine `full update`. The `lua52 tests/unit/presence_test.lua` suite uses mocks to verify the server, publisher, and observer path, including visibility changes, pose and session expiry, schema errors, and packet ordering. Performance under load remains untested. Avatar IK was not part of 0.3.0.

## 27. Remote Avatar IK (0.3.1)

The client-side coordinator in `avatar/cl_avatar.lua` applies interpolated network poses to a remote player's model through its own `BuildBonePositions` callback. The model must have valid ValveBiped neck and arm chains and an `eyes` attachment. Both shoulders stay in place while the hands reach toward the controllers within the limits of the bone lengths. Calibration against `eyes` preserves the headset's orientation. Neck length limits head displacement, which does not move the body. Hand orientation still follows the forearm rather than the controller's angles. Legs, fingers, weapons, the local model, the server, and the wire format are unchanged.

When a player leaves view, poses expire, or the model changes, VRMod2 removes only its own callback and invalidates the bone cache. It reinstalls the callback when the player reappears or the callback is lost. If IK cannot be applied, the markers remain visible. `vrmod2_remote_markers 1` shows the markers alongside IK, and the `network.avatars` status field counts active models. The `tests/engine/avatar_probe.lua` fixture uses synthetic targets on a temporary model to check real bone matrices. It verifies wrist position, reach limits, preservation of arm and neck lengths, head orientation, reattachment, and removal of only the owned callback. A screenshot from the second client showed the pose applied to the model's head and both arms. The user confirmed that IK recovered after an engine `full update` in a live two-client test. Movement smoothness was not tested separately.
