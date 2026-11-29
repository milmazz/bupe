defmodule BUPE.CLI do
  @moduledoc """
  Command-line interface for generating EPUB files.

  This module parses CLI arguments, validates required inputs, and generates
  the EPUB file.
  """

  @aliases [
    h: :help,
    l: :logo,
    o: :output,
    p: :page,
    v: :version
  ]

  # Text fields of `BUPE.Config` that can be set from the command line.
  @metadata ~w(contributor coverage creator date description format identifier modified
               publisher relation rights source subject type unique_identifier)a

  @options [
    cover: :boolean,
    epub_version: :string,
    help: :boolean,
    language: :string,
    logo: :string,
    output: :string,
    page: :keep,
    version: :boolean
  ]

  @switches @options ++ Enum.map(@metadata, &{&1, :string})

  @doc "Entry point for the CLI; parses arguments and runs the builder."
  def main(args, builder \\ &BUPE.Builder.run/3) do
    {opts, args, invalid} = OptionParser.parse(args, aliases: @aliases, strict: @switches)

    cond do
      Keyword.has_key?(opts, :version) ->
        print_version()

      Keyword.has_key?(opts, :help) ->
        print_usage()

      invalid != [] ->
        options = Enum.map_join(invalid, ", ", fn {option, _value} -> option end)
        usage_error("Unknown option or missing value: #{options}")

      true ->
        generate(args, opts, builder)
    end
  end

  defp generate([], _, _), do: usage_error("Too few arguments.")

  defp generate([title], opts, builder) do
    opts =
      opts
      |> Keyword.put(:title, title)
      |> parse_pages()
      |> parse_epub_version()

    name = parse_output(opts, title)

    case build(builder, struct(BUPE.Config, opts), name) do
      {:ok, path} ->
        IO.puts("EPUB successfully generated:")
        path |> Path.relative_to_cwd() |> IO.puts()

      {:error, reason} ->
        IO.puts(:stderr, "Could not generate the EPUB: #{describe(reason, name)}")
        exit({:shutdown, 1})
    end
  end

  defp generate(_too_many, _, _), do: usage_error("Too many arguments.")

  # A message comes from an exception the builder raised, and an atom is the
  # reason `:file` gave for not writing the output.
  defp describe(reason, _name) when is_binary(reason), do: reason

  defp describe(reason, name) when is_atom(reason),
    do: "could not write #{name}: #{:file.format_error(reason)}"

  defp describe(reason, _name), do: inspect(reason)

  # The builder raises these on input it cannot use, such as a page that does
  # not exist. Any other exception is a bug and keeps its stack trace.
  defp build(builder, config, name) do
    builder.(config, name, [])
  rescue
    error in [
      ArgumentError,
      File.Error,
      BUPE.InvalidDate,
      BUPE.InvalidExtensionName,
      BUPE.InvalidLanguage,
      BUPE.InvalidVersion
    ] ->
      {:error, Exception.message(error)}
  end

  defp parse_pages(opts) do
    case Keyword.get_values(opts, :page) do
      [] ->
        usage_error("At least one page is required")

      pages ->
        opts
        |> Keyword.delete(:page)
        |> Keyword.put(:pages, pages)
    end
  end

  # `--version` prints the version of BUPE, so the EPUB version has an option
  # of its own.
  defp parse_epub_version(opts) do
    case Keyword.pop(opts, :epub_version) do
      {nil, opts} -> opts
      {version, opts} -> Keyword.put(opts, :version, version)
    end
  end

  defp parse_output(opts, title) do
    Keyword.get_lazy(opts, :output, fn ->
      title
      |> String.downcase()
      |> String.replace(" ", "_")
      |> Kernel.<>(".epub")
    end)
  end

  @spec usage_error(String.t()) :: no_return()
  defp usage_error(message) do
    IO.puts(:stderr, message <> "\n")
    print_usage(:stderr)
    exit({:shutdown, 1})
  end

  defp print_version do
    IO.puts("BUPE v#{BUPE.version()}")
  end

  defp print_usage(device \\ :stdio) do
    IO.puts(device, ~S"""
    Usage:
      bupe EPUB_TITLE [OPTIONS]

    Examples:
      bupe "Ode to Food" -p egg.xhtml -p bacon.xhtml

    Options:
      EPUB_TITLE      EPUB title
      -p, --page      Path to a page (e.g. XHTML) file that will be copied
                      to the EPUB file. May be given multiple times
      --language      Identify the primary language of the EPUB document, its
                      value must be a valid [BCP 47](https://tools.ietf.org/html/bcp47)
                      language tag, default: "en"
      -l, --logo      Path to the image logo of the EPUB document
      --epub-version  EPUB version to generate, "3.0" or "2.0", default: "3.0"
      --no-cover      Do not generate the default cover page
      -v, --version   Print BUPE version
      -o, --output    Path to output EPUB document.
      --creator, --publisher, --date, --identifier, --description, --rights,
      --subject, --contributor, --source, --type, --coverage, --format,
      --relation, --modified, --unique-identifier
                      Publication metadata, see the BUPE.Config documentation
      -h, --help      Print this usage

    """)
  end
end
