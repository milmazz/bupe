defmodule BUPE do
  @external_resource "README.md"
  @moduledoc @external_resource
             |> File.read!()
             |> String.split("<!-- MDOC -->")
             |> Enum.fetch!(1)

  @bupe_version Mix.Project.config()[:version]

  @doc """
  Returns the BUPE version used in templates and CLI output.
  """
  @spec version :: String.t()
  def version, do: @bupe_version

  @doc ~S"""
  Builds an EPUB file from a `BUPE.Config` struct.

  ## Options

  * `:memory` - Instead of writing a file, returns `{file_name, binary()}` where
    the binary is a full ZIP archive (suitable for `:zip.unzip/2`).

  ## Metadata and file names

  The metadata of the config (title, creator, the description and the id of
  every item, ...) is plain text. It is escaped when it is written to the
  package document, the navigation documents and the title page, so pass
  `Tom & Jerry`, not `Tom &amp; Jerry`.

  Every page, stylesheet, script and image is stored in the archive under its
  base name, and referenced by a percent-encoded `href` (`my page.xhtml`
  becomes `content/my%20page.xhtml`). The base names must therefore be unique,
  whatever their letter case: `part1/index.xhtml` and `part2/Index.xhtml`
  cannot go in the same EPUB. A base name must not contain `" * : < > ? \ |`,
  a control or private use character, or end with a full stop, as the
  container format does not allow them.

  ## Errors

  Returns `{:error, reason}` when the output cannot be written, and raises
  when the config cannot be built:

  * `ArgumentError` when two files share a base name, a file name is not
    allowed in an EPUB, or two items would get the same `id` (an `id` that
    BUPE writes itself, such as `nav` or `cover`, counts)
  * `File.Error` when a file of the config cannot be read
  * `BUPE.InvalidLanguage`, `BUPE.InvalidDate`, `BUPE.InvalidVersion` and
    `BUPE.InvalidExtensionName` when the corresponding field is not valid

  ## Example

      iex(1)> files = Enum.map(~w(bacon.xhtml egg.xhtml ham.xhtml), &Path.join("/Users/dev/book", &1))
      ["/Users/dev/book/bacon.xhtml", "/Users/dev/book/egg.xhtml", "/Users/dev/book/ham.xhtml"]
      iex(2)> get_id = &Path.basename(&1, ".xhtml")
      iex(3)> pages = Enum.map(files, fn file ->
      ...(3)>   %BUPE.Item{href: file, id: get_id.(file), description: file |> get_id.() |> String.capitalize()}
      ...(3)> end)
      iex(4)> config = %{
      ...(4)>  title: "Sample",
      ...(4)>  language: "en",
      ...(4)>  creator: "John Doe",
      ...(4)>  publisher: "Sample",
      ...(4)>  date: "2016-06-23T06:00:00Z",
      ...(4)>  unique_identifier: "EXAMPLE",
      ...(4)>  identifier: "http://example.com/book/jdoe/1",
      ...(4)>  pages: pages
      ...(4)> }
      iex(5)> BUPE.Config.new(config)

  Once you have the `%Bupe.Config{}` struct ready, you can execute `BUPE.build/3`, e.g., `BUPE.build(config, "example.epub")`
  """
  defdelegate build(config, output, options \\ []), to: BUPE.Builder, as: :run

  @doc ~S"""
  Parses an EPUB into a `BUPE.Config` struct.

  The EPUB can be given as the path to an `.epub` file or as a binary holding
  the archive. The parser conforms to [EPUB 3][epub] and aims to be compatible
  with EPUB 2.

  The pages, images, stylesheets, scripts, and table of contents are returned
  as `BUPE.Item` structs, with pages in reading order.

  ## Options

  * `:content` - Whether to load the content of every item into its `content`
    field. Set it to `false` when only the metadata and the list of resources
    are needed, for instance to index a library: far less of the archive is
    read, and the result does not hold the whole book in memory.
    Default: `true`.

  An item whose `href` names no entry of the archive has an empty `content`
  (`""`). With `content: false` the `content` of every item is `nil`.

  A field the package document does not declare is `nil`, including
  `language` and `version`. The fields that only matter when building, such
  as `cover`, keep the defaults of `BUPE.Config` and say nothing about the
  EPUB that was parsed.

  ## EPUBs you do not trust

  With the content, every item is inflated into memory, and nothing limits
  how much an entry expands to: an archive of 1 MB can hold a page of several
  hundred. The sizes recorded in the archive cannot be relied on to check this
  beforehand, since whoever made the archive wrote them. When the input comes
  from an unknown source, parse it with `content: false`, which reads three
  small entries, and load the items you need under limits of your own.

  ## Errors

  Raises `ArgumentError` when the file does not exist, does not have an
  `.epub` extension, or is not a ZIP archive, `File.Error` when it cannot be
  read, and `RuntimeError` when the archive is not a valid EPUB (the
  `mimetype`, the container, or the package document is missing or wrong).

  ## Examples

      BUPE.parse("sample.epub")

      BUPE.parse("sample.epub", content: false)

  [epub]: https://idpf.org/epub/301/spec/epub-overview.html
  """
  @spec parse(Path.t() | binary(), keyword()) :: BUPE.Config.t() | no_return()
  defdelegate parse(epub_file, options \\ []), to: BUPE.Parser, as: :run
end
