# Clean-room macOS disk scanner

This is an independent Objective-C++ implementation based on externally observed
behavioral requirements. It does not contain recovered DaisyDisk source code.

## Build

```sh
make
```

Requires macOS 13 or later, Xcode Command Line Tools, and the Foundation
framework.

## Graphical app

```sh
make ui
open DiskMap.app
```

The clean-room AppKit shell follows the observed two-stage UI flow: choose a
source, scan it asynchronously, then inspect a radial size map and a sorted item
list. It uses original system controls and generated colors; DaisyDisk artwork,
branding, nib files, and proprietary assets are not included.

The report view uses a unified dark macOS window, a dominant four-level radial
map, center labels and a compact contents sidebar with aligned sizes.
Its initial size is derived from the current screen's visible frame (capped at
820 × 560 points), so the window stays inside smaller displays and leaves room
for the menu bar and Dock.

At launch the startup volume (`/`) is already selected and the **Scan** button
is enabled; **Open Folder…** can replace it with another directory.

During scanning the header switches to an indeterminate horizontal progress
bar with a live status subtitle and a dedicated **Cancel** action. Result rows
use larger 15-point labels, 14-point aligned sizes and 36-point row spacing.

The report includes a clickable breadcrumb built from the actual navigation
history. Its root uses the macOS display name of the startup volume instead of
the literal `/`; clicking an ancestor returns directly to that level.

The header no longer duplicates the current path. Before scanning, its
determinate bar represents used capacity and the subtitle reports free space;
during scanning the same bar advances from the allocated bytes reported by the
scanner toward the volume's estimated used bytes.

Disk occupancy uses green below 70%, orange from 70–90%, and red above 90%.
While scanning, progress is blue and capped at 94% until the scanner process
actually completes, avoiding a false finished state while directories remain
queued. Live file, folder and pending counts appear in the bottom status bar.

Click a row or radial segment to select it. Double-click a directory row or
segment to make it the current directory. The compact top navigation bar keeps
**Back**, **Forward**, and the clickable breadcrumb together, with disabled
states when no history is available. The radial map renders up to twelve hierarchy levels at once, with narrower outer rings; nested
segments remain selectable and navigable. Files are selectable but are not
treated as navigable containers.

While scanning, the status line reports live file, directory, allocated-space,
and pending-work counters. **Cancel** requests a cooperative stop and keeps any
valid partial hierarchy returned by the scanner.

Selecting an item shows its kind, allocated size, logical size, and complete
path. Use **Show in Finder**, or the equivalent context-menu action, to reveal
it. The context menu also provides **Copy Path**.

After each scan, the footer reports the containing volume and filesystem,
capacity, immediately free space, and the available purgeable/reserved
estimates. Unsupported estimates are shown as unavailable rather than zero.

Directories that macOS refuses to enumerate remain visible with a warning
prefix and orange/red styling. The completion status reports how many folders
were restricted, making clear that the resulting hierarchy is incomplete.

## Run

```sh
./ddscan --threads 8 /path/to/scan
```

Use `--progress` for live counters on standard error. Press Control-C to request
a cooperative stop: the scanner returns the partial result with `cancelled: true`
and exits with status 1, while still emitting valid JSON.

Use `--snapshots` to resolve the containing volume and list APFS snapshot names
and object IDs through macOS `fs_snapshot_list`. `--snapshot-sizes` additionally
attempts DaisyDisk's observed read-only APFS range-size query. That query is an
undocumented filesystem interface, so failures are reported per snapshot and
never suppress the inventory. Snapshot deletion and thinning are not performed.

Use `--volume-summary` to include total capacity, immediately free space,
capacity available for important/opportunistic usage, and a purgeable-space
estimate. The estimate uses documented Foundation volume-resource keys and is
computed as important-usage capacity minus immediately available capacity.
The summary also reports a reserved-space estimate derived from the public
volume size/free/used attributes. Availability flags distinguish a real zero
from a value the filesystem did not provide.

Add `--tree` to include the complete hierarchy, recursively sorted by allocated
size. Duplicate hard links remain visible in the tree but contribute zero bytes
after their first occurrence.

When scanning an entire macOS startup volume, the scanner reads
`/usr/share/firmlinks` and skips the mirrored destinations below
`/System/Volumes/Data`. This prevents `/Users`, `/Applications`, `/Library`,
`/private`, and the other APFS firmlink trees from being charged a second time
to `System`. Directory and file identities are also deduplicated by filesystem
device and inode.

For a complete mounted volume, the scanner reconciles the enumerated tree with
the public capacity and available-space values. Allocated space that cannot be
assigned to readable files (including restricted folders, snapshots, and
filesystem metadata) becomes a synthetic `hidden space` node. The JSON summary
exposes `firmlinkMirrorsSkipped`, `fileIdentityDuplicates`,
`volumeAllocatedBytes`, `hiddenSpaceBytes`, and `unreconciledOvercountBytes`.

By default the scanner does not descend into another mounted filesystem. Use
`--cross-filesystems` to allow that. Symbolic links are counted but never
followed.

