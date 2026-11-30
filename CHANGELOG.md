# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## v0.10.0 (2026-11-29)

### Added

* CLI: `--epub-version` selects the EPUB version (`3.0` or `2.0`), and
  `--no-cover` leaves the default cover page out. Both were only available
  through `BUPE.Config`.

### Fixed

* Parser: load the content of items whose `href` contains `./` or `../`,
  such as `../images/cover.png`. They used to come back with an empty
  `content`. A path that climbs above the root of the archive names no entry.
* Parser: raise an exception that says what is wrong when the input is not an
  EPUB. A file that is not a ZIP archive raises `ArgumentError`, a directory
  or an unreadable file raises `File.Error`, and a container pointing at a
  package document missing from the archive raises `RuntimeError`. These
  used to surface as `UndefinedFunctionError`, `MatchError`, or an
  `ArgumentError` about `raise/1`.
* Parser: find a package document whose path is percent-encoded in
  `META-INF/container.xml`, such as `my%20dir/package.opf`.
* Parser: read the text around a child element of a metadata element.
  `<dc:title>Foo <b>bar</b> baz</dc:title>` was cut to `Foo bar`.
* Parser: ignore `meta` elements carrying `refines` when reading `source`
  and `modified`. They describe another element, and one placed before
  `dc:source` used to replace its value.
* Parser: use the NCX of an EPUB 2 package whose spine does not name it,
  when the manifest holds exactly one. `toc` used to be empty.
* Parser: treat only `version="3"` and `version="3.x"` as EPUB 3.
* Parser: read package documents that bind the OPF or the Dublin Core
  namespace to another prefix, such as `<opf:package>`. They used to parse to
  an empty result without an error.
* Builder: percent-encode the `href` of every file in the package document,
  the navigation document, the NCX, and the title page. A page named
  `my page.xhtml`, `chapter#1.xhtml` or `100%.xhtml` used to produce an EPUB
  that EPUBCheck rejects. Non-ASCII characters are left as they are, and the
  entries of the archive keep their names.
* Builder: infer the media type of `.webp` and `.bmp` images; the manifest
  carried an empty `media-type` for them.
* Builder: raise `ArgumentError` for two files whose base names differ only
  by letter case, such as `Index.xhtml` and `index.xhtml`, and for an image
  that shares its base name with a different logo file. The first pair
  collided once the EPUB was unpacked on a case-insensitive file system, and
  the image was silently left out.
* Builder: raise `ArgumentError` for a file name the container format does
  not allow: one that contains `" * : < > ? \ |`, a control or private use
  character, or ends with a full stop. Such a file was copied into the
  archive, which EPUBCheck rejects (`PKG-009`).
* Builder: raise `ArgumentError` when an `id` would appear twice in the
  package document or the NCX: two items with the same `id`, or an item whose
  `id` is one BUPE writes itself, such as `nav`, `cover` or `creator`. The
  EPUB was built with the duplicate, which is not valid. An `id` BUPE does
  not use in a given EPUB stays available, such as `cover` with
  `cover: false`.
* Builder: return the reason the file system gave, such as `{:error, :eacces}`,
  when the output cannot be written, instead of the crash report of `:zip`.
* CLI: print usage errors to the standard error. They went to the standard
  output, unlike builder failures.
* CLI: report an output file that cannot be written as
  `could not write book.epub: permission denied` instead of printing the
  reason as an Elixir term.

### Changed

* **BUPE.parse/2** raises `ArgumentError` when `:content` is not a boolean.
  Any value other than `false`, including `nil`, used to load the content.
* **BUPE.parse/2** leaves `language` and `version` as `nil` when the package
  document does not declare them. They used to come back as `"en"` and
  `"3.0"`, the defaults `BUPE.Config` has for building.
* Parser: extract the items through a set of names instead of a list. The
  time to parse a book grew with the square of its number of files; one with
  8,000 files now takes about 0.2 s instead of 0.5 s.
* Builder: compress text files whatever the case of their extension
  (`PAGE.XHTML`), and `.mjs` scripts. They used to be stored uncompressed.
* `bench/build_parse.exs` runs on Elixir 1.17 again.

## v0.9.0 (2026-11-29)

### Added

