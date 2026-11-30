# Framework Laptop 13 Pro speaker tuning (PipeWire)

Speaker tuning for the Framework Laptop 13 Pro that runs inside PipeWire, so no extra app runs in the background. It adds a
**Laptop Speakers (tuned)** output and makes it the default. Bluetooth and USB audio stay untouched.

- Based on the EasyEffects preset `FW13SpeakersV2-Loudness` by stirlingsilver
  (github.com/stirlingsilver/fw13pro-customizations): EQ → loudness → compressor → limiter.
- Speaker-safety additions: 90 Hz 24 dB/oct high-pass, limiter ceiling −3 dBFS.

## Install

```bash
sudo dnf install lsp-plugins-ladspa     # Fedora; Arch: pacman -S lsp-plugins-ladspa; Debian/Ubuntu: apt install lsp-plugins-ladspa
./install.sh
```

The script finds the speaker output and the plugin path, writes two config files, restarts PipeWire and checks the result.

Options: `--dry-run`, `--sink NAME` (if detection picks the wrong output), `--force` (for other laptops; not recommended),
`--uninstall`.

## Use

- Pick **Laptop Speakers (tuned)** in the sound settings and control the volume there.
- Leave **Built-in Audio** at 100%. The tuned audio passes through it, so turning it down caps the tuned output.

## Files written

- `~/.config/pipewire/pipewire.conf.d/60-fw13-speakers.conf`: the tuned output
- `~/.config/wireplumber/wireplumber.conf.d/60-fw13-speakers.conf`: lowers the plain output's priority (to 900, below the tuned output's 1005 and Bluetooth's 1010)

## Copy to another machine

```bash
git clone <this repo>        # or: git archive --format=tar.gz -o fw13-speaker-tuning.tar.gz HEAD
cd fw13-speaker-tuning && ./install.sh
```

## Changing the tuning

`templates/` holds the configs with two placeholders, which `install.sh` fills in:
`@SPEAKER_SINK@` (the ALSA speaker sink) and `@LSP_PLUGIN@` (the path to `lsp-plugins-ladspa.so`).
To pick up changes from a working install, regenerate the templates from it:

```bash
SINK=alsa_output.pci-0000_00_1f.3.analog-stereo; PLUG=/usr/lib64/ladspa/lsp-plugins-ladspa.so
sed -e "s|$SINK|@SPEAKER_SINK@|g" -e "s|$PLUG|@LSP_PLUGIN@|g" \
  ~/.config/pipewire/pipewire.conf.d/60-fw13-speakers.conf > templates/pipewire-60-fw13-speakers.conf
sed -e "s|$SINK|@SPEAKER_SINK@|g" \
  ~/.config/wireplumber/wireplumber.conf.d/60-fw13-speakers.conf > templates/wireplumber-60-fw13-speakers.conf
```

## Source

The EQ, loudness, compressor and limiter values come from `FW13SpeakersV2-Loudness.json` in
github.com/stirlingsilver/fw13pro-customizations (commit `9c6aa12`). That repo has no license file, so its preset
isn't redistributed here; only the values converted for PipeWire are included.

## Troubleshooting

```bash
journalctl --user -u pipewire -b | grep -iE 'filter-chain|ladspa|error'
```

- "failed to load" or "No such file": the plugin is missing or at another path. Reinstall `lsp-plugins-ladspa`, then rerun the script.
- "target not found": wrong speaker output. Rerun with `--sink NAME` (see `pactl list short sinks`).
- Don't add `node.dont-reconnect` or `node.dont-fallback`. The speakers appear after PipeWire starts, and either flag makes
  the tuned output delete itself.