The JSON result reports file and directory counts, logical and allocated byte
sizes, duplicate hard links, APFS clone files/groups, skipped mount points, and paths that could not be
read. With `--tree`, every node also carries its path, kind, and aggregated size.
Clone nodes include their clone ID and filesystem reference count. Allocated
bytes are not automatically deduplicated because clones may have diverged and
share only some physical extents.

Directories rejected with `EACCES` or `EPERM` are retained in the tree with
`restricted: true` and listed separately in `restrictedDirectories`; the
ordinary error record is preserved as well. This build does not install or
contact a privileged helper. Granting Full Disk Access remains an explicit
user/system decision.

## Current boundary

This runnable tranche implements the unprivileged filesystem engine, its
hierarchical data model, and a native AppKit map/list browser. It does not yet
include the privileged XPC helper or snapshot deletion/thinning. Snapshot size
attribution is experimental because macOS does not publish the observed APFS
`fsctl` ABI.

### Updates

Disk Map checks for updates at startup. You can also choose **Disk Map → Check for Updates…**. If a compatible version is available, you can download and install it. The app shows download progress, verifies the archive and developer signature, then closes, replaces itself, and reopens. The application folder must be writable.

### Cleanup and Flutter versions

Use the **Cleanup** section in the left sidebar (or **File → Cleanup and Flutter Versions…**) to list
individual user cache and log entries, Xcode DerivedData and archives, and FVM
SDK directories. Select one or more rows to reveal them in Finder or explicitly
move them to the Trash. Nothing is selected or removed automatically. Sizes are
estimates of allocated blocks; ≈ indicates an incomplete traversal. Running
apps can recreate caches, and Xcode archives can contain valuable releases.

FVM discovery checks `~/fvm/versions`, `~/.fvm/versions`, and an absolute
`FVM_CACHE_PATH/versions` passed to the app's environment. macOS apps launched
from Finder may not inherit shell environment variables. SDK usage by projects
is not determined, so verify dependencies before removing a version. The panel
supports Italian and English according to macOS preferred languages; the rest of
the existing app is not yet fully localized.

The cleanup window offers filters, a persistent protected-path list, and a
history of successful moves. Protected items cannot be moved from this window;
removing the protection does not move anything. Downloads of at least 25 MiB and
CoreSimulator device directories are listed for manual review. Simulator data
can contain irreplaceable app data. History records moves to Trash, not actual
space reclaimed; it does not track later restores or emptying of Trash.

The Flutter / FVM filter shows discovered SDKs and identifies the global SDK
when its cache has a `default` link. The window can invoke the installed FVM to
set a selected SDK as global or install a version or channel. Installation
requires network access and uses FVM's own configuration; setting a global SDK
uses the cache containing the selected row. Project usage is not checked.
FVM executable discovery covers common Homebrew, pub-cache and PATH locations.
No FVM commands run automatically during discovery.

This is not yet a complete Tare feature set: AI model auditing and app-leftover detection are not implemented. The existing radial scanner remains the disk visualization.

The main window includes a sidebar for the disk map, cleanup, FVM versions and
protected items. Cleanup can also inspect a chosen projects folder for
`node_modules` alongside `package.json` and Flutter `build` directories
alongside `pubspec.yaml`. These are suggestions, not a guarantee of safe
removal. Results from a project scan are replaced by the next general scan.
Recognized UTM, Parallels and VMware bundles in common user folders are listed
for review; no attempt is made to determine whether a VM is in use or orphaned.

Cleanup results are grouped by category in cards. Use the horizontal category buttons or
search by name, category, or path; checked items remain selected when filters
change. The footer shows the total selection, including items hidden by a
filter. Each card can be revealed in Finder or protected individually. Results
appear incrementally while the initial analysis continues.

Project discovery inspects `~/Projects` during the general scan and recognizes
Flutter `.dart_tool` and `build` directories beside `pubspec.yaml`, plus
`node_modules` beside `package.json`. Choose **Cleanup → Scan Projects…** for another
root. The review badge means the item needs a decision; rebuildable indicates
that tools can regenerate it, not that removing it is risk-free.

Cache results use advisory risk labels inspired by Tare. Known developer caches
are grouped separately, Google caches are shown by product, and normal app
cleanup candidates smaller than 10 MiB are omitted (downloads use 25 MiB). `.DS_Store` entries are excluded. FVM SDKs remain visible regardless of size, and incomplete measurements remain visible for review. Apple caches, caches associated with a
running app, and incomplete measurements require review. Running-app matching
uses the application names and bundle identifiers visible when a scan starts;
it is a heuristic and may miss background processes or later changes. A safe
label is not a guarantee that a cache contains nothing valuable. Items start
unselected; **Select all safe** selects eligible items in every category, including those hidden by filters, replacing the previous selection, followed by the
usual confirmation before moving them to Trash.

### Overview

The app opens on **Overview**, which shows a donut chart of used and free
startup-volume capacity and cleanup estimates from the existing cleanup scanner. Choose **Start Scan** to run both the cleanup analysis and the existing disk map scanner. The map uses the disk or folder currently selected in the Disk Map section. The overview reports each scan separately; no items are removed automatically. Protected items are
excluded from the category totals. The Trash figure sums the last 200 recorded
moves and is not a measurement of disk space actually freed. Select **Disk
map** in the sidebar for the original radial graph and disk scanner.
