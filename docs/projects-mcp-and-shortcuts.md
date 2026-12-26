# Projects Library, Local MCP Agent, Command Palette & Shortcuts

---

## Projects Library & Recovery (`⇧⌘P`)

MacELab maintains its own dedicated macOS library at:

```text
~/Library/Application Support/MacELab
```

This keeps your desktop library completely isolated from any ELab Web session so there are never lock conflicts.

- **Full `.elab` File Compatibility**: Open (`⌘O`) or export `.elab` files seamlessly between MacELab and ELab Web. Saved projects preserve your schematic, multi-sheets, breadboard layout, PCB layout, assigned real parts, recordings, sweeps, and experiment tests.
- **Automatic Checkpoints & Recovery History**: MacELab snapshots work automatically so you can restore prior revisions cleanly from **File → Projects & Recovery…** (`⇧⌘P`).
- **Reversible Trash**: Deleted projects move to Trash first and can be restored in one click.
- **Whole-Library `.zip` Backup & Restore**: Back up or migrate your entire MacELab library in a single archive.
- **Open Recent**: Quick access to recent library projects and `.elab` files via **File → Open Recent**.

---

## Command Palette (`⌘K`)

Press **`⌘K`** anywhere in MacELab to open the Spotlight-style **Command Palette**:

- Search across all **242 ELab engine commands** by name or description.
- Automatically renders native macOS parameter forms directly from each command's live JSON schema — making advanced operations (custom device parameters, initial conditions, bulk edits, diagnostic queries) immediately accessible without memorizing syntax.

---

## Local MCP Agent Connection

MacELab includes a built-in opt-in **Model Context Protocol (MCP)** bridge so a local AI coding assistant on your Mac can inspect and edit your live visible circuit:

1. Click the **Agent / Tools** menu in the toolbar (or run it via Command Palette) to open **Local MCP Agent Connection**.
2. Click **Enable Access** (access is disabled by default and stays strictly local on `127.0.0.1`).
3. Click **Copy JSON** to copy the ready-to-paste MCP client configuration for your AI tool.
4. Click **Disconnect** anytime to revoke access immediately; the dialog also displays the last command executed by any connected agent.

---

## Keyboard Shortcuts Reference

### File, Tabs & Windows

| Action | Shortcut |
| :--- | :--- |
| New Tab | `⌘T` |
| New Blank Circuit (in current tab) | `⌘N` |
| New Independent Window | `⌘⌥N` |
| Close Tab (or Window if single tab) | `⌘W` |
| Previous / Next Tab | `⇧⌘[` / `⇧⌘]` |
| Design From Goal Wizard (25 Wizards) | `⇧⌘W` |
| Explore Examples Gallery (95+ Circuits) | `⇧⌘E` |
| Open `.elab` File (New Tab) | `⌘O` |
| Open `.elab` File (Current Tab) | `⇧⌘O` |
| Projects & Recovery Library | `⇧⌘P` |
| Save Project / Save a Copy | `⌘S` / `⇧⌘S` |
| Export Lab Report PDF | `⌘⌥E` |
| Print Schematic | `⌘P` |

### Editing & Schematic Canvas

| Action | Shortcut |
| :--- | :--- |
| Undo / Redo (Schematic or PCB) | `⌘Z` / `⇧⌘Z` |
| Duplicate Selected | `⌘D` |
| Rotate 90° | `R` or `⌘R` |
| Select / Wire / Pan Tool *(single-key)* | `V` / `W` / `H` |
| Fit Circuit to View | `F` or `⌘0` |
| Zoom In / Zoom Out | `⌘+` / `⌘-` |
| Delete Selected | `⌫` |
| Find in Project | `⌘F` |
| Command Palette (242 Commands) | `⌘K` |

### Simulation

| Action | Shortcut |
| :--- | :--- |
| Play / Pause Simulation | `Space` |
| Step One Sample | `⌘.` |
| Restart Simulation | `⇧⌘R` |
| Record High-Res Capture | `⌘⌥R` |

### Physical Layout, Split View & Manufacturing

| Action | Shortcut |
| :--- | :--- |
| Schematic View | `⌘1` |
| Breadboard Studio | `⌘2` |
| PCB Layout Editor | `⌘3` |
| 3D Board View | `⌘4` |
| Toggle Side-by-Side Split View | `⌘⌥D` |
| Auto-Optimize PCB (EMI & Thermal) | `⇧⌘L` |
| Shop Drawing Studio | `⇧⌘D` |
| 3D Enclosure & CAD / KiCad Studio | `⇧⌘K` |
| Smart Bill of Materials | `⌘⌥B` |

### Studio Layout

| Action | Shortcut |
| :--- | :--- |
| Toggle Components / Guide / PCB Sidebar | `⌘⌥1` |
| Toggle Right Inspector | `⌘⌥2` |
| Toggle Bottom Instrument Bay | `⌘⌥3` |
| Focus Canvas Mode (Hide All Panes) | `⇧⌘.` |
| Toggle Live Telemetry Badges | `⌘⌥T` |

---

## Related Guides

- [Getting Started & Workspace Basics](getting-started.md)
- [Design From Goal: 25 Circuit Wizards](design-from-goal-wizards.md)
- [3D Enclosures, Mechanical CAD & KiCad 7/8 Bridge](enclosures-cad-and-kicad.md)
- [Manufacturing & Shop Drawings](manufacturing-and-drawings.md)
