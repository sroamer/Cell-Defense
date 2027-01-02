# Immune Defense

A Godot 4 tower-defense stage inspired by the [reference image](art/screenshots/Gameplay_Visual_Reference.png). It uses a perspective camera, stylized lighting and materials, and original Blender-created 3D models. The artwork is an approximation of the reference, not a reconstruction of its original models. No plugins or third-party assets are required.

The imported `.glb` models for the cell markers, phagocyte, turrets, enemies, curved muscles, branching supporting tissue, vessel openings, and red blood cells are in `art/blender_models`. The Blender source is `art/blender_source/blood_vessel_models.blend`; each model is in its own collection, arranged in a grid for editing. This source directory is ignored by Godot's importer, so Blender is not required to open or run the game. The round vessels and continuous translucent placement cells are generated from the same curves used for gameplay. Smaller, darker background vessels are scenery, not enemy paths. Animated blood cells and connective tissue add depth to the background. Shaders are in `art/materials`, and the original vector card icons are in `art/icons`.

To regenerate the Blender assets, run `blender --background --factory-startup --python-exit-code 1 --python tools\blender_generate.py` from the project directory. This overwrites the generated `.glb` files and the `.blend` source, including manual edits. The script exports each model at its local origin before arranging the Blender source for inspection.

Each defender has its own attack sound: a laser zap, phagocyte chewing, and a snow-step crunch for the freeze tower. The sounds are synthesized originals in `art/sounds`; regenerate them with `python tools\generate_sounds.py`.

## Screenshots

**Choose your role:** start as the Defender or the Attacker.

![Start page offering the Defender and Attacker roles](art/screenshots/Immune-Defense.Screenshot-2.png)

**Defender stage, wave 6:** lasers and freeze towers on the branching blood vessel hold back viruses, bacteria, parasites and fungi.

![Defender gameplay with towers and invaders on the blood vessel](art/screenshots/Immune-Defense.Screenshot-1.png)

**Attacker strategy planner:** before the battle, pick when, what, how many and where to spawn automatically.

![Attacker strategy planner with icon buttons for building auto-spawn rules](art/screenshots/Immune-Defense.Strategy.png)

## Run and play

### In a web browser

Players only need a link, not Godot. To build and publish (requires Docker, plus the Godot 4.7.2 web export templates, installed from **Editor → Manage Export Templates**):

```powershell
powershell -ExecutionPolicy Bypass -File .\deploy\publish.ps1
```

This exports to `build/web` and serves it from an nginx container named `immune-defense-web`, which restarts with Docker.

- On the same PC, open `http://localhost:8060`.
- From other devices on your network, open `https://<your-PC-IP>:8443` and accept the self-signed certificate warning. Browsers require HTTPS there; plain HTTP will not start the game. Windows Firewall must allow the connection, and you should run the script again if your IP changes.
- A public internet link additionally needs a host or tunnel with a trusted certificate.

Re-run the script after changing the game. Browsers use Godot's Compatibility renderer, so a color correction keeps the stage close to the desktop look; glow and ambient occlusion may differ.

### In Godot

Import `project.godot` in Godot 4.7, wait for the `.glb` files to import, and press F5. The desktop project uses Forward+ for glow and ambient occlusion; Godot may fall back to Compatibility on unsupported hardware, with a different appearance.

The start page offers two roles: **Defender** (click or **D**) or **Attacker** (click or **A**). After victory or defeat, choose **Play Again** to keep the role or **Main Menu** to change it. **Esc** returns to the menu before the battle starts.

### Defender

Choose a defender with the bottom cards or keys **1–3**, then click or tap an empty glowing square to deploy it. Mouse hover turns a pad green when it can be used or red when there is insufficient energy. You start with 400 energy and can hold up to 800: rewards earned while full are lost, so spend them on more defenders. Placing the first defender starts the game, or use **Space** or the start card to begin immediately.

To reposition a defender without paying again, click its occupied pad and then an empty pad. Click the same pad again or press **Esc** to cancel. Otherwise, **Esc** pauses or resumes.

Stop ten waves before vessel HP reaches zero. Invaders escape by travelling off either screen edge; both escape routes damage the same HP pool. They choose among six routes, and the visible playable branches have placement cells. The large right-hand muscle spawns invaders from wave 1, the inner muscle joins from wave 2, and the smaller right-hand muscle joins from wave 3. From wave 3 onward, each smaller muscle accounts for 12% of spawns. The joined supporting tissue at the left edge is decorative and does not spawn enemies. Place defenders near the entry muscles and both edges. Defeating invaders earns a little energy for more defenders: Virus 2, Bacteria 3, Shield 4, Parasite 7, Fungi 8.