* **BUPE.parse/2** accepts `content: false` to return the metadata and the
  list of resources without loading the content of every item. Only the
  package document, `mimetype` and `META-INF/container.xml` are read, so
  parsing a 20 MB EPUB takes a few milliseconds
  instead of about 20 ms, and the result does not hold the book in memory.

### Fixed

* Embed the default stylesheet and the `META-INF` files in the compiled
  module. They were read from the source tree every time an EPUB was built,
  so the `bupe` escript and releases crashed with `File.Error` once that tree
  was gone.
* Escape XML special characters in the generated package document, NCX,
  navigation document, and title page. A title such as `Tom & Jerry` used to
  produce an EPUB that reading systems, and **BUPE.parse/1** itself, could
  not read. If you were escaping metadata yourself before passing it to
  **BUPE.build/3**, stop doing so or it will now be escaped twice. This
  covers the `description` and the `id` of every item and the file names as
  well, so markup in a description now shows up as literal tags in the table
  of contents.
* Raise `ArgumentError` when two files share a base name (for example
  `part1/index.xhtml` and `part2/index.xhtml`). Files are stored under their
  base name, so one silently replaced the other inside the archive. Listing
  the same file twice raises as well.
* Infer the media type of `.htm` pages; the manifest carried an empty
  `media-type` for them.
* Parser: return `pages` in reading order, spine entries first and then any
  content document the spine does not reference. They used to come back in
  reverse manifest order. Other resources (`images`, `styles`, ...) now keep
  the manifest order.
* Parser: keep the first value of a repeated metadata element such as
  `dc:creator` or `dc:title` (the primary one) instead of the last, and use
  the `dc:identifier` referenced by the package `unique-identifier`. This
  applies to every element, so a book with several `dc:date` elements now
  reports the first one.
* Parser: read the whole text of a metadata element, trimmed, and ignore
  empty elements. An empty element used to pick up the surrounding
  whitespace, and text around a CDATA section was cut short.
* Parser: load the content of items whose `href` is percent-encoded, such as
  `my%20page.xhtml`. The `href` is still looked up as written when no entry
  has the decoded name.
* Parser: find the navigation document of packages declaring `version="3.1"`,
  and no longer crash on EPUB 2 packages whose spine does not name the NCX,
  or on a manifest item without a `media-type`.
* CLI: report unknown options, options missing their value, extra positional
  arguments, and builder failures, exiting with a non-zero status. The first
  two were silently ignored, and the last two crashed or exited with `0`.
  Input the builder rejects, such as a page that does not exist, an invalid
  language, or two files sharing a base name, is reported with a one-line
  message instead of a stack trace.

### Changed

* CLI: the metadata options that happened to work (`--creator`,
  `--publisher`, `--identifier`, ...) are now declared and listed by
  `bupe --help`.
* Builder: store raster images (`.jpg`, `.png`, ...) in the archive as they
  are instead of deflating them a second time, and compress `.htm` pages and
  SVG images, which used to be stored uncompressed. Building a 30 MB book
  with 60 images is 20-25% faster and the archive is no larger.
* Parser: read archives of up to 50 MB into memory before extracting their
  entries, which makes **BUPE.parse/1** on a file path about 2.4 times
  faster. Larger archives are still read from disk.
* Replace the outdated `bench/saxy_xmerl.exs` with `bench/build_parse.exs`,
  which benchmarks building and parsing a synthetic book.

## v0.8.1 (2026-08-17)

### Fixed

* Do not render the cover `itemref` in the spine when `cover: false`; the
  spine referenced a manifest item that does not exist, which EPUBCheck
  reports as an error (`RSC-005`).
* Mark the cover image so reading systems actually use it: EPUB 3 manifests
  now carry `properties="cover-image"` on the logo item, and EPUB 2 packages
  now include `<meta name="cover" content="cover-image" />`. Without either,
  the logo was never picked up for library thumbnails.

### Added

