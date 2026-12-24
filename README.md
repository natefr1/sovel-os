# Sovel

Sovel is an independent operating system on the Linux kernel, in early development.
There is nothing to download yet. A release will appear here once it starts, signs in and passes its tests.

This repository holds the build steps and the open-source parts of Sovel:

- `os/build/sources.txt`: the exact upstream versions Sovel uses, with their checksums
- `os/kernel/sovel.config`: the settings for Sovel Core, which is upstream Linux with this configuration
- `os/build`: how the kernel, glibc, BusyBox the graphics and input libraries, media codecs, sound, Xwayland, Python and fonts are built

The projects listed in `sources.txt` keep their own licenses. Sovel's own programs are not open source and are not in this repository.

## License

The files in this repository are available under the GNU General Public License, version 2 (`GPL-2.0-only`). See `LICENSE`.
