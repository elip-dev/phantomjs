# PhantomJS 1.9.8 for current Macs (64-bit)

The official macOS build of PhantomJS 1.9.8 is a 32-bit (i386) program. macOS 10.15 and later cannot run
those, and Rosetta 2 does not help: it only translates 64-bit Intel programs. You get `bad CPU type in executable`,
or `spawn Unknown system error -86` from Node.js.

This branch is the 1.9.8 source with the changes needed to build it as a 64-bit Intel (x86_64) program.
It runs on Apple silicon through Rosetta 2. It is still 1.9.8, with the same bundled Qt 4.8.4 and
QtWebKit 534.34. No features were added or removed.

It is an unofficial build, not made or supported by the PhantomJS maintainers.

## Should you use it?

Use it if you have an old project that depends on how 1.9.x lays out pages, and you need to run it on a Mac.

- **PhantomJS 2.1.1 already runs on current Macs.** Its official build is 64-bit. If your project can use it, do.
  On a Mac it drew our PDF pages about a third larger than 1.9.8, whatever `zoomFactor` was, and that is why
  we needed 1.9.8.
- For anything new, use a maintained headless browser such as Playwright or Puppeteer.
- The browser engine is from 2011 and gets no security fixes. Only open pages you trust.

## Install

Rosetta 2 is needed on Apple silicon: `softwareupdate --install-rosetta`.

```sh
curl -LO https://github.com/elip-dev/phantomjs/releases/download/v1.9.8-macos-x86_64/phantomjs-1.9.8-macos-x86_64.zip
shasum -a 256 phantomjs-1.9.8-macos-x86_64.zip     # compare with the release page
unzip phantomjs-1.9.8-macos-x86_64.zip
phantomjs-1.9.8-macos-x86_64/bin/phantomjs --version     # 1.9.8
```

The program is not signed by Apple. If you download it with a browser, macOS blocks it. Clear that with
`xattr -d com.apple.quarantine phantomjs-1.9.8-macos-x86_64/bin/phantomjs`, or build it yourself (below).

### With the `phantomjs` npm package

`phantomjs@1.9.20` looks for a PhantomJS 1.9.8 on the `PATH` before it downloads one, so put this one there first:

```sh
export PATH="$PWD/phantomjs-1.9.8-macos-x86_64/bin:$PATH"
npm install phantomjs@1.9.20
```

If it is already installed, delete `node_modules/phantomjs` and install again. The package remembers the full
path of the program, so keep the folder where it is.

Some packages ask for an older `phantomjs`. `mocha-phantomjs` 4.1.0 asks for 1.9.7, which does not accept a 1.9.8
program, and its own download is gone. Pin it in your `package.json` (npm 8.3 or later), then install again:

```json
"overrides": { "phantomjs": "1.9.20" }
```

### With `html-pdf`

`html-pdf` uses PhantomJS 2.1.1 from `phantomjs-prebuilt` by default. Tell it to use this one:

```js
pdf.create(html, { phantomPath: require('phantomjs').path, zoomFactor: '1' })
```

`zoomFactor` matters here: in our tests an A4 page fitted at 1, 1.25 and 1.5, and was cut off at 2 and 2.5.

## Build it yourself

```sh
git clone --branch 1.9.8-macos-x86_64 --single-branch https://github.com/elip-dev/phantomjs.git
cd phantomjs
./build-macos-x86_64.sh      # result: bin/phantomjs
```

It needs the Xcode Command Line Tools with the macOS 15.4 SDK, about 3 GB of disk, and a path without spaces.
It took about 7 minutes on an Apple M5 Pro with 12 jobs. The script downloads OpenSSL 1.0.2u, checks its
sha256, and links it statically. Use `SDK=...` for another SDK (untested) and `JOBS=...` for fewer jobs.

## What was changed, and why

All source changes are in one commit: 15 files, 41 lines added and 32 removed.
See them with `git diff 1.9.8 1.9.8-macos-x86_64 -- src`.

**Build for 64-bit with a current compiler**

- `src/qt/preconfig.sh`, `src/qt/configure`: build for `x86_64` instead of `i386`; minimum macOS 10.13 instead
  of 10.5; do not turn WebKit off because the compiler does not call itself version 4.x.
- `src/qt/mkspecs/common/g++-macx.conf`: compile as C++98, which Qt 4.8 is written in, and add
  `-fno-delete-null-pointer-checks`. This code tests `this` for null in places, and a current clang removes
  such tests.