Each wave sends a larger, faster-arriving swarm:

| Wave | New threat |
| --- | --- |
| 1–2 | Viruses, joined by bacteria in wave 2 |
| 3–4 | Shields, plus parasites that destroy phagocytes |
| 5 | Fungi that jam lasers and freeze towers; parasites arrive earlier in the wave, fungi later |
| 6–10 | Fungi and parasites attack together in pairs, with more pairs each wave |

A shield gives germs cover: lasers and freeze towers must fire on a shield in range before anything else. It does not harm defenders, and phagocytes are not distracted by it.

Shields, parasites and fungi cost 12 HP when they escape; other germs cost 8. Phagocytes swallow a nearby germ in one bite, then stop for 3 seconds to digest it (fungi: 3 bites and 5 seconds). Lasers fire rapidly but overheat after 15 hits and cool down for 2 seconds, and freeze towers slow targets. Every eight seconds the muscles contract together: they briefly push invaders backward and halve their movement speed, including those spawning during the pulse. Freeze and pulse resistance stack.

The vessels gently pulsate and the muscle stretches and contracts, with a stronger contraction and ring on each pulse. Phagocytes pull prey into a membrane and swallow it; turrets aim and emit beams. Enemies bob, rotate, react to hits, and display health and freeze effects. The pulse is an arcade mechanic rather than a physiological simulation.

### Attacker

You start with 3000 credits against an AI defender. Before the battle, the strategy planner lets you set up automatic spawning. Press **Space** or **START** to begin. At any time you can also choose an invader with the cards or keys **1–5** and click or tap a muscle to spawn it there; the muscle under the mouse is highlighted. To spawn by hand before the battle, close the planner first with **Tab**, **Esc** or **CLOSE**. **Tab** or the **STRATEGY** button reopens it until the battle starts.

#### Strategy rules

Pick one icon in each row and press **+ ADD RULE** (up to 6 rules). Rules with the same trigger run side by side, and you keep your rules when you play again.

| Row | Choices |
| --- | --- |
| When | Battle start; every 10 seconds; after each muscle pulse; each time the field is clear; after an escape; when fungi jam a weapon |
| What | Any of the five invaders |
| How many | 1, 3, 4 or 5 in a row |
| Where | Big, Inner or Right muscle, or all muscles at once (each sends the full row, so it costs three times as much) |

Every auto-spawned invader is paid for from your credits. A row stops when you can no longer afford it.

#### Invaders

| Invader | Cost | Trait |
| --- | --- | --- |
| Virus | 60 | Cheap swarm |
| Bacteria | 90 | Very fast |
| Shield | 150 | Draws laser and freeze fire, covering the germs around it |
| Parasite | 220 | Destroys nearby phagocytes, which cannot engulf it; takes 6 laser hits or 12 freeze hits to kill (mixed hits add up), and freeze still slows it |
| Fungi | 250 | Jams a nearby laser or freeze tower for 3–5 seconds; a phagocyte needs 3 bites to swallow it |

Each escape adds a 1000 credit bonus, and three escapes win. You lose when no invaders are on the field and you cannot afford a Virus (60). The AI earns energy from kills, and over time while invaders are on the field, under the same 500 limit. It starts with seven defenders, builds more, and favors lasers against parasites and phagocytes against fungi. Combining rules and invader types works much better than repeating one expensive type.

## Online matches

Online 1v1 (attacker against defender) is available when the game is opened through the [Stiray](../Immune-Platform/README.md) platform, at `/games/immune-defense/` on the platform's address. The direct `:8060` link stays solo.

Create a room under either role, or join a listed room. Both players set up and press **READY**; a 6 second countdown then starts the battle. Both can keep adding units and towers with the credits they have. There is no AI defender and no pause: the defender starts with 500 energy (cap 800), and the attacker keeps the 3000 credits, +1000 per escape and three-escape win rule. A rematch returns to setup once both accept.

The defender's game simulates the battle and streams it to the attacker, so keep its tab visible. Rooms are managed by the platform; see its README for limits.

## Automated check

After importing the project, run `godot --headless --path . --script res://tests/game_test.gd` using your Godot 4.7 executable. The checks include role selection, attacker rules, every pad's selection, relocation, all routes and exits, engulfing and turret combat, pulse behavior, and three randomized ten-wave playthroughs.

`tests/online_test.gd` plays a full online match between two game instances (join, ready, countdown, battle, result, rematch, leave). It needs a running Stiray server and creates a Nakama guest. On Windows use `127.0.0.1` rather than `localhost`:

```powershell
$env:STIRAY_URL = 'http://127.0.0.1:8090'
godot --headless --path . --script res://tests/online_test.gd
```
