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
