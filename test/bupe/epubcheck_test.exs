defmodule BUPE.EPUBCheckTest do
  use BUPETest.Case, async: true

  # Validates generated EPUBs with the official EPUBCheck tool, covering
  # every combination the builder can produce: both EPUB versions, with and
  # without a cover page, with and without a logo, with metadata that needs
  # escaping, and with file names that need encoding.
  #
  # Excluded from the default run because it needs Java and the EPUBCheck
  # jar. Run it with:
  #
  #     EPUBCHECK_JAR=path/to/epubcheck.jar mix test --only epubcheck
  #
  @moduletag :epubcheck

  # The 30/ fixture pages use the HTML5 doctype required by EPUB 3, while the
  # 20/ pages use the XHTML 1.1 doctype that EPUB 2.0.1 expects, so each
  # version is paired with pages it can legally carry.
  defp config("3.0"), do: config()

  defp config("2.0") do
    pages =
      "/20/*.xhtml"
      |> fixtures_dir()
      |> Path.wildcard()

    %{config() | version: "2.0", pages: pages}
  end

  # Names that are legal in an EPUB container but cannot be written into an
  # href, or into XML, as they are.
  @names ["my page", "hash#tag", "100%", "a&b", "it's", "café"]

  defp with_awkward_names(config, tmp_dir) do
    dir = Path.join(tmp_dir, "names-#{config.version}")
    File.mkdir_p!(dir)

    copy = fn source, name ->
      path = Path.join(dir, name <> Path.extname(source))
      File.cp!(source, path)
      path
    end

    pages =
      config.pages
      |> Stream.cycle()
      |> Enum.zip(@names)
      |> Enum.with_index(fn {page, name}, index ->
        source = if is_struct(page), do: page.href, else: page
        %BUPE.Item{href: copy.(source, name), id: "page-#{index}", description: name}
      end)

    style = Path.join(dir, "my style.css")
    File.write!(style, "body { margin: 0; }\n")

    %{config | pages: pages, styles: [style], logo: copy.(fixtures_dir("logo.png"), "my logo")}
  end

  @tag :tmp_dir
  @tag timeout: 120_000
  test "generated EPUBs pass EPUBCheck", %{tmp_dir: tmp_dir} do
    jar = System.fetch_env!("EPUBCHECK_JAR")
    logo = fixtures_dir("logo.png")
    special = ~s(Tom & Jerry <3 "quoted" 'single')

    samples = [
      {"v30.epub", config("3.0")},
      {"v30-logo.epub", %{config("3.0") | logo: logo}},
      {"v30-no-cover.epub", %{config("3.0") | cover: false}},
      {"v20.epub", config("2.0")},
      {"v20-logo.epub", %{config("2.0") | logo: logo}},
      {"v20-no-cover.epub", %{config("2.0") | cover: false}},
      {"v30-special.epub", %{config("3.0") | title: special, creator: special}},
      {"v20-special.epub", %{config("2.0") | title: special, creator: special}},
      {"v30-names.epub", with_awkward_names(config("3.0"), tmp_dir)},
      {"v20-names.epub", with_awkward_names(config("2.0"), tmp_dir)}
    ]

    for {name, config} <- samples do
      output = Path.join(tmp_dir, name)
      assert {:ok, ^output} = BUPE.build(config, output)

      {report, status} = System.cmd("java", ["-jar", jar, output], stderr_to_stdout: true)

      assert status == 0, "EPUBCheck reported problems for #{name}:\n#{report}"
    end
  end
end
