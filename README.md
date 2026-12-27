<p align="center"><img src="icon.png" width="128" height="128" alt=""></p>
<h1 align="center">Soloflight</h1>
<p align="center"><b>Free, local, offline, secure.</b></p>

<p align="center">Control your Mac by talking or typing. You say what you want, and Soloflight does the clicking.<br>
It was built from the ground up for local models with privacy in mind, and macOS blocks it from going online.
Since the models run on your own Mac, it's free and there's no limit on how much you can use it.</p>

<!-- The link below only works if every release has a file with exactly this name. -->
<p align="center"><a href="https://github.com/sturimcode/soloflight/releases/latest/download/Soloflight.dmg"><img src="download.svg" width="220" height="48" alt="Download for Mac"></a></p>
<p align="center"><sub>Needs an Apple silicon Mac with 16 GB of memory, 4.5 GB of free space and macOS 26 or later. <a href="#install">How to install it</a></sub></p>

<p align="center"><img src="demo.gif" width="760" alt="A folder with trip files is open. The packing list opens in TextEdit and swimming goggles appears as a new line. A moment later the line changes to two pairs of swimming goggles."></p>
<p align="center">What was said: "Open the packing list and add swimming goggles because I always forget those." A few seconds later: "Actually, make that two pairs."<br>
<sub>Recorded in real time and in one take, on an M1 Pro MacBook Pro with Wi-Fi off</sub></p>

## Things you can say

| You say | What happens | Seconds |
|---|---|---|
| "Open the packing list and add swimming goggles because I always forget those" | The file opens and gets a new line | 2.5&nbsp;/&nbsp;1.6 |
| "Write him that Wednesday works for me but don't send it yet" | The words are in the chat with Theo, not sent | 0.9&nbsp;/&nbsp;0.9 |
| "Hmm, actually make that Thursday" | Wednesday turns into Thursday | 1.9&nbsp;/&nbsp;2.2 |
| "Throw the budget in the trash" | The file moves to the Trash | 4.6&nbsp;/&nbsp;3.6 |
| "Oh no wait, I still need that one, put it back" | It's back | 0.6&nbsp;/&nbsp;0.6 |
| "Who was I supposed to ask about the lighthouse book?" | A small card shows the name, from the reading list that's open | 1.7&nbsp;/&nbsp;2.1 |
| "Rotate it to the left" | The photo in Preview turns | 0.8&nbsp;/&nbsp;0.5 |

I recorded a computer voice saying these, played each one to the app twice, and timed it from the last word until it was done. The first number is from a window Soloflight had never seen before. It reads the window and the app's menus then, and the second time it already knows them. The apps were Finder, TextEdit, Preview and a little chat website I made for testing, on an M1 Pro with 16 GB of memory on December 27, 2026. I picked seven that worked both times.

You can also change your mind in the middle of a sentence. And if you'd rather not talk, you can type all of this.

## Install

