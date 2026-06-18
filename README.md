# acp6x-dmic-fix

Enable the **internal microphone** on AMD **ACP6x** ("Yellow Carp") laptops
where it doesn't work out of the box — Ryzen 7020 / 6000 / 7000-series
machines whose internal array mic is a digital **DMIC** on the audio
co-processor (ACP), not on the Realtek HDA codec.

On these laptops the kernel only enables the DMIC for boards listed in its
hardcoded `yc_acp_quirk_table` (in `sound/soc/amd/yc/acp6x-mach.c`). If your
model isn't in that list, the `snd_soc_acp6x_mach` driver loads but never
binds, and no microphone appears — only a "Headset Mic" shows up.

This tool rebuilds `snd-soc-acp6x-mach` with **your** board added to that
table, packaged as **DKMS** so it rebuilds automatically on every kernel
update.

## Is this for me?

Likely yes if **all** of these are true:
- `lspci | grep -i acp` shows an `ACP/ACP3X/ACP6x Audio Coprocessor`.
- `arecord -l` shows your codec (e.g. ALC256) but **no** `acp6x DMIC capture` card.
- `lsmod | grep acp6x_mach` shows `snd_soc_acp6x_mach` loaded with use-count **0**.
- recording produces silence and your mic panel says "no input device".

## Install (one command)

```bash
git clone https://github.com/<you>/acp6x-dmic-fix
cd acp6x-dmic-fix
sudo ./install.sh
```

or without cloning:

```bash
curl -fsSL https://raw.githubusercontent.com/<you>/acp6x-dmic-fix/main/install.sh | sudo bash
```

The installer auto-detects your board from DMI, installs build deps,
downloads the matching kernel source, patches in your board, and sets up
DKMS. Then **reboot** to finish.

Manual board override (if auto-detect picks the wrong identifiers):

```bash
sudo ./install.sh --vendor "MDC" --name "HerbagEX_MDU"
```

## Verify

```bash
arecord -l | grep -i acp6x        # -> card N: acp6x [acp6x], device 0: DMIC capture
dmesg | grep -i "ACP DMIC"        # -> Enabling ACP DMIC support via DMI
```

## Uninstall

```bash
sudo ./uninstall.sh
```

## Please also fix it upstream

The real fix is getting your board into the mainline kernel so nobody needs
this tool. Generate a ready-to-send patch for your laptop:

```bash
./contrib/print-upstream-patch.sh
```

Fill in your name/email and send it to the linux-sound / ALSA mailing list
(see `MAINTAINERS` for `SND_SOC_AMD_ACP`). Once it ships in a kernel you can
`./uninstall.sh` and run stock.

## How it works / scope

- Builds only the `snd-soc-acp6x-mach.ko` machine driver out-of-tree against
  your installed kernel headers; everything else stays stock.
- Tested on Arch-family (CachyOS, Arch) with kernel 7.1. Debian/Ubuntu and
  Fedora dependency handling is included on a best-effort basis.
- DKMS installs to `/lib/modules/<ver>/updates/`, overriding the stock
  module; `./uninstall.sh` restores the original.

## Caveats

- Adds your board unconditionally — only run it if your machine actually has
  an ACP DMIC (see "Is this for me?"). Forcing it on a machine without a DMIC
  could create a non-functional capture device.
- The kernel source is fetched at install time at the `vX.Y` tag matching
  your running kernel. After a major kernel jump that changes the ACP6x ABI,
  re-run `sudo ./install.sh` to refresh the vendored source.

## License

GPL-2.0+ (it patches GPL-2.0+ kernel source). See `LICENSE`.
