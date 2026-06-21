# yubiblink

Turn your **YubiKey's LED into a physical "the assistant needs you" light.**

`yubiblink` makes the LED on a plugged-in YubiKey blink whenever
[Claude Code](https://www.anthropic.com/claude-code) is waiting on you — a
permission prompt, a question, or an idle turn. The blinking continues until
you either **touch the key** or **send a message in the chat**. Glance at the
key out of the corner of your eye instead of watching the terminal.

It works by (ab)using a touch-required challenge-response credential on a spare
OTP slot — the same blink the key shows when it asks you to touch it. No
firmware hacks, no special drivers, nothing leaves your machine.

> **Heads-up:** YubiKeys have **no public API to control the LED.** This is a
> creative workaround, not official functionality. Read [How it works](#how-it-works)
> and [Caveats & warnings](#caveats--warnings) before installing.

---

## Demo

```
Claude Code is waiting on you ──► Notification hook ──► LED blinks … blinks … blinks
   you touch the key            ─────────────────────► LED off
   you type a reply             ──► UserPromptSubmit hook ──► LED off
   30 minutes pass (safety cap) ─────────────────────► LED off
```

---

## Dependencies

### Hardware
- A **YubiKey** with the OTP application enabled and a **free OTP slot**
  (slot 2 by default). Tested on a YubiKey 5C Nano; any YubiKey 5 series works.

### Software

| Tool | Purpose | Version |
|------|---------|---------|
| [`ykman`](https://developers.yubico.com/yubikey-manager/) | YubiKey Manager CLI — configures the slot and triggers the blink | 5.x+ |
| [`jq`](https://jqlang.github.io/jq/) | merges hooks into `settings.json` | 1.6+ |
| [Claude Code](https://www.anthropic.com/claude-code) | runs the hooks that drive the blink | any |
| `bash` | runs the scripts | 3.2+ (macOS stock is fine) |

`pkill`, `date`, `mkdir`, `awk` and `install` are POSIX/coreutils tools already
present on macOS and Linux — nothing to install.

### Install the dependencies

**macOS** ([Homebrew](https://brew.sh)):
```bash
brew install ykman jq
```

**Debian / Ubuntu:**
```bash
sudo apt install yubikey-manager jq
```

**Fedora:**
```bash
sudo dnf install yubikey-manager jq
```

**Any platform (ykman via pipx):**
```bash
pipx install yubikey-manager
```

Claude Code: see [the install docs](https://docs.anthropic.com/en/docs/claude-code/overview).

### Check

```bash
ykman --version && jq --version && ykman list   # ykman, jq present; key detected
```

`install.sh` also verifies `ykman` and `jq` are installed and that a key is
plugged in before it does anything.

> **Platform:** developed and tested on **macOS**; Linux works too. Windows is
> not supported by these shell scripts. See [Platform notes](#platform-notes).

---

## Install

```bash
git clone https://github.com/owear/yubiblink.git
cd yubiblink
./install.sh
```

The installer will:

1. Configure **OTP slot 2** as a touch-required HMAC-SHA1 challenge-response
   credential (a throwaway random key — see warnings).
2. Copy the scripts to `~/.local/share/yubiblink/`.
3. Add two hooks to `~/.claude/settings.json`:
   - `Notification` → start blinking
   - `UserPromptSubmit` → stop blinking

Then open **`/hooks`** once in Claude Code (or restart it) so the new hooks load.

### Options

```bash
./install.sh --slot 2          # which OTP slot to use (default: 2)
./install.sh --force           # overwrite the slot even if already programmed
./install.sh --dir PATH        # where to install the scripts
./install.sh --settings PATH   # path to Claude Code settings.json
```

Re-running `install.sh` is safe — it replaces only yubiblink's own hook entries
and leaves any other hooks you have untouched.

### Verify

```bash
ykman otp calculate 2 abcdef    # the LED should blink; touch the key to stop
```

---

## How it works

A YubiKey's LED is **not programmable** — the firmware is closed and there is no
API to turn it on/off. The LED only does two things: it lights up while the host
talks to the key, and it **blinks when the key is waiting for you to touch it**
(the "user presence" check) for an operation that requires a touch.

yubiblink leans on exactly that "waiting for touch" blink:

1. **Setup.** One OTP slot is configured as an HMAC-SHA1 challenge-response
   credential that **requires touch**:
   ```bash
   ykman otp chalresp --touch --generate 2
   ```

2. **Blink.** `yubiblink-blink.sh` sends the slot a challenge
   (`ykman otp calculate 2 abcdef`). The key starts **blinking**, waiting for a
   touch:
   - **you touch it** → the calculation succeeds (exit 0) → the loop exits and
     the LED goes off;
   - **~15 s with no touch** → the firmware gives up (non-zero exit) → the
     script immediately re-issues the challenge → the LED keeps blinking.

   The result is a near-continuous blink until you touch the key (with a brief
   reset every ~15 s between loop iterations).

3. **Stop without touch.** `yubiblink-stop.sh` kills the blink loop and the
   in-flight `ykman` process. Killing the process drops the USB session, which
   aborts the touch-wait and turns the LED off — **no touch needed**.

4. **Nothing real happens.** The HMAC response is discarded. The credential
   exists only to give the key something touch-gated to "wait" on. It is **not**
   used to authenticate to anything.

### The hooks

[Claude Code hooks](https://docs.anthropic.com/en/docs/claude-code/hooks) run
shell commands on lifecycle events:

| Event | Script | When it fires |
|-------|--------|---------------|
| `Notification` | `yubiblink-blink.sh` | Claude needs permission, or is waiting for your input |
| `UserPromptSubmit` | `yubiblink-stop.sh` | You submit a message |

Both are installed as `async` with a short timeout so they never block Claude
Code. A lock file (`/tmp/.yubiblink.lock`) prevents overlapping events from
stacking multiple blink loops.

> Want it to also blink when Claude *finishes a turn*? Add the `Stop` event
> pointing at `yubiblink-blink.sh`. It's intentionally **off** by default so the
> key doesn't blink after every single reply.

---

## Configuration

All scripts read optional environment variables:

| Variable | Default | Meaning |
|----------|---------|---------|
| `YUBIBLINK_SLOT` | `2` | OTP slot to use |
| `YUBIBLINK_CHALLENGE` | `abcdef` | challenge string sent to the slot |
| `YUBIBLINK_MAX_SECONDS` | `1800` | safety cap: stop blinking after this many seconds even without a touch |
| `YKMAN` | (found in `PATH`) | path to the `ykman` binary |
| `YUBIBLINK_RUNDIR` | `/tmp` | directory for the lock/pid files |

Manual use:

```bash
~/.local/share/yubiblink/yubiblink-blink.sh   # start blinking
~/.local/share/yubiblink/yubiblink-stop.sh    # stop blinking
```

---

## Uninstall

```bash
./uninstall.sh                 # remove hooks + scripts (leaves the OTP slot)
./uninstall.sh --purge-slot    # also wipe the OTP slot it configured
```

Or wipe just the slot by hand:

```bash
ykman otp delete 2 --force
```

---

## Caveats & warnings

- **It consumes an OTP slot.** By default slot 2. If you already use slot 2 for
  something, choose another with `--slot N` — the installer refuses to overwrite
  a programmed slot unless you pass `--force`. **Slot 1 is often the factory
  Yubico OTP; don't clobber it** unless you mean to.
- **The credential is not a security feature.** It is a randomly generated,
  throwaway HMAC key whose only purpose is to give the key something
  touch-gated to wait on. Don't rely on it for authentication.
- **`stop.sh` uses `pkill -9`.** It force-kills processes matching
  `ykman otp calculate <slot> <challenge>`. If you run your *own* challenge-
  response against the same slot/challenge, the stop hook could kill it too.
  Use a distinct `YUBIBLINK_CHALLENGE` if that's a concern.
- **The blink isn't perfectly continuous.** The firmware resets the touch-wait
  about every 15 s; the loop re-issues immediately, so you'll see a very short
  gap on that cadence.
- **The key must stay plugged in.** Made for always-in keys like the 5C Nano.
- **A runaway is bounded.** If you never touch and never reply, the loop stops
  after `YUBIBLINK_MAX_SECONDS` (30 min) so it doesn't spin forever.
- **It edits `~/.claude/settings.json`.** The installer merges hooks with `jq`
  and preserves your existing hooks, but back the file up if you're cautious.
- **Privacy.** Everything is local. No network calls, nothing is transmitted.

---

## Platform notes

Developed and tested on **macOS**. On **Linux** it should work as-is: `bash`,
`pkill -9 -f`, `date +%s`, `mkdir`-locking and `ykman` all behave the same. The
~15 s touch-wait is firmware behavior and is identical across platforms.
**Windows** is not supported by these shell scripts (the mechanism itself would
work via PowerShell, but that port isn't included).

---

## License

[MIT](LICENSE).
