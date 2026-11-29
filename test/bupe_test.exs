defmodule BUPETest do
  use BUPETest.Case, async: true
  doctest BUPE
  doctest BUPE.Item

  describe "parse/1" do
    defp container_xml(rootfile) do
      """
      <?xml version="1.0" encoding="UTF-8"?>
      <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
        <rootfiles>
          <rootfile full-path="#{rootfile}" media-type="application/oebps-package+xml"/>
        </rootfiles>
      </container>
      """
    end

    defp opf_with_assets do
      """
      <?xml version="1.0" encoding="UTF-8"?>
      <package xmlns="http://www.idpf.org/2007/opf" unique-identifier="bookid" version="3.0" xml:lang="en">
        <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
          <dc:identifier id="bookid">urn:uuid:123</dc:identifier>
          <dc:title>Sample</dc:title>
          <dc:language>en</dc:language>
          <meta property="dcterms:modified">2015-01-23T23:50:07Z</meta>
        </metadata>
        <manifest>
          <item id="p1" href="content/page.xhtml" media-type="application/xhtml+xml"/>
          <item id="css" href="content/style.css" media-type="text/css"/>
          <item id="js" href="content/app.js" media-type="text/javascript"/>
          <item id="img" href="content/image.png" media-type="image/png"/>
        </manifest>
        <spine>
          <itemref idref="p1"/>
        </spine>
      </package>
      """
    end

    test "parser should detect that file does not exists" do
      file_path = File.cwd!() |> Path.join(BUPE.UUID.uuid4() <> ".epub")
      msg = "file #{file_path} does not exists"

      assert_raise ArgumentError, msg, fn ->
        BUPE.parse(file_path)
      end
    end

    @tag :tmp_dir
    test "parser should detect invalid extensions", %{tmp_dir: tmp_dir} do
      file_path = tmp_dir |> Path.join(BUPE.UUID.uuid4() <> ".xhtml")
      File.touch!(file_path)
      msg = "file #{file_path} does not have an '.epub' extension"

      assert_raise ArgumentError, msg, fn ->
        BUPE.parse(file_path)
      end
    end

    test "parser should report invalid EPUB mimetype" do
      msg = "invalid mimetype, must be 'application/epub+zip'"

      assert_raise RuntimeError, msg, fn ->
        "invalid_mimetype.epub" |> fixtures_dir() |> BUPE.parse()
      end
    end

    @tag :tmp_dir
    test "parser should raise when the container file is missing", %{tmp_dir: tmp_dir} do
      path =
        tmp_dir
        |> Path.join("missing_container.epub")
        |> build_epub()

      assert_raise RuntimeError, "container file is missing", fn ->
        BUPE.parse(path)
      end
    end

    @tag :tmp_dir
    test "parser should raise when container has no rootfile", %{tmp_dir: tmp_dir} do
      container = """
      <?xml version="1.0" encoding="UTF-8"?>
      <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
        <rootfiles/>
      </container>
      """

      path =
        tmp_dir
        |> Path.join("no_rootfile.epub")
        |> build_epub([
          {"META-INF/container.xml", container}
        ])

      assert_raise RuntimeError, "could not find rootfile in META-INF/container.xml", fn ->
        BUPE.parse(path)
      end
    end

    @tag :tmp_dir
    test "parser should raise when rootfile cannot be parsed", %{tmp_dir: tmp_dir} do
      path =
        tmp_dir
        |> Path.join("invalid_rootfile.epub")
        |> build_epub([
          {"META-INF/container.xml", container_xml("OEBPS/content.opf")},
          {"OEBPS/content.opf", "<package><metadata></metadata>"}
        ])

      assert_raise RuntimeError, "could not parse the rootfile OEBPS/content.opf", fn ->
        BUPE.parse(path)
      end
    end

    @tag :tmp_dir
    test "parse files direct under the root directory", %{tmp_dir: tmp_dir} do
      package = """
      <?xml version="1.0" encoding="UTF-8"?>
      <package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="q">
        <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
          <dc:title id="title">Minimal EPUB 2.0</dc:title>
          <dc:language>en</dc:language>
          <dc:identifier id="q">NOID</dc:identifier>
        </metadata>
        <manifest>
          <item id="content_001"  href="content_001.xhtml" media-type="application/xhtml+xml"/>
          <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml" />
        </manifest>
        <spine toc="ncx">
          <itemref idref="content_001" />
        </spine>
      </package>
      """

      content = """
      <?xml version="1.0" encoding="UTF-8"?>
      <!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.1//EN" "http://www.w3.org/TR/xhtml11/DTD/xhtml11.dtd">
      <html xmlns="http://www.w3.org/1999/xhtml" xml:lang="en" lang="en">
        <head>
          <title>Minimal EPUB</title>
        </head>
        <body>
          <h1>Loomings</h1>
          <p>Call me Ishmael.</p>
        </body>
      </html>
      """

      toc = """
      <?xml version="1.0" encoding="UTF-8"?>
      <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
        <head>
          <meta name="dtb:depth" content="1"/>
        </head>
          <docTitle>
            <text>Minimal EPUB 2.0</text>
          </docTitle>
        <navMap>
          <navPoint id="np-1" playOrder="1">
            <navLabel>
              <text>Loomings</text>
            </navLabel>
            <content src="content_001.xhtml"/>
          </navPoint>
        </navMap>
      </ncx>
      """

      file_path =
        tmp_dir
        |> Path.join("ocf-minimal-valid.epub")
        |> build_epub([
          {"META-INF/container.xml", container_xml("package.opf")},
          {"package.opf", package},
          {"content_001.xhtml", content},
          {"toc.ncx", toc}
        ])

      assert %BUPE.Config{} = result = BUPE.parse(file_path)

      assert result.version == "2.0"
      assert result.title == "Minimal EPUB 2.0"
      assert result.identifier == "NOID"

      assert result.nav == [%{idref: "content_001"}]
      [page] = result.pages
      assert page.href == "content_001.xhtml"
      assert page.id == "content_001"
      assert page.media_type == "application/xhtml+xml"
      assert page.content =~ "<title>Minimal EPUB</title>"
    end

    @tag :tmp_dir
    test "parse assets from a rootfile in a subdirectory", %{tmp_dir: tmp_dir} do
      path =
        tmp_dir
        |> Path.join("subdir_assets.epub")
        |> build_epub([
          {"META-INF/container.xml", container_xml("OEBPS/content.opf")},
          {"OEBPS/content.opf", opf_with_assets()},
          {"OEBPS/content/page.xhtml", "<html><head><title>Page</title></head></html>"},
          {"OEBPS/content/style.css", "body { color: #000; }"},
          {"OEBPS/content/app.js", "console.log('ok');"},
          {"OEBPS/content/image.png", "PNGDATA"}
        ])

      assert %{pages: [page], styles: [style], scripts: [script], images: [image]} =
               BUPE.parse(path)

      assert page.href == "content/page.xhtml"
      assert page.content =~ "<title>Page</title>"

      assert style.href == "content/style.css"
      assert style.content =~ "body { color: #000; }"

      assert script.href == "content/app.js"
      assert script.content =~ "console.log('ok');"

      assert image.href == "content/image.png"
      assert image.content == "PNGDATA"
    end

    @tag :tmp_dir
    test "parses archives too large to be read into memory at once", %{tmp_dir: tmp_dir} do
      # An uncompressed 51 MB entry pushes the archive over the size up to
      # which the parser loads the whole file.
      padding = :binary.copy(<<0>>, 51 * 1024 * 1024)

      path =
        tmp_dir
        |> Path.join("large.epub")
        |> build_epub(
          [
            {"META-INF/container.xml", container_xml("OEBPS/content.opf")},
            {"OEBPS/content.opf", opf_with_assets()},
            {"OEBPS/content/page.xhtml", "<html><head><title>Page</title></head></html>"},
            {"OEBPS/audio/padding.bin", padding}
          ],
          compress: []
        )

      assert File.stat!(path).size > 50 * 1024 * 1024

      assert %BUPE.Config{title: "Sample", pages: [page]} = BUPE.parse(path)
      assert page.content =~ "<title>Page</title>"
    end

    @tag :tmp_dir
    test "parse toc of epub version 3.0", %{tmp_dir: tmp_dir} do
      config = config()

      output = Path.join(tmp_dir, "sample.epub")
      {:ok, {_name, epub}} = BUPE.build(config, output, [:memory])

      epub_info = BUPE.parse(epub)

      [toc] = epub_info.toc
      assert toc.id == "nav"
      assert toc.href == "nav.xhtml"
      assert toc.media_type == "application/xhtml+xml"
      assert toc.content =~ "Table of contents"
    end

    @tag :tmp_dir
    test "parse toc of epub version 2.0", %{tmp_dir: tmp_dir} do
      config = config()
      config = Map.put(config, :version, "2.0")

      output = Path.join(tmp_dir, "sample.epub")
      {:ok, {_name, epub}} = BUPE.build(config, output, [:memory])

      epub_info = BUPE.parse(epub)

      [toc] = epub_info.toc
      assert toc.id == "ncx"
      assert toc.href == "toc.ncx"
      assert toc.media_type == "application/x-dtbncx+xml"
      assert toc.content =~ "Book cover"
    end
  end

  describe "parse/2 with content: false" do
    defp epub_with_assets(tmp_dir) do
      tmp_dir
      |> Path.join("assets.epub")
      |> build_epub([
        {"META-INF/container.xml", container_xml("OEBPS/content.opf")},
        {"OEBPS/content.opf", opf_with_assets()},
        {"OEBPS/content/page.xhtml", "<html><head><title>Page</title></head></html>"},
        {"OEBPS/content/style.css", "body { color: #000; }"},
        {"OEBPS/content/app.js", "console.log('ok');"},
        {"OEBPS/content/image.png", "PNGDATA"}
      ])
    end

    @tag :tmp_dir
    test "returns the metadata and the items without their content", %{tmp_dir: tmp_dir} do
      result = tmp_dir |> epub_with_assets() |> BUPE.parse(content: false)

      assert %BUPE.Config{title: "Sample", identifier: "urn:uuid:123", version: "3.0"} = result
      assert result.nav == [%{idref: "p1"}]

      assert [%BUPE.Item{id: "p1", href: "content/page.xhtml", content: nil}] = result.pages
      assert [%BUPE.Item{id: "css", media_type: "text/css", content: nil}] = result.styles
      assert [%BUPE.Item{id: "js", content: nil}] = result.scripts
      assert [%BUPE.Item{id: "img", content: nil}] = result.images
    end

    @tag :tmp_dir
    test "accepts an EPUB held in memory", %{tmp_dir: tmp_dir} do
      {:ok, {_name, epub}} = BUPE.build(config(), Path.join(tmp_dir, "sample.epub"), [:memory])

      result = BUPE.parse(epub, content: false)

      assert result.title == "Sample"
      assert [%BUPE.Item{id: "nav", content: nil}] = result.toc
      assert Enum.all?(result.pages, &is_nil(&1.content))
    end

    @tag :tmp_dir
    test "loads the content when the option is true or left out", %{tmp_dir: tmp_dir} do
      path = epub_with_assets(tmp_dir)

      assert [%BUPE.Item{content: "PNGDATA"}] = BUPE.parse(path, content: true).images
      assert [%BUPE.Item{content: "PNGDATA"}] = BUPE.parse(path, []).images
    end

    @tag :tmp_dir
    test "rejects unknown options", %{tmp_dir: tmp_dir} do
      path = epub_with_assets(tmp_dir)

      assert_raise ArgumentError, ~r/:contents/, fn ->
        BUPE.parse(path, contents: false)
      end
    end

    @tag :tmp_dir
    test "rejects a content option that is not a boolean", %{tmp_dir: tmp_dir} do
      path = epub_with_assets(tmp_dir)

      for value <- [nil, "false", 0] do
        assert_raise ArgumentError, ~r/:content/, fn ->
          BUPE.parse(path, content: value)
        end
      end
    end
  end

  describe "parse/1 input that is not an EPUB" do
    @tag :tmp_dir
    test "raises ArgumentError for a file that is not a ZIP archive", %{tmp_dir: tmp_dir} do
      path = Path.join(tmp_dir, "garbage.epub")
      File.write!(path, "not a zip")

      assert_raise ArgumentError, ~r/garbage\.epub.*ZIP archive/, fn ->
        BUPE.parse(path)
      end
    end

    @tag :tmp_dir
    test "raises ArgumentError for an empty file", %{tmp_dir: tmp_dir} do
      path = Path.join(tmp_dir, "empty.epub")
      File.write!(path, "")

      assert_raise ArgumentError, ~r/ZIP archive/, fn ->
        BUPE.parse(path)
      end
    end

    @tag :tmp_dir
    test "raises ArgumentError for a truncated archive held in memory", %{tmp_dir: tmp_dir} do
      archive = tmp_dir |> epub_with_assets() |> File.read!()

      assert_raise ArgumentError, ~r/ZIP archive/, fn ->
        archive |> binary_part(0, 100) |> BUPE.parse()
      end
    end

    @tag :tmp_dir
    test "raises File.Error for a directory", %{tmp_dir: tmp_dir} do
      path = Path.join(tmp_dir, "directory.epub")
      File.mkdir_p!(path)

      assert_raise File.Error, ~r/directory\.epub/, fn ->
        BUPE.parse(path)
      end

      assert_raise File.Error, ~r/directory\.epub/, fn ->
        BUPE.parse(path, content: false)
      end
    end

    @tag :tmp_dir
    test "raises when the container names a rootfile the archive lacks", %{tmp_dir: tmp_dir} do
      path =
        tmp_dir
        |> Path.join("no_package.epub")
        |> build_epub([{"META-INF/container.xml", container_xml("gone.opf")}])

      assert_raise RuntimeError, "rootfile gone.opf is missing", fn ->
        BUPE.parse(path)
      end
    end
  end

  describe "parse/1 package document" do
    defp package(metadata, manifest, spine, version \\ "3.0") do
      """
      <?xml version="1.0" encoding="UTF-8"?>
      <package xmlns="http://www.idpf.org/2007/opf" unique-identifier="bookid" version="#{version}">
        <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
          <dc:identifier id="bookid">urn:uuid:123</dc:identifier>
          <dc:language>en</dc:language>
          #{metadata}
        </metadata>
        <manifest>
          #{manifest}
        </manifest>
        #{spine}
      </package>
      """
    end

    defp parse_package(tmp_dir, package, entries \\ []) do
      tmp_dir
      |> Path.join("package.epub")
      |> build_epub([
        {"META-INF/container.xml", container_xml("package.opf")},
        {"package.opf", package}
        | entries
      ])
      |> BUPE.parse()
    end

    @tag :tmp_dir
    test "pages follow the spine order, then the manifest order", %{tmp_dir: tmp_dir} do
      manifest = """
      <item id="c1" href="c1.xhtml" media-type="application/xhtml+xml"/>
      <item id="notes" href="notes.xhtml" media-type="application/xhtml+xml"/>
      <item id="c2" href="c2.xhtml" media-type="application/xhtml+xml"/>
      <item id="c3" href="c3.xhtml" media-type="application/xhtml+xml"/>
      <item id="appendix" href="appendix.xhtml" media-type="application/xhtml+xml"/>
      """

      spine = ~s(<spine><itemref idref="c3"/><itemref idref="c1"/><itemref idref="c2"/></spine>)

      result = parse_package(tmp_dir, package("<dc:title>T</dc:title>", manifest, spine))

      assert Enum.map(result.pages, & &1.id) == ~w(c3 c1 c2 notes appendix)
    end

    @tag :tmp_dir
    test "resources keep the manifest order", %{tmp_dir: tmp_dir} do
      manifest = """
      <item id="p" href="p.xhtml" media-type="application/xhtml+xml"/>
      <item id="i1" href="1.png" media-type="image/png"/>
      <item id="i2" href="2.jpg" media-type="image/jpeg"/>
      <item id="i3" href="3.png" media-type="image/png"/>
      <item id="s1" href="1.css" media-type="text/css"/>
      <item id="s2" href="2.css" media-type="text/css"/>
      """

      spine = ~s(<spine><itemref idref="p"/></spine>)

      result = parse_package(tmp_dir, package("<dc:title>T</dc:title>", manifest, spine))

      assert Enum.map(result.images, & &1.id) == ~w(i1 i2 i3)
      assert Enum.map(result.styles, & &1.id) == ~w(s1 s2)
    end

    @tag :tmp_dir
    test "keeps the first value of a repeated metadata element", %{tmp_dir: tmp_dir} do
      metadata = """
      <dc:title>Main Title</dc:title>
      <dc:title>A Subtitle</dc:title>
      <dc:creator>First Author</dc:creator>
      <dc:creator>Second Author</dc:creator>
      <dc:subject>Fiction</dc:subject>
      <dc:subject>Whales</dc:subject>
      """

      result = parse_package(tmp_dir, package(metadata, "", "<spine/>"))

      assert result.title == "Main Title"
      assert result.creator == "First Author"
      assert result.subject == "Fiction"
    end

    @tag :tmp_dir
    test "uses the identifier referenced by unique-identifier", %{tmp_dir: tmp_dir} do
      package = """
      <?xml version="1.0" encoding="UTF-8"?>
      <package xmlns="http://www.idpf.org/2007/opf" unique-identifier="uid" version="3.0">
        <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
          <dc:identifier id="isbn">urn:isbn:9780000000000</dc:identifier>
          <dc:identifier id="uid">urn:uuid:the-unique-one</dc:identifier>
          <dc:identifier id="doi">doi:10.1000/182</dc:identifier>
          <dc:title>T</dc:title>
          <dc:language>en</dc:language>
        </metadata>
        <manifest/>
        <spine/>
      </package>
      """

      assert parse_package(tmp_dir, package).identifier == "urn:uuid:the-unique-one"
    end

    @tag :tmp_dir
    test "ignores empty metadata elements", %{tmp_dir: tmp_dir} do
      metadata = """
      <dc:title>T</dc:title>
      <dc:description></dc:description>
      <dc:rights/>
      <dc:publisher>ACME</dc:publisher>
      """

      result = parse_package(tmp_dir, package(metadata, "", "<spine/>"))

      assert result.description == nil
      assert result.rights == nil
      assert result.publisher == "ACME"
    end

    @tag :tmp_dir
    test "reads the whole text of a metadata element", %{tmp_dir: tmp_dir} do
      metadata = """
      <dc:title>
        Tom <![CDATA[&]]> Jerry
      </dc:title>
      <dc:publisher>Simon &amp; Schuster</dc:publisher>
      """

      result = parse_package(tmp_dir, package(metadata, "", "<spine/>"))

      assert result.title == "Tom & Jerry"
      assert result.publisher == "Simon & Schuster"
    end

    @tag :tmp_dir
    test "loads the content of items with percent-encoded hrefs", %{tmp_dir: tmp_dir} do
      manifest = ~s(<item id="p" href="my%20page.xhtml" media-type="application/xhtml+xml"/>)
      spine = ~s(<spine><itemref idref="p"/></spine>)

      result =
        parse_package(tmp_dir, package("<dc:title>T</dc:title>", manifest, spine), [
          {"my page.xhtml", "PAGE"}
        ])

      assert [%BUPE.Item{href: "my%20page.xhtml", content: "PAGE"}] = result.pages
    end

    @tag :tmp_dir
    test "loads an entry named exactly as its percent-encoded href", %{tmp_dir: tmp_dir} do
      manifest = ~s(<item id="p" href="my%20page.xhtml" media-type="application/xhtml+xml"/>)
      spine = ~s(<spine><itemref idref="p"/></spine>)

      result =
        parse_package(tmp_dir, package("<dc:title>T</dc:title>", manifest, spine), [
          {"my%20page.xhtml", "PAGE"}
        ])

      assert [%BUPE.Item{href: "my%20page.xhtml", content: "PAGE"}] = result.pages
    end

    @tag :tmp_dir
    test "prefers the decoded entry over one named as the href", %{tmp_dir: tmp_dir} do
      manifest = ~s(<item id="p" href="my%20page.xhtml" media-type="application/xhtml+xml"/>)
      spine = ~s(<spine><itemref idref="p"/></spine>)

      result =
        parse_package(tmp_dir, package("<dc:title>T</dc:title>", manifest, spine), [
          {"my%20page.xhtml", "RAW"},
          {"my page.xhtml", "DECODED"}
        ])

      assert [%BUPE.Item{content: "DECODED"}] = result.pages
    end

    @tag :tmp_dir
    test "parses hrefs whose escapes do not decode to UTF-8", %{tmp_dir: tmp_dir} do
      manifest = """
      <item id="a" href="caf%E9.xhtml" media-type="application/xhtml+xml"/>
      <item id="b" href="b.xhtml" media-type="application/xhtml+xml"/>
      """

      spine = ~s(<spine><itemref idref="a"/><itemref idref="b"/></spine>)

      result =
        parse_package(tmp_dir, package("<dc:title>T</dc:title>", manifest, spine), [
          {"caf%E9.xhtml", "CAFE"},
          {"b.xhtml", "B"}
        ])

      assert [
               %BUPE.Item{href: "caf%E9.xhtml", content: "CAFE"},
               %BUPE.Item{href: "b.xhtml", content: "B"}
             ] = result.pages
    end

    @tag :tmp_dir
    test "finds the navigation document of any EPUB 3 revision", %{tmp_dir: tmp_dir} do
      manifest = """
      <item id="p" href="p.xhtml" media-type="application/xhtml+xml"/>
      <item id="toc" href="toc.xhtml" media-type="application/xhtml+xml" properties="nav"/>
      """

      spine = ~s(<spine><itemref idref="p"/></spine>)

      result =
        parse_package(tmp_dir, package("<dc:title>T</dc:title>", manifest, spine, "3.1"), [
          {"toc.xhtml", "NAV"}
        ])

      assert [%BUPE.Item{id: "toc", content: "NAV"}] = result.toc
    end

    @tag :tmp_dir
    test "parses an EPUB 2 package whose spine does not name the NCX", %{tmp_dir: tmp_dir} do
      manifest = ~s(<item id="p" href="p.xhtml" media-type="application/xhtml+xml"/>)
      spine = ~s(<spine><itemref idref="p"/></spine>)

      result = parse_package(tmp_dir, package("<dc:title>T</dc:title>", manifest, spine, "2.0"))

      assert result.toc == []
      assert [%BUPE.Item{id: "p"}] = result.pages
    end

    @tag :tmp_dir
    test "falls back to the only NCX when an EPUB 2 spine does not name it", %{tmp_dir: tmp_dir} do
      manifest = """
      <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
      <item id="p" href="p.xhtml" media-type="application/xhtml+xml"/>
      """

      spine = ~s(<spine><itemref idref="p"/></spine>)

      result =
        parse_package(tmp_dir, package("<dc:title>T</dc:title>", manifest, spine, "2.0"), [
          {"toc.ncx", "NCX"}
        ])

      assert [%BUPE.Item{id: "ncx", content: "NCX"}] = result.toc
    end

    @tag :tmp_dir
    test "does not guess between several NCX documents", %{tmp_dir: tmp_dir} do
      manifest = """
      <item id="one" href="one.ncx" media-type="application/x-dtbncx+xml"/>
      <item id="two" href="two.ncx" media-type="application/x-dtbncx+xml"/>
      """

      result =
        parse_package(tmp_dir, package("<dc:title>T</dc:title>", manifest, "<spine/>", "2.0"))

      assert result.toc == []
    end

    @tag :tmp_dir
    test "only versions 3 and 3.x make a package EPUB 3", %{tmp_dir: tmp_dir} do
      manifest =
        ~s(<item id="toc" href="toc.xhtml" media-type="application/xhtml+xml" properties="nav"/>)

      result =
        parse_package(tmp_dir, package("<dc:title>T</dc:title>", manifest, "<spine/>", "30"))

      assert result.toc == []
    end

    @tag :tmp_dir
    test "reads the text around a child element of a metadata element", %{tmp_dir: tmp_dir} do
      metadata = "<dc:title>Foo <b>bar</b> baz</dc:title><dc:creator>Jane</dc:creator>"

      result = parse_package(tmp_dir, package(metadata, "", "<spine/>"))

      assert result.title == "Foo bar baz"
      assert result.creator == "Jane"
    end

    @tag :tmp_dir
    test "a refining meta does not stand in for the element it refines", %{tmp_dir: tmp_dir} do
      metadata = """
      <dc:title>T</dc:title>
      <meta refines="#src" property="dcterms:source">REFINEMENT</meta>
      <dc:source id="src">SOURCE</dc:source>
      """

      result = parse_package(tmp_dir, package(metadata, "", "<spine/>"))

      assert result.source == "SOURCE"
    end

    @tag :tmp_dir
    test "reads a package document that uses a prefix for its own namespace", %{tmp_dir: tmp_dir} do
      prefixed = """
      <?xml version="1.0" encoding="UTF-8"?>
      <opf:package xmlns:opf="http://www.idpf.org/2007/opf" unique-identifier="bookid" version="3.0">
        <opf:metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
          <dc:identifier id="bookid">urn:uuid:123</dc:identifier>
          <dc:title>Prefixed</dc:title>
          <dc:language>fr</dc:language>
          <opf:meta property="dcterms:modified">2020-01-01T00:00:00Z</opf:meta>
        </opf:metadata>
        <opf:manifest>
          <opf:item id="p" href="p.xhtml" media-type="application/xhtml+xml"/>
          <opf:item id="toc" href="toc.xhtml" media-type="application/xhtml+xml" properties="nav"/>
        </opf:manifest>
        <opf:spine><opf:itemref idref="p"/></opf:spine>
      </opf:package>
      """

      result = parse_package(tmp_dir, prefixed, [{"p.xhtml", "PAGE"}, {"toc.xhtml", "NAV"}])

      assert %BUPE.Config{title: "Prefixed", identifier: "urn:uuid:123", language: "fr"} = result
      assert result.modified == "2020-01-01T00:00:00Z"
      assert [%BUPE.Item{id: "p", content: "PAGE"}, %BUPE.Item{id: "toc"}] = result.pages
      assert [%BUPE.Item{id: "toc", content: "NAV"}] = result.toc
      assert [%{idref: "p"}] = result.nav
    end

    @tag :tmp_dir
    test "reads Dublin Core elements under any prefix", %{tmp_dir: tmp_dir} do
      document = """
      <?xml version="1.0" encoding="UTF-8"?>
      <package xmlns="http://www.idpf.org/2007/opf" unique-identifier="bookid" version="3.0">
        <metadata xmlns:dublin="http://purl.org/dc/elements/1.1/">
          <dublin:identifier id="bookid">urn:uuid:123</dublin:identifier>
          <dublin:title>Other prefix</dublin:title>
          <dublin:creator>Jane</dublin:creator>
        </metadata>
        <manifest/>
        <spine/>
      </package>
      """

      result = parse_package(tmp_dir, document)

      assert %BUPE.Config{title: "Other prefix", creator: "Jane"} = result
      assert result.identifier == "urn:uuid:123"
    end

    @tag :tmp_dir
    test "leaves the language and the version empty when the package omits them",
         %{tmp_dir: tmp_dir} do
      document = """
      <?xml version="1.0" encoding="UTF-8"?>
      <package xmlns="http://www.idpf.org/2007/opf" unique-identifier="bookid">
        <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
          <dc:identifier id="bookid">urn:uuid:123</dc:identifier>
          <dc:title>Bare</dc:title>
        </metadata>
        <manifest/>
        <spine/>
      </package>
      """

      result = parse_package(tmp_dir, document)

      assert result.title == "Bare"
      assert result.language == nil
      assert result.version == nil
    end

    @tag :tmp_dir
    test "resolves ./ and ../ in hrefs against the package document", %{tmp_dir: tmp_dir} do
      manifest = """
      <item id="up" href="../images/up.png" media-type="image/png"/>
      <item id="dot" href="./img/dot.png" media-type="image/png"/>
      <item id="out" href="../../outside.png" media-type="image/png"/>
      """

      path =
        tmp_dir
        |> Path.join("dots.epub")
        |> build_epub([
          {"META-INF/container.xml", container_xml("OEBPS/package.opf")},
          {"OEBPS/package.opf", package("<dc:title>T</dc:title>", manifest, "<spine/>")},
          {"images/up.png", "UP"},
          {"OEBPS/img/dot.png", "DOT"},
          {"outside.png", "OUTSIDE"}
        ])

      assert [
               %BUPE.Item{id: "up", content: "UP"},
               %BUPE.Item{id: "dot", content: "DOT"},
               %BUPE.Item{id: "out", content: ""}
             ] = BUPE.parse(path).images
    end

    @tag :tmp_dir
    test "finds a package document whose path is percent-encoded", %{tmp_dir: tmp_dir} do
      manifest = ~s(<item id="p" href="p.xhtml" media-type="application/xhtml+xml"/>)
      spine = ~s(<spine><itemref idref="p"/></spine>)

      path =
        tmp_dir
        |> Path.join("encoded_rootfile.epub")
        |> build_epub([
          {"META-INF/container.xml", container_xml("my%20dir/package.opf")},
          {"my dir/package.opf", package("<dc:title>T</dc:title>", manifest, spine)},
          {"my dir/p.xhtml", "PAGE"}
        ])

      result = BUPE.parse(path)

      assert result.title == "T"
      assert [%BUPE.Item{id: "p", content: "PAGE"}] = result.pages
    end
  end

  describe "build/3" do
    @tag :tmp_dir
    test "build epub document version 3", %{tmp_dir: tmp_dir} do
      config = config()

      output = Path.join(tmp_dir, "sample.epub")
      {:ok, {_name, epub}} = BUPE.build(config, output, [:memory])

      epub_info = BUPE.parse(epub)

      assert epub_info.title == config.title
      assert epub_info.creator == config.creator
      assert epub_info.version == config.version
    end

    test "builder should report invalid EPUB version" do
      config = config()
      config = Map.put(config, :version, "4.0")
      msg = "invalid EPUB version, expected '2.0' or '3.0'"

      assert_raise BUPE.InvalidVersion, msg, fn ->
        BUPE.build(config, "sample.epub")
      end
    end
  end
end
