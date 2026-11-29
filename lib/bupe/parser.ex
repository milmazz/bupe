defmodule BUPE.Parser do
  @moduledoc false

  alias BUPE.Config

  # Extracting entries from a binary is about twice as fast as extracting them
  # from a file, so the archive is read into memory first. Larger archives,
  # typically those carrying audio or video the parser does not return, are
  # left on disk to keep memory use bounded.
  @in_memory_limit 50 * 1024 * 1024

  @item_fields ~w(pages images styles scripts toc)a

  @spec run(binary(), keyword()) :: Config.t() | no_return
  def run(epub, options \\ [])

  def run(<<0x04034B50::little-size(32), _::binary>> = epub, options) do
    parse(epub, validate_options!(options))
  end

  def run(path, options) when is_binary(path) do
    options = validate_options!(options)
    path = Path.expand(path)

    with :ok <- check_file(path),
         :ok <- check_extension(path) do
      path |> load(options[:content]) |> parse(options)
    end
  end

  defp validate_options!(options), do: Keyword.validate!(options, content: true)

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

  defp parse(epub, options) do
    with :ok <- check_mimetype(epub),
         {:ok, root_file} <- find_rootfile(epub),
         {:ok, config} <- parse_root_file(epub, root_file) do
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

    content =
      epub
      |> extract_files(Enum.flat_map(entries, &elem(&1, 1)))
      |> Map.new(fn {path, content} -> {to_string(path), content} end)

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

    Enum.map(hrefs, &Path.join(root_dir, &1))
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

  defp parse_root_file(epub, root_file) do
    file = String.to_charlist(root_file)
    [{^file, content}] = extract_files(epub, [file])

    case Saxy.parse_string(content, BUPE.Parser.RootFileHandler, %Config{title: nil, pages: nil}) do
      {:ok, config} -> {:ok, config}
      _ -> raise "could not parse the rootfile #{root_file}"
    end
  end

  defp extract_files(archive, files) when is_list(files) do
    file_list = Enum.map(files, &if(is_binary(&1), do: String.to_charlist(&1), else: &1))

    case :zip.extract(archive, [{:file_list, file_list}, :memory]) do
      {:ok, content} ->
        content

      {:error, reason} ->
        raise reason
    end
  end
end
