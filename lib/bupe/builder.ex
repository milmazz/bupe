defmodule BUPE.Builder do
  @moduledoc false
  alias BUPE.Builder.Templates
  alias BUPE.Config
  alias BUPE.Item

  # Static files every EPUB carries. They are read at compile time so the
  # builder does not depend on the source tree at run time, which is absent in
  # escripts and releases.
  @assets (for {dest, source} <- [
                 {~c"OEBPS/css/stylesheet.css", "builder/templates/css/stylesheet.css"},
                 {~c"META-INF/container.xml", "builder/templates/assets/container.xml"},
                 {~c"META-INF/com.apple.ibooks.display-options.xml",
                  "builder/templates/assets/com.apple.ibooks.display-options.xml"}
               ] do
             path = Path.expand(source, __DIR__)
             @external_resource path
             {dest, File.read!(path)}
           end)

  # Only text formats are deflated. Raster images are already compressed, so
  # deflating them again costs time without making the archive smaller, and
  # the `mimetype` entry has no extension, which keeps it stored as the OCF
  # container requires.
  @compressed_extensions ~w(.css .js .mjs .html .htm .xhtml .ncx .opf .xml .svg)

  @spec run(Config.t(), Path.t(), Keyword.t()) ::
          {:ok, String.t()} | {:ok, {String.t(), binary()}} | {:error, term()}
  def run(config, name, options \\ []) do
    name = Path.expand(name)

    config
    |> normalize_config()
    |> generate_assets()
    |> generate_package()
    |> generate_ncx()
    |> generate_nav()
    |> generate_title()
    |> generate_content()
    |> generate_epub(name, options)
  end

  defp normalize_config(config) do
    config =
      config
      |> modified_date()
      |> normalize_assets()
      |> check_file_names()
      |> check_duplicate_file_names()
      |> check_identifier()
      |> check_files_extension()
      |> check_unique_identifier()
      |> check_language()

    %{files: [], details: config}
  end

  defp normalize_assets(config) do
    [pages, styles, scripts, images] =
      for asset <- ~w(pages styles scripts images)a do
        config
        |> Map.get(asset)
        |> transform_assets()
      end

    images = drop_logo_duplicate(images, config.logo)

    %{config | pages: pages, styles: styles, scripts: scripts, images: images}
  end

  defp transform_assets([]), do: []
  defp transform_assets(assets), do: Enum.map(assets, &Item.normalize/1)

  # The logo is always listed in the manifest as the `cover-image` item, so an
  # entry in `images` pointing to the same file would duplicate it. A different
  # file with the same base name is left for the duplicate check to report.
  defp drop_logo_duplicate(images, nil), do: images

  defp drop_logo_duplicate(images, logo) do
    logo = Path.expand(logo)
    Enum.reject(images, &(Path.expand(&1.href) == logo))
  end

  # Package definition builder.
  #
  # According to the EPUB specification, the *Package Document* carries
  # bibliographic and structural metadata about an EPUB Publication, and is thus
  # the primary source of information about how to process and display it.
  #
  # The `package` element is the root container of the Package Document and
  # encapsulates Publication metadata and resource information.
  defp generate_package(config) do
    content = Templates.content_template(config.details)
    check_unique_ids(content, "package document")

    %{config | files: [{~c"OEBPS/content.opf", content} | config.files]}
  end

  # Navigation Center eXtended definition
  #
  # Keep in mind that the EPUB Navigation Document supersedes this definition.
  # According to the EPUB specification:
  #
  # > EPUB 3 Publications may include an NCX (as defined in OPF 2.0.1) for EPUB
  # > 2 Reading System forwards compatibility purposes, but EPUB 3 Reading
  # > Systems must ignore the NCX.
  defp generate_ncx(config) do
    content = Templates.ncx_template(config.details)
    check_unique_ids(content, "NCX")

    %{config | files: [{~c"OEBPS/toc.ncx", content} | config.files]}
  end

  # Navigation Document Definition
  #
  # The TOC nav element defines the primary navigation hierarchy of the document.
  # It conceptually corresponds to a table of contents in a printed work.
  #
  # See [EPUB Navigation Document Definition][nav] for more information.
  #
  # [nav]: http://www.idpf.org/epub/301/spec/epub-contentdocs.html#sec-xhtml-nav-def
  defp generate_nav(config) do
    if config.details.version == "3.0" do
      content = Templates.nav_template(config.details)

      %{config | files: [{~c"OEBPS/nav.xhtml", content} | config.files]}
    else
      config
    end
  end

  # Cover page definition for the EPUB document
  defp generate_title(config) do
    if config.details.cover do
      content = Templates.title_template(config.details)
      %{config | files: [{~c"OEBPS/title.xhtml", content} | config.files]}
    else
      config
    end
  end

  # An id must be unique within its document. The generated documents use a
  # few ids of their own ("nav", "cover", "creator", ...), and which ones
  # depends on the config, so the ids are checked in what was written instead
  # of against a list that would have to follow the templates.
  defp check_unique_ids(document, name) do
    duplicates =
      ~r/\sid="([^"]*)"/
      |> Regex.scan(document, capture: :all_but_first)
      |> List.flatten()
      |> Enum.frequencies()
      |> Enum.filter(fn {_id, count} -> count > 1 end)
      |> Enum.map(&elem(&1, 0))
      |> Enum.sort()

    if duplicates != [] do
      raise ArgumentError,
            "the #{name} would use the same id more than once: " <>
              Enum.map_join(duplicates, ", ", &inspect/1) <>
              "; give every item an id of its own, different from the ids BUPE " <>
              "writes itself (such as nav, ncx, css, cover, cover-image and creator)"
    end

    :ok
  end

  # Every file of the config that is copied into the archive.
  defp sources(config) do
    Enum.concat([
      config.pages,
      config.styles,
      config.scripts,
      config.images,
      logo_asset(config.logo)
    ])
  end

  defp generate_content(%{details: details} = config) do
    details
    |> sources()
    |> Enum.map(fn source ->
      content = File.read!(source.href)

      path =
        "OEBPS/content"
        |> Path.join(Path.basename(source.href))
        |> String.to_charlist()

      {path, content}
    end)
    |> Enum.concat(config.files)
  end

  defp logo_asset(nil), do: []
  defp logo_asset(logo), do: [%Item{href: logo}]

  defp generate_epub(files, name, options) do
    opts = [compress: compressed_extensions(files), extra: []]

    opts = if Enum.find(options, &(&1 == :memory)), do: [:memory | opts], else: opts

    result =
      :zip.create(
        String.to_charlist(name),
        [{~c"mimetype", "application/epub+zip"} | files],
        opts
      )

    case result do
      {:ok, {name, binary}} -> {:ok, {to_string(name), binary}}
      {:ok, name} -> {:ok, to_string(name)}
      {:error, reason} -> {:error, write_error(reason)}
    end
  end

  # `:zip` compares extensions as they are written, so it is given the
  # spelling each file uses (".XHTML" as well as ".xhtml").
  defp compressed_extensions(files) do
    files
    |> Enum.map(fn {path, _content} -> path |> to_string() |> Path.extname() end)
    |> Enum.uniq()
    |> Enum.filter(&(String.downcase(&1) in @compressed_extensions))
    |> Enum.map(&String.to_charlist/1)
  end

  # `:zip` crashes on an output file it cannot open and returns the crash. The
  # reason `:file` gave, such as `:enoent`, is the part worth returning.
  defp write_error({:EXIT, {{:badmatch, {:error, reason}}, _stacktrace}}) when is_atom(reason),
    do: reason

  defp write_error(reason), do: reason

  ## Helpers
  defp modified_date(%{modified: nil} = config) do
    dt = DateTime.utc_now() |> Map.put(:microsecond, {0, 0}) |> DateTime.to_iso8601()
    Map.put(config, :modified, dt)
  end

  defp modified_date(%{modified: modified} = config) when is_binary(modified) do
    case DateTime.from_iso8601(modified) do
      {:ok, _, 0} -> config
      _ -> raise BUPE.InvalidDate
    end
  end

  defp modified_date(_config), do: raise(BUPE.InvalidDate)

  defp check_identifier(%{identifier: nil} = config) do
    identifier = "urn:uuid:#{BUPE.UUID.uuid4()}"
    Map.put(config, :identifier, identifier)
  end

  defp check_identifier(config), do: config

  # The container format keeps some characters out of file names, mostly the
  # ones a file system gives a meaning to (EPUB 3.3, "File paths and file
  # names"). A reading system may refuse an archive that has them, and
  # EPUBCheck reports it (PKG-009).
  defp check_file_names(config) do
    forbidden =
      config
      |> sources()
      |> Enum.map(&Path.basename(&1.href))
      |> Enum.filter(&forbidden_file_name?/1)
      |> Enum.uniq()

    if forbidden != [] do
      raise ArgumentError,
            ~s(a file name must not contain " * : < > ? \\ |, a control or private use ) <>
              "character, or end with a full stop; not allowed in an EPUB: " <>
              Enum.map_join(forbidden, ", ", &inspect/1)
    end

    config
  end

  defp forbidden_file_name?(name) do
    String.ends_with?(name, ".") or
      name |> String.to_charlist() |> Enum.any?(&forbidden_character?/1)
  end

  defp forbidden_character?(char) when char in ~c("*:<>?\\|), do: true
  # C0 controls, then DEL and the C1 controls
  defp forbidden_character?(char) when char <= 0x1F or char in 0x7F..0x9F, do: true
  # Private use area, the noncharacters U+FDD0 to U+FDEF, and the specials
  defp forbidden_character?(char) when char in 0xE000..0xF8FF, do: true
  defp forbidden_character?(char) when char in 0xFDD0..0xFDEF, do: true
  defp forbidden_character?(char) when char in 0xFFF0..0xFFFF, do: true
  # The two noncharacters that end every supplementary plane (U+1FFFE,
  # U+1FFFF, ...), and both supplementary private use areas, which run to
  # the last code point
  defp forbidden_character?(char) when char > 0xFFFF and rem(char, 0x10000) >= 0xFFFE, do: true
  defp forbidden_character?(char) when char >= 0xF0000, do: true
  defp forbidden_character?(_char), do: false

  # Every file is stored as `OEBPS/content/<base name>`, so two sources sharing
  # a base name would overwrite each other inside the archive. Names differing
  # only by letter case count as the same: the container format requires names
  # to be unique after case folding, and they collide when the archive is
  # unpacked on a case-insensitive file system.
  defp check_duplicate_file_names(config) do
    duplicates =
      config
      |> sources()
      |> Enum.map(&Path.basename(&1.href))
      |> Enum.group_by(&(&1 |> String.normalize(:nfc) |> String.downcase()))
      |> Enum.flat_map(fn
        {_key, [_single]} -> []
        {_key, names} -> Enum.uniq(names)
      end)
      |> Enum.sort()

    if duplicates != [] do
      raise ArgumentError,
            "files are stored in the EPUB under their base name, so each one must be " <>
              "unique, whatever its letter case; found more than one file named: " <>
              Enum.join(duplicates, ", ")
    end

    config
  end

  defp check_files_extension(%{version: "3.0"} = config) do
    if invalid_files?(config.pages, [".xhtml"]) do
      raise BUPE.InvalidExtensionName,
            "XHTML Content Document file names should have the extension '.xhtml'."
    end

    config
  end

  defp check_files_extension(%{version: "2.0"} = config) do
    if invalid_files?(config.pages, [".html", ".htm", ".xhtml"]) do
      raise BUPE.InvalidExtensionName,
            "invalid file extension for HTML file, expected '.html', '.htm' or '.xhtml'"
    end

    config
  end

  defp check_files_extension(_config), do: raise(BUPE.InvalidVersion)

  defp check_unique_identifier(%{unique_identifier: nil} = config),
    do: Map.put(config, :unique_identifier, "BUPE")

  defp check_unique_identifier(config), do: config

  # EPUB requires `dc:language` to be a well-formed BCP 47 tag, so advisory
  # registry findings (deprecated tags or a redundant default script) do not
  # reject the tag; reading systems accept those.
  @advisory_codes [:deprecated, :subtag_deprecated, :suppress_script]

  defp check_language(%{language: language} = config)
       when is_binary(language) and language != "" do
    errors =
      language
      |> LangTags.Tag.errors()
      |> Enum.reject(&(&1.code in @advisory_codes))

    case errors do
      [] ->
        config

      errors ->
        details = Enum.map_join(errors, "; ", & &1.message)

        raise BUPE.InvalidLanguage,
              "invalid language tag #{inspect(language)}: #{details}"
    end
  end

  defp check_language(_config), do: raise(BUPE.InvalidLanguage)

  defp invalid_files?(files, extensions) do
    Enum.filter(files, &((&1.href |> Path.extname() |> String.downcase()) in extensions)) != files
  end

  defp generate_assets(config) do
    %{config | files: @assets ++ config.files}
  end
end
