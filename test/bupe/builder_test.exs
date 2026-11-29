defmodule BUPE.BuilderTest do
  use BUPETest.Case, async: true

  defp unzip(binary) do
    {:ok, file_bin_list} = :zip.unzip(binary, [:memory])
    file_bin_list
  end

  @tag :tmp_dir
  test "build EPUB v2.0 document", %{tmp_dir: tmp_dir} do
    config = config()
    output = Path.join(tmp_dir, "v20.epub")

    {:ok, {_name, epub}} =
      config
      |> Map.put(:version, "2.0")
      |> BUPE.build(output, [:memory])

    epub_info = BUPE.parse(epub)
    assert epub_info.version == "2.0"

    # NAV file is not supported in EPUB v2
    refute epub
           |> unzip()
           |> Enum.find(fn {name, _binary} ->
             name == ~c"OEBPS/nav.xhtml"
           end)
  end

  @tag :tmp_dir
  test "do not include cover page", %{tmp_dir: tmp_dir} do
    config = config()
    output = Path.join(tmp_dir, "sample.epub")

    {:ok, {_name, epub}} =
      config
      |> Map.put(:cover, false)
      |> BUPE.build(output, [:memory])

    # Extract EPUB content
    content = unzip(epub)

    # cover page should not be listed in the OPF
    {_, opf_template} =
      Enum.find(content, fn {name, _binary} ->
        name == ~c"OEBPS/content.opf"
      end)

    refute opf_template =~
             ~r{<item id="cover" href="title.xhtml" media-type="application/xhtml+xml" />}

    # the spine must not reference a manifest item that does not exist
    refute opf_template =~ ~s(<itemref idref="cover")

    refute Enum.find(content, fn {name, _binary} ->
             name == ~c"OEBPS/title.xhtml"
           end)
  end

  test "should raise exception for invalid extension in EPUB v2" do
    config = config()
    msg = "invalid file extension for HTML file, expected '.html', '.htm' or '.xhtml'"

    config =
      config
      |> Map.put(:pages, [%BUPE.Item{href: "page.png"}])
      |> Map.put(:version, "2.0")

    assert_raise BUPE.InvalidExtensionName, msg, fn ->
      BUPE.build(config, "sample.epub", [:memory])
    end
  end

  test "should raise exception for invalid extension in EPUB v3" do
    config = config()
    msg = "XHTML Content Document file names should have the extension '.xhtml'."

    config = Map.put(config, :pages, [%BUPE.Item{href: "page.png"}])

    assert_raise BUPE.InvalidExtensionName, msg, fn ->
      BUPE.build(config, "sample.epub", [:memory])
    end
  end

  test "raises exception for invalid dates" do
    config = config()
    msg = "date is invalid"

    for invalid_date_format <- [DateTime.utc_now(), "2015-01-23T23:50:07,123+02:30"] do
      config = Map.put(config, :modified, invalid_date_format)

      assert_raise BUPE.InvalidDate, msg, fn ->
        BUPE.build(config, "sample.epub", [:memory])
      end
    end

    assert {:ok, _} =
             config
             |> Map.put(:modified, _valid_datetime = "2015-01-23T23:50:07Z")
             |> BUPE.build("sample.epub", [:memory])
  end

  test "raises exception for invalid language tags" do
    config = config()

    for invalid_language <- ["en_US", "wubble", "en-en", "", nil] do
      config = Map.put(config, :language, invalid_language)

      assert_raise BUPE.InvalidLanguage, fn ->
        BUPE.build(config, "sample.epub", [:memory])
      end
    end

    assert_raise BUPE.InvalidLanguage, ~r/'en_us' is not registered/, fn ->
      config
      |> Map.put(:language, "en_US")
      |> BUPE.build("sample.epub", [:memory])
    end
  end

  @tag :tmp_dir
  test "accepts deprecated language tags and advisory issues", %{tmp_dir: tmp_dir} do
    config = config()
    output = Path.join(tmp_dir, "sample.epub")

    # "art-lojban" is deprecated and "gsw-Latn" carries a redundant default
    # script; both are well-formed, so reading systems accept them.
    for language <- ["art-lojban", "gsw-Latn", "en-GB"] do
      assert {:ok, _} =
               config
               |> Map.put(:language, language)
               |> BUPE.build(output, [:memory])
    end
  end

  @tag :tmp_dir
  test "should allow to build the EPUB in memory", %{tmp_dir: tmp_dir} do
    config = config()
    output = Path.join(tmp_dir, "v30.epub")

    {:ok, {filename, binary}} = BUPE.Builder.run(config, output, [:memory])

    assert is_binary(filename)
    File.write!(filename, binary)

    epub_info = BUPE.parse(binary)
    assert epub_info.version == "3.0"
  end

  @tag :tmp_dir
  test "returns the output path as a string", %{tmp_dir: tmp_dir} do
    config = config()
    output = Path.join(tmp_dir, "v30.epub")

    assert {:ok, path} = BUPE.build(config, output)
    assert path == output
    assert File.exists?(path)
  end

  @tag :tmp_dir
  test "includes the cover image media type in the package document", %{tmp_dir: tmp_dir} do
    config = config()
    output = Path.join(tmp_dir, "v30.epub")

    {:ok, {_name, epub}} =
      config
      |> Map.put(:logo, fixtures_dir("logo.png"))
      |> BUPE.build(output, [:memory])

    {_, opf} =
      epub
      |> unzip()
      |> Enum.find(fn {name, _binary} ->
        name == ~c"OEBPS/content.opf"
      end)

    assert opf =~
             ~s(<item id="cover-image" href="content/logo.png" media-type="image/png" properties="cover-image" />)
  end

  @tag :tmp_dir
  test "marks the cover image for EPUB 2 reading systems", %{tmp_dir: tmp_dir} do
    config = config()
    output = Path.join(tmp_dir, "v20.epub")

    {:ok, {_name, epub}} =
      config
      |> Map.put(:version, "2.0")
      |> Map.put(:logo, fixtures_dir("logo.png"))
      |> BUPE.build(output, [:memory])

    {_, opf} =
      epub
      |> unzip()
      |> Enum.find(fn {name, _binary} ->
        name == ~c"OEBPS/content.opf"
      end)

    # EPUB 2 identifies the cover through a meta element, and the
    # `properties` attribute does not exist in OPF 2.0
    assert opf =~ ~s(<meta name="cover" content="cover-image" />)

    assert opf =~
             ~s(<item id="cover-image" href="content/logo.png" media-type="image/png" />)
  end

  @tag :tmp_dir
  test "bundles the logo into the archive", %{tmp_dir: tmp_dir} do
    config = config()
    output = Path.join(tmp_dir, "v30.epub")
    logo = fixtures_dir("logo.png")

    {:ok, {_name, epub}} =
      config
      |> Map.put(:logo, logo)
      |> BUPE.build(output, [:memory])

    content = unzip(epub)

    assert {_, binary} =
             Enum.find(content, fn {name, _binary} ->
               name == ~c"OEBPS/content/logo.png"
             end)

    assert binary == File.read!(logo)

    {_, title_page} =
      Enum.find(content, fn {name, _binary} ->
        name == ~c"OEBPS/title.xhtml"
      end)

    assert title_page =~ ~s(src="content/logo.png")
  end

  @tag :tmp_dir
  test "does not duplicate the logo when it is also listed in images", %{tmp_dir: tmp_dir} do
    config = config()
    output = Path.join(tmp_dir, "v30.epub")
    logo = fixtures_dir("logo.png")

    {:ok, {_name, epub}} =
      config
      |> Map.put(:logo, logo)
      |> Map.put(:images, [logo])
      |> BUPE.build(output, [:memory])

    content = unzip(epub)

    assert Enum.count(content, fn {name, _binary} ->
             name == ~c"OEBPS/content/logo.png"
           end) == 1

    {_, opf} =
      Enum.find(content, fn {name, _binary} ->
        name == ~c"OEBPS/content.opf"
      end)

    assert opf =~ ~s(id="cover-image" href="content/logo.png")

    manifest_entries = opf |> String.split(~s(href="content/logo.png")) |> length()
    assert manifest_entries == 2
  end

  describe "special characters in metadata" do
    @tag :tmp_dir
    test "escapes XML special characters in every generated document", %{tmp_dir: tmp_dir} do
      [page | _] = config().pages

      config = %{
        config()
        | title: "Tom & Jerry <3",
          creator: ~s(A & "B"),
          logo: fixtures_dir("logo.png"),
          pages: [%{page | description: "Salt & Pepper"}]
      }

      {:ok, {_name, epub}} = BUPE.build(config, Path.join(tmp_dir, "escape.epub"), [:memory])
      content = unzip(epub)

      for name <- ~w(OEBPS/content.opf OEBPS/toc.ncx OEBPS/nav.xhtml OEBPS/title.xhtml) do
        {_, document} = List.keyfind(content, String.to_charlist(name), 0)

        assert {:ok, _} = Saxy.SimpleForm.parse_string(document),
               "#{name} is not well-formed XML"
      end

      {_, opf} = List.keyfind(content, ~c"OEBPS/content.opf", 0)
      assert opf =~ "<dc:title>Tom &amp; Jerry &lt;3</dc:title>"

      {_, nav} = List.keyfind(content, ~c"OEBPS/nav.xhtml", 0)
      assert nav =~ ">Salt &amp; Pepper</a>"
    end

    @tag :tmp_dir
    test "metadata with special characters survives a build and parse round trip",
         %{tmp_dir: tmp_dir} do
      config = %{config() | title: "Tom & Jerry <3", creator: ~s(A & "B")}

      {:ok, {_name, epub}} = BUPE.build(config, Path.join(tmp_dir, "escape.epub"), [:memory])

      assert %BUPE.Config{title: "Tom & Jerry <3", creator: ~s(A & "B")} = BUPE.parse(epub)
    end
  end

  @tag :tmp_dir
  test "raises when two files would be stored under the same name", %{tmp_dir: tmp_dir} do
    pages =
      for dir <- ~w(part1 part2) do
        path = Path.join([tmp_dir, dir, "index.xhtml"])
        File.mkdir_p!(Path.dirname(path))
        File.cp!(fixtures_dir("30/bacon.xhtml"), path)
        path
      end

    config = %{config() | pages: pages}

    assert_raise ArgumentError, ~r/index\.xhtml/, fn ->
      BUPE.build(config, Path.join(tmp_dir, "dup.epub"), [:memory])
    end
  end

  @tag :tmp_dir
  test "infers the media type of .htm pages in EPUB 2", %{tmp_dir: tmp_dir} do
    page = Path.join(tmp_dir, "old.htm")
    File.cp!(fixtures_dir("20/bacon.xhtml"), page)

    config = %{config() | version: "2.0", pages: [%BUPE.Item{href: page, id: "old"}]}

    {:ok, {_name, epub}} = BUPE.build(config, Path.join(tmp_dir, "htm.epub"), [:memory])
    {_, opf} = epub |> unzip() |> List.keyfind(~c"OEBPS/content.opf", 0)

    assert opf =~ ~s(<item id="old" href="content/old.htm" media-type="application/xhtml+xml" />)
  end

  # The stylesheet and container files ship inside the compiled module. Reading
  # them from the source tree at run time breaks escripts and releases, where
  # that tree no longer exists.
  @tag :tmp_dir
  test "does not read from the source tree while building", %{tmp_dir: tmp_dir} do
    config = config()
    output = Path.join(tmp_dir, "sample.epub")

    builder =
      Task.async(fn ->
        receive do
          :build -> BUPE.build(config, output, [:memory])
        end
      end)

    :erlang.trace_pattern({:file, :read_file, :_}, true, [:global])
    :erlang.trace(builder.pid, true, [:call])
    send(builder.pid, :build)

    assert {:ok, _} = Task.await(builder)

    delivered = :erlang.trace_delivered(builder.pid)
    assert_receive {:trace_delivered, _pid, ^delivered}

    # The pages are the only files read from disk. Seeing them here also shows
    # that the trace is working.
    assert Enum.sort(traced_reads()) == Enum.sort(Enum.map(config.pages, & &1.href))
  end

  defp traced_reads(reads \\ []) do
    receive do
      {:trace, _pid, :call, {:file, :read_file, [path | _]}} ->
        traced_reads([IO.chardata_to_string(path) | reads])
    after
      0 -> reads
    end
  end

  describe "file names that need encoding" do
    defp files_of(epub), do: Map.new(unzip(epub), fn {name, data} -> {to_string(name), data} end)

    defp copy_fixture(tmp_dir, fixture, name) do
      path = Path.join(tmp_dir, name)
      File.mkdir_p!(Path.dirname(path))
      File.cp!(fixtures_dir(fixture), path)
      path
    end

    @names [
      "my page.xhtml",
      "hash#tag.xhtml",
      "100%.xhtml",
      "a&b.xhtml",
      "it's.xhtml",
      "semi;colon.xhtml"
    ]

    @tag :tmp_dir
    test "percent-encodes hrefs in the package, navigation and NCX documents",
         %{tmp_dir: tmp_dir} do
      pages = Enum.map(@names, &copy_fixture(tmp_dir, "30/bacon.xhtml", &1))

      {:ok, {_name, epub}} =
        BUPE.build(%{config() | pages: pages}, Path.join(tmp_dir, "names.epub"), [:memory])

      files = files_of(epub)

      for document <- ~w(OEBPS/content.opf OEBPS/nav.xhtml OEBPS/toc.ncx),
          encoded <- ~w(my%20page hash%23tag 100%25 a%26b it%27s semi%3Bcolon) do
        assert files[document] =~ ~s("content/#{encoded}.xhtml"),
               "expected #{document} to reference content/#{encoded}.xhtml"
      end

      for name <- @names do
        assert Map.has_key?(files, "OEBPS/content/" <> name)
      end
    end

    @tag :tmp_dir
    test "leaves non-ASCII characters of an href as they are", %{tmp_dir: tmp_dir} do
      page = copy_fixture(tmp_dir, "30/bacon.xhtml", "café.xhtml")

      {:ok, {_name, epub}} =
        BUPE.build(%{config() | pages: [page]}, Path.join(tmp_dir, "cafe.epub"), [:memory])

      assert files_of(epub)["OEBPS/content.opf"] =~ ~s(href="content/café.xhtml")
    end

    @tag :tmp_dir
    test "percent-encodes the logo and the stylesheets on the title page", %{tmp_dir: tmp_dir} do
      logo = copy_fixture(tmp_dir, "logo.png", "my logo.png")
      style = Path.join(tmp_dir, "my style.css")
      File.write!(style, "body {}")

      {:ok, {_name, epub}} =
        BUPE.build(
          %{config() | logo: logo, styles: [style]},
          Path.join(tmp_dir, "title.epub"),
          [:memory]
        )

      files = files_of(epub)

      assert files["OEBPS/title.xhtml"] =~ ~s(src="content/my%20logo.png")
      assert files["OEBPS/title.xhtml"] =~ ~s(href="content/my%20style.css")
      assert files["OEBPS/content.opf"] =~ ~s(id="cover-image" href="content/my%20logo.png")
    end

    @tag :tmp_dir
    test "the pages survive a build and parse round trip", %{tmp_dir: tmp_dir} do
      names = ["café.xhtml" | @names]
      pages = Enum.map(names, &copy_fixture(tmp_dir, "30/bacon.xhtml", &1))
      expected = File.read!(fixtures_dir("30/bacon.xhtml"))

      {:ok, {_name, epub}} =
        BUPE.build(%{config() | pages: pages}, Path.join(tmp_dir, "trip.epub"), [:memory])

      # The cover and the navigation document are pages too; they are not
      # stored under content/.
      parsed = Enum.filter(BUPE.parse(epub).pages, &String.starts_with?(&1.href, "content/"))

      assert length(parsed) == length(names)
      assert Enum.all?(parsed, &(&1.content == expected))
    end
  end

  @tag :tmp_dir
  test "infers the media type of WebP and BMP images", %{tmp_dir: tmp_dir} do
    images =
      for name <- ~w(picture.webp bitmap.bmp) do
        path = Path.join(tmp_dir, name)
        File.write!(path, <<0>>)
        path
      end

    {:ok, {_name, epub}} =
      BUPE.build(%{config() | images: images}, Path.join(tmp_dir, "media.epub"), [:memory])

    {_, opf} = Enum.find(unzip(epub), fn {name, _} -> name == ~c"OEBPS/content.opf" end)

    assert opf =~ ~s(href="content/picture.webp" media-type="image/webp")
    assert opf =~ ~s(href="content/bitmap.bmp" media-type="image/bmp")
  end

  describe "file names the container format does not allow" do
    # The check runs before any file is read, so these need not exist.
    @forbidden [
      {"a quotation mark", "a\"b.xhtml"},
      {"an asterisk", "a*b.xhtml"},
      {"a colon", "a:b.xhtml"},
      {"a less-than sign", "a<b.xhtml"},
      {"a greater-than sign", "a>b.xhtml"},
      {"a question mark", "a?b.xhtml"},
      {"a backslash", "a\\b.xhtml"},
      {"a vertical line", "a|b.xhtml"},
      {"a control character", "a\u0001b.xhtml"},
      {"DEL", "a\u007Fb.xhtml"},
      {"a C1 control character", "a\u0085b.xhtml"},
      {"a private use character", "ab.xhtml"},
      {"a noncharacter", "a﷐b.xhtml"},
      {"a character from the specials block", "a￰b.xhtml"},
      {"a noncharacter at the end of a plane", "a\u{1FFFE}b.xhtml"},
      {"a supplementary private use character", "a\u{F0000}b.xhtml"}
    ]

    for {label, name} <- @forbidden do
      test "raises for a page whose name has #{label}" do
        config = %{config() | pages: [Path.join("/no/such/dir", unquote(name))]}

        assert_raise ArgumentError, ~r/not allowed in an EPUB/, fn ->
          BUPE.build(config, "unused.epub", [:memory])
        end
      end
    end

    test "raises for stylesheets, scripts, images and the logo too" do
      for field <- [:styles, :scripts, :images] do
        config = Map.put(config(), field, ["/no/such/dir/a?b.css"])

        assert_raise ArgumentError, ~r/a\?b\.css/, fn ->
          BUPE.build(config, "unused.epub", [:memory])
        end
      end

      assert_raise ArgumentError, ~r/a\?b\.png/, fn ->
        BUPE.build(%{config() | logo: "/no/such/dir/a?b.png"}, "unused.epub", [:memory])
      end
    end

    # A name that passes the check is read next, and these files do not
    # exist, so `File.Error` shows the name was accepted.
    test "accepts punctuation, spaces and variation selectors" do
      for name <- ["a#b.xhtml", "a b.xhtml", "a;b.xhtml", "a.b.xhtml", "a\u{E0100}b.xhtml"] do
        config = %{config() | pages: [Path.join("/no/such/dir", name)]}

        assert_raise File.Error, fn ->
          BUPE.build(config, "unused.epub", [:memory])
        end
      end
    end

    test "raises for a name ending with a full stop" do
      config = %{config() | images: ["/no/such/dir/picture."]}

      assert_raise ArgumentError, ~r/not allowed in an EPUB/, fn ->
        BUPE.build(config, "unused.epub", [:memory])
      end
    end

    test "names every offending file" do
      config = %{config() | images: ["/no/such/dir/a?b.png", "/no/such/dir/c*d.png"]}

      assert_raise ArgumentError, ~r/a\?b\.png.*c\*d\.png/, fn ->
        BUPE.build(config, "unused.epub", [:memory])
      end
    end
  end

  describe "ids that would appear twice in a generated document" do
    defp build_with_page_id(id, changes \\ %{}) do
      page = %BUPE.Item{href: fixtures_dir("30/bacon.xhtml"), id: id}

      config()
      |> Map.merge(changes)
      |> Map.put(:pages, [page])
      |> BUPE.build("unused.epub", [:memory])
    end

    test "raises for an item id the package document already uses" do
      for id <- ~w(nav ncx css cover) do
        assert_raise ArgumentError, ~r/"#{id}"/, fn -> build_with_page_id(id) end
      end
    end

    test "raises for an item id that equals the id of a metadata element" do
      assert_raise ArgumentError, ~r/"creator"/, fn -> build_with_page_id("creator") end

      assert_raise ArgumentError, ~r/"EXAMPLE"/, fn ->
        build_with_page_id("EXAMPLE", %{unique_identifier: "EXAMPLE"})
      end
    end

    test "raises for the id of the cover image when there is a logo" do
      assert_raise ArgumentError, ~r/"cover-image"/, fn ->
        build_with_page_id("cover-image", %{logo: fixtures_dir("logo.png")})
      end
    end

    test "raises for an item id the NCX already uses" do
      assert_raise ArgumentError, ~r/"navpoint-1"/, fn -> build_with_page_id("navpoint-1") end
    end

    test "raises for two items with the same id" do
      items =
        for name <- ~w(bacon egg) do
          %BUPE.Item{href: fixtures_dir("30/#{name}.xhtml"), id: "chapter"}
        end

      assert_raise ArgumentError, ~r/"chapter"/, fn ->
        BUPE.build(%{config() | pages: items}, "unused.epub", [:memory])
      end
    end

    test "accepts an id BUPE only uses for something left out of this EPUB" do
      # Without the default cover page nothing else is called "cover", and
      # an EPUB 2 package has no navigation document.
      assert {:ok, _} = build_with_page_id("cover", %{cover: false})
      assert {:ok, _} = build_with_page_id("cover-image")
    end
  end

  describe "files that would share a name in the archive" do
    defp write_at(tmp_dir, relative, content) do
      path = Path.join(tmp_dir, relative)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, content)
      path
    end

    @tag :tmp_dir
    test "raises for an image named like a different logo file", %{tmp_dir: tmp_dir} do
      logo = write_at(tmp_dir, "brand/pic.png", "LOGO")
      image = write_at(tmp_dir, "photos/pic.png", "ANOTHER IMAGE")
      config = %{config() | logo: logo, images: [image]}

      assert_raise ArgumentError, ~r/pic\.png/, fn ->
        BUPE.build(config, Path.join(tmp_dir, "logo.epub"), [:memory])
      end
    end

    @tag :tmp_dir
    test "raises for names that differ only by letter case", %{tmp_dir: tmp_dir} do
      page = File.read!(fixtures_dir("30/bacon.xhtml"))
      upper = write_at(tmp_dir, "part1/Index.xhtml", page)
      lower = write_at(tmp_dir, "part2/index.xhtml", page)

      assert_raise ArgumentError, ~r/Index\.xhtml, index\.xhtml/, fn ->
        BUPE.build(%{config() | pages: [upper, lower]}, Path.join(tmp_dir, "case.epub"), [:memory])
      end
    end

    @tag :tmp_dir
    test "raises for files of different kinds", %{tmp_dir: tmp_dir} do
      style = write_at(tmp_dir, "styles/shared.css", "body {}")
      image = write_at(tmp_dir, "images/shared.css", "not really an image")
      config = %{config() | styles: [style], images: [image]}

      assert_raise ArgumentError, ~r/shared\.css/, fn ->
        BUPE.build(config, Path.join(tmp_dir, "kinds.epub"), [:memory])
      end
    end
  end

  @tag :tmp_dir
  test "returns the reason when the output cannot be written", %{tmp_dir: tmp_dir} do
    not_a_directory = Path.join(tmp_dir, "file")
    File.write!(not_a_directory, "")

    # Which reason the file system gives for this one varies, so only its
    # shape is checked: a reason from `:file`, not the crash `:zip` reports.
    assert {:error, reason} = BUPE.build(config(), Path.join(not_a_directory, "out.epub"))
    assert is_atom(reason)
  end

  describe "archive compression" do
    # Maps each archive entry to its `{size, compressed_size}`.
    defp entry_sizes(epub) do
      {:ok, [_comment | entries]} = :zip.table(epub)

      Map.new(entries, fn {:zip_file, name, info, _comment, _offset, compressed_size} ->
        {to_string(name), {elem(info, 1), compressed_size}}
      end)
    end

    defp write_file(tmp_dir, name, content) do
      path = Path.join(tmp_dir, name)
      File.write!(path, content)
      path
    end

    @tag :tmp_dir
    test "stores raster images as they are", %{tmp_dir: tmp_dir} do
      # Highly compressible on purpose: if these entries were deflated their
      # compressed size would be a fraction of the original.
      images =
        for name <- ~w(photo.jpg scan.jpeg drawing.png anim.gif picture.webp) do
          write_file(tmp_dir, name, :binary.copy(<<0>>, 20_000))
        end

      config = %{config() | images: images}
      {:ok, {_name, epub}} = BUPE.build(config, Path.join(tmp_dir, "images.epub"), [:memory])
      sizes = entry_sizes(epub)

      for image <- images do
        assert {20_000, 20_000} = sizes["OEBPS/content/" <> Path.basename(image)]
      end
    end

    @tag :tmp_dir
    test "compresses SVG images", %{tmp_dir: tmp_dir} do
      svg = write_file(tmp_dir, "figure.svg", String.duplicate("<circle r='1'/>", 1_000))

      config = %{config() | images: [svg]}
      {:ok, {_name, epub}} = BUPE.build(config, Path.join(tmp_dir, "svg.epub"), [:memory])

      {size, compressed_size} = entry_sizes(epub)["OEBPS/content/figure.svg"]
      assert compressed_size < size
    end

    @tag :tmp_dir
    test "compresses .htm pages", %{tmp_dir: tmp_dir} do
      page = Path.join(tmp_dir, "old.htm")
      File.cp!(fixtures_dir("20/bacon.xhtml"), page)

      config = %{config() | version: "2.0", pages: [page]}
      {:ok, {_name, epub}} = BUPE.build(config, Path.join(tmp_dir, "htm.epub"), [:memory])

      {size, compressed_size} = entry_sizes(epub)["OEBPS/content/old.htm"]
      assert compressed_size < size
    end

    @tag :tmp_dir
    test "compresses text files whatever the case of their extension", %{tmp_dir: tmp_dir} do
      page = Path.join(tmp_dir, "UPPER.XHTML")
      File.cp!(fixtures_dir("30/bacon.xhtml"), page)
      svg = write_file(tmp_dir, "FIGURE.SVG", String.duplicate("<circle r='1'/>", 1_000))
      module = write_file(tmp_dir, "module.mjs", String.duplicate("export const a = 1;\n", 500))

      config = %{config() | pages: [page], images: [svg], scripts: [module]}
      {:ok, {_name, epub}} = BUPE.build(config, Path.join(tmp_dir, "case.epub"), [:memory])
      sizes = entry_sizes(epub)

      for name <- ~w(UPPER.XHTML FIGURE.SVG module.mjs) do
        {size, compressed_size} = sizes["OEBPS/content/" <> name]
        assert compressed_size < size, "expected #{name} to be compressed"
      end
    end

    @tag :tmp_dir
    test "keeps the mimetype entry first and uncompressed", %{tmp_dir: tmp_dir} do
      {:ok, {_name, epub}} = BUPE.build(config(), Path.join(tmp_dir, "sample.epub"), [:memory])

      {:ok, [_comment, first | _]} = :zip.table(epub)
      assert {:zip_file, ~c"mimetype", _info, _comment, 0, 20} = first

      # The OCF container requires the media type to be readable at a fixed
      # offset, right after the 30 byte local file header and the file name.
      assert <<_header::binary-size(30), "mimetypeapplication/epub+zip", _::binary>> = epub
    end
  end
end