**System functions and headers that no longer exist**

- `qpaintengine_mac.cpp`: `CGDisplayCopyColorSpace` replaces the removed ColorSync call `CMGetProfileByAVID`.
- `qt_cocoa_helpers_mac.mm`: ask `AssertMacros.h` for the names without underscores.
- `libpng/pngpriv.h`: do not include `fp.h`, a header from classic Mac OS.
- `gif_hash.c`: include `<stdlib.h>` for `malloc`.

**C++ that current compilers reject**

- `qiterator.h`: include `<iterator>` instead of declaring the standard iterator tags by hand.
- `NullPtr.h`: use the `std::nullptr_t` that the standard library already has.
- `Timer.cpp`: declare the type the timer iterator really returns.
- `qfontengine_coretext.mm`: `QFixed::QFixed(...)` becomes `QFixed(...)`.
- `HTMLImageElement.cpp`: a pointer was compared with `> 0`.

**Wrong behaviour on 64-bit or on current macOS**

- `qglobal.cpp`: Qt read only the minor version, so macOS 26.5 looked like Mac OS X 10.5 and took old code
  paths. macOS 11 and later now count as newer than any version Qt 4.8 knows.
- `qwebpage.cpp`: a wrong `#ifdef` made a 64-bit build say "PPC Mac OS X" in the user agent. It says
  "Intel Mac OS X" again, like the official build.
- `src/webpage.cpp`: `page.render(file, {format: ...})` used memory that was already freed, so no file was
  written.

**In the build script**

- Qt writes its build folder into the program and looks for plugins there. The script replaces that with
  `/var/empty`, which only the system can write to, so nobody can put a plugin there on your Mac.

Several of the fixes follow the MacPorts [`qt4-mac`](https://github.com/macports/macports-ports/tree/master/aqua/qt4-mac) port. Thank you.

## Tests

Tested on one machine: Apple M5 Pro, macOS 26.5, Rosetta 2. Not tested on an Intel Mac.

| Check | Result |
|---|---|
| PhantomJS's own tests (`cd test && ../bin/phantomjs run-tests.js`) | 300 of 308 pass |
| 20 exits after `phantom.exit()`, 20 exits after an HTML page with an image | all clean |
| PNG, JPEG, GIF and PDF output, and `render` with a `format` option | files written |
| The npm steps above | works |

None of the 8 failing tests points to the 64-bit build:

- 3 open live websites (`phantomjs.org`, `github.com`) and expect them to be as they were in 2014.
- 1 expects the system to refuse port 1. Current macOS allows it. That leaves the test server in a wrong state, and
  the next 4 web server tests fail because of it. With that one test skipped, all the web server tests pass.

One more test (`onResourceReceived`) failed in one run and passed in another.

We have not run these tests on the official Linux or 32-bit Mac builds to compare.

## Known limits

- **Use `--ssl-protocol=any` for https.** 1.9.8 only offers TLS 1.0 by default. Many servers refuse that
  (GitHub, Wikipedia and npm did). With `any` it goes up to TLS 1.2. There is no TLS 1.3.
- **Text in PDFs is drawn as shapes.** It looks right, but cannot be selected or searched, and files are larger:
  1.3 MB for an 8-page test document that is 34 KB from the Linux 1.9.8. PNG and JPEG output is not affected.
- **It crashes on exit while a page is showing an image that was opened directly**
  (`page.open('photo.png')`), and once it hung instead of quitting. HTML pages that contain images are fine.
  Set `page.content = '<p></p>'` before `phantom.exit()`, or put the image in an HTML page. The cause seems to be in
  the original WebKit code, which this branch does not change there: blanking such a page uses an image that is gone.
- Line heights can differ from Linux by a pixel or two, so long documents may break pages at another row.
- `require('system').os.version` is `"unknown"` on macOS 11 and later.
- Apple says Rosetta 2 stays available through macOS 27.

## Licenses

PhantomJS is under the BSD license (`LICENSE.BSD`). The program also contains Qt and WebKit under the LGPL 2.1
(`src/qt/LICENSE.LGPL`), OpenSSL, and the libraries listed in `third-party.txt`. This branch holds the complete
source except OpenSSL 1.0.2u, which the build script downloads from the OpenSSL project.

This product includes software developed by the OpenSSL Project for use in the OpenSSL Toolkit
(https://www.openssl.org/). This product includes cryptographic software written by Eric Young (eay@cryptsoft.com).
