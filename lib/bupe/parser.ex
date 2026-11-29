defmodule BUPE.Parser do
  @moduledoc false

  alias BUPE.Config

  require Record
  Record.defrecordp(:zip_file, Record.extract(:zip_file, from_lib: "stdlib/include/zip.hrl"))

  # Extracting entries from a binary is about twice as fast as extracting them
  # from a file, so the archive is read into memory first. Larger archives,
  # typically those carrying audio or video the parser does not return, are
  # left on disk to keep memory use bounded.
  @in_memory_limit 50 * 1024 * 1024

  @item_fields ~w(pages images styles scripts toc)a

  @spec run(binary(), keyword()) :: Config.t() | no_return
  def run(epub, options \\ [])

  def run(<<0x04034B50::little-size(32), _::binary>> = epub, options) do
    read(epub, nil, validate_options!(options))
  end

  def run(path, options) when is_binary(path) do
    options = validate_options!(options)
    path = Path.expand(path)

    with :ok <- check_file(path),
         :ok <- check_extension(path) do
      path |> load(options[:content]) |> read(path, options)
    end
  end

  defp validate_options!(options) do
    options = Keyword.validate!(options, content: true)

    if is_boolean(options[:content]) do
      options
    else
      raise ArgumentError,
            "expected :content to be a boolean, got: #{inspect(options[:content])}"
    end
  end

  # Without the content only three small entries are read, so the archive
  # stays on disk whatever its size.
  defp load(path, false), do: String.to_charlist(path)

  defp load(path, _content) do
    case File.stat(path) do
      {:ok, %File.Stat{type: :regular, size: size}} when size <= @in_memory_limit ->
        File.read!(path)

      _ ->
        String.to_charlist(path)
    end
  end

  # `extract_files/2` throws when `:zip` cannot read the archive. It is turned
  # into an exception here, where the path of the archive is known.
  defp read(epub, path, options) do
    parse(epub, options)
  catch
    {:unreadable, reason} -> raise unreadable(path, reason)
  end

  defp unreadable(nil, _reason),
    do: ArgumentError.exception("could not read the EPUB as a ZIP archive")

  defp unreadable(path, reason) do
    if posix?(reason) do
      File.Error.exception(reason: reason, action: "read file", path: path)
    else
      ArgumentError.exception("could not read #{path} as a ZIP archive")
    end
  end

  # `:zip` passes on the reason of a file it cannot open (`:eisdir`,
  # `:eacces`, ...) and has reasons of its own for one it cannot make sense of.
  defp posix?(reason) when is_atom(reason),
    do: not List.starts_with?(:file.format_error(reason), ~c"unknown POSIX error")

  defp posix?(_reason), do: false

  defp parse(epub, options) do
    with :ok <- check_mimetype(epub),
         {:ok, root_file} <- find_rootfile(epub),
         {:ok, root_file, config} <- parse_root_file(epub, root_file) do
      items =
        Map.new(@item_fields, fn field ->
          {field, load_items(epub, root_file, Map.get(config, field) || [], options[:content])}
        end)

      struct(config, items)
    end
  end

  defp load_items(_epub, _root_file, items, false), do: Enum.map(items, &struct(BUPE.Item, &1))

  defp load_items(epub, root_file, items, _content),
    do: extract_item_content(epub, root_file, items)

  defp extract_item_content(epub, root_file, items) do
    root_dir = Path.dirname(root_file)
    root_dir = if root_dir == ".", do: "", else: root_dir

    entries = Enum.map(items, &{&1, archive_paths(root_dir, &1.href)})

    content = extract_map(epub, Enum.flat_map(entries, &elem(&1, 1)))

    Enum.map(entries, fn {item, paths} ->
      struct(BUPE.Item, Map.put(item, :content, Enum.find_value(paths, "", &content[&1])))
    end)
  end

  # Manifest hrefs are URLs relative to the package document, so a file named
  # "my page.xhtml" is referenced as "my%20page.xhtml". Not every EPUB encodes
  # them, so the href as written is tried after its decoded form. It is the
  # only candidate when its escapes do not decode to UTF-8 (a Latin-1 "%E9",
  # for example), as such a name cannot be looked up in the archive.
  defp archive_paths(root_dir, href) do
    decoded = URI.decode(href)
    hrefs = if String.valid?(decoded), do: Enum.uniq([decoded, href]), else: [href]

    Enum.flat_map(hrefs, &(root_dir |> Path.join(&1) |> resolve_dot_segments()))
  end

  # "OEBPS/../images/a.png" names the entry "images/a.png". A path that climbs
  # above the root of the archive names no entry.
  defp resolve_dot_segments(path) do
    path
    |> String.split("/")
    |> Enum.reduce_while([], fn
      ".", segments -> {:cont, segments}
      "..", [] -> {:halt, :outside}
      "..", [_parent | segments] -> {:cont, segments}
      segment, segments -> {:cont, [segment | segments]}
    end)
    |> case do
      :outside -> []
      segments -> [segments |> Enum.reverse() |> Enum.join("/")]
    end
  end

  defp check_file(epub) do
    if File.exists?(epub) do
      :ok
    else
      raise ArgumentError, "file #{epub} does not exists"
    end
  end

  defp check_extension(epub) do
    if epub |> Path.extname() |> String.downcase() == ".epub" do
      :ok
    else
      raise ArgumentError, "file #{epub} does not have an '.epub' extension"
    end
  end

  defp check_mimetype(epub) do
    case extract_files(epub, ["mimetype"]) do
      [] ->
        raise "mimetype file is missing"

      [{~c"mimetype", "application/epub+zip"}] ->
        :ok

      _ ->
        raise "invalid mimetype, must be 'application/epub+zip'"
    end
  end

  def find_rootfile(epub) do
    container = ~c"META-INF/container.xml"

    case extract_files(epub, [container]) do
      [] ->
        raise "container file is missing"

      [{^container, content}] ->
        case Saxy.parse_string(content, BUPE.Parser.ContainerHandler, nil) do
          {:ok, path} when is_binary(path) -> {:ok, path}
          _ -> raise "could not find rootfile in #{container}"
        end
    end
  end

  # The `full-path` of the container is a URL like the manifest hrefs, so the
  # path the package document was found under is returned with its content.
  defp parse_root_file(epub, root_file) do
    paths = archive_paths("", root_file)
    found = extract_map(epub, paths)

    case Enum.find(paths, &Map.has_key?(found, &1)) do
      nil ->
        raise "rootfile #{root_file} is missing"

      path ->
        # The defaults of the struct are meant for building. Left in place,
        # a book that declares no language would be reported as English.
        initial = %Config{title: nil, pages: nil, language: nil, version: nil}

        case Saxy.parse_string(found[path], BUPE.Parser.RootFileHandler, initial) do
          {:ok, config} -> {:ok, path, config}
          _ -> raise "could not parse the rootfile #{root_file}"
        end
    end
  end

  defp extract_map(archive, files) do
    archive
    |> extract_files(files)
    |> Map.new(fn {path, content} -> {to_string(path), content} end)
  end

  defp extract_files(archive, files) when is_list(files) do
    # `:zip` compares every entry of the archive with every name of a
    # `:file_list`, so the time grows with the square of the number of files.
    # A filter over a set does the same in one pass.
    wanted = MapSet.new(files, &if(is_binary(&1), do: String.to_charlist(&1), else: &1))
    wanted? = &MapSet.member?(wanted, zip_file(&1, :name))

    case :zip.extract(archive, [{:file_filter, wanted?}, :memory]) do
      {:ok, content} ->
        content

      {:error, reason} ->
        throw({:unreadable, reason})
    end
  end
end
