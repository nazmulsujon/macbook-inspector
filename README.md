# iPhone and MacBook inspector

A free step-by-step checklist for inspecting a used iPhone, MacBook Air or MacBook Pro before you pay for it. In Bangla, with an English toggle. Pick the device on the first screen, or link straight to `#iphone` or `#mac`.

- Each check explains why it matters and where to click in macOS
- iPhone: IMEI match, touch grid, front and back camera, record and play back, motion sensor and screen colour tests, run in Safari on the phone being bought
- iPhone: a QR code moves the result to your own phone before the final erase
- MacBook: built-in screen colour, keyboard, trackpad, speaker, microphone and camera tests that feed the result
- It never says "Good to buy" while a lock or ownership check is missing
- Answers and notes are saved only in your own browser (localStorage)

## Use it

Open `index.html` in any modern browser. There is nothing to install and no build step.

Fonts load from Google Fonts when you are online; offline, the page falls back to system fonts.

## Mac check script (beta)

`check.sh` reads the model, storage, battery, lock and management status from a Mac and runs a 2-minute load test. Run it in Terminal on the MacBook:

```sh
curl -fsSL https://macbook-inspector.vercel.app/check.sh | bash
```

Add `-s -- --quick` after `bash` to skip the load test. It only uses tools that ship with macOS, never asks for a password, installs nothing and sends nothing; the result is printed in the Terminal window. [Read the script](check.sh) before you run it.

When it finishes, scan the QR code it draws with your phone (or open the link it prints). The page then fills in the Activation Lock, management, firmware, battery health and cycle count steps, and shows the model, storage and other details next to the steps you check yourself. The result travels in the part of the link after `#`, which browsers do not send to the server. A filled-in result never replaces erasing the Mac in front of you.

## Deploy it

It is a single static file, so any static host works. On Vercel, import the repository, choose the "Other" framework preset and leave the build command empty.

## License

[MIT](LICENSE)
