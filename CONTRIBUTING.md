# Helping out

Bug reports help the most right now, so if you only do one thing, do that.

## Report what went wrong

The easiest way is Report a Problem in Soloflight's menu, which fills in most of it for you. You can also [open an issue](https://github.com/sturimcode/soloflight/issues/new/choose) yourself and write down:

- what you said or typed, word for word
- which app was in front
- what happened instead
- your versions of macOS and Soloflight

One problem per issue, please. If it keeps happening, a log helps: turn on Keep a log in Settings, do it once more, then click Show Log. The log has what you told Soloflight in it, said or typed, and names from your screen like buttons, files or people. Anyone can read an issue, so look through it first, and leave it out if you'd rather not share it.

## Find apps it has trouble with

Take an app you use every day and ask for things you'd normally click. If Soloflight can't find a button that you can see, report the app, its version and what the button says. If you add a screenshot, check it for anything private first.

## Write code

Please open an issue before you start on anything bigger than a small fix. Things still change a lot, and I don't want you to spend a weekend on something that's gone a week later.

You need a Mac with Apple silicon, macOS 26, Xcode 26 or later, and [Homebrew](https://brew.sh).

```sh
git clone https://github.com/sturimcode/soloflight.git
cd soloflight/app
brew install llama.cpp libomp pkgconf
./setup.sh         # downloads the speech library, once
./build.sh         # builds everything, with the internet blocked
./build.sh test    # runs the tests, which don't need the models
```

To use your own build:

```sh
./key.sh                     # a signing key for this Mac, so macOS keeps the permissions
./bundle.sh ~/Applications   # puts Soloflight.app there
```

The first time you open it, it downloads the two models, 3.2 GB. If you already use Soloflight, your build finds the ones you have. If you want to see for yourself that the usual ways out are blocked, run this after a build:

```sh
~/.cache/soloflight/build/app/debug/check seal
```

If you speak another language, there's an easy change to start with. [Tongues.swift](app/Sources/Core/Tongues.swift) has the words on buttons that make Soloflight ask before it sends, pays or deletes something. If one is missing in your language, add it, with a line in the test next to it.

A pull request has a good chance if

- it does one thing, and the tests pass
- there's a test that fails without it, where that's possible
- it fixes the cause for every app, not only the one you noticed it in
- it says how you tried it, and in which apps

Soloflight never gets internet access, so I can't take changes that need it. Only send code you understand yourself, even if an AI wrote it. Your change is published under the MIT License like the rest, so it has to be yours to give.

There's one commit per release here, because I work on the next version in a private copy. Pull requests are merged here and keep your name.
