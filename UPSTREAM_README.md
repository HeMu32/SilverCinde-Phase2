# Roze
*Roze is a free and open source server emulator for the game Silver Palace.*
![screenshot](assets/img/ingame.png)

## Installation
First, get the server itself. You can download a [pre-built binary](https://git.xeondev.com/roze/roze/releases) or, if you want to make source code changes and contribute, [build it from sources](##Building).

Next, place the `roze` executable wherever you'd like and launch it. This will listen for connections on your loopback address. For advanced usecases, see `roze --help`.

In order to make the game client communicate with the server emulator, you have to install a special client patch. Follow the instructions from the [bloom](https://git.xeondev.com/roze/bloom) repository.

## Building
If you have decided to build the server from sources, you can do so by following these steps. Otherwise, you can skip this section.

### Dependencies
The only dependency is the Zig compiler, version 0.18.0-dev.2015+515fccac4. Keep in mind that any other versions of Zig compiler are not supported.

You can get it from the [official website](https://ziglang.org/download/), or by using [Nyan's Zig Version Manager](https://git.xeondev.com/nyan/zvm/releases).

### Compilation
Once you've got zig compiler, you have to [clone this repository](https://git-scm.com/docs/git-clone) using [git](https://git-scm.com/).

Next, simply run `zig build` inside of the root of repository tree.
```sh
git clone https://git.xeondev.com/roze/roze.git && cd roze
zig build
```

The resulting artifacts will appear in the `zig-out` directory. After that, you can proceed further as usual.

## Features
Roze is under active development. At present, it has the following features implemented:
- Free roam exploration
- Combat encounters in overworld

For more info on the implementation status, check out the [issue tracker](https://git.xeondev.com/roze/roze/issues). Keep in mind that it's a non-exhaustive list.

## Contributing
If the features listed above are not enough for your needs, feel free to contribute.

- Source code patches can be submitted in one of our discord servers. You can also get an account on [our git instance](https://git.xeondev.com/) after a number of accepted contributions.

- You may also consider [donating](https://boosty.to/xeondev/donate).

## Community

[Join project-specific discord server](https://red-rose.xeondev.com).

[Join ReversedRooms discord server](https://discord.xeondev.com).

[Join ReversedRooms telegram channel](https://t.me/reversedrooms).

## Strict No AI/LLM Policy
AI/LLM-generated content, including, but not limited to, source code is strictly forbidden for all contributions to Roze.

This includes conversations in our communities.

