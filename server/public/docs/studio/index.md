# Meltiew Studio

Studio is where you build your own places: put blocks in the world, script them in **Luau**, draw a UI, test it and publish it for friends or everyone.

It lives in the app, in the **Studio** tab. It's made for a computer with a mouse and keyboard; it works on a phone too, just slower to use.

**Guides**

- [Scripting](scripting.md): scripts, events, players and characters, remotes, tweens, input
- [User interface](ui.md): ScreenGui, frames, buttons, layouts, rounded corners
- [Translations](strings.md): one place in every player's language
- [The .melt file](melt.md): what a place looks like on disk
- [Class reference](classes.md): every object, property, method and event

## Your first place

1. Open **Studio** and press **New place**. You get a baseplate, a spawn and an empty script.
2. Pick **Insert → Part**. It appears where the camera looks.
3. Drag the arrows to move it, switch to **Scale** or **Rotate** for the other handles, and set the color and material in **Properties**.
4. Open `ServerScriptService → Main` and write:

```lua
local part = workspace.Part
part.Touched:Connect(function()
	part.Color = Color3.fromHSV(math.random(), 0.6, 1)
end)
```

5. Press **Test** (F5). You play the place right on your device, alone; the Output panel shows what scripts printed. Leave the place from the menu to go back to editing.
6. Press **Publish**, pick who can play and save. Your place is now on your profile and in search.

## The editor

| Area | What it's for |
|---|---|
| Explorer (left) | The tree of everything in the place. Drag to reparent, right-click for more. |
| View (center) | The 3D world. Scripts you open get their own tabs here. |
| Output (bottom) | Prints, warnings and errors from scripts, and syntax errors while you type. |
| Properties (right) | Everything about the selected objects. Select several to edit them together. |

On a narrow screen, use **View** to show Explorer or Properties one at a time. Open Output separately when you need it. **Reset layout** restores the default panels.

Use **Edit → Arrange** to frame the selection, align the centers of two or more objects, or space three or more evenly along an axis.

Use **Insert → Quick Insert** (`Ctrl+K` or the toolbar **+**) to search by class or category. Choose a result with the arrow keys and press Enter to insert it.

### Camera and selection

| Do | How |
|---|---|
| Fly | Hold right mouse button + `W` `A` `S` `D`, `E` up, `Q` down, `Shift` faster |
| Look around | Hold right mouse button and move the mouse |
| Pan | Hold the middle mouse button |
| Zoom | Mouse wheel |
| Focus on the selection | `F` |
| Select | Click. `Ctrl` or `Shift` + click adds to the selection |
| Select a part inside a model | `Alt` + click (a plain click selects the whole model) |

### Shortcuts

| Key | Action |
|---|---|
| `1` `2` `3` `4` | Select, Move, Scale, Rotate tool |
| `Ctrl+Z` / `Ctrl+Y` | Undo / redo |
| `Ctrl+C` / `Ctrl+V` | Copy / paste (pastes next to the selection) |
| `Ctrl+D` | Duplicate |
| `Ctrl+G` | Group into a Model |
| `Delete` | Delete |
| `Ctrl+S` | Save |
| `F5` | Test |

**Snap** in the top bar sets the grid for moving and scaling (off, 0.25, 0.5, 1 or 2 studs). Rotation snaps to 15°.

**UI** in the top bar shows your ScreenGuis over the 3D view so you can move and resize them with the mouse.

Studio saves by itself every two minutes. A dot next to the name means there are unsaved changes.

## Where things go

| Container | What belongs there |
|---|---|
| `Workspace` | Everything in the 3D world: parts, models, 3D text, lights. Scripts here run on the server. |
| `Lighting` | Time of day, fog, ambient light and the **Sky**. |
| `ReplicatedStorage` | Things both the server and players need: RemoteEvents, ModuleScripts, templates to clone. |
| `ServerScriptService` | Server scripts. Players never receive them. |
| `ServerStorage` | Server-only objects (templates, data). Players never receive them. |
| `StarterGui` | ScreenGuis. Every player gets a copy in their `PlayerGui`. |
| `StarterPlayer` | Character settings (speed, jump, health, camera) and `StarterPlayerScripts` for LocalScripts. |

## Sky and 3D text

