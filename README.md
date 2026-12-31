[Read the FR version 🇫🇷](LISEZMOI.md)

# HDR Bracketing for Lightroom Classic

A Lightroom Classic plug-in that groups your exposure bracketing sequences into stacks, with
the right frame on top, and gives your merged DNGs back the exposure of the centre frame
instead of that of the darkest one. Along the way, it captions each HDR with the frame count,
range and duration of its sequence, readable by everyone, all the way to export.

---

## Contents

- [Who is it for?](#who-is-it-for)
- [What it does not do](#what-it-does-not-do)
- [The challenge](#the-challenge)
- [The solution](#the-solution)
- [Quick start](#quick-start)
- [Installation](#installation)
- [Settings](#settings)
- [File structure](#file-structure)
- [Going further](#going-further)
- [FAQ](#faq)
- [Credits](#credits)
- [License](#license)

---

## Who is it for?

For photographers who shoot exposure bracketing (AEB) and merge their sequences with
Lightroom Classic's HDR Photo Merge:

- you want the photo shown on top of each stack to be the "normal" frame of the sequence, not
  the darkest or the brightest one;
- you sort, filter or export your photos by shutter speed or exposure compensation, and merged
  DNGs skew those values;
- you shoot dozens of sequences per outing and would rather not stack them one by one;
- you publish your HDRs and want each one to say how it was made, without typing it.

---

## What it does not do

- **No automatic merging.** HDR Photo Merge stays a manual step, because its settings
  (alignment, deghosting) are decided stack by stack. The plug-in prepares the ground before
  the merge, then puts the metadata back in order afterwards.
- **No changes to raw files.** Only merged DNGs are rewritten, never the source frames.
- **No guessing.** When a sequence cannot be delimited with certainty, the plug-in leaves it
  alone and says so in its report. A wrong centre frame would be worse than no correction.

It does not make coffee either, but it leaves you time to drink it.

---

## The challenge

When merging to HDR, Lightroom Classic copies into the `-HDR.dng` the shutter speed and
exposure compensation of **the darkest frame** of the sequence. A real example, a 7-frame
sequence from a Canon EOS-1D X:

| | Shutter speed | Exposure compensation |
| --- | :---: | :---: |
| Centre frame of the sequence | 1/640 s | 0 |
| Darkest frame | 1/5000 s | −3 |
| DNG merged by Lightroom | **1/5000 s** | **−3** |

The Metadata panel therefore shows −3 EV for an image that stands for the whole scene. Nothing
in the selection or the active photo steers Lightroom towards the centre frame: the only way is
to correct the DNG after the merge.

This behaviour is consistent: 12 merges out of 12 measured, in the camera's three sequence
orders. The capture date of the DNG is off too, set to the last second of the burst.

As for stacks, the Lightroom SDK cannot stack photos that are already in the catalog. Stacking
12 sequences of 7 frames by hand, picking the right active photo each time, soon gets tedious.

The full story, from the first measurements to the options that were ruled out, is told (in
French) in [Pourquoi ce plugin](docs/pourquoi-ce-plugin.md).

---

## The solution

Three commands, in Library > Plug-in Extras > HDR Bracketing, following the order of the work:

```mermaid
flowchart LR
    A[Import] --> B["Stack the<br/>sequences"]
    B --> C["HDR merge<br/>by hand"]
    C --> D["Fix EXIF<br/>→ centre frame<br/>+ HDR caption"]
    A -. or, one at a time .-> F["Select next<br/>sequence<br/>+ Ctrl+G"]
    F -.-> C
```

| Command | What it does |
| --- | --- |
| **Stack bracket sequences** | Finds the sequences of the folders shown and stacks each one, centre frame on top (or the merged DNG if it already exists). |
| **Fix EXIF of merged HDR photos** | For each merged DNG, finds its sequence and copies into it the shutter speed, the exposure compensation and, optionally, the date of the centre frame. Adds the frame count, range and duration of the sequence to its caption. With nothing selected, finds the `-HDR.dng` files shown by itself. |
| **Select next bracket sequence** | Selects the next sequence not yet stacked, centre frame active: all that is left is to press Ctrl+G (Cmd+G on macOS). |

**The centre frame** is the median exposure of the sequence, not "the frame at 0 EV". With a
+1 compensation set on the camera, the whole sequence is shifted: the plug-in then keeps the
middle frame, at +1, and writes +1 into the DNG.

**The HDR caption.** Each corrected DNG gets in its caption (the IPTC description, carried over
on export and by online galleries) a sentence that describes it:

> HDR merge of 7 frames, range of +/- 3 EV, shot in about 2 s.

The sentence is added after your own text, without touching it, and is updated rather than
repeated when the command runs again. A sequence where the camera capped one side (exposure
limited to 30 s) keeps its intended range, marked with an asterisk: "+/- 2 EV*". The duration
runs from the first frame to the end of the last one: it is a minimum, since the camera's
in-camera processing is recorded nowhere. The sentence follows the language of Lightroom.
Details (in French) in the [user guide](docs/mode-emploi.md#corriger-les-exif-des-hdr).

---

## Quick start

1. [Install](#installation) the plug-in and ExifTool.
2. In the Library, show the folder that holds the sequences.
3. Run **Stack bracket sequences**, confirm, then keep your hands off the keyboard and mouse
   until the report shows up.
4. Merge the stacks worth it (Photo > Photo Merge > HDR).
5. Run **Fix EXIF of merged HDR photos** with no DNG selected: the plug-in finds the
   `-HDR.dng` files of the folder by itself, even inside a collapsed stack, and asks for
   confirmation (see [Which DNGs are fixed?](#which-dngs-are-fixed)). Lightroom then asks to
   confirm reading the metadata: ticking "Don't show again" avoids one confirmation per photo.

##### Which DNGs are fixed?

| At launch | DNGs processed |
| --- | --- |
| **The selection holds DNGs** | The DNGs of the selection, whatever their name. This is the way for a merged DNG you renamed. |
| **Nothing is selected, or the selection holds no DNG** | The DNGs whose name ends in **`-HDR.dng`** (or `-HDR-2.dng`, `-HDR-3.dng`… for a photo merged several times), in the folders or collections shown, collapsed stacks included. The plug-in says how many it found and waits for your go-ahead before writing anything. |

The name only serves to spot candidates: it is the name Lightroom gives every HDR merge, and
filtering on it avoids having ExifTool read every DNG of the folder. The final decision always
rests with the EXIF data: a `-HDR.dng` that is not an HDR merge is counted under "Ignored", and
an already corrected DNG under "Already correct". The pattern is therefore not a setting: it
follows Lightroom, and a different name is handled through the selection.

Each command, its reports and its messages are detailed in the
[user guide](docs/mode-emploi.md) (in French).

---

## Installation

##### The plug-in

1. Download the `hdrBracketing-lrplugin-vX.Y.Z.zip` archive from the
   [latest release](https://github.com/Gotcha26/lrc-hdr-bracketing/releases/latest) and unzip
   it wherever you want to keep it. Without a published release, cloning the repository works
   too.
2. In Lightroom Classic: File > Plug-in Manager > Add, then choose the
   `hdrBracketing.lrplugin` folder.

##### ExifTool

All three commands need [ExifTool](https://exiftool.org/), which reads the bracketing data and
rewrites the DNGs. It is not shipped with the plug-in: it is installed separately.

- **Windows**: download the Windows archive, then rename `exiftool(-k).exe` to
  `exiftool.exe`. The plug-in refuses the `(-k)` version, which waits for a key press before
  closing and would block Lightroom.
- **macOS**: the official installer or Homebrew. The plug-in looks for ExifTool in
  `/usr/local/bin`, `/opt/homebrew/bin` and `/opt/local/bin`, because Lightroom does not see
  your terminal's `PATH`.

If ExifTool is not found on its own, set its path in the [settings](#settings).

---

## Settings

In File > Plug-in Manager > HDR Bracketing. The **About** section sums up what the plug-in
does, gives its version and opens the user guide, the project page or the issues. The
**Settings** section:

| Setting | Default | Purpose |
| --- | :---: | --- |
| **ExifTool path** | empty | Empty: ExifTool installed on the system. Otherwise, the file chosen with **Browse...**; **Check** tells whether it is found. |
| **Also fix the capture date** | ticked | Also copies into the DNG the date and time of the centre frame, to the hundredth of a second. Lightroom puts the last second of the burst there. |

---

## File structure

```
lrc-hdr-bracketing/
├── hdrBracketing.lrplugin/        the plug-in, to add in Lightroom
│   ├── Info.lua                   plug-in and menu declaration
│   ├── StackSequences.lua         "Stack bracket sequences" command
│   ├── SelectNextSequence.lua     "Select next bracket sequence" command
│   ├── FixHdrExif.lua             "Fix EXIF of merged HDR photos" command
│   ├── Bracket.lua                sequence splitting and centre frame choice
│   ├── Caption.lua                caption sentence of an HDR (frames, range, duration)
│   ├── LogFile.lua                location of the log file
│   ├── Sequences.lua              search for sequences to stack in the folders
│   ├── ExifTool.lua               calls to ExifTool
│   ├── Keys.lua                   sending the stack shortcut (Windows, macOS)
│   ├── StackShortcut.applescript  stack shortcut on macOS
│   ├── PluginInfoProvider.lua     Plug-in Manager page (about, settings)
│   └── TranslatedStrings_fr.txt   French interface
├── docs/                          documentation, in French
│   ├── pourquoi-ce-plugin.md      the need, the measurements, the choices
│   ├── mode-emploi.md             full user guide
│   └── hdr-bracketing.md          measurements and design notes
├── README.md                      this page
├── LISEZMOI.md                    this page, in French
└── tests/lua/                     LuaJIT tests of the pure logic
```

---

## Going further

The documentation is written in French.

- [Pourquoi ce plugin](docs/pourquoi-ce-plugin.md) (why this plug-in): the original need, what
  was measured, why Lightroom cannot be fixed at the source, what was ruled out.
- [Mode d'emploi](docs/mode-emploi.md) (user guide): each command in detail, the reports, the
  messages, the log, macOS.
- [Mesures et conception](docs/hdr-bracketing.md) (measurements and design): what Lightroom
  really writes into a merged DNG, the criteria for recognising a sequence, the SDK's limits.

##### Development

The tests run from the repository root, with LuaJIT:

```bash
luajit tests/lua/test_hdr_bracket.lua
luajit tests/lua/test_hdr_caption.lua
luajit tests/lua/test_hdr_exiftool.lua
luajit tests/lua/test_hdr_keys.lua
```

They cover sequence splitting, the caption, the calls to ExifTool and the parsing of
`osascript`'s answer. The commands themselves can only be checked in Lightroom.

To try the repository's code without copying it, a link to the plug-in folder in Lightroom's
modules folder is enough (Windows, junction, no administrator rights needed):

```powershell
New-Item -ItemType Junction -Path "$env:APPDATA\Adobe\Lightroom\Modules\hdrBracketing.lrplugin" -Target "<repository>\hdrBracketing.lrplugin"
```

After a change to the Lua code, **Reload Plug-in** (Plug-in Manager) is enough. But reloading
drops the translations: the plug-in's interface falls back to English until Lightroom is
restarted. After a change to `TranslatedStrings_fr.txt`, or to check the texts, restart
Lightroom.

The only source of the version number is the `vX.Y.Z` release tag: `Info.lua` holds `0.0.0` in
the repository, and `release.yml` injects the tag's number into it, runs the checks and attaches
the archive to the release.

---

## FAQ

**Which cameras are supported?**
Detection relies on standard EXIF data (exposure mode "Auto bracket", shutter speed, aperture,
ISO, time). On Canon, the frame count and the offset of each frame given by the camera make
the splitting safer, and bracketing is also recognised in Manual mode (M), where standard EXIF
says "Manual" instead of "Auto bracket". Only a Canon EOS-1D X has been measured, in its three
sequence orders: tests on other cameras are
[welcome](https://github.com/Gotcha26/lrc-hdr-bracketing/issues/7).

**What about macOS?**
The code exists (Cmd+G shortcut sent through AppleScript) but has never run on a Mac yet. macOS
will ask for two permissions the first time; the
[user guide](docs/mode-emploi.md#sous-macos) (in French) details them.

**A sequence was not stacked, why?**
It was incomplete, its frames did not form a certain sequence, or one of them was already in a
stack with other photos: that stack is yours, the plug-in leaves it alone. The report counts
these frames under "Bracketed frames left alone" and names each series with
[its reason](docs/mode-emploi.md#pourquoi-une-série-est-laissée-de-côté); the full list of
files is in the [log](docs/mode-emploi.md#le-journal).

**Do the source frames have to be in the same folder as the DNG?**
No. The correction looks first in the DNG's folder, then in the whole catalog around the
capture date, collapsed stacks included. The frames must, however, be in the catalog.

**Can I run the correction again on DNGs already fixed?**
Yes: they show up under "Already correct" and are not rewritten. Only their caption is
completed if needed.

---

## Credits

- Development: Gotcha (Julien Moreau).
- [ExifTool](https://exiftool.org/), by Phil Harvey, does all the work of reading and writing
  the metadata.
- The plug-in was born in
  [Gotcha26/PiwigoPublish-lrc-plugin](https://github.com/Gotcha26/PiwigoPublish-lrc-plugin),
  from which its history was extracted. The `Gotcha26/PiwigoPublish-lrc-plugin#NN` references
  in commit messages point to that repository; the HDR issues were transferred here.

---

## License

GPL v3, see [license.md](license.md).

---

##### Quick links:
| Resource | Link |
|---|---|
| Project | https://github.com/Gotcha26/lrc-hdr-bracketing |
| User guide (French) | https://github.com/Gotcha26/lrc-hdr-bracketing/blob/main/docs/mode-emploi.md |
| Releases | https://github.com/Gotcha26/lrc-hdr-bracketing/releases |
| ExifTool | https://exiftool.org/ |
| Author | Gotcha (Julien Moreau) — https://julien-moreau.fr |