1. [Download Soloflight](https://github.com/sturimcode/soloflight/releases/latest/download/Soloflight.dmg), open the file and drag the app into Applications.
2. Open it. The first time, macOS will refuse, because Apple hasn't checked the app yet. Click Done, not Move to Trash. Then go to System Settings > Privacy & Security, scroll all the way down and click Open Anyway. Click it once more in the window that comes up, and enter your password or use Touch ID.
3. Click Get Started. It downloads its two AI models once, 3.2 GB in total. In the meantime you practice on a lamp, first by typing.
4. Give it the permission to control your Mac. Soloflight opens the right page in System Settings and shows you what to click. macOS 26 calls that page Accessibility, macOS 27.0 to 27.2 call it Device Control and Data Access, and since 27.3 it's System & App Protection Override. With that permission an app can read and control everything on your screen, so there's a section below on [how to check that it really stays offline](#is-it-really-offline).
5. Now practice by talking. macOS asks about the microphone first. If you'd rather only type, click Skip.
6. Press <kbd>Control</kbd> <kbd>Option</kbd> <kbd>Space</kbd> and say what you want, or just start typing. You can also hold the keys while you talk. <kbd>Esc</kbd> stops it at any point. If your Mac already uses those keys for something else, the setup shows you different ones. You can also pick your own in Settings.

Please only download it from here or from [soloflight.dev](https://soloflight.dev). To remove it, put the app in the Trash, along with the folders called Soloflight in `~/Library/Application Support` and `~/Library/Caches`. Those two take up about 4 GB. If you've ever turned on the log, there's one more in `~/Library/Logs`. A few small files and its entries in System Settings stay behind.

## How it works

Most Mac apps describe the buttons and the text in their windows, so that screen readers like VoiceOver can read them out. Soloflight reads the same description. One model turns what you say into text, and a second one picks what to click.

Apps like this often use a model in the cloud, and then every request costs money or counts toward the limit of your plan. Here both models are on your Mac, so you can talk to it all day without an account or a subscription.

If what you need isn't on the screen, it opens the app, file or website first. Before it presses a button that says it sends, pays or deletes something for good, it asks you, and the model doesn't get a say in that. If an ad or a cookie notice is in the way on a website, it closes it and turns down the cookies where it can. And if it gets stuck, say on a grayed-out button, a note next to it tells you why.

It can't see pictures, so games and drawing apps mostly don't work yet, and neither do buttons that an app hasn't given a name. Long tasks with a lot of steps still trip it up, and it works best in English. It's AI, so it can make mistakes, and we're working to reduce them every day.

## Is it really offline?

Yes, once it has its models. The first thing Soloflight does when you open it is tell macOS to block its internet access. If that doesn't work, it quits. You can check it yourself:

- Turn Wi-Fi off, and it works the same.
- Turn Wi-Fi back on and look for Soloflight in Activity Monitor, on the Network tab. Its Sent Bytes stay at 0. While the downloader is at work, it has a line of its own there, called Soloflight Downloader.
- Read [the code for it](app/Sources/Session/Seal.swift), which is 15 lines long. There's also a check that tries eight ways around it, and [CONTRIBUTING.md](CONTRIBUTING.md#write-code) says how to run it.

The models come from Hugging Face, and a separate little program downloads them. It can't see your screen or hear you, and it can only write to its own folder ([here are its rules](app/Sources/Fetch/Fence.swift)). If you say yes to it, the same program asks soloflight.dev once a day whether there's a new version. Like any website, those two see your IP address. They also see that it's Soloflight asking, and nothing else about you.

If you ask for something on the web, it uses your normal browser, and it checks with you the first time. Messages go out through the app you write them in.

It doesn't save your voice or take pictures of your screen. It only looks at your keys right after you press the shortcut, for ten seconds at most, so that you can start typing. It remembers the last five things you asked for until you quit, in case you want to report one of them. There's also a log, which is off unless you turn it on, and it stays on your Mac.

## It's getting more capable by the day

<a href="progress.json">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="progress-dark.svg">
    <img src="progress.svg" width="600" alt="A line that goes up from version to version. It shows for how many requests each one picks the right next step on our test bench. The numbers are in progress.json.">
  </picture>
</a>

Your feedback helps. If something goes wrong, click the drop in the menu bar and choose Report a Problem. It writes most of the report and takes out the names from your screen. What you said stays in, names too, so read it before your browser opens it on GitHub. You can also [write one yourself](https://github.com/sturimcode/soloflight/issues/new/choose).

If you've found a security hole, please [report it privately](SECURITY.md). And if you'd like to work on the code, [CONTRIBUTING.md](CONTRIBUTING.md) explains how to set it up.

## Credits

The speech recognition is [Parakeet v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) by NVIDIA ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)), which FluidInference [converted](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml) for Apple chips. The model that picks what to click is [Qwen3.5 4B](https://huggingface.co/Qwen/Qwen3.5-4B) by the Qwen team (Apache 2.0), in the [smaller version](https://huggingface.co/unsloth/Qwen3.5-4B-GGUF) from Unsloth. [FluidAudio](https://github.com/FluidInference/FluidAudio) and [llama.cpp](https://github.com/ggml-org/llama.cpp) run them.

## License

Soloflight is open source under the [MIT License](LICENSE). You can do what you like with the code, even sell an app with it, as long as the license text stays with it.

The name Soloflight and the icon aren't part of that. Give your version another name and another icon, and don't make it look as if it came from me. You're welcome to say that it's based on Soloflight.

Copyright © 2026 sturimcode
