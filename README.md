# Screen Recorder

Record screen or selected area using wf-recorder, with configurable codec, framerate, quality, resolution, format and save path.

## Screenshots

![Bar pill](Screenshot.png)

![Settings panel](Screenshot_setting.png)

## Features

- Record full screen or selected area
- Codec selection: libx264, h264_vaapi (Intel/AMD hardware), libx265
- Framerate presets (24–240 fps) with custom input, capped to the output refresh rate
- Quality presets: low / medium / high (CRF for CPU codecs, QP for VAAPI)
- Resolution presets (native, 4K, 2K, 1080p, 720p) with custom input — treated as a ceiling, never upscaled
- Format selection: mp4, mkv, webm, gif (WebM switches to VP9 + Opus automatically)
- Save path presets (Videos, Desktop, Documents, Downloads) with custom directory picker
- Audio recording toggle (PipeWire backend)
- Chinese / English UI
- All settings persist across sessions

## Requirements

- wf-recorder
- **slurp** — required for area recording (`pacman -S slurp`). The widget refuses to
  activate without it. When the script is run directly (keybinds), it falls back to
  `dms screenshot -g`; if neither is available area recording reports an error
  instead of silently doing nothing.
- zenity (for custom value input dialogs)
- ffmpeg (GIF conversion and the "recording ended early" check)
- A Wayland compositor supported by wf-recorder (niri, hyprland, sway, etc.)

The plugin's activation check refuses to enable it while `wf-recorder` or `slurp`
is missing and names what to install; ffmpeg and zenity are optional.

## Troubleshooting

**Recording looks choppy / framerate is below the target.** wf-recorder encodes in
realtime: if the encoder cannot keep up with the compositor, frames are dropped and
the resulting file's timeline is shorter than the recording. CPU codecs (`libx264`,
`libx265`) saturate quickly at 4K or above 60 fps — use `h264_vaapi` for those, or
lower the framerate/resolution. When a recording finishes more than 10% short, the
plugin sends a notification with the ratio it managed to keep.

**Choosing a resolution does nothing.** Resolution is applied as a ceiling: a source
smaller than the preset is never upscaled (a 1080p display recorded at "4K" stays
1920×1080). Pick a preset smaller than the display to downscale.

**Framerate above the display refresh rate.** Recording faster than the output only
duplicates frames, so requests are capped to the current refresh rate and a
notification says so.

## Installation

From the DMS plugin browser (Settings → Plugins → Browse), or manually:

```bash
git clone https://github.com/crowforkotlin/dms-screen-recorder ~/.config/DankMaterialShell/plugins/screenRecorderX
```

Then enable it in Settings → Plugins and add the widget to your bar layout in Settings → Bar.
The directory name does not have to match — the widget resolves `record.sh` from the
plugin's actual install directory.

## Keybinds (optional)

The plugin exposes no IPC start/stop function, so call the script directly. For niri:

```kdl
Mod+Alt+F { spawn "bash" "~/.config/DankMaterialShell/plugins/screenRecorderX/record.sh" "record-screen" "libx264" "60" "medium" "0" "mp4" "native"; }
Mod+Alt+G { spawn "bash" "~/.config/DankMaterialShell/plugins/screenRecorderX/record.sh" "stop"; }
```

Arguments are `<action> <codec> <fps> <quality> <audio 0|1> <format> <resolution> <save dir>`.
Leave out the save dir to use `~/Videos`; niri spawns commands without a shell, so a
literal `~/...` argument is not expanded.

## License

MIT
