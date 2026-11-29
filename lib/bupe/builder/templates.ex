defmodule BUPE.Builder.Templates do
  @moduledoc false

  require EEx

  # Files are stored under their base name. An href is a URL, so the
  # characters that mean something in one (a space, "#", "?", "%", ...) are
  # percent-encoded. Non-ASCII characters are legal in an IRI and are left as
  # they are.
  defp get_content_path(%{href: href}), do: get_content_path(href)

  defp get_content_path(href) when is_binary(href) do
    "content/" <> URI.encode(Path.basename(href), &(&1 > 127 or URI.char_unreserved?(&1)))
  end

  # Metadata is plain text supplied by the caller, so it must be escaped before
  # it lands in an XML document; a bare `&` or `<` makes the file unparseable.
  defp escape(value), do: value |> to_string() |> escape("")

  defp escape(<<?&, rest::binary>>, acc), do: escape(rest, <<acc::binary, "&amp;">>)
  defp escape(<<?<, rest::binary>>, acc), do: escape(rest, <<acc::binary, "&lt;">>)
  defp escape(<<?>, rest::binary>>, acc), do: escape(rest, <<acc::binary, "&gt;">>)
  defp escape(<<?", rest::binary>>, acc), do: escape(rest, <<acc::binary, "&quot;">>)
  defp escape(<<?', rest::binary>>, acc), do: escape(rest, <<acc::binary, "&#39;">>)
  defp escape(<<char, rest::binary>>, acc), do: escape(rest, <<acc::binary, char>>)
  defp escape(<<>>, acc), do: acc

  templates = [
    content_template: [:config],
    ncx_template: [:config],
    nav_template: [:config],
    title_template: [:config]
  ]

  Enum.each(templates, fn {name, args} ->
    filename = Path.expand("templates/#{name}.eex", __DIR__)
    @doc false
    EEx.function_from_file(:def, name, filename, args)
  end)
end
