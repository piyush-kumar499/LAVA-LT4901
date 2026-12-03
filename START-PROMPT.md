# Start prompt

Give your AI agent this repository link, then paste the prompt below. It is
written so the agent can complete the install in one run without asking for
intermediate confirmations.

## Recommended prompt (copy this)

```text
Clone this repository locally and work from its root. Install the hardened crDroid 12.12 GSI on my LAVA LT4901 (MT8786 / mt6768) end-to-end in one run.

I authorize: downloading the exact GSI listed in resources/gsi-download.md, building the hardened image, wiping all data, flashing only system_<current-slot> in fastbootd, and rebooting/cold-booting for verification.

Read README.md, AGENT.md, and docs/01-07 first. Use the scripts in scripts/ with `powershell -ExecutionPolicy Bypass -File`. If check-prereqs reports missing WSL packages (e2fsprogs/xz), install them with apk and continue. The tablet is connected, the bootloader is unlocked, USB debugging is enabled, and the battery is charged. If the tablet asks for an on-device confirmation, tell me to tap it and wait.

Do not stop for intermediate confirmations. Stop only if the model is not LT4901, the bootloader is locked, a hash/verification gate fails, or a command fails twice. Never flash boot/vendor/vbmeta/preloader. Never relock the bootloader. Do not install extra apps or launchers; leave the stock crDroid UI and finish at the setup wizard.

At the end, run the first-boot, normal-reboot, and cold-boot verification, then report using the template in AGENT.md section 12.
```

## One-line version

```text
Read README.md and AGENT.md in this repo and install the hardened crDroid 12.12 GSI on my LAVA LT4901 end-to-end. I authorize the download, build, data wipe, and fastbootd flash. Stop only on a failed safety gate. Do not install extra apps or launchers.
```

## Notes for the human

- Back up anything you care about before starting. The procedure wipes `/data`.
- If the bootloader is still locked, unlock it first; an agent cannot bypass that.
- If the tablet asks to allow USB debugging or confirm an unlock, tap **Allow** /
  **Unlock** and let the agent continue.
- The first boot takes 2-3 minutes. Do not unplug the tablet during it.
- The install is complete only after the normal-reboot and cold-boot checks pass.