* Validate generated EPUBs with [EPUBCheck](https://github.com/w3c/epubcheck)
  in CI: an opt-in integration test builds every EPUB 2/3, cover, and logo
  combination and requires a clean report. All combinations pass EPUBCheck
  5.3.0 with zero errors and zero warnings.

## v0.8.0 (2026-08-17)

### Added

* Validate the `language` tag against the IANA language subtag registry using
  [lang_tags](https://hex.pm/packages/lang_tags); **BUPE.build/3** now raises
  **BUPE.InvalidLanguage** when the tag is invalid (e.g. `"en_US"`). Advisory
  findings — a deprecated tag or a redundant default script, such as
  `"art-lojban"` or `"gsw-Latn"` — are still accepted, since EPUB only
  requires well-formed [BCP 47](https://www.rfc-editor.org/info/bcp47) tags
  and reading systems handle them. (#101)

### Fixed

* Bundle the cover logo into the EPUB archive. `config.logo` was referenced
  by the package document and the title page but never copied into
  `OEBPS/content/`, so the EPUB pointed to a file missing from the archive.
  The logo is now referenced by its base name — fixing logos given as paths,
  e.g. via the CLI's `--logo` option — and a duplicate entry is dropped when
  the same file is also listed in `images`. (#101)

### Changed

* Add Elixir 1.20/OTP 29 to the CI test matrix and update the development
  toolchain.

## v0.7.0 (2026-07-08)

### Fixed

* Render the cover image `media-type` attribute in the package document;
  it was previously always empty.
* Run the CI workflow on the `main` branch (it previously targeted the
  removed `master` branch, so CI never ran) and update stale `master`
  links in the documentation.

### Changed

* **BUPE.build/3** now returns the output path as a `String.t()` instead of a
  charlist.
* Declare an honest minimum Elixir version (`~> 1.17`) and test against a
  matrix of Elixir/OTP versions (1.17/OTP 27 through 1.19/OTP 28) in CI.
  Erlang/OTP 27+ is required because the builder relies on the `:extra`
  option of `:zip.create/3` to produce clean ZIP entries.
* Run Credo, Dialyzer (with a cached PLT), `mix format --check-formatted`,
  and `mix deps.unlock --check-unused` in CI.
* Remove the deprecated `build_embedded` project option.

## v0.6.5 (2025-12-31)

### Added

* Extract media type handling into **BUPE.MediaType**.

### Changed

* Refactor builder implementation.
* Refactor publication item normalization.
* Replace **BUPE.Util** with a focused **BUPE.UUID** module.
* Enable `ex_doc` outdated warning checks in dev dependencies.
* Improve documentation and examples.

## v0.6.4 (2025-12-31)

### Fixed

* Avoid adding extra info to ZIP entries. (#98)

## v0.6.3 (2025-09-21)

### Added

* Extract the table of contents (TOC) while parsing EPUB files.

### Fixed

* Fix content extraction from files directly under the root directory.

### Changed

* Update Elixir/OTP version; minor refactoring.
* Use [saxy](https://hex.pm/packages/saxy) to parse EPUB documents.

## v0.6.2 (2025-05-16)

### Added

* Extract content from associated pages, images, styles, and scripts while parsing EPUB document.

## v0.6.1 (2024-09-26)

### Changed

* Update Elixir/OTP version, minor refactoring
* Improve test suite to use `tmp_dir` tag and avoid flaky tests
* Validate modification dates

## v0.6.0 (2019-03-30)

### Added

* Add CLI interface

## v0.5.1 (2019-03-24)

### Fixed

* Provide an alternative description for `BUPE.Item` in case is missing

## v0.5.0 (2019-03-24)

### Added

* Improve documentation
* Refactor EPUB builder
* Introduce `BUPE.Item` definition
* Fix unit tests after moving exception definitions
* Provide an utility module
* Move `BUPE.Config` and exceptions into its own files
* Revert Elixir version bump

## v0.4.1 (2019-03-21)

### Fixed

* Improve backward compatibility

## v0.4.0 (2019-03-20)

### Added

* Allow to parse/create EPUBs in memory
* README: Update sample for the EPUB Parser
* Split parsing of metadata and manifest sections
* Improve EPUB parsing
* Apply `mix format` to parser
* Better support for UTF-8
* Improve mimetype and zip creation
* Remove some options from the default config
* Add more tests for the Builder
* Allow to opt-out of the default cover page

### Fixed

* Fix example in `BUPE.build/3` docs

## v0.3.0 (2016-12-25)

### Added

* Allow BUPE as dependency in escripts projects

### Fixed

* Include reference to images in the OPF manifest

## v0.2.0 (2016-10-11)

### Added

* Allow to include images, JS and CSS custom files.

## v0.1.0 (2016-08-02)

* Initial release