- **Insert → Sky** puts a Sky into Lighting (there's only one). Pick a preset: Day, Sunset, Night, Space, Overcast, Candy. `Custom` uses six of your images, one per side of the box.
- **Insert → Text3D** puts a floating label in the world. `Billboard` makes it always face the camera. Write `$key` as its text to show a [translation](strings.md).
- The sun and light follow `Lighting.ClockTime` (0 to 24).

## Ladders and tiled images

- **Ladder** belongs in the 3D world. Use Scale to fit it to a wall or platform, and change RungSpacing in Properties to set the distance between rungs. It is climbable by default; walk into it during Test to try it.
- **Texture** belongs under a block-shaped part. Select the part, insert a Texture, and choose an uploaded image in its Texture property. Set Face, then adjust StudsPerTileU and StudsPerTileV to size each repeat in studs. OffsetStudsU and OffsetStudsV move the pattern. Use a Decal instead if you want one image stretched across the face.

## Attachments and Beams

1. Select two parts, two existing Attachments, or one of each. Choose **Edit → Arrange → Connect with Beam**. Studio puts an Attachment on each selected part that needs one and links the pair in one undo step.
2. Select an Attachment in Explorer. Its `Position` and `Orientation` are local to its parent part, so moving or rotating that part carries the attachment and the end of the Beam with it. Alt-click a locator to select it in the view, and press F to focus it.
3. To change either end, select the Beam and open **References** in Properties. Choose `Attachment0` or `Attachment1` and pick an Attachment in Workspace, or clear the link. A Beam with a missing end is hidden. Adjust its widths, curves, end colors or optional repeating texture in Properties.

Use **Insert → Insert Child** (Ctrl+I) to put a PointLight, SpotLight, ParticleEmitter or Trail under an Attachment. The light or effect follows that anchor; a SpotLight's `Face` is relative to the anchor, and particles emit from its point instead of the part's volume. Beams are visual only and work without an image. Their links save with the place, so you can reopen it or run Test without picking the ends again.

See [Meltiew's Beam reference](classes.md#beam) for supported fields. The two-anchor idea is inspired by the [Roblox Creator Hub's Beams guide](https://create.roblox.com/docs/effects/beams).

## Images

**Place → Images** holds the images you uploaded. Use them as a part's `Texture`, an `ImageLabel`'s image or a custom sky. Each account can keep up to **100 images and 25 MB** (2 MB per image, PNG or JPG). Images belong to your account, not to one place, so every place of yours can use them.

## Publishing

**Publish** opens the place settings:

- **Name and description**, plus translations of both for other languages.
- **Who can play**: only you, your friends or everyone. Only "everyone" places show up in search.
- **Max players** per server (1 to 30; new places start at 10).
- **Comments** on the place page, on or off.
- **Covers**: a 16:9 one for lists and the place page and a 1:1 icon. Take them from the current view or upload an image.
- **Stats**: visits, unique and returning players, total and average playtime, who's playing now and a 30-day chart.

Players can like places, leave comments and report places or comments that break the rules.

## Visit rewards

Player-made games earn **1 Piece for every 2 qualifying visits**, without a subscription. Each signed-in player counts once per game per UTC day, including the creator. Sub-places count toward the same game. Built-in Playground visits, failed joins and offline Studio tests do not count. A single unused visit carries over until it has a partner. These rewards are separate from the public visit count.

Claim from the game's visit rewards panel. Personal rewards go to the place owner's wallet. A community owner or member with the community's bank permission can claim into that community's bank. If the game changes owners, its existing rewards stay with the original recipient and become claimable again if that recipient regains the game. New visits earn rewards for the new recipient.

## Clothing

**Studio → Accessories** is where shirts are made: save the template, paint over it in any program (keep it 1024×768), load your PNG, see it on a 3D Melly, give it a name and a price (free, or pieces: you get 95%) and publish, as yourself or for a community you manage. Making one costs 10 pieces or 100 orbs. Players buy them in the shop's **Clothing** tab and wear up to five at once, choosing which goes on top.

## Finding things

The search field above the Explorer shows only objects whose name or class has what you type, with what they're in.

## Import and export

**File → Export** saves the place as a `.melt` file: one JSON file with the whole place, scripts included. **Import** opens one in the current place (or as a new place from the Studio tab). Images are referenced by ID, so they only show up for places made on the same account.

## Limits

| What | Limit |
|---|---|
| Places per account | 50 |
| Objects in a place | 20,000 |
| Place file | 8 MB |
| One script | 200 KB |
| Script memory (per server) | 64 MB |
| One script run without yielding | 0.25 s, then it's stopped with an error |
| Players per server | 30 (10 by default) |
